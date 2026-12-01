// Adapted from zyfzsi/NinebotDash v1.5.2, commit 6f69fda.
// Original source: https://github.com/zyfzsi/NinebotDash
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

// MARK: - Theme 3: Daylight Clean (Cross-Platform Theme Source)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.

func drawDaylightCleanTheme(canvas: NinebotThemeCanvas, powerFX: PowerFXState, s: NinebotThemeTelemetry) {
    let w = DASH_WIDTH
    let h = DASH_HEIGHT

    canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: w, height: h), color: rgba(244.0, 246.0, 250.0))

    // Clean white top strip (x: 0..848, y: 0..48): 100% CLEAR
    canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: w, height: 48.0), color: rgba(255.0, 255.0, 255.0))
    canvas.drawLine(x1: 0.0, y1: 49.0, x2: 610.0, y2: 49.0, color: rgba(210.0, 218.0, 230.0), width: 1.5)

    // Left Cards
    let l1 = DashRect(x: 20.0, y: 62.0, width: 196.0, height: 157.0)
    drawDayMetricCard(canvas: canvas, rect: l1, title: "本次里程", value: fmt2(s.tripDistanceKm), unit: "km", accent: rgba(0.0, 102.0, 255.0))
    let l2 = DashRect(x: 20.0, y: 233.0, width: 196.0, height: 157.0)
    drawDayMetricCard(canvas: canvas, rect: l2, title: s.rideDurationLabel, value: s.formattedDuration, unit: s.tripDurationSec >= 3600.0 ? "h:min:sec" : "min:sec", accent: rgba(16.0, 160.0, 95.0))

    // Center Speed Hero
    let centerCard = DashRect(x: 230.0, y: 62.0, width: 368.0, height: 328.0)
    canvas.drawSolidCard(rect: centerCard, fill: rgba(255.0, 255.0, 255.0), stroke: rgba(215.0, 222.0, 235.0), radius: 22.0)

    drawSubTopStatusPill(
        canvas: canvas,
        rect: DashRect(x: centerCard.minX + 54.0, y: centerCard.minY + 14.0, width: centerCard.width - 108.0, height: 26.0),
        s: s, darkStyle: false
    )

    let speedInt = roundInt(s.speedKmh)
    let speedAccent = s.speedKmh >= 60.0 ? rgba(225.0, 45.0, 55.0) : rgba(0.0, 102.0, 255.0)
    canvas.drawText(
        text: "\(speedInt)", x: centerCard.midX, y: centerCard.minY + 144.0,
        size: 162.0, weight: DashFontWeight.heavy, color: rgba(12.0, 18.0, 30.0),
        align: DashTextAlign.center, monoDigits: true
    )
    canvas.drawText(
        text: "KM/H", x: centerCard.midX, y: centerCard.minY + 240.0,
        size: 22.0, weight: DashFontWeight.heavy, color: speedAccent, align: DashTextAlign.center
    )

    let progRect = DashRect(x: centerCard.minX + 26.0, y: centerCard.maxY - 52.0, width: centerCard.width - 52.0, height: 18.0)
    canvas.drawPill(rect: progRect, fill: rgba(230.0, 236.0, 245.0), stroke: rgba(205.0, 214.0, 228.0), radius: 9.0)
    let fillFrac = dClamp(s.speedKmh / dMax(1.0, s.maxScaleKmh), 0.0, 1.0)
    if fillFrac > 0.01 {
        let litRect = DashRect(x: progRect.minX, y: progRect.minY, width: dMax(18.0, progRect.width * fillFrac), height: progRect.height)
        canvas.drawPill(rect: litRect, fill: speedAccent, stroke: speedAccent, radius: 9.0)
    }

    let maxS = toInt(s.maxScaleKmh)
    let stepS = iMax(10, maxS / 4)
    var v = 0
    while v <= maxS {
        let fracTick = toDouble(v) / toDouble(iMax(1, maxS))
        let tx = progRect.minX + progRect.width * fracTick
        canvas.drawText(
            text: "\(v)", x: tx, y: centerCard.maxY - 20.0,
            size: 12.0, weight: DashFontWeight.bold, color: rgba(110.0, 125.0, 148.0),
            align: DashTextAlign.center, monoDigits: true
        )
        v += stepS
    }

    // Bottom-Right Compact Dual-Stat Card
    let brCard = DashRect(x: 614.0, y: 274.0, width: 214.0, height: 116.0)
    canvas.drawSolidCard(rect: brCard, fill: rgba(255.0, 255.0, 255.0), stroke: rgba(215.0, 222.0, 235.0), radius: 18.0)

    canvas.drawText(
        text: "极速", x: brCard.minX + 16.0, y: brCard.minY + 22.0,
        size: 14.0, weight: DashFontWeight.bold, color: rgba(75.0, 88.0, 108.0), align: DashTextAlign.left
    )
    canvas.drawText(
        text: "\(fmt1(s.maxSpeedKmh)) km/h", x: brCard.maxX - 16.0, y: brCard.minY + 22.0,
        size: 18.0, weight: DashFontWeight.heavy, color: rgba(235.0, 105.0, 15.0),
        align: DashTextAlign.right, monoDigits: true
    )

    canvas.drawLine(
        x1: brCard.minX + 16.0, y1: brCard.minY + 40.0,
        x2: brCard.maxX - 16.0, y2: brCard.minY + 40.0,
        color: rgba(225.0, 232.0, 242.0), width: 1.2
    )

    let dr = computePowerReading(state: powerFX, s: s)
    let dAccent = powerAccent(dr, dark: false)
    let dayLabel = dr.isOutput ? dr.level.tag : (dr.isRegen ? "回收" : "功率")
    canvas.drawText(
        text: dayLabel, x: brCard.minX + 16.0, y: brCard.minY + 62.0,
        size: 15.0, weight: DashFontWeight.heavy,
        color: dr.isOutput ? dAccent : rgba(75.0, 88.0, 108.0), align: DashTextAlign.left
    )
    let parts = splitPowerValue(dr.watts)
    canvas.drawText(
        text: parts.unit, x: brCard.maxX - 16.0, y: brCard.minY + 66.0,
        size: 14.0, weight: DashFontWeight.heavy, color: dAccent, align: DashTextAlign.right
    )
    let unitOffset = parts.unit == "kW" ? 24.0 : 16.0
    canvas.drawText(
        text: parts.value, x: brCard.maxX - 16.0 - unitOffset, y: brCard.minY + 62.0,
        size: 26.0 + 6.0 * dr.outputFrac, weight: DashFontWeight.heavy,
        color: dr.isRegen ? powerRegenColor(dark: false) : rgba(12.0, 18.0, 30.0),
        align: DashTextAlign.right, monoDigits: true
    )
    drawPowerBar(
        canvas: canvas,
        rect: DashRect(x: brCard.minX + 16.0, y: brCard.minY + 82.0, width: brCard.width - 32.0, height: 20.0),
        segments: 12, reading: dr, dark: false
    )

    // Bottom Full-Width Bar
    let bottomCard = DashRect(x: 20.0, y: 404.0, width: w - 40.0, height: 60.0)
    canvas.drawSolidCard(rect: bottomCard, fill: rgba(255.0, 255.0, 255.0), stroke: rgba(215.0, 222.0, 235.0), radius: 14.0)
    let daySecondary: String
    if let rng = s.vehicleRangeKm {
        daySecondary = "续航 \(fmt1(rng)) km"
    } else {
        daySecondary = "海拔 \(s.altitudeText)m"
    }
    canvas.drawText(
        text: "均速 \(fmt1(s.avgSpeedKmh)) km/h  ·  \(daySecondary)",
        x: bottomCard.minX + 20.0, y: bottomCard.midY,
        size: 16.5, weight: DashFontWeight.bold, color: rgba(25.0, 35.0, 55.0),
        align: DashTextAlign.left, monoDigits: true
    )
    drawGForceMiniBar(canvas: canvas, centerX: 480.0, y: bottomCard.midY, width: 178.0, g: s.longitudinalG, dark: false)

    let bat = resolveBatteryPresentation(s: s)
    let batSummary: String
    if let vt = bat.voltageText {
        if bat.percent != nil {
            batSummary = "\(vt)  \(bat.percentText)"
        } else {
            batSummary = "电压 \(vt)"
        }
    } else {
        batSummary = bat.compactLabel
    }
    let batColor: DashColor
    if let p = bat.percent {
        if p <= 20 {
            batColor = rgba(220.0, 38.0, 48.0)
        } else if p <= 40 {
            batColor = rgba(215.0, 120.0, 10.0)
        } else {
            batColor = rgba(12.0, 145.0, 88.0)
        }
    } else if bat.voltageText != nil {
        batColor = rgba(0.0, 102.0, 230.0)
    } else {
        batColor = rgba(120.0, 134.0, 155.0)
    }
    canvas.drawText(
        text: batSummary, x: 414.0, y: 123.0,
        size: 15.0, weight: DashFontWeight.heavy, color: batColor,
        align: DashTextAlign.center, monoDigits: true
    )
}

private func drawDayMetricCard(canvas: NinebotThemeCanvas, rect: DashRect, title: String, value: String, unit: String, accent: DashColor) {
    canvas.drawSolidCard(rect: rect, fill: rgba(255.0, 255.0, 255.0), stroke: rgba(215.0, 222.0, 235.0), radius: 18.0)
    canvas.drawPill(rect: DashRect(x: rect.minX + 12.0, y: rect.minY + 18.0, width: 5.0, height: 22.0), fill: accent, stroke: accent, radius: 2.5)
    canvas.drawText(
        text: title, x: rect.minX + 26.0, y: rect.minY + 29.0,
        size: 16.0, weight: DashFontWeight.bold, color: rgba(70.0, 82.0, 102.0), align: DashTextAlign.left
    )
    canvas.drawText(
        text: value, x: rect.midX, y: rect.minY + 88.0,
        size: 38.0, weight: DashFontWeight.heavy, color: rgba(14.0, 20.0, 32.0),
        align: DashTextAlign.center, monoDigits: true
    )
    canvas.drawText(
        text: unit, x: rect.midX, y: rect.maxY - 22.0,
        size: 14.0, weight: DashFontWeight.bold, color: accent,
        align: DashTextAlign.center, monoDigits: true
    )
}
