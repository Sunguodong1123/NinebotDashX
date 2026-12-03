// Adapted from zyfzsi/NinebotDash v1.6.0, commit 4ed3b90.
// Original source: https://github.com/zyfzsi/NinebotDash
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

// MARK: - Virtual Cockpit Theme (Spec v3.1 Reactive & Multi-Vehicle Source)

private func makeCockpitPalette() -> DashThemePalette {
    return DashThemePalette(
        isDark: true,
        bgPrimary: rgba(0.0, 0.0, 0.0),
        surfaceFill: rgba(10.0, 13.0, 19.0, 0.92),
        surfaceStroke: rgba(196.0, 208.0, 232.0, 0.45),
        trackFill: rgba(255.0, 255.0, 255.0, 0.10),
        textPrimary: rgba(248.0, 251.0, 255.0),
        textSecondary: rgba(212.0, 222.0, 240.0),
        textMuted: rgba(164.0, 176.0, 198.0),
        accentPrimary: rgba(246.0, 28.0, 48.0),
        accentSecondary: rgba(218.0, 228.0, 244.0),
        accentWarn: rgba(255.0, 182.0, 68.0),
        accentDanger: rgba(255.0, 38.0, 58.0),
        accentRegen: rgba(68.0, 240.0, 196.0)
    )
}

private func drawMachinedChromeBezel(
    canvas: NinebotThemeCanvas,
    cx: Double,
    cy: Double,
    radius: Double,
    outerWidth: Double,
    withTopBloom: Bool,
    alpha: Double
) {
    canvas.drawArc(
        cx: cx, cy: cy, radius: radius + outerWidth * 0.65,
        startDeg: 0.0, endDeg: 360.0,
        color: rgba(24.0, 28.0, 36.0, 0.85 * alpha),
        lineWidth: outerWidth * 0.7, cap: DashLineCap.butt
    )

    let segs = 48
    let step = 360.0 / toDouble(segs)
    for i in 0..<segs {
        let a0 = toDouble(i) * step
        let a1 = a0 + step + 0.45
        let midRad = (a0 + step * 0.5) * DASH_PI / 180.0
        let topF = dMax(0.0, -dSin(midRad))
        let botF = dMax(0.0, dSin(midRad))
        let sheen = dClamp(0.16 + 0.84 * (topF * topF * 0.55 + topF * 0.45) + 0.34 * botF * botF, 0.0, 1.0)
        let col = mixColor(rgba(46.0, 52.0, 64.0, 0.96 * alpha), rgba(238.0, 244.0, 255.0, 0.99 * alpha), sheen)
        canvas.drawArc(cx: cx, cy: cy, radius: radius, startDeg: a0, endDeg: a1, color: col, lineWidth: outerWidth, cap: DashLineCap.butt)
    }

    let crownSegs = 20
    let cStart = 215.0
    let cSpan = 110.0
    let cStep = cSpan / toDouble(crownSegs)
    for i in 0..<crownSegs {
        let a0 = cStart + toDouble(i) * cStep
        let a1 = a0 + cStep + 0.4
        let u = (toDouble(i) + 0.5) / toDouble(crownSegs)
        let bell = dSin(u * DASH_PI)
        canvas.drawArc(
            cx: cx, cy: cy, radius: radius + 0.4,
            startDeg: a0, endDeg: a1,
            color: rgba(255.0, 255.0, 255.0, 0.88 * bell * bell * alpha),
            lineWidth: dMax(1.4, outerWidth * 0.44), cap: DashLineCap.butt
        )
    }

    canvas.drawArc(
        cx: cx, cy: cy, radius: radius - outerWidth * 0.58,
        startDeg: 0.0, endDeg: 360.0,
        color: rgba(6.0, 8.0, 12.0, 0.96 * alpha),
        lineWidth: dMax(1.4, outerWidth * 0.42), cap: DashLineCap.butt
    )

    if withTopBloom {
        canvas.drawRadialGradient(
            cx: cx, cy: cy - radius, radius: outerWidth * 4.2,
            colors: [rgba(245.0, 250.0, 255.0, 0.40 * alpha), rgba(205.0, 220.0, 245.0, 0.12 * alpha), rgba(205.0, 220.0, 245.0, 0.0)],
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
        p.lineTo(cx + dCos(ang) * innerR, cy + dSin(ang) * innerR)
        bi -= 1
    }
    p.close()
    return p
}

private func drawChromeDivider(canvas: NinebotThemeCanvas, x1: Double, x2: Double, y: Double, m: DashScaleMetrics) {
    guard x2 > x1 + 8.0 else { return }
    canvas.fillLinearGradient(
        rect: DashRect(x: x1, y: y - 0.8, width: x2 - x1, height: mLine(m, 1.8)),
        x1: x1, y1: y, x2: x2, y2: y,
        colors: [rgba(160.0, 174.0, 198.0, 0.08), rgba(198.0, 210.0, 232.0, 0.36), rgba(160.0, 174.0, 198.0, 0.08)],
        locations: [0.0, 0.5, 1.0]
    )
}

func drawVirtualCockpitTheme(
    canvas: NinebotThemeCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: NinebotThemeTelemetry
) {
    let ctx = beginReactiveThemeFrame(
        themeKey: "cockpit",
        canvas: canvas,
        state: reactiveFX,
        powerFX: powerFX,
        s: s
    )
    let pal = makeCockpitPalette()
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.swapUpperLeftWidget)
    let sp = ctx.screen
    let m = ctx.metrics
    let pulse = 0.5 + 0.5 * dSin(ctx.now * 2.0 * DASH_PI * 2.2)

    // 1. Pure pitch-black base across full screen
    canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: sp.width, height: sp.height), color: pal.bgPrimary)
    // DASHX-ANDROID-WALLPAPER

    canvas.save()
    canvas.clipOutKeepouts()

    let work = stage.workRect
    if canvas.usesCenterNOSGlow {
        canvas.drawNOSBackdrop()
    } else {
        drawCockpitNOSFlare(canvas: canvas, ctx: ctx, work: work, clip: work)
    }
    let footerH = mHy(m, 44.0)
    let footerTop = work.maxY - footerH
    let hero = stage.upperHeroSlot.rect
    let mainCx = hero.midX
    let mainCy = work.minY + (footerTop - work.minY) * 0.51
    let mainOuterR = dMax(58.0, dMin(hero.width * 0.485, (footerTop - work.minY) * 0.475))
    let navigationRect = cockpitNavigationMaskRect(slot: stage.navSlot.rect, slideOffsetX: stage.navSlideOffsetX)

    // Ambient metallic halo behind main dial
    canvas.drawRadialGradient(
        cx: mainCx, cy: mainCy, radius: mainOuterR * 1.12,
        colors: [rgba(52.0, 64.0, 84.0, 0.28), rgba(22.0, 28.0, 38.0, 0.14), rgba(0.0, 0.0, 0.0, 0.0)],
        locations: [0.0, 0.72, 1.0]
    )

    // 2. Pluggable Upper-Side Slot: Brushed-Chrome Sport Navigation <-> 3D Machined Power/G Dial
    drawNavViewportWidget(canvas: canvas, slot: stage.navSlot, slideOffsetX: stage.navSlideOffsetX)
    drawCockpitUpperPowerDial(canvas: canvas, slot: stage.upperAltSlot, pulse: pulse, ctx: ctx, pal: pal)

    // 3. Symmetrical ride and battery statistics
    drawCockpitLowerStacks(canvas: canvas, mainCx: mainCx, mainOuterR: mainOuterR, footerTop: footerTop, stage: stage, ctx: ctx, pal: pal)

    // 4. Center 3D Machined Brushed-Chrome & Ruby Needle Main Speed Dial
    drawCockpitMainDial(canvas: canvas, cx: mainCx, cy: mainCy, outerR: mainOuterR,
                        footerTop: footerTop, navEase: stage.navMixEase,
                        navigationRect: stage.navSlot.isVisible ? navigationRect : nil,
                        pulse: pulse, ctx: ctx, pal: pal)

    // 5. Brushed-Chrome Bottom Bar (Source + Mandatory HH:mm Clock + Scale)
    drawCockpitBottomBar(canvas: canvas, footerTop: footerTop, stage: stage, ctx: ctx, pal: pal)

    canvas.restore()
}

private func drawCockpitUpperPowerDial(
    canvas: NinebotThemeCanvas,
    slot: SlotPlacement,
    pulse: Double,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    guard slot.isVisible else { return }
    let r = slot.rect
    let a = dClamp(slot.alpha, 0.0, 1.0)
    let m = ctx.metrics
    let fx = ctx.fx
    let s = ctx.s

    let cx = r.midX
    let cy = r.midY + mHy(m, 2.0)
    let outerR = dMax(40.0, dMin(r.width * 0.47, r.height * 0.46) * slot.scale)
    let ds = outerR / 95.0
    let tickOuterR = 88.5 * ds
    let arcR = 77.5 * ds
    let arcW = dMax(4.0, 10.2 * ds)

    canvas.fillCircle(cx: cx, cy: cy, radius: outerR, color: rgba(5.0, 7.0, 10.0, a))
    canvas.drawRadialGradient(
        cx: cx, cy: cy, radius: outerR,
        colors: [rgba(3.0, 4.0, 7.0, a), rgba(11.0, 14.0, 20.0, a), rgba(25.0, 31.0, 42.0, a), rgba(12.0, 15.0, 22.0, a)],
        locations: [0.0, 0.56, 0.87, 1.0]
    )

    let zeroDeg = 162.0
    let outSweep = 238.0
    let regSweep = 40.0
    let totalSweep = outSweep + regSweep
    let tickCount = 36
    for i in 0...tickCount {
        let deg = (zeroDeg - regSweep) + toDouble(i) * (totalSweep / toDouble(tickCount))
        let rad = deg * DASH_PI / 180.0
        let isMajor = (i % 6 == 0)
        let inRed = deg >= (zeroDeg + outSweep * 0.76)
        let inReg = deg < zeroDeg - 1.0
        let tickCol: DashColor
        if inRed {
            tickCol = rgba(255.0, 54.0, 72.0, (isMajor ? 0.95 : 0.62) * a)
        } else if inReg {
            tickCol = fx.powerMix >= 0.5
                ? rgba(68.0, 238.0, 192.0, (isMajor ? 0.85 : 0.45) * a)
                : rgba(252.0, 68.0, 88.0, (isMajor ? 0.85 : 0.45) * a)
        } else {
            tickCol = rgba(212.0, 222.0, 240.0, (isMajor ? 0.85 : 0.36) * a)
        }
        let innerLen = (isMajor ? 7.2 : 4.0) * ds
        canvas.drawLine(
            x1: cx + dCos(rad) * (tickOuterR - innerLen), y1: cy + dSin(rad) * (tickOuterR - innerLen),
            x2: cx + dCos(rad) * tickOuterR, y2: cy + dSin(rad) * tickOuterR,
            color: tickCol, width: dMax(1.4, (isMajor ? 2.1 : 1.4) * ds), cap: DashLineCap.butt
        )
    }

    canvas.drawArc(cx: cx, cy: cy, radius: arcR, startDeg: zeroDeg, endDeg: zeroDeg + outSweep, color: rgba(255.0, 255.0, 255.0, 0.08 * a), lineWidth: arcW, cap: DashLineCap.butt)

    let outFill = dClamp(fx.loadOutFrac, 0.0, 1.0)
    if outFill > 0.008 {
        let span = outFill * outSweep
        let slices = iMax(6, iMin(48, ceilInt(span / 4.5)))
        let step = span / toDouble(slices)
        for i in 0..<slices {
            let a0 = zeroDeg + toDouble(i) * step
            let a1 = a0 + step + 0.35
            let mid = (toDouble(i) + 0.5) / toDouble(slices) * outFill
            let col: DashColor
            if mid < 0.60 {
                col = mixColor(rgba(222.0, 232.0, 248.0, a), rgba(255.0, 255.0, 255.0, a), mid / 0.60)
            } else if mid < 0.80 {
                col = mixColor(rgba(255.0, 255.0, 255.0, a), rgba(255.0, 108.0, 118.0, a), (mid - 0.60) / 0.20)
            } else {
                col = mixColor(rgba(255.0, 108.0, 118.0, a), lightenColor(rgba(250.0, 24.0, 44.0, a), 0.18 * pulse), (mid - 0.80) / 0.20)
            }
            canvas.drawArc(cx: cx, cy: cy, radius: arcR, startDeg: a0, endDeg: a1, color: col, lineWidth: arcW, cap: DashLineCap.butt)
        }
    }

    let regFill = dClamp(fx.loadRegenFrac, 0.0, 1.0)
    if regFill > 0.008 {
        let regSpan = regFill * (regSweep - 2.5)
        let regCol = fx.powerMix >= 0.5 ? withAlpha(pal.accentRegen, a) : rgba(255.0, 68.0, 88.0, a)
        canvas.drawArc(cx: cx, cy: cy, radius: arcR, startDeg: zeroDeg - 2.0 - regSpan, endDeg: zeroDeg - 2.0, color: regCol, lineWidth: arcW * 0.82, cap: DashLineCap.butt)
    }

    let hubR = 64.5 * ds
    canvas.fillCircle(cx: cx, cy: cy, radius: hubR, color: rgba(4.0, 5.0, 8.0, a))
    drawMachinedChromeBezel(canvas: canvas, cx: cx, cy: cy, radius: hubR + 1.0 * ds, outerWidth: dMax(1.5, 2.2 * ds), withTopBloom: false, alpha: a)
    drawMachinedChromeBezel(canvas: canvas, cx: cx, cy: cy, radius: outerR, outerWidth: dMax(2.2, 4.4 * ds), withTopBloom: true, alpha: a)

    // Unified Integer-Watt Power (`1200` + `W`, NEVER `kW`!) <-> Longitudinal G (`±G`) inside hub
    let titleText: String
    let valueText: String
    let unitText: String
    let scaleHint: String
    let valCol: DashColor

    if fx.powerMix >= 0.5 {
        let w = s.vehiclePowerWatts ?? fx.lastValidPowerWatts
        let parts = splitPowerValue(w, percentage: s.powerPercentDisplay, compact: false)
        valueText = parts.value
        unitText = parts.unit
        scaleHint = "\(roundInt(ctx.power.outputScale)) W"
        titleText = w < -35.0 ? "动能回收" : "实时功率"
        valCol = w < -35.0 ? pal.accentRegen : (outFill >= 0.76 ? pal.accentDanger : pal.textPrimary)
    } else {
        let gDisp = dAbs(s.longitudinalG) < 0.025 ? 0.0 : s.longitudinalG
        valueText = fmtSigned2(gDisp)
        unitText = "G"
        scaleHint = "0.65 G"
        titleText = gDisp < -0.04 ? "纵向制动" : (gDisp > 0.04 ? "纵向加速" : "纵向 G 值")
        valCol = gDisp < -0.04 ? pal.accentDanger : pal.textPrimary
    }

    canvas.drawText(text: titleText, x: cx, y: cy - 36.0 * ds, size: mSp(m, 11.5), weight: DashFontWeight.bold, color: withAlpha(pal.textMuted, a), align: DashTextAlign.center)
    canvas.drawText(text: valueText, x: cx, y: cy - 1.0 * ds, size: dMax(mSp(m, 18.0), 34.0 * ds), weight: DashFontWeight.heavy, color: withAlpha(valCol, a), align: DashTextAlign.center, monoDigits: true, glowColor: withAlpha(valCol, 0.24 * a))
    canvas.drawText(text: unitText, x: cx, y: cy + 28.0 * ds, size: mSp(m, 13.0), weight: DashFontWeight.bold, color: withAlpha(pal.textSecondary, a), align: DashTextAlign.center)
    canvas.drawText(text: scaleHint, x: cx, y: cy + 46.0 * ds, size: mSp(m, 10.5), weight: DashFontWeight.bold, color: withAlpha(pal.textMuted, 0.85 * a), align: DashTextAlign.center, monoDigits: true)
}

private func drawCockpitMainDial(
    canvas: NinebotThemeCanvas,
    cx: Double,
    cy: Double,
    outerR: Double,
    footerTop: Double,
    navEase: Double,
    navigationRect: DashRect?,
    pulse: Double,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let fx = ctx.fx
    let s = ctx.s
    let ds = outerR / 183.0
    let trackOuterR = 175.5 * ds
    let trackInnerR = 104.5 * ds
    let hubR = 101.0 * ds

    let startDeg = 140.0
    let sweepDeg = 260.0
    let endDeg = startDeg + sweepDeg
    let redStartFrac = 0.80
    let redStartDeg = startDeg + sweepDeg * redStartFrac

    canvas.save()
    canvas.clipRect(rect: DashRect(x: cx - outerR - 14.0, y: ctx.screen.topInset, width: (outerR + 14.0) * 2.0, height: dMax(40.0, footerTop - ctx.screen.topInset)))

    canvas.fillCircle(cx: cx, cy: cy, radius: outerR, color: rgba(6.0, 8.0, 11.0))
    canvas.drawRadialGradient(
        cx: cx, cy: cy, radius: outerR,
        colors: [rgba(3.0, 4.0, 7.0), rgba(12.0, 15.0, 21.0), rgba(26.0, 32.0, 42.0), rgba(13.0, 16.0, 22.0)],
        locations: [0.0, 0.56, 0.87, 1.0]
    )

    drawCockpitNOSOnDial(canvas: canvas, cx: cx, cy: cy, radius: outerR)

    // Clipped ruby redline wedge
    let redBoost = 0.22 * fx.redlineGlow + 0.14 * fx.redlineGlow * pulse
    let redWedge = buildAnnularWedgePath(cx: cx, cy: cy, innerR: hubR + 2.0 * ds, outerR: trackOuterR, startDeg: redStartDeg, endDeg: endDeg, steps: 24)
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

    canvas.drawArc(
        cx: cx, cy: cy, radius: trackOuterR - 3.5 * ds,
        startDeg: redStartDeg, endDeg: endDeg,
        color: lightenColor(rgba(255.0, 26.0, 46.0, 0.98), redBoost * 0.45),
        lineWidth: dMax(2.5, 7.0 * ds), cap: DashLineCap.butt
    )

    let fill = dClamp(fx.speedFrac, 0.0, 1.0)
    let needleDeg = startDeg + fill * sweepDeg
    if fill > 0.008 {
        let trailCol = fill >= redStartFrac ? rgba(255.0, 46.0, 64.0, 0.62) : rgba(226.0, 236.0, 255.0, 0.36)
        canvas.drawArc(cx: cx, cy: cy, radius: trackOuterR - 1.5 * ds, startDeg: startDeg, endDeg: needleDeg, color: trailCol, lineWidth: dMax(1.6, 3.2 * ds), cap: DashLineCap.butt)
    }

    // Precision chronograph ticks & backlit numerals
    let scaleVal = dMax(s.minimumReactiveSpeedScale, s.maxScaleKmh)
    let majorStep = scaleVal >= 115.0 ? 20 : 10
    let majorCount = iMax(4, roundInt(scaleVal / toDouble(majorStep)))
    let subDivs = 5
    let totalTicks = majorCount * subDivs
    let showNums = outerR >= 105.0

    for tIdx in 0...totalTicks {
        let frac = toDouble(tIdx) / toDouble(totalTicks)
        let rad = (startDeg + frac * sweepDeg) * DASH_PI / 180.0
        let cosA = dCos(rad)
        let sinA = dSin(rad)
        let isMajor = (tIdx % subDivs == 0)
        let inRed = (frac >= redStartFrac - 0.001)

        if isMajor {
            canvas.drawLine(
                x1: cx + cosA * 158.0 * ds, y1: cy + sinA * 158.0 * ds,
                x2: cx + cosA * trackOuterR, y2: cy + sinA * trackOuterR,
                color: rgba(250.0, 252.0, 255.0), width: dMax(1.6, 2.8 * ds), cap: DashLineCap.butt
            )
            if showNums {
                let numVal = (tIdx / subDivs) * majorStep
                let numR = 135.5 * ds
                let numSz = dMax(10.0, (majorCount >= 10 ? 19.5 : 23.0) * ds)
                canvas.drawText(
                    text: "\(numVal)",
                    x: cx + cosA * numR, y: cy + sinA * numR,
                    size: numSz, weight: DashFontWeight.heavy,
                    color: rgba(244.0, 248.0, 255.0), align: DashTextAlign.center,
                    monoDigits: true, skew: 0.14
                )
            }
        } else {
            let tickCol = inRed ? rgba(255.0, 128.0, 138.0, 0.82) : rgba(186.0, 198.0, 218.0, 0.50)
            canvas.drawLine(
                x1: cx + cosA * 166.5 * ds, y1: cy + sinA * 166.5 * ds,
                x2: cx + cosA * trackOuterR, y2: cy + sinA * trackOuterR,
                color: tickCol, width: dMax(1.4, 1.5 * ds), cap: DashLineCap.butt
            )
        }
    }

    drawMachinedChromeBezel(canvas: canvas, cx: cx, cy: cy, radius: outerR, outerWidth: dMax(2.4, 5.4 * ds), withTopBloom: true, alpha: 1.0)

    // Perimeter-mounted 3D crimson racing needle
    let nRad = needleDeg * DASH_PI / 180.0
    let cosN = dCos(nRad)
    let sinN = dSin(nRad)
    let perpX = -sinN
    let perpY = cosN
    let baseR = trackInnerR - 1.5 * ds
    let tipR = trackOuterR - 0.5 * ds
    let baseHalfW = dMax(1.8, 3.6 * ds)
    let tipHalfW = dMax(1.0, 1.4 * ds)

    let needlePath = DashPath()
    needlePath.moveTo(cx + cosN * baseR + perpX * baseHalfW, cy + sinN * baseR + perpY * baseHalfW)
    needlePath.lineTo(cx + cosN * tipR + perpX * tipHalfW, cy + sinN * tipR + perpY * tipHalfW)
    needlePath.lineTo(cx + cosN * tipR - perpX * tipHalfW, cy + sinN * tipR - perpY * tipHalfW)
    needlePath.lineTo(cx + cosN * baseR - perpX * baseHalfW, cy + sinN * baseR - perpY * baseHalfW)
    needlePath.close()

    canvas.save()
    canvas.setShadow(blur: 12.0 * ds, color: rgba(255.0, 20.0, 40.0, 0.95))
    canvas.fillPath(path: needlePath, color: rgba(255.0, 26.0, 44.0))
    canvas.restore()

    // Recessed inner central hub
    canvas.fillCircle(cx: cx, cy: cy, radius: hubR, color: rgba(4.0, 5.0, 8.0))
    canvas.drawRadialGradient(
        cx: cx, cy: cy, radius: hubR,
        colors: [rgba(18.0, 23.0, 32.0, 0.65), rgba(8.0, 10.0, 15.0, 0.94), rgba(3.0, 4.0, 7.0, 1.0)],
        locations: [0.0, 0.66, 1.0]
    )
    drawCockpitNOSOnDial(canvas: canvas, cx: cx, cy: cy, radius: hubR)
    drawMachinedChromeBezel(canvas: canvas, cx: cx, cy: cy, radius: hubR + 2.0 * ds, outerWidth: dMax(1.6, 3.0 * ds), withTopBloom: false, alpha: 1.0)

    // NoneBot slanted sport badge
    let badgeY = cy - 62.0 * ds
    let slash = DashPath()
    slash.moveTo(cx - 50.0 * ds, badgeY - 7.0 * ds)
    slash.lineTo(cx - 38.0 * ds, badgeY - 7.0 * ds)
    slash.lineTo(cx - 44.0 * ds, badgeY + 7.0 * ds)
    slash.lineTo(cx - 56.0 * ds, badgeY + 7.0 * ds)
    slash.close()
    canvas.fillPath(path: slash, color: pal.accentPrimary)
    canvas.drawText(
        text: "NoneBot",
        x: cx - 30.0 * ds, y: badgeY,
        size: dMax(mSp(m, 10.5), 14.0 * ds), weight: DashFontWeight.heavy,
        color: pal.textPrimary, align: DashTextAlign.left, skew: 0.16, kern: 1.2 * ds
    )
    canvas.drawText(
        text: "km/h",
        x: cx, y: cy - 40.0 * ds,
        size: mSp(m, 11.5), weight: DashFontWeight.bold,
        color: pal.textMuted, align: DashTextAlign.center, kern: 1.2 * ds
    )

    // Metallic chrome-gradient Hero Digital Speed
    let speedInt = iMax(0, roundInt(s.speedKmh))
    let speedPt = speedInt >= 100 ? 86.0 : 100.0
    canvas.drawGradientText(
        text: "\(speedInt)",
        x: cx, y: cy + 8.0 * ds,
        size: dMax(mSp(m, 38.0), speedPt * ds),
        colors: [rgba(255.0, 255.0, 255.0), rgba(244.0, 248.0, 255.0), rgba(196.0, 208.0, 226.0)],
        glowColor: rgba(210.0, 228.0, 255.0, 0.26),
        skew: 0.0,
        align: DashTextAlign.center
    )

    // Lower hub slot: when Navigating (`navEase > 0.15`), seamlessly displays Live Power (`W`) <-> Longitudinal `G`
    // because the upper-side Power Dial has swapped to the Map! In Cruise, shows Sport Mode tag.
    let subY = cy + 60.0 * ds
    if navEase > 0.25 {
        let loadStr: String
        let loadCol: DashColor
        if fx.powerMix >= 0.5 {
            let w = s.vehiclePowerWatts ?? fx.lastValidPowerWatts
            let parts = splitPowerValue(w, percentage: s.powerPercentDisplay, compact: false)
            loadStr = "\(parts.value) \(parts.unit)"
            loadCol = w < -35.0 ? pal.accentRegen : (fx.loadOutFrac >= 0.75 ? pal.accentDanger : pal.textSecondary)
        } else {
            let gDisp = dAbs(s.longitudinalG) < 0.025 ? 0.0 : s.longitudinalG
            loadStr = "\(fmtSigned2(gDisp)) G"
            loadCol = gDisp < -0.04 ? pal.accentDanger : pal.textSecondary
        }
        canvas.drawText(
            text: loadStr,
            x: cx, y: subY,
            size: dMax(mSp(m, 13.0), 18.0 * ds), weight: DashFontWeight.heavy,
            color: loadCol, align: DashTextAlign.center, monoDigits: true
        )
    } else {
        let modeText: String
        let modeCol: DashColor
        if fx.loadRegenFrac > 0.04 {
            modeText = fx.powerMix >= 0.5 ? "动能回收" : "减速制动"
            modeCol = fx.powerMix >= 0.5 ? pal.accentRegen : pal.accentDanger
        } else if s.speedKmh > 1.5 {
            modeText = "巡航模式"
            modeCol = pal.textSecondary
        } else {
            modeText = "待命就绪"
            modeCol = pal.textMuted
        }
        canvas.drawText(
            text: modeText,
            x: cx, y: subY,
            size: mSp(m, 13.5), weight: DashFontWeight.heavy,
            color: modeCol, align: DashTextAlign.center, kern: 1.2 * ds
        )
    }

    canvas.restore()
    drawCockpitNOS(canvas: canvas, ctx: ctx, cx: cx, cy: cy, outerR: outerR,
                   start: startDeg, end: endDeg, navigationRect: navigationRect)
}

// DASHX-ANDROID-NATIVE-BEGIN
private func drawCockpitNOS(canvas: NinebotThemeCanvas, ctx: DashThemeContext, cx: Double, cy: Double,
                            outerR: Double, start: Double, end: Double, navigationRect: DashRect?) {
    guard let remaining = ctx.s.nosPercent else { return }
    let percent = iClamp(remaining, 0, 100)
    let m = ctx.metrics
    let radius = outerR + mPx(m, 9)
    let intensity = dClamp(ctx.s.nosGlowIntensity, 0, 2)
    let ink = ctx.s.nosReleasing ? rgba(255, 145, 155) : rgba(202, 165, 255)
    canvas.save()
    defer { canvas.restore() }
    if intensity > 0, let navigationRect {
        let allowed = DashPath()
        allowed.addRect(DashRect(x: 0, y: 0, width: ctx.screen.width, height: ctx.screen.height))
        allowed.addRect(navigationRect)
        canvas.clipPath(path: allowed, evenOdd: true)
    }
    drawNOSProgress(start: start, end: end, gap: nil, percent: percent) { from, to, filled in
        if filled && intensity > 0 {
            canvas.drawArc(cx: cx, cy: cy, radius: radius, startDeg: from, endDeg: to,
                           color: rgba(255, 27, 55, 0.22 * intensity), lineWidth: mLine(m, 17), cap: .round)
            canvas.drawArc(cx: cx, cy: cy, radius: radius, startDeg: from, endDeg: to,
                           color: rgba(255, 41, 68, 0.42 * intensity), lineWidth: mLine(m, 10), cap: .round)
        }
        canvas.drawArc(cx: cx, cy: cy, radius: radius, startDeg: from, endDeg: to,
                       color: filled ? ink : withAlpha(ink, 0.28), lineWidth: mLine(m, 6), cap: .round)
    }
    canvas.drawText(text: "NOS \(percent)%", x: cx, y: cy + outerR * 0.68,
                    size: mSp(m, 19), weight: .heavy, color: ink,
                    align: .center, monoDigits: true)
}

private func drawCockpitNOSOnDial(canvas: NinebotThemeCanvas, cx: Double, cy: Double, radius: Double) {
    if canvas.usesCenterNOSGlow {
        let face = buildAnnularWedgePath(cx: cx, cy: cy, innerR: 0.0, outerR: radius,
                                        startDeg: 0.0, endDeg: 360.0, steps: 64)
        canvas.save()
        canvas.clipPath(path: face)
        canvas.drawNOSBackdrop()
        canvas.restore()
    }
}

private func drawCockpitNOSFlare(canvas: NinebotThemeCanvas, ctx: DashThemeContext,
                                 work: DashRect, clip: DashRect) {
    let intensity = dClamp(ctx.s.nosGlowIntensity, 0, 2)
    guard intensity > 0 else { return }
    let m = ctx.metrics
    let floorY = work.maxY - mHy(m, 116)
    canvas.save()
    defer { canvas.restore() }
    canvas.clipRect(rect: clip)
    canvas.fillLinearGradient(
        rect: DashRect(x: work.minX, y: floorY, width: work.width, height: work.maxY - floorY),
        x1: work.midX, y1: work.maxY, x2: work.midX, y2: floorY,
        colors: [rgba(230, 11, 43, 0.48 * intensity), rgba(202, 4, 29, 0.32 * intensity),
                 rgba(158, 1, 20, 0.10 * intensity), rgba(124, 0, 15, 0)],
        locations: [0, 0.23, 0.68, 1]
    )
    for x in [work.minX + mWx(m, 12), work.maxX - mWx(m, 12)] {
        canvas.drawRadialGradient(
            cx: x, cy: work.maxY - mHy(m, 24), radius: mPx(m, 172),
            colors: [rgba(255, 31, 64, min(1, 0.78 * intensity)), rgba(229, 6, 42, 0.40 * intensity), rgba(176, 0, 19, 0)],
            locations: [0, 0.40, 1]
        )
    }
}
// DASHX-ANDROID-NATIVE-END

private func drawCockpitLowerStacks(
    canvas: NinebotThemeCanvas,
    mainCx: Double,
    mainOuterR: Double,
    footerTop: Double,
    stage: ResponsiveStage,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let s = ctx.s
    let bat = ctx.battery
    let fx = ctx.fx

    let stackTop = stage.midLoadSlot.rect.minY + mHy(m, 6.0)
    let stackBot = footerTop - mHy(m, 8.0)
    let stackH = dMax(64.0, stackBot - stackTop)

    let lMinX = stage.lowerLeftSlot.rect.minX + mWx(m, 6.0)
    let lMaxX = dMax(lMinX + mWx(m, 80.0), dMin(stage.lowerLeftSlot.rect.minX + mWx(m, 198.0), mainCx - mainOuterR - mWx(m, 12.0)))

    let rMaxX = stage.lowerRightSlot.rect.maxX - mWx(m, 6.0)
    let rMinX = dMin(rMaxX - mWx(m, 80.0), dMax(stage.lowerRightSlot.rect.maxX - mWx(m, 198.0), mainCx + mainOuterR + mWx(m, 12.0)))

    let r1LblY = stackTop + stackH * 0.07
    let r1ValY = stackTop + stackH * 0.26
    let div1Y = stackTop + stackH * 0.41
    let r2Y = stackTop + stackH * 0.55
    let div2Y = stackTop + stackH * 0.68
    let r3Y = stackTop + stackH * 0.88

    // === LOWER LEFT STACK ===
    // Spec v3.2: Max/Avg Speed (Row 1) & Trip Distance (Row 2) stay visible, while compact frameless TPMS occupies Row 3!
    let tm = tireVisibility(ctx)
    let hm = 1.0 - tm
    let tripKm = dMax(0.0, s.tripDistanceKm)

    canvas.drawText(text: "极速", x: lMinX, y: r1LblY, size: mSp(m, 12.5), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left)
    canvas.drawText(text: fmt0(dMax(0.0, s.maxSpeedKmh)), x: lMinX, y: r1ValY, size: mSp(m, 24.0), weight: DashFontWeight.heavy, color: pal.textPrimary, align: DashTextAlign.left, monoDigits: true)

    canvas.drawText(text: "均速", x: lMaxX, y: r1LblY, size: mSp(m, 12.5), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.right)
    canvas.drawText(text: fmt0(dMax(0.0, s.avgSpeedKmh)), x: lMaxX, y: r1ValY, size: mSp(m, 24.0), weight: DashFontWeight.heavy, color: pal.textPrimary, align: DashTextAlign.right, monoDigits: true)

    drawChromeDivider(canvas: canvas, x1: lMinX, x2: lMaxX, y: div1Y, m: m)

    canvas.drawText(text: "里程", x: lMinX, y: r2Y, size: mSp(m, 13.0), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left)
    canvas.drawText(text: "\(fmt1(tripKm)) km", x: lMaxX, y: r2Y, size: mSp(m, 19.5), weight: DashFontWeight.heavy, color: pal.textPrimary, align: DashTextAlign.right, monoDigits: true)

    drawChromeDivider(canvas: canvas, x1: lMinX, x2: lMaxX, y: div2Y, m: m)

    if tm > 0.02 {
        let tpRect = DashRect(x: lMinX, y: div2Y + mHy(m, 4.0), width: lMaxX - lMinX, height: dMax(24.0, stackBot - div2Y - mHy(m, 4.0)))
        drawTirePressureWidget(canvas: canvas, rect: tpRect, ctx: ctx, pal: pal)
    }

    if hm > 0.02 {
        if bat.hasData {
            let headingNorm = dRem(dRem(s.headingDegrees, 360.0) + 360.0, 360.0)
            canvas.drawText(text: "航向", x: lMinX, y: r3Y, size: mSp(m, 13.0), weight: DashFontWeight.bold, color: withAlpha(pal.textMuted, hm), align: DashTextAlign.left)
            canvas.drawText(text: "\(s.compassLabel) \(fmtDeg3(headingNorm))°", x: lMaxX, y: r3Y, size: mSp(m, 18.5), weight: DashFontWeight.heavy, color: withAlpha(pal.textPrimary, hm), align: DashTextAlign.right, monoDigits: true)
        } else {
            canvas.drawText(text: "定位", x: lMinX, y: r3Y, size: mSp(m, 13.0), weight: DashFontWeight.bold, color: withAlpha(pal.textMuted, hm), align: DashTextAlign.left)
            let gpsVal = !s.hasGPSFix ? "搜索中" : (s.gpsAccuracyMeters > 0 ? "±\(fmt0(s.gpsAccuracyMeters)) m" : "实时")
            canvas.drawText(text: gpsVal, x: lMaxX, y: r3Y, size: mSp(m, 18.5), weight: DashFontWeight.heavy, color: withAlpha(s.hasGPSFix ? pal.accentRegen : pal.accentWarn, hm), align: DashTextAlign.right, monoDigits: true)
        }
    }

    // === LOWER RIGHT STACK ===
    // NEVER leaks 99% phone battery when vehicle battery is absent! Always renders `73.9V` when present!
    if bat.hasData {
        var lowBat = false
        if let p = bat.percent {
            lowBat = p <= 20
        }
        let col1Val = bat.percent != nil ? bat.percentText : (bat.voltageText ?? "--")
        let col1Col = lowBat ? pal.accentDanger : pal.textPrimary
        canvas.drawText(text: bat.tag, x: rMinX, y: r1LblY, size: mSp(m, 12.5), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left)
        canvas.drawText(text: col1Val, x: rMinX, y: r1ValY, size: mSp(m, 25.0), weight: DashFontWeight.heavy, color: col1Col, align: DashTextAlign.left, monoDigits: true)

        let col2Lbl: String
        let col2Val: String
        if let vt = bat.voltageText {
            if bat.percent != nil {
                col2Lbl = "电压"
                col2Val = vt
            } else {
                col2Lbl = "状态"
                col2Val = "在线"
            }
        } else {
            col2Lbl = "状态"
            col2Val = lowBat ? "偏低" : "充足"
        }
        canvas.drawText(text: col2Lbl, x: rMaxX, y: r1LblY, size: mSp(m, 12.5), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.right)
        canvas.drawText(text: col2Val, x: rMaxX, y: r1ValY, size: mSp(m, 21.0), weight: DashFontWeight.heavy, color: pal.textSecondary, align: DashTextAlign.right, monoDigits: true)
    } else {
        let headingNorm = dRem(dRem(s.headingDegrees, 360.0) + 360.0, 360.0)
        canvas.drawText(text: "航向", x: rMinX, y: r1LblY, size: mSp(m, 12.5), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left)
        canvas.drawText(text: s.compassLabel, x: rMinX, y: r1ValY, size: mSp(m, 25.0), weight: DashFontWeight.heavy, color: pal.textPrimary, align: DashTextAlign.left)
        canvas.drawText(text: "方位", x: rMaxX, y: r1LblY, size: mSp(m, 12.5), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.right)
        canvas.drawText(text: "\(fmtDeg3(headingNorm))°", x: rMaxX, y: r1ValY, size: mSp(m, 23.0), weight: DashFontWeight.heavy, color: pal.textSecondary, align: DashTextAlign.right, monoDigits: true)
    }

    drawChromeDivider(canvas: canvas, x1: rMinX, x2: rMaxX, y: div1Y, m: m)

    // Row 2: Range <-> Speed Scale (zero forbidden Altitude!)
    if let rng = s.vehicleRangeKm {
        canvas.drawText(text: "续航", x: rMinX, y: r2Y, size: mSp(m, 13.0), weight: DashFontWeight.bold, color: rgba(242.0, 104.0, 118.0), align: DashTextAlign.left)
        canvas.drawText(text: "\(fmt1(rng)) km", x: rMaxX, y: r2Y, size: mSp(m, 19.5), weight: DashFontWeight.heavy, color: rgba(255.0, 96.0, 112.0), align: DashTextAlign.right, monoDigits: true)
    } else {
        canvas.drawText(text: "量程", x: rMinX, y: r2Y, size: mSp(m, 13.0), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left)
        canvas.drawText(text: "\(fmt0(dMax(s.minimumReactiveSpeedScale, s.maxScaleKmh))) km/h", x: rMaxX, y: r2Y, size: mSp(m, 19.5), weight: DashFontWeight.heavy, color: pal.textPrimary, align: DashTextAlign.right, monoDigits: true)
    }

    drawChromeDivider(canvas: canvas, x1: rMinX, x2: rMaxX, y: div2Y, m: m)

    // Row 3: Peak Power (`1200 W` integer watts!) <-> Peak G
    let pkVal: String
    if fx.powerMix >= 0.5 {
        let bestW = dMax(s.peakPowerWatts, dMax(0.0, s.vehiclePowerWatts ?? fx.lastValidPowerWatts))
        pkVal = "\(roundInt(bestW)) W"
    } else {
        pkVal = "\(fmt2(fx.gPeak)) G"
    }
    canvas.drawText(text: "峰值", x: rMinX, y: r3Y, size: mSp(m, 13.0), weight: DashFontWeight.bold, color: pal.textMuted, align: DashTextAlign.left)
    canvas.drawText(text: pkVal, x: rMaxX, y: r3Y, size: mSp(m, 19.5), weight: DashFontWeight.heavy, color: rgba(255.0, 76.0, 92.0), align: DashTextAlign.right, monoDigits: true)
}

private func drawCockpitBottomBar(
    canvas: NinebotThemeCanvas,
    footerTop: Double,
    stage: ResponsiveStage,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    let m = ctx.metrics
    let s = ctx.s
    let x0 = stage.lowerLeftSlot.rect.minX
    let x1 = stage.lowerRightSlot.rect.maxX
    let spanW = dMax(140.0, x1 - x0)
    let barRect = DashRect(x: x0 - mWx(m, 12.0), y: footerTop, width: spanW + mWx(m, 24.0), height: stage.workRect.maxY - footerTop)

    canvas.fillLinearGradient(
        rect: barRect,
        x1: barRect.midX, y1: barRect.minY, x2: barRect.midX, y2: barRect.maxY,
        colors: [rgba(22.0, 26.0, 35.0), rgba(10.0, 12.0, 17.0), rgba(3.0, 4.0, 6.0)],
        locations: [0.0, 0.22, 1.0]
    )
    if canvas.usesCenterNOSGlow {
        canvas.save()
        canvas.clipRect(rect: barRect)
        canvas.drawNOSBackdrop()
        canvas.restore()
    } else {
        drawCockpitNOSFlare(canvas: canvas, ctx: ctx, work: stage.workRect, clip: barRect)
    }
    canvas.fillLinearGradient(
        rect: DashRect(x: x0, y: footerTop - 1.0, width: spanW, height: mLine(m, 2.4)),
        x1: x0, y1: footerTop, x2: x1, y2: footerTop,
        colors: [
            rgba(86.0, 96.0, 114.0, 0.16),
            rgba(196.0, 208.0, 228.0, 0.72),
            rgba(250.0, 252.0, 255.0, 0.96),
            rgba(196.0, 208.0, 228.0, 0.72),
            rgba(86.0, 96.0, 114.0, 0.16)
        ],
        locations: [0.0, 0.24, 0.50, 0.76, 1.0]
    )

    let barY = barRect.midY + mHy(m, 1.0)
    let src = sourceIndicator(s: s, darkStyle: true)
    canvas.fillCircle(cx: x0 + mWx(m, 10.0), cy: barY, radius: mPx(m, 4.0), color: src.color)
    canvas.drawText(text: src.label, x: x0 + mWx(m, 22.0), y: barY, size: mSp(m, 13.5), weight: DashFontWeight.bold, color: pal.textSecondary, align: DashTextAlign.left, monoDigits: true)

    // Mandatory Current Time (`HH:mm`) centered in bottom bar
    let midX = x0 + spanW * 0.50
    canvas.drawText(
        text: s.formattedDuration,
        x: midX, y: barY,
        size: mSp(m, 23.0), weight: DashFontWeight.heavy,
        color: pal.textPrimary, align: DashTextAlign.center, monoDigits: true,
        glowColor: rgba(210.0, 226.0, 255.0, 0.18)
    )

    canvas.drawText(
        text: "NoneBot SPORT",
        x: x1 - mWx(m, 6.0), y: barY,
        size: mSp(m, 12.5), weight: DashFontWeight.bold,
        color: pal.textMuted, align: DashTextAlign.right
    )
}
