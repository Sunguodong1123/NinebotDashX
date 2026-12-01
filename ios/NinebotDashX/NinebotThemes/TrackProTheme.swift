// Adapted from zyfzsi/NinebotDash v1.5.2, commit 6f69fda.
// Original source: https://github.com/zyfzsi/NinebotDash
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

// MARK: - Theme 2: Track Pro (Cross-Platform Theme Source)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.

struct TrackCellSpec: Equatable, Sendable {
    let title: String
    let value: String
    let color: DashColor
}

func drawTrackProTheme(canvas: NinebotThemeCanvas, powerFX: PowerFXState, s: NinebotThemeTelemetry) {
    let w = DASH_WIDTH
    let h = DASH_HEIGHT

    canvas.fillLinearGradient(
        rect: DashRect(x: 0.0, y: 0.0, width: w, height: h),
        x1: 0.0, y1: 0.0, x2: w, y2: h,
        colors: [rgba(10.0, 11.0, 14.0), rgba(4.0, 5.0, 7.0)]
    )

    // 1. Progressive Shift-Light Speed Bar
    let skew = 5.0
    let barRect = DashRect(x: 22.0, y: 58.0, width: 576.0 - skew, height: 44.0)
    let blocks = 26
    let spacing = 4.5
    let blockW = (barRect.width - spacing * toDouble(blocks - 1)) / toDouble(blocks)
    let frac = dClamp(s.speedKmh / dMax(1.0, s.maxScaleKmh), 0.0, 1.0)

    for i in 0..<blocks {
        let t = toDouble(i + 1) / toDouble(blocks)
        let lit = (t <= frac + 0.005) && s.speedKmh > 0.3
        let x = barRect.minX + toDouble(i) * (blockW + spacing)
        let hRatio = 0.56 + 0.44 * t
        let bh = barRect.height * hRatio
        let y = barRect.maxY - bh

        let path = DashPath()
        path.moveTo(x + skew, y)
        path.lineTo(x + blockW + skew, y)
        path.lineTo(x + blockW, y + bh)
        path.lineTo(x, y + bh)
        path.close()

        let color: DashColor
        if !lit {
            color = rgba(255.0, 255.0, 255.0, 0.09)
        } else if t < 0.45 {
            color = rgba(0.0, 235.0, 130.0)
        } else if t < 0.72 {
            color = rgba(255.0, 200.0, 20.0)
        } else {
            color = rgba(255.0, 55.0, 65.0)
        }
        canvas.fillPath(path: path, color: color)
    }

    let maxS = toInt(s.maxScaleKmh)
    let stepS = iMax(10, maxS / 4)
    var v = 0
    while v <= maxS {
        let t = toDouble(v) / toDouble(iMax(1, maxS))
        let x = barRect.minX + t * barRect.width
        canvas.drawText(
            text: "\(v)", x: x, y: 114.0,
            size: 12.0, weight: DashFontWeight.bold, color: rgba(140.0, 150.0, 165.0),
            align: DashTextAlign.center, monoDigits: true
        )
        v += stepS
    }

    // 2. Giant Racing Speed Panel
    let speedPanel = DashRect(x: 22.0, y: 130.0, width: 576.0, height: 224.0)
    canvas.drawSolidCard(rect: speedPanel, fill: rgba(18.0, 20.0, 26.0), stroke: rgba(255.0, 255.0, 255.0, 0.10))

    let srcInfo = sourceIndicator(s: s, darkStyle: true)
    canvas.fillCircle(cx: speedPanel.minX + 24.0, cy: speedPanel.minY + 24.0, radius: 4.0, color: srcInfo.color)
    canvas.drawText(
        text: srcInfo.label, x: speedPanel.minX + 34.0, y: speedPanel.minY + 24.0,
        size: 12.5, weight: DashFontWeight.bold, color: rgba(185.0, 200.0, 220.0),
        align: DashTextAlign.left, monoDigits: true
    )

    let whole = toInt(s.speedKmh)
    let fracDigit = iMax(0, toInt((s.speedKmh - toDouble(whole)) * 10.0))
    canvas.drawText(
        text: fmtInt2(whole), x: speedPanel.minX + 330.0, y: speedPanel.minY + 104.0,
        size: 164.0, weight: DashFontWeight.heavy, color: rgba(255.0, 255.0, 255.0),
        align: DashTextAlign.right, monoDigits: true
    )
    canvas.drawText(
        text: ".\(fracDigit)", x: speedPanel.minX + 338.0, y: speedPanel.minY + 136.0,
        size: 58.0, weight: DashFontWeight.bold, color: rgba(255.0, 195.0, 30.0),
        align: DashTextAlign.left, monoDigits: true
    )
    canvas.drawText(
        text: "KM/H", x: speedPanel.maxX - 28.0, y: speedPanel.minY + 64.0,
        size: 24.0, weight: DashFontWeight.heavy, color: rgba(155.0, 170.0, 192.0), align: DashTextAlign.right
    )

    let bat = resolveBatteryPresentation(s: s)
    let batColor: DashColor
    if let p = bat.percent {
        if p <= 20 {
            batColor = rgba(255.0, 72.0, 82.0)
        } else if p <= 40 {
            batColor = rgba(255.0, 195.0, 35.0)
        } else {
            batColor = rgba(0.0, 225.0, 145.0)
        }
    } else {
        batColor = rgba(135.0, 150.0, 172.0)
    }
    if let vt = bat.voltageText {
        canvas.drawText(
            text: vt, x: speedPanel.maxX - 28.0, y: speedPanel.minY + 114.0,
            size: 18.0, weight: DashFontWeight.heavy, color: rgba(0.0, 225.0, 255.0),
            align: DashTextAlign.right, monoDigits: true
        )
        canvas.drawText(
            text: bat.compactLabel, x: speedPanel.maxX - 28.0, y: speedPanel.minY + 139.0,
            size: 13.5, weight: DashFontWeight.bold, color: batColor,
            align: DashTextAlign.right, monoDigits: true
        )
    } else {
        canvas.drawText(
            text: bat.compactLabel, x: speedPanel.maxX - 28.0, y: speedPanel.minY + 136.0,
            size: 13.5, weight: DashFontWeight.bold, color: batColor,
            align: DashTextAlign.right, monoDigits: true
        )
    }

    drawGForceMiniBar(canvas: canvas, centerX: speedPanel.midX, y: speedPanel.maxY - 26.0, width: 440.0, g: s.longitudinalG, dark: true)

    // 3. Bottom-Right Compact Power Card
    let powerPanel = DashRect(x: 614.0, y: 274.0, width: 214.0, height: 80.0)
    let pr = computePowerReading(state: powerFX, s: s)
    let pAccent = powerAccent(pr, dark: true)
    let panelStroke = pr.outputFrac > 0.6 ? withAlpha(pAccent, 0.5 + 0.5 * pr.flash) : rgba(255.0, 255.0, 255.0, 0.12)
    canvas.drawSolidCard(rect: powerPanel, fill: rgba(18.0, 20.0, 26.0), stroke: panelStroke)

    canvas.drawText(
        text: pr.isRegen ? "能量回收" : "实时功率",
        x: powerPanel.minX + 14.0, y: powerPanel.minY + 16.0,
        size: 11.5, weight: DashFontWeight.bold,
        color: pr.isRegen ? powerRegenColor(dark: true) : rgba(140.0, 155.0, 175.0),
        align: DashTextAlign.left
    )
    if pr.isOutput {
        canvas.drawText(
            text: pr.level.tag, x: powerPanel.minX + 14.0, y: powerPanel.minY + 34.0,
            size: 14.0, weight: DashFontWeight.heavy, color: pAccent, align: DashTextAlign.left,
            glowColor: withAlpha(pAccent, 0.4 + 0.5 * pr.flash)
        )
    }

    let parts = splitPowerValue(pr.watts)
    canvas.drawText(
        text: parts.unit, x: powerPanel.maxX - 14.0, y: powerPanel.minY + 30.0,
        size: 13.0, weight: DashFontWeight.heavy, color: pAccent, align: DashTextAlign.right
    )
    let unitOffset = parts.unit == "kW" ? 22.0 : 15.0
    canvas.drawText(
        text: parts.value, x: powerPanel.maxX - 14.0 - unitOffset, y: powerPanel.minY + 25.0,
        size: 27.0 + 5.0 * pr.outputFrac, weight: DashFontWeight.heavy,
        color: pr.isRegen ? powerRegenColor(dark: true) : rgba(250.0, 252.0, 255.0),
        align: DashTextAlign.right, monoDigits: true,
        glowColor: pr.isOutput ? withAlpha(pAccent, 0.25 + 0.55 * pr.outputFrac) : nil
    )

    drawPowerBar(
        canvas: canvas,
        rect: DashRect(x: powerPanel.minX + 14.0, y: powerPanel.minY + 46.0, width: powerPanel.width - 28.0, height: 16.0),
        segments: 14, reading: pr, dark: true
    )

    let peakOut = s.peakPowerWatts > 10.0 ? formatPowerCompact(s.peakPowerWatts) : "--"
    let peakReg = s.peakRegenWatts < -10.0 ? formatPowerCompact(s.peakRegenWatts) : "--"
    canvas.drawText(
        text: "峰值 \(peakOut)", x: powerPanel.maxX - 14.0, y: powerPanel.maxY - 9.0,
        size: 11.0, weight: DashFontWeight.heavy, color: rgba(255.0, 170.0, 70.0),
        align: DashTextAlign.right, monoDigits: true
    )
    canvas.drawText(
        text: "回收 \(peakReg)", x: powerPanel.minX + 14.0, y: powerPanel.maxY - 9.0,
        size: 10.5, weight: DashFontWeight.semibold, color: powerRegenColor(dark: true, alpha: 0.75),
        align: DashTextAlign.left, monoDigits: true
    )

    // 4. Bottom 5-Column Telemetry Strip
    let fifthCell: TrackCellSpec
    if let rng = s.vehicleRangeKm {
        fifthCell = TrackCellSpec(title: "剩余续航", value: "\(fmt1(rng)) km", color: rgba(0.0, 235.0, 145.0))
    } else {
        fifthCell = TrackCellSpec(title: "海拔高度", value: "\(s.altitudeText) m", color: rgba(205.0, 215.0, 235.0))
    }

    let cells: [TrackCellSpec] = [
        TrackCellSpec(title: "本次里程", value: fmt2(s.tripDistanceKm), color: rgba(245.0, 250.0, 255.0)),
        TrackCellSpec(title: "最高车速", value: fmt1(s.maxSpeedKmh), color: rgba(255.0, 165.0, 55.0)),
        TrackCellSpec(title: "平均车速", value: fmt1(s.avgSpeedKmh), color: rgba(0.0, 225.0, 255.0)),
        TrackCellSpec(title: s.rideDurationLabel, value: s.formattedDuration, color: rgba(0.0, 235.0, 145.0)),
        fifthCell
    ]
    let stripW = w - 44.0
    let gap = 10.0
    let cellW = (stripW - gap * toDouble(cells.count - 1)) / toDouble(cells.count)
    for i in 0..<cells.count {
        let cell = cells[i]
        let rect = DashRect(x: 22.0 + toDouble(i) * (cellW + gap), y: 368.0, width: cellW, height: 96.0)
        canvas.drawSolidCard(rect: rect, fill: rgba(18.0, 20.0, 26.0), stroke: rgba(255.0, 255.0, 255.0, 0.10))
        canvas.drawText(
            text: cell.title, x: rect.midX, y: rect.minY + 23.0,
            size: 12.0, weight: DashFontWeight.bold, color: rgba(130.0, 145.0, 165.0), align: DashTextAlign.center
        )
        canvas.drawText(
            text: cell.value, x: rect.midX, y: rect.minY + 64.0,
            size: 25.0, weight: DashFontWeight.heavy, color: cell.color,
            align: DashTextAlign.center, monoDigits: true
        )
    }
}
