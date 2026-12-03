package app.ninebot.dash

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot
import com.zyfzsi.ninebotdash.renderer.AndroidDashCanvas
import com.zyfzsi.ninebotdash.renderer.DashCanvas
import com.zyfzsi.ninebotdash.renderer.DashColor
import com.zyfzsi.ninebotdash.renderer.DashFontWeight
import com.zyfzsi.ninebotdash.renderer.DashRect
import com.zyfzsi.ninebotdash.renderer.DashTextAlign
import com.zyfzsi.ninebotdash.renderer.drawNOSTrack
import com.zyfzsi.ninebotdash.renderer.drawNavViewportWidget
import com.zyfzsi.ninebotdash.renderer.drawTirePressureWidget
import com.zyfzsi.ninebotdash.renderer.generated.DashThemeContext
import com.zyfzsi.ninebotdash.renderer.generated.DashThemePalette
import com.zyfzsi.ninebotdash.renderer.generated.PowerFXState
import com.zyfzsi.ninebotdash.renderer.generated.ReactiveThemeState
import com.zyfzsi.ninebotdash.renderer.generated.SlotPlacement
import com.zyfzsi.ninebotdash.renderer.generated.beginReactiveThemeFrame
import kotlin.math.roundToInt

internal class StoreThemeRenderer {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val oval = RectF()

    fun draw(
        themeId: String,
        theme: ThemeStore.Theme,
        canvas: DashCanvas,
        androidCanvas: Canvas,
        surface: AndroidDashCanvas,
        frame: TelemetrySnapshot,
        power: PowerFXState,
        reactive: ReactiveThemeState,
        hasNOSWallpaper: Boolean
    ) {
        val ctx = beginReactiveThemeFrame(themeId, canvas, reactive, power, frame)
        theme.vector?.let {
            VectorStoreThemeRenderer.draw(canvas, it, ctx, hasNOSWallpaper)
            return
        }
        canvas.fillRect(FRAME, theme.background)
        canvas.save()
        try {
            canvas.clipOutNinebotKeepouts()
            canvas.drawWallpaper()
            canvas.drawNOSBackdrop()
            for (layer in theme.layers) {
                when (layer.kind) {
                    ThemeStore.Kind.RECT -> canvas.fillRect(layer.rect, layer.color)
                    ThemeStore.Kind.ELLIPSE -> {
                        setOval(layer.rect)
                        paint.style = Paint.Style.FILL
                        paint.color = argb(layer.color)
                        androidCanvas.drawOval(oval, paint)
                    }
                    ThemeStore.Kind.ARC -> drawArc(androidCanvas, layer, ctx)
                    ThemeStore.Kind.PULSE -> drawPulse(androidCanvas, layer, frame.timestampMs)
                    ThemeStore.Kind.TEXT -> drawText(canvas, surface, layer, layer.text.orEmpty(), false)
                    ThemeStore.Kind.VALUE -> drawText(canvas, surface, layer, value(layer.key, ctx), true)
                    ThemeStore.Kind.TIRES -> drawTirePressureWidget(
                        canvas, layer.rect, ctx, storeTirePalette(theme.background, layer.color)
                    )
                    ThemeStore.Kind.NOS -> {
                        val r = layer.rect
                        drawNOSTrack(canvas, ctx, r.minX, r.maxY - 2, r.maxX, r.maxY - 2,
                            r.midX, r.midY - 2, light = !canvas.hasWallpaper && isLightStoreBackground(theme.background))
                    }
                    ThemeStore.Kind.NAVIGATION -> {
                        val alpha = ctx.fx.navMix * layer.color.a
                        drawNavViewportWidget(canvas, SlotPlacement(layer.rect, alpha, 1.0), 0.0)
                    }
                }
            }
        } finally {
            canvas.restore()
        }
    }

    private fun drawArc(canvas: Canvas, layer: ThemeStore.Layer, ctx: DashThemeContext) {
        setOval(layer.rect)
        paint.style = Paint.Style.STROKE
        paint.strokeWidth = layer.stroke.toFloat()
        val start = layer.start.toFloat()
        val sweep = layer.sweep.toFloat()
        val fraction = when (layer.key) {
            "speed" -> ctx.s.speedKmh / ctx.s.maxScaleKmh
            "battery" -> (ctx.battery.percent ?: 0) / 100.0
            else -> null
        }
        if (fraction != null) {
            paint.color = argb(layer.color, 0.25)
            canvas.drawArc(oval, start, sweep, false, paint)
        }
        paint.color = argb(layer.color)
        canvas.drawArc(oval, start, sweep * (fraction ?: 1.0).coerceIn(0.0, 1.0).toFloat(), false, paint)
    }

    private fun drawPulse(canvas: Canvas, layer: ThemeStore.Layer, uptime: Long) {
        val phase = uptime / 1000.0 % layer.period / layer.period
        val shrink = (1 - phase) * 0.125
        setOval(layer.rect.insetBy(layer.rect.width * shrink, layer.rect.height * shrink))
        paint.style = Paint.Style.STROKE
        paint.strokeWidth = layer.stroke.toFloat()
        paint.color = argb(layer.color, (1 - phase) * (1 - phase))
        canvas.drawOval(oval, paint)
    }

    private fun drawText(
        canvas: DashCanvas, surface: AndroidDashCanvas, layer: ThemeStore.Layer,
        text: String, value: Boolean
    ) {
        val rect = layer.rect
        val x = when (layer.align) {
            DashTextAlign.LEFT -> rect.minX
            DashTextAlign.CENTER -> rect.midX
            DashTextAlign.RIGHT -> rect.maxX
        }
        val weight = if (value) DashFontWeight.HEAVY else DashFontWeight.BOLD
        val size = surface.fittingTextSize(text, minOf(layer.size, rect.height), weight, value, rect.width)
        canvas.drawText(text, x, rect.midY, size, weight, layer.color, layer.align, monoDigits = value)
    }

    private fun value(key: String?, ctx: DashThemeContext): String {
        val s = ctx.s
        return when (key) {
            "speed" -> Ride.fmt("%.0f", s.speedKmh)
            "speedUnit" -> "km/h"
            "power" -> s.vehiclePowerWatts?.let { "${s.powerDisplay.integerValue(it)} ${s.powerDisplay.unit}" }
                ?: if (s.longitudinalG == 0.0) "0.00 G" else Ride.fmt("%+.2f G", s.longitudinalG)
            "duration" -> s.formattedDuration
            "distance" -> Ride.fmt("%.1f km", s.tripDistanceKm)
            "battery" -> ctx.battery.percentText
            "maxSpeed" -> Ride.fmt("%.1f km/h", s.maxSpeedKmh)
            "averageSpeed" -> Ride.fmt("%.1f km/h", s.avgSpeedKmh)
            "range" -> s.vehicleRangeKm?.let { Ride.fmt("%.1f km", it) } ?: "—"
            "voltage" -> ctx.battery.voltageText ?: "—"
            "heading" -> if (s.hasHeading) "${s.compassLabel} ${s.headingDegrees.roundToInt().mod(360)}°" else "—"
            else -> ""
        }
    }

    private fun setOval(rect: DashRect) {
        oval.set(rect.minX.toFloat(), rect.minY.toFloat(), rect.maxX.toFloat(), rect.maxY.toFloat())
    }

    private fun argb(color: DashColor, opacity: Double = 1.0): Int = android.graphics.Color.argb(
        (color.a * opacity * 255).roundToInt(), color.r.toInt(), color.g.toInt(), color.b.toInt()
    )

    private companion object {
        val FRAME = DashRect(0.0, 0.0, 848.0, 480.0)
    }
}

private fun isLightStoreBackground(color: DashColor): Boolean = color.r * .213 + color.g * .715 + color.b * .072 >= 150

internal fun storeTirePalette(bg: DashColor, ink: DashColor): DashThemePalette {
    val light = isLightStoreBackground(bg)
    return DashThemePalette(!light, bg, bg, bg, ink, ink, ink, ink, ink, ink,
        if (light) DashColor(141.0, 68.0, 0.0) else DashColor(255.0, 186.0, 80.0),
        if (light) DashColor(174.0, 22.0, 46.0) else DashColor(255.0, 101.0, 118.0),
        ink)
}
