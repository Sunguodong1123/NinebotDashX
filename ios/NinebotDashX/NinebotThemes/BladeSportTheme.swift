// Adapted from zyfzsi/NinebotDash v1.5.2, commit 6f69fda.
// Original source: https://github.com/zyfzsi/NinebotDash
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

// MARK: - 锋线竞速 (Blade Sport) Theme
//
// 黑底橙红运动 TFT 风格：超大斜体主车速 + 折线形功率条，车速右侧附实时功率与本次峰值读数。
// 折线条 = 左下粗段 → 斜坡 → 右上细段 + 末端红区；无功率数据时同一条自动切换为纵向加速度 G。
// 右上细段整体压在右侧原生悬浮框下方（y >= 272），所有元素避让顶栏 0..48 与右悬浮框 616..844 x 48..268，
// 右下角巡航弹窗区 616..844 x 404..468 也不放读数。

final class BladeFXState {
    var lastStamp: Double = -1.0
    var lastInput: NinebotThemeTelemetry?
    var fill: Double = 0.0
    var back: Double = 0.0
    var powerMix: Double = 0.0
    var batteryMix: Double = 0.0
    var scaleKW: Double = 0.5
    var gPeak: Double = 0.0
    var gPeakStamp: Double = 0.0

    init() {}
}

private struct BladeStation {
    let u: Double
    let tx: Double
    let ty: Double
    let bx: Double
    let by: Double
}

private struct BladeCut {
    let tx: Double
    let ty: Double
    let bx: Double
    let by: Double
}

private let BLADE_RED_START = 0.85
private let BLADE_ORANGE = DashColor(r: 255.0, g: 163.0, b: 26.0, a: 1.0)
private let BLADE_ORANGE_HI = DashColor(r: 255.0, g: 198.0, b: 76.0, a: 1.0)
private let BLADE_RED = DashColor(r: 255.0, g: 50.0, b: 38.0, a: 1.0)
private let BLADE_RED_HI = DashColor(r: 255.0, g: 104.0, b: 76.0, a: 1.0)
private let BLADE_RED_DEEP = DashColor(r: 122.0, g: 12.0, b: 10.0, a: 1.0)
private let BLADE_TRACK = DashColor(r: 38.0, g: 38.0, b: 42.0, a: 1.0)
private let BLADE_WHITE = DashColor(r: 246.0, g: 246.0, b: 246.0, a: 1.0)
private let BLADE_GREY = DashColor(r: 172.0, g: 172.0, b: 180.0, a: 1.0)
private let BLADE_INK = DashColor(r: 16.0, g: 12.0, b: 6.0, a: 1.0)
private let BLADE_REGEN = DashColor(r: 64.0, g: 228.0, b: 164.0, a: 1.0)
private let BLADE_BRAKE = DashColor(r: 255.0, g: 96.0, b: 64.0, a: 1.0)

// Band geometry: each station = one cut line (top point, bottom point) with its normalized progress `u`
// (centerline arc length). Cuts in between are linear blends, so the fill front rotates smoothly through
// both knees and always stays roughly perpendicular to the band direction.
private func bladeStations() -> [BladeStation] {
    return [
        BladeStation(u: 0.0, tx: 66.0, ty: 352.0, bx: 84.0, by: 404.0),
        BladeStation(u: 0.2803, tx: 282.0, ty: 352.0, bx: 300.0, by: 404.0),
        BladeStation(u: 0.3167, tx: 300.0, ty: 352.0, bx: 338.0, by: 404.0),
        BladeStation(u: 0.5315, tx: 436.0, ty: 280.0, bx: 486.0, by: 306.0),
        BladeStation(u: 0.5912, tx: 500.0, ty: 280.0, bx: 514.0, by: 306.0),
        BladeStation(u: 1.0, tx: 816.0, ty: 280.0, bx: 828.0, by: 306.0)
    ]
}

private func bladeCut(_ st: [BladeStation], _ u: Double) -> BladeCut {
    let uu = dClamp(u, 0.0, 1.0)
    var i = 0
    while i < st.count - 2 && uu > st[i + 1].u {
        i += 1
    }
    let a = st[i]
    let b = st[i + 1]
    let span = dMax(b.u - a.u, 0.0001)
    let k = dClamp((uu - a.u) / span, 0.0, 1.0)
    return BladeCut(
        tx: a.tx + (b.tx - a.tx) * k,
        ty: a.ty + (b.ty - a.ty) * k,
        bx: a.bx + (b.bx - a.bx) * k,
        by: a.by + (b.by - a.by) * k
    )
}

private func bladeBandPath(_ st: [BladeStation], _ u1: Double, _ u2: Double) -> DashPath {
    let p = DashPath()
    let c1 = bladeCut(st, u1)
    let c2 = bladeCut(st, u2)
    p.moveTo(c1.tx, c1.ty)
    for i in 0..<st.count {
        let s0 = st[i]
        if s0.u > u1 && s0.u < u2 {
            p.lineTo(s0.tx, s0.ty)
        }
    }
    p.lineTo(c2.tx, c2.ty)
    p.lineTo(c2.bx, c2.by)
    var j = st.count - 1
    while j >= 0 {
        let s1 = st[j]
        if s1.u > u1 && s1.u < u2 {
            p.lineTo(s1.bx, s1.by)
        }
        j -= 1
    }
    p.lineTo(c1.bx, c1.by)
    p.close()
    return p
}

private func bladeEase(_ cur: Double, _ target: Double, _ dt: Double, _ tau: Double) -> Double {
    let a = 1.0 - dExp(-dt / tau)
    return cur + (target - cur) * a
}

private func bladeText(_ canvas: NinebotThemeCanvas, _ text: String, _ x: Double, _ y: Double, _ size: Double, _ weight: DashFontWeight, _ color: DashColor, _ align: DashTextAlign, _ skew: Double) {
    canvas.drawText(text: text, x: x, y: y, size: size, weight: weight, color: color, align: align, monoDigits: true, glowColor: nil, skew: skew, kern: 0.0, strokeColor: nil, strokeWidthPercent: 0.0)
}

private func bladeCutLine(_ canvas: NinebotThemeCanvas, _ st: [BladeStation], _ u: Double, _ color: DashColor, _ width: Double) {
    let c = bladeCut(st, u)
    canvas.drawLine(x1: c.tx, y1: c.ty, x2: c.bx, y2: c.by, color: color, width: width, cap: DashLineCap.butt)
}

private func bladeFillBand(_ canvas: NinebotThemeCanvas, _ path: DashPath, _ top: DashColor, _ bottom: DashColor) {
    canvas.save()
    canvas.clipPath(path: path)
    canvas.fillLinearGradient(rect: DashRect(x: 20.0, y: 270.0, width: 824.0, height: 140.0), x1: 0.0, y1: 282.0, x2: 0.0, y2: 404.0, colors: [top, bottom], locations: nil)
    canvas.restore()
}

/// Frame-rate independent animation state (dt-based exponential smoothing, snaps on first / long-gap frames).
func updateBladeFX(fx: BladeFXState, s: NinebotThemeTelemetry, reading: PowerReading, hasBatteryPercent: Bool) {
    guard fx.lastInput != s else { return }
    fx.lastInput = s
    let now = snapshotClockSec(s)
    let dt = fx.lastStamp < 0.0 ? -1.0 : now - fx.lastStamp
    let snap = dt <= 0.0 || dt > 2.0
    fx.lastStamp = now

    let pmTarget = s.vehiclePowerWatts != nil ? 1.0 : 0.0
    let batTarget = hasBatteryPercent ? 1.0 : 0.0
    let scaleTarget = dMax(0.5, reading.outputScale / 1000.0)
    if snap {
        fx.powerMix = pmTarget
        fx.batteryMix = batTarget
        fx.scaleKW = scaleTarget
    } else {
        fx.powerMix = bladeEase(fx.powerMix, pmTarget, dt, 0.18)
        fx.batteryMix = bladeEase(fx.batteryMix, batTarget, dt, 0.2)
        fx.scaleKW = bladeEase(fx.scaleKW, scaleTarget, dt, 0.4)
    }

    let outW = dMax(0.0, s.vehiclePowerWatts ?? 0.0)
    let fPower = dClamp(outW / (fx.scaleKW * 1000.0), 0.0, 1.0)
    let g = s.longitudinalG
    let fAccel = dClamp(dMax(0.0, g - 0.03) / 0.47, 0.0, 1.0)
    let bBrake = dClamp(dMax(0.0, -g - 0.03) / 0.47, 0.0, 1.0)
    let ag = dAbs(g)
    if snap || ag >= fx.gPeak {
        fx.gPeak = ag
        fx.gPeakStamp = now
    } else if now - fx.gPeakStamp > 0.9 {
        fx.gPeak = dMax(ag, fx.gPeak - 0.3 * dt)
    }

    let pm = fx.powerMix
    let fillTarget = fPower * pm + fAccel * (1.0 - pm)
    let backTarget = reading.regenFrac * pm + bBrake * (1.0 - pm)
    if snap {
        fx.fill = fillTarget
        fx.back = backTarget
    } else {
        let fillTau = fillTarget > fx.fill ? 0.05 : 0.14
        let backTau = backTarget > fx.back ? 0.05 : 0.14
        fx.fill = bladeEase(fx.fill, fillTarget, dt, fillTau)
        fx.back = bladeEase(fx.back, backTarget, dt, backTau)
    }
}

func drawBladeSportTheme(canvas: NinebotThemeCanvas, powerFX: PowerFXState, bladeFX: BladeFXState, s: NinebotThemeTelemetry) {
    let reading = computePowerReading(state: powerFX, s: s)
    let battery = resolveBatteryPresentation(s: s)
    updateBladeFX(fx: bladeFX, s: s, reading: reading, hasBatteryPercent: battery.percent != nil)
    let now = snapshotClockSec(s)

    canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: DASH_WIDTH, height: DASH_HEIGHT), color: rgba(0.0, 0.0, 0.0))
    canvas.save()
    canvas.clipOutNinebotKeepouts()
    drawBladeHeader(canvas: canvas, s: s)
    drawBladeSpeed(canvas: canvas, s: s)
    drawBladeRideStats(canvas: canvas, s: s)
    drawBladePowerBand(canvas: canvas, fx: bladeFX, reading: reading, now: now)
    drawBladePowerReadout(canvas: canvas, fx: bladeFX, s: s)
    drawBladeBatteryBox(canvas: canvas, fx: bladeFX, battery: battery, s: s)
    drawBladeFooter(canvas: canvas, battery: battery, s: s)
    canvas.restore()
}

private func drawBladeHeader(canvas: NinebotThemeCanvas, s: NinebotThemeTelemetry) {
    bladeText(canvas, s.formattedDuration, 28.0, 74.0, 30.0, DashFontWeight.heavy, BLADE_WHITE, DashTextAlign.left, 0.0)
    bladeText(canvas, "里程", 446.0, 76.0, 15.0, DashFontWeight.bold, BLADE_GREY, DashTextAlign.left, 0.0)
    bladeText(canvas, fmt1(dMax(0.0, s.tripDistanceKm)), 564.0, 74.0, 28.0, DashFontWeight.heavy, BLADE_WHITE, DashTextAlign.right, 0.0)
    bladeText(canvas, "km", 570.0, 78.0, 15.0, DashFontWeight.bold, BLADE_GREY, DashTextAlign.left, 0.0)
    canvas.fillLinearGradient(rect: DashRect(x: 20.0, y: 99.0, width: 584.0, height: 2.5), x1: 20.0, y1: 100.0, x2: 604.0, y2: 100.0, colors: [withAlpha(BLADE_ORANGE, 0.0), withAlpha(BLADE_ORANGE, 0.95), withAlpha(BLADE_ORANGE, 0.0)], locations: [0.0, 0.62, 1.0])
}

private func drawBladeSpeed(canvas: NinebotThemeCanvas, s: NinebotThemeTelemetry) {
    let v = iMax(0, roundInt(s.speedKmh))
    bladeText(canvas, "\(v)", 350.0, 172.0, 156.0, DashFontWeight.heavy, BLADE_WHITE, DashTextAlign.right, 0.16)
    bladeText(canvas, "km/h", 384.0, 130.0, 18.0, DashFontWeight.semibold, BLADE_GREY, DashTextAlign.left, 0.16)
}

private func drawBladeRideStats(canvas: NinebotThemeCanvas, s: NinebotThemeTelemetry) {
    bladeText(canvas, "均速", 28.0, 290.0, 15.0, DashFontWeight.bold, BLADE_GREY, DashTextAlign.left, 0.0)
    bladeText(canvas, fmt1(dMax(0.0, s.avgSpeedKmh)), 166.0, 290.0, 22.0, DashFontWeight.heavy, BLADE_WHITE, DashTextAlign.right, 0.0)
    bladeText(canvas, "km/h", 172.0, 292.0, 13.0, DashFontWeight.bold, BLADE_GREY, DashTextAlign.left, 0.0)

    let strip = DashPath()
    strip.moveTo(20.0, 310.0)
    strip.lineTo(244.0, 310.0)
    strip.lineTo(260.0, 338.0)
    strip.lineTo(20.0, 338.0)
    strip.close()
    canvas.fillPath(path: strip, color: BLADE_ORANGE)
    bladeText(canvas, "极速", 30.0, 324.0, 15.0, DashFontWeight.heavy, BLADE_INK, DashTextAlign.left, 0.0)
    bladeText(canvas, fmt1(dMax(0.0, s.maxSpeedKmh)), 166.0, 324.0, 22.0, DashFontWeight.heavy, BLADE_INK, DashTextAlign.right, 0.0)
    bladeText(canvas, "km/h", 172.0, 326.0, 13.0, DashFontWeight.heavy, BLADE_INK, DashTextAlign.left, 0.0)
}

private func drawBladeTickLabel(canvas: NinebotThemeCanvas, st: [BladeStation], u: Double, text: String, alpha: Double) {
    let c = bladeCut(st, u)
    let w = dClamp((u - 0.30) / 0.03, 0.0, 1.0) * (1.0 - dClamp((u - 0.515) / 0.03, 0.0, 1.0))
    let x = c.bx + 12.0 * w
    let y = c.by + 17.0 - 3.0 * w
    let redK = dClamp((u - (BLADE_RED_START - 0.01)) / 0.02, 0.0, 1.0)
    let color = mixColor(BLADE_WHITE, rgba(255.0, 76.0, 60.0), redK)
    bladeText(canvas, text, x, y, 18.0, DashFontWeight.heavy, withAlpha(color, alpha), DashTextAlign.center, 0.12)
}

private func drawBladePowerBand(canvas: NinebotThemeCanvas, fx: BladeFXState, reading: PowerReading, now: Double) {
    let st = bladeStations()
    let pm = dClamp(fx.powerMix, 0.0, 1.0)
    let gm = 1.0 - pm
    let fill = dClamp(fx.fill, 0.0, 1.0)
    let black = rgba(0.0, 0.0, 0.0)

    // Track + redline zone (low-frequency 2 Hz breathing only while the fill is inside the red zone)
    canvas.fillPath(path: bladeBandPath(st, 0.0, 1.0), color: BLADE_TRACK)
    let redHot = dClamp((fill - 0.80) / 0.06, 0.0, 1.0)
    let pulse = 0.5 + 0.5 * dSin(now * 2.0 * DASH_PI * 2.0)
    canvas.fillPath(path: bladeBandPath(st, BLADE_RED_START, 1.0), color: withAlpha(BLADE_RED_DEEP, 0.6 + 0.3 * redHot * pulse))

    // Continuous fill (orange body, red tail inside the red zone)
    if fill > 0.002 {
        bladeFillBand(canvas, bladeBandPath(st, 0.0, dMin(fill, BLADE_RED_START)), BLADE_ORANGE_HI, BLADE_ORANGE)
        if fill > BLADE_RED_START {
            bladeFillBand(canvas, bladeBandPath(st, BLADE_RED_START, fill), BLADE_RED_HI, BLADE_RED)
        }
    }

    // Cell dividers: power uses adaptive kW sub-steps, acceleration uses 0.1 g steps (cross-faded)
    if pm > 0.01 {
        let minorStep: Double
        if fx.scaleKW <= 0.85 {
            minorStep = 0.1
        } else if fx.scaleKW <= 1.75 {
            minorStep = 0.25
        } else if fx.scaleKW <= 4.5 {
            minorStep = 0.5
        } else if fx.scaleKW <= 10.5 {
            minorStep = 1.0
        } else if fx.scaleKW <= 20.5 {
            minorStep = 2.0
        } else {
            minorStep = 5.0
        }
        for k in 1..<40 {
            let u = toDouble(k) * minorStep / fx.scaleKW
            if u < 0.995 {
                bladeCutLine(canvas, st, u, withAlpha(black, 0.9 * pm), 3.0)
            }
        }
    }
    if gm > 0.01 {
        for k in 1..<5 {
            bladeCutLine(canvas, st, toDouble(k) * 0.2, withAlpha(black, 0.9 * gm), 3.0)
        }
    }

    // Glowing fill front + peak hold marker
    if fill > 0.004 {
        bladeCutLine(canvas, st, fill, mixColor(rgba(255.0, 240.0, 200.0), rgba(255.0, 214.0, 204.0), redHot), 3.0)
    }
    let holdU = reading.holdFrac * reading.outputScale / (fx.scaleKW * 1000.0)
    if pm > 0.01 && holdU > fill + 0.015 && holdU <= 1.0 {
        bladeCutLine(canvas, st, holdU, withAlpha(BLADE_WHITE, 0.85 * pm), 3.0)
    }

    // Red top rail over the red zone
    let r0 = bladeCut(st, BLADE_RED_START)
    let r1 = bladeCut(st, 1.0)
    canvas.drawLine(x1: r0.tx, y1: r0.ty, x2: r1.tx, y2: r1.ty, color: BLADE_RED, width: 4.0, cap: DashLineCap.butt)

    // Outer rail along the band top edge + white dashes on the slope
    let rail = DashPath()
    rail.moveTo(270.0, 346.0)
    rail.lineTo(298.5, 346.0)
    rail.lineTo(434.5, 274.0)
    rail.lineTo(r0.tx - 6.0, 274.0)
    canvas.strokePath(path: rail, color: withAlpha(BLADE_GREY, 0.55), lineWidth: 2.0, cap: DashLineCap.butt, join: DashLineJoin.miter, dash: nil)
    let dashes = DashPath()
    dashes.moveTo(301.0, 344.6)
    dashes.lineTo(432.0, 275.4)
    canvas.strokePath(path: dashes, color: withAlpha(BLADE_WHITE, 0.92), lineWidth: 5.0, cap: DashLineCap.butt, join: DashLineJoin.miter, dash: [16.0, 9.0])

    // Regen / braking pocket left of zero, filled right-to-left
    let pocket = DashPath()
    pocket.moveTo(20.0, 352.0)
    pocket.lineTo(54.0, 352.0)
    pocket.lineTo(72.0, 404.0)
    pocket.lineTo(38.0, 404.0)
    pocket.close()
    canvas.fillPath(path: pocket, color: BLADE_TRACK)
    let back = dClamp(fx.back, 0.0, 1.0)
    if back > 0.01 {
        let k = 1.0 - back
        let pf = DashPath()
        pf.moveTo(20.0 + 34.0 * k, 352.0)
        pf.lineTo(54.0, 352.0)
        pf.lineTo(72.0, 404.0)
        pf.lineTo(38.0 + 34.0 * k, 404.0)
        pf.close()
        canvas.fillPath(path: pf, color: mixColor(BLADE_BRAKE, BLADE_REGEN, pm))
    }

    // Scale labels (power kW <-> acceleration g cross-fade; kW labels glide when the scale grows)
    if pm > 0.01 {
        let majorStep: Double
        let decimalTick: Bool
        if fx.scaleKW <= 0.85 {
            majorStep = 0.2
            decimalTick = true
        } else if fx.scaleKW <= 1.75 {
            majorStep = 0.5
            decimalTick = true
        } else if fx.scaleKW <= 8.5 {
            majorStep = 1.0
            decimalTick = false
        } else if fx.scaleKW <= 18.5 {
            majorStep = 2.0
            decimalTick = false
        } else {
            majorStep = 5.0
            decimalTick = false
        }
        for k in 0..<13 {
            let value = toDouble(k) * majorStep
            let u = value / fx.scaleKW
            if u <= 1.04 {
                let fade = u <= 1.0 ? 1.0 : dClamp(1.0 - (u - 1.0) / 0.04, 0.0, 1.0)
                let label: String
                if k == 0 {
                    label = "0"
                } else if decimalTick {
                    let whole = roundInt(value)
                    if dAbs(value - toDouble(whole)) < 0.02 {
                        label = "\(whole)"
                    } else {
                        label = fmt1(value)
                    }
                } else {
                    label = "\(roundInt(value))"
                }
                drawBladeTickLabel(canvas: canvas, st: st, u: dMin(u, 1.0), text: label, alpha: pm * fade)
            }
        }
        bladeText(canvas, "回收", 55.0, 421.0, 13.0, DashFontWeight.bold, withAlpha(BLADE_GREY, pm), DashTextAlign.center, 0.0)
    }
    if gm > 0.01 {
        for k in 0..<6 {
            let label = k == 0 ? "0" : fmt1(toDouble(k) * 0.1)
            drawBladeTickLabel(canvas: canvas, st: st, u: toDouble(k) * 0.2, text: label, alpha: gm)
        }
        bladeText(canvas, "制动", 55.0, 421.0, 13.0, DashFontWeight.bold, withAlpha(BLADE_GREY, gm), DashTextAlign.center, 0.0)
    }
}

// Live value + peak beside the speed, right above the band's upper run (power in whole watts;
// falls back to longitudinal G with a short peak-hold when no power data is available).
private func drawBladePowerReadout(canvas: NinebotThemeCanvas, fx: BladeFXState, s: NinebotThemeTelemetry) {
    let pm = dClamp(fx.powerMix, 0.0, 1.0)
    let gm = 1.0 - pm
    let redHot = dClamp((fx.fill - 0.80) / 0.06, 0.0, 1.0)
    let regenK = dClamp(fx.back * 4.0, 0.0, 1.0)
    let valueColor = mixColor(mixColor(BLADE_WHITE, BLADE_RED_HI, redHot), BLADE_REGEN, regenK)
    if pm > 0.01 {
        let w = s.vehiclePowerWatts ?? 0.0
        let nowText = "\(roundInt(w))"
        let peakW = dMax(s.peakPowerWatts, dMax(0.0, w))
        bladeText(canvas, "功率", 446.0, 220.0, 15.0, DashFontWeight.bold, withAlpha(BLADE_GREY, pm), DashTextAlign.left, 0.0)
        bladeText(canvas, nowText, 580.0, 214.0, 32.0, DashFontWeight.heavy, withAlpha(valueColor, pm), DashTextAlign.right, 0.12)
        bladeText(canvas, "W", 588.0, 222.0, 15.0, DashFontWeight.bold, withAlpha(BLADE_GREY, pm), DashTextAlign.left, 0.0)
        bladeText(canvas, "峰值", 446.0, 257.0, 15.0, DashFontWeight.bold, withAlpha(BLADE_GREY, pm), DashTextAlign.left, 0.0)
        bladeText(canvas, "\(roundInt(peakW))", 580.0, 254.0, 22.0, DashFontWeight.heavy, withAlpha(BLADE_ORANGE, pm), DashTextAlign.right, 0.12)
        bladeText(canvas, "W", 588.0, 257.0, 13.0, DashFontWeight.bold, withAlpha(BLADE_GREY, pm), DashTextAlign.left, 0.0)
    }
    if gm > 0.01 {
        let g = s.longitudinalG
        let gText = dAbs(g) < 0.03 ? "0.00" : fmtSigned2(g)
        bladeText(canvas, "加速", 446.0, 220.0, 15.0, DashFontWeight.bold, withAlpha(BLADE_GREY, gm), DashTextAlign.left, 0.0)
        bladeText(canvas, gText, 580.0, 214.0, 32.0, DashFontWeight.heavy, withAlpha(valueColor, gm), DashTextAlign.right, 0.12)
        bladeText(canvas, "G", 588.0, 222.0, 15.0, DashFontWeight.bold, withAlpha(BLADE_GREY, gm), DashTextAlign.left, 0.0)
        bladeText(canvas, "峰值", 446.0, 257.0, 15.0, DashFontWeight.bold, withAlpha(BLADE_GREY, gm), DashTextAlign.left, 0.0)
        bladeText(canvas, fmt2(fx.gPeak), 580.0, 254.0, 22.0, DashFontWeight.heavy, withAlpha(BLADE_ORANGE, gm), DashTextAlign.right, 0.12)
        bladeText(canvas, "G", 588.0, 257.0, 13.0, DashFontWeight.bold, withAlpha(BLADE_GREY, gm), DashTextAlign.left, 0.0)
    }
}

private func drawBladeBatteryBox(canvas: NinebotThemeCanvas, fx: BladeFXState, battery: BatteryPresentation, s: NinebotThemeTelemetry) {
    let box = DashRect(x: 748.0, y: 338.0, width: 66.0, height: 60.0)
    let frame = DashPath()
    frame.addRoundedRect(box, 6.0)
    canvas.fillPath(path: frame, color: rgba(10.0, 10.0, 12.0))
    canvas.strokePath(path: frame, color: BLADE_WHITE, lineWidth: 2.5, cap: DashLineCap.butt, join: DashLineJoin.round, dash: nil)
    let bm = dClamp(fx.batteryMix, 0.0, 1.0)
    let hm = 1.0 - bm
    if bm > 0.01 {
        if let pct = battery.percent {
            let low = dClamp((20.0 - toDouble(pct)) / 10.0, 0.0, 1.0)
            let numColor = mixColor(BLADE_WHITE, BLADE_RED_HI, low)
            bladeText(canvas, "\(pct)", box.midX, 361.0, 30.0, DashFontWeight.heavy, withAlpha(numColor, bm), DashTextAlign.center, 0.0)
            bladeText(canvas, "%", box.midX, 386.0, 13.0, DashFontWeight.bold, withAlpha(BLADE_GREY, bm), DashTextAlign.center, 0.0)
        }
        bladeText(canvas, battery.tag, 738.0, 352.0, 15.0, DashFontWeight.bold, withAlpha(BLADE_GREY, bm), DashTextAlign.right, 0.0)
    }
    if hm > 0.01 {
        bladeText(canvas, s.compassLabel, box.midX, 368.0, 28.0, DashFontWeight.heavy, withAlpha(BLADE_WHITE, hm), DashTextAlign.center, 0.0)
        bladeText(canvas, "航向", 738.0, 352.0, 15.0, DashFontWeight.bold, withAlpha(BLADE_GREY, hm), DashTextAlign.right, 0.0)
    }
}

private func bladeFooterSlot(_ canvas: NinebotThemeCanvas, _ label: String, _ value: String, _ unit: String, _ x: Double, _ valueRight: Double) {
    bladeText(canvas, label, x, 460.0, 14.0, DashFontWeight.bold, BLADE_GREY, DashTextAlign.left, 0.0)
    bladeText(canvas, value, valueRight, 458.0, 22.0, DashFontWeight.heavy, BLADE_WHITE, DashTextAlign.right, 0.0)
    bladeText(canvas, unit, valueRight + 6.0, 461.0, 13.0, DashFontWeight.bold, BLADE_GREY, DashTextAlign.left, 0.0)
}

private func drawBladeFooter(canvas: NinebotThemeCanvas, battery: BatteryPresentation, s: NinebotThemeTelemetry) {
    canvas.fillLinearGradient(rect: DashRect(x: 20.0, y: 437.0, width: 584.0, height: 2.5), x1: 20.0, y1: 438.0, x2: 604.0, y2: 438.0, colors: [withAlpha(BLADE_ORANGE, 0.0), withAlpha(BLADE_ORANGE, 0.9), withAlpha(BLADE_ORANGE, 0.0)], locations: [0.0, 0.45, 1.0])

    let srcColor: DashColor
    let srcText: String
    if s.isSimulated {
        srcColor = rgba(186.0, 140.0, 255.0)
        srcText = "模拟"
    } else if s.bleConnected {
        srcColor = rgba(70.0, 210.0, 255.0)
        srcText = "蓝牙"
    } else if s.hasGPSFix {
        srcColor = rgba(90.0, 230.0, 140.0)
        srcText = "定位"
    } else {
        srcColor = rgba(255.0, 176.0, 60.0)
        srcText = "搜星中"
    }
    canvas.fillCircle(cx: 34.0, cy: 460.0, radius: 5.0, color: srcColor)
    bladeText(canvas, srcText, 46.0, 460.0, 14.0, DashFontWeight.bold, BLADE_GREY, DashTextAlign.left, 0.0)

    if let rangeKm = s.vehicleRangeKm {
        bladeFooterSlot(canvas, "续航", fmt0(dMax(0.0, rangeKm)), "km", 300.0, 398.0)
    } else {
        bladeFooterSlot(canvas, "海拔", s.altitudeText, "m", 300.0, 398.0)
    }

    if let volt = battery.voltageText {
        bladeFooterSlot(canvas, "电压", volt, "", 452.0, 566.0)
    } else if battery.percent != nil {
        bladeFooterSlot(canvas, "航向", s.compassLabel, "", 452.0, 566.0)
    }
}
