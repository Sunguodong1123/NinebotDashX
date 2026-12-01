// Adapted from zyfzsi/NinebotDash v1.5.2, commit 6f69fda.
// Original source: https://github.com/zyfzsi/NinebotDash
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

// MARK: - Theme 10: WARP TUNNEL 曲速穿梭 (Dynamic 3D Sci-Fi Shuttle Theme — Cross-Platform Source)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.
//
// Visual Architecture:
//   - True 1/z 3D perspective hyperspace warp tunnel with 9 flying chamfered octagonal portal gates,
//     12 converging quantum corridor rails with animated floor-runway energy pulses, and 56 coherent
//     depth-streaking photon warp spears whose velocity & stretch react continuously to speed & load.
//   - Subtle heading-rate-coupled vanishing-point parallax (±14 px damped) so cornering banks the
//     tunnel naturally while keeping all HUD typography rock-steady for 0.2s glance readability.
//   - Dynamic spectrum escalation: Quantum Cyan -> Electric Cobalt -> Ion Violet -> Overdrive Crimson,
//     plus Emerald-Teal magnetic braking aura during energy regeneration / hard braking.
//   - Shared Power <-> Longitudinal G-Force straight full-height plasma cell bar with continuous fractional
//     leading-cell illumination, sliding plasma comet head, peak-hold marker, and full integer Watts.
//   - Strictly 0 pixels drawn into Ninebot native keep-out zones (top y=0..48, right 616..844 x 48..268).
//   - Complies with DASHBOARD_DESIGN_SPEC v2.7: mandatory current time (HH:mm), zero duration/altitude/gears.

final class WarpTunnelFXState {
    var lastStamp: Double = -1.0
    var lastInput: NinebotThemeTelemetry?
    var warpPhase: Double = 0.0
    var starPhase: Double = 0.0
    var railPulsePhase: Double = 0.0
    var lastHeading: Double = -1.0
    var rollOffset: Double = 0.0
    var powerMix: Double = 1.0
    var speedFrac: Double = 0.0
    var powerOutFill: Double = 0.0
    var powerRegFill: Double = 0.0
    var powerHoldFill: Double = 0.0
    var scaleKW: Double = 0.5
    var redlineGlow: Double = 0.0
    var warpSurge: Double = 0.0
    var batFill: Double = 0.0
    var peakAbsG: Double = 0.0

    init() {}
}

struct WarpPalette: Equatable, Sendable {
    let cyan: DashColor
    let cobalt: DashColor
    let violet: DashColor
    let crimson: DashColor
    let amber: DashColor
    let emerald: DashColor
    let starWhite: DashColor
    let iceLabel: DashColor
}

func updateWarpTunnelFX(
    fx: WarpTunnelFXState,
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

    let maxScale = dMax(40.0, s.maxScaleKmh)
    let speed = dMax(0.0, s.speedKmh)
    let targetSpeedFrac = dClamp(speed / maxScale, 0.0, 1.0)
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
    } else if speed < 0.5 && s.tripDistanceKm < 0.01 {
        fx.peakAbsG = 0.0
    }

    let gPeakFrac = fx.peakAbsG > gDeadzone ? dClamp((fx.peakAbsG - gDeadzone) / gSpan, 0.0, 1.0) : 0.0

    let targetOut = hasPower ? reading.outputFrac : gPos
    let targetReg = hasPower ? reading.regenFrac : gNeg
    let targetHold = hasPower ? reading.holdFrac : gPeakFrac

    let speedHeat = dClamp((targetSpeedFrac - 0.76) / 0.24, 0.0, 1.0)
    let powerHeat = dClamp((targetOut - 0.72) / 0.28, 0.0, 1.0)
    let targetRedline = dMax(speedHeat, powerHeat)
    let targetSurge = dClamp(targetSpeedFrac * 0.72 + targetOut * 0.42 - targetReg * 0.22, 0.0, 1.0)

    let targetBat: Double
    if let pct = bat.percent {
        targetBat = dClamp(toDouble(pct) / 100.0, 0.0, 1.0)
    } else {
        if let volt = bat.voltageVolts {
            let nom = toDouble(s.batteryNominalVoltage ?? 72)
            let lo = nom * 0.88
            let hi = nom * 1.14
            targetBat = dClamp((volt - lo) / dMax(1.0, hi - lo), 0.0, 1.0)
        } else if s.batteryLevel >= 0.0 {
            targetBat = dClamp(s.batteryLevel, 0.0, 1.0)
        } else {
            targetBat = 0.0
        }
    }

    let headingNorm = dRem(dRem(s.headingDegrees, 360.0) + 360.0, 360.0)

    if snap {
        fx.powerMix = targetPowerMix
        fx.speedFrac = targetSpeedFrac
        fx.powerOutFill = targetOut
        fx.powerRegFill = targetReg
        fx.powerHoldFill = targetHold
        fx.scaleKW = targetScaleKW
        fx.redlineGlow = targetRedline
        fx.warpSurge = targetSurge
        fx.batFill = targetBat
        // Deterministic mid-flight phase seed for single-frame exports & first frame
        let seed = dAbs(s.tripDistanceKm * 3.17 + speed * 0.037 + dAbs(now) * 0.07)
        fx.warpPhase = dRem(seed, 1.0)
        fx.starPhase = dRem(seed * 1.43 + 0.27, 1.0)
        fx.railPulsePhase = dRem(seed * 1.85 + 0.51, 1.0)
        fx.rollOffset = 0.0
        fx.lastHeading = headingNorm
    } else {
        let aMode = 1.0 - dExp(-dt / 0.18)
        fx.powerMix += (targetPowerMix - fx.powerMix) * aMode

        let aSpeed = 1.0 - dExp(-dt / 0.055)
        fx.speedFrac += (targetSpeedFrac - fx.speedFrac) * aSpeed

        let outTau = targetOut >= fx.powerOutFill ? 0.045 : 0.15
        let aOut = 1.0 - dExp(-dt / outTau)
        fx.powerOutFill += (targetOut - fx.powerOutFill) * aOut

        let regTau = targetReg >= fx.powerRegFill ? 0.05 : 0.16
        let aReg = 1.0 - dExp(-dt / regTau)
        fx.powerRegFill += (targetReg - fx.powerRegFill) * aReg

        let holdTau = targetHold >= fx.powerHoldFill ? 0.035 : 0.18
        let aHold = 1.0 - dExp(-dt / holdTau)
        fx.powerHoldFill += (targetHold - fx.powerHoldFill) * aHold

        let aScale = 1.0 - dExp(-dt / 0.25)
        fx.scaleKW += (targetScaleKW - fx.scaleKW) * aScale

        let redTau = targetRedline >= fx.redlineGlow ? 0.09 : 0.22
        let aRed = 1.0 - dExp(-dt / redTau)
        fx.redlineGlow += (targetRedline - fx.redlineGlow) * aRed

        let surgeTau = targetSurge >= fx.warpSurge ? 0.07 : 0.18
        let aSurge = 1.0 - dExp(-dt / surgeTau)
        fx.warpSurge += (targetSurge - fx.warpSurge) * aSurge

        let aBat = 1.0 - dExp(-dt / 0.28)
        fx.batFill += (targetBat - fx.batFill) * aBat

        // Continuous 3D shuttle motion: calm orbital drift at 0 km/h, thrilling hyperspace warp at speed
        let speedCurve = fx.speedFrac * (0.45 + 0.55 * fx.speedFrac)
        let gateRate = 0.20 + 1.95 * speedCurve + 1.00 * fx.powerOutFill - 0.10 * fx.powerRegFill
        let clampedGateRate = dMax(0.12, gateRate)
        fx.warpPhase = dRem(fx.warpPhase + clampedGateRate * dt, 1.0)
        fx.starPhase = dRem(fx.starPhase + clampedGateRate * 1.55 * dt, 1.0)
        fx.railPulsePhase = dRem(fx.railPulsePhase + clampedGateRate * 1.30 * dt, 1.0)

        // Subtle heading-rate vanishing-point parallax during turns (smoothly damped back to 0)
        if fx.lastHeading >= 0.0 && dt > 0.005 {
            var dHead = headingNorm - fx.lastHeading
            if dHead > 180.0 {
                dHead -= 360.0
            }
            if dHead < -180.0 {
                dHead += 360.0
            }
            let turnRate = dHead / dt
            let speedWeight = dClamp(speed / 25.0, 0.0, 1.0)
            let targetRoll = dClamp(-turnRate * 0.28 * speedWeight, -14.0, 14.0)
            let aRoll = 1.0 - dExp(-dt / 0.24)
            fx.rollOffset += (targetRoll - fx.rollOffset) * aRoll
        }
        fx.lastHeading = headingNorm
    }

    fx.lastStamp = now
}

private func warpHeatColor(_ t: Double, pal: WarpPalette, alpha: Double = 1.0) -> DashColor {
    let x = dClamp(t, 0.0, 1.0)
    let c: DashColor
    if x < 0.48 {
        c = mixColor(pal.cyan, pal.cobalt, x / 0.48)
    } else if x < 0.74 {
        c = mixColor(pal.cobalt, pal.violet, (x - 0.48) / 0.26)
    } else if x < 0.89 {
        c = mixColor(pal.violet, pal.crimson, (x - 0.74) / 0.15)
    } else {
        c = mixColor(pal.crimson, pal.amber, (x - 0.89) / 0.11 * 0.55)
    }
    return withAlpha(c, alpha)
}

private func warpAmbientAccent(fx: WarpTunnelFXState, pal: WarpPalette) -> DashColor {
    // Stay crisp electric cyan through calm/cruise, escalating to cobalt-violet and overdrive crimson
    let heatT = dClamp(fx.warpSurge * 0.62 + fx.redlineGlow * 0.46, 0.0, 1.0)
    let base = warpHeatColor(heatT, pal: pal)
    if fx.powerRegFill > 0.05 {
        return mixColor(base, pal.emerald, dClamp(fx.powerRegFill * 0.85, 0.0, 0.85))
    }
    return base
}

func drawWarpTunnelTheme(
    canvas: NinebotThemeCanvas,
    powerFX: PowerFXState,
    warpFX: WarpTunnelFXState,
    s: NinebotThemeTelemetry
) {
    let pal = WarpPalette(
        cyan: rgba(0.0, 234.0, 255.0),
        cobalt: rgba(34.0, 134.0, 255.0),
        violet: rgba(138.0, 82.0, 255.0),
        crimson: rgba(255.0, 44.0, 96.0),
        amber: rgba(255.0, 194.0, 74.0),
        emerald: rgba(26.0, 240.0, 176.0),
        starWhite: rgba(244.0, 251.0, 255.0),
        iceLabel: rgba(158.0, 204.0, 236.0)
    )

    let reading = computePowerReading(state: powerFX, s: s)
    let bat = resolveBatteryPresentation(s: s)
    updateWarpTunnelFX(fx: warpFX, s: s, reading: reading, bat: bat)

    let now = snapshotClockSec(s)
    let idleBreath = 0.5 + 0.5 * dSin(now * 2.0 * DASH_PI * 0.55)
    let redPulse = 0.5 + 0.5 * dSin(now * 2.0 * DASH_PI * 1.9)

    // 1. Pure pitch-black base so Ninebot keep-out zones remain strictly R+G+B == 0
    canvas.fillRect(
        rect: DashRect(x: 0.0, y: 0.0, width: DASH_WIDTH, height: DASH_HEIGHT),
        color: rgba(0.0, 0.0, 0.0)
    )

    // 2. Full 3D Hyperspace Warp Tunnel (strictly clipped away from Ninebot keepouts)
    drawWarpTunnelScene(
        canvas: canvas,
        fx: warpFX,
        pal: pal,
        idleBreath: idleBreath,
        redPulse: redPulse
    )

    // 3. Center Holographic Speed Core + Mandatory Current Time Crown
    drawWarpSpeedCore(
        canvas: canvas,
        fx: warpFX,
        s: s,
        pal: pal,
        idleBreath: idleBreath,
        redPulse: redPulse
    )

    // 4. Shared Swept-Wing Plasma Thruster Bar (Motor Power <-> Longitudinal G-Force)
    drawWarpThrusterBar(
        canvas: canvas,
        fx: warpFX,
        s: s,
        reading: reading,
        pal: pal,
        redPulse: redPulse
    )

    // 5. Symmetrical Lower Holographic Telemetry Deck
    drawWarpTelemetryDeck(
        canvas: canvas,
        fx: warpFX,
        s: s,
        reading: reading,
        bat: bat,
        pal: pal,
        redPulse: redPulse
    )
}

private func buildOctagonGatePath(cx: Double, cy: Double, rx: Double, ry: Double) -> DashPath {
    let chX = rx * 0.48
    let chY = ry * 0.44
    let p = DashPath()
    p.moveTo(cx - chX, cy - ry)
    p.lineTo(cx + chX, cy - ry)
    p.lineTo(cx + rx, cy - chY)
    p.lineTo(cx + rx, cy + chY)
    p.lineTo(cx + chX, cy + ry)
    p.lineTo(cx - chX, cy + ry)
    p.lineTo(cx - rx, cy + chY)
    p.lineTo(cx - rx, cy - chY)
    p.close()
    return p
}

private func drawWarpTunnelScene(
    canvas: NinebotThemeCanvas,
    fx: WarpTunnelFXState,
    pal: WarpPalette,
    idleBreath: Double,
    redPulse: Double
) {
    let vpX = 424.0 + fx.rollOffset
    let vpY = 186.0
    let accent = warpAmbientAccent(fx: fx, pal: pal)
    let farAccent = fx.powerRegFill > 0.08
        ? mixColor(pal.cyan, pal.emerald, 0.35 + fx.powerRegFill * 0.55)
        : (fx.redlineGlow > 0.12
            ? mixColor(pal.violet, pal.crimson, fx.redlineGlow * 0.75)
            : mixColor(pal.cobalt, pal.violet, dClamp(fx.warpSurge * 0.65, 0.0, 0.65)))

    canvas.save()
    canvas.clipOutNinebotKeepouts()

    // Deep cosmic gradient base inside safe viewport
    canvas.fillLinearGradient(
        rect: DashRect(x: 0.0, y: 48.0, width: DASH_WIDTH, height: DASH_HEIGHT - 48.0),
        x1: 0.0, y1: 48.0, x2: 0.0, y2: DASH_HEIGHT,
        colors: [
            rgba(2.0, 5.0, 14.0),
            rgba(4.0, 13.0, 30.0),
            rgba(3.0, 8.0, 20.0)
        ],
        locations: [0.0, 0.42, 1.0]
    )

    // Deep wormhole nebula aura centered on the 3D vanishing point
    let nebulaAlpha = 0.26 + 0.22 * fx.warpSurge + 0.06 * idleBreath + 0.14 * fx.redlineGlow * redPulse
    canvas.drawRadialGradient(
        cx: vpX, cy: vpY, radius: 430.0,
        colors: [
            withAlpha(accent, dMin(0.62, nebulaAlpha)),
            withAlpha(farAccent, dMin(0.32, nebulaAlpha * 0.48)),
            rgba(2.0, 6.0, 18.0, 0.0)
        ],
        locations: [0.0, 0.44, 1.0]
    )

    // Secondary dramatic lower-left & lower-right warp plasma rim bloom at high load
    if fx.warpSurge > 0.22 || fx.redlineGlow > 0.05 {
        let rimK = dClamp((fx.warpSurge - 0.22) / 0.78, 0.0, 1.0)
        let rimCol = fx.redlineGlow > 0.15
            ? mixColor(pal.violet, pal.crimson, fx.redlineGlow)
            : accent
        let rimA = 0.15 * rimK + 0.24 * fx.redlineGlow * (0.7 + 0.3 * redPulse)
        canvas.drawRadialGradient(
            cx: 48.0, cy: 276.0, radius: 225.0,
            colors: [withAlpha(rimCol, rimA), withAlpha(rimCol, 0.0)],
            locations: [0.0, 1.0]
        )
        canvas.drawRadialGradient(
            cx: 816.0, cy: 360.0, radius: 225.0,
            colors: [withAlpha(rimCol, rimA), withAlpha(rimCol, 0.0)],
            locations: [0.0, 1.0]
        )
    }

    // Converging 3D perspective corridor rails (8 octagonal corners + 2 horizon flanks + 2 floor runway tracks)
    let baseRx = 352.0
    let baseRy = 208.0
    let railXs: [Double] = [
        -0.48, 0.48, 1.0, 1.0, 0.48, -0.48, -1.0, -1.0,
        -1.0, 1.0, -0.20, 0.20
    ]
    let railYs: [Double] = [
        -1.0, -1.0, -0.44, 0.44, 1.0, 1.0, 0.44, -0.44,
        0.0, 0.0, 1.0, 1.0
    ]
    let nearS = 1.48
    let midS = 0.56
    let farS = 0.16

    for idx in 0..<railXs.count {
        let rx = railXs[idx] * baseRx
        let ry = railYs[idx] * baseRy
        let isFloorRunway = (idx == 4 || idx == 5 || idx == 10 || idx == 11)
        let isSideMid = (idx == 8 || idx == 9)
        let baseAlpha = isFloorRunway ? (0.36 + 0.28 * fx.warpSurge) : (isSideMid ? 0.22 : (0.26 + 0.22 * fx.warpSurge))
        let railCol = isFloorRunway ? accent : farAccent

        // Far segment
        canvas.drawLine(
            x1: vpX + rx * farS, y1: vpY + ry * farS,
            x2: vpX + rx * midS, y2: vpY + ry * midS,
            color: withAlpha(railCol, baseAlpha * 0.48),
            width: isFloorRunway ? 1.8 : 1.5,
            cap: DashLineCap.butt
        )
        // Near foreground segment (brighter + thicker for crisp 3D depth)
        canvas.drawLine(
            x1: vpX + rx * midS, y1: vpY + ry * midS,
            x2: vpX + rx * nearS, y2: vpY + ry * nearS,
            color: withAlpha(lightenColor(railCol, 0.24), baseAlpha),
            width: isFloorRunway ? 2.5 : 1.8,
            cap: DashLineCap.butt
        )

        // Animated light-pulses rushing down the floor runway rails toward the cockpit
        if isFloorRunway {
            for pIdx in 0..<3 {
                let pu = dRem(toDouble(pIdx) / 3.0 + fx.railPulsePhase + (idx >= 10 ? 0.16 : 0.0), 1.0)
                let sA = 0.17 * dExp(pu * 2.15)
                let sB = sA * (1.15 + 0.20 * fx.warpSurge)
                let fadeIn = dClamp(pu / 0.18, 0.0, 1.0)
                let fadeOut = dClamp((1.0 - pu) / 0.15, 0.0, 1.0)
                let pa = fadeIn * fadeOut * (0.48 + 0.50 * fx.warpSurge)
                canvas.drawLine(
                    x1: vpX + rx * sA, y1: vpY + ry * sA,
                    x2: vpX + rx * sB, y2: vpY + ry * sB,
                    color: withAlpha(lightenColor(accent, 0.60), pa),
                    width: 2.3 + 2.4 * pu,
                    cap: DashLineCap.round
                )
            }
        }
    }

    // 9 Flying 3D Chamfered Octagonal Warp Gates (exponential 1/z expansion for true constant-speed camera flight)
    let gateCount = 9
    for g in 0..<gateCount {
        let u = dRem(toDouble(g) / toDouble(gateCount) + fx.warpPhase, 1.0)
        let sc = 0.14 * dExp(u * 2.34)
        let grx = baseRx * sc
        let gry = baseRy * sc

        let fadeIn = dClamp(u / 0.20, 0.0, 1.0)
        let fadeOut = dClamp((1.0 - u) / 0.14, 0.0, 1.0)
        let vis = fadeIn * fadeOut
        if vis > 0.01 {
            let gatePath = buildOctagonGatePath(cx: vpX, cy: vpY, rx: grx, ry: gry)
            let depthColor = mixColor(farAccent, lightenColor(accent, 0.30), u)
            let ringAlpha = vis * (0.28 + 0.52 * u) * (0.74 + 0.34 * fx.warpSurge)
            let lw = 1.6 + 2.2 * u

            // Outer soft plasma glow pass on mid-to-near gates
            if u > 0.26 {
                canvas.strokePath(
                    path: gatePath,
                    color: withAlpha(depthColor, ringAlpha * 0.30),
                    lineWidth: lw * 2.9,
                    cap: DashLineCap.butt,
                    join: DashLineJoin.miter,
                    dash: nil
                )
            }

            // Crisp neon structural frame
            canvas.strokePath(
                path: gatePath,
                color: withAlpha(depthColor, dMin(0.96, ringAlpha)),
                lineWidth: lw,
                cap: DashLineCap.butt,
                join: DashLineJoin.miter,
                dash: nil
            )

            // Luminous side flank chevrons & glowing runway cross-beam on approaching gates
            if u > 0.22 {
                let chX = grx * 0.48
                let chY = gry * 0.44
                let hiCol = withAlpha(lightenColor(accent, 0.62), dMin(0.98, ringAlpha * 1.25))
                let hiW = lw + 1.15

                // Left flank energy rail
                canvas.drawLine(
                    x1: vpX - grx, y1: vpY - chY,
                    x2: vpX - grx, y2: vpY + chY,
                    color: hiCol, width: hiW, cap: DashLineCap.round
                )
                // Right flank energy rail
                canvas.drawLine(
                    x1: vpX + grx, y1: vpY - chY,
                    x2: vpX + grx, y2: vpY + chY,
                    color: hiCol, width: hiW, cap: DashLineCap.round
                )
                // Floor runway cross-tie (strong forward-rush parallax cue!)
                canvas.drawLine(
                    x1: vpX - chX, y1: vpY + gry,
                    x2: vpX + chX, y2: vpY + gry,
                    color: withAlpha(pal.starWhite, dMin(0.90, ringAlpha * 1.08)),
                    width: hiW * 0.94, cap: DashLineCap.round
                )
            }
        }
    }

    // Distant Singularity Aperture Ring inside the tunnel core
    let coreRx = 52.0 + 4.0 * idleBreath
    let coreRy = 31.0 + 2.5 * idleBreath
    let coreGate = buildOctagonGatePath(cx: vpX, cy: vpY, rx: coreRx, ry: coreRy)
    canvas.strokePath(
        path: coreGate,
        color: withAlpha(accent, 0.30 + 0.18 * idleBreath + 0.18 * fx.warpSurge),
        lineWidth: 2.0,
        cap: DashLineCap.butt,
        join: DashLineJoin.miter,
        dash: nil
    )

    // 56 Coherent 3D Hyperspace Photon / Starlight Warp Streaks
    let starCount = 56
    for i in 0..<starCount {
        let theta = hashUnit(i, 17) * 2.0 * DASH_PI
        let laneSpeed = 0.68 + 0.64 * hashUnit(i, 29)
        let phase0 = hashUnit(i, 43)
        let u = dRem(phase0 + fx.starPhase * laneSpeed, 1.0)

        let dx = dCos(theta) * 1.50
        let dy = dSin(theta) * 0.94
        let r0 = 36.0 * dExp(u * 2.40)
        let streakLen = (5.0 + 16.0 * u) + (30.0 + 128.0 * u) * fx.warpSurge * laneSpeed

        let x1 = vpX + dx * r0
        let y1 = vpY + dy * r0
        let x2 = vpX + dx * (r0 + streakLen)
        let y2 = vpY + dy * (r0 + streakLen)

        let fadeIn = dClamp((u - 0.08) / 0.22, 0.0, 1.0)
        let fadeOut = dClamp((1.0 - u) / 0.10, 0.0, 1.0)
        let starAlpha = fadeIn * fadeOut * (0.36 + 0.60 * u) * (0.64 + 0.46 * fx.warpSurge)

        if starAlpha > 0.02 {
            let tint: DashColor
            if i % 4 == 0 {
                tint = pal.starWhite
            } else if i % 4 == 1 {
                tint = accent
            } else if i % 4 == 2 {
                tint = lightenColor(farAccent, 0.38)
            } else {
                tint = fx.redlineGlow > 0.22 ? pal.amber : pal.cyan
            }

            if fx.warpSurge > 0.16 && u > 0.30 {
                canvas.drawLine(
                    x1: x1, y1: y1, x2: x2, y2: y2,
                    color: withAlpha(tint, starAlpha * 0.30),
                    width: 3.6 + 2.8 * u,
                    cap: DashLineCap.round
                )
            }
            canvas.drawLine(
                x1: x1, y1: y1, x2: x2, y2: y2,
                color: withAlpha(tint, dMin(0.98, starAlpha)),
                width: 1.6 + 1.45 * u,
                cap: DashLineCap.round
            )
            // Crisp photon star head
            canvas.fillCircle(
                cx: x2, cy: y2,
                radius: 1.55 + 1.35 * u,
                color: withAlpha(pal.starWhite, dMin(0.98, starAlpha * 1.18))
            )
        }
    }

    // Seal the 4px far-right sliver beside Ninebot's right floating box (x=844..848, y=48..268)
    canvas.fillRect(
        rect: DashRect(x: 842.0, y: 48.0, width: 6.0, height: 222.0),
        color: rgba(0.0, 0.0, 0.0)
    )

    // Soft black optical feather along top keepout border (y = 48..74) so gates never look hard-cut
    canvas.fillLinearGradient(
        rect: DashRect(x: 0.0, y: 48.0, width: DASH_WIDTH, height: 28.0),
        x1: 0.0, y1: 48.0, x2: 0.0, y2: 76.0,
        colors: [rgba(0.0, 0.0, 0.0, 0.96), rgba(0.0, 0.0, 0.0, 0.0)]
    )

    // Seamless corner-feathered canopy mask bordering Ninebot right floating box (zero stair-step!)
    canvas.fillLinearGradient(
        rect: DashRect(x: 580.0, y: 48.0, width: 36.0, height: 220.0),
        x1: 616.0, y1: 48.0, x2: 580.0, y2: 48.0,
        colors: [rgba(0.0, 0.0, 0.0, 0.96), rgba(0.0, 0.0, 0.0, 0.0)]
    )
    canvas.fillLinearGradient(
        rect: DashRect(x: 616.0, y: 268.0, width: 232.0, height: 24.0),
        x1: 616.0, y1: 268.0, x2: 616.0, y2: 292.0,
        colors: [rgba(0.0, 0.0, 0.0, 0.94), rgba(0.0, 0.0, 0.0, 0.0)]
    )
    canvas.drawRadialGradient(
        cx: 616.0, cy: 268.0, radius: 34.0,
        colors: [rgba(0.0, 0.0, 0.0, 0.90), rgba(0.0, 0.0, 0.0, 0.0)],
        locations: [0.0, 1.0]
    )

    // Dark translucent cockpit console floor veil (y = 286..480) for ultra-crisp telemetry contrast
    canvas.fillLinearGradient(
        rect: DashRect(x: 0.0, y: 286.0, width: DASH_WIDTH, height: 194.0),
        x1: 0.0, y1: 286.0, x2: 0.0, y2: 480.0,
        colors: [
            rgba(2.0, 5.0, 14.0, 0.0),
            rgba(2.0, 6.0, 16.0, 0.68),
            rgba(1.0, 4.0, 12.0, 0.88)
        ],
        locations: [0.0, 0.42, 1.0]
    )

    // Overdrive edge warp-pulse vignette (strictly inside safe zone, low-frequency 1.9 Hz)
    if fx.redlineGlow > 0.08 {
        let edgeA = fx.redlineGlow * (0.20 + 0.18 * redPulse)
        canvas.fillLinearGradient(
            rect: DashRect(x: 0.0, y: 48.0, width: 54.0, height: DASH_HEIGHT - 48.0),
            x1: 0.0, y1: 0.0, x2: 54.0, y2: 0.0,
            colors: [withAlpha(pal.crimson, edgeA), withAlpha(pal.crimson, 0.0)]
        )
        canvas.fillLinearGradient(
            rect: DashRect(x: 0.0, y: DASH_HEIGHT - 44.0, width: DASH_WIDTH, height: 44.0),
            x1: 0.0, y1: DASH_HEIGHT, x2: 0.0, y2: DASH_HEIGHT - 44.0,
            colors: [withAlpha(pal.crimson, edgeA * 0.85), withAlpha(pal.crimson, 0.0)]
        )
    }

    canvas.restore()
}

private func drawWarpSpeedCore(
    canvas: NinebotThemeCanvas,
    fx: WarpTunnelFXState,
    s: NinebotThemeTelemetry,
    pal: WarpPalette,
    idleBreath: Double,
    redPulse: Double
) {
    let cx = 424.0
    let cy = 178.0
    let accent = warpAmbientAccent(fx: fx, pal: pal)

    // Optical readability sanctuary directly behind hero speed so dynamic warp gates never obscure digits
    canvas.drawRadialGradient(
        cx: cx, cy: cy + 2.0, radius: 132.0,
        colors: [
            rgba(2.0, 7.0, 18.0, 0.86),
            rgba(2.0, 7.0, 18.0, 0.64),
            rgba(2.0, 7.0, 18.0, 0.0)
        ],
        locations: [0.0, 0.62, 1.0]
    )

    // Subtle upper-left source status badge (tiny footprint, preserves 95% of left tunnel view)
    let srcInfo = sourceIndicator(s: s, darkStyle: true)
    let srcDotX = 28.0
    let srcDotY = 76.0
    canvas.drawRadialGlow(
        cx: srcDotX, cy: srcDotY, radius: 9.0,
        innerColor: withAlpha(srcInfo.color, 0.55 + 0.25 * idleBreath),
        outerColor: withAlpha(srcInfo.color, 0.0)
    )
    canvas.fillCircle(cx: srcDotX, cy: srcDotY, radius: 4.0, color: srcInfo.color)
    canvas.drawText(
        text: srcInfo.label,
        x: srcDotX + 12.0, y: srcDotY,
        size: 13.0, weight: DashFontWeight.bold,
        color: rgba(224.0, 240.0, 255.0, 0.92),
        align: DashTextAlign.left, monoDigits: true
    )

    // Mandatory Current Time Crown at top center (y = 74, clear of y = 48 keepout!)
    let timeText = s.formattedDuration
    let crownY = 74.0
    canvas.drawLine(
        x1: cx - 78.0, y1: crownY, x2: cx - 61.0, y2: crownY,
        color: withAlpha(accent, 0.62), width: 2.0, cap: DashLineCap.round
    )
    canvas.drawLine(
        x1: cx + 61.0, y1: crownY, x2: cx + 78.0, y2: crownY,
        color: withAlpha(accent, 0.62), width: 2.0, cap: DashLineCap.round
    )
    canvas.fillCircle(cx: cx - 61.0, cy: crownY, radius: 2.3, color: pal.starWhite)
    canvas.fillCircle(cx: cx + 61.0, cy: crownY, radius: 2.3, color: pal.starWhite)
    canvas.drawText(
        text: timeText,
        x: cx, y: crownY,
        size: 19.0, weight: DashFontWeight.heavy,
        color: pal.starWhite,
        align: DashTextAlign.center, monoDigits: true,
        glowColor: withAlpha(accent, 0.48)
    )

    // Twin Symmetrical Holographic Warp Velocity Arcs (left & right brackets around Hero Speed)
    let arcR = 136.0
    let arcSweep = 78.0
    let leftStart = 141.0
    let leftEnd = 219.0
    let rightStart = -39.0
    let rightEnd = 39.0

    // Outer technical hairline framing rings
    canvas.drawArc(
        cx: cx, cy: cy, radius: arcR + 12.0,
        startDeg: leftStart + 4.0, endDeg: leftEnd - 4.0,
        color: withAlpha(accent, 0.28), lineWidth: 1.8, cap: DashLineCap.round
    )
    canvas.drawArc(
        cx: cx, cy: cy, radius: arcR + 12.0,
        startDeg: rightStart + 4.0, endDeg: rightEnd - 4.0,
        color: withAlpha(accent, 0.28), lineWidth: 1.8, cap: DashLineCap.round
    )

    // Base recessed tracks + top crimson redline zone preview
    canvas.drawArc(
        cx: cx, cy: cy, radius: arcR,
        startDeg: leftStart, endDeg: leftEnd,
        color: rgba(255.0, 255.0, 255.0, 0.09), lineWidth: 8.5, cap: DashLineCap.butt
    )
    canvas.drawArc(
        cx: cx, cy: cy, radius: arcR,
        startDeg: rightStart, endDeg: rightEnd,
        color: rgba(255.0, 255.0, 255.0, 0.09), lineWidth: 8.5, cap: DashLineCap.butt
    )
    let redSpan = arcSweep * 0.18
    canvas.drawArc(
        cx: cx, cy: cy, radius: arcR,
        startDeg: leftEnd - redSpan, endDeg: leftEnd,
        color: withAlpha(pal.crimson, 0.30), lineWidth: 8.5, cap: DashLineCap.butt
    )
    canvas.drawArc(
        cx: cx, cy: cy, radius: arcR,
        startDeg: rightStart, endDeg: rightStart + redSpan,
        color: withAlpha(pal.crimson, 0.30), lineWidth: 8.5, cap: DashLineCap.butt
    )

    // Continuous smooth-fill multi-band velocity arcs (24 smooth micro-bands + fractional tip)
    let bands = 24
    let bandDeg = arcSweep / toDouble(bands)
    let exactBands = fx.speedFrac * toDouble(bands)
    if exactBands > 0.02 {
        for b in 0..<bands {
            let fill = dClamp(exactBands - toDouble(b), 0.0, 1.0)
            if fill > 0.01 {
                let t = (toDouble(b) + fill) / toDouble(bands)
                let col = warpHeatColor(t, pal: pal)
                let la0 = leftStart + toDouble(b) * bandDeg
                let la1 = la0 + bandDeg * fill + 0.35
                let ra1 = rightEnd - toDouble(b) * bandDeg
                let ra0 = ra1 - bandDeg * fill - 0.35

                // Soft plasma aura
                canvas.drawArc(
                    cx: cx, cy: cy, radius: arcR,
                    startDeg: la0, endDeg: la1,
                    color: withAlpha(col, 0.28 * fill), lineWidth: 18.0, cap: DashLineCap.butt
                )
                canvas.drawArc(
                    cx: cx, cy: cy, radius: arcR,
                    startDeg: ra0, endDeg: ra1,
                    color: withAlpha(col, 0.28 * fill), lineWidth: 18.0, cap: DashLineCap.butt
                )
                // Crisp solid core
                canvas.drawArc(
                    cx: cx, cy: cy, radius: arcR,
                    startDeg: la0, endDeg: la1,
                    color: withAlpha(lightenColor(col, 0.18), 0.96 * fill), lineWidth: 8.5, cap: DashLineCap.butt
                )
                canvas.drawArc(
                    cx: cx, cy: cy, radius: arcR,
                    startDeg: ra0, endDeg: ra1,
                    color: withAlpha(lightenColor(col, 0.18), 0.96 * fill), lineWidth: 8.5, cap: DashLineCap.butt
                )
            }
        }

        // Twin gliding plasma comet tips at exact continuous float position
        let tipCol = warpHeatColor(fx.speedFrac, pal: pal)
        let lTipRad = (leftStart + fx.speedFrac * arcSweep) * DASH_PI / 180.0
        let rTipRad = (rightEnd - fx.speedFrac * arcSweep) * DASH_PI / 180.0
        let ltx = cx + dCos(lTipRad) * arcR
        let lty = cy + dSin(lTipRad) * arcR
        let rtx = cx + dCos(rTipRad) * arcR
        let rty = cy + dSin(rTipRad) * arcR

        canvas.drawRadialGlow(
            cx: ltx, cy: lty, radius: 22.0,
            innerColor: withAlpha(tipCol, 0.88), outerColor: withAlpha(tipCol, 0.0)
        )
        canvas.drawRadialGlow(
            cx: rtx, cy: rty, radius: 22.0,
            innerColor: withAlpha(tipCol, 0.88), outerColor: withAlpha(tipCol, 0.0)
        )
        canvas.fillCircle(cx: ltx, cy: lty, radius: 4.5, color: pal.starWhite)
        canvas.fillCircle(cx: rtx, cy: rty, radius: 4.5, color: pal.starWhite)
    }

    // Crisp calibrated tick marks on inner rim of twin velocity arcs
    for tickIdx in 0...4 {
        let tf = toDouble(tickIdx) / 4.0
        let lit = tf <= fx.speedFrac + 0.01
        let lRad = (leftStart + tf * arcSweep) * DASH_PI / 180.0
        let rRad = (rightEnd - tf * arcSweep) * DASH_PI / 180.0
        let tCol = lit ? pal.starWhite : rgba(160.0, 198.0, 232.0, 0.44)
        let rIn = arcR - 12.0
        let rOut = arcR - 5.0
        canvas.drawLine(
            x1: cx + dCos(lRad) * rIn, y1: cy + dSin(lRad) * rIn,
            x2: cx + dCos(lRad) * rOut, y2: cy + dSin(lRad) * rOut,
            color: tCol, width: 2.2, cap: DashLineCap.round
        )
        canvas.drawLine(
            x1: cx + dCos(rRad) * rIn, y1: cy + dSin(rRad) * rIn,
            x2: cx + dCos(rRad) * rOut, y2: cy + dSin(rRad) * rOut,
            color: tCol, width: 2.2, cap: DashLineCap.round
        )
    }

    // L1 Hero Speed Numerals (136 pt heavy, 3-digit >= 104 pt, strictly monoDigits)
    let speedText = "\(iMax(0, roundInt(s.speedKmh)))"
    let digitSize = speedText.count >= 3 ? 104.0 : 136.0
    let bottomTint = fx.redlineGlow > 0.20
        ? mixColor(rgba(218.0, 246.0, 255.0), rgba(255.0, 146.0, 168.0), fx.redlineGlow)
        : mixColor(rgba(218.0, 248.0, 255.0), lightenColor(accent, 0.56), 0.36 + 0.34 * fx.warpSurge)
    let speedGlow = withAlpha(
        fx.redlineGlow > 0.25 ? pal.crimson : accent,
        0.54 + 0.26 * fx.warpSurge + 0.16 * fx.redlineGlow * redPulse
    )

    canvas.drawGradientText(
        text: speedText,
        x: cx, y: cy - 2.0,
        size: digitSize,
        colors: [rgba(255.0, 255.0, 255.0), rgba(244.0, 252.0, 255.0), bottomTint],
        glowColor: speedGlow,
        skew: 0.08,
        align: DashTextAlign.center,
        kern: 0.0,
        horizontal: false
    )

    canvas.drawText(
        text: "KM/H",
        x: cx, y: cy + 68.0,
        size: 14.5, weight: DashFontWeight.heavy,
        color: mixColor(pal.iceLabel, pal.starWhite, 0.38),
        align: DashTextAlign.center, monoDigits: false,
        glowColor: withAlpha(accent, 0.38), skew: 0.0, kern: 3.6
    )
}

private func drawWarpThrusterBar(
    canvas: NinebotThemeCanvas,
    fx: WarpTunnelFXState,
    s: NinebotThemeTelemetry,
    reading: PowerReading,
    pal: WarpPalette,
    redPulse: Double
) {
    // Straight upright segmented plasma cell bar centered at cx=424, safely below y=268 keepout.
    // All regen & output cells fill full inner height uniformly (like precision battery cells).
    let accent = warpAmbientAccent(fx: fx, pal: pal)
    let outerRect = DashRect(x: 122.0, y: 290.0, width: 604.0, height: 34.0)
    let innerRect = outerRect.insetBy(dx: 3.0, dy: 3.0)
    let cellY = outerRect.minY + 5.0
    let cellH = outerRect.height - 10.0
    let cellR = 2.6
    let leftX = outerRect.minX + 6.0
    let zeroX = 240.0
    let rightX = outerRect.maxX - 6.0

    // Outer straight sci-fi energy rail housing + recessed dark well
    let outerPath = DashPath()
    outerPath.addRoundedRect(outerRect, 7.0)
    canvas.fillPath(path: outerPath, color: rgba(5.0, 12.0, 26.0, 0.88))

    let innerPath = DashPath()
    innerPath.addRoundedRect(innerRect, 5.0)
    canvas.fillPath(path: innerPath, color: rgba(2.0, 6.0, 15.0, 0.72))

    canvas.strokePath(
        path: outerPath,
        color: withAlpha(accent, 0.48),
        lineWidth: 1.8, cap: DashLineCap.butt, join: DashLineJoin.miter, dash: nil
    )

    // Left bay: Regen / Braking cells (6 upright full-height cells filling right-to-left from zeroX)
    let regCells = 6
    let regGap = 3.2
    let regRightEdge = zeroX - 8.0
    let regSpan = regRightEdge - leftX
    let regCellW = (regSpan - regGap * toDouble(regCells - 1)) / toDouble(regCells)
    let regExact = fx.powerRegFill * toDouble(regCells)

    for i in 0..<regCells {
        let xR = regRightEdge - toDouble(i) * (regCellW + regGap)
        let xL = xR - regCellW
        let rect = DashRect(x: xL, y: cellY, width: regCellW, height: cellH)
        let cell = DashPath()
        cell.addRoundedRect(rect, cellR)

        let fill = dClamp(regExact - toDouble(i), 0.0, 1.0)
        if fill > 0.02 {
            let col = mixColor(pal.emerald, pal.starWhite, 0.16 * fill)
            canvas.save()
            canvas.setShadow(blur: 8.0 * fill, color: withAlpha(pal.emerald, 0.72))
            canvas.fillPath(path: cell, color: withAlpha(col, 0.30 + 0.70 * fill))
            canvas.restore()

            // Crisp top specular capsule highlight
            let hiRect = DashRect(x: xL + 1.5, y: cellY + 1.5, width: dMax(2.0, regCellW - 3.0), height: 3.2)
            let hiPath = DashPath()
            hiPath.addRoundedRect(hiRect, 1.4)
            canvas.fillPath(path: hiPath, color: rgba(255.0, 255.0, 255.0, 0.32 * fill))
        } else {
            canvas.fillPath(path: cell, color: withAlpha(pal.emerald, 0.13))
        }
    }

    // Right bay: Forward Plasma Thrust cells (28 upright full-height battery-style cells + continuous flare)
    let outX0 = zeroX + 8.0
    let outCells = 28
    let outGap = 3.0
    let outSpan = rightX - outX0
    let outCellW = (outSpan - outGap * toDouble(outCells - 1)) / toDouble(outCells)
    let outExact = fx.powerOutFill * toDouble(outCells)
    let holdIdx = fx.powerHoldFill > 0.02 ? iMin(outCells - 1, iMax(0, ceilInt(fx.powerHoldFill * toDouble(outCells)) - 1)) : -1

    for i in 0..<outCells {
        let t = toDouble(i + 1) / toDouble(outCells)
        let x = outX0 + toDouble(i) * (outCellW + outGap)
        let rect = DashRect(x: x, y: cellY, width: outCellW, height: cellH)
        let cell = DashPath()
        cell.addRoundedRect(rect, cellR)

        let fill = dClamp(outExact - toDouble(i), 0.0, 1.0)
        if fill > 0.02 {
            let base = warpHeatColor(t, pal: pal)
            let isHead = (outExact - toDouble(i)) <= 2.2
            let flashBoost = (reading.level == PowerLevel.max ? 0.20 * redPulse : 0.0)
            let col = lightenColor(base, (isHead ? 0.32 * fill : 0.08) + flashBoost)
            canvas.save()
            if isHead || t > 0.65 {
                canvas.setShadow(blur: 7.0 + 7.0 * fx.powerOutFill, color: withAlpha(base, 0.78 * fill))
            }
            canvas.fillPath(path: cell, color: withAlpha(col, 0.26 + 0.74 * fill))
            canvas.restore()

            // Crisp top specular capsule highlight for tactile depth
            let hiRect = DashRect(x: x + 1.5, y: cellY + 1.5, width: dMax(2.0, outCellW - 3.0), height: 3.2)
            let hiPath = DashPath()
            hiPath.addRoundedRect(hiRect, 1.4)
            canvas.fillPath(path: hiPath, color: rgba(255.0, 255.0, 255.0, 0.34 * fill))
        } else if i == holdIdx {
            canvas.save()
            canvas.setShadow(blur: 6.0, color: rgba(255.0, 255.0, 255.0, 0.75))
            canvas.fillPath(path: cell, color: rgba(255.0, 255.0, 255.0, 0.92))
            canvas.restore()
        } else {
            let dimCol = t > 0.82 ? withAlpha(pal.crimson, 0.18) : rgba(255.0, 255.0, 255.0, 0.085)
            canvas.fillPath(path: cell, color: dimCol)
        }
    }

    // Continuous sliding plasma flare at exact float thrust tip (eliminates any cell-stepping feel)
    if fx.powerOutFill > 0.03 {
        let headX = outX0 + fx.powerOutFill * outSpan
        let headY = outerRect.midY
        let headCol = warpHeatColor(fx.powerOutFill, pal: pal)
        canvas.drawRadialGlow(
            cx: headX, cy: headY,
            radius: 16.0 + 16.0 * fx.powerOutFill,
            innerColor: withAlpha(lightenColor(headCol, 0.48), 0.74 + 0.24 * fx.powerOutFill),
            outerColor: withAlpha(headCol, 0.0)
        )
    }

    // Upright Luminous Zero Divider Notch
    canvas.drawLine(
        x1: zeroX, y1: outerRect.minY + 2.0,
        x2: zeroX, y2: outerRect.maxY - 2.0,
        color: rgba(246.0, 252.0, 255.0, 0.96),
        width: 3.0, cap: DashLineCap.round
    )

    // Left & Right scale end-labels vertically centered with the straight bar
    let isPowerMode = fx.powerMix >= 0.5
    let leftTag = isPowerMode ? "回收" : "制动"
    let rightTag = isPowerMode ? "\(roundInt(reading.outputScale)) W" : "0.65 G"
    let labelMidY = outerRect.midY

    canvas.drawPill(
        rect: DashRect(x: outerRect.minX - 50.0, y: labelMidY - 13.0, width: 42.0, height: 26.0),
        fill: rgba(2.0, 6.0, 16.0, 0.78),
        stroke: withAlpha(pal.emerald, 0.26),
        radius: 6.0
    )
    canvas.drawText(
        text: leftTag,
        x: outerRect.minX - 29.0, y: labelMidY,
        size: 13.5, weight: DashFontWeight.bold,
        color: fx.powerRegFill > 0.05 ? pal.emerald : rgba(112.0, 236.0, 194.0, 0.92),
        align: DashTextAlign.center
    )

    let rightTagCol = fx.redlineGlow > 0.2 ? rgba(255.0, 164.0, 184.0) : pal.starWhite
    canvas.drawPill(
        rect: DashRect(x: outerRect.maxX + 8.0, y: labelMidY - 13.0, width: 76.0, height: 26.0),
        fill: rgba(2.0, 6.0, 16.0, 0.78),
        stroke: withAlpha(fx.redlineGlow > 0.2 ? pal.crimson : pal.cyan, 0.30),
        radius: 6.0
    )
    canvas.drawText(
        text: rightTag,
        x: outerRect.maxX + 46.0, y: labelMidY,
        size: 13.5, weight: DashFontWeight.bold,
        color: rightTagCol,
        align: DashTextAlign.center, monoDigits: true
    )
}

private func drawWarpTelemetryDeck(
    canvas: NinebotThemeCanvas,
    fx: WarpTunnelFXState,
    s: NinebotThemeTelemetry,
    reading: PowerReading,
    bat: BatteryPresentation,
    pal: WarpPalette,
    redPulse: Double
) {
    let cx = 424.0
    let accent = warpAmbientAccent(fx: fx, pal: pal)
    let isPowerMode = fx.powerMix >= 0.5
    let modeAlpha = dClamp(dAbs(fx.powerMix - 0.5) * 2.0, 0.22, 1.0)

    // =========================================================================
    // CENTER: Hero Real-Time Power (full integer W) <-> Longitudinal G-Force
    // =========================================================================
    let text: String
    let heroUnitText: String
    let heroColor: DashColor
    let heroGlow: DashColor?
    let captionText: String

    if isPowerMode {
        let wVal = s.vehiclePowerWatts ?? 0.0
        let roundedW = roundInt(wVal)
        text = "\(roundedW)"
        heroUnitText = "W"
        if fx.powerRegFill > 0.04 {
            heroColor = pal.emerald
            heroGlow = withAlpha(pal.emerald, 0.58)
        } else if fx.powerOutFill > 0.08 {
            let hc = warpHeatColor(fx.powerOutFill, pal: pal)
            heroColor = mixColor(pal.starWhite, lightenColor(hc, 0.45), 0.32 + 0.36 * fx.powerOutFill)
            heroGlow = withAlpha(hc, 0.44 + 0.38 * fx.powerOutFill + 0.14 * fx.redlineGlow * redPulse)
        } else {
            heroColor = pal.starWhite
            heroGlow = withAlpha(pal.cyan, 0.30)
        }
        let peakW = roundInt(dMax(s.peakPowerWatts, dMax(0.0, wVal)))
        let pPrefix = fx.powerRegFill > 0.04 ? "动能回收" : "实时功率"
        captionText = peakW > 0 ? "\(pPrefix) · 峰值 \(peakW) W" : pPrefix
    } else {
        let g = s.longitudinalG
        text = dAbs(g) < 0.03 ? "0.00" : fmtSigned2(g)
        heroUnitText = "G"
        if g < -0.03 {
            heroColor = pal.emerald
            heroGlow = withAlpha(pal.emerald, 0.55)
        } else if g > 0.03 {
            let hc = warpHeatColor(fx.powerOutFill, pal: pal)
            heroColor = mixColor(pal.starWhite, lightenColor(hc, 0.45), 0.30 + 0.38 * fx.powerOutFill)
            heroGlow = withAlpha(hc, 0.48)
        } else {
            heroColor = pal.starWhite
            heroGlow = withAlpha(pal.cyan, 0.26)
        }
        let gPrefix = g < -0.03 ? "纵向制动" : "纵向加速"
        captionText = fx.peakAbsG > 0.03 ? "\(gPrefix) · 峰值 \(fmt2(fx.peakAbsG)) G" : gPrefix
    }

    // Dynamically center value + unit pair around cx = 424 based on digit count
    let valChars = text.count
    let estValW = toDouble(valChars) * 24.5
    let estUnitW = isPowerMode ? 20.0 : 16.0
    let pairGap = 8.0
    let splitX = cx + (estValW - estUnitW - pairGap) * 0.5
    let valY = 368.0

    canvas.drawText(
        text: text,
        x: splitX, y: valY,
        size: 40.0, weight: DashFontWeight.heavy,
        color: withAlpha(heroColor, modeAlpha),
        align: DashTextAlign.right, monoDigits: true,
        glowColor: heroGlow, skew: 0.06
    )
    canvas.drawText(
        text: heroUnitText,
        x: splitX + pairGap, y: valY + 6.0,
        size: 18.0, weight: DashFontWeight.heavy,
        color: withAlpha(fx.powerRegFill > 0.04 ? pal.emerald : accent, modeAlpha),
        align: DashTextAlign.left
    )

    canvas.drawText(
        text: captionText,
        x: cx, y: 406.0,
        size: 13.5, weight: DashFontWeight.bold,
        color: withAlpha(pal.iceLabel, 0.92 * modeAlpha),
        align: DashTextAlign.center, monoDigits: true
    )

    // Subtle glowing bottom cockpit trim line
    let trimY = 446.0
    canvas.drawLine(
        x1: cx - 88.0, y1: trimY, x2: cx + 88.0, y2: trimY,
        color: withAlpha(accent, 0.42), width: 2.0, cap: DashLineCap.round
    )
    canvas.drawText(
        text: "满刻度 \(roundInt(dMax(40.0, s.maxScaleKmh))) km/h",
        x: cx, y: 462.0,
        size: 12.5, weight: DashFontWeight.semibold,
        color: rgba(146.0, 186.0, 220.0, 0.80),
        align: DashTextAlign.center, monoDigits: true
    )

    // =========================================================================
    // LEFT WING (Exact mirror of Right Wing: x = 28..244, width = 216 px)
    // =========================================================================
    let leftWingL = 28.0
    let leftWingR = 244.0
    let rightWingL = 604.0
    let rightWingR = 820.0
    let labelY = 352.0
    let bigValY = 384.0
    let subRowY = 448.0

    // Accent bar on left wing (aligned with right battery bar at y = 422)
    canvas.drawLine(
        x1: leftWingL, y1: 422.0, x2: leftWingR, y2: 422.0,
        color: withAlpha(pal.cyan, 0.28), width: 2.2, cap: DashLineCap.round
    )

    // Col L1: Trip distance (left-aligned at 28)
    let tripStr = fmt1(s.tripDistanceKm)
    canvas.drawText(
        text: "本次里程",
        x: leftWingL, y: labelY,
        size: 13.0, weight: DashFontWeight.bold, color: pal.iceLabel,
        align: DashTextAlign.left
    )
    canvas.drawText(
        text: "\(tripStr) km",
        x: leftWingL, y: bigValY,
        size: 25.0, weight: DashFontWeight.heavy, color: pal.starWhite,
        align: DashTextAlign.left, monoDigits: true
    )

    // Col L2: Max speed (right-aligned at 244, exact mirror of Right Col 2!)
    canvas.drawText(
        text: "本次极速",
        x: leftWingR, y: labelY,
        size: 13.0, weight: DashFontWeight.bold, color: pal.iceLabel,
        align: DashTextAlign.right
    )
    canvas.drawText(
        text: fmt1(s.maxSpeedKmh),
        x: leftWingR, y: bigValY,
        size: 25.0, weight: DashFontWeight.heavy,
        color: s.maxSpeedKmh >= dMax(40.0, s.maxScaleKmh) * 0.85 ? pal.amber : pal.cyan,
        align: DashTextAlign.right, monoDigits: true
    )

    // Left bottom sub-row: Average speed
    canvas.drawText(
        text: "本次均速",
        x: leftWingL, y: subRowY,
        size: 13.0, weight: DashFontWeight.bold, color: pal.iceLabel,
        align: DashTextAlign.left
    )
    canvas.drawText(
        text: "\(fmt1(s.avgSpeedKmh)) km/h",
        x: leftWingR, y: subRowY,
        size: 15.0, weight: DashFontWeight.heavy, color: pal.starWhite,
        align: DashTextAlign.right, monoDigits: true
    )

    // =========================================================================
    // RIGHT WING (Exact mirror of Left Wing: x = 604..820, width = 216 px)
    // =========================================================================
    let batLabel: String
    let batValStr: String
    let batColor: DashColor
    let hasBatteryBar: Bool

    if bat.hasData {
        batLabel = bat.tag
        if let p = bat.percent {
            batValStr = bat.percentText
            if p <= 20 {
                batColor = pal.crimson
            } else if p <= 45 {
                batColor = pal.amber
            } else {
                batColor = pal.emerald
            }
            hasBatteryBar = true
        } else {
            if let vt = bat.voltageText {
                batValStr = vt
                batColor = pal.cyan
                hasBatteryBar = true
            } else {
                batValStr = "--"
                batColor = pal.iceLabel
                hasBatteryBar = false
            }
        }
    } else if s.batteryLevel >= 0.0 {
        let phonePct = roundInt(dClamp(s.batteryLevel, 0.0, 1.0) * 100.0)
        batLabel = "手机电量"
        batValStr = "\(phonePct)%"
        batColor = phonePct <= 20 ? pal.crimson : pal.cyan
        hasBatteryBar = true
    } else {
        batLabel = "满刻度"
        batValStr = "\(roundInt(dMax(40.0, s.maxScaleKmh)))"
        batColor = pal.cyan
        hasBatteryBar = false
    }

    // Col R1: Battery / Phone Battery (left-aligned at 604)
    canvas.drawText(
        text: batLabel,
        x: rightWingL, y: labelY,
        size: 13.0, weight: DashFontWeight.bold, color: pal.iceLabel,
        align: DashTextAlign.left
    )
    let pctText = batValStr
    let batSize = pctText.count >= 5 ? 21.5 : 25.0
    canvas.drawText(
        text: pctText,
        x: rightWingL, y: bigValY,
        size: batSize, weight: DashFontWeight.heavy, color: batColor,
        align: DashTextAlign.left, monoDigits: true,
        glowColor: withAlpha(batColor, 0.35)
    )

    // Col R2: Range -> Voltage -> Heading/Compass clean fallback (zero duplicate, zero `--`!)
    let r2Label: String
    let r2Val: String
    let r2Color: DashColor
    var rightSubLabel = ""
    var rightSubVal = ""
    var rightSubCol = pal.cyan

    if let rng = s.vehicleRangeKm {
        r2Label = "剩余续航"
        r2Val = "\(fmt1(rng)) km"
        r2Color = pal.starWhite
        if let vt = bat.voltageText {
            rightSubLabel = "电池电压"
            rightSubVal = vt
            rightSubCol = pal.cyan
        } else {
            rightSubLabel = "航向方位"
            rightSubVal = "\(s.compassLabel) \(fmtDeg3(s.headingDegrees))°"
            rightSubCol = pal.iceLabel
        }
    } else {
        if let vt = bat.voltageText {
            r2Label = "电池电压"
            r2Val = vt
            r2Color = pal.cyan
            if let nom = s.batteryNominalVoltage {
                rightSubLabel = bat.isEstimated ? "电压估算" : "标称电压"
                rightSubVal = "\(nom)V 平台"
                rightSubCol = pal.cyan
            } else {
                rightSubLabel = "航向方位"
                rightSubVal = "\(s.compassLabel) \(fmtDeg3(s.headingDegrees))°"
                rightSubCol = pal.iceLabel
            }
        } else {
            r2Label = "航向"
            r2Val = "\(s.compassLabel) \(fmtDeg3(s.headingDegrees))°"
            r2Color = pal.starWhite
            if s.batterySourceKind == NinebotThemeBatterySource.xiaohaBLE {
                rightSubLabel = "电量来源"
                rightSubVal = "小哈锂电"
                rightSubCol = pal.emerald
            } else if s.batterySourceKind == NinebotThemeBatterySource.smartBMS {
                rightSubLabel = "电量来源"
                rightSubVal = "蓝牙 BMS"
                rightSubCol = pal.emerald
            } else {
                rightSubLabel = "定位状态"
                rightSubVal = s.hasGPSFix ? ("GPS " + (s.gpsAccuracyMeters > 0.0 ? "±\(fmt0(s.gpsAccuracyMeters))m" : "实时")) : "定位中"
                rightSubCol = pal.iceLabel
            }
        }
    }

    canvas.drawText(
        text: r2Label,
        x: rightWingR, y: labelY,
        size: 13.0, weight: DashFontWeight.bold, color: pal.iceLabel,
        align: DashTextAlign.right
    )
    canvas.drawText(
        text: r2Val,
        x: rightWingR, y: bigValY,
        size: 24.0, weight: DashFontWeight.heavy, color: r2Color,
        align: DashTextAlign.right, monoDigits: true
    )

    // Sleek animated plasma battery progress bar spanning Right Wing (x = 604..820, width = 216)
    let barRect = DashRect(x: rightWingL, y: 419.0, width: rightWingR - rightWingL, height: 6.0)
    canvas.drawPill(
        rect: barRect,
        fill: rgba(255.0, 255.0, 255.0, 0.10),
        stroke: rgba(255.0, 255.0, 255.0, 0.14),
        radius: 3.0
    )
    if hasBatteryBar && fx.batFill > 0.01 {
        let fw = dMax(6.0, barRect.width * fx.batFill)
        let fillRect = DashRect(x: barRect.minX, y: barRect.minY, width: fw, height: barRect.height)
        canvas.save()
        canvas.setShadow(blur: 8.0, color: withAlpha(batColor, 0.72))
        canvas.drawPill(rect: fillRect, fill: batColor, stroke: batColor, radius: 3.0)
        canvas.restore()
    }

    // Right bottom sub-row (always populated with non-redundant context!)
    canvas.drawText(
        text: rightSubLabel,
        x: rightWingL, y: subRowY,
        size: 13.0, weight: DashFontWeight.bold, color: pal.iceLabel,
        align: DashTextAlign.left
    )
    canvas.drawText(
        text: rightSubVal,
        x: rightWingR, y: subRowY,
        size: 15.0, weight: DashFontWeight.heavy, color: rightSubCol,
        align: DashTextAlign.right, monoDigits: true
    )
}
