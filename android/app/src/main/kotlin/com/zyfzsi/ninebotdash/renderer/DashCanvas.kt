// From NinebotDash v1.6.0 (4ed3b90), zyfzsi and contributors, GPL-3.0.
// NinebotDashX uses its own telemetry, wallpaper and navigation; local adaptations are noted.
package com.zyfzsi.ninebotdash.renderer

import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot
import java.util.Locale
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

// Cross-Platform DashCanvas Primitives (Kotlin Twin of Sources/NinebotDashCore/Themes/DashCanvas.swift)
// Keep signatures strictly synchronized with DashCanvas.swift so auto-generated themes compile untouched.

const val DASH_WIDTH: Double = 848.0
const val DASH_HEIGHT: Double = 480.0
const val DASH_PI: Double = 3.141592653589793

val NINEBOT_TOP_BAR = DashRect(x = 0.0, y = 0.0, width = 848.0, height = 48.0)
val NINEBOT_RIGHT_BOX = DashRect(x = 616.0, y = 48.0, width = 228.0, height = 220.0)
val NINEBOT_LEFT_NAV_BOX = DashRect(x = 4.0, y = 48.0, width = 228.0, height = 220.0)

data class DashColor(
    val r: Double,
    val g: Double,
    val b: Double,
    val a: Double = 1.0
)

data class DashPoint(
    val x: Double,
    val y: Double
)

data class DashRect(
    val x: Double,
    val y: Double,
    val width: Double,
    val height: Double
) {
    val minX: Double get() = x
    val minY: Double get() = y
    val maxX: Double get() = x + width
    val maxY: Double get() = y + height
    val midX: Double get() = x + width * 0.5
    val midY: Double get() = y + height * 0.5

    fun insetBy(dx: Double, dy: Double): DashRect =
        DashRect(x = x + dx, y = y + dy, width = width - dx * 2.0, height = height - dy * 2.0)
}

enum class DashFontWeight {
    MEDIUM,
    SEMIBOLD,
    BOLD,
    HEAVY
}

enum class DashTextAlign {
    LEFT,
    CENTER,
    RIGHT
}

enum class DashLineCap {
    BUTT,
    ROUND,
    SQUARE
}

enum class DashLineJoin {
    MITER,
    ROUND,
    BEVEL
}

sealed class DashPathOp {
    data class MoveTo(val x: Double, val y: Double) : DashPathOp()
    data class LineTo(val x: Double, val y: Double) : DashPathOp()
    data class QuadTo(val cpx: Double, val cpy: Double, val x: Double, val y: Double) : DashPathOp()
    data class AddRect(val rect: DashRect) : DashPathOp()
    data class AddRoundedRect(val rect: DashRect, val radius: Double) : DashPathOp()
    data object Close : DashPathOp()
}

class DashPath {
    private val _ops = mutableListOf<DashPathOp>()
    val ops: List<DashPathOp> get() = _ops
    internal var isSealed = false
        private set

    internal fun seal(): DashPath {
        isSealed = true
        return this
    }

    private fun append(op: DashPathOp) {
        check(!isSealed)
        _ops.add(op)
    }

    fun moveTo(x: Double, y: Double) {
        append(DashPathOp.MoveTo(x, y))
    }

    fun lineTo(x: Double, y: Double) {
        append(DashPathOp.LineTo(x, y))
    }

    fun quadTo(cpx: Double, cpy: Double, x: Double, y: Double) {
        append(DashPathOp.QuadTo(cpx, cpy, x, y))
    }

    fun addRect(rect: DashRect) {
        append(DashPathOp.AddRect(rect))
    }

    fun addRoundedRect(rect: DashRect, radius: Double) {
        append(DashPathOp.AddRoundedRect(rect, radius))
    }

    fun addPath(other: DashPath) {
        check(!isSealed)
        _ops.addAll(other.ops)
    }

    fun close() {
        append(DashPathOp.Close)
    }
}

enum class KeepoutAnchor {
    NONE, TOP_RIGHT, TOP_LEFT, BOTTOM_RIGHT, BOTTOM_LEFT
}

data class DashScreenProfile(
    val id: String,
    val width: Double,
    val height: Double,
    val physicalInches: Double,
    val topInset: Double = 0.0,
    val bottomInset: Double = 0.0,
    val leftInset: Double = 0.0,
    val rightInset: Double = 0.0,
    val floatingAnchor: KeepoutAnchor = KeepoutAnchor.NONE,
    val floatingKeepout: DashRect? = null,
    val extraKeepouts: List<DashRect> = emptyList()
) {
    companion object {
        val FIVE_INCH = DashScreenProfile(
            id = "5inch", width = DASH_WIDTH, height = DASH_HEIGHT, physicalInches = 5.0,
            topInset = NINEBOT_TOP_BAR.maxY, floatingAnchor = KeepoutAnchor.TOP_RIGHT,
            floatingKeepout = NINEBOT_RIGHT_BOX
        )
    }
}

interface DashCanvas {
    val screen: DashScreenProfile get() = DashScreenProfile.FIVE_INCH
    val hasWallpaper: Boolean get() = false
    val usesCenterNOSGlow: Boolean get() = false
    fun drawWallpaper() = Unit
    fun drawNOSBackdrop() = Unit
    fun drawNavigationViewport(bounds: DashRect, alpha: Double) = Unit
    fun save()
    fun restore()
    fun translate(dx: Double, dy: Double)
    fun scale(sx: Double, sy: Double)
    fun clipRect(rect: DashRect)
    fun clipPath(path: DashPath, evenOdd: Boolean = false)
    fun clipStrokedPath(
        path: DashPath,
        lineWidth: Double,
        cap: DashLineCap = DashLineCap.BUTT,
        join: DashLineJoin = DashLineJoin.MITER
    )
    fun clipOutNinebotKeepouts()
    fun setShadow(blur: Double, color: DashColor)
    fun clearShadow()
    fun fillRect(rect: DashRect, color: DashColor)
    fun fillPath(path: DashPath, color: DashColor)
    fun strokePath(
        path: DashPath,
        color: DashColor,
        lineWidth: Double,
        cap: DashLineCap = DashLineCap.BUTT,
        join: DashLineJoin = DashLineJoin.MITER,
        dash: List<Double>? = null
    )
    fun fillCircle(cx: Double, cy: Double, radius: Double, color: DashColor)
    fun drawLine(
        x1: Double,
        y1: Double,
        x2: Double,
        y2: Double,
        color: DashColor,
        width: Double,
        cap: DashLineCap = DashLineCap.ROUND
    )
    fun drawArc(
        cx: Double,
        cy: Double,
        radius: Double,
        startDeg: Double,
        endDeg: Double,
        color: DashColor,
        lineWidth: Double,
        cap: DashLineCap = DashLineCap.BUTT
    )
    fun drawPill(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double)
    fun drawSolidCard(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double = 14.0)
    fun drawGlassCard(rect: DashRect)
    fun fillLinearGradient(
        rect: DashRect,
        x1: Double,
        y1: Double,
        x2: Double,
        y2: Double,
        colors: List<DashColor>,
        locations: List<Double>? = null
    )
    fun drawRadialGlow(cx: Double, cy: Double, radius: Double, innerColor: DashColor, outerColor: DashColor)
    fun drawRadialGradient(
        cx: Double,
        cy: Double,
        radius: Double,
        colors: List<DashColor>,
        locations: List<Double>
    )
    fun drawText(
        text: String,
        x: Double,
        y: Double,
        size: Double,
        weight: DashFontWeight,
        color: DashColor,
        align: DashTextAlign,
        monoDigits: Boolean = false,
        glowColor: DashColor? = null,
        skew: Double = 0.0,
        kern: Double = 0.0,
        strokeColor: DashColor? = null,
        strokeWidthPercent: Double = 0.0
    )
    fun drawGradientText(
        text: String,
        x: Double,
        y: Double,
        size: Double,
        colors: List<DashColor>,
        glowColor: DashColor,
        skew: Double = 0.0,
        align: DashTextAlign = DashTextAlign.CENTER,
        kern: Double = 0.0,
        horizontal: Boolean = false
    )
    fun drawImage(
        name: String,
        cx: Double,
        cy: Double,
        width: Double,
        height: Double,
        anchorX: Double = 0.5,
        anchorY: Double = 0.5,
        rotationDeg: Double = 0.0,
        scaleX: Double = 1.0,
        scaleY: Double = 1.0,
        alpha: Double = 1.0,
        additive: Boolean = false
    )
}

// MARK: - Platform-Agnostic Helpers (Exact Twin of DashCanvas.swift)

fun rgba(r: Double, g: Double, b: Double, a: Double = 1.0): DashColor =
    DashColor(r = r, g = g, b = b, a = a)

fun withAlpha(c: DashColor, a: Double): DashColor =
    DashColor(r = c.r, g = c.g, b = c.b, a = a)

fun mixColor(a: DashColor, b: DashColor, k: Double): DashColor {
    val t = dClamp(k, 0.0, 1.0)
    return DashColor(
        r = a.r + (b.r - a.r) * t,
        g = a.g + (b.g - a.g) * t,
        b = a.b + (b.b - a.b) * t,
        a = a.a + (b.a - a.a) * t
    )
}

fun lightenColor(c: DashColor, k: Double): DashColor {
    val t = dClamp(k, 0.0, 1.0)
    return DashColor(
        r = c.r + (255.0 - c.r) * t,
        g = c.g + (255.0 - c.g) * t,
        b = c.b + (255.0 - c.b) * t,
        a = c.a
    )
}

fun dMin(a: Double, b: Double): Double = min(a, b)
fun dMax(a: Double, b: Double): Double = max(a, b)
fun dClamp(v: Double, lo: Double, hi: Double): Double = min(max(v, lo), hi)
fun dLerp(a: Double, b: Double, t: Double): Double =
    a + (b - a) * dClamp(t, 0.0, 1.0)
fun smoothstep(t: Double): Double {
    val u = dClamp(t, 0.0, 1.0)
    return u * u * (3.0 - 2.0 * u)
}
fun lerpPoint(a: DashPoint, b: DashPoint, t: Double): DashPoint =
    DashPoint(x = dLerp(a.x, b.x, t), y = dLerp(a.y, b.y, t))
fun lerpRect(a: DashRect, b: DashRect, t: Double): DashRect =
    DashRect(
        x = dLerp(a.x, b.x, t), y = dLerp(a.y, b.y, t),
        width = dLerp(a.width, b.width, t), height = dLerp(a.height, b.height, t)
    )
fun strLen(s: String): Int = s.length
fun iMin(a: Int, b: Int): Int = min(a, b)
fun iMax(a: Int, b: Int): Int = max(a, b)
fun iClamp(v: Int, lo: Int, hi: Int): Int = min(max(v, lo), hi)
fun dAbs(v: Double): Double = abs(v)
fun dSin(rad: Double): Double = sin(rad)
fun dCos(rad: Double): Double = cos(rad)
fun dExp(v: Double): Double = exp(v)
fun dRem(a: Double, b: Double): Double = a % b
fun roundInt(v: Double): Int = if (v >= 0.0) floor(v + 0.5).toInt() else ceil(v - 0.5).toInt()
fun ceilInt(v: Double): Int = ceil(v).toInt()
fun ceilDouble(v: Double): Double = ceil(v)
fun floorInt(v: Double): Int = floor(v).toInt()
fun toDouble(v: Int): Double = v.toDouble()
fun toInt(v: Double): Int = v.toInt()

fun fmt0(v: Double): String = if (v.isFinite()) String.format(Locale.US, "%.0f", v) else "—"
fun fmt1(v: Double): String = if (v.isFinite()) String.format(Locale.US, "%.1f", v) else "—"
fun fmt2(v: Double): String = if (v.isFinite()) String.format(Locale.US, "%.2f", v) else "—"
fun fmtSigned2(v: Double): String = String.format(Locale.US, "%+.2f", v)
fun fmtInt2(v: Int): String = String.format(Locale.US, "%02d", v)
fun fmtDeg3(v: Double): String = String.format(Locale.US, "%03.0f", v)

fun formatPowerCompact(watts: Double?): String =
    TelemetrySnapshot.formatPower(watts, compact = true)

fun snapshotClockSec(s: TelemetrySnapshot): Double =
    s.timestampMs.toDouble() / 1000.0

fun listMaxDouble(values: List<Double>, fallback: Double): Double =
    values.maxOrNull() ?: fallback

fun truncateLabel(text: String, maxChars: Int): String {
    if (maxChars <= 1) return text
    val cpCount = text.codePointCount(0, text.length)
    if (cpCount <= maxChars) return text
    val endIndex = text.offsetByCodePoints(0, maxChars - 1)
    return text.substring(0, endIndex) + "…"
}

/**
 * Deterministic hash in [0, 1) matching Swift's 32-bit unsigned wrapping math bit-for-bit.
 */
fun hashUnit(i: Int, salt: Int): Double {
    var x: UInt = i.toUInt() * 374_761_393u + salt.toUInt() * 668_265_263u
    x = (x xor (x shr 13)) * 1_274_126_177u
    x = x xor (x shr 16)
    return (x and 0xFFFFu).toDouble() / 65_536.0
}
