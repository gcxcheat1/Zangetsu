package com.spyou.watch_app

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.util.AttributeSet
import android.view.View
import android.view.animation.LinearInterpolator
import androidx.appcompat.widget.AppCompatSeekBar
import kotlin.math.PI
import kotlin.math.sin

/**
 * SeekBar with a layered dual-wave animated active track matching the MPV
 * player's wavy progress bar. Only animates while visible and playing.
 */
class WavySeekBar @JvmOverloads constructor(
    context: Context,
    attrs: AttributeSet? = null,
    defStyleAttr: Int = androidx.appcompat.R.attr.seekBarStyle,
) : AppCompatSeekBar(context, attrs, defStyleAttr) {

    private val density = resources.displayMetrics.density
    private val trackHeight = 4.5f * density
    private val waveAmp = 3.2f * density
    private val thumbRadius = 7.5f * density
    private val ringRadius = 11.5f * density

    private val inactivePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = 0x40FFFFFF
        style = Paint.Style.FILL
    }
    private val bufferedPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = 0x80FFFFFF.toInt()
        style = Paint.Style.FILL
    }
    private val baseLinePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = 0xFFB8B8FF.toInt()
        style = Paint.Style.STROKE
        strokeWidth = trackHeight * 0.8f
        strokeCap = Paint.Cap.ROUND
    }
    private val backWavePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = 0x60B8B8FF
        style = Paint.Style.STROKE
        strokeWidth = 2.0f * density
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    private val frontWavePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = 0xFFD6D6FF.toInt()
        style = Paint.Style.STROKE
        strokeWidth = 2.5f * density
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    private val thumbRingPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = 0x50FFFFFF
        style = Paint.Style.FILL
    }
    private val thumbFillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = 0xFFB8B8FF.toInt()
        style = Paint.Style.FILL
    }
    private val thumbBorderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
        style = Paint.Style.STROKE
        strokeWidth = 2.2f * density
    }

    private val backPath = Path()
    private val frontPath = Path()
    private var phase = 0f
    private var isPlaying = true

    private val animator = ValueAnimator.ofFloat(0f, (2.0 * PI).toFloat()).apply {
        duration = 1600L
        repeatCount = ValueAnimator.INFINITE
        interpolator = LinearInterpolator()
        addUpdateListener {
            phase = it.animatedValue as Float
            invalidate()
        }
    }

    fun setAccentColor(color: Int) {
        val soft = Color.argb(
            255,
            ((Color.red(color) + 255) / 2),
            ((Color.green(color) + 255) / 2),
            ((Color.blue(color) + 255) / 2),
        )
        baseLinePaint.color = soft
        backWavePaint.color = Color.argb(95, Color.red(soft), Color.green(soft), Color.blue(soft))
        frontWavePaint.color = Color.argb(
            255,
            ((Color.red(soft) + 255) / 2),
            ((Color.green(soft) + 255) / 2),
            ((Color.blue(soft) + 255) / 2),
        )
        thumbFillPaint.color = soft
        invalidate()
    }

    fun setPlaying(playing: Boolean) {
        if (isPlaying == playing) return
        isPlaying = playing
        syncAnimator()
    }

    private fun syncAnimator() {
        val shouldRun = isPlaying && isAttachedToWindow && visibility == View.VISIBLE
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

        // Inactive track
        canvas.drawRoundRect(left, cy - halfH, right, cy + halfH, halfH, halfH, inactivePaint)
        // Buffered track
        if (bufRight > left) {
            canvas.drawRoundRect(left, cy - halfH, bufRight, cy + halfH, halfH, halfH, bufferedPaint)
        }

        // Active base line + layered dual waves
        if (activeRight > left) {
            canvas.drawLine(left, cy, activeRight, cy, baseLinePaint)
            if (isPlaying && activeRight - left > 8f * density) {
                val freq = 0.055f / density
                val step = 3f * density
                buildWavePath(backPath, left, activeRight, cy, freq, phase + 1.8f, waveAmp * 0.85f, step)
                buildWavePath(frontPath, left, activeRight, cy, freq, phase, waveAmp, step)
                canvas.drawPath(backPath, backWavePaint)
                canvas.drawPath(frontPath, frontWavePaint)
            }
        }

        // Thumb
        canvas.drawCircle(activeRight, cy, ringRadius, thumbRingPaint)
        canvas.drawCircle(activeRight, cy, thumbRadius, thumbFillPaint)
        canvas.drawCircle(activeRight, cy, thumbRadius, thumbBorderPaint)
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
            val distFromStart = x - startX
            val env = ((distFromStart / (10f * density)).coerceAtMost(1f)) *
                (((endX - x) / (10f * density)).coerceAtMost(1f))
            val y = cy - kotlin.math.abs(sin(distFromStart * freq - p)) * amp * env
            path.lineTo(x, y)
            x += step
        }
        path.lineTo(endX, cy)
    }
}
