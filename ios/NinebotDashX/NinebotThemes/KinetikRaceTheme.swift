// Adapted from zyfzsi/NinebotDash v1.5.2, commit 6f69fda.
// Original source: https://github.com/zyfzsi/NinebotDash
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

// MARK: - Kinetik Race Theme (Cross-Platform Theme Source)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.
//
// Design DNA:
//   - Deep obsidian motorsport cockpit (#09070B) with subtle dark blueprint grid & chamfered bezel
//     strictly contoured outside Ninebot native keep-out zones (top 0..48, right box 616..844 x 48..268).
//   - Iconic center open-bottom ring dedicated to real-time motor power (output clockwise 180->392 deg,
//     regen counter-clockwise 180->146 deg), automatically cross-fading to longitudinal G-force when
//     power telemetry is unavailable.
//   - Pure white high-contrast hero typography, racing crimson redline glow & shift/peak ring indicator,
//     top-left underline-accent stat grid, sleek slim horizontal telemetry bars, dual full-length bottom
//     bars (white + crimson), and right-wing stacked time/peak readouts with glowing delta bar.

final class KinetikFXState {
    var lastStamp: Double = -1.0
    var lastInput: NinebotThemeTelemetry?
    var powerMix: Double = 1.0
    var outputFill: Double = 0.0
    var regenFill: Double = 0.0
    var holdFill: Double = 0.0
    var scaleKW: Double = 0.5
    var redlineGlow: Double = 0.0
    var batFill: Double = 0.0
    var secFill: Double = 0.0
    var deltaFill: Double = 0.0
    var peakAbsG: Double = 0.0
    var loadIntensity: Double = 0.0

    init() {}
}

func updateKinetikFX(
    fx: KinetikFXState,
    s: NinebotThemeTelemetry,
    reading: PowerReading,
    bat: BatteryPresentation
) {
    guard fx.lastInput != s else { return }
    fx.lastInput = s
    let now = snapshotClockSec(s)
    let dt = (fx.lastStamp > 0.0 && now > fx.lastStamp) ? (now - fx.lastStamp) : -1.0
    let snap = (dt <= 0.0 || dt > 2.0)

    let hasPower = (s.vehiclePowerWatts != nil)
    let targetPowerMix = hasPower ? 1.0 : 0.0

    let targetScaleKW = dMax(0.5, reading.outputScale / 1000.0)
    let gDeadzone = 0.03
    let gMax = 0.65
    let gSpan = gMax - gDeadzone
    let gRaw = s.longitudinalG
    let gPos = gRaw > gDeadzone ? dClamp((gRaw - gDeadzone) / gSpan, 0.0, 1.0) : 0.0
    let gNeg = gRaw < -gDeadzone ? dClamp((-gRaw - gDeadzone) / gSpan, 0.0, 1.0) : 0.0

    let absG = dAbs(gRaw)
    if snap {
        fx.peakAbsG = absG > gDeadzone ? absG : 0.0
    } else if absG > fx.peakAbsG {
        fx.peakAbsG = absG
    } else if s.speedKmh < 0.5 && s.tripDistanceKm < 0.01 {
        fx.peakAbsG = 0.0
    }

    let gPeakFrac = fx.peakAbsG > gDeadzone ? dClamp((fx.peakAbsG - gDeadzone) / gSpan, 0.0, 1.0) : 0.0

    let targetOut = hasPower ? reading.outputFrac : gPos
    let targetReg = hasPower ? reading.regenFrac : gNeg
    let targetHold = hasPower ? reading.holdFrac : gPeakFrac
    let targetRedline = dClamp((targetOut - 0.64) / 0.36, 0.0, 1.0)
    let targetLoad = dClamp(dMax(targetOut, targetReg * 0.7), 0.0, 1.0)

    let targetBat: Double
    if let pct = bat.percent {
        targetBat = dClamp(toDouble(pct) / 100.0, 0.0, 1.0)
    } else {
        if let volt = bat.voltageVolts {
            let nom = toDouble(s.batteryNominalVoltage ?? 72)
            let lo = nom * 0.88
            let hi = nom * 1.14
            targetBat = dClamp((volt - lo) / dMax(1.0, hi - lo), 0.0, 1.0)
        } else if s.hasGPSFix {
            targetBat = dClamp(1.0 - dMax(0.0, s.gpsAccuracyMeters - 2.0) / 28.0, 0.15, 1.0)
        } else {
            targetBat = 0.18
        }
    }

    let targetSec: Double
    if let rng = s.vehicleRangeKm {
        targetSec = dClamp(rng / 80.0, 0.0, 1.0)
    } else {
        targetSec = dClamp(dMax(0.0, s.altitudeMeters) / 400.0, 0.06, 1.0)
    }

    let speedDelta = s.speedKmh - s.avgSpeedKmh
    let targetDelta = dClamp(speedDelta / 28.0, -1.0, 1.0)

    if snap {
        fx.powerMix = targetPowerMix
        fx.outputFill = targetOut
        fx.regenFill = targetReg
        fx.holdFill = targetHold
        fx.scaleKW = targetScaleKW
        fx.redlineGlow = targetRedline
        fx.batFill = targetBat
        fx.secFill = targetSec
        fx.deltaFill = targetDelta
        fx.loadIntensity = targetLoad
    } else {
        let aMode = 1.0 - dExp(-dt / 0.18)
        fx.powerMix += (targetPowerMix - fx.powerMix) * aMode

        let outTau = targetOut >= fx.outputFill ? 0.045 : 0.15
        let aOut = 1.0 - dExp(-dt / outTau)
        fx.outputFill += (targetOut - fx.outputFill) * aOut

        let regTau = targetReg >= fx.regenFill ? 0.05 : 0.16
        let aReg = 1.0 - dExp(-dt / regTau)
        fx.regenFill += (targetReg - fx.regenFill) * aReg

        let holdTau = targetHold >= fx.holdFill ? 0.035 : 0.18
        let aHold = 1.0 - dExp(-dt / holdTau)
        fx.holdFill += (targetHold - fx.holdFill) * aHold

        let aScale = 1.0 - dExp(-dt / 0.25)
        fx.scaleKW += (targetScaleKW - fx.scaleKW) * aScale

        let redTau = targetRedline >= fx.redlineGlow ? 0.09 : 0.22
        let aRed = 1.0 - dExp(-dt / redTau)
        fx.redlineGlow += (targetRedline - fx.redlineGlow) * aRed

        let aSlow = 1.0 - dExp(-dt / 0.28)
        fx.batFill += (targetBat - fx.batFill) * aSlow
        fx.secFill += (targetSec - fx.secFill) * aSlow

        let aDelta = 1.0 - dExp(-dt / 0.14)
        fx.deltaFill += (targetDelta - fx.deltaFill) * aDelta

        let aLoad = 1.0 - dExp(-dt / 0.12)
        fx.loadIntensity += (targetLoad - fx.loadIntensity) * aLoad
    }

    fx.lastStamp = now
}

private func buildKinetikCockpitPath() -> DashPath {
    // Chamfered motorsport bezel strictly outside Ninebot keepouts:
    //   Top keepout:   y in [0, 48]
    //   Right keepout: x in [616, 844], y in [48, 268]
    let p = DashPath()
    p.moveTo(28.0, 54.0)
    p.lineTo(594.0, 54.0)
    p.lineTo(608.0, 68.0)
    p.lineTo(608.0, 260.0)
    p.lineTo(622.0, 274.0)
    p.lineTo(824.0, 274.0)
    p.lineTo(838.0, 288.0)
    p.lineTo(838.0, 456.0)
    p.lineTo(824.0, 470.0)
    p.lineTo(28.0, 470.0)
    p.lineTo(14.0, 456.0)
    p.lineTo(14.0, 286.0)
    p.lineTo(6.0, 270.0)
    p.lineTo(6.0, 240.0)
    p.lineTo(14.0, 224.0)
    p.lineTo(14.0, 68.0)
    p.close()
    return p
}

private func kinetikArcColor(_ frac: Double, redBoost: Double) -> DashColor {
    let white = rgba(255.0, 255.0, 255.0)
    let warmPink = rgba(255.0, 128.0, 146.0)
    let crimson = rgba(242.0, 30.0, 66.0)
    if frac < 0.62 {
        return white
    } else if frac < 0.80 {
        let k = (frac - 0.62) / 0.18
        return mixColor(white, warmPink, k * k * (3.0 - 2.0 * k))
    } else {
        let k = dClamp((frac - 0.80) / 0.20, 0.0, 1.0)
        return mixColor(warmPink, lightenColor(crimson, redBoost * 0.20), k)
    }
}

private func drawKinetikBackground(
    canvas: NinebotThemeCanvas,
    fx: KinetikFXState,
    pulse: Double
) {
    // 1. Pure black base so keepout zones are 100% pure black (R+G+B == 0)
    canvas.fillRect(
        rect: DashRect(x: 0.0, y: 0.0, width: DASH_WIDTH, height: DASH_HEIGHT),
        color: rgba(0.0, 0.0, 0.0)
    )

    let cockpit = buildKinetikCockpitPath()

    canvas.save()
    canvas.clipOutNinebotKeepouts()
    canvas.clipPath(path: cockpit)

    // Deep obsidian cockpit surface with subtle dark crimson undertone
    canvas.fillLinearGradient(
        rect: DashRect(x: 0.0, y: 50.0, width: DASH_WIDTH, height: 424.0),
        x1: 0.0, y1: 54.0, x2: 840.0, y2: 470.0,
        colors: [
            rgba(11.0, 8.0, 12.0),
            rgba(8.0, 6.0, 9.0),
            rgba(15.0, 8.0, 13.0)
        ],
        locations: [0.0, 0.55, 1.0]
    )

    // Subtle dark architectural blueprint grid (static, low-contrast, H.264 friendly)
    let gridColor = rgba(255.0, 255.0, 255.0, 0.028)
    var gx = 36.0
    while gx < 840.0 {
        canvas.drawLine(
            x1: gx, y1: 54.0, x2: gx, y2: 470.0,
            color: gridColor, width: 1.5, cap: DashLineCap.butt
        )
        gx += 36.0
    }
    var gy = 76.0
    while gy < 470.0 {
        canvas.drawLine(
            x1: 6.0, y1: gy, x2: 838.0, y2: gy,
            color: gridColor, width: 1.5, cap: DashLineCap.butt
        )
        gy += 36.0
    }

    // Iconic right-side crimson radial glow behind the redline zone of the center ring
    let glowStrength = 0.18 + 0.36 * fx.redlineGlow + 0.12 * fx.redlineGlow * pulse
    canvas.drawRadialGradient(
        cx: 544.0, cy: 256.0, radius: 155.0,
        colors: [
            rgba(236.0, 24.0, 62.0, glowStrength),
            rgba(180.0, 14.0, 44.0, glowStrength * 0.38),
            rgba(120.0, 8.0, 30.0, 0.0)
        ],
        locations: [0.0, 0.45, 1.0]
    )

    // Subtle cool cyan glow on lower-left when regen/braking is active
    if fx.regenFill > 0.03 {
        let regGlow = 0.25 * fx.regenFill
        canvas.drawRadialGradient(
            cx: 302.0, cy: 286.0, radius: 105.0,
            colors: [
                rgba(48.0, 224.0, 184.0, regGlow),
                rgba(48.0, 224.0, 184.0, 0.0)
            ],
            locations: [0.0, 1.0]
        )
    }

    canvas.restore()

    // Crisp outer chamfered bezel border
    canvas.save()
    canvas.clipOutNinebotKeepouts()
    canvas.strokePath(
        path: cockpit,
        color: rgba(114.0, 104.0, 120.0, 0.44),
        lineWidth: 2.0,
        cap: DashLineCap.butt,
        join: DashLineJoin.miter
    )
    canvas.restore()
}

private func drawKinetikHeader(
    canvas: NinebotThemeCanvas,
    s: NinebotThemeTelemetry
) {
    // Top-left minimal telemetry source dot + crisp short tag aligned on x = 54 gridline
    let srcColor: DashColor
    let srcText: String
    if s.telemetrySource == NinebotThemeSpeedSource.externalController && s.bleConnected {
        srcColor = rgba(255.0, 255.0, 255.0)
        srcText = "外控"
    } else if s.telemetrySource == NinebotThemeSpeedSource.vehicleBLE && s.bleConnected {
        srcColor = rgba(255.0, 255.0, 255.0)
        srcText = "BLE"
    } else if s.isSimulated {
        srcColor = rgba(242.0, 48.0, 82.0)
        srcText = "模拟"
    } else if s.hasGPSFix {
        srcColor = rgba(72.0, 232.0, 186.0)
        srcText = "GPS"
    } else {
        srcColor = rgba(248.0, 178.0, 64.0)
        srcText = "定位中"
    }

    canvas.fillCircle(cx: 58.0, cy: 74.0, radius: 4.0, color: srcColor)
    canvas.drawText(
        text: srcText,
        x: 69.0, y: 74.0,
        size: 13.0, weight: DashFontWeight.bold,
        color: rgba(196.0, 192.0, 206.0),
        align: DashTextAlign.left, monoDigits: true
    )

    // Subtle KINETIK. motorsport header centered above the hero ring
    canvas.drawText(
        text: "KINETIK",
        x: 418.0, y: 74.0,
        size: 14.0, weight: DashFontWeight.heavy,
        color: rgba(148.0, 142.0, 158.0),
        align: DashTextAlign.center, monoDigits: false,
        kern: 4.0
    )
    canvas.fillCircle(cx: 467.0, cy: 78.0, radius: 2.4, color: rgba(238.0, 34.0, 70.0))
}

private func drawKinetikLeftChevron(
    canvas: NinebotThemeCanvas,
    fx: KinetikFXState,
    pulse: Double
) {
    // Signature far-left bold crimson directional chevron seated in the left wing apex
    let isRegenActive = fx.regenFill > 0.08 && fx.outputFill < 0.05
    let chevColor = isRegenActive
        ? rgba(64.0, 234.0, 192.0, 0.92)
        : lightenColor(rgba(238.0, 28.0, 66.0), 0.18 * fx.redlineGlow * pulse)

    let chev = DashPath()
    chev.moveTo(29.0, 236.0)
    chev.lineTo(15.0, 255.0)
    chev.lineTo(29.0, 274.0)

    canvas.save()
    canvas.setShadow(blur: 8.0 + 6.0 * fx.redlineGlow, color: withAlpha(chevColor, 0.55))
    canvas.strokePath(
        path: chev,
        color: chevColor,
        lineWidth: 5.5,
        cap: DashLineCap.square,
        join: DashLineJoin.miter
    )
    canvas.restore()
}

private func drawKinetikLeftWing(
    canvas: NinebotThemeCanvas,
    s: NinebotThemeTelemetry
) {
    let lx = 54.0
    let lw = 194.0
    let labelColor = rgba(168.0, 164.0, 178.0)
    let valueColor = rgba(255.0, 255.0, 255.0)
    let crimson = rgba(238.0, 32.0, 68.0)

    // 1. Top-Left 2-column underline-accent numeric blocks (signature 45° 45° motif)
    // Column A: Max Speed
    canvas.drawText(
        text: "极速",
        x: lx, y: 112.0,
        size: 13.5, weight: DashFontWeight.bold,
        color: labelColor, align: DashTextAlign.left
    )
    canvas.drawText(
        text: fmt0(s.maxSpeedKmh),
        x: lx, y: 146.0,
        size: 36.0, weight: DashFontWeight.heavy,
        color: valueColor, align: DashTextAlign.left, monoDigits: true
    )
    canvas.fillRect(
        rect: DashRect(x: lx, y: 170.0, width: 46.0, height: 3.5),
        color: rgba(255.0, 255.0, 255.0, 0.94)
    )

    // Column B: Average Speed
    let col2X = lx + 102.0
    canvas.drawText(
        text: "均速",
        x: col2X, y: 112.0,
        size: 13.5, weight: DashFontWeight.bold,
        color: labelColor, align: DashTextAlign.left
    )
    canvas.drawText(
        text: fmt0(s.avgSpeedKmh),
        x: col2X, y: 146.0,
        size: 36.0, weight: DashFontWeight.heavy,
        color: valueColor, align: DashTextAlign.left, monoDigits: true
    )
    canvas.fillRect(
        rect: DashRect(x: col2X, y: 170.0, width: 46.0, height: 3.5),
        color: crimson
    )

    // 2. Mid-Left sleek horizontal technical bars (strictly disciplined white + crimson palette,
    //    spacious 70 px rhythm for effortless 5-inch TFT readability)
    // Row 1: Trip Distance (crimson bar)
    let tripFrac = dClamp(dRem(s.tripDistanceKm, 20.0) / 20.0, 0.0, 1.0)
    let tripBarFrac = (s.tripDistanceKm > 0.05 && tripFrac < 0.05) ? 1.0 : tripFrac
    drawKinetikSlimBar(
        canvas: canvas,
        x: lx, y: 232.0, width: lw,
        label: "里程",
        value: "\(fmt1(s.tripDistanceKm)) km",
        frac: tripBarFrac,
        barColor: crimson,
        labelColor: labelColor,
        valueColor: valueColor,
        valueSize: 22.0
    )

    // Row 2: Heading / Compass (pure white bar — live in both BLE & GPS modes)
    let headingNorm = dRem(dRem(s.headingDegrees, 360.0) + 360.0, 360.0)
    let headingFrac = dClamp(headingNorm / 360.0, 0.04, 1.0)
    drawKinetikSlimBar(
        canvas: canvas,
        x: lx, y: 304.0, width: lw,
        label: "航向",
        value: "\(s.compassLabel) \(fmtDeg3(headingNorm))°",
        frac: headingFrac,
        barColor: valueColor,
        labelColor: labelColor,
        valueColor: valueColor,
        valueSize: 21.0
    )
}

private func drawKinetikSlimBar(
    canvas: NinebotThemeCanvas,
    x: Double,
    y: Double,
    width: Double,
    label: String,
    value: String,
    frac: Double,
    barColor: DashColor,
    labelColor: DashColor,
    valueColor: DashColor,
    valueSize: Double
) {
    canvas.drawText(
        text: label,
        x: x, y: y,
        size: 14.0, weight: DashFontWeight.bold,
        color: labelColor, align: DashTextAlign.left
    )
    canvas.drawText(
        text: value,
        x: x + width, y: y - 2.0,
        size: valueSize, weight: DashFontWeight.heavy,
        color: valueColor, align: DashTextAlign.right, monoDigits: true
    )

    let trackY = y + 19.0
    canvas.fillRect(
        rect: DashRect(x: x, y: trackY, width: width, height: 2.5),
        color: rgba(255.0, 255.0, 255.0, 0.16)
    )
    let clamped = dClamp(frac, 0.0, 1.0)
    let fillW = width * clamped
    if fillW >= 3.0 {
        canvas.fillRect(
            rect: DashRect(x: x, y: trackY - 1.8, width: fillW, height: 5.8),
            color: barColor
        )
    }
}

private func drawKinetikPowerRing(
    canvas: NinebotThemeCanvas,
    fx: KinetikFXState,
    s: NinebotThemeTelemetry,
    reading: PowerReading,
    pulse: Double
) {
    let cx = 420.0
    let cy = 236.0
    let rimR = 135.0
    let bandR = 126.8
    let bandW = 14.8

    // Main output sweep: 180 deg (9 o'clock) clockwise -> 392 deg (4:05 o'clock) = 212 deg sweep
    // Regen / Brake tail: 180 deg counter-clockwise -> 146 deg = 34 deg sweep
    let zeroDeg = 180.0
    let outSweep = 212.0
    let regSweep = 34.0
    let endDeg = zeroDeg + outSweep
    let regEndDeg = zeroDeg - regSweep

    // 1. Sleek outer technical rim guide track (white-silver fading into crimson redline tail)
    let rimSteps = 44
    let rimStepDeg = outSweep / toDouble(rimSteps)
    for i in 0..<rimSteps {
        let a0 = zeroDeg + toDouble(i) * rimStepDeg
        let a1 = a0 + rimStepDeg + 0.30
        let t = toDouble(i) / toDouble(rimSteps - 1)
        let rimCol: DashColor
        if t < 0.68 {
            let fade = 0.56 - 0.16 * t
            rimCol = rgba(238.0, 236.0, 245.0, fade)
        } else {
            let k = (t - 0.68) / 0.32
            let baseRed = rgba(242.0, 34.0, 72.0, 0.38 + 0.52 * fx.redlineGlow + 0.10 * pulse * fx.redlineGlow)
            rimCol = mixColor(rgba(238.0, 236.0, 245.0, 0.44), baseRed, k)
        }
        canvas.drawArc(
            cx: cx, cy: cy, radius: rimR,
            startDeg: a0, endDeg: a1,
            color: rimCol, lineWidth: 2.6, cap: DashLineCap.butt
        )
    }

    // Subtle inner track bed
    canvas.drawArc(
        cx: cx, cy: cy, radius: bandR,
        startDeg: zeroDeg, endDeg: endDeg,
        color: rgba(255.0, 255.0, 255.0, 0.068),
        lineWidth: bandW, cap: DashLineCap.butt
    )

    // Subtle regen/braking lower-left track bed
    let regenTrackColor = fx.powerMix >= 0.5
        ? rgba(64.0, 232.0, 188.0, 0.20)
        : rgba(242.0, 62.0, 92.0, 0.20)
    canvas.drawArc(
        cx: cx, cy: cy, radius: rimR,
        startDeg: regEndDeg, endDeg: zeroDeg - 2.0,
        color: regenTrackColor,
        lineWidth: 2.6, cap: DashLineCap.butt
    )
    canvas.drawArc(
        cx: cx, cy: cy, radius: bandR,
        startDeg: regEndDeg, endDeg: zeroDeg - 2.0,
        color: withAlpha(regenTrackColor, 0.10),
        lineWidth: bandW * 0.75, cap: DashLineCap.butt
    )

    // 2. Active Power / Acceleration Arc Band (silky high-density continuous sweep)
    let fill = dClamp(fx.outputFill, 0.0, 1.0)
    if fill > 0.004 {
        let activeSpan = fill * outSweep
        let slices = iMax(8, iMin(96, ceilInt(activeSpan / 2.2)))
        let sliceSpan = activeSpan / toDouble(slices)

        // First pass: soft crimson outer halo in high-load zone (clipped out of keepouts)
        if fill > 0.62 {
            let haloStartFrac = 0.62
            let haloStartDeg = zeroDeg + haloStartFrac * outSweep
            let haloEndDeg = zeroDeg + activeSpan
            let haloSlices = iMax(4, iMin(28, ceilInt((haloEndDeg - haloStartDeg) / 3.5)))
            let haloStep = (haloEndDeg - haloStartDeg) / toDouble(haloSlices)
            canvas.save()
            canvas.clipOutNinebotKeepouts()
            for j in 0..<haloSlices {
                let ha0 = haloStartDeg + toDouble(j) * haloStep
                let ha1 = ha0 + haloStep + 0.4
                let hFrac = haloStartFrac + ((toDouble(j) + 0.5) / toDouble(haloSlices)) * (fill - haloStartFrac)
                let hK = dClamp((hFrac - 0.62) / 0.38, 0.0, 1.0)
                canvas.drawArc(
                    cx: cx, cy: cy, radius: bandR,
                    startDeg: ha0, endDeg: ha1,
                    color: rgba(242.0, 26.0, 64.0, (0.28 + 0.10 * pulse) * hK),
                    lineWidth: bandW * 2.1, cap: DashLineCap.butt
                )
            }
            canvas.restore()
        }

        // Second pass: razor-sharp active band
        for i in 0..<slices {
            let a0 = zeroDeg + toDouble(i) * sliceSpan
            let a1 = a0 + sliceSpan + (i == slices - 1 ? 0.0 : 0.25)
            let midFrac = (toDouble(i) + 0.5) / toDouble(slices) * fill
            let col = kinetikArcColor(midFrac, redBoost: pulse)
            canvas.drawArc(
                cx: cx, cy: cy, radius: bandR,
                startDeg: a0, endDeg: a1,
                color: col,
                lineWidth: bandW, cap: DashLineCap.butt
            )
        }

        // Subtle crimson glow flare strictly in high-load / redline zone (surgical flat cutoff below 62%)
        if fill > 0.62 {
            let redK = dClamp((fill - 0.62) / 0.38, 0.0, 1.0)
            let tipDeg = zeroDeg + activeSpan
            let tipRad = tipDeg * DASH_PI / 180.0
            let tipX = cx + dCos(tipRad) * bandR
            let tipY = cy + dSin(tipRad) * bandR
            canvas.save()
            canvas.clipOutNinebotKeepouts()
            canvas.drawRadialGlow(
                cx: tipX, cy: tipY,
                radius: 18.0 + 14.0 * redK + 6.0 * redK * pulse,
                innerColor: rgba(255.0, 44.0, 82.0, (0.58 + 0.22 * pulse) * redK),
                outerColor: rgba(255.0, 44.0, 82.0, 0.0)
            )
            canvas.restore()
        }
    }

    // 3. Peak-hold crisp indicator notch on the arc (instant rise, 0.9s hold, smooth decay)
    let hold = dClamp(fx.holdFill, 0.0, 1.0)
    if hold > fill + 0.025 && hold > 0.06 {
        let holdDeg = zeroDeg + hold * outSweep
        let holdCol = hold >= 0.76 ? rgba(255.0, 74.0, 102.0) : rgba(255.0, 255.0, 255.0, 0.92)
        canvas.drawArc(
            cx: cx, cy: cy, radius: bandR,
            startDeg: holdDeg - 2.2, endDeg: holdDeg + 1.0,
            color: holdCol,
            lineWidth: bandW + 2.0, cap: DashLineCap.butt
        )
    }

    // 4. Active Regen / Braking Tail (counter-clockwise below 180 deg)
    let reg = dClamp(fx.regenFill, 0.0, 1.0)
    if reg > 0.008 {
        let regSpan = reg * (regSweep - 2.5)
        let regCol = fx.powerMix >= 0.5 ? rgba(62.0, 236.0, 194.0) : rgba(255.0, 68.0, 96.0)
        canvas.save()
        canvas.setShadow(blur: 10.0, color: withAlpha(regCol, 0.65))
        canvas.drawArc(
            cx: cx, cy: cy, radius: bandR,
            startDeg: zeroDeg - 2.0 - regSpan, endDeg: zeroDeg - 2.0,
            color: regCol,
            lineWidth: bandW * 0.78, cap: DashLineCap.butt
        )
        canvas.restore()
    }

    // 5. Crisp 0-reference tick + subtle quarter-scale ticks (25% / 50% / 75%)
    canvas.drawLine(
        x1: cx - rimR - 4.0, y1: cy,
        x2: cx - bandR + bandW * 0.5 + 3.0, y2: cy,
        color: rgba(255.0, 255.0, 255.0, 0.94),
        width: 2.6, cap: DashLineCap.butt
    )
    for q in 1...3 {
        let qDeg = zeroDeg + outSweep * (toDouble(q) * 0.25)
        let qRad = qDeg * DASH_PI / 180.0
        let tickCol = q == 3 ? rgba(248.0, 68.0, 98.0, 0.62) : rgba(255.0, 255.0, 255.0, 0.36)
        canvas.drawLine(
            x1: cx + dCos(qRad) * (rimR - 3.0),
            y1: cy + dSin(qRad) * (rimR - 3.0),
            x2: cx + dCos(qRad) * (rimR + 4.5),
            y2: cy + dSin(qRad) * (rimR + 4.5),
            color: tickCol, width: 2.2, cap: DashLineCap.butt
        )
    }

    // 6. Signature Right-Side Crimson Shift / MAX Ring Indicator (reference image's `Shift O`)
    let indX = 582.0
    let indY = 248.0
    let isHighLoad = (fx.outputFill >= 0.78)
    let indAlpha = isHighLoad ? (0.86 + 0.14 * pulse) : 0.44
    let indColor = rgba(252.0, 44.0, 78.0, indAlpha)

    if isHighLoad {
        canvas.save()
        canvas.clipOutNinebotKeepouts()
        canvas.drawRadialGlow(
            cx: indX, cy: indY, radius: 26.0 + 8.0 * pulse,
            innerColor: rgba(255.0, 36.0, 74.0, 0.58 * indAlpha),
            outerColor: rgba(255.0, 36.0, 74.0, 0.0)
        )
        canvas.restore()
        canvas.fillCircle(cx: indX, cy: indY, radius: 5.5, color: rgba(255.0, 78.0, 106.0, indAlpha))
    }
    canvas.drawArc(
        cx: indX, cy: indY, radius: 9.0,
        startDeg: 0.0, endDeg: 360.0,
        color: indColor, lineWidth: 2.5, cap: DashLineCap.butt
    )
    let peakTag = fx.powerMix >= 0.5 ? "满载" : "强G"
    canvas.drawText(
        text: peakTag,
        x: indX, y: indY + 22.0,
        size: 12.5, weight: DashFontWeight.bold,
        color: isHighLoad ? rgba(255.0, 112.0, 134.0) : rgba(188.0, 108.0, 124.0),
        align: DashTextAlign.center
    )

    // 7. Subtle scale anchors at left/right arc ends
    let leftTag = fx.powerMix >= 0.5 ? "回收" : "制动"
    let rightTag = fx.powerMix >= 0.5 ? "\(roundInt(reading.outputScale)) W" : "0.65 G"
    canvas.drawText(
        text: leftTag,
        x: 296.0, y: 325.0,
        size: 12.5, weight: DashFontWeight.bold,
        color: reg > 0.04 ? rgba(112.0, 244.0, 210.0) : rgba(148.0, 146.0, 160.0),
        align: DashTextAlign.center
    )
    canvas.drawText(
        text: rightTag,
        x: 546.0, y: 325.0,
        size: 12.5, weight: DashFontWeight.bold,
        color: isHighLoad ? rgba(255.0, 112.0, 134.0) : rgba(164.0, 158.0, 174.0),
        align: DashTextAlign.center, monoDigits: true
    )

    // 8. Center Hero L1 Speed (inside the power ring, commanding 5-inch TFT presence)
    let speedInt = roundInt(dMax(0.0, s.speedKmh))
    let speedFontSize = speedInt >= 100 ? 100.0 : 128.0
    canvas.drawText(
        text: "\(speedInt)",
        x: cx, y: 222.0,
        size: speedFontSize, weight: DashFontWeight.heavy,
        color: rgba(255.0, 255.0, 255.0),
        align: DashTextAlign.center, monoDigits: true,
        glowColor: rgba(255.0, 255.0, 255.0, 0.12)
    )
    canvas.drawText(
        text: "km/h",
        x: cx, y: 288.0,
        size: 15.0, weight: DashFontWeight.bold,
        color: rgba(178.0, 174.0, 190.0),
        align: DashTextAlign.center, kern: 1.4
    )

    // 9. Center-Bottom Live Power / G-Force Readout (L1-B shared slot at opening of the ring)
    let readoutText: String
    let readoutTag: String
    let readoutColor: DashColor
    if fx.powerMix >= 0.5 {
        if let w = s.vehiclePowerWatts {
            readoutText = "\(roundInt(w)) W"
        } else {
            readoutText = "-- W"
        }
        if reading.isRegen {
            readoutTag = "动能回收"
            readoutColor = rgba(88.0, 244.0, 206.0)
        } else if fx.outputFill >= 0.78 {
            readoutTag = "实时功率"
            readoutColor = rgba(255.0, 88.0, 116.0)
        } else {
            readoutTag = "实时功率"
            readoutColor = rgba(255.0, 255.0, 255.0)
        }
    } else {
        let gDisp = dAbs(s.longitudinalG) < 0.025 ? 0.0 : s.longitudinalG
        readoutText = "\(fmtSigned2(gDisp)) G"
        if gDisp < -0.04 {
            readoutTag = "纵向制动"
            readoutColor = rgba(255.0, 96.0, 120.0)
        } else if gDisp > 0.04 {
            readoutTag = "纵向加速"
            readoutColor = rgba(255.0, 255.0, 255.0)
        } else {
            readoutTag = "纵向 G 值"
            readoutColor = rgba(212.0, 208.0, 222.0)
        }
    }

    canvas.drawText(
        text: readoutText,
        x: cx, y: 334.0,
        size: 30.0, weight: DashFontWeight.heavy,
        color: readoutColor,
        align: DashTextAlign.center, monoDigits: true
    )
    canvas.drawText(
        text: readoutTag,
        x: cx, y: 363.0,
        size: 13.5, weight: DashFontWeight.bold,
        color: rgba(168.0, 162.0, 178.0),
        align: DashTextAlign.center, kern: 1.0
    )
}

private func drawKinetikBottomBars(
    canvas: NinebotThemeCanvas,
    fx: KinetikFXState,
    s: NinebotThemeTelemetry,
    bat: BatteryPresentation
) {
    let x = 54.0
    let width = 532.0
    let white = rgba(255.0, 255.0, 255.0)
    let crimson = rgba(238.0, 32.0, 68.0)
    let brightRose = rgba(255.0, 96.0, 120.0)

    // 1. Upper Full-Length White Bar: Vehicle Battery + Live Voltage (or GPS signal when no battery data)
    //    NEVER leaks phone battery (`s.batteryLevel`) when vehicle battery is absent.
    let topLabel: String
    let topValue: String
    let lowBat: Bool
    if bat.hasData {
        topLabel = bat.tag
        if let vt = bat.voltageText {
            if bat.percent != nil {
                topValue = "\(bat.percentText)  \(vt)"
            } else {
                topValue = vt
            }
        } else {
            topValue = bat.percentText
        }
        if let p = bat.percent {
            lowBat = p <= 20
        } else {
            lowBat = false
        }
    } else {
        topLabel = "定位"
        topValue = s.hasGPSFix ? ("GPS " + (s.gpsAccuracyMeters > 0.0 ? "±\(fmt0(s.gpsAccuracyMeters))m" : "实时")) : "定位中"
        lowBat = false
    }

    let topBarColor = lowBat ? crimson : white
    let topValColor = lowBat ? brightRose : white

    canvas.drawText(
        text: topLabel,
        x: x, y: 397.0,
        size: 14.0, weight: DashFontWeight.bold,
        color: rgba(178.0, 174.0, 188.0),
        align: DashTextAlign.left
    )
    canvas.drawText(
        text: topValue,
        x: x + width, y: 396.0,
        size: 21.0, weight: DashFontWeight.heavy,
        color: topValColor,
        align: DashTextAlign.right, monoDigits: true
    )
    canvas.fillRect(
        rect: DashRect(x: x, y: 413.0, width: width, height: 2.5),
        color: rgba(255.0, 255.0, 255.0, 0.16)
    )
    let topFillW = width * dClamp(fx.batFill, 0.0, 1.0)
    if topFillW >= 4.0 {
        canvas.fillRect(
            rect: DashRect(x: x, y: 411.2, width: topFillW, height: 6.0),
            color: topBarColor
        )
    }

    // 2. Lower Full-Length Crimson Bar: Vehicle Range (or Altitude when range is unavailable)
    let botLabel: String
    let botValue: String
    if let rng = s.vehicleRangeKm {
        botLabel = "续航"
        botValue = "\(fmt1(rng)) km"
    } else {
        botLabel = "海拔"
        botValue = "\(s.altitudeText) m"
    }

    canvas.drawText(
        text: botLabel,
        x: x, y: 436.0,
        size: 14.0, weight: DashFontWeight.bold,
        color: brightRose,
        align: DashTextAlign.left
    )
    canvas.drawText(
        text: botValue,
        x: x + width, y: 435.0,
        size: 21.0, weight: DashFontWeight.heavy,
        color: brightRose,
        align: DashTextAlign.right, monoDigits: true
    )
    canvas.fillRect(
        rect: DashRect(x: x, y: 452.0, width: width, height: 2.5),
        color: rgba(238.0, 32.0, 68.0, 0.25)
    )
    let botFillW = width * dClamp(fx.secFill, 0.0, 1.0)
    if botFillW >= 4.0 {
        canvas.fillRect(
            rect: DashRect(x: x, y: 450.2, width: botFillW, height: 6.0),
            color: crimson
        )
    }
}

private func drawKinetikRightWing(
    canvas: NinebotThemeCanvas,
    fx: KinetikFXState,
    s: NinebotThemeTelemetry
) {
    // Subtle vertical divider separating bottom deck from lower-right wing
    canvas.drawLine(
        x1: 606.0, y1: 286.0, x2: 606.0, y2: 458.0,
        color: rgba(255.0, 255.0, 255.0, 0.12),
        width: 1.8, cap: DashLineCap.butt
    )

    let rx = 626.0
    let rw = 198.0

    // 1. Mandatory Current Time (white hero readout echoing reference image's top-right `1:37.331`)
    canvas.drawText(
        text: s.formattedDuration,
        x: rx, y: 304.0,
        size: 38.0, weight: DashFontWeight.heavy,
        color: rgba(255.0, 255.0, 255.0),
        align: DashTextAlign.left, monoDigits: true
    )
    canvas.drawText(
        text: s.rideDurationLabel,
        x: rx, y: 332.0,
        size: 13.0, weight: DashFontWeight.bold,
        color: rgba(168.0, 164.0, 178.0),
        align: DashTextAlign.left
    )

    // 2. Crimson Secondary Peak Readout (echoing reference image's crimson `Best laptime`)
    let peakValText: String
    let peakLabel: String
    if fx.powerMix >= 0.5 {
        let bestW = dMax(s.peakPowerWatts, dMax(0.0, s.vehiclePowerWatts ?? 0.0))
        peakValText = "\(roundInt(bestW)) W"
        peakLabel = "峰值功率"
    } else {
        peakValText = "\(fmt2(fx.peakAbsG)) G"
        peakLabel = "峰值 G 值"
    }
    canvas.drawText(
        text: peakValText,
        x: rx, y: 365.0,
        size: 26.0, weight: DashFontWeight.heavy,
        color: rgba(255.0, 74.0, 102.0),
        align: DashTextAlign.left, monoDigits: true
    )
    canvas.drawText(
        text: peakLabel,
        x: rx, y: 390.0,
        size: 13.0, weight: DashFontWeight.bold,
        color: rgba(232.0, 96.0, 118.0),
        align: DashTextAlign.left
    )

    // 3. Signature Framed Glowing Delta Bar (echoing reference image's `-0.232` delta box)
    //    Located in y=409..456 (secondary priority if Ninebot conditional cruise popup appears)
    let boxRect = DashRect(x: rx, y: 409.0, width: rw, height: 28.0)
    canvas.drawSolidCard(
        rect: boxRect,
        fill: rgba(18.0, 14.0, 20.0, 0.94),
        stroke: rgba(255.0, 255.0, 255.0, 0.22),
        radius: 3.0
    )

    let delta = s.speedKmh - s.avgSpeedKmh
    let mag = dClamp(dAbs(fx.deltaFill), 0.0, 1.0)
    let isNeutral = dAbs(delta) < 0.05 && mag < 0.02
    let gradW = isNeutral ? 28.0 : (rw - 76.0) * dMax(0.16, mag)
    let gradRect = DashRect(x: rx + 2.0, y: 411.0, width: gradW, height: 24.0)

    if isNeutral {
        canvas.fillLinearGradient(
            rect: gradRect,
            x1: gradRect.minX, y1: gradRect.midY,
            x2: gradRect.maxX, y2: gradRect.midY,
            colors: [
                rgba(190.0, 186.0, 200.0, 0.26),
                rgba(190.0, 186.0, 200.0, 0.0)
            ],
            locations: [0.0, 1.0]
        )
    } else if fx.deltaFill >= -0.02 {
        canvas.fillLinearGradient(
            rect: gradRect,
            x1: gradRect.minX, y1: gradRect.midY,
            x2: gradRect.maxX, y2: gradRect.midY,
            colors: [
                rgba(255.0, 255.0, 255.0, 0.94),
                rgba(220.0, 218.0, 230.0, 0.34),
                rgba(255.0, 255.0, 255.0, 0.0)
            ],
            locations: [0.0, 0.55, 1.0]
        )
    } else {
        canvas.fillLinearGradient(
            rect: gradRect,
            x1: gradRect.minX, y1: gradRect.midY,
            x2: gradRect.maxX, y2: gradRect.midY,
            colors: [
                rgba(242.0, 36.0, 74.0, 0.94),
                rgba(210.0, 24.0, 58.0, 0.36),
                rgba(210.0, 24.0, 58.0, 0.0)
            ],
            locations: [0.0, 0.55, 1.0]
        )
    }

    let deltaPrefix = delta >= 0.05 ? "+" : (delta <= -0.05 ? "-" : "")
    let deltaText = "\(deltaPrefix)\(fmt1(dAbs(delta)))"
    canvas.drawText(
        text: deltaText,
        x: rx + rw - 8.0, y: 423.0,
        size: 16.5, weight: DashFontWeight.heavy,
        color: rgba(255.0, 255.0, 255.0),
        align: DashTextAlign.right, monoDigits: true
    )

    canvas.drawText(
        text: "均速差值",
        x: rx, y: 451.0,
        size: 12.5, weight: DashFontWeight.bold,
        color: rgba(158.0, 154.0, 170.0),
        align: DashTextAlign.left
    )
}

func drawKinetikRaceTheme(
    canvas: NinebotThemeCanvas,
    powerFX: PowerFXState,
    kinetikFX: KinetikFXState,
    s: NinebotThemeTelemetry
) {
    let reading = computePowerReading(state: powerFX, s: s)
    let bat = resolveBatteryPresentation(s: s)
    updateKinetikFX(fx: kinetikFX, s: s, reading: reading, bat: bat)

    let now = snapshotClockSec(s)
    // Gentle 2.2 Hz breathing pulse for high-load redline highlight (Spec §4.3: 1.5-3 Hz)
    let pulse = 0.5 + 0.5 * dSin(now * 2.0 * DASH_PI * 2.2)

    drawKinetikBackground(canvas: canvas, fx: kinetikFX, pulse: pulse)
    drawKinetikHeader(canvas: canvas, s: s)
    drawKinetikLeftChevron(canvas: canvas, fx: kinetikFX, pulse: pulse)
    drawKinetikLeftWing(canvas: canvas, s: s)
    drawKinetikPowerRing(canvas: canvas, fx: kinetikFX, s: s, reading: reading, pulse: pulse)
    drawKinetikBottomBars(canvas: canvas, fx: kinetikFX, s: s, bat: bat)
    drawKinetikRightWing(canvas: canvas, fx: kinetikFX, s: s)
}
