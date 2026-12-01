// Adapted from zyfzsi/NinebotDash v1.5.2, commit 6f69fda.
// Original source: https://github.com/zyfzsi/NinebotDash
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

// MARK: - Virtual Cockpit Theme (Performance Edition — Cross-Platform Theme Source)
// Auto-synced to Android Kotlin via `Tools/sync_themes.py`.
//
// Visual Craftsmanship:
//   - Deep pitch-black virtual cockpit with 3D multi-layer machined brushed-chrome bezels,
//     12-o'clock specular metallic crown sheen, recessed glass dial wells, high-density precision
//     chronograph ticks, clipped radial-gradient ruby redline illumination, metallic gradient digits,
//     and perimeter-mounted luminous crimson racing needle.
//   - Slanted NoneBot red sport badge, zero car/audio/door/oil icons.
//   - Enlarged Upper-Left Machined Power Dial (192 px diameter, full integer Watts, auto-fallback
//     to longitudinal G-force when power telemetry is unavailable).
//   - Symmetrical Lower-Left & Lower-Right 3-row text stacks aligned pixel-for-pixel across y=280..416.
//   - Clean brushed-chrome bottom bar with live source, mandatory current time (HH:mm), altitude/scale.
//   - Strictly 0 pixels drawn into Ninebot native keep-out zones (top y=0..48, right 616..844 x 48..268).

final class VirtualCockpitFXState {
    var lastStamp: Double = -1.0
    var lastInput: NinebotThemeTelemetry?
    var powerMix: Double = 1.0
    var speedFrac: Double = 0.0
    var powerOutFill: Double = 0.0
    var powerRegFill: Double = 0.0
    var powerHoldFill: Double = 0.0
    var redlineGlow: Double = 0.0
    var batFill: Double = 0.0
    var peakAbsG: Double = 0.0
    var headingSmooth: Double = 0.0

    init() {}
}

func updateVirtualCockpitFX(
    fx: VirtualCockpitFXState,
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

    let scaleMax = dMax(40.0, s.maxScaleKmh)
    let targetSpeedFrac = dClamp(s.speedKmh / scaleMax, 0.0, 1.0)
    let targetRedline = dClamp((targetSpeedFrac - 0.78) / 0.22, 0.0, 1.0)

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

    let targetBat: Double
    if let pct = bat.percent {
        targetBat = dClamp(toDouble(pct) / 100.0, 0.0, 1.0)
    } else {
        if let volt = bat.voltageVolts {
            let nom = toDouble(s.batteryNominalVoltage ?? 72)
            let lo = nom * 0.88
            let hi = nom * 1.14
            targetBat = dClamp((volt - lo) / dMax(1.0, hi - lo), 0.0, 1.0)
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
        fx.redlineGlow = targetRedline
        fx.batFill = targetBat
        fx.headingSmooth = headingNorm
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

        let redTau = targetRedline >= fx.redlineGlow ? 0.09 : 0.22
        let aRed = 1.0 - dExp(-dt / redTau)
        fx.redlineGlow += (targetRedline - fx.redlineGlow) * aRed

        let aBat = 1.0 - dExp(-dt / 0.28)
        fx.batFill += (targetBat - fx.batFill) * aBat

        var dHead = headingNorm - fx.headingSmooth
        if dHead > 180.0 {
            dHead -= 360.0
        }
        if dHead < -180.0 {
            dHead += 360.0
        }
        let aHead = 1.0 - dExp(-dt / 0.16)
        fx.headingSmooth = dRem(dRem(fx.headingSmooth + dHead * aHead, 360.0) + 360.0, 360.0)
    }

    fx.lastStamp = now
}

private func drawCockpitBackground(
    canvas: NinebotThemeCanvas,
    fx: VirtualCockpitFXState,
    pulse: Double
) {
    // Pure pitch-black base so Ninebot keepout zones melt seamlessly with zero visible seams
    canvas.fillRect(
        rect: DashRect(x: 0.0, y: 0.0, width: DASH_WIDTH, height: DASH_HEIGHT),
        color: rgba(0.0, 0.0, 0.0)
    )

    canvas.save()
    canvas.clipOutNinebotKeepouts()

    // Subtle cool metallic cockpit atmosphere centered strictly behind the giant main dial
    canvas.drawRadialGradient(
        cx: 420.0, cy: 238.0, radius: 196.0,
        colors: [
            rgba(52.0, 64.0, 84.0, 0.28),
            rgba(22.0, 28.0, 38.0, 0.14),
            rgba(0.0, 0.0, 0.0, 0.0)
        ],
        locations: [0.0, 0.72, 1.0]
    )

    // Subtle localized halo behind the enlarged upper-left Power dial (warms ruby under high load)
    let pwrHot = dClamp((fx.powerOutFill - 0.66) / 0.34, 0.0, 1.0)
    let pwrHaloInner = mixColor(
        rgba(42.0, 52.0, 70.0, 0.28),
        rgba(236.0, 26.0, 44.0, 0.40 + 0.14 * pulse),
        pwrHot
    )
    canvas.drawRadialGradient(
        cx: 118.0, cy: 162.0, radius: 112.0,
        colors: [
            pwrHaloInner,
            rgba(18.0, 22.0, 30.0, 0.12),
            rgba(0.0, 0.0, 0.0, 0.0)
        ],
        locations: [0.0, 0.72, 1.0]
    )

    if fx.powerRegFill > 0.04 && fx.powerMix >= 0.5 {
        canvas.drawRadialGradient(
            cx: 118.0, cy: 162.0, radius: 108.0,
            colors: [
                rgba(48.0, 224.0, 184.0, 0.26 * fx.powerRegFill),
                rgba(48.0, 224.0, 184.0, 0.0)
            ],
            locations: [0.0, 1.0]
        )
    }

    // Fiery ruby ambient glow radiating gently off the right redline sector
    let baseRedAmbient = 0.14 + 0.26 * fx.redlineGlow + 0.12 * fx.redlineGlow * pulse
    canvas.drawRadialGradient(
        cx: 556.0, cy: 292.0, radius: 88.0,
        colors: [
            rgba(238.0, 22.0, 40.0, baseRedAmbient),
            rgba(238.0, 22.0, 40.0, 0.0)
        ],
        locations: [0.0, 1.0]
    )

    canvas.restore()
}

private func drawMachinedChromeBezel(
    canvas: NinebotThemeCanvas,
    cx: Double,
    cy: Double,
    radius: Double,
    outerWidth: Double,
    withTopBloom: Bool
) {
    // 1. Recessed outer dark anodized housing bevel
    canvas.drawArc(
        cx: cx, cy: cy, radius: radius + outerWidth * 0.65,
        startDeg: 0.0, endDeg: 360.0,
        color: rgba(24.0, 28.0, 36.0, 0.85),
        lineWidth: outerWidth * 0.7, cap: DashLineCap.butt
    )

    // 2. Main brushed gunmetal-to-chrome sculpted ring (48 smooth metallic segments)
    let segs = 48
    let step = 360.0 / toDouble(segs)
    for i in 0..<segs {
        let a0 = toDouble(i) * step
        let a1 = a0 + step + 0.45
        let midRad = (a0 + step * 0.5) * DASH_PI / 180.0
        let topF = dMax(0.0, -dSin(midRad))
        let botF = dMax(0.0, dSin(midRad))
        // Authentic machined bezel lighting: intense top specular crown, cool brushed gunmetal flanks, secondary lower catch-light
        let sheen = dClamp(0.16 + 0.84 * (topF * topF * 0.55 + topF * 0.45) + 0.34 * botF * botF, 0.0, 1.0)
        let col = mixColor(
            rgba(46.0, 52.0, 64.0, 0.96),
            rgba(238.0, 244.0, 255.0, 0.99),
            sheen
        )
        canvas.drawArc(
            cx: cx, cy: cy, radius: radius,
            startDeg: a0, endDeg: a1,
            color: col, lineWidth: outerWidth, cap: DashLineCap.butt
        )
    }

    // 3. Razor-sharp gleaming specular chrome crown highlight along top arch (215..325 deg)
    let crownSegs = 22
    let cStart = 215.0
    let cSpan = 110.0
    let cStep = cSpan / toDouble(crownSegs)
    for i in 0..<crownSegs {
        let a0 = cStart + toDouble(i) * cStep
        let a1 = a0 + cStep + 0.4
        let u = (toDouble(i) + 0.5) / toDouble(crownSegs)
        let bell = dSin(u * DASH_PI)
        let bright = bell * bell
        canvas.drawArc(
            cx: cx, cy: cy, radius: radius + 0.4,
            startDeg: a0, endDeg: a1,
            color: rgba(255.0, 255.0, 255.0, 0.88 * bright),
            lineWidth: dMax(1.6, outerWidth * 0.44), cap: DashLineCap.butt
        )
    }

    // 4. Recessed dark inner channel trough + fine machined inner silver lip
    canvas.drawArc(
        cx: cx, cy: cy, radius: radius - outerWidth * 0.58,
        startDeg: 0.0, endDeg: 360.0,
        color: rgba(6.0, 8.0, 12.0, 0.96),
        lineWidth: 2.2, cap: DashLineCap.butt
    )
    canvas.drawArc(
        cx: cx, cy: cy, radius: radius - outerWidth * 0.58 - 1.7,
        startDeg: 0.0, endDeg: 360.0,
        color: rgba(152.0, 164.0, 186.0, 0.36),
        lineWidth: 1.5, cap: DashLineCap.butt
    )

    // 5. Signature 12-o'clock soft specular chrome light bloom
    if withTopBloom {
        canvas.drawRadialGradient(
            cx: cx, cy: cy - radius, radius: outerWidth * 4.4,
            colors: [
                rgba(245.0, 250.0, 255.0, 0.42),
                rgba(205.0, 220.0, 245.0, 0.14),
                rgba(205.0, 220.0, 245.0, 0.0)
            ],
            locations: [0.0, 0.45, 1.0]
        )
    }
}

private func buildAnnularWedgePath(
    cx: Double,
    cy: Double,
    innerR: Double,
    outerR: Double,
    startDeg: Double,
    endDeg: Double,
    steps: Int
) -> DashPath {
    let step = (endDeg - startDeg) / toDouble(steps)
    let p = DashPath()
    for i in 0...steps {
        let ang = (startDeg + toDouble(i) * step) * DASH_PI / 180.0
        let px = cx + dCos(ang) * outerR
        let py = cy + dSin(ang) * outerR
        if i == 0 {
            p.moveTo(px, py)
        } else {
            p.lineTo(px, py)
        }
    }
    var bi = steps
    while bi >= 0 {
        let ang = (startDeg + toDouble(bi) * step) * DASH_PI / 180.0
        let px = cx + dCos(ang) * innerR
        let py = cy + dSin(ang) * innerR
        p.lineTo(px, py)
        bi -= 1
    }
    p.close()
    return p
}

private func drawCockpitMainDial(
    canvas: NinebotThemeCanvas,
    fx: VirtualCockpitFXState,
    s: NinebotThemeTelemetry,
    reading: PowerReading,
    pulse: Double
) {
    let cx = 420.0
    let cy = 248.0
    let outerR = 183.0
    let trackOuterR = 175.5
    let trackInnerR = 104.5
    let hubR = 101.0

    let startDeg = 140.0
    let sweepDeg = 260.0
    let endDeg = startDeg + sweepDeg
    let redStartFrac = 0.80
    let redStartDeg = startDeg + sweepDeg * redStartFrac

    // Clip bottom cleanly at y = 428 so the giant dial sits recessed behind the bottom chrome bar
    canvas.save()
    canvas.clipOutNinebotKeepouts()
    canvas.clipRect(rect: DashRect(x: 222.0, y: 50.0, width: 392.0, height: 378.0))

    // 1. Deep satin-metallic recessed dial face (rich top-down glass illumination matching reference)
    canvas.fillCircle(cx: cx, cy: cy, radius: outerR, color: rgba(6.0, 8.0, 11.0))
    canvas.drawRadialGradient(
        cx: cx, cy: cy, radius: outerR,
        colors: [
            rgba(3.0, 4.0, 7.0, 1.0),
            rgba(12.0, 15.0, 21.0, 1.0),
            rgba(26.0, 32.0, 42.0, 1.0),
            rgba(13.0, 16.0, 22.0, 1.0)
        ],
        locations: [0.0, 0.56, 0.87, 1.0]
    )

    // Subtle top-arch ambient instrument sheen inside the dial glass (clipped strictly to dial interior)
    let dialClip = buildAnnularWedgePath(
        cx: cx, cy: cy, innerR: hubR, outerR: outerR - 4.0,
        startDeg: 0.0, endDeg: 360.0, steps: 48
    )
    canvas.save()
    canvas.clipPath(path: dialClip)
    canvas.drawRadialGradient(
        cx: cx, cy: cy - 118.0, radius: 148.0,
        colors: [
            rgba(125.0, 142.0, 170.0, 0.16),
            rgba(70.0, 82.0, 102.0, 0.06),
            rgba(0.0, 0.0, 0.0, 0.0)
        ],
        locations: [0.0, 0.55, 1.0]
    )
    canvas.restore()

    // Subtle machined concentric texture rings inside the scale track
    canvas.drawArc(
        cx: cx, cy: cy, radius: 158.0,
        startDeg: startDeg, endDeg: endDeg,
        color: rgba(255.0, 255.0, 255.0, 0.06), lineWidth: 1.5, cap: DashLineCap.butt
    )
    canvas.drawArc(
        cx: cx, cy: cy, radius: 118.0,
        startDeg: startDeg, endDeg: endDeg,
        color: rgba(255.0, 255.0, 255.0, 0.055), lineWidth: 1.5, cap: DashLineCap.butt
    )

    // 2. Silky Radial-Gradient Ruby Redline Sector (clipped smooth gradient, zero seams!)
    let redBoost = 0.22 * fx.redlineGlow + 0.14 * fx.redlineGlow * pulse
    let redWedge = buildAnnularWedgePath(
        cx: cx, cy: cy, innerR: hubR + 2.0, outerR: trackOuterR,
        startDeg: redStartDeg, endDeg: endDeg, steps: 26
    )
    canvas.save()
    canvas.clipPath(path: redWedge)
    canvas.drawRadialGradient(
        cx: cx, cy: cy, radius: trackOuterR + 1.0,
        colors: [
            rgba(60.0, 4.0, 10.0, 0.0),
            rgba(124.0, 8.0, 20.0, 0.42 + redBoost * 0.45),
            rgba(196.0, 14.0, 30.0, 0.74 + redBoost * 0.55),
            rgba(246.0, 24.0, 42.0, 0.94 + redBoost * 0.20)
        ],
        locations: [0.56, 0.68, 0.87, 1.0]
    )
    canvas.restore()

    // Fiery illuminated outer ruby LED band along redline rim
    canvas.save()
    canvas.setShadow(blur: 8.0 + 6.0 * fx.redlineGlow, color: rgba(255.0, 24.0, 44.0, 0.72))
    canvas.drawArc(
        cx: cx, cy: cy, radius: trackOuterR - 3.6,
        startDeg: redStartDeg, endDeg: endDeg,
        color: lightenColor(rgba(255.0, 26.0, 46.0, 0.98), redBoost * 0.45),
        lineWidth: 7.2, cap: DashLineCap.butt
    )
    canvas.restore()

    // Crisp redline start & end glowing divider edges
    let rsRad = redStartDeg * DASH_PI / 180.0
    canvas.drawLine(
        x1: cx + dCos(rsRad) * 120.0, y1: cy + dSin(rsRad) * 120.0,
        x2: cx + dCos(rsRad) * trackOuterR, y2: cy + dSin(rsRad) * trackOuterR,
        color: rgba(255.0, 72.0, 88.0, 0.55), width: 1.6, cap: DashLineCap.butt
    )

    // 3. Subtle luminous velocity trail behind the active needle along the outer track rim
    let fill = dClamp(fx.speedFrac, 0.0, 1.0)
    let needleDeg = startDeg + fill * sweepDeg
    if fill > 0.008 {
        let trailCol = fill >= redStartFrac
            ? rgba(255.0, 46.0, 64.0, 0.62)
            : rgba(226.0, 236.0, 255.0, 0.36)
        canvas.drawArc(
            cx: cx, cy: cy, radius: trackOuterR - 1.5,
            startDeg: startDeg, endDeg: needleDeg,
            color: trailCol, lineWidth: 3.4, cap: DashLineCap.butt
        )
    }

    // 4. High-Density Precision Chronograph Ticks (10 fine subdivisions per major step!) & Backlit Numerals
    let scaleVal = dMax(40.0, s.maxScaleKmh)
    let majorStep: Int
    if scaleVal >= 115.0 {
        majorStep = 20
    } else {
        majorStep = 10
    }
    let majorCount = iMax(4, roundInt(scaleVal / toDouble(majorStep)))
    let subDivs = majorCount >= 10 ? 5 : 10
    let totalTicks = majorCount * subDivs

    for tIdx in 0...totalTicks {
        let frac = toDouble(tIdx) / toDouble(totalTicks)
        let deg = startDeg + frac * sweepDeg
        let rad = deg * DASH_PI / 180.0
        let cosA = dCos(rad)
        let sinA = dSin(rad)
        let modSub = tIdx % subDivs
        let isMajor = (modSub == 0)
        let isHalf = (subDivs == 10 && modSub == 5)
        let inRed = (frac >= redStartFrac - 0.001)

        if isMajor {
            let tickCol = inRed ? rgba(255.0, 246.0, 248.0) : rgba(248.0, 251.0, 255.0)
            canvas.drawLine(
                x1: cx + cosA * 158.0, y1: cy + sinA * 158.0,
                x2: cx + cosA * trackOuterR, y2: cy + sinA * trackOuterR,
                color: tickCol, width: 3.0, cap: DashLineCap.butt
            )

            // Commanding backlit bold italicized numerals matching R8 dial weight
            let numVal = (tIdx / subDivs) * majorStep
            let numR = 135.5
            let nx = cx + cosA * numR
            let ny = cy + sinA * numR
            let passed = (fill + 0.02 >= frac)
            let numCol: DashColor
            if inRed {
                numCol = rgba(255.0, 255.0, 255.0)
            } else {
                numCol = passed ? rgba(255.0, 255.0, 255.0) : rgba(226.0, 234.0, 246.0)
            }
            let numSize = majorCount >= 10 ? 20.5 : 24.5
            let numGlow = inRed
                ? rgba(255.0, 48.0, 68.0, 0.42)
                : (passed ? rgba(215.0, 232.0, 255.0, 0.30) : rgba(180.0, 200.0, 230.0, 0.14))
            canvas.drawText(
                text: "\(numVal)",
                x: nx, y: ny,
                size: numSize, weight: DashFontWeight.heavy,
                color: numCol, align: DashTextAlign.center,
                monoDigits: true, glowColor: numGlow, skew: 0.16
            )
        } else if isHalf {
            let tickCol = inRed ? rgba(255.0, 170.0, 178.0, 0.92) : rgba(218.0, 226.0, 242.0, 0.78)
            canvas.drawLine(
                x1: cx + cosA * 164.0, y1: cy + sinA * 164.0,
                x2: cx + cosA * trackOuterR, y2: cy + sinA * trackOuterR,
                color: tickCol, width: 2.0, cap: DashLineCap.butt
            )
        } else {
            let tickCol = inRed
                ? rgba(255.0, 118.0, 130.0, 0.84)
                : rgba(182.0, 194.0, 214.0, 0.48)
            canvas.drawLine(
                x1: cx + cosA * 168.0, y1: cy + sinA * 168.0,
                x2: cx + cosA * trackOuterR, y2: cy + sinA * trackOuterR,
                color: tickCol, width: 1.5, cap: DashLineCap.butt
            )
        }
    }

    // Subtle `READY` status indicator at lower-left inner rim
    let isReady = (s.vehicleMainPowerOn != false)
    canvas.drawText(
        text: "READY",
        x: cx - 101.0, y: cy + 123.0,
        size: 12.0, weight: DashFontWeight.heavy,
        color: isReady ? rgba(232.0, 240.0, 252.0) : rgba(118.0, 126.0, 142.0),
        align: DashTextAlign.center, kern: 1.2
    )

    // 5. Sculpted 3D Machined Brushed-Chrome Outer Bezel with 12-o'clock Specular Bloom
    drawMachinedChromeBezel(canvas: canvas, cx: cx, cy: cy, radius: outerR, outerWidth: 5.4, withTopBloom: true)

    // 6. Iconic Perimeter-Mounted 3D Glowing Crimson Racing Needle (with metallic collar anchor)
    let nRad = needleDeg * DASH_PI / 180.0
    let cosN = dCos(nRad)
    let sinN = dSin(nRad)
    let perpX = -sinN
    let perpY = cosN

    let baseR = trackInnerR - 1.5
    let tipR = trackOuterR - 0.5
    let baseHalfW = 3.6
    let tipHalfW = 1.4

    let needlePath = DashPath()
    needlePath.moveTo(cx + cosN * baseR + perpX * baseHalfW, cy + sinN * baseR + perpY * baseHalfW)
    needlePath.lineTo(cx + cosN * tipR + perpX * tipHalfW, cy + sinN * tipR + perpY * tipHalfW)
    needlePath.lineTo(cx + cosN * tipR - perpX * tipHalfW, cy + sinN * tipR - perpY * tipHalfW)
    needlePath.lineTo(cx + cosN * baseR - perpX * baseHalfW, cy + sinN * baseR - perpY * baseHalfW)
    needlePath.close()

    canvas.save()
    canvas.setShadow(blur: 14.0 + 4.0 * fx.redlineGlow, color: rgba(255.0, 20.0, 40.0, 0.96))
    canvas.fillPath(path: needlePath, color: rgba(255.0, 26.0, 44.0))
    canvas.restore()

    // Searing luminous white-pink core spine down the needle center
    canvas.drawLine(
        x1: cx + cosN * (baseR + 3.5), y1: cy + sinN * (baseR + 3.5),
        x2: cx + cosN * (tipR - 2.5), y2: cy + sinN * (tipR - 2.5),
        color: rgba(255.0, 224.0, 226.0, 0.94),
        width: 1.7, cap: DashLineCap.butt
    )

    // 7. Recessed Inner Central Hub with Sculpted Double Chrome Collar & Dark Glass Well
    canvas.fillCircle(cx: cx, cy: cy, radius: hubR, color: rgba(4.0, 5.0, 8.0))
    canvas.drawRadialGradient(
        cx: cx, cy: cy, radius: hubR,
        colors: [
            rgba(18.0, 23.0, 32.0, 0.65),
            rgba(8.0, 10.0, 15.0, 0.94),
            rgba(3.0, 4.0, 7.0, 1.0)
        ],
        locations: [0.0, 0.66, 1.0]
    )
    drawMachinedChromeBezel(canvas: canvas, cx: cx, cy: cy, radius: hubR + 2.2, outerWidth: 3.0, withTopBloom: false)

    // 8. NoneBot Sport Slanted Red Badge at Top of Hub (machined metallic red parallelogram + NoneBot)
    let badgeY = cy - 64.0
    let slash = DashPath()
    slash.moveTo(cx - 52.0, badgeY - 8.0)
    slash.lineTo(cx - 39.0, badgeY - 8.0)
    slash.lineTo(cx - 45.0, badgeY + 8.0)
    slash.lineTo(cx - 58.0, badgeY + 8.0)
    slash.close()
    canvas.save()
    canvas.setShadow(blur: 7.0, color: rgba(255.0, 24.0, 44.0, 0.65))
    canvas.fillPath(path: slash, color: rgba(242.0, 24.0, 42.0))
    canvas.restore()

    // Crisp silver border slash accent
    canvas.drawLine(
        x1: cx - 36.0, y1: badgeY - 8.0,
        x2: cx - 42.0, y2: badgeY + 8.0,
        color: rgba(240.0, 245.0, 255.0, 0.90),
        width: 2.0, cap: DashLineCap.butt
    )
    canvas.drawText(
        text: "NoneBot",
        x: cx - 30.0, y: badgeY,
        size: 14.5, weight: DashFontWeight.heavy,
        color: rgba(248.0, 250.0, 255.0),
        align: DashTextAlign.left, monoDigits: false,
        glowColor: rgba(210.0, 228.0, 255.0, 0.20),
        skew: 0.16, kern: 1.5
    )

    canvas.drawText(
        text: "km/h",
        x: cx, y: cy - 41.0,
        size: 12.5, weight: DashFontWeight.bold,
        color: rgba(176.0, 186.0, 206.0),
        align: DashTextAlign.center, kern: 1.3
    )

    // 9. Metallic Chrome-Gradient Hero Digital Speed Inside the Hub (matching R8 backlit LCD depth)
    let speedInt = roundInt(dMax(0.0, s.speedKmh))
    let speedSize = speedInt >= 100 ? 88.0 : 102.0
    canvas.drawGradientText(
        text: "\(speedInt)",
        x: cx, y: cy + 8.0,
        size: speedSize,
        colors: [
            rgba(255.0, 255.0, 255.0),
            rgba(244.0, 248.0, 255.0),
            rgba(196.0, 208.0, 226.0)
        ],
        glowColor: rgba(210.0, 228.0, 255.0, 0.26),
        skew: 0.0,
        align: DashTextAlign.center
    )

    // 10. Dynamic Sport Mode Status at Bottom of Hub
    let modeText: String
    let modeColor: DashColor
    if fx.powerMix >= 0.5 {
        if reading.isRegen {
            modeText = "动能回收"
            modeColor = rgba(76.0, 242.0, 196.0)
        } else if reading.level == PowerLevel.max || fx.redlineGlow > 0.35 {
            modeText = "全速爆发"
            modeColor = rgba(255.0, 62.0, 78.0)
        } else if reading.level == PowerLevel.boost || reading.level == PowerLevel.sport {
            modeText = "运动模式"
            modeColor = rgba(255.0, 78.0, 92.0)
        } else if reading.level == PowerLevel.eco {
            modeText = "巡航模式"
            modeColor = rgba(216.0, 226.0, 242.0)
        } else {
            modeText = "待命就绪"
            modeColor = rgba(192.0, 202.0, 220.0)
        }
    } else {
        if s.longitudinalG < -0.15 {
            modeText = "减速制动"
            modeColor = rgba(255.0, 74.0, 90.0)
        } else if fx.redlineGlow > 0.35 || s.longitudinalG > 0.28 {
            modeText = "运动模式"
            modeColor = rgba(255.0, 72.0, 88.0)
        } else if s.speedKmh > 1.0 {
            modeText = "巡航模式"
            modeColor = rgba(216.0, 226.0, 242.0)
        } else {
            modeText = "待命就绪"
            modeColor = rgba(192.0, 202.0, 220.0)
        }
    }

    canvas.drawText(
        text: modeText,
        x: cx, y: cy + 61.0,
        size: 14.5, weight: DashFontWeight.heavy,
        color: modeColor,
        align: DashTextAlign.center,
        glowColor: withAlpha(modeColor, 0.34),
        kern: 1.4
    )
    canvas.fillLinearGradient(
        rect: DashRect(x: cx - 30.0, y: cy + 76.0, width: 60.0, height: 2.5),
        x1: cx - 30.0, y1: cy + 77.0, x2: cx + 30.0, y2: cy + 77.0,
        colors: [
            withAlpha(modeColor, 0.08),
            withAlpha(modeColor, 0.92),
            withAlpha(modeColor, 0.08)
        ],
        locations: [0.0, 0.5, 1.0]
    )

    canvas.restore()
}

private func drawCockpitUpperLeftPowerDial(
    canvas: NinebotThemeCanvas,
    fx: VirtualCockpitFXState,
    s: NinebotThemeTelemetry,
    reading: PowerReading,
    pulse: Double
) {
    // Enlarged Upper-Left Machined Power Dial (cx = 118, cy = 162, outerR = 96 -> 192 px diameter)
    // Shares the exact 3D sculpted chrome bezel, recessed glass well & precision tick craft of the main dial.
    let cx = 118.0
    let cy = 162.0
    let outerR = 95.0
    let tickOuterR = 88.5
    let arcR = 77.5
    let arcW = 10.2

    canvas.save()
    canvas.clipOutNinebotKeepouts()

    // 1. Deep satin-metallic recessed glass dial face
    canvas.fillCircle(cx: cx, cy: cy, radius: outerR, color: rgba(5.0, 7.0, 10.0))
    canvas.drawRadialGradient(
        cx: cx, cy: cy, radius: outerR,
        colors: [
            rgba(3.0, 4.0, 7.0, 1.0),
            rgba(11.0, 14.0, 20.0, 1.0),
            rgba(25.0, 31.0, 42.0, 1.0),
            rgba(12.0, 15.0, 22.0, 1.0)
        ],
        locations: [0.0, 0.56, 0.87, 1.0]
    )

    // 2. High-density precision ticks around the entire power dial (40 crisp micro-ticks)
    let zeroDeg = 162.0
    let outSweep = 238.0
    let regSweep = 40.0
    let totalSweep = outSweep + regSweep
    let tickCount = 40
    for i in 0...tickCount {
        let deg = (zeroDeg - regSweep) + toDouble(i) * (totalSweep / toDouble(tickCount))
        let rad = deg * DASH_PI / 180.0
        let isMajor = (i % 8 == 0)
        let inRed = deg >= (zeroDeg + outSweep * 0.76)
        let inReg = deg < zeroDeg - 1.0
        let tickCol: DashColor
        if inRed {
            tickCol = rgba(255.0, 54.0, 72.0, isMajor ? 0.96 : 0.65)
        } else if inReg {
            tickCol = fx.powerMix >= 0.5
                ? rgba(68.0, 238.0, 192.0, isMajor ? 0.86 : 0.45)
                : rgba(252.0, 68.0, 88.0, isMajor ? 0.86 : 0.45)
        } else {
            tickCol = rgba(212.0, 222.0, 240.0, isMajor ? 0.86 : 0.38)
        }
        let innerLen = isMajor ? 7.5 : 4.2
        canvas.drawLine(
            x1: cx + dCos(rad) * (tickOuterR - innerLen),
            y1: cy + dSin(rad) * (tickOuterR - innerLen),
            x2: cx + dCos(rad) * tickOuterR,
            y2: cy + dSin(rad) * tickOuterR,
            color: tickCol, width: isMajor ? 2.2 : 1.5, cap: DashLineCap.butt
        )
    }

    // 3. Recessed track bed + radial-gradient redline zone on final 24% of output track
    canvas.drawArc(
        cx: cx, cy: cy, radius: arcR,
        startDeg: zeroDeg, endDeg: zeroDeg + outSweep,
        color: rgba(255.0, 255.0, 255.0, 0.08),
        lineWidth: arcW, cap: DashLineCap.butt
    )
    let pwrRedStart = zeroDeg + outSweep * 0.76
    let pwrRedWedge = buildAnnularWedgePath(
        cx: cx, cy: cy, innerR: 65.0, outerR: arcR + arcW * 0.5,
        startDeg: pwrRedStart, endDeg: zeroDeg + outSweep, steps: 14
    )
    canvas.save()
    canvas.clipPath(path: pwrRedWedge)
    canvas.drawRadialGradient(
        cx: cx, cy: cy, radius: arcR + arcW * 0.5 + 1.0,
        colors: [
            rgba(90.0, 6.0, 14.0, 0.0),
            rgba(196.0, 16.0, 32.0, 0.45 + 0.25 * fx.powerOutFill),
            rgba(250.0, 28.0, 48.0, 0.72 + 0.22 * fx.powerOutFill)
        ],
        locations: [0.68, 0.88, 1.0]
    )
    canvas.restore()

    let regTrackCol = fx.powerMix >= 0.5
        ? rgba(64.0, 232.0, 188.0, 0.16)
        : rgba(246.0, 62.0, 82.0, 0.16)
    canvas.drawArc(
        cx: cx, cy: cy, radius: arcR,
        startDeg: zeroDeg - regSweep, endDeg: zeroDeg - 2.0,
        color: regTrackCol,
        lineWidth: arcW * 0.76, cap: DashLineCap.butt
    )

    // 4. Active output power / acceleration arc (metallic gleaming white -> coral -> glowing ruby)
    let outFill = dClamp(fx.powerOutFill, 0.0, 1.0)
    if outFill > 0.008 {
        let span = outFill * outSweep
        let slices = iMax(8, iMin(64, ceilInt(span / 3.5)))
        let step = span / toDouble(slices)
        for i in 0..<slices {
            let a0 = zeroDeg + toDouble(i) * step
            let a1 = a0 + step + (i == slices - 1 ? 0.0 : 0.35)
            let mid = (toDouble(i) + 0.5) / toDouble(slices) * outFill
            let col: DashColor
            if mid < 0.60 {
                col = mixColor(rgba(222.0, 232.0, 248.0), rgba(255.0, 255.0, 255.0), mid / 0.60)
            } else if mid < 0.80 {
                col = mixColor(rgba(255.0, 255.0, 255.0), rgba(255.0, 108.0, 118.0), (mid - 0.60) / 0.20)
            } else {
                col = mixColor(rgba(255.0, 108.0, 118.0), lightenColor(rgba(250.0, 24.0, 44.0), 0.18 * pulse), (mid - 0.80) / 0.20)
            }
            canvas.drawArc(
                cx: cx, cy: cy, radius: arcR,
                startDeg: a0, endDeg: a1,
                color: col, lineWidth: arcW, cap: DashLineCap.butt
            )
        }

        // Glowing crimson perimeter needle tip matching main dial needle craft
        let tipRad = (zeroDeg + span) * DASH_PI / 180.0
        canvas.save()
        canvas.setShadow(blur: 10.0, color: rgba(255.0, 26.0, 44.0, 0.90))
        canvas.drawLine(
            x1: cx + dCos(tipRad) * (arcR - 8.5), y1: cy + dSin(tipRad) * (arcR - 8.5),
            x2: cx + dCos(tipRad) * (arcR + 8.5), y2: cy + dSin(tipRad) * (arcR + 8.5),
            color: rgba(255.0, 32.0, 50.0), width: 3.6, cap: DashLineCap.butt
        )
        canvas.restore()
        canvas.drawLine(
            x1: cx + dCos(tipRad) * (arcR - 6.0), y1: cy + dSin(tipRad) * (arcR - 6.0),
            x2: cx + dCos(tipRad) * (arcR + 6.0), y2: cy + dSin(tipRad) * (arcR + 6.0),
            color: rgba(255.0, 224.0, 226.0, 0.92), width: 1.5, cap: DashLineCap.butt
        )
    }

    // Peak-hold tick marker on the power dial
    let holdFill = dClamp(fx.powerHoldFill, 0.0, 1.0)
    if holdFill > outFill + 0.03 && holdFill > 0.06 {
        let hDeg = zeroDeg + holdFill * outSweep
        canvas.drawArc(
            cx: cx, cy: cy, radius: arcR,
            startDeg: hDeg - 2.4, endDeg: hDeg + 1.4,
            color: holdFill >= 0.76 ? rgba(255.0, 74.0, 92.0) : rgba(255.0, 255.0, 255.0, 0.94),
            lineWidth: arcW + 2.4, cap: DashLineCap.butt
        )
    }

    // Active regen / braking tail
    let regFill = dClamp(fx.powerRegFill, 0.0, 1.0)
    if regFill > 0.008 {
        let regSpan = regFill * (regSweep - 2.5)
        let regCol = fx.powerMix >= 0.5 ? rgba(68.0, 240.0, 196.0) : rgba(255.0, 68.0, 88.0)
        canvas.save()
        canvas.setShadow(blur: 9.0, color: withAlpha(regCol, 0.65))
        canvas.drawArc(
            cx: cx, cy: cy, radius: arcR,
            startDeg: zeroDeg - 2.0 - regSpan, endDeg: zeroDeg - 2.0,
            color: regCol, lineWidth: arcW * 0.82, cap: DashLineCap.butt
        )
        canvas.restore()
    }

    // Zero notch at 162 deg
    let zRad = zeroDeg * DASH_PI / 180.0
    canvas.drawLine(
        x1: cx + dCos(zRad) * (arcR - 6.0), y1: cy + dSin(zRad) * (arcR - 6.0),
        x2: cx + dCos(zRad) * (arcR + 7.5), y2: cy + dSin(zRad) * (arcR + 7.5),
        color: rgba(255.0, 255.0, 255.0, 0.94), width: 2.6, cap: DashLineCap.butt
    )

    // Recessed inner metallic bezel ring framing the power digits
    canvas.fillCircle(cx: cx, cy: cy, radius: 64.5, color: rgba(4.0, 5.0, 8.0))
    canvas.drawRadialGradient(
        cx: cx, cy: cy, radius: 64.5,
        colors: [
            rgba(16.0, 21.0, 30.0, 0.60),
            rgba(7.0, 9.0, 14.0, 0.94),
            rgba(3.0, 4.0, 7.0, 1.0)
        ],
        locations: [0.0, 0.65, 1.0]
    )
    drawMachinedChromeBezel(canvas: canvas, cx: cx, cy: cy, radius: 65.5, outerWidth: 2.2, withTopBloom: false)

    // Outer 3D machined brushed-chrome bezel with top specular bloom
    drawMachinedChromeBezel(canvas: canvas, cx: cx, cy: cy, radius: outerR, outerWidth: 4.4, withTopBloom: true)

    // Center numeric readout (full integer Watts, NO decimals; metallic gradient digits!)
    let titleText: String
    let valueText: String
    let unitText: String
    let scaleHint: String
    let valColors: [DashColor]
    let valGlow: DashColor

    if fx.powerMix >= 0.5 {
        if let w = s.vehiclePowerWatts {
            valueText = "\(roundInt(w))"
        } else {
            valueText = "--"
        }
        unitText = "W"
        scaleHint = "\(roundInt(reading.outputScale)) W"
        if reading.isRegen {
            titleText = "动能回收"
            valColors = [rgba(162.0, 255.0, 232.0), rgba(68.0, 240.0, 196.0)]
            valGlow = rgba(68.0, 240.0, 196.0, 0.34)
        } else if outFill >= 0.76 {
            titleText = "实时功率"
            valColors = [rgba(255.0, 152.0, 164.0), rgba(255.0, 56.0, 74.0)]
            valGlow = rgba(255.0, 42.0, 62.0, 0.40)
        } else {
            titleText = "实时功率"
            valColors = [rgba(255.0, 255.0, 255.0), rgba(202.0, 214.0, 232.0)]
            valGlow = rgba(208.0, 226.0, 255.0, 0.24)
        }
    } else {
        let gDisp = dAbs(s.longitudinalG) < 0.025 ? 0.0 : s.longitudinalG
        valueText = fmtSigned2(gDisp)
        unitText = "G"
        scaleHint = "0.65 G"
        if gDisp < -0.04 {
            titleText = "纵向制动"
            valColors = [rgba(255.0, 156.0, 168.0), rgba(255.0, 62.0, 80.0)]
            valGlow = rgba(255.0, 48.0, 68.0, 0.36)
        } else if gDisp > 0.04 {
            titleText = "纵向加速"
            valColors = [rgba(255.0, 255.0, 255.0), rgba(202.0, 214.0, 232.0)]
            valGlow = rgba(208.0, 226.0, 255.0, 0.24)
        } else {
            titleText = "纵向 G 值"
            valColors = [rgba(232.0, 238.0, 248.0), rgba(176.0, 188.0, 208.0)]
            valGlow = rgba(190.0, 206.0, 232.0, 0.16)
        }
    }

    let valSize: Double
    if fx.powerMix >= 0.5 {
        let absW = dAbs(s.vehiclePowerWatts ?? 0.0)
        valSize = absW >= 10000.0 ? 30.0 : 37.0
    } else {
        valSize = 33.0
    }

    canvas.drawText(
        text: titleText,
        x: cx, y: cy - 38.0,
        size: 13.0, weight: DashFontWeight.bold,
        color: rgba(182.0, 192.0, 212.0),
        align: DashTextAlign.center
    )
    canvas.drawGradientText(
        text: valueText,
        x: cx, y: cy - 1.0,
        size: valSize,
        colors: valColors,
        glowColor: valGlow,
        skew: 0.0,
        align: DashTextAlign.center
    )
    canvas.drawText(
        text: unitText,
        x: cx, y: cy + 30.0,
        size: 14.5, weight: DashFontWeight.bold,
        color: rgba(192.0, 202.0, 220.0),
        align: DashTextAlign.center
    )
    canvas.drawText(
        text: scaleHint,
        x: cx, y: cy + 50.0,
        size: 11.5, weight: DashFontWeight.bold,
        color: rgba(142.0, 152.0, 174.0),
        align: DashTextAlign.center, monoDigits: true
    )

    canvas.restore()
}

private func drawChromeDivider(
    canvas: NinebotThemeCanvas,
    x1: Double,
    x2: Double,
    y: Double
) {
    canvas.fillLinearGradient(
        rect: DashRect(x: x1, y: y - 0.8, width: x2 - x1, height: 1.8),
        x1: x1, y1: y, x2: x2, y2: y,
        colors: [
            rgba(160.0, 174.0, 198.0, 0.08),
            rgba(198.0, 210.0, 232.0, 0.34),
            rgba(160.0, 174.0, 198.0, 0.08)
        ],
        locations: [0.0, 0.5, 1.0]
    )
}

private func drawCockpitLowerLeftStack(
    canvas: NinebotThemeCanvas,
    s: NinebotThemeTelemetry,
    bat: BatteryPresentation
) {
    let lx = 26.0
    let rx = 212.0
    let labelCol = rgba(164.0, 176.0, 198.0)
    let valueCol = rgba(246.0, 249.0, 255.0)

    // Row 1: Max Speed (left) & Avg Speed (right — exact edge-to-edge mirror of Lower-Right Row 1)
    canvas.drawText(
        text: "极速",
        x: lx, y: 288.0,
        size: 13.0, weight: DashFontWeight.bold,
        color: labelCol, align: DashTextAlign.left
    )
    canvas.drawText(
        text: fmt0(s.maxSpeedKmh),
        x: lx, y: 316.0,
        size: 28.0, weight: DashFontWeight.heavy,
        color: valueCol, align: DashTextAlign.left, monoDigits: true,
        glowColor: rgba(200.0, 220.0, 255.0, 0.14)
    )

    canvas.drawText(
        text: "均速",
        x: rx, y: 288.0,
        size: 13.0, weight: DashFontWeight.bold,
        color: labelCol, align: DashTextAlign.right
    )
    canvas.drawText(
        text: fmt0(s.avgSpeedKmh),
        x: rx, y: 316.0,
        size: 28.0, weight: DashFontWeight.heavy,
        color: valueCol, align: DashTextAlign.right, monoDigits: true,
        glowColor: rgba(200.0, 220.0, 255.0, 0.14)
    )

    drawChromeDivider(canvas: canvas, x1: lx, x2: rx, y: 338.0)

    // Row 2: Trip Distance
    canvas.drawText(
        text: "里程",
        x: lx, y: 360.0,
        size: 13.5, weight: DashFontWeight.bold,
        color: labelCol, align: DashTextAlign.left
    )
    canvas.drawText(
        text: "\(fmt1(s.tripDistanceKm)) km",
        x: rx, y: 359.0,
        size: 21.0, weight: DashFontWeight.heavy,
        color: valueCol, align: DashTextAlign.right, monoDigits: true
    )

    drawChromeDivider(canvas: canvas, x1: lx, x2: rx, y: 380.0)

    // Row 3: Heading (when battery is on right) or GPS accuracy (in pure GPS mode)
    if bat.hasData {
        let headingNorm = dRem(dRem(s.headingDegrees, 360.0) + 360.0, 360.0)
        canvas.drawText(
            text: "航向",
            x: lx, y: 402.0,
            size: 13.5, weight: DashFontWeight.bold,
            color: labelCol, align: DashTextAlign.left
        )
        canvas.drawText(
            text: "\(s.compassLabel) \(fmtDeg3(headingNorm))°",
            x: rx, y: 401.0,
            size: 20.0, weight: DashFontWeight.heavy,
            color: valueCol, align: DashTextAlign.right, monoDigits: true
        )
    } else {
        canvas.drawText(
            text: "定位",
            x: lx, y: 402.0,
            size: 13.5, weight: DashFontWeight.bold,
            color: labelCol, align: DashTextAlign.left
        )
        let gpsVal = s.hasGPSFix ? "±\(fmt0(dMax(1.0, s.gpsAccuracyMeters))) m" : "搜索中"
        canvas.drawText(
            text: gpsVal,
            x: rx, y: 401.0,
            size: 20.0, weight: DashFontWeight.heavy,
            color: s.hasGPSFix ? rgba(112.0, 242.0, 206.0) : rgba(248.0, 186.0, 74.0),
            align: DashTextAlign.right, monoDigits: true
        )
    }
}

private func drawCockpitLowerRightStack(
    canvas: NinebotThemeCanvas,
    fx: VirtualCockpitFXState,
    s: NinebotThemeTelemetry,
    bat: BatteryPresentation
) {
    // Symmetrical Lower-Right 3-row text block strictly below Ninebot right keep-out (y=268).
    // NEVER leaks phone battery (`s.batteryLevel`) when vehicle battery is absent.
    let lx = 636.0
    let rx = 822.0
    let labelCol = rgba(164.0, 176.0, 198.0)
    let valueCol = rgba(246.0, 249.0, 255.0)

    if bat.hasData {
        let lowBat: Bool
        if let p = bat.percent {
            lowBat = p <= 20
        } else {
            lowBat = false
        }

        let col1Label = bat.tag
        let col1Value = bat.percent != nil ? bat.percentText : (bat.voltageText ?? "--")
        let col1Color = lowBat ? rgba(255.0, 82.0, 98.0) : valueCol

        canvas.drawText(
            text: col1Label,
            x: lx, y: 288.0,
            size: 13.0, weight: DashFontWeight.bold,
            color: labelCol, align: DashTextAlign.left
        )
        canvas.drawText(
            text: col1Value,
            x: lx, y: 316.0,
            size: 28.0, weight: DashFontWeight.heavy,
            color: col1Color, align: DashTextAlign.left, monoDigits: true,
            glowColor: rgba(200.0, 220.0, 255.0, 0.14)
        )

        let col2Label: String
        let col2Val: String
        let col2Size: Double
        let col2Color: DashColor
        if let vt = bat.voltageText {
            if bat.percent != nil {
                col2Label = "电压"
                col2Val = vt
                col2Size = 23.0
                col2Color = rgba(218.0, 228.0, 244.0)
            } else {
                col2Label = "状态"
                col2Val = "在线"
                col2Size = 22.0
                col2Color = rgba(196.0, 206.0, 224.0)
            }
        } else {
            col2Label = "状态"
            if s.batterySourceKind == NinebotThemeBatterySource.smartBMS {
                col2Val = "BMS"
            } else if s.batterySourceKind == NinebotThemeBatterySource.xiaohaBLE {
                col2Val = "锂电"
            } else {
                col2Val = lowBat ? "偏低" : "充足"
            }
            col2Size = 22.0
            col2Color = lowBat ? rgba(255.0, 82.0, 98.0) : rgba(206.0, 216.0, 234.0)
        }

        canvas.drawText(
            text: col2Label,
            x: rx, y: 288.0,
            size: 13.0, weight: DashFontWeight.bold,
            color: labelCol, align: DashTextAlign.right
        )
        canvas.drawText(
            text: col2Val,
            x: rx, y: 316.0,
            size: col2Size, weight: DashFontWeight.heavy,
            color: col2Color, align: DashTextAlign.right, monoDigits: true
        )
    } else {
        let headingNorm = dRem(dRem(s.headingDegrees, 360.0) + 360.0, 360.0)
        canvas.drawText(
            text: "航向",
            x: lx, y: 288.0,
            size: 13.0, weight: DashFontWeight.bold,
            color: labelCol, align: DashTextAlign.left
        )
        canvas.drawText(
            text: s.compassLabel,
            x: lx, y: 316.0,
            size: 28.0, weight: DashFontWeight.heavy,
            color: valueCol, align: DashTextAlign.left,
            glowColor: rgba(200.0, 220.0, 255.0, 0.14)
        )
        canvas.drawText(
            text: "方位",
            x: rx, y: 288.0,
            size: 13.0, weight: DashFontWeight.bold,
            color: labelCol, align: DashTextAlign.right
        )
        canvas.drawText(
            text: "\(fmtDeg3(headingNorm))°",
            x: rx, y: 316.0,
            size: 26.0, weight: DashFontWeight.heavy,
            color: rgba(218.0, 228.0, 244.0), align: DashTextAlign.right, monoDigits: true
        )
    }

    drawChromeDivider(canvas: canvas, x1: lx, x2: rx, y: 338.0)

    // Row 2: Range (or Altitude when range is unavailable)
    if let rng = s.vehicleRangeKm {
        canvas.drawText(
            text: "续航",
            x: lx, y: 360.0,
            size: 13.5, weight: DashFontWeight.bold,
            color: rgba(242.0, 104.0, 118.0), align: DashTextAlign.left
        )
        canvas.drawText(
            text: "\(fmt1(rng)) km",
            x: rx, y: 359.0,
            size: 21.0, weight: DashFontWeight.heavy,
            color: rgba(255.0, 96.0, 112.0), align: DashTextAlign.right, monoDigits: true
        )
    } else {
        canvas.drawText(
            text: "海拔",
            x: lx, y: 360.0,
            size: 13.5, weight: DashFontWeight.bold,
            color: labelCol, align: DashTextAlign.left
        )
        canvas.drawText(
            text: "\(s.altitudeText) m",
            x: rx, y: 359.0,
            size: 21.0, weight: DashFontWeight.heavy,
            color: valueCol, align: DashTextAlign.right, monoDigits: true
        )
    }

    drawChromeDivider(canvas: canvas, x1: lx, x2: rx, y: 380.0)

    // Row 3: Peak Power (full integer Watts!) or Peak G-force
    let pkLabel: String
    let pkValue: String
    if fx.powerMix >= 0.5 {
        let bestW = dMax(s.peakPowerWatts, dMax(0.0, s.vehiclePowerWatts ?? 0.0))
        pkLabel = "峰值"
        pkValue = "\(roundInt(bestW)) W"
    } else {
        pkLabel = "峰值"
        pkValue = "\(fmt2(fx.peakAbsG)) G"
    }
    canvas.drawText(
        text: pkLabel,
        x: lx, y: 402.0,
        size: 13.5, weight: DashFontWeight.bold,
        color: labelCol, align: DashTextAlign.left
    )
    canvas.drawText(
        text: pkValue,
        x: rx, y: 401.0,
        size: 21.0, weight: DashFontWeight.heavy,
        color: rgba(255.0, 76.0, 92.0), align: DashTextAlign.right, monoDigits: true,
        glowColor: rgba(255.0, 42.0, 62.0, 0.24)
    )
}

private func drawCockpitBottomBar(
    canvas: NinebotThemeCanvas,
    s: NinebotThemeTelemetry
) {
    // 1. Deep dark glass footer bed with subtle top metallic reflection (matching R8 footer)
    canvas.fillLinearGradient(
        rect: DashRect(x: 0.0, y: 428.0, width: DASH_WIDTH, height: 52.0),
        x1: 0.0, y1: 428.0, x2: 0.0, y2: 480.0,
        colors: [
            rgba(22.0, 26.0, 35.0),
            rgba(10.0, 12.0, 17.0),
            rgba(3.0, 4.0, 6.0)
        ],
        locations: [0.0, 0.22, 1.0]
    )

    // 2. Sculpted 3D brushed-chrome horizontal separator rail at y = 428
    canvas.fillLinearGradient(
        rect: DashRect(x: 8.0, y: 426.5, width: 832.0, height: 2.6),
        x1: 8.0, y1: 428.0, x2: 840.0, y2: 428.0,
        colors: [
            rgba(86.0, 96.0, 114.0, 0.16),
            rgba(196.0, 208.0, 228.0, 0.72),
            rgba(250.0, 252.0, 255.0, 0.96),
            rgba(196.0, 208.0, 228.0, 0.72),
            rgba(86.0, 96.0, 114.0, 0.16)
        ],
        locations: [0.0, 0.24, 0.50, 0.76, 1.0]
    )
    // Twin gleaming chrome accent bars on the rail flanks (echoing R8 rail highlights)
    canvas.fillRect(
        rect: DashRect(x: 26.0, y: 426.0, width: 46.0, height: 3.0),
        color: rgba(232.0, 240.0, 252.0, 0.78)
    )
    canvas.fillRect(
        rect: DashRect(x: 776.0, y: 426.0, width: 46.0, height: 3.0),
        color: rgba(232.0, 240.0, 252.0, 0.78)
    )

    let barY = 454.0

    // 3. Left: Plain human-readable live telemetry source
    let srcColor: DashColor
    let srcText: String
    if s.telemetrySource == NinebotThemeSpeedSource.externalController && s.bleConnected {
        srcColor = rgba(255.0, 48.0, 66.0)
        srcText = "外控直连"
    } else if s.telemetrySource == NinebotThemeSpeedSource.vehicleBLE && s.bleConnected {
        srcColor = rgba(255.0, 48.0, 66.0)
        srcText = "蓝牙直连"
    } else if s.isSimulated {
        srcColor = rgba(255.0, 82.0, 98.0)
        srcText = "模拟骑行"
    } else if s.hasGPSFix {
        srcColor = rgba(72.0, 234.0, 188.0)
        srcText = "GPS 定位"
    } else {
        srcColor = rgba(248.0, 180.0, 64.0)
        srcText = "定位中"
    }
    canvas.fillCircle(cx: 30.0, cy: barY, radius: 4.2, color: srcColor)
    canvas.drawText(
        text: srcText,
        x: 42.0, y: barY,
        size: 14.0, weight: DashFontWeight.bold,
        color: rgba(212.0, 220.0, 234.0),
        align: DashTextAlign.left, monoDigits: true
    )

    // 4. Center-Left: Mandatory Current Time (`HH:mm`)
    let clkX = 286.0
    canvas.drawArc(
        cx: clkX, cy: barY, radius: 7.5,
        startDeg: 0.0, endDeg: 360.0,
        color: rgba(204.0, 214.0, 232.0, 0.88), lineWidth: 1.8, cap: DashLineCap.butt
    )
    canvas.drawLine(
        x1: clkX, y1: barY, x2: clkX, y2: barY - 4.5,
        color: rgba(244.0, 248.0, 255.0), width: 1.8, cap: DashLineCap.round
    )
    canvas.drawLine(
        x1: clkX, y1: barY, x2: clkX + 3.8, y2: barY + 1.2,
        color: rgba(244.0, 248.0, 255.0), width: 1.8, cap: DashLineCap.round
    )
    canvas.drawText(
        text: s.formattedDuration,
        x: clkX + 15.0, y: barY,
        size: 25.0, weight: DashFontWeight.heavy,
        color: rgba(255.0, 255.0, 255.0),
        align: DashTextAlign.left, monoDigits: true,
        glowColor: rgba(210.0, 226.0, 255.0, 0.16)
    )

    // 5. Center-Right: Natural, clean ride context (Altitude when range is shown above; otherwise Speed Scale)
    let midRX = 492.0
    if s.vehicleRangeKm != nil {
        canvas.drawText(
            text: "海拔",
            x: midRX, y: barY + 1.0,
            size: 14.0, weight: DashFontWeight.bold,
            color: rgba(164.0, 176.0, 196.0),
            align: DashTextAlign.left
        )
        canvas.drawText(
            text: "\(s.altitudeText) m",
            x: midRX + 38.0, y: barY,
            size: 21.0, weight: DashFontWeight.heavy,
            color: rgba(236.0, 242.0, 252.0),
            align: DashTextAlign.left, monoDigits: true
        )
    } else {
        canvas.drawText(
            text: "量程",
            x: midRX, y: barY + 1.0,
            size: 14.0, weight: DashFontWeight.bold,
            color: rgba(164.0, 176.0, 196.0),
            align: DashTextAlign.left
        )
        canvas.drawText(
            text: "\(fmt0(s.maxScaleKmh)) km/h",
            x: midRX + 38.0, y: barY,
            size: 20.0, weight: DashFontWeight.heavy,
            color: rgba(236.0, 242.0, 252.0),
            align: DashTextAlign.left, monoDigits: true
        )
    }

    // 6. Far-Right: Clean Speed Scale or subtle NoneBot footer mark
    let farRight = s.vehicleRangeKm != nil ? "量程 \(fmt0(s.maxScaleKmh)) km/h" : "NoneBot SPORT"
    canvas.drawText(
        text: farRight,
        x: 822.0, y: barY,
        size: 13.5, weight: DashFontWeight.bold,
        color: rgba(176.0, 186.0, 206.0),
        align: DashTextAlign.right, monoDigits: true
    )
}

func drawVirtualCockpitTheme(
    canvas: NinebotThemeCanvas,
    powerFX: PowerFXState,
    cockpitFX: VirtualCockpitFXState,
    s: NinebotThemeTelemetry
) {
    let reading = computePowerReading(state: powerFX, s: s)
    let bat = resolveBatteryPresentation(s: s)
    updateVirtualCockpitFX(fx: cockpitFX, s: s, reading: reading, bat: bat)

    let now = snapshotClockSec(s)
    // Gentle 2.2 Hz breathing highlight at high speed / redline (Spec §4.3: 1.5-3 Hz)
    let pulse = 0.5 + 0.5 * dSin(now * 2.0 * DASH_PI * 2.2)

    drawCockpitBackground(canvas: canvas, fx: cockpitFX, pulse: pulse)
    drawCockpitUpperLeftPowerDial(canvas: canvas, fx: cockpitFX, s: s, reading: reading, pulse: pulse)
    drawCockpitLowerLeftStack(canvas: canvas, s: s, bat: bat)
    drawCockpitMainDial(canvas: canvas, fx: cockpitFX, s: s, reading: reading, pulse: pulse)
    drawCockpitLowerRightStack(canvas: canvas, fx: cockpitFX, s: s, bat: bat)
    drawCockpitBottomBar(canvas: canvas, s: s)
}
