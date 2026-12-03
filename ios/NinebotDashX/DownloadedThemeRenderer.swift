import UIKit

// These five store objects opt into compiled renderers adapted from NinebotDash v1.6.2.
// An unrecognized revision continues to use the version 1 layout data.
enum NativeStoreTheme: String, Sendable {
    case apex, moon, pocketarcade, lightdots, coinop

    init?(id: String, sha256: String) {
        guard let theme = Self(rawValue: id), theme.catalogSHA256 == sha256 else { return nil }
        self = theme
    }

    private var catalogSHA256: String {
        switch self {
        case .apex: return "51d1318f15133b015d77a5d827fe8a66f47e41dc76b4795722c5140f0a38d036"
        case .moon: return "85e61af9e37b81520d8697c52a221c7a7a1e7b032e82be8805700a24cf0af51b"
        case .pocketarcade: return "bb22b3951c11e3357b90840c3226b8b8c2e074653c839f8f9eec8d5e2da5789d"
        case .lightdots: return "5ca8deb609079564708db204a676dff06658380af96d9c1fe386803948a509a7"
        case .coinop: return "4dd8748a21ea9fdb19dbe94768a86a240370faf671a4e1776be00be2ede61b88"
        }
    }

    var isContinuousDynamic: Bool { self == .lightdots }

    func draw(on canvas: NinebotThemeCanvas, powerFX: PowerFXState, reactiveFX: ReactiveThemeState,
              telemetry: NinebotThemeTelemetry) {
        switch self {
        case .apex:
            drawApexDialTheme(canvas: canvas, powerFX: powerFX, reactiveFX: reactiveFX, s: telemetry)
        case .moon:
            drawMoonTheme(canvas: canvas, powerFX: powerFX, reactiveFX: reactiveFX, s: telemetry)
        case .pocketarcade:
            drawPocketArcadeTheme(canvas: canvas, powerFX: powerFX, reactiveFX: reactiveFX, s: telemetry)
        case .lightdots:
            drawLightDotsTheme(canvas: canvas, powerFX: powerFX, reactiveFX: reactiveFX, s: telemetry)
        case .coinop:
            drawCoinOpTheme(canvas: canvas, powerFX: powerFX, reactiveFX: reactiveFX, s: telemetry)
        }
    }
}

enum StoreThemeDrawing {
    case native(NativeStoreTheme)
    case vector(id: String, digest: String, theme: DownloadedVectorTheme)

    var hasNavigation: Bool {
        switch self {
        case .native: return true
        case .vector(_, _, let theme): return theme.navigation
        }
    }
}

extension DownloadedThemeStore.Installed {
    private var nativeTheme: NativeStoreTheme? { NativeStoreTheme(id: id, sha256: sha256) }
    var isAnimated: Bool { nativeTheme?.isContinuousDynamic ?? bundle.isAnimated }
    var hasNavigation: Bool { nativeTheme != nil || bundle.hasNavigation }

    var referenceDrawing: StoreThemeDrawing? {
        if let vector = bundle.vector { return .vector(id: id, digest: sha256, theme: vector) }
        return nativeTheme.map(StoreThemeDrawing.native)
    }
}

extension DownloadedTheme {
    func draw(on canvas: DashCanvas, snapshot: TelemetrySnapshot, showsNavigation: Bool) {
        let panel = RidePanel(c: canvas, s: snapshot)
        let background = rgb(backgroundColor)
        let red = Double((backgroundColor >> 16) & 255)
        let green = Double((backgroundColor >> 8) & 255)
        let blue = Double(backgroundColor & 255)
        let light = canvas.wallpaper == nil && 0.2126 * red + 0.7152 * green + 0.0722 * blue >= 148

        canvas.background(background)
        DashCanvas.drawNOSBackground(in: canvas.ctx, screen: .fiveInch, phase: snapshot.centerNOSPhase,
                                     intensity: snapshot.nosGlowIntensity, strength: snapshot.nosEffectStrength,
                                     light: light)
        canvas.ctx.saveGState()
        canvas.ctx.scaleBy(x: canvas.size.width / 848, y: canvas.size.height / 480)
        for layer in layers {
            layer.draw(on: panel, light: light, showsNavigation: showsNavigation)
        }
        canvas.ctx.restoreGState()
        if let phase = snapshot.centerNOSPhase {
            canvas.drawNOSCenterWaveUnderVehicleOverlays(screen: .fiveInch, phase: phase,
                                                         strength: snapshot.nosEffectStrength, light: light)
        }
    }
}

private extension DownloadedTheme.Layer {
    func draw(on panel: RidePanel, light: Bool, showsNavigation: Bool) {
        let context = panel.c.ctx
        let ink = rgb(color)
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: frame)
        context.setAlpha(opacity)
        switch kind {
        case .rect:
            panel.c.fill(frame, color: ink)
        case .ellipse:
            context.setFillColor(ink.cgColor)
            context.fillEllipse(in: frame)
        case .arc:
            drawArc(on: panel, color: ink)
        case .pulse:
            let phase = ProcessInfo.processInfo.systemUptime.truncatingRemainder(dividingBy: period) / period
            let scale = 0.75 + 0.25 * phase
            let width = min(CGFloat(stroke), min(frame.width, frame.height) / 2)
            let ellipse = frame.insetBy(dx: (frame.width * (1 - scale) + width) / 2,
                                        dy: (frame.height * (1 - scale) + width) / 2)
            context.setAlpha(opacity * (1 - phase) * (1 - phase))
            context.setStrokeColor(ink.cgColor)
            context.setLineWidth(width)
            context.strokeEllipse(in: ellipse)
        case .text:
            drawText(text ?? "", on: panel, color: ink)
        case .value:
            if let key {
                drawText(key.display(on: panel), on: panel, color: ink)
            }
        case .tires:
            guard panel.s.stockVehicle.tires.hasSamples else { return }
            panel.drawTireReadings(in: frame, light: light)
        case .nos:
            drawNOS(on: panel, color: ink)
        case .navigation:
            if showsNavigation, let guidance = panel.c.guidance {
                panel.drawNavigationMap(guidance, in: frame)
            }
        }
    }

    func drawText(_ value: String, on panel: RidePanel, color: UIColor, verticalRoom: CGFloat? = nil) {
        let available = verticalRoom ?? frame.height
        let height = min(available, CGFloat(size))
        let alignment: NSTextAlignment
        switch align {
        case .left: alignment = .left
        case .center: alignment = .center
        case .right: alignment = .right
        }
        panel.type(value, frame.minX, frame.minY + (available - height) / 2,
                   frame.width, height, color, alignment)
    }

    func drawArc(on panel: RidePanel, color: UIColor) {
        let context = panel.c.ctx
        let width = min(CGFloat(stroke), min(frame.width, frame.height) / 2)
        let box = frame.insetBy(dx: width / 2, dy: width / 2)
        let transform = CGAffineTransform(a: box.width / 2, b: 0, c: 0, d: box.height / 2,
                                          tx: box.midX, ty: box.midY)
        let fraction: Double
        switch key {
        case .speed: fraction = min(1, max(0, panel.s.speedKph / Double(panel.top)))
        case .battery: fraction = min(1, max(0, Double(panel.s.batteryPercent ?? 0) / 100))
        default: fraction = 1
        }
        let startAngle = start * .pi / 180
        let sweepAngle = sweep * .pi / 180
        context.setLineWidth(width)
        context.setLineCap(.round)
        func paint(fraction: Double, ink: UIColor) {
            guard fraction > 0 else { return }
            let path = CGMutablePath()
            if sweep == 360 && fraction == 1 {
                path.addEllipse(in: box)
            } else {
                path.addArc(center: .zero, radius: 1, startAngle: startAngle,
                            endAngle: startAngle + sweepAngle * fraction, clockwise: false, transform: transform)
            }
            context.addPath(path)
            context.setStrokeColor(ink.cgColor)
            context.strokePath()
        }
        if key != nil { paint(fraction: 1, ink: color.withAlphaComponent(0.22)) }
        paint(fraction: fraction, ink: color)
    }

    func drawNOS(on panel: RidePanel, color: UIColor) {
        guard let remaining = panel.s.stockVehicle.nosPercent else { return }
        let percent = min(100, max(0, remaining))
        let accent = panel.s.stockVehicle.nosReleaseStartedAt == nil ? color : rgb(0xff6a89)
        let lineHeight = min(CGFloat(stroke), frame.height * 0.16)
        drawText("NOS \(percent)%", on: panel, color: accent, verticalRoom: frame.height - 2 * lineHeight)
        let track = CGRect(x: frame.minX, y: frame.maxY - lineHeight, width: frame.width, height: lineHeight)
        panel.c.fill(track, color: accent.withAlphaComponent(0.28))
        let fill = CGRect(x: track.minX, y: track.minY, width: track.width * CGFloat(percent) / 100, height: lineHeight)
        panel.c.fill(fill, color: accent)
    }
}

private extension DownloadedTheme.Layer.Key {
    func display(on panel: RidePanel) -> String {
        switch self {
        case .speed: return panel.speed
        case .speedUnit: return "km/h"
        case .power:
            guard let watts = panel.meter.watts else {
                return String(format: "%+.2f G", panel.s.longitudinalG)
            }
            let power = splitPowerValue(watts, percentage: panel.s.powerPercentDisplay, compact: false)
            return "\(power.value) \(power.unit)"
        case .duration: return panel.time
        case .distance: return "\(panel.trip) km"
        case .battery: return panel.charge
        case .maxSpeed: return "\(panel.peak) km/h"
        case .averageSpeed: return "\(panel.mean) km/h"
        case .range: return panel.range
        case .voltage: return panel.s.batteryVoltage.map { String(format: "%.1f V", $0) } ?? "—"
        case .heading: return panel.heading
        }
    }
}
