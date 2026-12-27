package com.spyou.watch_app.download

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.util.Log
import java.io.File
import java.nio.ByteBuffer

/**
 * Stream-copy remux of a raw / concatenated MPEG-TS file into a real MP4
 * container, via the platform's [MediaExtractor] → [MediaMuxer]. No re-encode,
 * no quality loss.
 *
 * HLS downloads arrive as `.ts` segments concatenated back-to-back; saved with
 * a `.mp4` name they have no `moov` index and carry each segment's own
 * timestamps, so players stumble at segment boundaries (frame-skipping) and seek
 * inaccurately. Rewrapping the elementary streams into MP4 rebuilds the index
 * and a single continuous timeline, producing a genuine, seekable `.mp4`.
 *
 * Concatenated segments frequently restart their PTS mid-stream (a source that
 * resets timestamps per segment, an ad-break discontinuity), which makes the
 * raw timeline jump backwards. [MediaMuxer.writeSampleData] rejects a backwards
 * timestamp, so we re-base each track's PTS to stay monotonic across those
 * seams (what ffmpeg does) instead of aborting — that's what lets a source like
 * Vidstream produce a real MP4 rather than falling back to `.ts`.
 *
 * Returns true on success. On ANY failure — a codec MP4 can't hold (e.g.
 * AC3/MP2 audio), an unparseable stream — it deletes the partial output and
 * returns false, so the caller falls back to keeping the honestly-labelled
 * `.ts`.
 */
object TsRemuxer {

    private const val TAG = "TsRemuxer"

    fun remux(inputPath: String, outputPath: String, extraInputs: List<String> = emptyList()): Boolean {
        var extractor: MediaExtractor? = null
        val extraExtractors = mutableListOf<MediaExtractor>()
        var muxer: MediaMuxer? = null
        var started = false
        var ok = false
        var samples = 0
        var seams = 0
        try {
            Log.i(TAG, "remux ${File(inputPath).length()} B (+${extraInputs.size} extra) -> $outputPath")
            extractor = MediaExtractor().apply { setDataSource(inputPath) }
            val trackCount = extractor.trackCount
            if (trackCount == 0) return false

            muxer = MediaMuxer(outputPath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)

            val indexMap = HashMap<Int, Int>()
            var maxInputSize = 512 * 1024
            var audioTracksExpected = 0
            var audioTracksAdded = 0
            for (i in 0 until trackCount) {
                val format = extractor.getTrackFormat(i)
                val mime = format.getString(MediaFormat.KEY_MIME).orEmpty()
                val isAudio = mime.startsWith("audio/")
                if (isAudio) audioTracksExpected++
                if (format.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) {
                    maxInputSize = maxOf(maxInputSize, format.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE))
                }
                try {
                    indexMap[i] = muxer.addTrack(format)
                    extractor.selectTrack(i)
                    if (isAudio) audioTracksAdded++
                } catch (e: Exception) {
                    Log.w(TAG, "addTrack[$i] mime=$mime unsupported: ${e.message}")
                }
            }
            if (indexMap.isEmpty()) { Log.w(TAG, "no addable tracks -> keep .ts"); return false }
            if (audioTracksExpected > 0 && audioTracksAdded < audioTracksExpected) {
                Log.w(TAG, "dropped audio track ($audioTracksAdded/$audioTracksExpected) -> keep .ts")
                return false
            }

            val extraTrackMaps = mutableListOf<Pair<MediaExtractor, Map<Int, Int>>>()
            for (extraPath in extraInputs) {
                val ex = runCatching { MediaExtractor().apply { setDataSource(extraPath) } }.getOrNull() ?: continue
                val map = HashMap<Int, Int>()
                for (i in 0 until ex.trackCount) {
                    val format = ex.getTrackFormat(i)
                    val mime = format.getString(MediaFormat.KEY_MIME).orEmpty()
                    if (!mime.startsWith("audio/")) continue
                    if (format.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) {
                        maxInputSize = maxOf(maxInputSize, format.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE))
                    }
                    try {
                        map[i] = muxer.addTrack(format)
                        ex.selectTrack(i)
                    } catch (e: Exception) {
                        Log.w(TAG, "extra addTrack[$i] mime=$mime unsupported: ${e.message}")
                    }
                }
                if (map.isNotEmpty()) {
                    extraExtractors += ex
                    extraTrackMaps += ex to map
                } else {
                    runCatching { ex.release() }
                }
            }

            muxer.start()
            started = true

            var bufCap = maxOf(maxInputSize, 4 * 1024 * 1024).coerceAtMost(32 * 1024 * 1024)
            var buffer = ByteBuffer.allocateDirect(bufCap)
            val info = MediaCodec.BufferInfo()
            val discontinuityUs = 1_000_000L
            val forwardJumpUs = 5_000_000L
            val seamGapUs = 33_000L

            fun pumpExtractor(ex: MediaExtractor, count: Int, map: Map<Int, Int>) {
                val hasSegMax = BooleanArray(count)
                val segMaxRaw = LongArray(count)
                val offset = LongArray(count)
                val maxOut = LongArray(count)
                while (true) {
                    val sampleTrack = ex.sampleTrackIndex
                    if (sampleTrack < 0) break
                    val muxTrack = map[sampleTrack]
                    if (muxTrack == null) { ex.advance(); continue }
                    var size: Int
                    while (true) {
                        try { size = ex.readSampleData(buffer, 0); break }
                        catch (e: IllegalArgumentException) {
                            if (bufCap >= 32 * 1024 * 1024) throw e
                            bufCap = (bufCap * 2).coerceAtMost(32 * 1024 * 1024)
                            buffer = ByteBuffer.allocateDirect(bufCap)
                            Log.w(TAG, "grew sample buffer to $bufCap")
                        }
                    }
                    if (size < 0) break
                    val raw = ex.sampleTime
                    val pts: Long
                    if (raw < 0) {
                        pts = maxOut[sampleTrack] + seamGapUs
                    } else {
                        if (hasSegMax[sampleTrack] &&
                            (raw < segMaxRaw[sampleTrack] - discontinuityUs ||
                                raw > segMaxRaw[sampleTrack] + forwardJumpUs)
                        ) {
                            offset[sampleTrack] = maxOut[sampleTrack] + seamGapUs - raw
                            segMaxRaw[sampleTrack] = raw
                            seams++
                        } else {
                            segMaxRaw[sampleTrack] = if (hasSegMax[sampleTrack]) maxOf(segMaxRaw[sampleTrack], raw) else raw
                            hasSegMax[sampleTrack] = true
                        }
                        pts = raw + offset[sampleTrack]
                    }
                    if (pts > maxOut[sampleTrack]) maxOut[sampleTrack] = pts
                    info.offset = 0
                    info.size = size
                    info.presentationTimeUs = pts
                    info.flags =
                        if (ex.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0) {
                            MediaCodec.BUFFER_FLAG_KEY_FRAME
                        } else {
                            0
                        }
                    muxer.writeSampleData(muxTrack, buffer, info)
                    ex.advance()
                    samples++
                }
            }

            pumpExtractor(extractor, trackCount, indexMap)
            for ((ex, map) in extraTrackMaps) {
                pumpExtractor(ex, ex.trackCount, map)
            }
            ok = true
        } catch (e: Throwable) {
            Log.w(TAG, "remux threw after samples=$samples seams=$seams: ${e.javaClass.simpleName}: ${e.message}")
            ok = false
        } finally {
            if (started) { try { muxer?.stop() } catch (e: Throwable) { Log.w(TAG, "muxer.stop threw: ${e.message}"); ok = false } }
            try { muxer?.release() } catch (_: Throwable) {}
            try { extractor?.release() } catch (_: Throwable) {}
            for (ex in extraExtractors) { try { ex.release() } catch (_: Throwable) {} }
            if (!ok) { try { File(outputPath).delete() } catch (_: Throwable) {} }
        }
        Log.i(TAG, "remux ok=$ok samples=$samples seams=$seams out=${File(outputPath).length()} B")
        return ok
    }
}
