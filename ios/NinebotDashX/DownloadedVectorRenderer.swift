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
        canvas.clipOutKeepouts()
        let frame = DrawFrame(canvas: canvas, paths: paths, context: context, stage: stage, left: left, scaleX: sx)

        if !canvas.hasWallpaper {
            canvas.save()
            canvas.scale(sx: context.screen.width / 848, sy: context.screen.height / 480)
            for op in background { frame.draw(op) }
            canvas.restore()
        }
        canvas.drawNOSBackdrop()
        canvas.save()
        canvas.translate(dx: left, dy: work.y - 48 * sy)
        canvas.scale(sx: sx, sy: sy)
        for op in layers { frame.draw(op) }
        canvas.restore()
        if navigation {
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
        case let .value(key, style, width, scale, padding):
            guard let value = value(for: key) else { return }
            let fit = width > 0 ? min(style.size, width / (Double(value.count) * scale + padding)) : style.size
            drawText(value, x: style.x, y: style.y, size: fit, color: style.color.ink,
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
        }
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
