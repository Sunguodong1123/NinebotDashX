// SPDX-License-Identifier: GPL-3.0-only

package com.zyfzsi.ninebotdash.renderer

import app.ninebot.dash.LivePowerDisplay
import com.zyfzsi.ninebotdash.renderer.generated.DashThemeContext
import com.zyfzsi.ninebotdash.renderer.generated.PowerValueText
import com.zyfzsi.ninebotdash.renderer.generated.mHy
import com.zyfzsi.ninebotdash.renderer.generated.mLine
import com.zyfzsi.ninebotdash.renderer.generated.mPx
import com.zyfzsi.ninebotdash.renderer.generated.mSp
import com.zyfzsi.ninebotdash.renderer.generated.mWx

internal fun splitPowerValue(
    watts: Double?, percentage: LivePowerDisplay?, compact: Boolean = true
): PowerValueText {
    val display = percentage ?: LivePowerDisplay.WATTS
    if (watts != null && watts.isFinite() && !display.percentage && compact) {
        val rounded = roundInt(watts)
        if (rounded >= 1000 || rounded <= -1000) {
            return PowerValueText(fmt1(rounded / 1000.0), "kW")
        }
    }
    return PowerValueText(display.integerValue(watts), display.unit)
}

internal fun drawCockpitNOS(
    canvas: DashCanvas, ctx: DashThemeContext, cx: Double, cy: Double,
    outerR: Double, start: Double, end: Double, navigationRect: DashRect?
) {
    val percent = iClamp(ctx.s.nosPercent ?: return, 0, 100)
    val m = ctx.metrics
    val releasing = ctx.s.nosReleasing
    val glow = if (releasing) dClamp(ctx.s.nosGlowIntensity, 0.0, 2.0) else 0.0
    val accent = if (releasing) rgba(255.0, 145.0, 155.0) else rgba(202.0, 165.0, 255.0)
    val radius = outerR + mPx(m, 9.0)
    val clipped = navigationRect != null && glow > 0.0
    if (navigationRect != null && clipped) {
        val mask = DashPath()
        mask.addRect(DashRect(0.0, 0.0, ctx.screen.width, ctx.screen.height))
        mask.addRect(navigationRect)
        canvas.save()
        canvas.clipPath(mask, evenOdd = true)
    }
    drawNOSProgress(start, end, null, percent) { from, to, filled ->
        if (filled && glow > 0.0) {
            canvas.drawArc(cx, cy, radius, from, to, rgba(255.0, 27.0, 55.0, glow * 0.22),
                           mLine(m, 17.0), DashLineCap.ROUND)
            canvas.drawArc(cx, cy, radius, from, to, rgba(255.0, 41.0, 68.0, glow * 0.42),
                           mLine(m, 10.0), DashLineCap.ROUND)
        }
        canvas.drawArc(cx, cy, radius, from, to, if (filled) accent else withAlpha(accent, 0.28),
                       mLine(m, 6.0), DashLineCap.ROUND)
    }
    canvas.drawText(
        text = "NOS ${percent}%", x = cx, y = cy + outerR * 0.68,
        size = mSp(m, 19.0), weight = DashFontWeight.HEAVY,
        color = accent, align = DashTextAlign.CENTER, monoDigits = true
    )
    if (clipped) canvas.restore()
}

internal fun drawCockpitNOSOnDial(canvas: DashCanvas, cx: Double, cy: Double, radius: Double) {
    if (!canvas.usesCenterNOSGlow) return
    val face = DashPath()
    face.addRoundedRect(DashRect(cx - radius, cy - radius, radius * 2, radius * 2), radius)
    canvas.save()
    canvas.clipPath(path = face)
    canvas.drawNOSBackdrop()
    canvas.restore()
}

internal fun drawCockpitNOSFlare(canvas: DashCanvas, ctx: DashThemeContext, work: DashRect, clip: DashRect) {
    val intensity = dClamp(ctx.s.nosGlowIntensity, 0.0, 2.0)
    if (canvas.usesCenterNOSGlow || !ctx.s.nosReleasing || intensity <= 0.0) return
    val m = ctx.metrics
    val depth = mHy(m, 116.0)
    val floor = DashRect(work.minX, work.maxY - depth, work.width, depth)
    canvas.save()
    canvas.clipRect(clip)
    canvas.fillLinearGradient(
        rect = floor, x1 = floor.midX, y1 = floor.maxY, x2 = floor.midX, y2 = floor.minY,
        colors = listOf(
            rgba(230.0, 11.0, 43.0, intensity * 0.48),
            rgba(202.0, 4.0, 29.0, intensity * 0.32),
            rgba(158.0, 1.0, 20.0, intensity * 0.10),
            rgba(124.0, 0.0, 15.0, 0.0)
        ), locations = listOf(0.0, 0.23, 0.68, 1.0)
    )
    val colors = listOf(
        rgba(255.0, 31.0, 64.0, intensity * 0.78),
        rgba(229.0, 6.0, 42.0, intensity * 0.40),
        rgba(176.0, 0.0, 19.0, 0.0)
    )
    val offset = mWx(m, 12.0)
    for (cx in listOf(work.minX + offset, work.maxX - offset)) {
        canvas.drawRadialGradient(
            cx = cx, cy = work.maxY - mHy(m, 24.0), radius = mPx(m, 172.0),
            colors = colors, locations = listOf(0.0, 0.40, 1.0)
        )
    }
    canvas.restore()
}
