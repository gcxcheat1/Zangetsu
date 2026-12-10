package com.spyou.watch_app

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.BlurMaskFilter
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.util.AttributeSet
import android.view.View
import android.view.animation.LinearInterpolator
import androidx.appcompat.widget.AppCompatSeekBar
import kotlin.math.PI
import kotlin.math.cos

/**
 * SeekBar supporting both 'wavy' (glowing dual-wave ribbon while playing, flat
 * when paused) and 'normal' (clean straight track) styles, matching the MPV
 * player's seekbar design and theme accent colour.
 */
class WavySeekBar @JvmOverloads constructor(
    context: Context,
    attrs: AttributeSet? = null,
    defStyleAttr: Int = androidx.appcompat.R.attr.seekBarStyle,
) : AppCompatSeekBar(context, attrs, defStyleAttr) {

    private val density = resources.displayMetrics.density
    private val trackHeight = 5f * density
    private val waveAmp = 4.2f * density
    private val thumbRadius = 7.5f * density
    private val ringRadius = 11.5f * density

    private var accentColor: Int = 0xFFFF4D57.toInt()
    private var wavyEnabled: Boolean = true
    private var isPlaying: Boolean = true
    private var phase: Float = 0f

    private val inactivePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = 0x40FFFFFF
        style = Paint.Style.FILL
    }
    private val bufferedPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = 0x8CFFFFFF.toInt()
        style = Paint.Style.FILL
    }
    private val glowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.FILL
        maskFilter = BlurMaskFilter(4.5f * density, BlurMaskFilter.Blur.NORMAL)
    }
    private val baseLinePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.FILL
    }
    private val backWavePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = 2.0f * density
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    private val frontGlowPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = 5.5f * density
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
        maskFilter = BlurMaskFilter(4.0f * density, BlurMaskFilter.Blur.NORMAL)
    }
    private val frontWavePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = 2.5f * density
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    private val thumbRingPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = 0x45FFFFFF
        style = Paint.Style.FILL
    }
    private val thumbFillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.FILL
    }
    private val thumbBorderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
        style = Paint.Style.STROKE
        strokeWidth = 2.2f * density
    }

    private val backPath = Path()
    private val frontPath = Path()

    private val animator = ValueAnimator.ofFloat(0f, (2.0 * PI).toFloat()).apply {
        duration = 1600L
        repeatCount = ValueAnimator.INFINITE
        interpolator = LinearInterpolator()
        addUpdateListener {
            phase = it.animatedValue as Float
            invalidate()
        }
    }

    init {
        setLayerType(LAYER_TYPE_SOFTWARE, null)
        applyAccent(accentColor)
    }

    fun setAccentColor(color: Int) {
        accentColor = color
        applyAccent(color)
        invalidate()
    }

    private fun applyAccent(color: Int) {
        val r = Color.red(color)
        val g = Color.green(color)
        val b = Color.blue(color)
        glowPaint.color = Color.argb(90, r, g, b)
        baseLinePaint.color = color
        backWavePaint.color = Color.argb(110, r, g, b)
        frontGlowPaint.color = Color.argb(140, r, g, b)
        frontWavePaint.color = Color.rgb(
            (r + (255 - r) * 0.32f).toInt(),
            (g + (255 - g) * 0.32f).toInt(),
            (b + (255 - b) * 0.32f).toInt(),
        )
        thumbFillPaint.color = color
    }

    fun setWavyEnabled(enabled: Boolean) {
        if (wavyEnabled == enabled) return
        wavyEnabled = enabled
        syncAnimator()
        invalidate()
    }

    fun setPlaying(playing: Boolean) {
        if (isPlaying == playing) return
        isPlaying = playing
        syncAnimator()
        invalidate()
    }

    private fun syncAnimator() {
        val shouldRun = wavyEnabled && isPlaying && isAttachedToWindow && visibility == View.VISIBLE
        if (shouldRun && !animator.isStarted) {
            animator.start()
        } else if (!shouldRun && animator.isStarted) {
            animator.cancel()
        }
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        syncAnimator()
    }

    override fun onDetachedFromWindow() {
        animator.cancel()
        super.onDetachedFromWindow()
    }

    override fun onVisibilityChanged(changedView: View, visibility: Int) {
        super.onVisibilityChanged(changedView, visibility)
        syncAnimator()
    }

    @Synchronized
    override fun onDraw(canvas: Canvas) {
        val w = width - paddingLeft - paddingRight
        if (w <= 0) return
        val left = paddingLeft.toFloat()
        val right = (width - paddingRight).toFloat()
        val cy = height / 2f
        val halfH = trackHeight / 2f
        val maxVal = max.coerceAtLeast(1).toFloat()
        val frac = (progress / maxVal).coerceIn(0f, 1f)
        val bufFrac = (secondaryProgress / maxVal).coerceIn(0f, 1f)
        val activeRight = left + w * frac
        val bufRight = left + w * bufFrac

        // Inactive + buffered tracks
        canvas.drawRoundRect(left, cy - halfH, right, cy + halfH, halfH, halfH, inactivePaint)
        if (bufRight > left) {
            canvas.drawRoundRect(left, cy - halfH, bufRight, cy + halfH, halfH, halfH, bufferedPaint)
        }

        // Active base track + glowing dual wave (only when wavyEnabled && isPlaying)
        if (activeRight > left) {
            if (wavyEnabled) {
                canvas.drawRoundRect(
                    left,
                    cy - halfH - 1f * density,
                    activeRight,
                    cy + halfH + 1f * density,
                    halfH,
                    halfH,
                    glowPaint,
                )
            }
            canvas.drawRoundRect(left, cy - halfH, activeRight, cy + halfH, halfH, halfH, baseLinePaint)
            if (wavyEnabled && isPlaying && activeRight - left > 12f * density) {
                val freq = 0.036f / density
                val step = 2.5f * density
                buildWavePath(backPath, left, activeRight, cy, freq, phase + 2.1f, waveAmp * 0.88f, step)
                buildWavePath(frontPath, left, activeRight, cy, freq, phase, waveAmp, step)
                canvas.drawPath(backPath, backWavePaint)
                canvas.drawPath(frontPath, frontGlowPaint)
                canvas.drawPath(frontPath, frontWavePaint)
            }
        }

        // Thumb
        if (wavyEnabled) {
            canvas.drawCircle(activeRight, cy, ringRadius, thumbRingPaint)
            canvas.drawCircle(activeRight, cy, thumbRadius, thumbFillPaint)
            canvas.drawCircle(activeRight, cy, thumbRadius, thumbBorderPaint)
        } else {
            thumbFillPaint.color = Color.WHITE
            canvas.drawCircle(activeRight, cy, thumbRadius, thumbFillPaint)
            thumbFillPaint.color = accentColor
        }
    }

    private fun buildWavePath(
        path: Path,
        startX: Float,
        endX: Float,
        cy: Float,
        freq: Float,
        p: Float,
        amp: Float,
        step: Float,
    ) {
        path.reset()
        path.moveTo(startX, cy)
        var x = startX + step
        while (x < endX) {
            val dist = x - startX
            val env = ((dist / (14f * density)).coerceAtMost(1f)) *
                (((endX - x) / (14f * density)).coerceAtMost(1f))
            val y = cy - (0.5f - 0.5f * cos(dist * freq - p)) * amp * env
            path.lineTo(x, y)
            x += step
        }
        path.lineTo(endX, cy)
    }
}
