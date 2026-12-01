// Adapted from zyfzsi/NinebotDash v1.5.2, commit 6f69fda.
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
    func save()
    func restore()
    func clipRect(rect: DashRect)
    func clipPath(path: DashPath, evenOdd: Bool)
    func clipStrokedPath(path: DashPath, lineWidth: Double, cap: DashLineCap, join: DashLineJoin)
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
