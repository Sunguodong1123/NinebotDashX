import Foundation

extension DownloadedVectorTheme {
    func makePaths() -> [DashPath] {
        paths.map { commands in
            let path = DashPath()
            for command in commands {
                switch command {
                case let .move(x, y): path.moveTo(x, y)
                case let .line(x, y): path.lineTo(x, y)
                case let .quad(cx, cy, x, y): path.quadTo(cx, cy, x, y)
                case .close: path.close()
                }
            }
            return path
        }
    }

    func draw(id: String, on canvas: NinebotThemeCanvas, paths: [DashPath], powerFX: PowerFXState,
              reactiveFX: ReactiveThemeState, telemetry: NinebotThemeTelemetry) {
        let context = beginReactiveThemeFrame(themeKey: id, canvas: canvas, state: reactiveFX, powerFX: powerFX, s: telemetry)
        let stage = resolveResponsiveStage(ctx: context, policy: .swapUpperLeftWidget)
        let work = stage.workRect
        let lowerCard = context.screen.floatingAnchor == .bottomLeft || context.screen.floatingAnchor == .bottomRight
        let left = lowerCard ? stage.lowerLeftSlot.rect.minX : work.minX
        let right = lowerCard ? stage.lowerRightSlot.rect.maxX : work.maxX
        let sx = (right - left) / 848
        let sy = work.height / 432
        guard sx > 0, sy > 0 else { return }

        canvas.fillRect(rect: DashRect(x: 0, y: 0, width: context.screen.width, height: context.screen.height),
                        color: rgba(0, 0, 0))
        canvas.save()
        defer { canvas.restore() }
        let frame = DrawFrame(canvas: canvas, paths: paths, context: context, stage: stage, left: left, scaleX: sx)
        if schema == 3 {
            canvas.save()
            canvas.clipRect(rect: DashRect(x: 0, y: context.screen.topInset, width: context.screen.width,
                                           height: context.screen.height - context.screen.topInset))
            canvas.scale(sx: context.screen.width / 848, sy: context.screen.height / 480)
            for op in background { frame.draw(op) }
            canvas.restore()
        }
        canvas.clipOutKeepouts()
        if schema == 2 && !canvas.hasWallpaper {
            canvas.save()
            canvas.scale(sx: context.screen.width / 848, sy: context.screen.height / 480)
            for op in background { frame.draw(op) }
            canvas.restore()
        }
        if schema == 2 { canvas.drawNOSBackdrop() }
        canvas.save()
        canvas.translate(dx: left, dy: work.y - 48 * sy)
        canvas.scale(sx: sx, sy: sy)
        for op in layers { frame.draw(op) }
        canvas.restore()
        if let navigationFrame, stage.navSlot.isVisible {
            let rect = DashRect(x: navigationFrame.minX + stage.navSlideOffsetX, y: navigationFrame.minY,
                                width: navigationFrame.width, height: navigationFrame.height)
            canvas.drawNavigation(in: rect, alpha: stage.navSlot.alpha)
        } else if navigation && navigationFrame == nil {
            drawNavViewportWidget(canvas: canvas, slot: stage.navSlot, slideOffsetX: stage.navSlideOffsetX)
        }
    }
}

private extension DownloadedVectorTheme.Color {
    var ink: DashColor { rgba(red, green, blue, alpha) }
}

private extension DownloadedVectorTheme.Alignment {
    var textAlignment: DashTextAlign {
        switch self {
        case .left: return .left
        case .center: return .center
        case .right: return .right
        }
    }
}

private struct DrawFrame {
    let canvas: NinebotThemeCanvas
    let paths: [DashPath]
    let context: DashThemeContext
    let stage: ResponsiveStage
    let left: Double
    let scaleX: Double

    private var validSpeed: Bool {
        let s = context.s
        return s.isSimulated || s.telemetrySource == .demo
            || (s.telemetrySource == .gpsIMU ? s.hasGPSFix : s.bleConnected)
    }

    func draw(_ op: DownloadedVectorTheme.Operation) {
        switch op {
        case let .rect(box, color):
            canvas.fillRect(rect: box.dashRect, color: color.ink)
        case let .path(index, color, modifier):
            canvas.fillPath(path: paths[index], color: ink(color, modifier: modifier))
        case let .stroke(index, color, width):
            canvas.strokePath(path: paths[index], color: color.ink, lineWidth: width, cap: .round, join: .round, dash: nil)
        case let .circle(x, y, radius, color):
            canvas.fillCircle(cx: x, cy: y, radius: radius, color: color.ink)
        case let .line(x1, y1, x2, y2, width, color, modifier):
            canvas.drawLine(x1: x1, y1: y1, x2: x2, y2: y2, color: ink(color, modifier: modifier), width: width)
        case let .text(text, style):
            drawText(text, x: style.x, y: style.y, size: style.size, color: style.color.ink,
                     align: style.align.textAlignment, skew: style.skew)
        case let .value(key, style, width, scale, padding, navYOffset):
            guard let value = value(for: key) else { return }
            let fit = width > 0 ? min(style.size, width / (Double(value.count) * scale + padding)) : style.size
            let y = style.y + (navYOffset ?? 0) * stage.navMixEase
            drawText(value, x: style.x, y: y, size: fit, color: valueInk(key, fallback: style.color.ink),
                     align: style.align.textAlignment, skew: style.skew)
        case let .speed(box, color, digits, advance, tail, stretch, leftGap, rightGap):
            drawSpeed(box, color: color.ink, digits: digits, advance: advance, tail: tail, stretch: stretch,
                      leftGap: leftGap, rightGap: rightGap)
        case let .power(x, y, size, color, skew):
            drawPower(x: x, y: y, size: size, color: color.ink, skew: skew)
        case let .portrait(shift, inks):
            let alpha = stage.upperAltSlot.alpha
            guard alpha > 0.01 else { return }
            canvas.save()
            if !stage.navDockedLeft { canvas.translate(dx: shift, dy: 0) }
            for ink in inks {
                canvas.fillPath(path: paths[ink.path], color: withAlpha(ink.color.ink, alpha))
            }
            canvas.restore()
        case let .tires(box, color):
            let palette = DashThemePalette(isDark: true, bgPrimary: rgba(0, 0, 0), surfaceFill: rgba(0, 0, 0),
                                           surfaceStroke: color.ink, trackFill: rgba(0, 0, 0),
                                           textPrimary: rgba(255, 252, 235), textSecondary: color.ink, textMuted: color.ink,
                                           accentPrimary: rgba(129, 239, 181), accentSecondary: color.ink,
                                           accentWarn: rgba(255, 187, 64), accentDanger: rgba(255, 75, 70),
                                           accentRegen: rgba(129, 239, 181))
            drawTirePressureWidget(canvas: canvas, rect: box.dashRect, ctx: context, pal: palette)
        case let .nosTrack(x1, y1, x2, y2, labelX, labelY):
            drawNOSTrack(canvas: canvas, ctx: context, x1: x1, y1: y1, x2: x2, y2: y2, labelX: labelX, labelY: labelY)
        case let .nosArc(cx, cy, radius, start, end, labelX, labelY):
            drawNOSArc(canvas: canvas, ctx: context, cx: cx, cy: cy, radius: radius, start: start, end: end,
                       labelX: labelX, labelY: labelY)
        case let .paintLinear(index, x1, y1, x2, y2, stops):
            canvas.save()
            canvas.clipPath(path: paths[index])
            canvas.fillLinearGradient(rect: DashRect(x: 0, y: 0, width: 848, height: 480),
                                      x1: x1, y1: y1, x2: x2, y2: y2,
                                      colors: stops.map { ink($0.color) }, locations: stops.map(\.position))
            canvas.restore()
        case let .paintRadial(index, x, y, rx, ry, stops):
            canvas.save()
            canvas.clipPath(path: paths[index])
            canvas.translate(dx: x, dy: y)
            canvas.scale(sx: rx, sy: ry)
            canvas.drawRadialGradient(cx: 0, cy: 0, radius: 1,
                                      colors: stops.map { ink($0.color) }, locations: stops.map(\.position))
            canvas.restore()
        case let .paintStroke(index, width, paint):
            canvas.strokePath(path: paths[index], color: ink(paint), lineWidth: width,
                              cap: .round, join: .round, dash: nil)
        case let .nosBar(box, labelX, labelY, labelSize, base, active):
            drawNOSBar(box.dashRect, labelX: labelX, labelY: labelY, labelSize: labelSize,
                       base: base.ink, active: active.ink)
        case let .batteryBar(box, fill, track):
            guard let percent = context.battery.percent else { return }
            drawBar(box.dashRect, percent: percent, fill: fill.ink, track: track.ink)
        }
    }

    private var nosPulse: Double {
        context.s.nosReleasing ? dClamp(context.s.nosGlowIntensity, 0, 1) : 0
    }

    private func ink(_ color: DownloadedVectorTheme.PaintColor) -> DashColor {
        let isRegenerating = (context.s.vehiclePowerWatts ?? 0) < 0
        let base = isRegenerating ? color.regen.ink : color.normal.ink
        return mixColor(base, color.nos.ink, nosPulse)
    }

    private func drawBar(_ box: DashRect, percent: Int, fill: DashColor, track: DashColor) {
        let radius = min(box.width, box.height) / 2
        canvas.drawPill(rect: box, fill: track, stroke: track, radius: radius)
        let width = box.width * Double(iClamp(percent, 0, 100)) / 100
        guard width > 0 else { return }
        let progress = DashRect(x: box.x, y: box.y, width: width, height: box.height)
        canvas.drawPill(rect: progress, fill: fill, stroke: fill, radius: min(radius, width / 2))
    }

    private func drawNOSBar(_ box: DashRect, labelX: Double, labelY: Double, labelSize: Double,
                            base: DashColor, active: DashColor) {
        guard let percent = context.s.nosPercent else { return }
        let fill = mixColor(base, active, nosPulse)
        let track = rgba(22, 32, 44)
        let labelColor = mixColor(rgba(247, 251, 255), active, nosPulse)
        drawText("NOS", x: labelX, y: labelY, size: labelSize, color: labelColor, align: .left, skew: 0)
        canvas.save()
        let radius = min(1.5, min(box.width, box.height) / 2)
        canvas.drawPill(rect: box, fill: track, stroke: track, radius: radius)
        let width = box.width * Double(iClamp(percent, 0, 100)) / 100
        if width > 0 {
            let progress = DashRect(x: box.x, y: box.y, width: width, height: box.height)
            let halo = DashRect(x: progress.x - 2, y: progress.y - 2, width: width + 4, height: progress.height + 4)
            let shimmer = withAlpha(fill, 0.19 + 0.15 * nosPulse)
            canvas.drawPill(rect: halo, fill: shimmer, stroke: shimmer, radius: 2)
            let core = mixColor(fill, rgba(255, 255, 255), 0.68)
            let edge = mixColor(fill, rgba(0, 0, 0), 0.26)
            canvas.fillLinearGradient(rect: progress, x1: progress.x, y1: progress.minY,
                                      x2: progress.x, y2: progress.maxY,
                                      colors: [edge, core, edge], locations: [0, 0.38, 1])
        }
        canvas.restore()
    }

    private func ink(_ color: DownloadedVectorTheme.Color, modifier: DownloadedVectorTheme.Modifier?) -> DashColor {
        guard let modifier else { return color.ink }
        let fraction = modifier.signal == .drive ? context.fx.loadOutFrac : context.fx.loadRegenFrac
        return fraction > modifier.threshold ? modifier.activeColor.ink : color.ink
    }

    private func drawText(_ text: String, x: Double, y: Double, size: Double, color: DashColor,
                          align: DashTextAlign = .center, skew: Double) {
        guard !text.isEmpty, size >= 0.1 else { return }
        canvas.drawText(text: text, x: x, y: y, size: size, weight: .heavy,
                        color: color, align: align, monoDigits: true, skew: skew)
    }

    private func value(for key: DownloadedVectorTheme.ValueKey) -> String? {
        let s = context.s
        switch key {
        case .duration: return s.formattedDuration
        case .peak, .peakKm:
            let peak = validSpeed ? max(s.speedKmh, s.maxSpeedKmh) : s.maxSpeedKmh
            let number = peak > 0 || validSpeed ? fmt1(peak) : "--"
            return key == .peakKm ? number + " km/h" : number
        case .distance: return fmt1(s.tripDistanceKm) + " km"
        case .voltage: return context.battery.voltageText
        case .loadLabel: return context.fx.powerMix > 0.5 ? "功率" : "纵向 G"
        case .powerSign: return splitLoad.sign
        case .powerNumber: return splitLoad.number
        case .powerUnit: return splitLoad.unit
        case .powerCaption: return splitLoad.caption
        case .batteryPercent: return context.battery.percent.map { "\($0)%" } ?? context.battery.voltageText ?? "—"
        case .range: return s.vehicleRangeKm.map { fmt1($0) + " km" } ?? "—"
        case .frontPressure: return s.tires.frontPressureBar.map { fmt1($0) + " bar" } ?? "—"
        case .frontTemperature: return s.tires.frontTemperatureC.map { fmt0($0) + " °C" } ?? "—"
        case .rearPressure: return s.tires.rearPressureBar.map { fmt1($0) + " bar" } ?? "—"
        case .rearTemperature: return s.tires.rearTemperatureC.map { fmt0($0) + " °C" } ?? "—"
        }
    }

    private var splitLoad: (sign: String?, number: String, unit: String, caption: String) {
        let telemetry = context.s
        if let watts = telemetry.vehiclePowerWatts {
            let parts = splitPowerValue(watts, percentage: telemetry.powerPercentDisplay, compact: false)
            let negative = parts.value.hasPrefix("-")
            let magnitude = negative ? String(parts.value.dropFirst()) : parts.value
            let sign = magnitude == "0" ? nil : (negative ? "−" : "+")
            return (sign, magnitude, parts.unit, "POWER \(parts.unit)")
        }
        let acceleration = telemetry.longitudinalG
        if abs(acceleration) < 0.03 { return (nil, "0.00", "G", "纵向 G") }
        let slowing = acceleration < 0
        return (slowing ? "−" : "+", fmt2(abs(acceleration)), "G", slowing ? "减速 G" : "加速 G")
    }

    private func valueInk(_ key: DownloadedVectorTheme.ValueKey, fallback: DashColor) -> DashColor {
        let tires = context.s.tires
        let alert: Int
        switch key {
        case .frontPressure:
            guard let pressure = tires.frontPressureBar else { return fallback }
            alert = StockTires.alertLevel(pressureBar: pressure, temperatureC: tires.frontTemperatureC)
        case .rearPressure:
            guard let pressure = tires.rearPressureBar else { return fallback }
            alert = StockTires.alertLevel(pressureBar: pressure, temperatureC: tires.rearTemperatureC)
        case .frontTemperature:
            alert = StockTires.alertLevel(pressureBar: nil, temperatureC: tires.frontTemperatureC)
        case .rearTemperature:
            alert = StockTires.alertLevel(pressureBar: nil, temperatureC: tires.rearTemperatureC)
        default: return fallback
        }
        switch alert {
        case 2: return rgba(255, 71, 85)
        case 1: return rgba(255, 180, 85)
        default: return fallback
        }
    }

    private func drawSpeed(_ box: CGRect, color: DashColor, digits: [Int], advance: Double, tail: Double,
                           stretch: Double, leftGap: Double, rightGap: Double) {
        let dock = stage.navSlot.rect
        let from = stage.navDockedLeft ? max(box.minX, (dock.maxX - left) / scaleX + leftGap) : box.minX
        let to = stage.navDockedLeft ? box.maxX : min(box.maxX, (dock.minX - left) / scaleX - rightGap)
        guard to > from else { return }
        let text = validSpeed ? fmt0(context.s.speedKmh) : "--"
        let span = advance * Double(text.count - 1) + tail
        let sy = box.height / 100
        let sx = min((to - from) / span, sy * stretch)
        var x = (from + to - span * sx) / 2
        for character in text {
            canvas.save()
            canvas.translate(dx: x, dy: box.minY)
            canvas.scale(sx: sx, sy: sy)
            if let index = character.wholeNumberValue, digits.indices.contains(index) {
                canvas.fillPath(path: paths[digits[index]], color: color)
            } else {
                canvas.fillRect(rect: DashRect(x: 12, y: 45, width: 65, height: 12), color: color)
            }
            canvas.restore()
            x += sx * advance
        }
    }

    private func drawPower(x: Double, y: Double, size: Double, color: DashColor, skew: Double) {
        let mix = context.fx.powerMix
        if mix > 0.01 {
            let watts = context.s.vehiclePowerWatts ?? context.fx.lastValidPowerWatts
            let parts = splitPowerValue(watts, percentage: context.s.powerPercentDisplay, compact: false)
            let sign = watts > 0 && parts.value != "0" ? "+" : ""
            let value = "\(sign)\(parts.value) \(parts.unit)"
            let fit = min(size, size * 6 / Double(value.count))
            drawText(value, x: x, y: y, size: fit, color: withAlpha(color, mix), skew: skew)
        }
        if mix < 0.99 {
            let g = context.s.longitudinalG
            let value = abs(g) < 0.005 ? "0.00 G" : fmtSigned2(g) + " G"
            drawText(value, x: x, y: y, size: size * 0.86, color: withAlpha(color, 1 - mix), skew: skew)
        }
    }
}

private extension CGRect {
    var dashRect: DashRect { DashRect(x: minX, y: minY, width: width, height: height) }
}
