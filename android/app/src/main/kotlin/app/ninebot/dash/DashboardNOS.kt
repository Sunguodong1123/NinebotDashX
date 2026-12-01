package app.ninebot.dash

import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import com.zyfzsi.ninebotdash.renderer.DashScreenProfile
import com.zyfzsi.ninebotdash.renderer.generated.drawNOSProgress
import kotlin.math.roundToInt

/** Dashboard effects painted behind the telemetry, and the fixed-artwork Firefly contour. */
internal class DashboardNOS {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)

    fun drawBackdrop(canvas: Canvas, intensity: Double, light: Boolean) {
        if (!intensity.isFinite() || intensity <= 0.0) return
        val bottom = screen.height.toFloat()
        val width = screen.width.toFloat()
        val saved = canvas.save()
        try {
            canvas.clipRect(0f, screen.topInset.toFloat(), width, bottom)
            screen.floatingKeepout?.let {
                canvas.clipOutRect(it.minX.toFloat(), it.minY.toFloat(), it.maxX.toFloat(), it.maxY.toFloat())
            }
            paint.style = Paint.Style.FILL
            paint.color = Color.WHITE
            paint.alpha = (intensity.coerceIn(0.0, 1.0) * (if (light) 0.78 else 1.0) * 255).roundToInt()
            paint.shader = floorGlow
            canvas.drawRect(0f, bottom - FLOOR_DEPTH, width, bottom, paint)
            paint.shader = sideGlow
            drawSide(canvas, 0f, 0.52f)
            drawSide(canvas, width, -0.52f)
        } finally {
            paint.shader = null
            paint.alpha = 255
            canvas.restoreToCount(saved)
        }
    }

    private fun drawSide(canvas: Canvas, edge: Float, horizontalScale: Float) {
        val saved = canvas.save()
        canvas.translate(edge, 418f)
        canvas.scale(horizontalScale, 1f)
        canvas.drawRect(0f, -SIDE_RADIUS, SIDE_RADIUS, SIDE_RADIUS, paint)
        canvas.restoreToCount(saved)
    }

    fun drawFireflyArc(canvas: Canvas, remaining: Int?, releasing: Boolean) {
        val percent = remaining?.coerceIn(0, 100) ?: return
        val ink = if (releasing) 0xffff6a89.toInt() else 0xffcca5ff.toInt()
        paint.style = Paint.Style.STROKE
        paint.strokeWidth = 3.2f
        paint.strokeCap = Paint.Cap.ROUND
        // The projected Firefly artwork uses the same dial centre and logo opening as iOS.
        drawNOSProgress(137.0, 403.0, 233.0..264.0, percent) { from, to, filled ->
            paint.color = ink
            paint.alpha = if (filled) 255 else 71
            canvas.drawArc(fireflyRing, from.toFloat(), (to - from).toFloat(), false, paint)
        }
        paint.style = Paint.Style.FILL
        paint.color = ink
        paint.typeface = nosFont
        paint.textAlign = Paint.Align.CENTER
        paint.textSize = 14f
        canvas.drawText("NOS $percent%", 269f, 388f, paint)
    }

    private companion object {
        val screen = DashScreenProfile.FIVE_INCH
        const val FLOOR_DEPTH = 116f
        const val SIDE_RADIUS = 286f
        val floorGlow = LinearGradient(
            0f, 480f, 0f, 480f - FLOOR_DEPTH,
            intArrayOf(0x7dde1039, 0x3bd80932, 0x0ebf042a, 0x00b30326),
            floatArrayOf(0f, 0.27f, 0.62f, 1f), Shader.TileMode.CLAMP
        )
        val sideGlow = RadialGradient(
            -10f, 0f, SIDE_RADIUS,
            intArrayOf(0x99f41944.toInt(), 0x5ee50d2c, 0x1cc00427, 0x00c00027),
            floatArrayOf(0f, 0.24f, 0.60f, 1f), Shader.TileMode.CLAMP
        )
        val fireflyRing = RectF(29f, 103f, 339f, 413f)
        val nosFont: Typeface = Typeface.create("sans-serif-black", Typeface.NORMAL)
    }
}
