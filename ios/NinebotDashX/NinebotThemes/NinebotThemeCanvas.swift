// Adapted from zyfzsi/NinebotDash v1.6.0, commit 4ed3b90.
// Original source: https://github.com/zyfzsi/NinebotDash
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

// MARK: - Cross-Platform NinebotThemeCanvas Primitives (Swift Source-of-Truth <-> Kotlin Twin)
//
// All theme files under `Sources/NinebotDashCore/Themes/` (except this file) are automatically
// transpiled to Android Kotlin by `Tools/sync_themes.py`.
// Theme files MUST only use types & helpers declared here and `NinebotThemeTelemetry` fields,
// with `Double` coordinates and zero CoreGraphics/CoreText/UIKit APIs.

let DASH_WIDTH: Double = 848.0
let DASH_HEIGHT: Double = 480.0
let DASH_PI: Double = 3.141592653589793

let NINEBOT_TOP_BAR = DashRect(x: 0.0, y: 0.0, width: 848.0, height: 48.0)
let NINEBOT_RIGHT_BOX = DashRect(x: 616.0, y: 48.0, width: 228.0, height: 220.0)
let NINEBOT_LEFT_NAV_BOX = DashRect(x: 4.0, y: 48.0, width: 228.0, height: 220.0)

struct DashColor: Equatable, Sendable {
    let r: Double
    let g: Double
    let b: Double
    let a: Double

    init(r: Double, g: Double, b: Double, a: Double = 1.0) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }
}

struct DashPoint: Equatable, Sendable {
    let x: Double
    let y: Double

    init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

struct DashRect: Equatable, Sendable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double

    init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    var minX: Double { x }
    var minY: Double { y }
    var maxX: Double { x + width }
    var maxY: Double { y + height }
    var midX: Double { x + width * 0.5 }
    var midY: Double { y + height * 0.5 }

    func insetBy(dx: Double, dy: Double) -> DashRect {
        DashRect(x: x + dx, y: y + dy, width: width - dx * 2.0, height: height - dy * 2.0)
    }
}

/// Primary placement of a vehicle dashboard's native floating overlay card (if any).
enum KeepoutAnchor: String, Equatable, Sendable, Hashable {
    case none
    case topRight
    case topLeft
    case bottomRight
    case bottomLeft
}

/// Hardware screen resolution, physical size, and native firmware overlay keep-out topology.
/// Enables a single theme source file to reflow and auto-scale across arbitrary vehicle models.
struct DashScreenProfile: Equatable, Sendable {
    let id: String
    let displayName: String
    let width: Double
    let height: Double
    let physicalInches: Double
    let topInset: Double
    var bottomInset: Double
    let leftInset: Double
    let rightInset: Double
    let floatingAnchor: KeepoutAnchor
    let floatingKeepout: DashRect?
    let extraKeepouts: [DashRect]

    init(
        id: String,
        displayName: String,
        width: Double,
        height: Double,
        physicalInches: Double,
        topInset: Double = 0.0,
        bottomInset: Double = 0.0,
        leftInset: Double = 0.0,
        rightInset: Double = 0.0,
        floatingAnchor: KeepoutAnchor = .none,
        floatingKeepout: DashRect? = nil,
        extraKeepouts: [DashRect] = []
    ) {
        self.id = id
        self.displayName = displayName
        self.width = width
        self.height = height
        self.physicalInches = physicalInches
        self.topInset = topInset
        self.bottomInset = bottomInset
        self.leftInset = leftInset
        self.rightInset = rightInset
        self.floatingAnchor = floatingAnchor
        self.floatingKeepout = floatingKeepout
        self.extraKeepouts = extraKeepouts
    }

    /// Reference Ninebot 5-inch TFT (`848x480`, top status bar `0..48` + upper-right floating box `616..844 x 48..268`).
    static let fiveInch = DashScreenProfile(
        id: "5inch",
        displayName: "九号 5 寸 (848×480)",
        width: 848.0,
        height: 480.0,
        physicalInches: 5.0,
        topInset: 48.0,
        floatingAnchor: .topRight,
        floatingKeepout: NINEBOT_RIGHT_BOX
    )

    /// Compact Ninebot 4.3-inch TFT (`480x272`, proportional top bar & upper-right keepout).
    static let fourThreeInch = DashScreenProfile(
        id: "4.3inch",
        displayName: "九号 4.3 寸 (480×272)",
        width: 480.0,
        height: 272.0,
        physicalInches: 4.3,
        topInset: 28.0,
        floatingAnchor: .topRight,
        floatingKeepout: DashRect(x: 348.0, y: 28.0, width: 130.0, height: 124.0)
    )

    /// Widescreen Ninebot 7-inch TFT (`1024x600`, proportional top bar & upper-right keepout).
    static let sevenInch = DashScreenProfile(
        id: "7inch",
        displayName: "九号 7 寸 (1024×600)",
        width: 1024.0,
        height: 600.0,
        physicalInches: 7.0,
        topInset: 58.0,
        floatingAnchor: .topRight,
        floatingKeepout: DashRect(x: 744.0, y: 58.0, width: 276.0, height: 274.0)
    )

    /// Future-model topology preset: Widescreen full-canvas with top status bar only (zero floating card).
    static let cleanFullScreen = DashScreenProfile(
        id: "clean_full",
        displayName: "全宽无悬浮框 (1024×600)",
        width: 1024.0,
        height: 600.0,
        physicalInches: 7.0,
        topInset: 36.0,
        floatingAnchor: .none,
        floatingKeepout: nil
    )

    /// Future-model topology preset: Upper-left native card + bottom status dock (`960x540`),
    /// exercising automatic left->right navigation mirroring and bottom dock avoidance.
    static let topLeftKeepout = DashScreenProfile(
        id: "top_left_dock",
        displayName: "左上遮挡+底栏 (960×540)",
        width: 960.0,
        height: 540.0,
        physicalInches: 6.0,
        topInset: 44.0,
        bottomInset: 34.0,
        floatingAnchor: .topLeft,
        floatingKeepout: DashRect(x: 4.0, y: 44.0, width: 248.0, height: 236.0)
    )

    /// Future-model topology preset: Lower-right native card (`960x540`).
    static let bottomRightKeepout = DashScreenProfile(
        id: "bottom_right_card",
        displayName: "右下遮挡 (960×540)",
        width: 960.0,
        height: 540.0,
        physicalInches: 6.0,
        topInset: 44.0,
        floatingAnchor: .bottomRight,
        floatingKeepout: DashRect(x: 704.0, y: 312.0, width: 252.0, height: 224.0)
    )

    static let allPreviewProfiles: [DashScreenProfile] = [
        .fiveInch,
        .fourThreeInch,
        .sevenInch,
        .cleanFullScreen,
        .topLeftKeepout,
        .bottomRightKeepout
    ]

    static func fromKey(_ raw: String?) -> DashScreenProfile? {
        guard let k = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !k.isEmpty else {
            return nil
        }
        switch k {
        case "5inch", "5", "848x480": return .fiveInch
        case "4.3inch", "4.3", "480x272": return .fourThreeInch
        case "7inch", "7", "1024x600": return .sevenInch
        case "clean", "clean_full", "fullscreen": return .cleanFullScreen
        case "topleft", "top_left", "top_left_dock": return .topLeftKeepout
        case "bottomright", "bottom_right", "bottom_right_card": return .bottomRightKeepout
        default: return allPreviewProfiles.first { $0.id == k }
        }
    }
}

enum DashFontWeight: String, Sendable, Hashable {
    case medium
    case semibold
    case bold
    case heavy
}

enum DashTextAlign: String, Sendable, Hashable {
    case left
    case center
    case right
}

enum DashLineCap: String, Sendable, Hashable {
    case butt
    case round
    case square
}

enum DashLineJoin: String, Sendable, Hashable {
    case miter
    case round
    case bevel
}

enum DashPathOp: Sendable {
    case moveTo(x: Double, y: Double)
    case lineTo(x: Double, y: Double)
    case quadTo(cpx: Double, cpy: Double, x: Double, y: Double)
    case addRect(rect: DashRect)
    case addRoundedRect(rect: DashRect, radius: Double)
    case close
}

final class DashPath {
    private(set) var ops: [DashPathOp] = []

    init() {}

    func moveTo(_ x: Double, _ y: Double) {
        ops.append(.moveTo(x: x, y: y))
    }

    func lineTo(_ x: Double, _ y: Double) {
        ops.append(.lineTo(x: x, y: y))
    }

    func quadTo(_ cpx: Double, _ cpy: Double, _ x: Double, _ y: Double) {
        ops.append(.quadTo(cpx: cpx, cpy: cpy, x: x, y: y))
    }

    func addRect(_ rect: DashRect) {
        ops.append(.addRect(rect: rect))
    }

    func addRoundedRect(_ rect: DashRect, _ radius: Double) {
        ops.append(.addRoundedRect(rect: rect, radius: radius))
    }

    func addPath(_ other: DashPath) {
        ops.append(contentsOf: other.ops)
    }

    func close() {
        ops.append(.close)
    }
}

protocol NinebotThemeCanvas: AnyObject {
    var screen: DashScreenProfile { get }
    var hasWallpaper: Bool { get }
    var usesCenterNOSGlow: Bool { get }
    func drawNOSBackdrop()
    func drawNavigation(in rect: DashRect, alpha: Double)
    func save()
    func restore()
    func translate(dx: Double, dy: Double)
    func scale(sx: Double, sy: Double)
    func clipRect(rect: DashRect)
    func clipPath(path: DashPath, evenOdd: Bool)
    func clipStrokedPath(path: DashPath, lineWidth: Double, cap: DashLineCap, join: DashLineJoin)
    func clipOutKeepouts()
    func clipOutNinebotKeepouts()
    func setShadow(blur: Double, color: DashColor)
    func clearShadow()
    func fillRect(rect: DashRect, color: DashColor)
    func fillPath(path: DashPath, color: DashColor)
    func strokePath(path: DashPath, color: DashColor, lineWidth: Double, cap: DashLineCap, join: DashLineJoin, dash: [Double]?)
    func fillCircle(cx: Double, cy: Double, radius: Double, color: DashColor)
    func drawLine(x1: Double, y1: Double, x2: Double, y2: Double, color: DashColor, width: Double, cap: DashLineCap)
    func drawArc(cx: Double, cy: Double, radius: Double, startDeg: Double, endDeg: Double, color: DashColor, lineWidth: Double, cap: DashLineCap)
    func drawPill(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double)
    func drawSolidCard(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double)
    func drawGlassCard(rect: DashRect)
    func fillLinearGradient(rect: DashRect, x1: Double, y1: Double, x2: Double, y2: Double, colors: [DashColor], locations: [Double]?)
    func drawRadialGlow(cx: Double, cy: Double, radius: Double, innerColor: DashColor, outerColor: DashColor)
    func drawRadialGradient(cx: Double, cy: Double, radius: Double, colors: [DashColor], locations: [Double])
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
    )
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
    )
}

extension NinebotThemeCanvas {
    var hasWallpaper: Bool { false }
    var usesCenterNOSGlow: Bool { false }

    func clipOutNinebotKeepouts() {
        clipOutKeepouts()
    }

    func clipPath(path: DashPath) {
        clipPath(path: path, evenOdd: false)
    }

    func clipStrokedPath(path: DashPath, lineWidth: Double, cap: DashLineCap = DashLineCap.butt, join: DashLineJoin = DashLineJoin.miter) {
        clipStrokedPath(path: path, lineWidth: lineWidth, cap: cap, join: join)
    }

    func strokePath(path: DashPath, color: DashColor, lineWidth: Double, cap: DashLineCap = DashLineCap.butt, join: DashLineJoin = DashLineJoin.miter, dash: [Double]? = nil) {
        strokePath(path: path, color: color, lineWidth: lineWidth, cap: cap, join: join, dash: dash)
    }

    func drawLine(x1: Double, y1: Double, x2: Double, y2: Double, color: DashColor, width: Double) {
        drawLine(x1: x1, y1: y1, x2: x2, y2: y2, color: color, width: width, cap: DashLineCap.round)
    }

    func drawSolidCard(rect: DashRect, fill: DashColor, stroke: DashColor) {
        drawSolidCard(rect: rect, fill: fill, stroke: stroke, radius: 14.0)
    }

    func fillLinearGradient(rect: DashRect, x1: Double, y1: Double, x2: Double, y2: Double, colors: [DashColor]) {
        fillLinearGradient(rect: rect, x1: x1, y1: y1, x2: x2, y2: y2, colors: colors, locations: nil)
    }

    func drawText(
        text: String,
        x: Double,
        y: Double,
        size: Double,
        weight: DashFontWeight,
        color: DashColor,
        align: DashTextAlign,
        monoDigits: Bool = false,
        glowColor: DashColor? = nil,
        skew: Double = 0.0,
        kern: Double = 0.0,
        strokeColor: DashColor? = nil,
        strokeWidthPercent: Double = 0.0
    ) {
        drawText(
            text: text, x: x, y: y, size: size, weight: weight, color: color, align: align,
            monoDigits: monoDigits, glowColor: glowColor, skew: skew, kern: kern,
            strokeColor: strokeColor, strokeWidthPercent: strokeWidthPercent
        )
    }

    func drawGradientText(
        text: String,
        x: Double,
        y: Double,
        size: Double,
        colors: [DashColor],
        glowColor: DashColor,
        skew: Double = 0.0,
        align: DashTextAlign = DashTextAlign.center,
        kern: Double = 0.0,
        horizontal: Bool = false
    ) {
        drawGradientText(
            text: text, x: x, y: y, size: size, colors: colors, glowColor: glowColor,
            skew: skew, align: align, kern: kern, horizontal: horizontal
        )
    }

}

// MARK: - Platform-Agnostic Helpers (Identical Signatures in Swift & Kotlin)

func rgba(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1.0) -> DashColor {
    DashColor(r: r, g: g, b: b, a: a)
}

func withAlpha(_ c: DashColor, _ a: Double) -> DashColor {
    DashColor(r: c.r, g: c.g, b: c.b, a: a)
}

func mixColor(_ a: DashColor, _ b: DashColor, _ k: Double) -> DashColor {
    let t = dClamp(k, 0.0, 1.0)
    return DashColor(
        r: a.r + (b.r - a.r) * t,
        g: a.g + (b.g - a.g) * t,
        b: a.b + (b.b - a.b) * t,
        a: a.a + (b.a - a.a) * t
    )
}

func lightenColor(_ c: DashColor, _ k: Double) -> DashColor {
    let t = dClamp(k, 0.0, 1.0)
    return DashColor(
        r: c.r + (255.0 - c.r) * t,
        g: c.g + (255.0 - c.g) * t,
        b: c.b + (255.0 - c.b) * t,
        a: c.a
    )
}

func dMin(_ a: Double, _ b: Double) -> Double { min(a, b) }
func dMax(_ a: Double, _ b: Double) -> Double { max(a, b) }
func dClamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { min(max(v, lo), hi) }
func dLerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
    a + (b - a) * dClamp(t, 0.0, 1.0)
}
func smoothstep(_ t: Double) -> Double {
    let u = dClamp(t, 0.0, 1.0)
    return u * u * (3.0 - 2.0 * u)
}
func lerpPoint(_ a: DashPoint, _ b: DashPoint, _ t: Double) -> DashPoint {
    DashPoint(x: dLerp(a.x, b.x, t), y: dLerp(a.y, b.y, t))
}
func lerpRect(_ a: DashRect, _ b: DashRect, _ t: Double) -> DashRect {
    DashRect(
        x: dLerp(a.x, b.x, t),
        y: dLerp(a.y, b.y, t),
        width: dLerp(a.width, b.width, t),
        height: dLerp(a.height, b.height, t)
    )
}
func strLen(_ s: String) -> Int { s.count }
func iMin(_ a: Int, _ b: Int) -> Int { min(a, b) }
func iMax(_ a: Int, _ b: Int) -> Int { max(a, b) }
func iClamp(_ v: Int, _ lo: Int, _ hi: Int) -> Int { min(max(v, lo), hi) }
func dAbs(_ v: Double) -> Double { abs(v) }
func dSin(_ rad: Double) -> Double { sin(rad) }
func dCos(_ rad: Double) -> Double { cos(rad) }
func dExp(_ v: Double) -> Double { exp(v) }
func dRem(_ a: Double, _ b: Double) -> Double { a.truncatingRemainder(dividingBy: b) }
func roundInt(_ v: Double) -> Int { Int(v.rounded()) }
func ceilInt(_ v: Double) -> Int { Int(v.rounded(.up)) }
func ceilDouble(_ v: Double) -> Double { v.rounded(.up) }
func floorInt(_ v: Double) -> Int { Int(floor(v)) }
func toDouble(_ v: Int) -> Double { Double(v) }
func toInt(_ v: Double) -> Int { Int(v) }

func fmt0(_ v: Double) -> String { String(format: "%.0f", v) }
func fmt1(_ v: Double) -> String { String(format: "%.1f", v) }
func fmt2(_ v: Double) -> String { String(format: "%.2f", v) }
func fmtSigned2(_ v: Double) -> String { String(format: "%+.2f", v) }
func fmtInt2(_ v: Int) -> String { String(format: "%02d", v) }
func fmtDeg3(_ v: Double) -> String { String(format: "%03.0f", v) }

func formatPowerCompact(_ watts: Double?) -> String {
    NinebotThemeTelemetry.formatPower(watts, compact: true)
}

func snapshotClockSec(_ s: NinebotThemeTelemetry) -> Double {
    s.timestamp.timeIntervalSinceReferenceDate
}

func listMaxDouble(_ values: [Double], _ fallback: Double) -> Double {
    values.max() ?? fallback
}

/// Safely truncates a label to at most `maxChars` characters, appending `…` if trimmed.
func truncateLabel(_ text: String, _ maxChars: Int) -> String {
    guard maxChars > 1, text.count > maxChars else { return text }
    return String(text.prefix(maxChars - 1)) + "…"
}

/// Deterministic hash in [0, 1) matching across Swift & Kotlin (32-bit unsigned wrapping math).
func hashUnit(_ i: Int, _ salt: Int) -> Double {
    var x = UInt32(truncatingIfNeeded: i &* 374_761_393 &+ salt &* 668_265_263)
    x = (x ^ (x >> 13)) &* 1_274_126_177
    x = x ^ (x >> 16)
    return Double(x & 0xFFFF) / 65_536.0
}
