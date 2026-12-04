import CoreGraphics
import CoreText
import Foundation
import UIKit

/// Immediate-mode canvas abstraction so themes do not care whether they paint
/// into a CGContext (VideoToolbox input) or a SwiftUI Canvas preview.
final class DashCanvas {
    let ctx: CGContext
    let size: CGSize

    var guidance: GuidanceFrame?
    var themeStyle = ThemeStyle()
    let wallpaper: UIImage?
    let wallpaperText: WallpaperTextContrast?

    init(ctx: CGContext, size: CGSize, wallpaper: UIImage? = nil) {
        self.wallpaper = wallpaper
        wallpaperText = wallpaper == nil ? nil : WallpaperTextContrast(context: ctx)
        self.ctx = ctx
        self.size = size
    }

    func background(_ base: UIColor) {
        let rect = CGRect(origin: .zero, size: size)
        if let wallpaper {
            wallpaper.draw(in: rect)
        } else {
            fill(rect, color: base)
        }
    }

    static func drawNOSBackground(in ctx: CGContext, screen: DashScreenProfile, phase: Double?,
                                  intensity: Double, strength: Double, light: Bool = false) {
        guard let phase else {
            drawNOSAmbient(in: ctx, screen: screen, intensity: intensity, strength: strength, light: light)
            return
        }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        clipNOSBackground(in: ctx, screen: screen)
        drawNOSCenterWave(in: ctx, screen: screen, phase: phase, strength: strength, light: light)
    }

    /// Complete the wave under the OEM overlays, where the theme does not paint its own instruments.
    func drawNOSCenterWaveUnderVehicleOverlays(screen: DashScreenProfile, phase: Double, strength: Double, light: Bool) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        let regions = CGMutablePath()
        regions.addRect(CGRect(x: 0, y: 0, width: screen.width, height: screen.topInset))
        if let box = screen.floatingKeepout {
            regions.addRect(CGRect(x: box.x, y: box.y, width: box.width, height: box.height))
        }
        ctx.addPath(regions)
        ctx.clip()
        Self.drawNOSCenterWave(in: ctx, screen: screen, phase: phase, strength: strength, light: light)
    }

    private static func drawNOSCenterWave(in ctx: CGContext, screen: DashScreenProfile,
                                          phase: Double, strength: Double, light: Bool) {
        let growth = min(1, phase / 0.82)
        let radius = 40 + hypot(screen.width, screen.height) * 0.82 * growth * (2 - growth)
        let rise = min(1, phase / 0.14)
        let fade = min(1, max(0, (phase - 0.58) / 0.42))
        let opacity = (0.30 + 0.70 * rise * rise * (3 - 2 * rise)) * (1 - fade * fade * (3 - 2 * fade))
        let center = CGPoint(x: screen.width / 2, y: screen.height / 2)
        drawNOSGlow(in: ctx, opacity: opacity * (light ? 0.78 : 1), strength: strength) {
            ctx.drawRadialGradient(nosSideGlow, startCenter: center, startRadius: 0,
                                   endCenter: center, endRadius: radius, options: [])
        }
    }

    /// Draw below the data layer and outside the instrument's native overlays.
    static func drawNOSAmbient(in ctx: CGContext, screen: DashScreenProfile,
                               intensity: Double, strength: Double, light: Bool = false) {
        guard intensity.isFinite, intensity > 0, strength > 0 else { return }
        let width = screen.width, bottom = screen.height
        ctx.saveGState()
        defer { ctx.restoreGState() }
        clipNOSBackground(in: ctx, screen: screen)
        let floorDepth = bottom * (116.0 / 480.0)
        let radius = bottom * (286.0 / 480.0)
        drawNOSGlow(in: ctx, opacity: min(1, intensity) * (light ? 0.78 : 1), strength: strength) {
            ctx.drawLinearGradient(nosFloorGlow, start: CGPoint(x: 0, y: bottom),
                                   end: CGPoint(x: 0, y: bottom - floorDepth), options: [])
            for edge in [0.0, width] {
                ctx.saveGState()
                ctx.translateBy(x: edge, y: bottom * (418.0 / 480.0))
                ctx.scaleBy(x: 0.52, y: 1)
                let center = CGPoint(x: edge == 0 ? -10 : 10, y: 0)
                ctx.drawRadialGradient(nosSideGlow, startCenter: center, startRadius: 0,
                                       endCenter: center, endRadius: radius, options: [])
                ctx.restoreGState()
            }
        }
    }

    private static func drawNOSGlow(in ctx: CGContext, opacity: Double, strength: Double, draw: () -> Void) {
        guard strength > 0 else { return }
        ctx.setAlpha(opacity * min(1, strength))
        draw()
        if strength > 1 {
            // An extra pass can brighten the pulse even when its original alpha is already at 1.
            ctx.setAlpha(opacity * min(1, strength - 1))
            draw()
        }
    }

    func drawNitroWarp(_ snapshot: TelemetrySnapshot) {
        guard let elapsed = snapshot.nitroWarpElapsed else { return }
        let fade = snapshot.nitroWarpFade
        let transition = min(1, max(0, (elapsed - 0.42) / 0.72))
        let takeover = transition * transition * (3 - 2 * transition) * fade
        let strength = snapshot.nosEffectStrength * fade
        let w = size.width, h = size.height
        let center = CGPoint(x: w * 0.5, y: h * 0.49)
        let purple = rgb(0xB858FF)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        let bounds = CGRect(origin: .zero, size: size)
        ctx.clip(to: bounds)
        fill(bounds, color: rgb(0x10051C).withAlphaComponent(takeover))
        drawNitroShuttle(elapsed: elapsed, strength: strength)
        guard takeover > 0 else { return }
        let white = UIColor.white.withAlphaComponent(takeover)
        let accent = rgb(0xE7B7FF).withAlphaComponent(takeover)
        let glow = purple.withAlphaComponent(min(1, takeover * strength))
        centeredText("NOS", centerX: center.x, y: h * 0.16, font: .systemFont(ofSize: 25, weight: .heavy),
                     color: accent, shadow: glow)
        centeredText(String(format: "%.0f", max(0, snapshot.speedKph)), centerX: center.x, y: h * 0.23,
                     font: .monospacedDigitSystemFont(ofSize: 148, weight: .black), color: white, shadow: glow)
        centeredText("km/h", centerX: center.x, y: h * 0.60, font: .systemFont(ofSize: 20, weight: .bold),
                     color: accent)
        let power: String
        if let watts = MotorPowerGauge(snapshot).watts {
            power = snapshot.powerPercentEnabled
                ? "\(snapshot.powerPercentReference.text(for: watts)) W%"
                : String(format: "%.0f W", watts)
        } else {
            power = String(format: "%+.2f G", snapshot.longitudinalG)
        }
        centeredText(power, centerX: center.x, y: h * 0.68, font: .monospacedDigitSystemFont(ofSize: 35, weight: .bold),
                     color: white)
        if let level = snapshot.stockVehicle.nosPercent {
            centeredText("\(level)%", centerX: center.x, y: h * 0.81,
                         font: .monospacedDigitSystemFont(ofSize: 22, weight: .semibold), color: accent)
        }
    }

    // Radial motion and edge sweeps adapted from NinebotDash v1.6.4 NitroWarpOverlay (GPL-3.0-only).
    private func drawNitroShuttle(elapsed: Double, strength: Double) {
        let w = size.width, h = size.height
        let scale = min(w / 848, h / 480)
        let rails = rgb(0xAD38FF)
        let hotCore = rgb(0xF8E4FF)
        let strobe = 0.5 + 0.5 * sin(elapsed * 7.8 * 2 * .pi)
        let growth = min(1, elapsed / 0.18)
        let mix = min(1, strength * max(0.38, growth * growth * (3 - 2 * growth)))
        let coreWidth = 7 * scale
        for right in [false, true] {
            let edge = right ? w : 0
            let inward: CGFloat = right ? -1 : 1
            let auraWidth = 48 * scale
            let aura = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [rails.withAlphaComponent(0.66 * mix).cgColor,
                                           rails.withAlphaComponent(0).cgColor] as CFArray,
                                  locations: [0, 1])
            if let aura {
                ctx.drawLinearGradient(aura, start: CGPoint(x: edge, y: 0),
                                       end: CGPoint(x: edge + inward * auraWidth, y: 0), options: [])
            }
            let coreX = right ? w - coreWidth : 0
            fill(CGRect(x: coreX, y: 0, width: coreWidth, height: h),
                 color: rails.withAlphaComponent((0.35 + 0.5 * strobe) * mix))
            for bolt in 0..<4 {
                let phase = (elapsed * 2.8 + Double(bolt) / 4 + (right ? 0.5 : 0))
                    .truncatingRemainder(dividingBy: 1)
                let length = min(140, h * 0.26)
                let y = h - phase * (h + length)
                let opacity = min(1, phase / 0.12, (1 - phase) / 0.12) * mix
                fill(CGRect(x: coreX + coreWidth * 0.25, y: y, width: coreWidth * 0.5, height: length),
                     color: hotCore.withAlphaComponent(opacity))
            }
        }

        let center = CGPoint(x: w * 0.5, y: h * 0.46)
        let clearRadius = min(w, h) * 0.27
        let aspectStretch = min(1.85, max(1.20, w / h * 0.84))
        let colors = [rgb(0xDC44F4), rgb(0xB05CFF), rgb(0x8A2BFF)]
        let travel = elapsed * 3.4 + 0.22 * (1 - exp(-elapsed / 0.22))
        for index in 0..<96 {
            let angle = (Double(index) + (hashUnit(index, 19) - 0.5) * 0.72) / 96 * 2 * .pi
            let laneSpeed = 0.66 + 0.68 * hashUnit(index, 31)
            let phase = (hashUnit(index, 47) + travel * laneSpeed).truncatingRemainder(dividingBy: 1)
            let radius = clearRadius * exp(phase * 1.42)
            let length = (20 + 136 * phase * phase) * scale * (0.45 + 0.55 * mix)
            let dx = cos(angle) * aspectStretch, dy = sin(angle) * 0.96
            let opacity = min(1, phase / 0.15, (1 - phase) / 0.10) * (0.38 + 0.62 * phase) * mix
            guard opacity > 0.02 else { continue }
            let path = CGMutablePath()
            path.move(to: CGPoint(x: center.x + dx * radius, y: center.y + dy * radius))
            path.addLine(to: CGPoint(x: center.x + dx * (radius + length), y: center.y + dy * (radius + length)))
            let color = colors[index % colors.count]
            if index % 3 == 0 {
                strokePath(path, color: color.withAlphaComponent(opacity * 0.66),
                           width: (2.8 + 2.6 * phase) * scale, cap: .round)
            }
            let core = index % 3 == 0 ? hotCore : color
            strokePath(path, color: core.withAlphaComponent(opacity * 0.9),
                       width: (1.5 + 1.4 * phase) * scale, cap: .round)
        }
    }

    private static func clipNOSBackground(in ctx: CGContext, screen: DashScreenProfile) {
        let allowed = CGMutablePath()
        allowed.addRect(CGRect(x: 0, y: screen.topInset, width: screen.width, height: screen.height - screen.topInset))
        if let keepout = screen.floatingKeepout {
            allowed.addRect(CGRect(x: keepout.x, y: keepout.y, width: keepout.width, height: keepout.height))
        }
        ctx.addPath(allowed)
        ctx.clip(using: .evenOdd)
    }

    private static let nosFloorGlow = makeNOSGradient(
        colors: [(222, 16, 57, 0.49), (216, 9, 50, 0.23), (191, 4, 42, 0.055), (179, 3, 38, 0)],
        locations: [0, 0.27, 0.62, 1]
    )
    private static let nosSideGlow = makeNOSGradient(
        colors: [(244, 25, 68, 0.60), (229, 13, 57, 0.37), (207, 7, 44, 0.11), (192, 0, 39, 0)],
        locations: [0, 0.24, 0.60, 1]
    )

    private static func makeNOSGradient(colors: [(CGFloat, CGFloat, CGFloat, CGFloat)],
                                        locations: [CGFloat]) -> CGGradient {
        let colors = colors.map { r, g, b, a in
            UIColor(red: r / 255, green: g / 255, blue: b / 255, alpha: a).cgColor
        }
        return CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: locations)!
    }

    func fill(_ rect: CGRect, color: UIColor) {
        ctx.setFillColor(color.cgColor)
        ctx.fill(rect)
    }

    func fillPath(_ path: CGPath, color: UIColor) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setFillColor(color.cgColor)
        ctx.fillPath()
        ctx.restoreGState()
    }

    func strokePath(_ path: CGPath, color: UIColor, width: CGFloat, cap: CGLineCap = .butt) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(width)
        ctx.setLineCap(cap)
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// Arc in degrees, 0 = 12 o'clock, positive clockwise.
    func arc(center: CGPoint, radius: CGFloat, startDeg: CGFloat, endDeg: CGFloat,
             color: UIColor, width: CGFloat, cap: CGLineCap = .butt) {
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(width)
        ctx.setLineCap(cap)
        // CGContext angles: radians, 0 = 3 o'clock, clockwise in flipped space
        let s = (startDeg - 90) * .pi / 180
        let e = (endDeg - 90) * .pi / 180
        ctx.addArc(center: center, radius: radius, startAngle: s, endAngle: e, clockwise: false)
        ctx.strokePath()
        ctx.restoreGState()
    }

    func text(_ string: String, at point: CGPoint, font: UIFont, color: UIColor,
              align: NSTextAlignment = .left, maxWidth: CGFloat? = nil, shadow: UIColor? = nil) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = align
        paragraph.lineBreakMode = .byClipping
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: color, .paragraphStyle: paragraph
        ]
        if let shadow {
            let sh = NSShadow()
            sh.shadowColor = shadow
            sh.shadowBlurRadius = 6
            sh.shadowOffset = .zero
            attrs[.shadow] = sh
        }
        let width = maxWidth ?? (size.width - point.x)
        string.draw(with: CGRect(x: point.x, y: point.y, width: width, height: font.lineHeight * 1.4),
                    options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attrs, context: nil)
    }

    func centeredText(_ string: String, centerX: CGFloat, y: CGFloat, font: UIFont, color: UIColor, shadow: UIColor? = nil) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        let w = (string as NSString).size(withAttributes: attrs).width
        text(string, at: CGPoint(x: centerX - w / 2, y: y), font: font, color: color, shadow: shadow)
    }

    func roundedRect(_ rect: CGRect, radius: CGFloat, fill: UIColor) {
        let path = UIBezierPath(roundedRect: rect, cornerRadius: radius).cgPath
        fillPath(path, color: fill)
    }

    func roundedRectStroke(_ rect: CGRect, radius: CGFloat, color: UIColor, width: CGFloat) {
        let path = UIBezierPath(roundedRect: rect, cornerRadius: radius).cgPath
        strokePath(path, color: color, width: width)
    }

    static func italicFont(_ size: CGFloat, weight: UIFont.Weight = .black) -> UIFont {
        UIFont(name: "HelveticaNeue-BoldItalic", size: size) ?? UIFont.systemFont(ofSize: size, weight: weight)
    }

    static func monoFont(_ size: CGFloat, weight: UIFont.Weight = .semibold) -> UIFont {
        UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
    }
}


/// Samples the composited pixels under each label, including instrument panels over the wallpaper.
struct WallpaperTextContrast {
    struct Style {
        let fill: DashColor?
        let edge: DashColor
        let width: CGFloat
    }

    private struct Bitmap {
        let pixels: UnsafePointer<UInt8>
        let width: Int
        let height: Int
        let stride: Int
        let channels: (red: Int, green: Int, blue: Int)

        init?(_ context: CGContext) {
            guard context.bitsPerComponent == 8, context.bitsPerPixel == 32,
                  context.colorSpace?.model == .rgb, let data = context.data else { return nil }
            switch context.alphaInfo {
            case .premultipliedFirst, .first, .noneSkipFirst:
                channels = context.bitmapInfo.contains(.byteOrder32Little) ? (2, 1, 0) : (1, 2, 3)
            case .premultipliedLast, .last, .noneSkipLast:
                channels = context.bitmapInfo.contains(.byteOrder32Little) ? (3, 2, 1) : (0, 1, 2)
            default:
                return nil
            }
            pixels = UnsafePointer(data.assumingMemoryBound(to: UInt8.self))
            width = context.width
            height = context.height
            stride = context.bytesPerRow
        }

        func luminanceRange(in rect: CGRect) -> ClosedRange<Double>? {
            let bounds = rect.intersection(CGRect(x: 0, y: 0, width: width, height: height))
            guard !bounds.isEmpty, bounds.minX.isFinite, bounds.minY.isFinite,
                  bounds.maxX.isFinite, bounds.maxY.isFinite else { return nil }
            var minimum = 255.0
            var maximum = 0.0
            for row in 0..<3 {
                let y = min(height - 1, Int(bounds.minY + bounds.height * (Double(row) + 0.5) / 3))
                for column in 0..<3 {
                    let x = min(width - 1, Int(bounds.minX + bounds.width * (Double(column) + 0.5) / 3))
                    let pixel = pixels + y * stride + x * 4
                    let level = Double(54 * Int(pixel[channels.red]) + 183 * Int(pixel[channels.green])
                                       + 19 * Int(pixel[channels.blue])) / 256
                    minimum = min(minimum, level)
                    maximum = max(maximum, level)
                }
            }
            return minimum...maximum
        }
    }

    private let context: CGContext
    private let bitmap: Bitmap?

    init(context: CGContext) {
        self.context = context
        bitmap = Bitmap(context)
    }

    func style(for ink: DashColor, size: CGFloat, in bounds: CGRect, adjustFill: Bool = true) -> Style {
        let local = bitmap?.luminanceRange(in: context.convertToDeviceSpace(bounds))
        let originalLight = Self.luminance(ink) >= 128
        let smallText = size <= 18
        let chroma = max(ink.r, ink.g, ink.b) - min(ink.r, ink.g, ink.b)

        func risk(forLightInk isLight: Bool) -> Double {
            let adverse = local.map { isLight ? $0.upperBound : 255 - $0.lowerBound } ?? 128
            return min(1, max(0, (adverse - 75) / 150))
        }

        var fill: DashColor?
        if adjustFill && chroma <= 70 {
            let matching = local.map { originalLight ? $0.lowerBound : 255 - $0.upperBound } ?? 0
            let transition = min(1, max(0, (matching - 188) / 37))
            let reversal = transition * transition * (3 - 2 * transition)
            let originalTone = originalLight ? 255.0 : 0.0
            let oppositeTone = 255 - originalTone
            if smallText || reversal > 0 {
                let base = smallText
                    ? mixColor(ink, rgba(originalTone, originalTone, originalTone, ink.a),
                               0.22 + 0.42 * risk(forLightInk: originalLight))
                    : ink
                fill = mixColor(base, rgba(oppositeTone, oppositeTone, oppositeTone, ink.a), reversal)
            }
        }

        let isLight = fill.map { Self.luminance($0) >= 128 } ?? originalLight
        let edgeRisk = risk(forLightInk: isLight)
        let width = min(2.35, max(0.95, size * 0.05)) + edgeRisk * (smallText ? 0.85 : 1.15)
        let edge = isLight ? 0.0 : 255.0
        return Style(fill: fill, edge: rgba(edge, edge, edge, ink.a * (0.72 + 0.24 * edgeRisk)), width: width)
    }

    private static func luminance(_ ink: DashColor) -> Double {
        (54 * ink.r + 183 * ink.g + 19 * ink.b) / 256
    }
}
