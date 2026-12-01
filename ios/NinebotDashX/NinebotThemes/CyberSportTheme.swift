// Adapted from zyfzsi/NinebotDash v1.5.2, commit 6f69fda.
// Original source: https://github.com/zyfzsi/NinebotDash
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

// MARK: - Theme 1: Cyber Sport (Cross-Platform Theme Source)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.

struct CyberMetricRow: Equatable, Sendable {
    let label: String
    let value: String
    let color: DashColor
}

func drawCyberSportTheme(canvas: NinebotThemeCanvas, powerFX: PowerFXState, s: NinebotThemeTelemetry) {
    let w = DASH_WIDTH
    let h = DASH_HEIGHT

    // 1. Deep obsidian radial spotlight background
    canvas.fillLinearGradient(
        rect: DashRect(x: 0.0, y: 0.0, width: w, height: h),
        x1: w * 0.5, y1: 0.0, x2: w * 0.5, y2: h,
        colors: [rgba(8.0, 12.0, 22.0), rgba(5.0, 7.0, 13.0)]
    )
    let gx = 416.0
    let gy = 276.0
    canvas.drawRadialGlow(
        cx: gx, cy: gy, radius: 250.0,
        innerColor: rgba(0.0, 180.0, 255.0, 0.16),
        outerColor: rgba(0.0, 180.0, 255.0, 0.0)
    )

    // Subtle horizontal micro-grid accent
    var gridY = 64.0
    while gridY < h {
        canvas.drawLine(
            x1: 0.0, y1: gridY, x2: w, y2: gridY,
            color: rgba(120.0, 180.0, 255.0, 0.05),
            width: 1.0, cap: DashLineCap.butt
        )
        gridY += 32.0
    }

    // 2. Top Status Bar (x: 0..848, y: 0..48): 100% CLEAR for Ninebot native overlays
    canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: w, height: 48.0), color: rgba(9.0, 13.0, 22.0, 0.92))
    canvas.drawLine(x1: 0.0, y1: 49.0, x2: 610.0, y2: 49.0, color: rgba(0.0, 220.0, 255.0, 0.22), width: 1.0)

    drawSubTopStatusPill(canvas: canvas, rect: DashRect(x: 276.0, y: 60.0, width: 280.0, height: 28.0), s: s, darkStyle: true)

    // 3. Center Speedometer Arc
    let radius = 148.0
    let startDeg = 145.0
    let sweepDeg = 250.0
    let fraction = dClamp(s.speedKmh / dMax(1.0, s.maxScaleKmh), 0.0, 1.0)

    canvas.drawArc(
        cx: gx, cy: gy, radius: radius + 15.0,
        startDeg: startDeg, endDeg: startDeg + sweepDeg,
        color: rgba(0.0, 210.0, 255.0, 0.10), lineWidth: 2.0, cap: DashLineCap.round
    )

    let segments = 40
    let segSpan = sweepDeg / toDouble(segments)
    let gapDeg = 1.6
    for i in 0..<segments {
        let a0 = startDeg + toDouble(i) * segSpan + gapDeg * 0.5
        let a1 = startDeg + toDouble(i + 1) * segSpan - gapDeg * 0.5
        let t = toDouble(i + 1) / toDouble(segments)
        let isLit = t <= fraction + 0.005 && s.speedKmh > 0.3

        let segColor = isLit ? speedZoneColor(t) : rgba(255.0, 255.0, 255.0, 0.08)
        if isLit {
            canvas.drawArc(
                cx: gx, cy: gy, radius: radius,
                startDeg: a0, endDeg: a1,
                color: withAlpha(segColor, 0.25), lineWidth: 24.0, cap: DashLineCap.butt
            )
        }
        canvas.drawArc(
            cx: gx, cy: gy, radius: radius,
            startDeg: a0, endDeg: a1,
            color: segColor, lineWidth: 15.0, cap: DashLineCap.butt
        )
    }

    // Major & minor ticks + scale numbers
    let maxScale = toInt(s.maxScaleKmh)
    var v = 0
    while v <= maxScale {
        let t = toDouble(v) / toDouble(iMax(1, maxScale))
        let rad = (startDeg + t * sweepDeg) * DASH_PI / 180.0
        let isMajor = (v % 10 == 0)
        let rOuter = radius - 13.0
        let rInner = radius - (isMajor ? 24.0 : 19.0)
        let lit = toDouble(v) <= s.speedKmh + 0.5
        canvas.drawLine(
            x1: gx + dCos(rad) * rOuter, y1: gy + dSin(rad) * rOuter,
            x2: gx + dCos(rad) * rInner, y2: gy + dSin(rad) * rInner,
            color: lit ? rgba(230.0, 248.0, 255.0, 0.9) : rgba(150.0, 175.0, 210.0, 0.35),
            width: isMajor ? 2.2 : 1.2
        )
        if isMajor {
            let rLabel = radius - 39.0
            canvas.drawText(
                text: "\(v)",
                x: gx + dCos(rad) * rLabel, y: gy + dSin(rad) * rLabel,
                size: 13.0, weight: DashFontWeight.semibold,
                color: lit ? rgba(235.0, 248.0, 255.0, 0.95) : rgba(145.0, 168.0, 200.0, 0.55),
                align: DashTextAlign.center, monoDigits: true
            )
        }
        v += 5
    }

    if s.speedKmh > 0.2 {
        let tipRad = (startDeg + fraction * sweepDeg) * DASH_PI / 180.0
        let tx = gx + dCos(tipRad) * radius
        let ty = gy + dSin(tipRad) * radius
        let tipColor = speedZoneColor(fraction)
        canvas.drawRadialGlow(
            cx: tx, cy: ty, radius: 18.0,
            innerColor: withAlpha(tipColor, 0.7), outerColor: withAlpha(tipColor, 0.0)
        )
        canvas.fillCircle(cx: tx, cy: ty, radius: 5.5, color: rgba(255.0, 255.0, 255.0))
    }

    // Giant speed readout
    let speedInt = roundInt(s.speedKmh)
    canvas.drawText(
        text: "\(speedInt)", x: gx, y: gy - 6.0,
        size: 112.0, weight: DashFontWeight.heavy, color: rgba(250.0, 253.0, 255.0),
        align: DashTextAlign.center, monoDigits: true,
        glowColor: withAlpha(speedZoneColor(fraction), 0.35)
    )
    canvas.drawText(
        text: "KM / H", x: gx, y: gy + 62.0,
        size: 16.0, weight: DashFontWeight.bold, color: rgba(0.0, 225.0, 255.0, 0.92),
        align: DashTextAlign.center
    )

    drawGForceMiniBar(canvas: canvas, centerX: gx, y: gy + 104.0, width: 172.0, g: s.longitudinalG, dark: true)

    // 4. Left Column Cards
    let leftCard1 = DashRect(x: 18.0, y: 64.0, width: 204.0, height: 194.0)
    canvas.drawGlassCard(rect: leftCard1)
    drawCyberPowerCard(canvas: canvas, powerFX: powerFX, rect: leftCard1, s: s)

    let leftCard2 = DashRect(x: 18.0, y: 274.0, width: 204.0, height: 190.0)
    canvas.drawGlassCard(rect: leftCard2)
    drawCyberTripCard(canvas: canvas, rect: leftCard2, s: s)

    // 5. Bottom-Right Card
    let bottomRightCard = DashRect(x: 616.0, y: 274.0, width: 216.0, height: 190.0)
    canvas.drawGlassCard(rect: bottomRightCard)
    drawCyberStatsSparklineCard(canvas: canvas, rect: bottomRightCard, s: s)
}

private func drawCyberPowerCard(canvas: NinebotThemeCanvas, powerFX: PowerFXState, rect: DashRect, s: NinebotThemeTelemetry) {
    let r = computePowerReading(state: powerFX, s: s)
    let accent = powerAccent(r, dark: true)

    if r.outputFrac > 0.6 {
        let k = (r.outputFrac - 0.6) / 0.4
        let borderPath = DashPath()
        borderPath.addRoundedRect(rect, 16.0)
        canvas.save()
        canvas.setShadow(blur: 10.0 + 10.0 * k + 6.0 * r.flash, color: withAlpha(accent, 0.5 + 0.4 * k))
        canvas.strokePath(path: borderPath, color: withAlpha(accent, 0.55 + 0.4 * k), lineWidth: 2.0)
        canvas.restore()
    }

    canvas.drawText(
        text: "电机功率", x: rect.minX + 16.0, y: rect.minY + 22.0,
        size: 13.0, weight: DashFontWeight.bold, color: rgba(145.0, 178.0, 215.0), align: DashTextAlign.left
    )
    if r.level != PowerLevel.unavailable {
        canvas.drawText(
            text: r.level.en, x: rect.maxX - 14.0, y: rect.minY + 22.0,
            size: 13.0, weight: DashFontWeight.heavy,
            color: r.level == PowerLevel.idle ? rgba(145.0, 178.0, 215.0) : accent,
            align: DashTextAlign.right,
            glowColor: r.isOutput ? withAlpha(accent, 0.5 + 0.4 * r.flash) : nil
        )
    }

    let arcCy = rect.minY + 110.0
    drawPowerArc(
        canvas: canvas, cx: rect.midX, cy: arcCy, radius: 60.0, lineWidth: 12.0,
        startDeg: 150.0, regenSweep: 30.0, outputSweep: 210.0, segments: 21, reading: r, dark: true
    )

    let parts = splitPowerValue(r.watts)
    let valSize = (parts.value.count >= 4 ? 26.0 : 30.0) + 6.0 * r.outputFrac
    canvas.drawText(
        text: parts.value, x: rect.midX, y: arcCy - 2.0,
        size: valSize, weight: DashFontWeight.heavy,
        color: r.isRegen ? powerRegenColor(dark: true) : rgba(248.0, 252.0, 255.0),
        align: DashTextAlign.center, monoDigits: true,
        glowColor: r.isOutput ? withAlpha(accent, 0.30 + 0.55 * r.outputFrac) : nil
    )
    canvas.drawText(
        text: r.isRegen ? "回收 \(parts.unit)" : parts.unit,
        x: rect.midX, y: arcCy + 26.0,
        size: 13.0, weight: DashFontWeight.heavy, color: accent, align: DashTextAlign.center
    )

    canvas.drawLine(
        x1: rect.minX + 16.0, y1: rect.maxY - 34.0,
        x2: rect.maxX - 16.0, y2: rect.maxY - 34.0,
        color: rgba(255.0, 255.0, 255.0, 0.08), width: 1.2
    )

    let regenStr = s.peakRegenWatts < -10.0 ? formatPowerCompact(s.peakRegenWatts) : "--"
    let peakStr = s.peakPowerWatts > 10.0 ? formatPowerCompact(s.peakPowerWatts) : "--"
    canvas.drawText(
        text: "峰值 \(peakStr)", x: rect.minX + 16.0, y: rect.maxY - 17.0,
        size: 14.0, weight: DashFontWeight.heavy, color: rgba(255.0, 170.0, 70.0),
        align: DashTextAlign.left, monoDigits: true
    )
    canvas.drawText(
        text: "回收 \(regenStr)", x: rect.maxX - 16.0, y: rect.maxY - 17.0,
        size: 11.5, weight: DashFontWeight.semibold, color: powerRegenColor(dark: true, alpha: 0.8),
        align: DashTextAlign.right, monoDigits: true
    )
}

private func drawCyberTripCard(canvas: NinebotThemeCanvas, rect: DashRect, s: NinebotThemeTelemetry) {
    canvas.drawText(
        text: "本次骑行  TRIP", x: rect.minX + 16.0, y: rect.minY + 22.0,
        size: 13.0, weight: DashFontWeight.bold, color: rgba(145.0, 178.0, 215.0), align: DashTextAlign.left
    )

    let bat = resolveBatteryPresentation(s: s)
    let batColor: DashColor
    if let p = bat.percent {
        if p <= 20 {
            batColor = rgba(255.0, 82.0, 92.0)
        } else if p <= 40 {
            batColor = rgba(255.0, 188.0, 62.0)
        } else {
            batColor = rgba(120.0, 225.0, 165.0)
        }
    } else {
        batColor = rgba(125.0, 145.0, 175.0)
    }
    canvas.drawText(
        text: bat.compactLabel, x: rect.maxX - 14.0, y: rect.minY + 22.0,
        size: 11.5, weight: DashFontWeight.semibold, color: batColor,
        align: DashTextAlign.right, monoDigits: true
    )

    let thirdRow: CyberMetricRow
    if let vt = bat.voltageText {
        thirdRow = CyberMetricRow(label: "电压", value: vt, color: rgba(0.0, 224.0, 255.0))
    } else {
        if let rng = s.vehicleRangeKm {
            thirdRow = CyberMetricRow(label: "续航", value: "\(fmt1(rng)) km", color: rgba(120.0, 235.0, 175.0))
        } else {
            thirdRow = CyberMetricRow(label: "海拔", value: "\(s.altitudeText) m", color: rgba(160.0, 215.0, 255.0))
        }
    }

    let rows: [CyberMetricRow] = [
        CyberMetricRow(label: "里程", value: "\(fmt2(s.tripDistanceKm)) km", color: rgba(245.0, 250.0, 255.0)),
        CyberMetricRow(label: "时长", value: s.formattedDuration, color: rgba(0.0, 230.0, 175.0)),
        thirdRow
    ]
    for idx in 0..<rows.count {
        let row = rows[idx]
        let y = rect.minY + 62.0 + toDouble(idx) * 44.0
        if idx > 0 {
            canvas.drawLine(
                x1: rect.minX + 16.0, y1: y - 22.0,
                x2: rect.maxX - 16.0, y2: y - 22.0,
                color: rgba(255.0, 255.0, 255.0, 0.07), width: 1.0
            )
        }
        canvas.drawText(
            text: row.label, x: rect.minX + 16.0, y: y,
            size: 14.0, weight: DashFontWeight.medium, color: rgba(145.0, 170.0, 200.0), align: DashTextAlign.left
        )
        canvas.drawText(
            text: row.value, x: rect.maxX - 16.0, y: y,
            size: 21.0, weight: DashFontWeight.bold, color: row.color,
            align: DashTextAlign.right, monoDigits: true
        )
    }
}

private func drawCyberStatsSparklineCard(canvas: NinebotThemeCanvas, rect: DashRect, s: NinebotThemeTelemetry) {
    canvas.drawText(
        text: "极速 MAX", x: rect.minX + 14.0, y: rect.minY + 18.0,
        size: 11.0, weight: DashFontWeight.bold, color: rgba(145.0, 170.0, 200.0), align: DashTextAlign.left
    )
    canvas.drawText(
        text: fmt1(s.maxSpeedKmh), x: rect.minX + 14.0, y: rect.minY + 42.0,
        size: 24.0, weight: DashFontWeight.heavy, color: rgba(255.0, 168.0, 60.0),
        align: DashTextAlign.left, monoDigits: true
    )

    canvas.drawLine(
        x1: rect.midX, y1: rect.minY + 14.0,
        x2: rect.midX, y2: rect.minY + 54.0,
        color: rgba(255.0, 255.0, 255.0, 0.10), width: 1.0
    )

    canvas.drawText(
        text: "均速 AVG", x: rect.midX + 12.0, y: rect.minY + 18.0,
        size: 11.0, weight: DashFontWeight.bold, color: rgba(145.0, 170.0, 200.0), align: DashTextAlign.left
    )
    canvas.drawText(
        text: fmt1(s.avgSpeedKmh), x: rect.midX + 12.0, y: rect.minY + 42.0,
        size: 24.0, weight: DashFontWeight.heavy, color: rgba(0.0, 224.0, 255.0),
        align: DashTextAlign.left, monoDigits: true
    )

    canvas.drawLine(
        x1: rect.minX + 14.0, y1: rect.minY + 64.0,
        x2: rect.maxX - 14.0, y2: rect.minY + 64.0,
        color: rgba(255.0, 255.0, 255.0, 0.08), width: 1.0
    )

    let chartRect = DashRect(x: rect.minX + 14.0, y: rect.minY + 76.0, width: rect.width - 28.0, height: rect.height - 90.0)
    let dashGrid = DashPath()
    let gridFracs: [Double] = [0.0, 0.5, 1.0]
    for frac in gridFracs {
        let gy = chartRect.minY + chartRect.height * frac
        dashGrid.moveTo(chartRect.minX, gy)
        dashGrid.lineTo(chartRect.maxX, gy)
    }
    canvas.strokePath(
        path: dashGrid, color: rgba(255.0, 255.0, 255.0, 0.10),
        lineWidth: 1.0, cap: DashLineCap.butt, join: DashLineJoin.miter, dash: [4.0, 4.0]
    )

    let samples: [Double] = s.speedHistory.isEmpty ? [0.0, s.speedKmh] : s.speedHistory
    let peak = dMax(s.maxScaleKmh, listMaxDouble(samples, 60.0) * 1.1)
    let count = iMax(2, samples.count)

    var points: [DashPoint] = []
    for idx in 0..<samples.count {
        let px = chartRect.minX + chartRect.width * toDouble(idx) / toDouble(count - 1)
        let norm = dClamp(samples[idx] / peak, 0.0, 1.0)
        let py = chartRect.maxY - norm * chartRect.height
        points.append(DashPoint(x: px, y: py))
    }

    if points.count >= 2 {
        let fillPath = DashPath()
        fillPath.moveTo(points[0].x, chartRect.maxY)
        for pt in points {
            fillPath.lineTo(pt.x, pt.y)
        }
        let lastPt = points[points.count - 1]
        fillPath.lineTo(lastPt.x, chartRect.maxY)
        fillPath.close()

        canvas.save()
        canvas.clipPath(path: fillPath, evenOdd: false)
        canvas.fillLinearGradient(
            rect: chartRect,
            x1: chartRect.midX, y1: chartRect.minY,
            x2: chartRect.midX, y2: chartRect.maxY,
            colors: [rgba(0.0, 220.0, 255.0, 0.36), rgba(0.0, 120.0, 255.0, 0.02)]
        )
        canvas.restore()

        let linePath = DashPath()
        linePath.moveTo(points[0].x, points[0].y)
        for idx in 1..<points.count {
            linePath.lineTo(points[idx].x, points[idx].y)
        }
        canvas.strokePath(
            path: linePath, color: rgba(0.0, 228.0, 255.0, 0.95),
            lineWidth: 2.6, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil
        )
        canvas.fillCircle(cx: lastPt.x, cy: lastPt.y, radius: 4.5, color: rgba(255.0, 255.0, 255.0))
    }

    canvas.drawText(
        text: fmt0(peak), x: chartRect.maxX, y: chartRect.minY + 9.0,
        size: 10.5, weight: DashFontWeight.semibold, color: rgba(140.0, 165.0, 195.0, 0.7),
        align: DashTextAlign.right, monoDigits: true
    )
    canvas.drawText(
        text: "0", x: chartRect.maxX, y: chartRect.maxY - 8.0,
        size: 10.5, weight: DashFontWeight.semibold, color: rgba(140.0, 165.0, 195.0, 0.7),
        align: DashTextAlign.right, monoDigits: true
    )
}
