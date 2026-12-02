// Adapted from zyfzsi/NinebotDash v1.6.0, commit 4ed3b90.
// Original source: https://github.com/zyfzsi/NinebotDash
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

// DASHX-ANDROID-NATIVE-BEGIN
private func nosAccent(ctx: DashThemeContext, light: Bool) -> DashColor {
    if ctx.s.nosReleasing {
        return light ? rgba(167, 20, 47) : rgba(255, 106, 137)
    }
    return light ? rgba(91, 49, 166) : rgba(202, 165, 255)
}

private func drawNOSLabel(canvas: NinebotThemeCanvas, percent: Int, x: Double, y: Double,
                          ctx: DashThemeContext, accent: DashColor, align: DashTextAlign) {
    canvas.drawText(text: "NOS \(percent)%", x: x, y: y,
                    size: mSp(ctx.metrics, 13.5), weight: .heavy,
                    color: accent, align: align, monoDigits: true)
}

func drawNOSArc(canvas: NinebotThemeCanvas, ctx: DashThemeContext,
                cx: Double, cy: Double, radius: Double, start: Double, end: Double,
                labelX: Double, labelY: Double, gap: ClosedRange<Double>? = nil,
                strokeWidth: Double = 3.2) {
    guard let remaining = ctx.s.nosPercent else { return }
    let percent = iClamp(remaining, 0, 100)
    let accent = nosAccent(ctx: ctx, light: false)
    let line = mLine(ctx.metrics, strokeWidth)
    drawNOSProgress(start: start, end: end, gap: gap, percent: percent) { from, to, filled in
        canvas.drawArc(cx: cx, cy: cy, radius: radius, startDeg: from, endDeg: to,
                       color: filled ? accent : withAlpha(accent, 0.28), lineWidth: line, cap: .round)
    }
    drawNOSLabel(canvas: canvas, percent: percent, x: labelX, y: labelY,
                 ctx: ctx, accent: accent, align: .center)
}

func drawNOSProgress(start: Double, end: Double, gap: ClosedRange<Double>?, percent: Int,
                     draw: (_ from: Double, _ to: Double, _ filled: Bool) -> Void) {
    let spans = gap.map { [start...$0.lowerBound, $0.upperBound...end] } ?? [start...end]
    let length = spans.reduce(0.0) { $0 + $1.upperBound - $1.lowerBound }
    var fill = length * Double(percent) / 100
    for span in spans {
        draw(span.lowerBound, span.upperBound, false)
        let covered = min(fill, span.upperBound - span.lowerBound)
        if covered > 0 {
            draw(span.lowerBound, span.lowerBound + covered, true)
            fill -= covered
        }
    }
}

func drawNOSTrack(canvas: NinebotThemeCanvas, ctx: DashThemeContext, x1: Double, y1: Double,
                  x2: Double, y2: Double, labelX: Double, labelY: Double,
                  align: DashTextAlign = .center, light: Bool = false) {
    guard let remaining = ctx.s.nosPercent else { return }
    let percent = iClamp(remaining, 0, 100)
    let accent = nosAccent(ctx: ctx, light: light)
    let line = mLine(ctx.metrics, 3.2)
    canvas.drawLine(x1: x1, y1: y1, x2: x2, y2: y2,
                    color: withAlpha(accent, 0.28), width: line, cap: .round)
    if percent > 0 {
        let fill = Double(percent) / 100
        canvas.drawLine(x1: x1, y1: y1, x2: dLerp(x1, x2, fill), y2: dLerp(y1, y2, fill),
                        color: accent, width: line, cap: .round)
    }
    drawNOSLabel(canvas: canvas, percent: percent, x: labelX, y: labelY,
                 ctx: ctx, accent: accent, align: align)
}

func hasPriorityTirePressure(_ ctx: DashThemeContext) -> Bool {
    ctx.s.tires.hasSamples
}

func tireVisibility(_ ctx: DashThemeContext) -> Double {
    hasPriorityTirePressure(ctx) ? 1 : 0
}

/// Uses each theme's reserved slot. Both units remain visible in short or narrow slots.
func drawTirePressureWidget(canvas: NinebotThemeCanvas, rect: DashRect, ctx: DashThemeContext,
                            pal: DashThemePalette) {
    guard hasPriorityTirePressure(ctx), rect.width >= 56, rect.height >= 14 else { return }
    let m = ctx.metrics
    let inline = rect.width >= mWx(m, 204) || rect.height < mHy(m, 34)
    let gap = inline ? mWx(m, 8) : mHy(m, 2)
    let width = inline ? (rect.width - gap) / 2 : rect.width
    let height = inline ? rect.height : (rect.height - gap) / 2
    let readings = ctx.s.tires

    canvas.save()
    defer { canvas.restore() }
    canvas.clipRect(rect: rect)
    for (index, wheel) in [
        ("F", readings.frontPressureBar, readings.frontTemperatureC),
        ("R", readings.rearPressureBar, readings.rearTemperatureC)
    ].enumerated() {
        let x = rect.x + (inline ? Double(index) * (width + gap) : 0)
        let y = rect.y + (inline ? 0 : Double(index) * (height + gap))
        let s = dMin(1, dMin(width / mWx(m, 104), height / mHy(m, 18)))
        let layoutWidth = dMin(width, mWx(m, 128) * s)
        let unit = layoutWidth / 104
        let cy = y + height / 2
        let severity = StockTires.alertLevel(pressureBar: wheel.1, temperatureC: wheel.2)
        let temperatureSeverity = StockTires.alertLevel(pressureBar: nil, temperatureC: wheel.2)
        let alert = tirePressureAlertColor(severity, palette: pal, normal: pal.accentPrimary)
        let pressure = wheel.1.map(fmt1) ?? "—"
        let temperature = (wheel.2.map(fmt0) ?? "—") + "°C"

        canvas.fillCircle(cx: x + unit * 3, cy: cy, radius: mPx(m, 2.5) * s, color: alert)
        canvas.drawText(text: wheel.0, x: x + unit * 8, y: cy,
                        size: mSp(m, 13) * s, weight: .heavy, color: pal.textPrimary, align: .left)
        canvas.drawText(text: pressure, x: x + unit * 47, y: cy,
                        size: mSp(m, 17) * s, weight: .heavy,
                        color: wheel.1 == nil || severity == 0 ? pal.textPrimary : alert,
                        align: .right, monoDigits: true)
        canvas.drawText(text: "bar", x: x + unit * 50, y: cy + mHy(m, 1) * s,
                        size: mSp(m, 11) * s, weight: .bold, color: pal.textSecondary, align: .left)
        canvas.drawText(text: temperature, x: x + layoutWidth, y: cy,
                        size: mSp(m, temperature.count > 4 ? 11.5 : 13) * s, weight: .bold,
                        color: tirePressureAlertColor(temperatureSeverity, palette: pal, normal: pal.textSecondary),
                        align: .right, monoDigits: true)
    }
}

private func tirePressureAlertColor(_ severity: Int, palette: DashThemePalette, normal: DashColor) -> DashColor {
    switch severity {
    case 2: return palette.accentDanger
    case 1: return palette.accentWarn
    default: return normal
    }
}
// DASHX-ANDROID-NATIVE-END

// MARK: - Standard Pluggable Widgets & Dual-Mode Slot Resolvers
//
// Standardizes:
//   1) `MetricKind` & `resolveMetricSlot`: Spec §5.1 BLE <-> GPS-only slot resolution (zero Altitude/Duration/Gears).
//   2) `drawSharedLoadReadoutWidget`: Spec §5.3 shared Integer-Watt Power <-> Longitudinal G-Force crossfade readout.
//   3) `drawCruiseWingWidget`: Borderless cruise telemetry wing for `stage.upperAltSlot` when navigation is hidden.

enum MetricKind: String, Equatable, Sendable {
    case tripDistance
    case maxSpeed
    case avgSpeed
    case vehicleBattery
    case batteryVoltage
    case vehicleRange
    case peakPower
    case rideDuration
    case sourceStatus
    case compassHeading
    case phoneBattery
}

struct ResolvedMetricSlot: Equatable, Sendable {
    let kind: MetricKind
    let label: String
    let value: String
    let unit: String
    let color: DashColor
    let isPlaceholder: Bool
}

func formatSingleMetric(
    kind: MetricKind,
    ctx: DashThemeContext,
    pal: DashThemePalette
) -> ResolvedMetricSlot {
    let s = ctx.s
    let bat = ctx.battery
    if kind == MetricKind.tripDistance {
        let km = dMax(0.0, s.tripDistanceKm)
        let valStr = km >= 100.0 ? fmt1(km) : fmt1(km)
        return ResolvedMetricSlot(kind: kind, label: "里程", value: valStr, unit: "km", color: pal.textPrimary, isPlaceholder: false)
    } else if kind == MetricKind.maxSpeed {
        return ResolvedMetricSlot(kind: kind, label: "极速", value: fmt1(dMax(0.0, s.maxSpeedKmh)), unit: "km/h", color: pal.accentWarn, isPlaceholder: false)
    } else if kind == MetricKind.avgSpeed {
        return ResolvedMetricSlot(kind: kind, label: "均速", value: fmt1(dMax(0.0, s.avgSpeedKmh)), unit: "km/h", color: pal.accentSecondary, isPlaceholder: false)
    } else if kind == MetricKind.vehicleBattery {
        if let pct = bat.percent {
            let col = pct <= 15 ? pal.accentDanger : (pct <= 28 ? pal.accentWarn : pal.accentRegen)
            return ResolvedMetricSlot(kind: kind, label: bat.tag, value: "\(pct)", unit: "%", color: col, isPlaceholder: false)
        } else {
            if let vt = bat.voltageText {
                return ResolvedMetricSlot(kind: kind, label: "电压", value: vt, unit: "", color: pal.accentPrimary, isPlaceholder: false)
            } else {
                return ResolvedMetricSlot(kind: kind, label: "电量", value: "--", unit: "", color: pal.textMuted, isPlaceholder: true)
            }
        }
    } else if kind == MetricKind.batteryVoltage {
        if let v = bat.voltageVolts {
            return ResolvedMetricSlot(kind: kind, label: "电压", value: fmt1(v), unit: "V", color: pal.accentPrimary, isPlaceholder: false)
        } else {
            return ResolvedMetricSlot(kind: kind, label: "电压", value: "--", unit: "", color: pal.textMuted, isPlaceholder: true)
        }
    } else if kind == MetricKind.vehicleRange {
        if let rng = s.vehicleRangeKm {
            return ResolvedMetricSlot(kind: kind, label: "续航", value: fmt1(dMax(0.0, rng)), unit: "km", color: pal.textPrimary, isPlaceholder: false)
        } else {
            return ResolvedMetricSlot(kind: kind, label: "续航", value: "--", unit: "", color: pal.textMuted, isPlaceholder: true)
        }
    } else if kind == MetricKind.peakPower {
        let pk = dMax(s.peakPowerWatts, dMax(0.0, s.vehiclePowerWatts ?? 0.0))
        if pk >= 15.0 {
            return ResolvedMetricSlot(kind: kind, label: "峰值功率", value: "\(roundInt(pk))", unit: "W", color: pal.accentWarn, isPlaceholder: false)
        } else {
            return ResolvedMetricSlot(kind: kind, label: "峰值功率", value: "--", unit: "", color: pal.textMuted, isPlaceholder: true)
        }
    } else if kind == MetricKind.rideDuration {
        return ResolvedMetricSlot(kind: kind, label: s.rideDurationLabel, value: s.formattedDuration, unit: "", color: pal.textPrimary, isPlaceholder: false)
    } else if kind == MetricKind.sourceStatus {
        let info = sourceIndicator(s: s, darkStyle: pal.isDark)
        return ResolvedMetricSlot(kind: kind, label: "信号", value: info.label, unit: "", color: info.color, isPlaceholder: false)
    } else if kind == MetricKind.phoneBattery {
        if s.batteryLevel >= 0.0 {
            let ph = iClamp(roundInt(s.batteryLevel * 100.0), 0, 100)
            let col = ph <= 20 ? pal.accentWarn : pal.accentRegen
            return ResolvedMetricSlot(kind: kind, label: "手机电量", value: "\(ph)", unit: "%", color: col, isPlaceholder: false)
        } else {
            return ResolvedMetricSlot(kind: kind, label: "手机电量", value: "--", unit: "", color: pal.textMuted, isPlaceholder: true)
        }
    } else {
        let deg = iMax(0, roundInt(s.headingDegrees)) % 360
        return ResolvedMetricSlot(kind: kind, label: "航向", value: "\(s.compassLabel) \(deg)°", unit: "", color: pal.textSecondary, isPlaceholder: false)
    }
}

/// Resolves a telemetry slot strictly obeying Spec §5.1:
/// - In BLE mode (`signals.hasBLEMode`): keeps `blePrimary` steady (even if temporarily `--`) so layout never jumps mid-ride,
///   unless `blePrimary` is battery/voltage and a non-BLE battery source (e.g. Xiaoha/BMS) is already providing data.
/// - In GPS-only mode (`!signals.hasBLEMode`): cleanly falls back to `gpsFallback` if `blePrimary` has no data.
func resolveMetricSlot(
    blePrimary: MetricKind,
    gpsFallback: MetricKind,
    ctx: DashThemeContext,
    pal: DashThemePalette
) -> ResolvedMetricSlot {
    let primaryItem = formatSingleMetric(kind: blePrimary, ctx: ctx, pal: pal)
    if !primaryItem.isPlaceholder {
        return primaryItem
    }
    if ctx.signals.hasBLEMode {
        return primaryItem
    }
    return formatSingleMetric(kind: gpsFallback, ctx: ctx, pal: pal)
}

/// Pluggable shared Motor Power (`W`) <-> Longitudinal G-Force (`G`) crossfade readout widget (Spec §5.3).
func drawSharedLoadReadoutWidget(
    canvas: NinebotThemeCanvas,
    slot: SlotPlacement,
    ctx: DashThemeContext,
    pal: DashThemePalette,
    skew: Double,
    showSubtitle: Bool
) {
    guard slot.isVisible else { return }
    let r = slot.rect
    let a = dClamp(slot.alpha, 0.0, 1.0)
    let m = ctx.metrics
    let pm = dClamp(ctx.fx.powerMix, 0.0, 1.0) * a
    let gm = dClamp(1.0 - ctx.fx.powerMix, 0.0, 1.0) * a

    let isRegen = ctx.fx.loadRegenFrac > 0.02 && ctx.fx.loadRegenFrac >= ctx.fx.loadOutFrac
    let fill = isRegen ? ctx.fx.loadRegenFrac : ctx.fx.loadOutFrac
    let redHot = isRegen ? 0.0 : dClamp((fill - 0.72) / 0.28, 0.0, 1.0)

    if pm > 0.02 {
        let w = ctx.s.vehiclePowerWatts ?? ctx.fx.lastValidPowerWatts
        let parts = splitPowerValue(w, percentage: ctx.s.powerPercentDisplay, compact: false)
        let valColor = w < -40.0
            ? lightenColor(pal.accentRegen, 0.22)
            : mixColor(mixColor(pal.textPrimary, pal.accentWarn, dClamp((fill - 0.48) / 0.30, 0.0, 1.0)), pal.accentDanger, redHot)
        let glowCol = w < -40.0 ? pal.accentRegen : mixColor(pal.accentPrimary, pal.accentDanger, redHot)

        let isWide = parts.value.count >= 4
        let fontSz = mSp(m, isWide ? 48.0 : 54.0) * slot.scale
        let unitSz = mSp(m, 19.0) * slot.scale
        let anchorX = r.midX + (isWide ? mPx(m, 38.0) : mPx(m, 26.0))
        let valY = showSubtitle ? (r.y + r.height * 0.42) : r.midY

        canvas.drawText(
            text: parts.value,
            x: anchorX,
            y: valY,
            size: fontSz,
            weight: DashFontWeight.heavy,
            color: withAlpha(valColor, pm),
            align: DashTextAlign.right,
            monoDigits: true,
            glowColor: withAlpha(glowCol, 0.38 * pm),
            skew: skew,
            kern: -1.0
        )
        canvas.drawText(
            text: parts.unit,
            x: anchorX + mPx(m, 7.0),
            y: valY + fontSz * 0.16,
            size: unitSz,
            weight: DashFontWeight.bold,
            color: withAlpha(pal.textSecondary, pm),
            align: DashTextAlign.left,
            skew: skew * 0.7
        )

        if showSubtitle {
            let peakW = roundInt(dMax(ctx.s.peakPowerWatts, dMax(0.0, w)))
            let subText = w < -40.0 ? "动能回收" : (peakW >= 50 ? "实时功率 · 峰值 \(peakW)W" : "实时功率")
            canvas.drawText(
                text: subText,
                x: r.midX,
                y: r.maxY - mPx(m, 8.0),
                size: mSp(m, 13.0),
                weight: DashFontWeight.bold,
                color: withAlpha(pal.textMuted, pm),
                align: DashTextAlign.center,
                monoDigits: true
            )
        }
    }

    if gm > 0.02 {
        let g = ctx.s.longitudinalG
        let gText = dAbs(g) < 0.03 ? "0.00" : fmtSigned2(g)
        let gColor = g < -0.04
            ? lightenColor(pal.accentDanger, 0.20)
            : mixColor(pal.textPrimary, pal.accentWarn, dClamp((fill - 0.5) / 0.5, 0.0, 1.0))
        let gGlow = g < -0.04 ? pal.accentDanger : pal.accentPrimary
        let fontSz = mSp(m, 46.0) * slot.scale
        let unitSz = mSp(m, 19.0) * slot.scale
        let anchorX = r.midX + mPx(m, 34.0)
        let valY = showSubtitle ? (r.y + r.height * 0.42) : r.midY

        canvas.drawText(
            text: gText,
            x: anchorX,
            y: valY,
            size: fontSz,
            weight: DashFontWeight.heavy,
            color: withAlpha(gColor, gm),
            align: DashTextAlign.right,
            monoDigits: true,
            glowColor: withAlpha(gGlow, 0.36 * gm),
            skew: skew,
            kern: -0.8
        )
        canvas.drawText(
            text: "G",
            x: anchorX + mPx(m, 7.0),
            y: valY + fontSz * 0.16,
            size: unitSz,
            weight: DashFontWeight.bold,
            color: withAlpha(pal.textSecondary, gm),
            align: DashTextAlign.left,
            skew: skew * 0.7
        )

        if showSubtitle {
            let gSub = g < -0.04
                ? "减速制动 · 峰值 \(fmt2(ctx.fx.gPeak))G"
                : (ctx.fx.gPeak >= 0.05 ? "纵向加速 · 峰值 \(fmt2(ctx.fx.gPeak))G" : "纵向加速度")
            canvas.drawText(
                text: gSub,
                x: r.midX,
                y: r.maxY - mPx(m, 8.0),
                size: mSp(m, 13.0),
                weight: DashFontWeight.bold,
                color: withAlpha(pal.textMuted, gm),
                align: DashTextAlign.center,
                monoDigits: true
            )
        }
    }
}

/// Pluggable Cruise Telemetry Wing for `stage.upperAltSlot` when navigation is inactive (`navMix -> 0`).
/// Displays live telemetry source badge, compass heading tape, and a smooth 60-sample velocity trend ribbon.
func drawCruiseWingWidget(
    canvas: NinebotThemeCanvas,
    slot: SlotPlacement,
    ctx: DashThemeContext,
    pal: DashThemePalette
) {
    guard slot.isVisible else { return }
    let box = slot.rect
    let a = dClamp(slot.alpha, 0.0, 1.0)
    let m = ctx.metrics
    let s = ctx.s

    let accent = pal.accentPrimary
    let topTickY = box.y + mPx(m, 4.0)
    canvas.drawLine(
        x1: box.x,
        y1: topTickY,
        x2: box.x + box.width * 0.36,
        y2: topTickY,
        color: withAlpha(accent, 0.55 * a),
        width: mLine(m, 2.0),
        cap: DashLineCap.round
    )

    // 1. Live Telemetry Source Indicator
    let src = sourceIndicator(s: s, darkStyle: pal.isDark)
    let row1Y = box.y + box.height * 0.16
    canvas.fillCircle(cx: box.x + mPx(m, 6.0), cy: row1Y, radius: mPx(m, 4.2), color: withAlpha(src.color, a))
    canvas.drawText(
        text: src.label,
        x: box.x + mPx(m, 17.0),
        y: row1Y,
        size: mSp(m, 14.0),
        weight: DashFontWeight.bold,
        color: withAlpha(pal.textSecondary, a),
        align: DashTextAlign.left,
        monoDigits: true
    )

    // 2. Crisp Heading & Compass Readout
    let deg = iMax(0, roundInt(s.headingDegrees)) % 360
    let headY = box.y + box.height * 0.39
    canvas.drawText(
        text: s.compassLabel,
        x: box.x,
        y: headY,
        size: mSp(m, 28.0),
        weight: DashFontWeight.heavy,
        color: withAlpha(pal.textPrimary, a),
        align: DashTextAlign.left,
        glowColor: withAlpha(accent, 0.25 * a)
    )
    canvas.drawText(
        text: "\(fmtDeg3(toDouble(deg)))°",
        x: box.maxX,
        y: headY + mPx(m, 2.0),
        size: mSp(m, 20.0),
        weight: DashFontWeight.heavy,
        color: withAlpha(accent, a),
        align: DashTextAlign.right,
        monoDigits: true
    )

    // Subtle compass ruler ticks
    let rulerY = box.y + box.height * 0.54
    let ticks = 9
    let fracShift = dRem(dMax(0.0, s.headingDegrees), 15.0) / 15.0
    for i in 0..<ticks {
        let u = (toDouble(i) + 0.5 - fracShift * 0.5) / toDouble(ticks)
        if u >= 0.02 && u <= 0.98 {
            let tx = box.x + box.width * u
            let isCenter = (i == ticks / 2)
            let th = isCenter ? mPx(m, 8.0) : mPx(m, 4.5)
            let col = isCenter ? withAlpha(accent, 0.90 * a) : withAlpha(pal.textMuted, 0.36 * a)
            canvas.drawLine(x1: tx, y1: rulerY - th * 0.5, x2: tx, y2: rulerY + th * 0.5, color: col, width: mLine(m, isCenter ? 2.2 : 1.5), cap: DashLineCap.round)
        }
    }

    // 3. Velocity Trend Sparkline Wave (low-priority gap filler per Spec §3.1, only mounted when Nav is hidden!)
    let chartTop = box.y + box.height * 0.65
    let chartBot = box.maxY - mPx(m, 18.0)
    let chartH = dMax(18.0, chartBot - chartTop)
    canvas.drawLine(
        x1: box.x, y1: chartBot,
        x2: box.maxX, y2: chartBot,
        color: withAlpha(pal.trackFill, 0.90 * a),
        width: mLine(m, 1.6),
        cap: DashLineCap.round
    )

    let hist = s.speedHistory
    let count = hist.count
    let maxS = dMax(s.minimumReactiveSpeedScale, s.maxScaleKmh)
    if count >= 2 {
        let spark = DashPath()
        let fillPath = DashPath()
        var lastX = box.x
        var lastY = chartBot
        for idx in 0..<count {
            let u = toDouble(idx) / toDouble(count - 1)
            let x = box.x + box.width * u
            let vFrac = dClamp(hist[idx] / maxS, 0.0, 1.0)
            let y = chartBot - chartH * vFrac
            if idx == 0 {
                spark.moveTo(x, y)
                fillPath.moveTo(x, chartBot)
                fillPath.lineTo(x, y)
            } else {
                spark.lineTo(x, y)
                fillPath.lineTo(x, y)
            }
            lastX = x
            lastY = y
        }
        fillPath.lineTo(lastX, chartBot)
        fillPath.close()

        canvas.save()
        canvas.clipPath(path: fillPath, evenOdd: false)
        canvas.fillLinearGradient(
            rect: DashRect(x: box.x, y: chartTop, width: box.width, height: chartH + 2.0),
            x1: box.midX, y1: chartTop, x2: box.midX, y2: chartBot,
            colors: [withAlpha(accent, 0.28 * a), withAlpha(accent, 0.0)],
            locations: [0.0, 1.0]
        )
        canvas.restore()

        canvas.strokePath(
            path: spark,
            color: withAlpha(accent, 0.90 * a),
            lineWidth: mLine(m, 2.2),
            cap: DashLineCap.round,
            join: DashLineJoin.round,
            dash: nil
        )
        canvas.fillCircle(cx: lastX, cy: lastY, radius: mPx(m, 3.0), color: rgba(255.0, 255.0, 255.0, a))
    }

    canvas.drawText(
        text: "速度趋势",
        x: box.x,
        y: box.maxY - mPx(m, 4.0),
        size: mSp(m, 12.0),
        weight: DashFontWeight.bold,
        color: withAlpha(pal.textMuted, 0.85 * a),
        align: DashTextAlign.left
    )
}

// DASHX-ANDROID-NATIVE-BEGIN
func drawNavViewportWidget(canvas: NinebotThemeCanvas, slot: SlotPlacement, slideOffsetX: Double) {
    guard slot.isVisible else { return }
    let rect = DashRect(x: slot.rect.x + slideOffsetX, y: slot.rect.y,
                        width: slot.rect.width, height: slot.rect.height)
    canvas.drawNavigation(in: rect, alpha: slot.alpha)
}
// DASHX-ANDROID-NATIVE-END
