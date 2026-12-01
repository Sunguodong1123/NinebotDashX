// Adapted from zyfzsi/NinebotDash v1.5.2, commit 6f69fda.
// Original source: https://github.com/zyfzsi/NinebotDash
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

// MARK: - 战机导航 (Aero-T Stealth HUD) Theme (Cross-Platform Theme Source)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.
//
// Original Architecture built exclusively for the Symmetric Inverted-T Canvas (Spec v2.7 compliant):
//   - Zero cards, zero rounded boxes, zero pill badges, zero circular gauges, zero altitude.
//   - Pure OLED black (#000000) space sculpted strictly through typographic scale, optical rails,
//     and a full-width sweeping stealth-wing plasma chevron:
//       1) Left Navigation Viewport (x: 4..232, y: 48..268) — exact mirror of Ninebot's Right Box,
//          blended seamlessly into OLED black via 4-edge vignettes + whisper-thin optical ticks.
//       2) Upper Center Monument (x: 232..616, y: 48..268) — colossal 162pt unboxed Speed framed
//          by twin vertical fighter-HUD pitch-ladder velocity rails + bare top clock.
//       3) Full-Width Sweeping Stealth-Wing Horizon (x: 18..830, y: 276..364) — continuous glowing
//          plasma wing surging outward from center apex (424, 276) on throttle (or emerald on regen),
//          casting a 7-layer slope-matched volumetric glow into pure black.
//       4) Power Cathedral (x: 260..588, y: 318..418) — giant unboxed integer-Watt Power readout
//          (e.g. 1620 W / 3200 W / -720 W, cross-fading smoothly to longitudinal G without 0 W flash).
//       5) Symmetric Wing Sanctuaries (left x: 26..258, right x: 590..822) — open borderless layout
//          for Trip & Max Speed (left) mirroring Battery & Range (BLE, keeps "--" when missing) /
//          Avg Speed (GPS-only) on the right.

final class NavHudFXState {
    var lastStamp: Double = -1.0
    var lastInput: NinebotThemeTelemetry?
    var speedFrac: Double = 0.0
    var powerMix: Double = 1.0
    var lastValidPowerWatts: Double = 0.0
    var outFrac: Double = 0.0
    var regenFrac: Double = 0.0
    var holdFrac: Double = 0.0
    var redlineGlow: Double = 0.0
    var batFrac: Double = 0.0
    var gPeak: Double = 0.0
    var gPeakStamp: Double = 0.0
    var flowPhase: Double = 0.0

    init() {}
}

private struct AeroPalette {
    let black: DashColor
    let cyan: DashColor
    let cyanHi: DashColor
    let ice: DashColor
    let cobalt: DashColor
    let gold: DashColor
    let crimson: DashColor
    let crimsonHi: DashColor
    let jade: DashColor
    let jadeHi: DashColor
    let white: DashColor
    let silver: DashColor
    let dim: DashColor
    let track: DashColor
}

private func makeAeroPalette() -> AeroPalette {
    return AeroPalette(
        black: rgba(0.0, 0.0, 0.0),
        cyan: rgba(0.0, 224.0, 255.0),
        cyanHi: rgba(120.0, 246.0, 255.0),
        ice: rgba(216.0, 248.0, 255.0),
        cobalt: rgba(36.0, 128.0, 255.0),
        gold: rgba(255.0, 186.0, 56.0),
        crimson: rgba(255.0, 44.0, 82.0),
        crimsonHi: rgba(255.0, 118.0, 134.0),
        jade: rgba(28.0, 236.0, 162.0),
        jadeHi: rgba(134.0, 255.0, 212.0),
        white: rgba(248.0, 251.0, 255.0),
        silver: rgba(196.0, 212.0, 230.0),
        dim: rgba(146.0, 166.0, 192.0),
        track: rgba(22.0, 30.0, 44.0)
    )
}

private func aeroSmooth(_ cur: Double, _ target: Double, _ dt: Double, _ tau: Double) -> Double {
    let a = 1.0 - dExp(-dt / tau)
    return cur + (target - cur) * a
}

private func updateAeroFX(
    fx: NavHudFXState,
    s: NinebotThemeTelemetry,
    reading: PowerReading,
    bat: BatteryPresentation
) {
    guard fx.lastInput != s else { return }
    fx.lastInput = s
    let now = snapshotClockSec(s)
    let dt = (fx.lastStamp > 0.0 && now > fx.lastStamp) ? (now - fx.lastStamp) : -1.0
    let snap = (dt <= 0.0 || dt > 2.0)

    let maxS = dMax(40.0, s.maxScaleKmh)
    let targetSpeed = dClamp(s.speedKmh / maxS, 0.0, 1.0)
    let hasPower = (s.vehiclePowerWatts != nil)
    if let liveW = s.vehiclePowerWatts {
        fx.lastValidPowerWatts = liveW
    }
    let targetPowerMix = hasPower ? 1.0 : 0.0

    let gDead = 0.03
    let gSpan = 0.55
    let gRaw = s.longitudinalG
    let gPos = gRaw > gDead ? dClamp((gRaw - gDead) / gSpan, 0.0, 1.0) : 0.0
    let gNeg = gRaw < -gDead ? dClamp((-gRaw - gDead) / gSpan, 0.0, 1.0) : 0.0
    let absG = dAbs(gRaw)
    if snap || absG >= fx.gPeak {
        fx.gPeak = absG > gDead ? absG : 0.0
        fx.gPeakStamp = now
    } else if now - fx.gPeakStamp > 0.9 {
        fx.gPeak = dMax(absG > gDead ? absG : 0.0, fx.gPeak - 0.35 * dt)
    }
    let gPeakFrac = fx.gPeak > gDead ? dClamp((fx.gPeak - gDead) / gSpan, 0.0, 1.0) : 0.0

    let targetOut = hasPower ? reading.outputFrac : gPos
    let targetReg = hasPower ? reading.regenFrac : gNeg
    let targetHold = hasPower ? reading.holdFrac : gPeakFrac
    let targetRedline = dClamp(dMax((targetSpeed - 0.80) / 0.20, (targetOut - 0.74) / 0.26), 0.0, 1.0)

    let targetBat: Double
    if let pct = bat.percent {
        targetBat = dClamp(toDouble(pct) / 100.0, 0.0, 1.0)
    } else if s.batteryLevel >= 0.0 {
        targetBat = dClamp(s.batteryLevel, 0.0, 1.0)
    } else {
        targetBat = 0.0
    }

    if snap {
        fx.speedFrac = targetSpeed
        fx.powerMix = targetPowerMix
        fx.outFrac = targetOut
        fx.regenFrac = targetReg
        fx.holdFrac = targetHold
        fx.redlineGlow = targetRedline
        fx.batFrac = targetBat
        fx.flowPhase = 0.0
    } else {
        fx.speedFrac = aeroSmooth(fx.speedFrac, targetSpeed, dt, targetSpeed >= fx.speedFrac ? 0.055 : 0.14)
        fx.powerMix = aeroSmooth(fx.powerMix, targetPowerMix, dt, 0.18)
        fx.outFrac = aeroSmooth(fx.outFrac, targetOut, dt, targetOut >= fx.outFrac ? 0.045 : 0.15)
        fx.regenFrac = aeroSmooth(fx.regenFrac, targetReg, dt, targetReg >= fx.regenFrac ? 0.05 : 0.16)
        fx.holdFrac = aeroSmooth(fx.holdFrac, targetHold, dt, targetHold >= fx.holdFrac ? 0.035 : 0.18)
        fx.redlineGlow = aeroSmooth(fx.redlineGlow, targetRedline, dt, targetRedline >= fx.redlineGlow ? 0.09 : 0.22)
        fx.batFrac = aeroSmooth(fx.batFrac, targetBat, dt, 0.25)
        fx.flowPhase = dRem(fx.flowPhase + dt * (0.9 + targetOut * 2.2), 1.0)
    }
    fx.lastStamp = now
}

// MARK: - Main Entry

func drawNavHudTheme(
    canvas: NinebotThemeCanvas,
    powerFX: PowerFXState,
    navHudFX: NavHudFXState,
    s: NinebotThemeTelemetry
) {
    let pal = makeAeroPalette()
    let reading = computePowerReading(state: powerFX, s: s)
    let bat = resolveBatteryPresentation(s: s)
    updateAeroFX(fx: navHudFX, s: s, reading: reading, bat: bat)
    let now = snapshotClockSec(s)

    // Pure OLED black across entire canvas (keepouts remain untouched #000000)
    canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: DASH_WIDTH, height: DASH_HEIGHT), color: pal.black)

    canvas.save()
    canvas.clipOutNinebotKeepouts()

    // 1. Subtle kinetic light wake behind central spine
    drawAeroSpeedWake(canvas: canvas, fx: navHudFX, pal: pal)

    // 3. Upper Center Monument: Bare Clock + Vertical Fighter Pitch-Ladder Speed Rails + 162pt Speed
    drawAeroSpeedMonument(canvas: canvas, fx: navHudFX, s: s, pal: pal, now: now)

    // 4. Full-Width Sweeping Stealth-Wing Power Horizon + 7-Layer Volumetric Glow + Integer-Watt Power Cathedral
    drawAeroStealthWingPower(canvas: canvas, fx: navHudFX, s: s, pal: pal, now: now)

    // 5. Open Wing Sanctuaries (Borderless Trip/Max on Left, Battery/Range or Avg Speed on Right — ZERO Altitude)
    drawAeroWingSanctuaries(canvas: canvas, fx: navHudFX, bat: bat, s: s, pal: pal)

    canvas.restore()
}

// MARK: - 1. Kinetic Light Wake

private func drawAeroSpeedWake(canvas: NinebotThemeCanvas, fx: NavHudFXState, pal: AeroPalette) {
    let isRegen = fx.regenFrac > 0.02 && fx.regenFrac >= fx.outFrac
    let aura = isRegen
        ? pal.jade
        : mixColor(pal.cyan, pal.crimson, fx.redlineGlow)
    let alpha = 0.065 + fx.speedFrac * 0.05 + fx.redlineGlow * 0.06 + fx.regenFrac * 0.045

    canvas.drawRadialGlow(
        cx: 424.0,
        cy: 164.0,
        radius: 170.0,
        innerColor: withAlpha(aura, alpha),
        outerColor: withAlpha(aura, 0.0)
    )
}

// MARK: - 3. Upper Center Speed Monument (162pt Editorial Typography + Fighter Pitch-Ladder Velocity Rails)

private func drawAeroSpeedMonument(
    canvas: NinebotThemeCanvas,
    fx: NavHudFXState,
    s: NinebotThemeTelemetry,
    pal: AeroPalette,
    now: Double
) {
    let cx = 424.0
    let frac = dClamp(fx.speedFrac, 0.0, 1.0)
    let isRegen = fx.regenFrac > 0.02 && fx.regenFrac >= fx.outFrac
    let accent: DashColor
    if isRegen {
        accent = pal.jade
    } else if frac < 0.72 {
        accent = mixColor(pal.cyan, pal.cyanHi, dClamp(frac / 0.72, 0.0, 1.0) * 0.45)
    } else {
        accent = mixColor(rgba(255.0, 140.0, 36.0), pal.crimson, dClamp((frac - 0.72) / 0.22, 0.0, 1.0))
    }

    // Twin Vertical Fighter-HUD Optical Pitch-Ladder Velocity Rails (left x = 258, right x = 590)
    let railTop = 86.0
    let railBot = 236.0
    let railH = railBot - railTop
    let leftX = 258.0
    let rightX = 590.0
    let pulse = 0.5 + 0.5 * dSin(now * 2.0 * DASH_PI * 2.0)

    canvas.drawLine(x1: leftX, y1: railTop, x2: leftX, y2: railBot, color: withAlpha(pal.track, 0.95), width: 3.0, cap: DashLineCap.round)
    canvas.drawLine(x1: rightX, y1: railTop, x2: rightX, y2: railBot, color: withAlpha(pal.track, 0.95), width: 3.0, cap: DashLineCap.round)

    let redY = railTop + railH * 0.20
    let redBarCol = withAlpha(pal.crimson, 0.36 + fx.redlineGlow * (0.40 + 0.22 * pulse))
    canvas.drawLine(x1: leftX, y1: railTop, x2: leftX, y2: redY, color: redBarCol, width: 3.5, cap: DashLineCap.round)
    canvas.drawLine(x1: rightX, y1: railTop, x2: rightX, y2: redY, color: redBarCol, width: 3.5, cap: DashLineCap.round)

    let curY = railBot - railH * frac
    if frac > 0.005 {
        canvas.drawLine(x1: leftX, y1: railBot, x2: leftX, y2: curY, color: withAlpha(accent, 0.28), width: 9.0, cap: DashLineCap.round)
        canvas.drawLine(x1: leftX, y1: railBot, x2: leftX, y2: curY, color: accent, width: 3.5, cap: DashLineCap.round)

        canvas.drawLine(x1: rightX, y1: railBot, x2: rightX, y2: curY, color: withAlpha(accent, 0.28), width: 9.0, cap: DashLineCap.round)
        canvas.drawLine(x1: rightX, y1: railBot, x2: rightX, y2: curY, color: accent, width: 3.5, cap: DashLineCap.round)
    }

    // Crisp >= 2.0px horizontal pitch-ladder tick rungs (5-inch TFT clarity)
    for i in 0...8 {
        let t = toDouble(i) / 8.0
        let y = railBot - railH * t
        let isMajor = (i % 2 == 0)
        let tickLen = isMajor ? 11.0 : 6.0
        let lit = t <= frac + 0.01
        let tCol = lit
            ? (t >= 0.80 ? pal.crimsonHi : withAlpha(accent, 0.92))
            : withAlpha(pal.dim, isMajor ? 0.58 : 0.32)
        canvas.drawLine(x1: leftX + 3.0, y1: y, x2: leftX + 3.0 + tickLen, y2: y, color: tCol, width: isMajor ? 2.4 : 2.0, cap: DashLineCap.round)
        canvas.drawLine(x1: rightX - 3.0, y1: y, x2: rightX - 3.0 - tickLen, y2: y, color: tCol, width: isMajor ? 2.4 : 2.0, cap: DashLineCap.round)
    }

    let lTri = DashPath()
    lTri.moveTo(leftX + 20.0, curY)
    lTri.lineTo(leftX + 11.0, curY - 5.0)
    lTri.lineTo(leftX + 11.0, curY + 5.0)
    lTri.close()
    canvas.fillPath(path: lTri, color: pal.white)

    let rTri = DashPath()
    rTri.moveTo(rightX - 20.0, curY)
    rTri.lineTo(rightX - 11.0, curY - 5.0)
    rTri.lineTo(rightX - 11.0, curY + 5.0)
    rTri.close()
    canvas.fillPath(path: rTri, color: pal.white)

    let speedInt = iMax(0, roundInt(s.speedKmh))
    let fontSize = speedInt >= 100 ? 128.0 : 162.0
    let speedColor = isRegen
        ? mixColor(pal.white, pal.jadeHi, 0.35)
        : mixColor(pal.white, rgba(255.0, 218.0, 226.0), fx.redlineGlow * 0.78)

    canvas.drawText(
        text: "\(speedInt)",
        x: cx - 4.0,
        y: 162.0,
        size: fontSize,
        weight: DashFontWeight.heavy,
        color: speedColor,
        align: DashTextAlign.center,
        monoDigits: true,
        glowColor: withAlpha(accent, 0.44 + fx.redlineGlow * 0.30),
        skew: 0.13,
        kern: -2.5,
        strokeColor: nil,
        strokeWidthPercent: 0.0
    )

    canvas.drawText(
        text: "KM/H",
        x: cx,
        y: 246.0,
        size: 15.0,
        weight: DashFontWeight.bold,
        color: pal.silver,
        align: DashTextAlign.center,
        monoDigits: false,
        glowColor: nil,
        skew: 0.08,
        kern: 4.2,
        strokeColor: nil,
        strokeWidthPercent: 0.0
    )
}

// MARK: - 4. Full-Width Sweeping Stealth-Wing Power Horizon + Giant Integer-Watt Power Cathedral

private func stealthWingTopY(_ u: Double) -> Double {
    return 276.0 + 82.0 * u * (0.42 + 0.58 * u)
}

private func stealthWingThickness(_ u: Double) -> Double {
    return 22.0 - 16.0 * u
}

private func buildStealthWingHalf(isRight: Bool, u0: Double, u1: Double) -> DashPath {
    let p = DashPath()
    let steps = 20
    let dir = isRight ? 1.0 : -1.0
    let spanX = 406.0

    for i in 0...steps {
        let u = u0 + (u1 - u0) * (toDouble(i) / toDouble(steps))
        let x = 424.0 + dir * spanX * u
        let ty = stealthWingTopY(u)
        if i == 0 {
            p.moveTo(x, ty)
        } else {
            p.lineTo(x, ty)
        }
    }
    var j = steps
    while j >= 0 {
        let u = u0 + (u1 - u0) * (toDouble(j) / toDouble(steps))
        let x = 424.0 + dir * spanX * u
        let by = stealthWingTopY(u) + stealthWingThickness(u)
        p.lineTo(x, by)
        j -= 1
    }
    p.close()
    return p
}

private func buildStealthEchoSlice(isRight: Bool, u0: Double, u1: Double, yOffset: Double, thickness: Double) -> DashPath {
    let p = DashPath()
    let steps = 16
    let dir = isRight ? 1.0 : -1.0
    let spanX = 406.0
    for i in 0...steps {
        let u = u0 + (u1 - u0) * (toDouble(i) / toDouble(steps))
        let x = 424.0 + dir * spanX * u
        let by = stealthWingTopY(u) + stealthWingThickness(u) + yOffset
        if i == 0 {
            p.moveTo(x, by)
        } else {
            p.lineTo(x, by)
        }
    }
    var j = steps
    while j >= 0 {
        let u = u0 + (u1 - u0) * (toDouble(j) / toDouble(steps))
        let x = 424.0 + dir * spanX * u
        let by = stealthWingTopY(u) + stealthWingThickness(u) + yOffset + thickness
        p.lineTo(x, by)
        j -= 1
    }
    p.close()
    return p
}

private func drawAeroStealthWingPower(
    canvas: NinebotThemeCanvas,
    fx: NavHudFXState,
    s: NinebotThemeTelemetry,
    pal: AeroPalette,
    now: Double
) {
    let pm = dClamp(fx.powerMix, 0.0, 1.0)
    let gm = 1.0 - pm
    let isRegen = fx.regenFrac > 0.02 && fx.regenFrac >= fx.outFrac
    let fill = isRegen ? dClamp(fx.regenFrac, 0.0, 1.0) : dClamp(fx.outFrac, 0.0, 1.0)
    let redHot = isRegen ? 0.0 : dClamp((fill - 0.72) / 0.28, 0.0, 1.0)
    let pulse = 0.5 + 0.5 * dSin(now * 2.0 * DASH_PI * 2.0)

    // 1. Sculpted obsidian stealth-wing silhouette across full 812px width (pure architectural zoning — zero decorative mini-text)
    let leftBase = buildStealthWingHalf(isRight: false, u0: 0.0, u1: 1.0)
    let rightBase = buildStealthWingHalf(isRight: true, u0: 0.0, u1: 1.0)
    canvas.fillPath(path: leftBase, color: pal.track)
    canvas.fillPath(path: rightBase, color: pal.track)

    if !isRegen {
        let tipAlpha = 0.34 + redHot * (0.28 + 0.16 * pulse)
        canvas.fillPath(path: buildStealthWingHalf(isRight: false, u0: 0.78, u1: 1.0), color: withAlpha(pal.crimson, tipAlpha))
        canvas.fillPath(path: buildStealthWingHalf(isRight: true, u0: 0.78, u1: 1.0), color: withAlpha(pal.crimson, tipAlpha))
    }

    // 2. Active luminous plasma thrust surging outward from apex (424, 276)
    if fill > 0.004 {
        let leftFill = buildStealthWingHalf(isRight: false, u0: 0.0, u1: fill)
        let rightFill = buildStealthWingHalf(isRight: true, u0: 0.0, u1: fill)
        let gradColors: [DashColor]
        let gradLocs: [Double]
        if isRegen {
            gradColors = pm >= 0.5
                ? [pal.jadeHi, pal.jade, rgba(16.0, 180.0, 130.0)]
                : [pal.gold, pal.crimsonHi, pal.crimson]
            gradLocs = [0.0, 0.55, 1.0]
        } else {
            gradColors = [pal.ice, pal.cyan, pal.cobalt, pal.gold, pal.crimson]
            gradLocs = [0.0, 0.26, 0.55, 0.80, 1.0]
        }

        // Seamless 7-layer slope-matched volumetric glow fading quadratically into pure black
        let curtainCol = isRegen
            ? (pm >= 0.5 ? pal.jade : pal.crimson)
            : mixColor(mixColor(pal.cyan, pal.cobalt, dClamp(fill * 0.8, 0.0, 1.0)), pal.crimson, redHot)
        let baseCurtainA = 0.10 + fill * 0.09
        for layer in 0..<7 {
            let t = toDouble(layer) / 7.0
            let decay = (1.0 - t) * (1.0 - t)
            let yOff = toDouble(layer) * 4.5
            let col = withAlpha(curtainCol, baseCurtainA * decay)
            canvas.fillPath(path: buildStealthEchoSlice(isRight: false, u0: 0.0, u1: fill, yOffset: yOff, thickness: 5.5), color: col)
            canvas.fillPath(path: buildStealthEchoSlice(isRight: true, u0: 0.0, u1: fill, yOffset: yOff, thickness: 5.5), color: col)
        }

        canvas.save()
        canvas.clipPath(path: leftFill, evenOdd: false)
        canvas.fillLinearGradient(
            rect: DashRect(x: 16.0, y: 274.0, width: 410.0, height: 100.0),
            x1: 424.0,
            y1: 290.0,
            x2: 18.0,
            y2: 364.0,
            colors: gradColors,
            locations: gradLocs
        )
        canvas.restore()

        canvas.save()
        canvas.clipPath(path: rightFill, evenOdd: false)
        canvas.fillLinearGradient(
            rect: DashRect(x: 422.0, y: 274.0, width: 410.0, height: 100.0),
            x1: 424.0,
            y1: 290.0,
            x2: 830.0,
            y2: 364.0,
            colors: gradColors,
            locations: gradLocs
        )
        canvas.restore()

        let leadXLeft = 424.0 - 406.0 * fill
        let leadXRight = 424.0 + 406.0 * fill
        let leadTy = stealthWingTopY(fill)
        let leadBy = leadTy + stealthWingThickness(fill)
        canvas.drawLine(x1: leadXLeft, y1: leadTy - 2.0, x2: leadXLeft, y2: leadBy + 2.0, color: pal.white, width: 3.2, cap: DashLineCap.round)
        canvas.drawLine(x1: leadXRight, y1: leadTy - 2.0, x2: leadXRight, y2: leadBy + 2.0, color: pal.white, width: 3.2, cap: DashLineCap.round)
    }

    // 3. Peak-hold floating laser markers
    if !isRegen && fx.holdFrac > fill + 0.025 && fx.holdFrac <= 1.0 {
        let hu = fx.holdFrac
        let hTy = stealthWingTopY(hu)
        let hBy = hTy + stealthWingThickness(hu)
        let lx = 424.0 - 406.0 * hu
        let rx = 424.0 + 406.0 * hu
        canvas.drawLine(x1: lx, y1: hTy - 3.0, x2: lx, y2: hBy + 3.0, color: withAlpha(pal.white, 0.85), width: 2.6, cap: DashLineCap.round)
        canvas.drawLine(x1: rx, y1: hTy - 3.0, x2: rx, y2: hBy + 3.0, color: withAlpha(pal.white, 0.85), width: 2.6, cap: DashLineCap.round)
    }

    // 4. Crisp top spine laser ridge along upper contour of stealth wing
    let ridge = DashPath()
    for i in 0...32 {
        let t = toDouble(i) / 32.0
        let sgn = t < 0.5 ? -1.0 : 1.0
        let u = dAbs(t - 0.5) * 2.0
        let x = 424.0 + sgn * 406.0 * u
        let y = stealthWingTopY(u)
        if i == 0 {
            ridge.moveTo(x, y)
        } else {
            ridge.lineTo(x, y)
        }
    }
    let ridgeCol = isRegen ? pal.jadeHi : mixColor(pal.cyanHi, pal.crimsonHi, redHot)
    canvas.strokePath(path: ridge, color: withAlpha(ridgeCol, 0.58), lineWidth: 2.0, cap: DashLineCap.round, join: DashLineJoin.round, dash: nil)

    // 5. COLOSSAL UNBOXED POWER HERO (Spec v2.7: ALWAYS full integer Watts `W`, smooth crossfade to G-force with ZERO false `0 W`)
    if pm > 0.02 {
        let w = s.vehiclePowerWatts ?? fx.lastValidPowerWatts
        let rw = roundInt(w)
        let valText = "\(rw)"
        let valColor: DashColor
        let valGlow: DashColor
        let subText: String
        if w < -40.0 {
            valColor = pal.jadeHi
            valGlow = pal.jade
            subText = "动能回收"
        } else {
            valColor = mixColor(mixColor(pal.white, pal.gold, dClamp((fill - 0.48) / 0.30, 0.0, 1.0)), pal.crimsonHi, redHot)
            valGlow = mixColor(pal.cyan, pal.crimson, redHot)
            let peakW = roundInt(dMax(s.peakPowerWatts, dMax(0.0, w)))
            subText = peakW >= 50 ? "实时功率 · 峰值 \(peakW)W" : "实时功率"
        }

        let isWide = (rw >= 1000) || (rw <= -100)
        let powerFont = isWide ? 58.0 : 64.0
        let anchorR = isWide ? 474.0 : 458.0
        canvas.drawText(
            text: valText,
            x: anchorR,
            y: 360.0,
            size: powerFont,
            weight: DashFontWeight.heavy,
            color: withAlpha(valColor, pm),
            align: DashTextAlign.right,
            monoDigits: true,
            glowColor: withAlpha(valGlow, 0.42 * pm),
            skew: 0.11,
            kern: -1.5,
            strokeColor: nil,
            strokeWidthPercent: 0.0
        )
        canvas.drawText(
            text: "W",
            x: anchorR + 8.0,
            y: 371.0,
            size: 22.0,
            weight: DashFontWeight.bold,
            color: withAlpha(pal.silver, pm),
            align: DashTextAlign.left,
            monoDigits: false,
            glowColor: nil,
            skew: 0.08,
            kern: 0.5,
            strokeColor: nil,
            strokeWidthPercent: 0.0
        )
        canvas.drawText(
            text: subText,
            x: 424.0,
            y: 414.0,
            size: 13.5,
            weight: DashFontWeight.bold,
            color: withAlpha(pal.dim, pm),
            align: DashTextAlign.center,
            monoDigits: true,
            glowColor: nil,
            skew: 0.0,
            kern: 0.4,
            strokeColor: nil,
            strokeWidthPercent: 0.0
        )
    }

    if gm > 0.02 {
        let g = s.longitudinalG
        let gText = dAbs(g) < 0.03 ? "0.00" : fmtSigned2(g)
        let gColor: DashColor
        let gGlow: DashColor
        let gSub: String
        if g < -0.04 {
            gColor = pal.crimsonHi
            gGlow = pal.crimson
            gSub = "减速制动 · 峰值 \(fmt2(fx.gPeak))G"
        } else {
            gColor = mixColor(pal.white, pal.gold, dClamp((fill - 0.5) / 0.5, 0.0, 1.0))
            gGlow = pal.cyan
            gSub = fx.gPeak >= 0.05 ? "纵向加速 · 峰值 \(fmt2(fx.gPeak))G" : "纵向加速度"
        }

        canvas.drawText(
            text: gText,
            x: 468.0,
            y: 360.0,
            size: 56.0,
            weight: DashFontWeight.heavy,
            color: withAlpha(gColor, gm),
            align: DashTextAlign.right,
            monoDigits: true,
            glowColor: withAlpha(gGlow, 0.40 * gm),
            skew: 0.11,
            kern: -1.2,
            strokeColor: nil,
            strokeWidthPercent: 0.0
        )
        canvas.drawText(
            text: "G",
            x: 476.0,
            y: 371.0,
            size: 22.0,
            weight: DashFontWeight.bold,
            color: withAlpha(pal.silver, gm),
            align: DashTextAlign.left,
            monoDigits: false,
            glowColor: nil,
            skew: 0.08,
            kern: 0.5,
            strokeColor: nil,
            strokeWidthPercent: 0.0
        )
        canvas.drawText(
            text: gSub,
            x: 424.0,
            y: 414.0,
            size: 13.5,
            weight: DashFontWeight.bold,
            color: withAlpha(pal.dim, gm),
            align: DashTextAlign.center,
            monoDigits: true,
            glowColor: nil,
            skew: 0.0,
            kern: 0.4,
            strokeColor: nil,
            strokeWidthPercent: 0.0
        )
    }
}

// MARK: - 5. Open Wing Sanctuaries (Borderless, Spec v2.7 — Zero Altitude, Preserves BLE Slots)

private func drawAeroWingSanctuaries(
    canvas: NinebotThemeCanvas,
    fx: NavHudFXState,
    bat: BatteryPresentation,
    s: NinebotThemeTelemetry,
    pal: AeroPalette
) {
    let labelY = 386.0
    let valueY = 418.0
    let metaY = 454.0
    let hasBLEMode = s.bleConnected || (s.isSimulated && s.vehiclePowerWatts != nil)

    // === LEFT WING SANCTUARY (x: 26..258) — Ride Performance ===
    canvas.drawText(text: "里程", x: 26.0, y: labelY, size: 13.5, weight: DashFontWeight.bold, color: pal.dim, align: DashTextAlign.left, monoDigits: false, glowColor: nil, skew: 0.0, kern: 0.4, strokeColor: nil, strokeWidthPercent: 0.0)
    let tripKm = dMax(0.0, s.tripDistanceKm)
    let tripStr = fmt1(tripKm)
    let tripDigits = tripKm >= 100.0 ? 5.0 : (tripKm >= 10.0 ? 4.0 : 3.0)
    canvas.drawText(text: tripStr, x: 26.0, y: valueY, size: 30.0, weight: DashFontWeight.heavy, color: pal.white, align: DashTextAlign.left, monoDigits: true, glowColor: nil, skew: 0.05, kern: -0.5, strokeColor: nil, strokeWidthPercent: 0.0)
    canvas.drawText(text: "km", x: 26.0 + tripDigits * 18.0 + 4.0, y: valueY + 5.0, size: 13.5, weight: DashFontWeight.bold, color: pal.dim, align: DashTextAlign.left, monoDigits: false, glowColor: nil, skew: 0.0, kern: 0.0, strokeColor: nil, strokeWidthPercent: 0.0)

    canvas.drawText(text: "极速", x: 162.0, y: labelY, size: 13.5, weight: DashFontWeight.bold, color: pal.dim, align: DashTextAlign.left, monoDigits: false, glowColor: nil, skew: 0.0, kern: 0.4, strokeColor: nil, strokeWidthPercent: 0.0)
    canvas.drawText(text: fmt1(dMax(0.0, s.maxSpeedKmh)), x: 162.0, y: valueY, size: 28.0, weight: DashFontWeight.heavy, color: pal.gold, align: DashTextAlign.left, monoDigits: true, glowColor: nil, skew: 0.05, kern: -0.4, strokeColor: nil, strokeWidthPercent: 0.0)

    let srcColor: DashColor
    let srcLabel: String
    if s.isSimulated {
        srcColor = rgba(182.0, 146.0, 255.0)
        srcLabel = "模拟"
    } else if s.telemetrySource == NinebotThemeSpeedSource.externalController && s.bleConnected {
        srcColor = pal.cyan
        srcLabel = "外控"
    } else if s.bleConnected {
        srcColor = pal.cyan
        srcLabel = "蓝牙"
    } else if s.hasGPSFix {
        srcColor = pal.jade
        srcLabel = "定位"
    } else {
        srcColor = pal.gold
        srcLabel = "搜星"
    }
    canvas.fillCircle(cx: 31.0, cy: metaY, radius: 4.0, color: srcColor)
    let leftMeta = hasBLEMode
        ? "\(srcLabel)  ·  均速 \(fmt1(dMax(0.0, s.avgSpeedKmh)))"
        : (s.hasGPSFix && s.gpsAccuracyMeters > 0.0 ? "\(srcLabel)  ·  ±\(iMax(1, roundInt(s.gpsAccuracyMeters)))m" : srcLabel)
    canvas.drawText(
        text: leftMeta,
        x: 42.0,
        y: metaY,
        size: 13.0,
        weight: DashFontWeight.bold,
        color: pal.dim,
        align: DashTextAlign.left,
        monoDigits: true,
        glowColor: nil,
        skew: 0.0,
        kern: 0.0,
        strokeColor: nil,
        strokeWidthPercent: 0.0
    )

    // === RIGHT WING SANCTUARY (x: 588..822) — Energy & Range (BLE) / Avg Speed (GPS-only) ===
    let batLabel: String
    let batValue: String
    let batColor: DashColor
    if let pct = bat.percent {
        batLabel = bat.tag
        batValue = "\(pct)%"
        batColor = pct <= 15 ? pal.crimsonHi : (pct <= 25 ? pal.gold : pal.jade)
    } else {
        if let vt = bat.voltageText {
            batLabel = "电压"
            batValue = vt
            batColor = pal.cyanHi
        } else if s.batteryLevel >= 0.0 {
            let ph = iClamp(roundInt(s.batteryLevel * 100.0), 0, 100)
            batLabel = "手机电量"
            batValue = "\(ph)%"
            batColor = ph <= 20 ? pal.gold : pal.jade
        } else {
            batLabel = "车电"
            batValue = "--"
            batColor = pal.dim
        }
    }

    canvas.drawText(text: batLabel, x: 686.0, y: labelY, size: 13.5, weight: DashFontWeight.bold, color: pal.dim, align: DashTextAlign.right, monoDigits: false, glowColor: nil, skew: 0.0, kern: 0.4, strokeColor: nil, strokeWidthPercent: 0.0)
    canvas.drawText(text: batValue, x: 686.0, y: valueY, size: 30.0, weight: DashFontWeight.heavy, color: batColor, align: DashTextAlign.right, monoDigits: true, glowColor: nil, skew: 0.05, kern: -0.5, strokeColor: nil, strokeWidthPercent: 0.0)

    let barW = 92.0
    let barX = 686.0 - barW
    canvas.drawLine(x1: barX, y1: 438.0, x2: 686.0, y2: 438.0, color: pal.track, width: 3.5, cap: DashLineCap.round)
    let bf = dClamp(fx.batFrac, 0.0, 1.0)
    if bf > 0.02 {
        canvas.drawLine(x1: barX, y1: 438.0, x2: barX + barW * bf, y2: 438.0, color: batColor, width: 3.5, cap: DashLineCap.round)
    }

    // Spec v2.7 §5.1: Keep Range slot ("--" if missing) in BLE mode; use Avg Speed in GPS-only mode (NEVER Altitude!)
    if hasBLEMode {
        canvas.drawText(text: "续航", x: 822.0, y: labelY, size: 13.5, weight: DashFontWeight.bold, color: pal.dim, align: DashTextAlign.right, monoDigits: false, glowColor: nil, skew: 0.0, kern: 0.4, strokeColor: nil, strokeWidthPercent: 0.0)
        if let rng = s.vehicleRangeKm {
            canvas.drawText(text: fmt1(dMax(0.0, rng)), x: 794.0, y: valueY, size: 30.0, weight: DashFontWeight.heavy, color: pal.white, align: DashTextAlign.right, monoDigits: true, glowColor: nil, skew: 0.05, kern: -0.5, strokeColor: nil, strokeWidthPercent: 0.0)
            canvas.drawText(text: "km", x: 822.0, y: valueY + 5.0, size: 13.5, weight: DashFontWeight.bold, color: pal.dim, align: DashTextAlign.right, monoDigits: false, glowColor: nil, skew: 0.0, kern: 0.0, strokeColor: nil, strokeWidthPercent: 0.0)
        } else {
            canvas.drawText(text: "--", x: 822.0, y: valueY, size: 30.0, weight: DashFontWeight.heavy, color: pal.dim, align: DashTextAlign.right, monoDigits: true, glowColor: nil, skew: 0.05, kern: 0.0, strokeColor: nil, strokeWidthPercent: 0.0)
        }
    } else {
        canvas.drawText(text: "均速", x: 822.0, y: labelY, size: 13.5, weight: DashFontWeight.bold, color: pal.dim, align: DashTextAlign.right, monoDigits: false, glowColor: nil, skew: 0.0, kern: 0.4, strokeColor: nil, strokeWidthPercent: 0.0)
        canvas.drawText(text: fmt1(dMax(0.0, s.avgSpeedKmh)), x: 780.0, y: valueY, size: 30.0, weight: DashFontWeight.heavy, color: pal.cyanHi, align: DashTextAlign.right, monoDigits: true, glowColor: nil, skew: 0.05, kern: -0.5, strokeColor: nil, strokeWidthPercent: 0.0)
        canvas.drawText(text: "km/h", x: 822.0, y: valueY + 5.0, size: 13.0, weight: DashFontWeight.bold, color: pal.dim, align: DashTextAlign.right, monoDigits: false, glowColor: nil, skew: 0.0, kern: 0.0, strokeColor: nil, strokeWidthPercent: 0.0)
    }

    // Subtle right floor meta (omit duplicate heading in free-ride when nav header already displays heading)
    let deg = iMax(0, roundInt(s.headingDegrees)) % 360
    let rightMeta: String
    if let vt = bat.voltageText {
        rightMeta = "\(vt)  ·  \(s.compassLabel) \(deg)°"
    } else {
        rightMeta = "\(s.compassLabel) \(deg)°"
    }
    if !rightMeta.isEmpty {
        canvas.drawText(
            text: rightMeta,
            x: 822.0,
            y: metaY,
            size: 13.0,
            weight: DashFontWeight.bold,
            color: pal.dim,
            align: DashTextAlign.right,
            monoDigits: true,
            glowColor: nil,
            skew: 0.0,
            kern: 0.0,
            strokeColor: nil,
            strokeWidthPercent: 0.0
        )
    }
}
