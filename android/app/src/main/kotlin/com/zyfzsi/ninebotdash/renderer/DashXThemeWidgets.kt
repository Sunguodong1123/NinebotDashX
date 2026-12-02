// Adapted from NinebotDash v1.6.0 (4ed3b90), zyfzsi and contributors.
// SPDX-License-Identifier: GPL-3.0-only

package com.zyfzsi.ninebotdash.renderer

import com.zyfzsi.ninebotdash.core.battery.BatterySourceKind
import com.zyfzsi.ninebotdash.renderer.generated.DashThemeContext
import com.zyfzsi.ninebotdash.renderer.generated.DashThemePalette
import com.zyfzsi.ninebotdash.renderer.generated.SlotPlacement
import com.zyfzsi.ninebotdash.renderer.generated.mHy
import com.zyfzsi.ninebotdash.renderer.generated.mLine
import com.zyfzsi.ninebotdash.renderer.generated.mPx
import com.zyfzsi.ninebotdash.renderer.generated.mSp
import com.zyfzsi.ninebotdash.renderer.generated.mWx

private fun nosAccent(ctx: DashThemeContext, light: Boolean): DashColor =
    if (ctx.s.nosReleasing) {
        if (light) rgba(167.0, 20.0, 47.0) else rgba(255.0, 106.0, 137.0)
    } else {
        if (light) rgba(91.0, 49.0, 166.0) else rgba(202.0, 165.0, 255.0)
    }

private fun drawNOSLabel(
    canvas: DashCanvas, percent: Int, x: Double, y: Double,
    ctx: DashThemeContext, accent: DashColor, align: DashTextAlign
) {
    canvas.drawText(
        "NOS ${percent}%", x, y, mSp(ctx.metrics, 13.5), DashFontWeight.HEAVY,
        accent, align, monoDigits = true
    )
}

fun drawNOSProgress(
    start: Double, end: Double, gap: ClosedRange<Double>?, percent: Int,
    draw: (Double, Double, Boolean) -> Unit
) {
    val spans = if (gap == null) listOf(start..end)
        else listOf(start..gap.start, gap.endInclusive..end)
    val total = spans.sumOf { it.endInclusive - it.start }
    var fill = total * iClamp(percent, 0, 100) / 100.0
    for (span in spans) {
        draw(span.start, span.endInclusive, false)
        val covered = dMin(fill, span.endInclusive - span.start)
        if (covered > 0) {
            draw(span.start, span.start + covered, true)
            fill -= covered
        }
    }
}

fun drawNOSArc(
    canvas: DashCanvas, ctx: DashThemeContext, cx: Double, cy: Double, radius: Double,
    start: Double, end: Double, labelX: Double, labelY: Double,
    gap: ClosedRange<Double>? = null, strokeWidth: Double = 3.2
) {
    val percent = iClamp(ctx.s.nosPercent ?: return, 0, 100)
    val accent = nosAccent(ctx, light = false)
    val line = mLine(ctx.metrics, strokeWidth)
    drawNOSProgress(start, end, gap, percent) { from, to, filled ->
        canvas.drawArc(
            cx, cy, radius, from, to, if (filled) accent else withAlpha(accent, 0.28),
            line, DashLineCap.ROUND
        )
    }
    drawNOSLabel(canvas, percent, labelX, labelY, ctx, accent, DashTextAlign.CENTER)
}

fun drawNOSTrack(
    canvas: DashCanvas, ctx: DashThemeContext, x1: Double, y1: Double,
    x2: Double, y2: Double, labelX: Double, labelY: Double,
    align: DashTextAlign = DashTextAlign.CENTER, light: Boolean = false
) {
    val percent = iClamp(ctx.s.nosPercent ?: return, 0, 100)
    val accent = nosAccent(ctx, light)
    val line = mLine(ctx.metrics, 3.2)
    canvas.drawLine(x1, y1, x2, y2, withAlpha(accent, 0.28), line)
    if (percent > 0) {
        val fill = percent / 100.0
        canvas.drawLine(x1, y1, dLerp(x1, x2, fill), dLerp(y1, y2, fill), accent, line)
    }
    drawNOSLabel(canvas, percent, labelX, labelY, ctx, accent, align)
}

fun hasPriorityTirePressure(ctx: DashThemeContext): Boolean = ctx.s.tirePressure.hasSamples

fun tireVisibility(ctx: DashThemeContext): Double = if (hasPriorityTirePressure(ctx)) 1.0 else 0.0

fun drawTirePressureWidget(canvas: DashCanvas, rect: DashRect, ctx: DashThemeContext, pal: DashThemePalette) {
    if (!hasPriorityTirePressure(ctx) || rect.width < 56.0 || rect.height < 14.0) return
    val m = ctx.metrics
    val inline = rect.width >= mWx(m, 204.0) || rect.height < mHy(m, 34.0)
    val gap = if (inline) mWx(m, 8.0) else mHy(m, 2.0)
    val width = if (inline) (rect.width - gap) / 2.0 else rect.width
    val height = if (inline) rect.height else (rect.height - gap) / 2.0
    val scale = dMin(1.0, dMin(width / mWx(m, 104.0), height / mHy(m, 18.0)))
    val layoutWidth = dMin(width, mWx(m, 128.0) * scale)
    val unit = layoutWidth / 104.0
    val readings = ctx.s.tirePressure
    val wheels = listOf(
        Triple("F", readings.frontPressureBar, readings.frontTemperatureC),
        Triple("R", readings.rearPressureBar, readings.rearTemperatureC)
    )

    canvas.save()
    canvas.clipRect(rect)
    for ((index, wheel) in wheels.withIndex()) {
        val (axle, pressureBar, temperatureC) = wheel
        val x = rect.x + if (inline) index * (width + gap) else 0.0
        val cy = rect.y + (if (inline) 0.0 else index * (height + gap)) + height / 2.0
        val severity = tireAlertLevel(pressureBar, temperatureC)
        val temperatureSeverity = tireAlertLevel(null, temperatureC)
        val alert = tirePressureAlertColor(severity, pal, pal.accentPrimary)
        val pressure = pressureBar?.let(::fmt1) ?: "—"
        val temperature = (temperatureC?.let(::fmt0) ?: "—") + "°C"

        canvas.fillCircle(x + unit * 3.0, cy, mPx(m, 2.5) * scale, alert)
        canvas.drawText(
            axle, x + unit * 8.0, cy, mSp(m, 13.0) * scale,
            DashFontWeight.HEAVY, pal.textPrimary, DashTextAlign.LEFT
        )
        canvas.drawText(
            pressure, x + unit * 47.0, cy, mSp(m, 17.0) * scale, DashFontWeight.HEAVY,
            if (pressureBar == null || severity == 0) pal.textPrimary else alert,
            DashTextAlign.RIGHT, monoDigits = true
        )
        canvas.drawText(
            "bar", x + unit * 50.0, cy + mHy(m, 1.0) * scale, mSp(m, 11.0) * scale,
            DashFontWeight.BOLD, pal.textSecondary, DashTextAlign.LEFT
        )
        canvas.drawText(
            temperature, x + layoutWidth, cy, mSp(m, if (temperature.length > 4) 11.5 else 13.0) * scale,
            DashFontWeight.BOLD, tirePressureAlertColor(temperatureSeverity, pal, pal.textSecondary),
            DashTextAlign.RIGHT, monoDigits = true
        )
    }
    canvas.restore()
}

private fun tireAlertLevel(pressureBar: Double?, temperatureC: Double?): Int = when {
    (pressureBar != null && (pressureBar < 1.55 || pressureBar > 3.35)) ||
        (temperatureC != null && temperatureC >= 62.0) -> 2
    (pressureBar != null && (pressureBar < 1.85 || pressureBar > 3.10)) ||
        (temperatureC != null && temperatureC >= 52.0) -> 1
    else -> 0
}

private fun tirePressureAlertColor(severity: Int, pal: DashThemePalette, normal: DashColor): DashColor =
    when (severity) {
        2 -> pal.accentDanger
        1 -> pal.accentWarn
        else -> normal
    }

fun drawNavViewportWidget(canvas: DashCanvas, slot: SlotPlacement, slideOffsetX: Double) {
    if (!slot.isVisible) return
    canvas.save()
    try {
        canvas.clipRect(slot.rect)
        canvas.drawNavigationViewport(slot.rect.copy(x = slot.rect.x + slideOffsetX), slot.alpha)
    } finally {
        canvas.restore()
    }
}

internal fun batterySourceTag(source: BatterySourceKind, percent: Int?, voltage: Double?): String =
    when (source) {
        BatterySourceKind.SMART_BMS -> "BMS"
        BatterySourceKind.XIAOHA_BLE -> "小哈"
        BatterySourceKind.VOLTAGE_ESTIMATED -> "估算"
        BatterySourceKind.VEHICLE_BLE, BatterySourceKind.DEMO -> "电量"
        else -> if (percent == null && voltage != null) "电压" else "电量"
    }

internal fun gpsSourceLabel(accuracy: Double): String = "GPS ±${fmt0(dMax(1.0, accuracy))}m"

internal fun platformVoltageLabel(): String = "电池电压"

internal fun navHudDurationWeight(): DashFontWeight = DashFontWeight.HEAVY

@Suppress("UNUSED_PARAMETER")
internal fun cockpitNavigationMaskRect(slot: DashRect, slideOffsetX: Double): DashRect = slot
