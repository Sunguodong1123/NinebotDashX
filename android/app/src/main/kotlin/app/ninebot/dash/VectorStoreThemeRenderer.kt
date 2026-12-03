package app.ninebot.dash

import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySource
import com.zyfzsi.ninebotdash.renderer.DashCanvas
import com.zyfzsi.ninebotdash.renderer.DashColor
import com.zyfzsi.ninebotdash.renderer.DashFontWeight
import com.zyfzsi.ninebotdash.renderer.DashLineCap
import com.zyfzsi.ninebotdash.renderer.DashLineJoin
import com.zyfzsi.ninebotdash.renderer.DashRect
import com.zyfzsi.ninebotdash.renderer.DashTextAlign
import com.zyfzsi.ninebotdash.renderer.KeepoutAnchor
import com.zyfzsi.ninebotdash.renderer.drawNOSArc
import com.zyfzsi.ninebotdash.renderer.drawNOSTrack
import com.zyfzsi.ninebotdash.renderer.drawNavViewportWidget
import com.zyfzsi.ninebotdash.renderer.drawTirePressureWidget
import com.zyfzsi.ninebotdash.renderer.fmt0
import com.zyfzsi.ninebotdash.renderer.fmt1
import com.zyfzsi.ninebotdash.renderer.fmt2
import com.zyfzsi.ninebotdash.renderer.fmtSigned2
import com.zyfzsi.ninebotdash.renderer.generated.DashThemeContext
import com.zyfzsi.ninebotdash.renderer.generated.ResponsiveStage
import com.zyfzsi.ninebotdash.renderer.generated.UpperLayoutPolicy
import com.zyfzsi.ninebotdash.renderer.generated.resolveResponsiveStage
import com.zyfzsi.ninebotdash.renderer.mixColor
import com.zyfzsi.ninebotdash.renderer.splitPowerValue
import com.zyfzsi.ninebotdash.renderer.withAlpha
import kotlin.math.abs

/** Render downloaded scenes into the same software frame used by built-in themes. */
internal object VectorStoreThemeRenderer {
    private const val DESIGN_WIDTH = 848.0
    private const val DESIGN_HEIGHT = 480.0
    private const val DESIGN_TOP = 48.0
    private val BLACK = DashColor(0.0, 0.0, 0.0)
    private val WHITE = DashColor(255.0, 255.0, 255.0)
    private val NOS_LABEL = DashColor(247.0, 251.0, 255.0)
    private val NOS_TRACK = DashColor(22.0, 32.0, 44.0)
    private val TIRE_WARNING = DashColor(255.0, 180.0, 85.0)
    private val TIRE_DANGER = DashColor(255.0, 71.0, 85.0)
    private val DESIGN_FRAME = DashRect(0.0, 0.0, DESIGN_WIDTH, DESIGN_HEIGHT)

    fun draw(canvas: DashCanvas, theme: VectorStoreTheme, ctx: DashThemeContext, hasNOSWallpaper: Boolean = false) {
        val stage = resolveResponsiveStage(ctx, UpperLayoutPolicy.SWAP_UPPER_LEFT_WIDGET)
        val work = stage.workRect
        val lowerCard = ctx.screen.floatingAnchor == KeepoutAnchor.BOTTOM_LEFT ||
            ctx.screen.floatingAnchor == KeepoutAnchor.BOTTOM_RIGHT
        val left = if (lowerCard) stage.lowerLeftSlot.rect.minX else work.minX
        val right = if (lowerCard) stage.lowerRightSlot.rect.maxX else work.maxX
        val sx = (right - left) / DESIGN_WIDTH
        val sy = work.height / (DESIGN_HEIGHT - DESIGN_TOP)
        if (sx <= 0 || sy <= 0) return
        val screen = ctx.screen
        val bounds = DashRect(0.0, 0.0, screen.width, screen.height)
        val authoredBackdrop = theme.schema == 3
        val frame = Frame(canvas, theme, ctx, stage, left, sx, hasNOSWallpaper)
        canvas.fillRect(bounds, BLACK)
        canvas.save()
        try {
            if (authoredBackdrop) {
                // The OEM status row stays clear, while the theme's lighting follows its own artwork.
                canvas.save()
                try {
                    canvas.clipRect(DashRect(0.0, screen.topInset, screen.width, screen.height - screen.topInset))
                    if (canvas.hasWallpaper) canvas.drawWallpaper()
                    canvas.scale(screen.width / DESIGN_WIDTH, screen.height / DESIGN_HEIGHT)
                    frame.replay(theme.background)
                } finally {
                    canvas.restore()
                }
            }
            canvas.clipOutNinebotKeepouts()
            if (!authoredBackdrop) {
                if (canvas.hasWallpaper) {
                    canvas.drawWallpaper()
                } else if (theme.background.isNotEmpty()) {
                    canvas.save()
                    try {
                        canvas.scale(screen.width / DESIGN_WIDTH, screen.height / DESIGN_HEIGHT)
                        frame.replay(theme.background)
                    } finally {
                        canvas.restore()
                    }
                }
                canvas.drawNOSBackdrop()
            }
            canvas.save()
            try {
                canvas.translate(left, work.y - DESIGN_TOP * sy)
                canvas.scale(sx, sy)
                frame.replay(theme.layers)
            } finally {
                canvas.restore()
            }
            if (theme.navigation) {
                val viewport = theme.navigationFrame
                if (viewport == null) {
                    drawNavViewportWidget(canvas, stage.navSlot, stage.navSlideOffsetX)
                } else {
                    val translated = viewport.copy(x = viewport.x + stage.navSlideOffsetX)
                    drawNavViewportWidget(canvas, stage.navSlot.copy(rect = translated), 0.0)
                }
            }
        } finally {
            canvas.restore()
        }
    }

    private class Frame(
        val canvas: DashCanvas,
        val theme: VectorStoreTheme,
        val ctx: DashThemeContext,
        val stage: ResponsiveStage,
        val left: Double,
        val sx: Double,
        hasNOSWallpaper: Boolean
    ) {
        private val s = ctx.s
        private val nosPulse = if (s.nosReleasing && !hasNOSWallpaper) s.nosGlowIntensity.coerceIn(0.0, 1.0) else 0.0
        private val splitLoad by lazy(LazyThreadSafetyMode.NONE, ::currentLoad)
        private val hasSpeed = s.speedKmh >= 0 && s.speedKmh.isFinite() && (
            s.isSimulated || s.telemetrySource == TelemetrySource.DEMO ||
                if (s.telemetrySource == TelemetrySource.GPS_IMU) s.hasGPSFix else s.bleConnected
            )

        fun replay(ops: List<VectorStoreTheme.Op>) {
            for (op in ops) {
                when (op) {
                    is VectorStoreTheme.Rect -> canvas.fillRect(op.frame, op.color)
                    is VectorStoreTheme.FillPath -> canvas.fillPath(theme.paths[op.path], color(op.paint))
                    is VectorStoreTheme.StrokePath -> canvas.strokePath(theme.paths[op.path], op.color, op.width,
                        DashLineCap.ROUND, DashLineJoin.ROUND)
                    is VectorStoreTheme.Circle -> canvas.fillCircle(op.x, op.y, op.radius, op.color)
                    is VectorStoreTheme.Line -> canvas.drawLine(op.x1, op.y1, op.x2, op.y2, color(op.paint), op.width)
                    is VectorStoreTheme.Text -> text(op.text, op.style)
                    is VectorStoreTheme.Reading -> reading(op)
                    is VectorStoreTheme.Speed -> speed(op)
                    is VectorStoreTheme.Power -> power(op)
                    is VectorStoreTheme.Portrait -> portrait(op)
                    is VectorStoreTheme.Tires -> drawTirePressureWidget(canvas, op.frame, ctx,
                        storeTirePalette(BLACK, op.color))
                    is VectorStoreTheme.NosTrack -> drawNOSTrack(canvas, ctx, op.x1, op.y1, op.x2, op.y2,
                        op.labelX, op.labelY)
                    is VectorStoreTheme.NosArc -> drawNOSArc(canvas, ctx, op.cx, op.cy, op.radius, op.start, op.end,
                        op.labelX, op.labelY)
                    is VectorStoreTheme.PaintLinear -> linear(op)
                    is VectorStoreTheme.PaintRadial -> radial(op)
                    is VectorStoreTheme.PaintStroke -> canvas.strokePath(theme.paths[op.path], color(op.color), op.width,
                        DashLineCap.ROUND, DashLineJoin.ROUND)
                    is VectorStoreTheme.NosBar -> nosBar(op)
                    is VectorStoreTheme.BatteryBar -> ctx.battery.percent?.let { batteryBar(op, it) }
                }
            }
        }

        private fun color(paint: VectorStoreTheme.Paint): DashColor {
            val load = when (paint.signal) {
                VectorStoreTheme.Signal.DRIVE -> ctx.fx.loadOutFrac
                VectorStoreTheme.Signal.REGEN -> ctx.fx.loadRegenFrac
                null -> return paint.color
            }
            return if (load > paint.threshold) paint.active else paint.color
        }

        private fun color(paint: VectorStoreTheme.PaintColor): DashColor {
            val base = if ((s.vehiclePowerWatts ?: 0.0) < 0.0) paint.regen else paint.normal
            return mixColor(base, paint.nos, nosPulse)
        }

        private fun linear(op: VectorStoreTheme.PaintLinear) {
            canvas.save()
            try {
                canvas.clipPath(theme.paths[op.path])
                canvas.fillLinearGradient(DESIGN_FRAME, op.x1, op.y1, op.x2, op.y2,
                    op.stops.map { color(it.color) }, op.stops.map { it.position })
            } finally {
                canvas.restore()
            }
        }

        private fun radial(op: VectorStoreTheme.PaintRadial) {
            canvas.save()
            try {
                canvas.clipPath(theme.paths[op.path])
                canvas.translate(op.cx, op.cy)
                canvas.scale(op.rx, op.ry)
                canvas.drawRadialGradient(0.0, 0.0, 1.0, op.stops.map { color(it.color) },
                    op.stops.map { it.position })
            } finally {
                canvas.restore()
            }
        }

        private fun nosBar(op: VectorStoreTheme.NosBar) {
            val percent = s.nosPercent ?: return
            val fill = mixColor(op.base, op.active, nosPulse)
            val label = mixColor(NOS_LABEL, op.active, nosPulse)
            text("NOS", op.labelX, op.labelY, op.labelSize, label, DashTextAlign.LEFT, 0.0)
            val box = op.frame
            val radius = minOf(1.5, box.width / 2, box.height / 2)
            canvas.drawPill(box, NOS_TRACK, NOS_TRACK, radius)
            val width = box.width * percent.coerceIn(0, 100) / 100
            if (width <= 0) return
            val progress = box.copy(width = width)
            val halo = DashRect(box.x - 2, box.y - 2, width + 4, box.height + 4)
            val shimmer = withAlpha(fill, 0.19 + 0.15 * nosPulse)
            canvas.drawPill(halo, shimmer, shimmer, 2.0)
            val core = mixColor(fill, WHITE, 0.68)
            val edge = mixColor(fill, BLACK, 0.26)
            canvas.fillLinearGradient(progress, progress.x, progress.minY, progress.x, progress.maxY,
                listOf(edge, core, edge), listOf(0.0, 0.38, 1.0))
        }

        private fun batteryBar(op: VectorStoreTheme.BatteryBar, percent: Int) {
            val box = op.frame
            val radius = minOf(box.width, box.height) / 2
            canvas.drawPill(box, op.active, op.active, radius)
            val width = box.width * percent.coerceIn(0, 100) / 100
            if (width > 0) canvas.drawPill(box.copy(width = width), op.base, op.base, minOf(radius, width / 2))
        }

        private fun reading(op: VectorStoreTheme.Reading) {
            val tires = s.tirePressure
            val value = when (op.key) {
                VectorStoreTheme.Value.DURATION -> s.formattedDuration
                VectorStoreTheme.Value.PEAK -> peak()
                VectorStoreTheme.Value.PEAK_KM -> peak() + " km/h"
                VectorStoreTheme.Value.DISTANCE -> fmt1(s.tripDistanceKm) + " km"
                VectorStoreTheme.Value.VOLTAGE -> ctx.battery.voltageText ?: return
                VectorStoreTheme.Value.LOAD_LABEL -> if (ctx.fx.powerMix > 0.5) "功率" else "纵向 G"
                VectorStoreTheme.Value.POWER_SIGN -> splitLoad.sign ?: return
                VectorStoreTheme.Value.POWER_NUMBER -> splitLoad.number
                VectorStoreTheme.Value.POWER_UNIT -> splitLoad.unit
                VectorStoreTheme.Value.POWER_CAPTION -> splitLoad.caption
                VectorStoreTheme.Value.BATTERY_PERCENT -> ctx.battery.percent?.let { "$it%" }
                    ?: ctx.battery.voltageText ?: "—"
                VectorStoreTheme.Value.RANGE -> s.vehicleRangeKm?.let { fmt1(it) + " km" } ?: "—"
                VectorStoreTheme.Value.FRONT_PRESSURE -> tires.frontPressureBar?.let { fmt1(it) + " bar" } ?: "—"
                VectorStoreTheme.Value.FRONT_TEMPERATURE -> tires.frontTemperatureC?.let { fmt0(it) + " °C" } ?: "—"
                VectorStoreTheme.Value.REAR_PRESSURE -> tires.rearPressureBar?.let { fmt1(it) + " bar" } ?: "—"
                VectorStoreTheme.Value.REAR_TEMPERATURE -> tires.rearTemperatureC?.let { fmt0(it) + " °C" } ?: "—"
            }
            val fit = if (op.fitWidth > 0) op.fitWidth / (value.length * op.lengthScale + op.padding)
                      else op.style.size
            val style = op.style
            val y = style.y + (op.navYOffset ?: 0.0) * stage.navMixEase
            text(value, style.x, y, minOf(style.size, fit), valueColor(op.key, style.color), style.align, style.skew)
        }

        private data class Load(val sign: String?, val number: String, val unit: String, val caption: String)

        private fun currentLoad(): Load {
            val watts = s.vehiclePowerWatts
            if (watts != null && watts.isFinite()) {
                val parts = splitPowerValue(watts, s.powerDisplay, compact = false)
                val negative = parts.value.startsWith('-')
                val number = parts.value.removePrefix("-")
                val sign = if (number == "0") null else if (negative) "−" else "+"
                return Load(sign, number, parts.unit, "POWER ${parts.unit}")
            }
            val g = s.longitudinalG
            if (!g.isFinite() || abs(g) < 0.03) return Load(null, "0.00", "G", "纵向 G")
            return Load(if (g < 0) "−" else "+", fmt2(abs(g)), "G", if (g < 0) "减速 G" else "加速 G")
        }

        private fun valueColor(key: VectorStoreTheme.Value, fallback: DashColor): DashColor {
            val tires = s.tirePressure
            val level = when (key) {
                VectorStoreTheme.Value.FRONT_PRESSURE -> Ride.TireReadings.alertLevel(
                    tires.frontPressureBar ?: return fallback, tires.frontTemperatureC ?: Double.NaN)
                VectorStoreTheme.Value.REAR_PRESSURE -> Ride.TireReadings.alertLevel(
                    tires.rearPressureBar ?: return fallback, tires.rearTemperatureC ?: Double.NaN)
                VectorStoreTheme.Value.FRONT_TEMPERATURE ->
                    Ride.TireReadings.alertLevel(Double.NaN, tires.frontTemperatureC ?: Double.NaN)
                VectorStoreTheme.Value.REAR_TEMPERATURE ->
                    Ride.TireReadings.alertLevel(Double.NaN, tires.rearTemperatureC ?: Double.NaN)
                else -> return fallback
            }
            return when (level) {
                2 -> TIRE_DANGER
                1 -> TIRE_WARNING
                else -> fallback
            }
        }

        private fun peak(): String {
            val peak = if (hasSpeed) maxOf(s.maxSpeedKmh, s.speedKmh) else s.maxSpeedKmh
            return if (peak > 0 || (hasSpeed && peak == 0.0)) fmt1(peak) else "--"
        }

        private fun text(value: String, style: VectorStoreTheme.TextStyle, size: Double = style.size) {
            text(value, style.x, style.y, size, style.color, style.align, style.skew)
        }

        private fun text(value: String, x: Double, y: Double, size: Double, color: DashColor, align: DashTextAlign, skew: Double) {
            if (value.isEmpty() || size < 0.1) return
            canvas.drawText(value, x, y, size, DashFontWeight.HEAVY, color, align, monoDigits = true, skew = skew)
        }

        private fun speed(op: VectorStoreTheme.Speed) {
            val value = if (hasSpeed) fmt0(s.speedKmh) else "--"
            val dock = stage.navSlot.rect
            val start = if (stage.navDockedLeft) maxOf(op.box.minX, (dock.maxX - left) / sx + op.leftGap)
                        else op.box.minX
            val end = if (stage.navDockedLeft) op.box.maxX
                      else minOf(op.box.maxX, (dock.minX - left) / sx - op.rightGap)
            if (end <= start) return
            val span = op.advance * (value.length - 1) + op.tail
            val digitScale = minOf((end - start) / span, op.box.height / 100 * op.stretch)
            var x = (start + end - span * digitScale) * 0.5
            for (digit in value) {
                canvas.save()
                try {
                    canvas.translate(x, op.box.y)
                    canvas.scale(digitScale, op.box.height / 100)
                    if (digit in '0'..'9') canvas.fillPath(theme.paths[op.digits[digit - '0']], op.color)
                    else canvas.fillRect(DashRect(12.0, 45.0, 65.0, 12.0), op.color)
                } finally {
                    canvas.restore()
                }
                x += digitScale * op.advance
            }
        }

        private fun power(op: VectorStoreTheme.Power) {
            val mix = ctx.fx.powerMix
            if (mix > 0.01) {
                val watts = s.vehiclePowerWatts ?: ctx.fx.lastValidPowerWatts
                val power = splitPowerValue(watts, s.powerDisplay, compact = false)
                val sign = if (watts > 0 && power.value != "0") "+" else ""
                val value = sign + power.value + " " + power.unit
                text(value, op.x, op.y, minOf(op.size, op.size * 6 / value.length),
                    withAlpha(op.color, mix), DashTextAlign.CENTER, op.skew)
            }
            if (mix < 0.99) {
                val g = s.longitudinalG
                val value = if (abs(g) < 0.005) "0.00 G" else fmtSigned2(g) + " G"
                text(value, op.x, op.y, op.size * 0.86, withAlpha(op.color, 1 - mix), DashTextAlign.CENTER, op.skew)
            }
        }

        private fun portrait(op: VectorStoreTheme.Portrait) {
            val alpha = stage.upperAltSlot.alpha
            if (alpha <= 0.01) return
            canvas.save()
            try {
                if (!stage.navDockedLeft) canvas.translate(op.rightShift, 0.0)
                for (ink in op.inks) canvas.fillPath(theme.paths[ink.path], withAlpha(ink.color, alpha))
            } finally {
                canvas.restore()
            }
        }
    }
}
