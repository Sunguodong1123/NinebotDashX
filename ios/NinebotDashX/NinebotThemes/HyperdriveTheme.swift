// Adapted from zyfzsi/NinebotDash v1.5.2, commit 6f69fda.
// Original source: https://github.com/zyfzsi/NinebotDash
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

// MARK: - Theme 5: HYPERDRIVE 超维引擎 (Cross-Platform Theme Source)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.

struct HyperPalette: Equatable, Sendable {
    let cyan: DashColor
    let violet: DashColor
    let magenta: DashColor
    let red: DashColor
    let green: DashColor
    let amber: DashColor
}

struct HyperStatCol: Equatable, Sendable {
    let label: String
    let value: String
    let color: DashColor
}

func drawHyperdriveTheme(canvas: NinebotThemeCanvas, powerFX: PowerFXState, s: NinebotThemeTelemetry) {
    let w = DASH_WIDTH
    let h = DASH_HEIGHT
    let pal = HyperPalette(
        cyan: rgba(0.0, 236.0, 255.0),
        violet: rgba(138.0, 92.0, 255.0),
        magenta: rgba(255.0, 46.0, 176.0),
        red: rgba(255.0, 44.0, 84.0),
        green: rgba(40.0, 255.0, 168.0),
        amber: rgba(255.0, 186.0, 48.0)
    )
    let cx = 300.0
    let cy = 256.0

    let maxScale = dMax(40.0, s.maxScaleKmh)
    let speed = dMax(0.0, s.speedKmh)
    let frac = dMin(speed / maxScale, 1.0)
    let meters = dMax(0.0, s.tripDistanceKm) * 1000.0
    let clock = snapshotClockSec(s)
    let inRed = speed >= maxScale * 0.875
    let pulse = inRed ? (0.5 + 0.5 * dSin(clock * 2.0 * DASH_PI * 1.6)) : 0.0
    let pr = computePowerReading(state: powerFX, s: s)
    let surge = pr.outputFrac

    // 1. Deep space background + nebulae
    canvas.fillLinearGradient(
        rect: DashRect(x: 0.0, y: 0.0, width: w, height: h),
        x1: 0.0, y1: 0.0, x2: w, y2: h,
        colors: [rgba(10.0, 4.0, 26.0), rgba(4.0, 3.0, 14.0), rgba(8.0, 3.0, 20.0)]
    )
    let heat = hyperSpeedColor(frac, pal: pal)
    canvas.drawRadialGlow(
        cx: cx, cy: cy, radius: 330.0,
        innerColor: withAlpha(heat, 0.10 + 0.14 * frac + 0.10 * pulse),
        outerColor: rgba(0.0, 0.0, 0.0, 0.0)
    )
    canvas.drawRadialGlow(
        cx: 720.0, cy: 430.0, radius: 280.0,
        innerColor: withAlpha(pal.magenta, 0.10),
        outerColor: rgba(0.0, 0.0, 0.0, 0.0)
    )
    canvas.drawRadialGlow(
        cx: 60.0, cy: 120.0, radius: 240.0,
        innerColor: withAlpha(pal.violet, 0.12),
        outerColor: rgba(0.0, 0.0, 0.0, 0.0)
    )

    if surge > 0.25 {
        let k = (surge - 0.25) / 0.75
        canvas.drawRadialGlow(
            cx: cx, cy: cy, radius: 250.0 + 90.0 * k,
            innerColor: powerHeatColor(surge, dark: true, alpha: 0.10 + 0.22 * k + 0.08 * pr.flash),
            outerColor: rgba(0.0, 0.0, 0.0, 0.0)
        )
    }

    // 2. Warp streaks (clipped away from native keep-out zones)
    drawHyperWarpStreaks(canvas: canvas, cx: cx, cy: cy, frac: frac, meters: meters, surge: surge, pal: pal)

    // 3. Redline / MAX pulse vignette
    if inRed || pr.level == PowerLevel.max {
        let redAlpha = inRed ? (0.20 + 0.30 * pulse) : 0.0
        let maxAlpha = pr.level == PowerLevel.max ? (0.16 + 0.30 * pr.flash) : 0.0
        let a = dMax(redAlpha, maxAlpha)
        let edge = inRed ? pal.red : powerHeatColor(surge, dark: true)
        canvas.fillLinearGradient(
            rect: DashRect(x: 0.0, y: 48.0, width: 70.0, height: h - 48.0),
            x1: 0.0, y1: 0.0, x2: 70.0, y2: 0.0,
            colors: [withAlpha(edge, a), withAlpha(edge, 0.0)]
        )
        canvas.fillLinearGradient(
            rect: DashRect(x: 0.0, y: h - 60.0, width: w, height: 60.0),
            x1: 0.0, y1: h, x2: 0.0, y2: h - 60.0,
            colors: [withAlpha(edge, a), withAlpha(edge, 0.0)]
        )
    }

    // 4. Reactor
    drawHyperReactor(canvas: canvas, cx: cx, cy: cy, s: s, frac: frac, maxScale: maxScale, meters: meters, pulse: pulse, power: pr, pal: pal)

    // 5. Header, rails, trip panel
    drawHyperHeader(canvas: canvas, s: s, pal: pal)
    drawHyperEnergyRail(canvas: canvas, s: s, pal: pal)
    drawHyperGRail(canvas: canvas, g: s.longitudinalG, pal: pal)
    drawHyperTripPanel(canvas: canvas, rect: DashRect(x: 514.0, y: 284.0, width: 318.0, height: 180.0), s: s, maxScale: maxScale, pal: pal)
}

private func drawHyperWarpStreaks(canvas: NinebotThemeCanvas, cx: Double, cy: Double, frac: Double, meters: Double, surge: Double, pal: HyperPalette) {
    canvas.save()
    let clip = DashPath()
    clip.addRect(DashRect(x: 0.0, y: 48.0, width: DASH_WIDTH, height: DASH_HEIGHT - 48.0))
    clip.addRect(NINEBOT_RIGHT_BOX.insetBy(dx: -6.0, dy: -6.0))
    canvas.clipPath(path: clip, evenOdd: true)

    let travel = 560.0
    let innerR = 206.0
    for i in 0..<64 {
        let theta = hashUnit(i, 11) * 2.0 * DASH_PI
        let lane = 0.55 + 0.45 * hashUnit(i, 23)
        let phase = hashUnit(i, 37) * travel
        let moved = dRem(meters * 14.0 * lane, travel)
        let r = innerR + dRem(phase + moved, travel)
        let len = (4.0 + (12.0 + 84.0 * lane) * frac) * (1.0 + 0.8 * surge)
        let dx = dCos(theta)
        let dy = dSin(theta)
        let fadeIn = dMin(1.0, (r - innerR) / 140.0)
        let alpha = dMin(0.95, (0.12 + 0.55 * frac) * (1.0 + 0.7 * surge)) * fadeIn * (0.45 + 0.55 * lane)
        let base = (i % 3 == 0) ? pal.magenta : ((i % 3 == 1) ? pal.cyan : pal.violet)
        canvas.drawLine(
            x1: cx + dx * r, y1: cy + dy * r,
            x2: cx + dx * (r + len), y2: cy + dy * (r + len),
            color: withAlpha(base, alpha),
            width: 1.6 + 1.2 * lane,
            cap: DashLineCap.round
        )
    }
    canvas.restore()
}

private func drawHyperReactor(
    canvas: NinebotThemeCanvas,
    cx: Double,
    cy: Double,
    s: NinebotThemeTelemetry,
    frac: Double,
    maxScale: Double,
    meters: Double,
    pulse: Double,
    power: PowerReading,
    pal: HyperPalette
) {
    let ringR = 180.0
    let startDeg = 135.0
    let sweep = 270.0

    // Core backplate
    canvas.drawRadialGradient(
        cx: cx, cy: cy, radius: 214.0,
        colors: [rgba(10.0, 5.0, 26.0, 0.96), rgba(10.0, 5.0, 26.0, 0.86), rgba(10.0, 5.0, 26.0, 0.0)],
        locations: [0.0, 0.72, 1.0]
    )

    // Outer hairline + HUD brackets
    canvas.drawArc(
        cx: cx, cy: cy, radius: 200.0,
        startDeg: startDeg, endDeg: startDeg + sweep,
        color: withAlpha(pal.cyan, 0.22), lineWidth: 1.5, cap: DashLineCap.round
    )
    let brackets: [Double] = [180.0, 270.0, 360.0]
    for a in brackets {
        canvas.drawArc(
            cx: cx, cy: cy, radius: 200.0,
            startDeg: a - 5.0, endDeg: a + 5.0,
            color: withAlpha(pal.cyan, 0.85), lineWidth: 3.0, cap: DashLineCap.butt
        )
    }

    // Segmented speed ring
    let segments = 60
    let segSpan = sweep / toDouble(segments)
    let litSegs = s.speedKmh > 0.3 ? iMin(segments, iMax(1, ceilInt(frac * toDouble(segments)))) : 0
    for i in 0..<segments {
        let a0 = startDeg + toDouble(i) * segSpan + 0.7
        let a1 = startDeg + toDouble(i + 1) * segSpan - 0.7
        let t = toDouble(i + 1) / toDouble(segments)
        if i < litSegs {
            let col = hyperSpeedColor(t, pal: pal)
            let headBoost = toDouble(iMax(0, 6 - (litSegs - 1 - i))) / 6.0
            canvas.drawArc(
                cx: cx, cy: cy, radius: ringR,
                startDeg: a0, endDeg: a1,
                color: withAlpha(col, 0.20 + 0.15 * headBoost), lineWidth: 34.0, cap: DashLineCap.butt
            )
            canvas.drawArc(
                cx: cx, cy: cy, radius: ringR,
                startDeg: a0, endDeg: a1,
                color: mixColor(col, rgba(255.0, 255.0, 255.0), headBoost * 0.55),
                lineWidth: 20.0, cap: DashLineCap.butt
            )
        } else {
            let redZone = t > 0.875
            canvas.drawArc(
                cx: cx, cy: cy, radius: ringR,
                startDeg: a0, endDeg: a1,
                color: redZone ? withAlpha(pal.red, 0.22) : rgba(255.0, 255.0, 255.0, 0.07),
                lineWidth: 20.0, cap: DashLineCap.butt
            )
        }
    }

    // Comet head
    if s.speedKmh > 0.3 {
        let tipRad = (startDeg + frac * sweep) * DASH_PI / 180.0
        let tx = cx + dCos(tipRad) * ringR
        let ty = cy + dSin(tipRad) * ringR
        let col = hyperSpeedColor(frac, pal: pal)
        canvas.drawRadialGlow(cx: tx, cy: ty, radius: 34.0, innerColor: withAlpha(col, 0.85), outerColor: withAlpha(col, 0.0))
        canvas.fillCircle(cx: tx, cy: ty, radius: 7.0, color: rgba(255.0, 255.0, 255.0))
    }

    // Ticks + numerals
    let maxInt = toInt(maxScale)
    var v = 0
    while v <= maxInt {
        let t = toDouble(v) / toDouble(iMax(1, maxInt))
        let rad = (startDeg + t * sweep) * DASH_PI / 180.0
        let major = (v % 10 == 0)
        let lit = toDouble(v) <= s.speedKmh + 0.5
        let r0 = 166.0
        let r1 = major ? 154.0 : 160.0
        canvas.drawLine(
            x1: cx + dCos(rad) * r0, y1: cy + dSin(rad) * r0,
            x2: cx + dCos(rad) * r1, y2: cy + dSin(rad) * r1,
            color: lit ? rgba(240.0, 250.0, 255.0, 0.95) : rgba(170.0, 160.0, 220.0, 0.40),
            width: major ? 2.6 : 1.5
        )
        if major {
            let lr = 140.0
            canvas.drawText(
                text: "\(v)",
                x: cx + dCos(rad) * lr, y: cy + dSin(rad) * lr,
                size: 14.0, weight: DashFontWeight.bold,
                color: lit ? rgba(240.0, 250.0, 255.0) : rgba(160.0, 150.0, 210.0, 0.70),
                align: DashTextAlign.center, monoDigits: true
            )
        }
        v += 5
    }

    // Turbine rings
    let spin = dRem(meters * 9.0, 360.0)
    for k in 0..<18 {
        let a = toDouble(k) * 20.0 + spin
        let col = power.outputFrac > 0.3
            ? powerHeatColor(power.outputFrac, dark: true, alpha: 0.35 + 0.45 * power.outputFrac)
            : withAlpha(pal.violet, 0.55)
        canvas.drawArc(
            cx: cx, cy: cy, radius: 124.0,
            startDeg: a, endDeg: a + 9.0,
            color: col, lineWidth: 3.0 + 2.0 * power.outputFrac, cap: DashLineCap.butt
        )
    }
    for k in 0..<6 {
        let a = toDouble(k) * 60.0 - spin * 0.6
        canvas.drawArc(
            cx: cx, cy: cy, radius: 116.0,
            startDeg: a, endDeg: a + 34.0,
            color: withAlpha(pal.cyan, 0.30), lineWidth: 1.6, cap: DashLineCap.round
        )
    }

    // Inner adrenaline power ring
    drawPowerArc(
        canvas: canvas, cx: cx, cy: cy, radius: 104.0, lineWidth: 8.0,
        startDeg: 135.0, regenSweep: 27.0, outputSweep: 243.0, segments: 36, reading: power, dark: true
    )

    // Drive mode tag
    let mode: String
    let modeColor: DashColor
    if s.speedKmh < 1.5 {
        mode = "STANDBY"
        modeColor = pal.green
    } else if frac < 0.5 {
        mode = "CRUISE"
        modeColor = pal.cyan
    } else if frac < 0.75 {
        mode = "HYPER"
        modeColor = rgba(pal.violet.r + 40.0, pal.violet.g + 40.0, pal.violet.b)
    } else if frac < 0.875 {
        mode = "OVERDRIVE"
        modeColor = pal.magenta
    } else {
        mode = "WARP"
        modeColor = rgba(pal.red.r, pal.red.g + 60.0 * (1.0 - pulse), pal.red.b + 60.0 * (1.0 - pulse))
    }
    canvas.drawText(
        text: mode, x: cx, y: cy - 70.0,
        size: 14.0, weight: DashFontWeight.heavy, color: modeColor,
        align: DashTextAlign.center, monoDigits: false,
        glowColor: withAlpha(modeColor, 0.7), skew: 0.0, kern: 3.2
    )

    // Chrome gradient speed digits
    let speedText = "\(iMax(0, roundInt(s.speedKmh)))"
    let digitSize = speedText.count >= 3 ? 92.0 : 116.0
    let glowCol = hyperSpeedColor(frac, pal: pal)
    canvas.drawGradientText(
        text: speedText, x: cx - 2.0, y: cy - 4.0, size: digitSize,
        colors: [rgba(255.0, 255.0, 255.0), rgba(214.0, 236.0, 255.0), mixColor(glowCol, rgba(255.0, 255.0, 255.0), 0.25)],
        glowColor: withAlpha(glowCol, 0.75 + 0.25 * pulse),
        skew: 0.12, align: DashTextAlign.center, kern: 0.0, horizontal: false
    )
    canvas.drawText(
        text: "KM/H", x: cx, y: cy + 54.0,
        size: 13.0, weight: DashFontWeight.heavy, color: rgba(170.0, 200.0, 255.0, 0.85),
        align: DashTextAlign.center, monoDigits: false, glowColor: nil, skew: 0.0, kern: 4.0
    )

    // Power readout inside bottom portal
    let parts = splitPowerValue(power.watts)
    let pAccent = powerAccent(power, dark: true)
    canvas.drawText(
        text: parts.value, x: cx + 6.0, y: cy + 86.0,
        size: 24.0 + 8.0 * power.outputFrac, weight: DashFontWeight.heavy,
        color: power.isRegen ? powerRegenColor(dark: true) : rgba(250.0, 250.0, 255.0),
        align: DashTextAlign.right, monoDigits: true,
        glowColor: power.isOutput ? withAlpha(pAccent, 0.35 + 0.55 * power.outputFrac) : nil
    )
    canvas.drawText(
        text: parts.unit, x: cx + 12.0, y: cy + 90.0,
        size: 14.0, weight: DashFontWeight.heavy, color: pAccent, align: DashTextAlign.left
    )
    let tagText = power.level == PowerLevel.unavailable ? "POWER" : power.level.en
    let tagColor = (power.level == PowerLevel.idle || power.level == PowerLevel.unavailable) ? rgba(170.0, 164.0, 220.0) : pAccent
    canvas.drawText(
        text: tagText, x: cx, y: cy + 113.0,
        size: 12.0, weight: DashFontWeight.heavy, color: tagColor,
        align: DashTextAlign.center, monoDigits: false,
        glowColor: power.level == PowerLevel.max ? withAlpha(pAccent, 0.5 + 0.5 * power.flash) : nil,
        skew: 0.0, kern: 3.0
    )
}

private func drawHyperHeader(canvas: NinebotThemeCanvas, s: NinebotThemeTelemetry, pal: HyperPalette) {
    canvas.drawGradientText(
        text: "HYPERDRIVE", x: 24.0, y: 70.0, size: 18.0,
        colors: [pal.cyan, pal.magenta],
        glowColor: withAlpha(pal.violet, 0.6),
        skew: 0.18, align: DashTextAlign.left, kern: 2.6, horizontal: true
    )
    canvas.drawText(
        text: "\(s.compassLabel) \(fmtDeg3(s.headingDegrees))°", x: 24.0, y: 96.0,
        size: 14.0, weight: DashFontWeight.bold, color: rgba(170.0, 164.0, 220.0),
        align: DashTextAlign.left, monoDigits: true
    )

    let isCtrl = s.telemetrySource == NinebotThemeSpeedSource.externalController && s.bleConnected
    let isBLE = (s.telemetrySource == NinebotThemeSpeedSource.vehicleBLE && s.bleConnected) || isCtrl
    let label: String
    let dot: DashColor
    if isCtrl {
        label = "外控实时"
        dot = pal.green
    } else if isBLE {
        label = "BLE 实时"
        dot = pal.green
    } else if s.isSimulated {
        label = "模拟骑行"
        dot = rgba(pal.violet.r + 40.0, pal.violet.g + 40.0, pal.violet.b)
    } else if s.hasGPSFix {
        label = ("GPS " + (s.gpsAccuracyMeters > 0.0 ? "±\(fmt0(s.gpsAccuracyMeters))m" : "实时"))
        dot = pal.green
    } else {
        label = "GPS 定位中"
        dot = pal.amber
    }
    let chip = DashRect(x: 470.0, y: 60.0, width: 132.0, height: 26.0)
    canvas.drawPill(rect: chip, fill: rgba(255.0, 255.0, 255.0, 0.05), stroke: withAlpha(dot, 0.6), radius: 13.0)
    canvas.drawRadialGlow(cx: chip.minX + 15.0, cy: chip.midY, radius: 10.0, innerColor: withAlpha(dot, 0.8), outerColor: withAlpha(dot, 0.0))
    canvas.fillCircle(cx: chip.minX + 15.0, cy: chip.midY, radius: 3.8, color: dot)
    canvas.drawText(
        text: label, x: chip.minX + 27.0, y: chip.midY,
        size: 13.0, weight: DashFontWeight.bold, color: rgba(236.0, 240.0, 255.0),
        align: DashTextAlign.left, monoDigits: true
    )
}

private func drawHyperEnergyRail(canvas: NinebotThemeCanvas, s: NinebotThemeTelemetry, pal: HyperPalette) {
    let bat = resolveBatteryPresentation(s: s)
    let pct = bat.percent
    let level = toDouble(pct ?? 0) / 100.0
    let col: DashColor
    if let p = pct {
        if p <= 20 {
            col = pal.red
        } else if p <= 50 {
            col = pal.amber
        } else {
            col = pal.green
        }
    } else if bat.voltageText != nil {
        col = pal.cyan
    } else {
        col = rgba(150.0, 146.0, 190.0)
    }

    canvas.drawText(
        text: bat.tag, x: 24.0, y: 134.0,
        size: 13.0, weight: DashFontWeight.bold, color: rgba(170.0, 164.0, 220.0), align: DashTextAlign.left
    )
    let pctSize = bat.percentText.count >= 5 ? 19.5 : 23.0
    canvas.drawText(
        text: bat.percentText, x: 24.0, y: 158.0,
        size: pctSize, weight: DashFontWeight.heavy, color: pct != nil ? rgba(245.0, 248.0, 255.0) : rgba(150.0, 146.0, 190.0),
        align: DashTextAlign.left, monoDigits: true
    )

    let cells = 12
    let top = 178.0
    let cellH = 13.0
    let gap = 4.0
    let x = 26.0
    let w = 40.0
    let litCells = pct == nil ? 0 : iMax(level > 0.0 ? 1 : 0, roundInt(level * toDouble(cells)))
    for i in 0..<cells {
        let fromBottom = cells - 1 - i
        let y = top + toDouble(i) * (cellH + gap)
        let r = DashRect(x: x, y: y, width: w, height: cellH)
        let p = DashPath()
        p.addRoundedRect(r, 3.0)
        canvas.save()
        if fromBottom < litCells {
            canvas.setShadow(blur: 8.0, color: withAlpha(col, 0.7))
            canvas.fillPath(path: p, color: col)
        } else {
            canvas.fillPath(path: p, color: rgba(255.0, 255.0, 255.0, 0.07))
        }
        canvas.restore()
    }

    let rangeText: String
    let rangeLabel: String
    let rangeColor: DashColor
    if let vt = bat.voltageText {
        rangeLabel = "电压"
        rangeText = vt
        rangeColor = pal.cyan
    } else {
        if let rng = s.vehicleRangeKm {
            rangeLabel = "续航"
            rangeText = "\(fmt0(rng)) km"
            rangeColor = col
        } else {
            rangeLabel = "海拔"
            rangeText = "\(s.altitudeText) m"
            rangeColor = rgba(236.0, 240.0, 255.0)
        }
    }
    canvas.drawText(
        text: rangeLabel, x: 24.0, y: 404.0,
        size: 13.0, weight: DashFontWeight.bold, color: rgba(170.0, 164.0, 220.0), align: DashTextAlign.left
    )
    canvas.drawText(
        text: rangeText, x: 24.0, y: 428.0,
        size: 20.0, weight: DashFontWeight.heavy,
        color: rangeColor,
        align: DashTextAlign.left, monoDigits: true
    )
}

private func drawHyperGRail(canvas: NinebotThemeCanvas, g: Double, pal: HyperPalette) {
    let track = DashRect(x: 584.0, y: 118.0, width: 14.0, height: 142.0)
    let midY = track.midY
    canvas.drawPill(rect: track, fill: rgba(255.0, 255.0, 255.0, 0.06), stroke: rgba(180.0, 170.0, 255.0, 0.25), radius: 7.0)

    let clamped = dClamp(g, -1.0, 1.0)
    let len = dAbs(clamped) * (track.height * 0.5 - 2.0)
    if len > 2.0 {
        let accel = clamped > 0.0
        let r = accel
            ? DashRect(x: track.minX + 2.0, y: midY - len, width: track.width - 4.0, height: len)
            : DashRect(x: track.minX + 2.0, y: midY, width: track.width - 4.0, height: len)
        let c0 = accel ? pal.cyan : pal.magenta
        let c1 = accel ? pal.green : pal.red
        let barPath = DashPath()
        barPath.addRoundedRect(r, 5.0)
        canvas.save()
        canvas.clipPath(path: barPath, evenOdd: false)
        canvas.fillLinearGradient(
            rect: r, x1: r.midX, y1: midY, x2: r.midX, y2: accel ? r.minY : r.maxY,
            colors: [c0, c1]
        )
        canvas.restore()
        let tipY = accel ? r.minY : r.maxY
        canvas.drawRadialGlow(cx: track.midX, cy: tipY, radius: 16.0, innerColor: withAlpha(c1, 0.8), outerColor: withAlpha(c1, 0.0))
    }

    canvas.drawLine(x1: track.minX - 6.0, y1: midY, x2: track.maxX + 4.0, y2: midY, color: rgba(255.0, 255.0, 255.0, 0.85), width: 2.0)
    canvas.drawText(
        text: "加速", x: track.minX - 10.0, y: track.minY + 8.0,
        size: 12.5, weight: DashFontWeight.bold, color: rgba(120.0, 236.0, 220.0, 0.85), align: DashTextAlign.right
    )
    canvas.drawText(
        text: "制动", x: track.minX - 10.0, y: track.maxY - 8.0,
        size: 12.5, weight: DashFontWeight.bold, color: rgba(255.0, 120.0, 170.0, 0.85), align: DashTextAlign.right
    )
    let gStr = dAbs(g) < 0.03 ? "0.00" : fmtSigned2(g)
    canvas.drawText(
        text: gStr, x: track.minX - 10.0, y: midY - 1.0,
        size: 19.0, weight: DashFontWeight.heavy, color: rgba(245.0, 248.0, 255.0),
        align: DashTextAlign.right, monoDigits: true
    )
    canvas.drawText(
        text: "G", x: track.minX - 10.0, y: midY + 20.0,
        size: 12.0, weight: DashFontWeight.heavy, color: rgba(170.0, 164.0, 220.0), align: DashTextAlign.right
    )
}

private func drawHyperTripPanel(canvas: NinebotThemeCanvas, rect: DashRect, s: NinebotThemeTelemetry, maxScale: Double, pal: HyperPalette) {
    let c = 16.0
    let shape = DashPath()
    shape.moveTo(rect.minX + c, rect.minY)
    shape.lineTo(rect.maxX, rect.minY)
    shape.lineTo(rect.maxX, rect.maxY - c)
    shape.lineTo(rect.maxX - c, rect.maxY)
    shape.lineTo(rect.minX, rect.maxY)
    shape.lineTo(rect.minX, rect.minY + c)
    shape.close()

    canvas.fillPath(path: shape, color: rgba(14.0, 8.0, 34.0, 0.86))

    // Gradient neon border
    canvas.save()
    canvas.clipStrokedPath(path: shape, lineWidth: 1.8)
    canvas.fillLinearGradient(
        rect: rect.insetBy(dx: -2.0, dy: -2.0),
        x1: rect.minX, y1: rect.minY, x2: rect.maxX, y2: rect.maxY,
        colors: [withAlpha(pal.cyan, 0.85), withAlpha(pal.violet, 0.5), withAlpha(pal.magenta, 0.85)]
    )
    canvas.restore()

    // Stats row
    let tripVal = s.tripDistanceKm >= 100.0 ? fmt1(s.tripDistanceKm) : fmt2(s.tripDistanceKm)
    let cols: [HyperStatCol] = [
        HyperStatCol(label: "里程", value: tripVal, color: rgba(245.0, 248.0, 255.0)),
        HyperStatCol(label: "计时", value: s.formattedDuration, color: pal.cyan),
        HyperStatCol(label: "极速", value: fmt1(s.maxSpeedKmh), color: rgba(255.0, 120.0, 196.0))
    ]
    let colW = (rect.width - 32.0) / 3.0
    for i in 0..<cols.count {
        let col = cols[i]
        let x = rect.minX + 18.0 + toDouble(i) * colW
        canvas.drawText(
            text: col.label, x: x, y: rect.minY + 20.0,
            size: 12.5, weight: DashFontWeight.bold, color: rgba(170.0, 164.0, 220.0), align: DashTextAlign.left
        )
        canvas.drawText(
            text: col.value, x: x, y: rect.minY + 46.0,
            size: 22.0, weight: DashFontWeight.heavy, color: col.color,
            align: DashTextAlign.left, monoDigits: true
        )
        if i > 0 {
            canvas.drawLine(
                x1: x - 10.0, y1: rect.minY + 14.0,
                x2: x - 10.0, y2: rect.minY + 54.0,
                color: rgba(255.0, 255.0, 255.0, 0.10), width: 1.2
            )
        }
    }

    // Speed trace
    let chart = DashRect(x: rect.minX + 18.0, y: rect.minY + 90.0, width: rect.width - 36.0, height: rect.height - 104.0)
    canvas.drawText(
        text: "速度曲线", x: chart.minX, y: rect.minY + 74.0,
        size: 12.5, weight: DashFontWeight.bold, color: rgba(170.0, 164.0, 220.0), align: DashTextAlign.left
    )
    canvas.drawText(
        text: "均速 \(fmt1(s.avgSpeedKmh)) km/h", x: chart.maxX, y: rect.minY + 74.0,
        size: 13.0, weight: DashFontWeight.heavy, color: pal.cyan,
        align: DashTextAlign.right, monoDigits: true
    )

    let samples: [Double] = s.speedHistory.isEmpty ? [0.0, s.speedKmh] : s.speedHistory
    let peak = dMax(maxScale, listMaxDouble(samples, 0.0) * 1.05)
    let n = iMax(2, samples.count)

    var pts: [DashPoint] = []
    for idx in 0..<samples.count {
        let px = chart.minX + chart.width * toDouble(idx) / toDouble(n - 1)
        let py = chart.maxY - dClamp(samples[idx] / peak, 0.0, 1.0) * chart.height
        pts.append(DashPoint(x: px, y: py))
    }

    // avg guide
    let avgY = chart.maxY - dClamp(s.avgSpeedKmh / peak, 0.0, 1.0) * chart.height
    let guidePath = DashPath()
    guidePath.moveTo(chart.minX, avgY)
    guidePath.lineTo(chart.maxX, avgY)
    canvas.strokePath(
        path: guidePath, color: withAlpha(pal.cyan, 0.35),
        lineWidth: 1.4, cap: DashLineCap.butt, join: DashLineJoin.miter, dash: [5.0, 5.0]
    )

    guard pts.count >= 2 else { return }
    let line = DashPath()
    line.moveTo(pts[0].x, pts[0].y)
    for i in 1..<pts.count {
        let midX = (pts[i - 1].x + pts[i].x) * 0.5
        let midY = (pts[i - 1].y + pts[i].y) * 0.5
        line.quadTo(pts[i - 1].x, pts[i - 1].y, midX, midY)
    }
    let lastPt = pts[pts.count - 1]
    line.lineTo(lastPt.x, lastPt.y)

    let area = DashPath()
    area.addPath(line)
    area.lineTo(lastPt.x, chart.maxY)
    area.lineTo(pts[0].x, chart.maxY)
    area.close()

    canvas.save()
    canvas.clipPath(path: area, evenOdd: false)
    canvas.fillLinearGradient(
        rect: chart, x1: 0.0, y1: chart.minY, x2: 0.0, y2: chart.maxY,
        colors: [withAlpha(pal.magenta, 0.38), withAlpha(pal.violet, 0.0)]
    )
    canvas.restore()

    // Glow underlay
    canvas.strokePath(
        path: line, color: withAlpha(pal.magenta, 0.35),
        lineWidth: 7.0, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil
    )

    // Gradient stroke cyan -> magenta
    canvas.save()
    canvas.clipStrokedPath(path: line, lineWidth: 2.8, cap: DashLineCap.round, join: DashLineJoin.round)
    canvas.fillLinearGradient(
        rect: chart.insetBy(dx: -4.0, dy: -4.0),
        x1: chart.minX, y1: 0.0, x2: chart.maxX, y2: 0.0,
        colors: [pal.cyan, pal.magenta]
    )
    canvas.restore()

    canvas.drawRadialGlow(
        cx: lastPt.x, cy: lastPt.y, radius: 14.0,
        innerColor: rgba(255.0, 120.0, 210.0, 0.9), outerColor: rgba(255.0, 46.0, 176.0, 0.0)
    )
    canvas.fillCircle(cx: lastPt.x, cy: lastPt.y, radius: 4.5, color: rgba(255.0, 255.0, 255.0))
}

private func hyperSpeedColor(_ t: Double, pal: HyperPalette) -> DashColor {
    let stops: [ColorStop] = [
        ColorStop(pos: 0.00, r: pal.cyan.r, g: pal.cyan.g, b: pal.cyan.b),
        ColorStop(pos: 0.50, r: pal.violet.r, g: pal.violet.g, b: pal.violet.b),
        ColorStop(pos: 0.78, r: pal.magenta.r, g: pal.magenta.g, b: pal.magenta.b),
        ColorStop(pos: 0.92, r: pal.red.r, g: pal.red.g, b: pal.red.b),
        ColorStop(pos: 1.00, r: pal.red.r, g: pal.red.g, b: pal.red.b)
    ]
    let x = dClamp(t, 0.0, 1.0)
    for i in 1..<stops.count {
        if x <= stops[i].pos {
            let a = stops[i - 1]
            let b = stops[i]
            let k = (x - a.pos) / dMax(0.0001, b.pos - a.pos)
            return rgba(a.r + (b.r - a.r) * k, a.g + (b.g - a.g) * k, a.b + (b.b - a.b) * k)
        }
    }
    return pal.red
}
