package com.zyfzsi.ninebotdash.renderer

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import kotlin.math.roundToInt

/** Samples the composed software frame just before the glyph is painted. */
class AdaptiveTextContrast(private val frame: Bitmap) {
    private val matrix = Matrix()
    private val bounds = RectF()

    @Suppress("DEPRECATION")
    fun drawEdge(
        canvas: Canvas, paint: Paint, text: String, x: Float, baseline: Float,
        left: Float, top: Float, right: Float, bottom: Float, ink: Int,
        localSize: Float, adjustFill: Boolean
    ): Int {
        val alpha = Color.alpha(ink)
        if (alpha == 0) return ink
        canvas.getMatrix(matrix)
        val scale = matrix.mapRadius(1f)
        if (scale <= 0f || !scale.isFinite()) return ink
        bounds.set(left, top, right, bottom)
        matrix.mapRect(bounds)

        var darkest = 255
        var brightest = 0
        for (row in 1..3) {
            val py = (bounds.top + bounds.height() * row / 4f).toInt().coerceIn(0, frame.height - 1)
            for (column in 1..3) {
                val px = (bounds.left + bounds.width() * column / 4f).toInt().coerceIn(0, frame.width - 1)
                val background = luminance(frame.getPixel(px, py))
                darkest = minOf(darkest, background)
                brightest = maxOf(brightest, background)
            }
        }
        val size = localSize * scale
        val small = size <= 18f
        val fill = if (adjustFill) adaptFill(ink, darkest, brightest, small) else ink
        val lightInk = luminance(fill) >= 128
        val risk = edgeRisk(lightInk, darkest, brightest)
        val edgeWidth = (size * 0.05f).coerceIn(0.95f, 2.35f) + risk * if (small) 0.85f else 1.15f
        val edgeAlpha = (alpha * (0.72f + 0.24f * risk)).roundToInt()
        val edge = if (lightInk) 0 else 255
        val originalStyle = paint.style
        val originalWidth = paint.strokeWidth
        val originalColor = paint.color
        val originalJoin = paint.strokeJoin
        paint.style = Paint.Style.STROKE
        paint.strokeWidth = edgeWidth / scale
        paint.strokeJoin = Paint.Join.ROUND
        paint.color = Color.argb(edgeAlpha, edge, edge, edge)
        paint.clearShadowLayer()
        canvas.drawText(text, x, baseline, paint)
        paint.color = originalColor
        paint.style = originalStyle
        paint.strokeWidth = originalWidth
        paint.strokeJoin = originalJoin

        return fill
    }

    private fun adaptFill(ink: Int, darkest: Int, brightest: Int, small: Boolean): Int {
        val red = Color.red(ink)
        val green = Color.green(ink)
        val blue = Color.blue(ink)
        // Keep colored alerts and other theme accents intact.
        if (maxOf(red, green, blue) - minOf(red, green, blue) > 70) return ink

        val lightInk = luminance(ink) >= 128
        val samePolarity = if (lightInk) 255 else 0
        val boost = if (small) 0.22f + 0.42f * edgeRisk(lightInk, darkest, brightest) else 0f

        // Change the solid fill only when every sample is close to the ink polarity.
        // A mixed background keeps the original polarity and uses the contrasting edge.
        val matching = if (lightInk) darkest else 255 - brightest
        val blend = ((matching - 188) / 37f).coerceIn(0f, 1f)
        val reversal = blend * blend * (3f - 2f * blend)
        fun adjusted(channel: Int): Int {
            val boosted = channel + (samePolarity - channel) * boost
            return (boosted + (255 - samePolarity - boosted) * reversal).roundToInt()
        }
        return Color.argb(Color.alpha(ink), adjusted(red), adjusted(green), adjusted(blue))
    }

    private fun edgeRisk(lightInk: Boolean, darkest: Int, brightest: Int): Float {
        val adverse = if (lightInk) brightest else 255 - darkest
        return ((adverse - 75) / 150f).coerceIn(0f, 1f)
    }

    private fun luminance(argb: Int): Int =
        (54 * Color.red(argb) + 183 * Color.green(argb) + 19 * Color.blue(argb)) / 256
}
