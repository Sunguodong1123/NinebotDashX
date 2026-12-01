// Adapted from zyfzsi/NinebotDash v1.5.2, commit 6f69fda.
// Original source: https://github.com/zyfzsi/NinebotDash
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

// MARK: - Theme 4: Moto Sport TFT v2 (Cross-Platform Theme Source)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.

struct MotoPalette: Equatable, Sendable {
    let cyan: DashColor
    let cyanSoft: DashColor
    let lime: DashColor
    let orange: DashColor
    let crimson: DashColor
    let white: DashColor
    let muted: DashColor
    let label: DashColor
}

struct MotoGLadderTick: Equatable, Sendable {
    let text: String
    let idx: Int
}

struct MotoCapsuleSpec: Equatable, Sendable {
    let label: String
    let value: String
    let unit: String
    let inverted: Bool
    let accent: DashColor
}

func drawMotoSportTheme(canvas: NinebotThemeCanvas, powerFX: PowerFXState, s: NinebotThemeTelemetry) {
    let w = DASH_WIDTH
    let h = DASH_HEIGHT

    let pal = MotoPalette(
        cyan: rgba(24.0, 216.0, 245.0),
        cyanSoft: rgba(24.0, 216.0, 245.0, 0.32),
        lime: rgba(156.0, 232.0, 44.0),
        orange: rgba(255.0, 128.0, 26.0),
        crimson: rgba(255.0, 36.0, 52.0),
        white: rgba(246.0, 250.0, 255.0),
        muted: rgba(150.0, 166.0, 186.0),
        label: rgba(196.0, 208.0, 224.0)
    )

    // 1. Matte motorsport cockpit background
    canvas.fillLinearGradient(
        rect: DashRect(x: 0.0, y: 0.0, width: w, height: h),
        x1: w * 0.5, y1: 0.0, x2: w * 0.5, y2: h,
        colors: [rgba(14.0, 19.0, 26.0), rgba(8.0, 11.0, 16.0), rgba(12.0, 16.0, 23.0)]
    )
    canvas.drawRadialGlow(
        cx: 300.0, cy: 186.0, radius: 300.0,
        innerColor: rgba(30.0, 64.0, 96.0, 0.20),
        outerColor: rgba(8.0, 11.0, 16.0, 0.0)
    )

    let maxScale = dMax(40.0, s.maxScaleKmh)
    let orangeSpeed = maxScale * 0.75
    let redSpeed = maxScale * 0.875

    // 2. Header row
    drawMotoHeader(canvas: canvas, s: s, pal: pal)
    drawMotoHorizontalCyanDivider(canvas: canvas, y: 113.0, startX: 20.0, endX: 604.0)

    // 3. Cockpit row
    drawMotoDynGLadder(canvas: canvas, g: s.longitudinalG, pal: pal)
    drawMotoHeroSpeed(canvas: canvas, s: s, orangeSpeed: orangeSpeed, redSpeed: redSpeed, pal: pal)
    drawMotoPowerGauge(canvas: canvas, powerFX: powerFX, cx: 530.0, cy: 198.0, radius: 54.0, s: s, pal: pal)

    // 4. Full-width rising ramp speed bar
    drawMotoFullWidthBottomSpeedBand(canvas: canvas, s: s, maxScale: maxScale, orangeSpeed: orangeSpeed, redSpeed: redSpeed, pal: pal)

    // 5. Bottom slanted info capsules
    drawMotoBottomCapsules(canvas: canvas, s: s, pal: pal)
}

private func drawMotoHeader(canvas: NinebotThemeCanvas, s: NinebotThemeTelemetry, pal: MotoPalette) {
    drawMotoSportSlashes(canvas: canvas, ox: 24.0, oy: 61.0, stripeWidth: 7.0, height: 22.0, slant: 6.0, pal: pal)
    canvas.drawText(
        text: "动态 PRO", x: 62.0, y: 72.0,
        size: 20.0, weight: DashFontWeight.heavy, color: pal.cyan,
        align: DashTextAlign.left, glowColor: pal.cyanSoft, skew: 0.08
    )

    let isCtrl = s.telemetrySource == NinebotThemeSpeedSource.externalController && s.bleConnected
    let isBLE = (s.telemetrySource == NinebotThemeSpeedSource.vehicleBLE && s.bleConnected) || isCtrl
    let dotColor: DashColor
    let srcLabel: String
    if isCtrl {
        dotColor = pal.lime
        srcLabel = "外控实时"
    } else if isBLE {
        dotColor = pal.lime
        srcLabel = "BLE 实时"
    } else if s.isSimulated {
        dotColor = pal.cyan
        srcLabel = "模拟骑行"
    } else if s.hasGPSFix {
        dotColor = pal.lime
        srcLabel = s.gpsAccuracyMeters >= 0.0 ? "GPS ±\(fmt0(s.gpsAccuracyMeters))m" : "GPS 已锁"
    } else {
        dotColor = pal.orange
        srcLabel = "GPS 定位中"
    }
    canvas.fillCircle(cx: 29.0, cy: 98.0, radius: 4.2, color: dotColor)
    canvas.drawText(
        text: srcLabel, x: 39.0, y: 98.0,
        size: 14.0, weight: DashFontWeight.bold,
        color: isBLE ? pal.lime : pal.label,
        align: DashTextAlign.left, monoDigits: true
    )

    // Center: trip odometer + heading
    canvas.drawText(
        text: "里程", x: 200.0, y: 74.0,
        size: 15.0, weight: DashFontWeight.bold, color: pal.label, align: DashTextAlign.left
    )
    let tripStr = s.tripDistanceKm >= 100.0 ? fmt1(s.tripDistanceKm) : fmt2(s.tripDistanceKm)
    canvas.drawText(
        text: tripStr, x: 372.0, y: 73.0,
        size: 27.0, weight: DashFontWeight.heavy, color: pal.white,
        align: DashTextAlign.right, monoDigits: true, skew: 0.10
    )
    canvas.drawText(
        text: "km", x: 378.0, y: 77.0,
        size: 14.0, weight: DashFontWeight.bold, color: pal.muted, align: DashTextAlign.left
    )
    canvas.drawText(
        text: "航向 \(s.compassLabel) \(fmtDeg3(s.headingDegrees))°", x: 200.0, y: 99.0,
        size: 14.0, weight: DashFontWeight.bold, color: pal.muted,
        align: DashTextAlign.left, monoDigits: true
    )

    // Right: unified abstracted vehicle battery + mandatory live voltage when available
    let bat = resolveBatteryPresentation(s: s)
    let pct = bat.percent
    let batColor: DashColor
    if let p = pct {
        if p <= 15 {
            batColor = pal.crimson
        } else if p <= 30 {
            batColor = pal.orange
        } else {
            batColor = pal.lime
        }
    } else if bat.voltageText != nil {
        batColor = pal.cyan
    } else {
        batColor = pal.muted
    }

    let icon = DashRect(x: 458.0, y: 64.0, width: 34.0, height: 17.0)
    canvas.drawPill(rect: icon, fill: rgba(255.0, 255.0, 255.0, 0.04), stroke: rgba(225.0, 235.0, 245.0, 0.85), radius: 3.5)
    canvas.fillRect(
        rect: DashRect(x: icon.maxX + 1.5, y: icon.midY - 3.5, width: 3.0, height: 7.0),
        color: rgba(225.0, 235.0, 245.0, 0.85)
    )
    if let p = pct {
        if p > 0 {
            let inner = icon.insetBy(dx: 3.0, dy: 3.0)
            canvas.fillRect(
                rect: DashRect(x: inner.minX, y: inner.minY, width: dMax(2.0, inner.width * toDouble(p) / 100.0), height: inner.height),
                color: batColor
            )
        }
    }
    let pctFontSize = bat.percentText.count >= 5 ? 20.5 : 23.0
    canvas.drawText(
        text: bat.percentText, x: 502.0, y: 73.0,
        size: pctFontSize, weight: DashFontWeight.heavy, color: pct != nil ? pal.white : pal.muted,
        align: DashTextAlign.left, monoDigits: true
    )
    canvas.drawText(
        text: bat.tag, x: 602.0, y: 74.0,
        size: 13.0, weight: DashFontWeight.bold, color: batColor, align: DashTextAlign.right
    )

    let secondLine: String
    let secondColor: DashColor
    if let vt = bat.voltageText {
        if let rng = s.vehicleRangeKm {
            secondLine = "\(vt)  \(fmt0(rng))km"
        } else {
            secondLine = "电压 \(vt)"
        }
        secondColor = pal.cyan
    } else {
        if let rng = s.vehicleRangeKm {
            secondLine = "续航 \(fmt0(rng)) km"
            secondColor = rgba(182.0, 236.0, 150.0)
        } else {
            secondLine = "海拔 \(s.altitudeText) m"
            secondColor = pal.label
        }
    }
    canvas.drawText(
        text: secondLine, x: 458.0, y: 99.0,
        size: 15.0, weight: DashFontWeight.bold,
        color: secondColor,
        align: DashTextAlign.left, monoDigits: true
    )
}

private func drawMotoSportSlashes(canvas: NinebotThemeCanvas, ox: Double, oy: Double, stripeWidth: Double, height: Double, slant: Double, pal: MotoPalette) {
    let colors: [DashColor] = [
        pal.cyan,
        pal.lime,
        pal.orange
    ]
    for i in 0..<colors.count {
        let bx = ox + toDouble(i) * (stripeWidth + 2.0)
        let path = makeMotoSlantedRectPath(x: bx, y: oy, width: stripeWidth, height: height, slantDx: slant)
        canvas.fillPath(path: path, color: colors[i])
    }
}

private func drawMotoHorizontalCyanDivider(canvas: NinebotThemeCanvas, y: Double, startX: Double, endX: Double) {
    canvas.fillLinearGradient(
        rect: DashRect(x: startX, y: y - 1.0, width: endX - startX, height: 8.0),
        x1: startX, y1: y, x2: startX, y2: y + 7.0,
        colors: [rgba(24.0, 216.0, 245.0, 0.18), rgba(24.0, 216.0, 245.0, 0.0)]
    )
    canvas.fillLinearGradient(
        rect: DashRect(x: startX, y: y - 1.1, width: endX - startX, height: 2.2),
        x1: startX, y1: y, x2: endX, y2: y,
        colors: [
            rgba(24.0, 216.0, 245.0, 0.10),
            rgba(24.0, 216.0, 245.0, 0.92),
            rgba(24.0, 216.0, 245.0, 0.92),
            rgba(24.0, 216.0, 245.0, 0.12)
        ],
        locations: [0.0, 0.14, 0.84, 1.0]
    )
}

private func drawMotoDynGLadder(canvas: NinebotThemeCanvas, g: Double, pal: MotoPalette) {
    let absG = dMin(dAbs(g), 1.0)
    let gColor: DashColor
    if absG < 0.05 {
        gColor = pal.muted
    } else if g >= 0.0 {
        gColor = absG > 0.45 ? pal.lime : pal.cyan
    } else {
        gColor = absG > 0.45 ? pal.crimson : pal.orange
    }

    canvas.drawText(
        text: g < -0.05 ? "减速" : "加速", x: 24.0, y: 133.0,
        size: 15.0, weight: DashFontWeight.heavy, color: pal.white, align: DashTextAlign.left
    )
    let gStr = absG < 0.03 ? "0.00G" : "\(fmtSigned2(g))G"
    canvas.drawText(
        text: gStr, x: 150.0, y: 133.0,
        size: 16.0, weight: DashFontWeight.heavy, color: gColor,
        align: DashTextAlign.right, monoDigits: true
    )

    let rungs = 9
    let topY = 152.0
    let rungH = 8.0
    let gap = 4.0
    let rightX = 116.0
    let litCount = roundInt(dMin(absG / 0.80, 1.0) * toDouble(rungs))

    for i in 0..<rungs {
        let fromBottom = (rungs - 1) - i
        let y = topY + toDouble(i) * (rungH + gap)
        let frac = toDouble(fromBottom) / toDouble(rungs - 1)
        let leftX = 92.0 - frac * 66.0
        let isLit = fromBottom < litCount

        let fill: DashColor
        if !isLit {
            fill = rgba(150.0, 164.0, 180.0, 0.22)
        } else if g >= 0.0 {
            fill = fromBottom >= 5 ? pal.lime : pal.cyan
        } else {
            fill = fromBottom >= 5 ? pal.crimson : pal.orange
        }

        let path = DashPath()
        path.moveTo(leftX + 3.0, y)
        path.lineTo(rightX, y)
        path.lineTo(rightX, y + rungH)
        path.lineTo(leftX, y + rungH)
        path.close()
        canvas.save()
        if isLit {
            canvas.setShadow(blur: 6.0, color: withAlpha(fill, 0.55))
        }
        canvas.fillPath(path: path, color: fill)
        canvas.restore()
    }

    let ticks: [MotoGLadderTick] = [
        MotoGLadderTick(text: "0.8", idx: 0),
        MotoGLadderTick(text: "0.4", idx: 4),
        MotoGLadderTick(text: "0", idx: 8)
    ]
    for tick in ticks {
        canvas.drawText(
            text: tick.text,
            x: rightX + 8.0,
            y: topY + toDouble(tick.idx) * (rungH + gap) + rungH * 0.5,
            size: 13.0, weight: DashFontWeight.bold, color: pal.label,
            align: DashTextAlign.left, monoDigits: true
        )
    }
}

private func drawMotoHeroSpeed(canvas: NinebotThemeCanvas, s: NinebotThemeTelemetry, orangeSpeed: Double, redSpeed: Double, pal: MotoPalette) {
    let displaySpeed = iMax(0, roundInt(s.speedKmh))
    let text = "\(displaySpeed)"
    let size = text.count >= 3 ? 118.0 : 150.0

    let glow: DashColor
    let digitColor: DashColor
    if s.speedKmh >= redSpeed {
        glow = withAlpha(pal.crimson, 0.65)
        digitColor = rgba(255.0, 228.0, 230.0)
    } else if s.speedKmh >= orangeSpeed {
        glow = withAlpha(pal.orange, 0.55)
        digitColor = rgba(255.0, 242.0, 222.0)
    } else {
        glow = rgba(120.0, 220.0, 255.0, 0.28)
        digitColor = pal.white
    }

    canvas.drawText(
        text: text, x: 386.0, y: 190.0,
        size: size, weight: DashFontWeight.heavy, color: digitColor,
        align: DashTextAlign.right, monoDigits: true, glowColor: glow, skew: 0.19
    )
    canvas.drawText(
        text: "km/h", x: 396.0, y: 232.0,
        size: 18.0, weight: DashFontWeight.heavy, color: pal.label,
        align: DashTextAlign.left, skew: 0.10
    )

    drawMotoModeBadge(canvas: canvas, speedKmh: s.speedKmh, orangeSpeed: orangeSpeed, redSpeed: redSpeed, pal: pal)
}

private func drawMotoModeBadge(canvas: NinebotThemeCanvas, speedKmh: Double, orangeSpeed: Double, redSpeed: Double, pal: MotoPalette) {
    let label: String
    let accent: DashColor
    let fontSize: Double
    if speedKmh < 1.5 {
        label = "N"
        accent = pal.lime
        fontSize = 30.0
    } else if speedKmh < orangeSpeed * 0.66 {
        label = "D"
        accent = pal.cyan
        fontSize = 30.0
    } else if speedKmh < redSpeed {
        label = "S"
        accent = pal.orange
        fontSize = 30.0
    } else {
        label = "S+"
        accent = pal.crimson
        fontSize = 23.0
    }

    let box = DashRect(x: 404.0, y: 126.0, width: 42.0, height: 40.0)
    canvas.drawRadialGlow(
        cx: box.midX, cy: box.midY, radius: 34.0,
        innerColor: withAlpha(accent, 0.20), outerColor: rgba(0.0, 0.0, 0.0, 0.0)
    )
    let framePath = makeMotoSlantedRectPath(x: box.minX, y: box.minY, width: box.width, height: box.height, slantDx: 6.0)
    canvas.fillPath(path: framePath, color: withAlpha(accent, 0.16))
    canvas.strokePath(path: framePath, color: withAlpha(accent, 0.75), lineWidth: 1.8)

    canvas.drawText(
        text: label, x: box.midX + 3.0, y: box.midY + 1.0,
        size: fontSize, weight: DashFontWeight.heavy, color: accent,
        align: DashTextAlign.center, glowColor: withAlpha(accent, 0.45), skew: 0.14
    )
}

private func drawMotoPowerGauge(canvas: NinebotThemeCanvas, powerFX: PowerFXState, cx: Double, cy: Double, radius: Double, s: NinebotThemeTelemetry, pal: MotoPalette) {
    let r = computePowerReading(state: powerFX, s: s)
    let accent = powerAccent(r, dark: true)

    let glowAlpha = r.isRegen ? 0.10 : (0.08 + 0.30 * r.outputFrac + 0.12 * r.flash)
    canvas.save()
    canvas.clipOutNinebotKeepouts()
    canvas.drawRadialGlow(
        cx: cx, cy: cy - 4.0, radius: radius + 24.0 + 20.0 * r.outputFrac,
        innerColor: withAlpha(accent, glowAlpha), outerColor: rgba(0.0, 0.0, 0.0, 0.0)
    )
    canvas.restore()

    drawPowerArc(
        canvas: canvas, cx: cx, cy: cy, radius: radius, lineWidth: 11.0,
        startDeg: 160.0, regenSweep: 26.0, outputSweep: 194.0, segments: 20, reading: r, dark: true
    )

    let parts = splitPowerValue(r.watts)
    let valSize = (parts.value.count >= 4 ? 27.0 : 31.0) + 6.0 * r.outputFrac
    let valColor = r.watts == nil ? pal.muted : (r.isRegen ? powerRegenColor(dark: true) : pal.white)
    canvas.drawText(
        text: parts.value, x: cx, y: cy - 5.0,
        size: valSize, weight: DashFontWeight.heavy, color: valColor,
        align: DashTextAlign.center, monoDigits: true,
        glowColor: r.isOutput ? withAlpha(accent, 0.30 + 0.55 * r.outputFrac) : nil,
        skew: 0.10
    )

    let tag: String
    switch r.level {
    case PowerLevel.unavailable: tag = "功率 \(parts.unit)"
    case PowerLevel.regen: tag = "回收 \(parts.unit)"
    case PowerLevel.idle: tag = "功率 \(parts.unit)"
    default: tag = "\(r.level.en)  \(parts.unit)"
    }
    let tagColor = (r.level == PowerLevel.idle || r.level == PowerLevel.unavailable) ? pal.muted : accent
    canvas.drawText(
        text: tag, x: cx, y: cy + 20.0,
        size: 13.0, weight: DashFontWeight.heavy, color: tagColor,
        align: DashTextAlign.center,
        glowColor: r.level == PowerLevel.max ? withAlpha(accent, 0.4 + 0.5 * r.flash) : nil
    )

    let rowY = cy + 48.0
    let regenText = s.peakRegenWatts < -10.0 ? formatPowerCompact(s.peakRegenWatts) : "--"
    let peakText = s.peakPowerWatts > 10.0 ? formatPowerCompact(s.peakPowerWatts) : "--"
    canvas.drawText(
        text: "峰值 \(peakText)", x: cx - 4.0, y: rowY,
        size: 14.0, weight: DashFontWeight.heavy, color: pal.orange,
        align: DashTextAlign.left, monoDigits: true
    )
    canvas.drawText(
        text: regenText, x: cx - 12.0, y: rowY,
        size: 12.5, weight: DashFontWeight.bold, color: powerRegenColor(dark: true, alpha: 0.8),
        align: DashTextAlign.right, monoDigits: true
    )
}

private func motoSpeedX(_ kmh: Double, maxScale: Double, lowKneeSpeed: Double, plateauStartX: Double, plateauMaxX: Double) -> Double {
    let v = dClamp(kmh, 0.0, maxScale)
    if v <= lowKneeSpeed {
        let t = v / dMax(lowKneeSpeed, 1.0)
        return 56.0 + t * (plateauStartX - 56.0)
    } else {
        let t = (v - lowKneeSpeed) / dMax(maxScale - lowKneeSpeed, 1.0)
        return plateauStartX + t * (plateauMaxX - plateauStartX)
    }
}

private func makeMotoSlabPath(x0: Double, x1: Double, topY: Double, bottomY: Double, slantK: Double) -> DashPath {
    let dropH = bottomY - topY
    let p = DashPath()
    p.moveTo(x0, topY)
    p.lineTo(x1, topY)
    p.lineTo(x1 - dropH * slantK, bottomY)
    p.lineTo(x0 - dropH * slantK, bottomY)
    p.close()
    return p
}

private func drawMotoZoneSlab(
    canvas: NinebotThemeCanvas,
    x0: Double,
    x1: Double,
    liveX: Double,
    topY: Double,
    bottomY: Double,
    slantK: Double,
    dimColors: [DashColor],
    litColors: [DashColor]
) {
    let dropH = bottomY - topY
    canvas.save()
    canvas.clipPath(path: makeMotoSlabPath(x0: x0, x1: x1, topY: topY, bottomY: bottomY, slantK: slantK), evenOdd: false)
    canvas.fillLinearGradient(
        rect: DashRect(x: x0 - 40.0, y: topY, width: x1 - x0 + 60.0, height: dropH),
        x1: x0, y1: topY, x2: x0, y2: bottomY,
        colors: dimColors
    )
    if liveX > x0 {
        canvas.clipPath(path: makeMotoSlabPath(x0: x0, x1: dMin(liveX, x1), topY: topY, bottomY: bottomY, slantK: slantK), evenOdd: false)
        canvas.fillLinearGradient(
            rect: DashRect(x: x0 - 40.0, y: topY, width: x1 - x0 + 60.0, height: dropH),
            x1: x0, y1: topY, x2: x0, y2: bottomY,
            colors: litColors
        )
    }
    canvas.restore()
}

private func drawMotoFullWidthBottomSpeedBand(
    canvas: NinebotThemeCanvas,
    s: NinebotThemeTelemetry,
    maxScale: Double,
    orangeSpeed: Double,
    redSpeed: Double,
    pal: MotoPalette
) {
    let speed = dClamp(s.speedKmh, 0.0, maxScale)

    let lowTrackY = 368.0
    let highTrackY = 316.0
    let ribbonBottomY = 400.0
    let lowStartX = 24.0
    let kneeStartX = 150.0
    let kneeEndX = 192.0
    let plateauStartX = 206.0
    let plateauMaxX = 804.0
    let trackEndX = 826.0
    let slantK = 0.30

    let lowKneeSpeed = dMin(20.0, maxScale * 0.25)
    let orangeStartX = motoSpeedX(orangeSpeed, maxScale: maxScale, lowKneeSpeed: lowKneeSpeed, plateauStartX: plateauStartX, plateauMaxX: plateauMaxX)
    let redStartX = motoSpeedX(redSpeed, maxScale: maxScale, lowKneeSpeed: lowKneeSpeed, plateauStartX: plateauStartX, plateauMaxX: plateauMaxX)
    let liveX = motoSpeedX(speed, maxScale: maxScale, lowKneeSpeed: lowKneeSpeed, plateauStartX: plateauStartX, plateauMaxX: plateauMaxX)
    let inOrange = speed >= orangeSpeed
    let inRed = speed >= redSpeed

    let lowBodyTopY = lowTrackY + 9.0
    let highBodyTopY = highTrackY + 9.0
    let lowDropH = ribbonBottomY - lowBodyTopY
    let highDropH = ribbonBottomY - highBodyTopY

    // 1. Ribbon silhouette
    let fullRibbon = DashPath()
    fullRibbon.moveTo(58.0, lowBodyTopY)
    fullRibbon.lineTo(kneeStartX + 4.0, lowBodyTopY)
    fullRibbon.lineTo(kneeEndX + 4.0, highBodyTopY)
    fullRibbon.lineTo(trackEndX - 2.0, highBodyTopY)
    fullRibbon.lineTo(trackEndX - 2.0 - highDropH * slantK, ribbonBottomY)
    fullRibbon.lineTo(58.0 - lowDropH * slantK, ribbonBottomY)
    fullRibbon.close()

    canvas.save()
    canvas.clipPath(path: fullRibbon, evenOdd: false)

    // 2. Unlit slate body
    canvas.fillLinearGradient(
        rect: DashRect(x: 20.0, y: highBodyTopY, width: 820.0, height: highDropH),
        x1: 420.0, y1: highBodyTopY, x2: 420.0, y2: ribbonBottomY,
        colors: [rgba(84.0, 98.0, 116.0, 0.42), rgba(52.0, 62.0, 76.0, 0.30)]
    )

    // 3. Orange / red zones
    drawMotoZoneSlab(
        canvas: canvas, x0: orangeStartX, x1: redStartX - 3.0, liveX: liveX,
        topY: highBodyTopY, bottomY: ribbonBottomY, slantK: slantK,
        dimColors: [rgba(200.0, 92.0, 22.0, 0.42), rgba(160.0, 64.0, 16.0, 0.34)],
        litColors: [rgba(255.0, 170.0, 46.0), rgba(255.0, 98.0, 18.0)]
    )
    drawMotoZoneSlab(
        canvas: canvas, x0: redStartX + 2.0, x1: trackEndX - 2.0, liveX: liveX,
        topY: highBodyTopY, bottomY: ribbonBottomY, slantK: slantK,
        dimColors: [rgba(200.0, 30.0, 40.0, 0.40), rgba(150.0, 18.0, 26.0, 0.32)],
        litColors: [rgba(255.0, 60.0, 70.0), rgba(222.0, 18.0, 32.0)]
    )

    // 4. Live speed fill
    if speed > 0.4 {
        let normalMaxX = dMin(liveX, orangeStartX)
        if normalMaxX > 40.0 {
            let active = makeMotoSlabPath(x0: 20.0, x1: normalMaxX, topY: highBodyTopY, bottomY: ribbonBottomY, slantK: slantK)
            canvas.save()
            canvas.clipPath(path: active, evenOdd: false)
            canvas.fillLinearGradient(
                rect: DashRect(x: 0.0, y: highBodyTopY, width: dMax(1.0, normalMaxX + 4.0), height: highDropH),
                x1: 40.0, y1: highBodyTopY, x2: dMax(60.0, liveX), y2: highBodyTopY,
                colors: [rgba(10.0, 92.0, 170.0, 0.92), rgba(24.0, 176.0, 236.0, 0.96), rgba(190.0, 240.0, 255.0)]
            )
            canvas.fillLinearGradient(
                rect: DashRect(x: 0.0, y: highBodyTopY, width: normalMaxX + 4.0, height: highDropH * 0.45),
                x1: 0.0, y1: highBodyTopY, x2: 0.0, y2: highBodyTopY + highDropH * 0.45,
                colors: [rgba(255.0, 255.0, 255.0, 0.22), rgba(255.0, 255.0, 255.0, 0.0)]
            )
            canvas.restore()
        }

        // Leading slanted cursor
        canvas.save()
        let cursorGlow = inRed ? pal.crimson : (inOrange ? pal.orange : rgba(60.0, 228.0, 255.0, 0.95))
        canvas.setShadow(blur: 14.0, color: cursorGlow)
        canvas.drawLine(
            x1: liveX, y1: highBodyTopY - 2.0,
            x2: liveX - (highDropH + 2.0) * slantK, y2: ribbonBottomY,
            color: pal.white, width: 4.5
        )
        canvas.restore()
    }

    // Seam
    let seamTopX = kneeEndX + 4.0
    canvas.drawLine(
        x1: seamTopX, y1: highBodyTopY,
        x2: seamTopX - highDropH * slantK, y2: ribbonBottomY,
        color: rgba(8.0, 11.0, 16.0, 0.75), width: 3.0
    )
    canvas.restore()

    canvas.strokePath(path: fullRibbon, color: rgba(255.0, 255.0, 255.0, 0.18), lineWidth: 1.4)

    // 5. Top rising spine
    let whiteSpine = DashPath()
    whiteSpine.moveTo(lowStartX, lowTrackY)
    whiteSpine.lineTo(kneeStartX - 8.0, lowTrackY)
    whiteSpine.quadTo(kneeStartX, lowTrackY, kneeStartX + 6.0, lowTrackY - 12.0)
    whiteSpine.lineTo(kneeEndX - 8.0, highTrackY + 12.0)
    whiteSpine.quadTo(kneeEndX, highTrackY, kneeEndX + 8.0, highTrackY)
    whiteSpine.lineTo(orangeStartX - 3.0, highTrackY)
    canvas.strokePath(path: whiteSpine, color: pal.white, lineWidth: 5.0, cap: DashLineCap.butt, join: DashLineJoin.round, dash: nil)

    canvas.save()
    canvas.setShadow(blur: 9.0, color: rgba(255.0, 24.0, 38.0, 0.65))
    canvas.drawLine(x1: orangeStartX + 2.0, y1: highTrackY, x2: trackEndX, y2: highTrackY, color: pal.crimson, width: 5.5)
    canvas.restore()

    // 6. Ticks
    let upperTicks: [Double]
    if maxScale <= 65.0 {
        upperTicks = [20.0, 30.0, 40.0, 50.0, 60.0]
    } else if maxScale <= 85.0 {
        upperTicks = [20.0, 30.0, 40.0, 50.0, 60.0, 70.0, 80.0]
    } else if maxScale <= 105.0 {
        upperTicks = [20.0, 40.0, 60.0, 80.0, 100.0]
    } else {
        upperTicks = [20.0, 40.0, 60.0, 80.0, 100.0, 120.0]
    }

    let lowTicks: [Double] = [0.0, 10.0]
    for lv in lowTicks {
        let tx = motoSpeedX(lv, maxScale: maxScale, lowKneeSpeed: lowKneeSpeed, plateauStartX: plateauStartX, plateauMaxX: plateauMaxX)
        canvas.drawLine(x1: tx, y1: lowTrackY - 3.5, x2: tx, y2: lowTrackY + 5.0, color: rgba(8.0, 11.0, 16.0), width: 2.4)
        canvas.drawLine(x1: tx, y1: lowTrackY + 3.0, x2: tx - 2.5, y2: lowTrackY + 9.0, color: pal.white, width: 2.2)
    }

    let subCount = upperTicks.count * 2 - 1
    for i in 0..<subCount {
        let frac = toDouble(i) / toDouble(iMax(1, subCount - 1))
        let tickVal = lowKneeSpeed + frac * (maxScale - lowKneeSpeed)
        let tx = motoSpeedX(tickVal, maxScale: maxScale, lowKneeSpeed: lowKneeSpeed, plateauStartX: plateauStartX, plateauMaxX: plateauMaxX)
        let isMajor = (i % 2 == 0)
        canvas.drawLine(x1: tx, y1: highTrackY - 4.0, x2: tx, y2: highTrackY + 4.0, color: rgba(8.0, 11.0, 16.0), width: 2.6)
        canvas.drawLine(
            x1: tx + 1.0, y1: highTrackY + 3.5,
            x2: tx - 2.0, y2: highTrackY + (isMajor ? 10.0 : 7.0),
            color: tickVal >= orangeSpeed ? pal.crimson : rgba(226.0, 234.0, 244.0, 0.9),
            width: isMajor ? 2.4 : 1.6
        )
    }

    // 7. Slanted numerals
    let x0Pos = motoSpeedX(0.0, maxScale: maxScale, lowKneeSpeed: lowKneeSpeed, plateauStartX: plateauStartX, plateauMaxX: plateauMaxX)
    let x10Pos = motoSpeedX(10.0, maxScale: maxScale, lowKneeSpeed: lowKneeSpeed, plateauStartX: plateauStartX, plateauMaxX: plateauMaxX)
    canvas.drawText(
        text: "0", x: x0Pos + 2.0, y: lowTrackY - 22.0,
        size: 25.0, weight: DashFontWeight.heavy, color: pal.white,
        align: DashTextAlign.center, monoDigits: true, skew: 0.22
    )
    canvas.drawText(
        text: "10", x: x10Pos + 2.0, y: lowTrackY - 20.0,
        size: 18.0, weight: DashFontWeight.bold, color: rgba(226.0, 234.0, 244.0),
        align: DashTextAlign.center, monoDigits: true, skew: 0.20
    )
    for tickVal in upperTicks {
        let tx = motoSpeedX(tickVal, maxScale: maxScale, lowKneeSpeed: lowKneeSpeed, plateauStartX: plateauStartX, plateauMaxX: plateauMaxX) + 4.0
        let label = "\(toInt(tickVal))"
        let reached = speed + 0.5 >= tickVal
        if tickVal >= orangeSpeed {
            canvas.drawText(
                text: label, x: tx, y: highTrackY - 21.0,
                size: 24.0, weight: DashFontWeight.heavy,
                color: reached ? rgba(255.0, 220.0, 222.0) : rgba(68.0, 10.0, 14.0, 0.85),
                align: DashTextAlign.center, monoDigits: true,
                glowColor: rgba(255.0, 24.0, 38.0, 0.62), skew: 0.22,
                strokeColor: pal.crimson, strokeWidthPercent: -6.8
            )
        } else {
            canvas.drawText(
                text: label, x: tx, y: highTrackY - 20.0,
                size: 22.0, weight: DashFontWeight.heavy,
                color: reached ? pal.white : rgba(200.0, 212.0, 226.0, 0.78),
                align: DashTextAlign.center, monoDigits: true, skew: 0.22
            )
        }
    }
}

private func drawMotoBottomCapsules(canvas: NinebotThemeCanvas, s: NinebotThemeTelemetry, pal: MotoPalette) {
    let y = 414.0
    let h = 44.0
    let slant = 12.0
    let gap = 14.0
    let totalW = 808.0 - slant
    let w = (totalW - gap * 2.0) / 3.0
    let tabW = 62.0

    let caps: [MotoCapsuleSpec] = [
        MotoCapsuleSpec(label: "计时", value: s.formattedDuration, unit: "", inverted: true, accent: pal.cyan),
        MotoCapsuleSpec(label: "极速", value: fmt1(s.maxSpeedKmh), unit: "km/h", inverted: false, accent: rgba(255.0, 168.0, 70.0)),
        MotoCapsuleSpec(label: "均速", value: fmt1(s.avgSpeedKmh), unit: "km/h", inverted: false, accent: pal.cyan)
    ]

    for i in 0..<caps.count {
        let cap = caps[i]
        let x = 20.0 + toDouble(i) * (w + gap)
        let full = makeMotoSlantedRectPath(x: x, y: y, width: w, height: h, slantDx: slant)
        let tab = makeMotoSlantedRectPath(x: x, y: y, width: tabW, height: h, slantDx: slant)

        canvas.save()
        if cap.inverted {
            canvas.setShadow(blur: 10.0, color: rgba(220.0, 240.0, 255.0, 0.22))
        }
        canvas.fillPath(path: full, color: cap.inverted ? rgba(244.0, 249.0, 255.0, 0.97) : rgba(18.0, 26.0, 36.0, 0.86))
        canvas.restore()

        canvas.fillPath(path: tab, color: cap.inverted ? rgba(16.0, 146.0, 182.0) : rgba(255.0, 255.0, 255.0, 0.08))
        canvas.strokePath(path: full, color: cap.inverted ? pal.white : rgba(225.0, 235.0, 246.0, 0.82), lineWidth: 1.8)

        canvas.drawText(
            text: cap.label, x: x + tabW * 0.5 + slant * 0.5, y: y + h * 0.5,
            size: 15.0, weight: DashFontWeight.heavy,
            color: cap.inverted ? pal.white : pal.label, align: DashTextAlign.center
        )

        let valueRight = cap.unit.isEmpty ? (x + w - 16.0) : (x + w - 52.0)
        canvas.drawText(
            text: cap.value, x: valueRight, y: y + h * 0.5,
            size: 25.0, weight: DashFontWeight.heavy,
            color: cap.inverted ? rgba(14.0, 20.0, 30.0) : cap.accent,
            align: DashTextAlign.right, monoDigits: true, skew: 0.08
        )
        if !cap.unit.isEmpty {
            canvas.drawText(
                text: cap.unit, x: valueRight + 6.0, y: y + h * 0.5 + 3.0,
                size: 12.5, weight: DashFontWeight.bold, color: pal.muted, align: DashTextAlign.left
            )
        }
    }
}

private func makeMotoSlantedRectPath(x: Double, y: Double, width: Double, height: Double, slantDx: Double) -> DashPath {
    let p = DashPath()
    p.moveTo(x + slantDx, y)
    p.lineTo(x + slantDx + width, y)
    p.lineTo(x + width, y + height)
    p.lineTo(x, y + height)
    p.close()
    return p
}
