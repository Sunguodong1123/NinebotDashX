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
