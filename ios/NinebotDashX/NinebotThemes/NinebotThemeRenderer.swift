// Adapted from zyfzsi/NinebotDash v1.5.2 and v1.6.0, commits 6f69fda and 4ed3b90.
// Original source: https://github.com/zyfzsi/NinebotDash
// SPDX-License-Identifier: GPL-3.0-only

import CoreGraphics
import CoreText
import Foundation
import UIKit

/// A render-only bridge. DashX retains its telemetry, wallpaper, projection, and navigation paths.
final class NinebotThemeRenderer {
    private let frameLock = NSLock()
    private let fontCacheLock = NSLock()
    private var fontCache: [FontCacheKey: CTFont] = [:]
    private let colorSpace = CGColorSpaceCreateDeviceRGB()
    private let powerFX = PowerFXState()
    private let cockpitPowerFX = PowerFXState()
    private let reactiveFX = ReactiveThemeState()
    private var vectorCache: VectorPathCache?

    private struct VectorPathCache {
        let digest: String
        let paths: [DashPath]
        let graphics: [ObjectIdentifier: CGPath]
    }

    func draw(_ theme: DashboardTheme, on canvas: DashCanvas, snapshot: TelemetrySnapshot,
              showsNavigation: Bool = false, storeDrawing: StoreThemeDrawing? = nil,
              drawNavigation: ((CGRect) -> Void)? = nil) {
        frameLock.withLock {
            let builtIn = storeDrawing == nil ? theme : nil
            let s = NinebotThemeTelemetry(snapshot, mapAccuracy: canvas.guidance?.accuracy,
                                          theme: builtIn, showsNavigation: showsNavigation)
            let screen = DashScreenProfile.fiveInch
            canvas.ctx.saveGState()
            defer { canvas.ctx.restoreGState() }
            if let wallpaper = canvas.wallpaper {
                wallpaper.draw(in: CGRect(origin: .zero, size: canvas.size))
                // Keep the wallpaper visible under the OEM status row so its sampled
                // brightness controls the instrument's own icon and clock colors.
                let headerHeight = CGFloat(NINEBOT_TOP_BAR.maxY)
                canvas.ctx.clip(to: CGRect(x: 0, y: headerHeight, width: canvas.size.width,
                                           height: canvas.size.height - headerHeight))
            }
            let target = NinebotThemeGraphics(ctx: canvas.ctx, colorSpace: colorSpace, fontProvider: self,
                                              wallpaperText: canvas.wallpaperText, theme: builtIn,
                                              style: canvas.themeStyle, screen: screen, navigation: drawNavigation,
                                              nosGlowIntensity: snapshot.nosGlowIntensity,
                                              centerNOSPhase: snapshot.centerNOSPhase,
                                              nosEffectStrength: snapshot.nosEffectStrength)
            switch storeDrawing {
            case .native(let native):
                native.draw(on: target, powerFX: powerFX, reactiveFX: reactiveFX, telemetry: s)
                return
            case let .vector(id, digest, vector):
                let cachedPaths: VectorPathCache
                if let existing = vectorCache, existing.digest == digest {
                    cachedPaths = existing
                } else {
                    let paths = vector.makePaths()
                    cachedPaths = VectorPathCache(digest: digest, paths: paths, graphics: target.preparePaths(paths))
                    vectorCache = cachedPaths
                }
                target.cachedPaths = cachedPaths.graphics
                vector.draw(id: id, on: target, paths: cachedPaths.paths, powerFX: powerFX,
                            reactiveFX: reactiveFX, telemetry: s)
                return
            case nil:
                break
            }
            switch theme {
            case .sport: drawCyberSportTheme(canvas: target, powerFX: powerFX, reactiveFX: reactiveFX, s: s)
            case .trackpro: drawTrackProTheme(canvas: target, powerFX: powerFX, reactiveFX: reactiveFX, s: s)
            case .daylight: drawDaylightCleanTheme(canvas: target, powerFX: powerFX, reactiveFX: reactiveFX, s: s)
            case .bmwSport: drawMotoSportTheme(canvas: target, powerFX: powerFX, reactiveFX: reactiveFX, s: s)
            case .hyperdrive: drawHyperdriveTheme(canvas: target, powerFX: powerFX, reactiveFX: reactiveFX, s: s)
            case .blade: drawBladeSportTheme(canvas: target, powerFX: powerFX, reactiveFX: reactiveFX, s: s)
            case .kinetik: drawKinetikRaceTheme(canvas: target, powerFX: powerFX, reactiveFX: reactiveFX, s: s)
            case .virtualCockpit: drawVirtualCockpitTheme(canvas: target, powerFX: cockpitPowerFX, reactiveFX: reactiveFX, s: s)
            case .navHUD: drawNavHudTheme(canvas: target, powerFX: powerFX, reactiveFX: reactiveFX, s: s)
            case .warpTunnel: drawWarpTunnelTheme(canvas: target, powerFX: powerFX, reactiveFX: reactiveFX, s: s)
            case .firefly: break
            }
        }
    }

    private struct FontCacheKey: Hashable {
        let sizeTenths: Int
        let weight: DashFontWeight
        let monoDigits: Bool
    }

    fileprivate func makeFont(size: CGFloat, weight: DashFontWeight, monoDigits: Bool) -> CTFont {
        let key = FontCacheKey(sizeTenths: Int((size * 10.0).rounded()), weight: weight, monoDigits: monoDigits)
        if let cached = fontCacheLock.withLock({ fontCache[key] }) {
            return cached
        }
        let roundedSize = CGFloat(key.sizeTenths) / 10.0
        let created: CTFont
        let uiWeight: UIFont.Weight
        switch weight {
        case .medium: uiWeight = .medium
        case .semibold: uiWeight = .semibold
        case .bold: uiWeight = .bold
        case .heavy: uiWeight = .heavy
        }
        let font = monoDigits
            ? UIFont.monospacedDigitSystemFont(ofSize: roundedSize, weight: uiWeight)
            : UIFont.systemFont(ofSize: roundedSize, weight: uiWeight)
        created = font as CTFont
        fontCacheLock.withLock {
            if fontCache.count > 256 { fontCache.removeAll(keepingCapacity: true) }
            fontCache[key] = created
        }
        return created
    }

}

private final class NinebotThemeGraphics: NinebotThemeCanvas {
    var cachedPaths: [ObjectIdentifier: CGPath] = [:]
    private let ctx: CGContext
    private let colorSpace: CGColorSpace
    private let fontProvider: NinebotThemeRenderer
    private let wallpaperText: WallpaperTextContrast?
    var hasWallpaper: Bool { wallpaperText != nil }
    private let theme: DashboardTheme?
    private let style: ThemeStyle
    private let navigation: ((CGRect) -> Void)?
    private let nosGlowIntensity: Double
    private let centerNOSPhase: Double?
    private let nosEffectStrength: Double
    var usesCenterNOSGlow: Bool { centerNOSPhase != nil && nosEffectStrength > 0 }
    let screen: DashScreenProfile

    init(ctx: CGContext, colorSpace: CGColorSpace, fontProvider: NinebotThemeRenderer,
         wallpaperText: WallpaperTextContrast?, theme: DashboardTheme?, style: ThemeStyle, screen: DashScreenProfile,
         navigation: ((CGRect) -> Void)?, nosGlowIntensity: Double, centerNOSPhase: Double?,
         nosEffectStrength: Double) {
        self.ctx = ctx
        self.colorSpace = colorSpace
        self.fontProvider = fontProvider
        self.wallpaperText = wallpaperText
        self.theme = theme
        self.style = style
        self.screen = screen
        self.navigation = navigation
        self.nosGlowIntensity = nosGlowIntensity
        self.centerNOSPhase = centerNOSPhase
        self.nosEffectStrength = nosEffectStrength
    }

    func drawNOSBackdrop() {
        DashCanvas.drawNOSBackground(in: ctx, screen: screen, phase: centerNOSPhase,
                                     intensity: nosGlowIntensity, strength: nosEffectStrength, light: theme == .daylight)
    }

    func drawNavigation(in rect: DashRect, alpha: Double) {
        guard let navigation else { return }
        let bounds = cgRect(rect)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.clip(to: bounds)
        if alpha >= 0.999 {
            navigation(bounds)
            return
        }
        ctx.setAlpha(CGFloat(alpha))
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        navigation(bounds)
        ctx.endTransparencyLayer()
    }

    func save() { ctx.saveGState() }
    func restore() { ctx.restoreGState() }
    func translate(dx: Double, dy: Double) { ctx.translateBy(x: dx, y: dy) }
    func scale(sx: Double, sy: Double) { ctx.scaleBy(x: sx, y: sy) }

    func clipRect(rect: DashRect) {
        ctx.clip(to: cgRect(rect))
    }

    func clipPath(path: DashPath, evenOdd: Bool) {
        ctx.addPath(cgPath(path))
        ctx.clip(using: evenOdd ? .evenOdd : .winding)
    }

    func clipStrokedPath(path: DashPath, lineWidth: Double, cap: DashLineCap, join: DashLineJoin) {
        ctx.addPath(cgPath(path))
        ctx.setLineWidth(CGFloat(lineWidth))
        ctx.setLineCap(cgCap(cap))
        ctx.setLineJoin(cgJoin(join))
        ctx.replacePathWithStrokedPath()
        ctx.clip()
    }

    func clipOutKeepouts() {
        let p = CGMutablePath()
        p.addRect(CGRect(x: 0, y: screen.topInset, width: screen.width,
                         height: screen.height - screen.topInset - screen.bottomInset))
        if let keepout = screen.floatingKeepout { p.addRect(cgRect(keepout)) }
        ctx.addPath(p)
        ctx.clip(using: .evenOdd)
    }

    func setShadow(blur: Double, color: DashColor) {
        let radius = theme == .virtualCockpit && blur >= 12 ? (style.needleGlow.map(Double.init) ?? blur) : blur
        ctx.setShadow(offset: .zero, blur: CGFloat(radius), color: cgColor(color))
    }

    func clearShadow() {
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
    }

    func fillRect(rect: DashRect, color: DashColor) {
        guard !replacesThemeBackdrop(rect) else { return }
        ctx.saveGState()
        ctx.setFillColor(cgColor(color))
        ctx.fill(cgRect(rect))
        ctx.restoreGState()
    }

    func fillPath(path: DashPath, color: DashColor) {
        ctx.saveGState()
        ctx.addPath(cgPath(path))
        ctx.setFillColor(cgColor(color))
        ctx.fillPath()
        ctx.restoreGState()
    }

    func strokePath(path: DashPath, color: DashColor, lineWidth: Double, cap: DashLineCap, join: DashLineJoin, dash: [Double]?) {
        ctx.saveGState()
        ctx.addPath(cgPath(path))
        ctx.setStrokeColor(cgColor(color))
        ctx.setLineWidth(CGFloat(lineWidth))
        ctx.setLineCap(cgCap(cap))
        ctx.setLineJoin(cgJoin(join))
        if let dash, !dash.isEmpty {
            ctx.setLineDash(phase: 0, lengths: dash.map { CGFloat($0) })
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    func fillCircle(cx: Double, cy: Double, radius: Double, color: DashColor) {
        ctx.saveGState()
        ctx.setFillColor(cgColor(color))
        let r = CGFloat(radius)
        ctx.fillEllipse(in: CGRect(x: CGFloat(cx) - r, y: CGFloat(cy) - r, width: r * 2, height: r * 2))
        ctx.restoreGState()
    }

    func drawLine(x1: Double, y1: Double, x2: Double, y2: Double, color: DashColor, width: Double, cap: DashLineCap) {
        ctx.saveGState()
        ctx.setStrokeColor(cgColor(color))
        ctx.setLineWidth(CGFloat(width))
        ctx.setLineCap(cgCap(cap))
        ctx.move(to: CGPoint(x: x1, y: y1))
        ctx.addLine(to: CGPoint(x: x2, y: y2))
        ctx.strokePath()
        ctx.restoreGState()
    }

    func drawArc(cx: Double, cy: Double, radius: Double, startDeg: Double, endDeg: Double, color: DashColor, lineWidth: Double, cap: DashLineCap) {
        ctx.saveGState()
        ctx.setStrokeColor(cgColor(color))
        ctx.setLineWidth(CGFloat(lineWidth))
        ctx.setLineCap(cgCap(cap))
        ctx.addArc(
            center: CGPoint(x: cx, y: cy),
            radius: CGFloat(radius),
            startAngle: CGFloat(startDeg * .pi / 180.0),
            endAngle: CGFloat(endDeg * .pi / 180.0),
            clockwise: false
        )
        ctx.strokePath()
        ctx.restoreGState()
    }

    func drawPill(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {
        let r = cgRect(rect)
        guard r.width > 0, r.height > 0 else { return }
        let cr = safeCornerRadius(radius, for: r)
        let path: CGPath
        if cr > 0 {
            path = CGPath(roundedRect: r, cornerWidth: cr, cornerHeight: cr, transform: nil)
        } else {
            path = CGPath(rect: r, transform: nil)
        }
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setFillColor(cgColor(fill))
        ctx.fillPath()
        ctx.addPath(path)
        ctx.setStrokeColor(cgColor(stroke))
        ctx.setLineWidth(1.2)
        ctx.strokePath()
        ctx.restoreGState()
    }

    func drawSolidCard(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {
        drawPill(rect: rect, fill: fill, stroke: stroke, radius: radius)
    }

    func drawGlassCard(rect: DashRect) {
        drawSolidCard(
            rect: rect,
            fill: rgba(16.0, 24.0, 42.0, 0.78),
            stroke: rgba(95.0, 165.0, 255.0, 0.22),
            radius: 16.0
        )
    }

    func fillLinearGradient(rect: DashRect, x1: Double, y1: Double, x2: Double, y2: Double, colors: [DashColor], locations: [Double]?) {
        guard !replacesThemeBackdrop(rect) else { return }
        let cgColors = colors.map { cgColor($0) } as CFArray
        let grad: CGGradient?
        if let locations {
            let locs = locations.map { CGFloat($0) }
            grad = CGGradient(colorsSpace: colorSpace, colors: cgColors, locations: locs)
        } else {
            grad = CGGradient(colorsSpace: colorSpace, colors: cgColors, locations: nil)
        }
        guard let grad else { return }
        ctx.saveGState()
        ctx.clip(to: cgRect(rect))
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: x1, y: y1),
            end: CGPoint(x: x2, y: y2),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
        ctx.restoreGState()
    }

    func drawRadialGlow(cx: Double, cy: Double, radius: Double, innerColor: DashColor, outerColor: DashColor) {
        drawRadialGradient(cx: cx, cy: cy, radius: radius, colors: [innerColor, outerColor], locations: [0.0, 1.0])
    }

    func drawRadialGradient(cx: Double, cy: Double, radius: Double, colors: [DashColor], locations: [Double]) {
        let cgColors = colors.map { cgColor($0) } as CFArray
        let locs = locations.map { CGFloat($0) }
        guard let grad = CGGradient(colorsSpace: colorSpace, colors: cgColors, locations: locs) else { return }
        let center = CGPoint(x: cx, y: cy)
        ctx.saveGState()
        ctx.drawRadialGradient(grad, startCenter: center, startRadius: 0, endCenter: center, endRadius: CGFloat(radius), options: [])
        ctx.restoreGState()
    }

    func drawText(
        text: String,
        x: Double,
        y: Double,
        size: Double,
        weight: DashFontWeight,
        color: DashColor,
        align: DashTextAlign,
        monoDigits: Bool,
        glowColor: DashColor?,
        skew: Double,
        kern: Double,
        strokeColor: DashColor?,
        strokeWidthPercent: Double
    ) {
        let slot = textStyle(x: x, y: y)
        let x = x + Double(slot?.dx ?? 0)
        let y = y + Double(slot?.dy ?? 0)
        let color = styleColor(slot) ?? color
        let font = fontProvider.makeFont(size: CGFloat(size), weight: weight, monoDigits: monoDigits)
        var attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): cgColor(color)
        ]
        if kern != 0.0 {
            attrs[NSAttributedString.Key(kCTKernAttributeName as String)] = NSNumber(value: kern)
        }
        if let strokeColor, strokeWidthPercent != 0.0 {
            attrs[NSAttributedString.Key(kCTStrokeColorAttributeName as String)] = cgColor(strokeColor)
            attrs[NSAttributedString.Key(kCTStrokeWidthAttributeName as String)] = NSNumber(value: strokeWidthPercent)
        }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        var a: CGFloat = 0, d: CGFloat = 0, l: CGFloat = 0
        var lineWidth = CGFloat(CTLineGetTypographicBounds(line, &a, &d, &l))
        if kern != 0.0 { lineWidth -= CGFloat(kern) }

        let drawX: CGFloat
        switch align {
        case .left: drawX = CGFloat(x)
        case .center: drawX = CGFloat(x) - lineWidth * 0.5
        case .right: drawX = CGFloat(x) - lineWidth
        }
        let capHeight = CTFontGetCapHeight(font)
        let baselineY = CGFloat(y) + capHeight * 0.5

        let textBounds = CGRect(x: drawX, y: baselineY - a, width: lineWidth, height: a + d)
        let adaptive = strokeColor == nil || strokeWidthPercent == 0
            ? wallpaperText?.style(for: color, size: size, in: textBounds) : nil
        let fillLine: CTLine
        if let fill = adaptive?.fill {
            attrs[NSAttributedString.Key(kCTForegroundColorAttributeName as String)] = cgColor(fill)
            fillLine = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        } else {
            fillLine = line
        }

        ctx.saveGState()
        ctx.textMatrix = CGAffineTransform(a: 1, b: 0, c: CGFloat(skew), d: -1, tx: 0, ty: 0)
        let position = CGPoint(x: drawX, y: baselineY)
        if let adaptive {
            // Draw the edge first so it never fills in the counters of small labels.
            attrs[NSAttributedString.Key(kCTStrokeColorAttributeName as String)] = cgColor(adaptive.edge)
            attrs[NSAttributedString.Key(kCTStrokeWidthAttributeName as String)] = NSNumber(value: adaptive.width / size * 100)
            ctx.textPosition = position
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs)), ctx)
        }
        if let glowColor {
            ctx.setShadow(offset: .zero, blur: kern != 0.0 ? 12 : 14, color: cgColor(glowColor))
        }
        ctx.textPosition = position
        CTLineDraw(fillLine, ctx)
        ctx.restoreGState()
    }

    func drawGradientText(
        text: String,
        x: Double,
        y: Double,
        size: Double,
        colors: [DashColor],
        glowColor: DashColor,
        skew: Double,
        align: DashTextAlign,
        kern: Double,
        horizontal: Bool
    ) {
        // The cockpit's gradient digits use the saved speed style when navigation moves the dial.
        let speedStyle = theme == .virtualCockpit ? style.slots?["329,218"] : nil
        let slot = textStyle(x: x, y: y) ?? speedStyle
        let x = x + Double(slot?.dx ?? 0)
        let y = y + Double(slot?.dy ?? 0)
        let colors = styleColor(slot).map { Array(repeating: $0, count: colors.count) } ?? colors
        let font = fontProvider.makeFont(size: CGFloat(size), weight: .heavy, monoDigits: true)
        let fallbackColor = colors.last ?? rgba(255.0, 255.0, 255.0)
        var attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): cgColor(fallbackColor)
        ]
        if kern != 0.0 {
            attrs[NSAttributedString.Key(kCTKernAttributeName as String)] = NSNumber(value: kern)
        }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        var a: CGFloat = 0, d: CGFloat = 0, l: CGFloat = 0
        var width = CGFloat(CTLineGetTypographicBounds(line, &a, &d, &l))
        if kern != 0.0 { width -= CGFloat(kern) }
        let cap = CTFontGetCapHeight(font)

        let x0: CGFloat
        switch align {
        case .left: x0 = CGFloat(x)
        case .center: x0 = CGFloat(x) - width * 0.5
        case .right: x0 = CGFloat(x) - width
        }
        let baseline = CGFloat(y) + cap * 0.5
        let adaptive = wallpaperText?.style(for: colors.first ?? fallbackColor, size: size,
                                            in: CGRect(x: x0, y: baseline - a, width: width, height: a + d),
                                            adjustFill: false)
        let matrix = CGAffineTransform(a: 1, b: 0, c: CGFloat(skew), d: -1, tx: 0, ty: 0)

        // Glow pass
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: size > 60.0 ? 26 : 12, color: cgColor(glowColor))
        ctx.textMatrix = matrix
        ctx.textPosition = CGPoint(x: x0, y: baseline)
        CTLineDraw(line, ctx)
        ctx.restoreGState()

        // Clipped glyph gradient pass
        let cgColors = colors.map { cgColor($0) } as CFArray
        guard let grad = CGGradient(colorsSpace: colorSpace, colors: cgColors, locations: nil) else { return }
        let glyphPath = CGMutablePath()
        for run in (CTLineGetGlyphRuns(line) as? [CTRun]) ?? [] {
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { continue }
            let runAttrs = CTRunGetAttributes(run) as NSDictionary
            guard let fontRef = runAttrs[kCTFontAttributeName as String] else { continue }
            let runFont = fontRef as! CTFont
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
            for i in 0..<count {
                var t = CGAffineTransform(a: 1, b: 0, c: CGFloat(skew), d: -1, tx: x0 + positions[i].x, ty: baseline - positions[i].y)
                if let gp = CTFontCreatePathForGlyph(runFont, glyphs[i], &t) {
                    glyphPath.addPath(gp)
                }
            }
        }
        guard !glyphPath.isEmpty else { return }
        ctx.saveGState()
        if let adaptive {
            ctx.setStrokeColor(cgColor(adaptive.edge))
            ctx.setLineWidth(adaptive.width)
            ctx.setLineJoin(.round)
            ctx.addPath(glyphPath)
            ctx.strokePath()
        }
        ctx.addPath(glyphPath)
        ctx.clip()
        let start = horizontal ? CGPoint(x: x0, y: baseline) : CGPoint(x: x0, y: baseline - cap)
        let end = horizontal ? CGPoint(x: x0 + width, y: baseline) : CGPoint(x: x0, y: baseline)
        ctx.drawLinearGradient(grad, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }

    // The base fill and working-area gradient both span the full dashboard width.
    private func replacesThemeBackdrop(_ rect: DashRect) -> Bool {
        hasWallpaper && rect.minX <= screen.leftInset && rect.maxX >= screen.width - screen.rightInset
            && rect.minY <= screen.topInset && rect.maxY >= screen.height - screen.bottomInset
    }

    private func textStyle(x: Double, y: Double) -> ThemeStyle.Slot? {
        style.slots?["\(Int(x.rounded())),\(Int(y.rounded()))"]
    }

    private func styleColor(_ slot: ThemeStyle.Slot?) -> DashColor? {
        guard let hex = slot?.color, let value = Int(hex, radix: 16) else { return nil }
        return rgba(Double((value >> 16) & 255), Double((value >> 8) & 255), Double(value & 255))
    }

    private func cgColor(_ c: DashColor) -> CGColor {
        CGColor(colorSpace: colorSpace, components: [
            CGFloat(c.r / 255.0), CGFloat(c.g / 255.0), CGFloat(c.b / 255.0), CGFloat(c.a)
        ])!
    }

    private func cgRect(_ r: DashRect) -> CGRect {
        CGRect(x: r.x, y: r.y, width: r.width, height: r.height)
    }

    private func cgCap(_ cap: DashLineCap) -> CGLineCap {
        switch cap {
        case .butt: return .butt
        case .round: return .round
        case .square: return .square
        }
    }

    private func cgJoin(_ join: DashLineJoin) -> CGLineJoin {
        switch join {
        case .miter: return .miter
        case .round: return .round
        case .bevel: return .bevel
        }
    }

    private func safeCornerRadius(_ radius: Double, for rect: CGRect) -> CGFloat {
        let minDim = min(rect.width, rect.height)
        guard minDim > 0, radius > 0 else { return 0 }
        let clamped = min(CGFloat(radius), minDim * 0.5)
        // Strict CoreGraphics builds (macOS 14/15, iOS 16–18) assert `2 * r <= minDim`.
        return (clamped * 2.0 > minDim) ? max(0, clamped.nextDown) : clamped
    }

    func preparePaths(_ paths: [DashPath]) -> [ObjectIdentifier: CGPath] {
        Dictionary(uniqueKeysWithValues: paths.map { (ObjectIdentifier($0), cgPath($0)) })
    }

    private func cgPath(_ path: DashPath) -> CGPath {
        if let cached = cachedPaths[ObjectIdentifier(path)] { return cached }
        let out = CGMutablePath()
        for op in path.ops {
            switch op {
            case .moveTo(let x, let y):
                out.move(to: CGPoint(x: x, y: y))
            case .lineTo(let x, let y):
                out.addLine(to: CGPoint(x: x, y: y))
            case .quadTo(let cpx, let cpy, let x, let y):
                out.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: cpx, y: cpy))
            case .addRect(let rect):
                out.addRect(cgRect(rect))
            case .addRoundedRect(let rect, let radius):
                let r = cgRect(rect)
                guard r.width > 0, r.height > 0 else { continue }
                let cr = safeCornerRadius(radius, for: r)
                if cr > 0 {
                    out.addRoundedRect(in: r, cornerWidth: cr, cornerHeight: cr)
                } else {
                    out.addRect(r)
                }
            case .close:
                out.closeSubpath()
            }
        }
        return out
    }
}
