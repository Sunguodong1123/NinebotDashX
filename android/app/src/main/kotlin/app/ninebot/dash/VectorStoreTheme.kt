package app.ninebot.dash

import android.util.JsonReader
import android.util.JsonToken
import com.zyfzsi.ninebotdash.renderer.DashColor
import com.zyfzsi.ninebotdash.renderer.DashPath
import com.zyfzsi.ninebotdash.renderer.DashRect
import com.zyfzsi.ninebotdash.renderer.DashTextAlign
import java.io.IOException

/** A versioned theme's validated drawing data. Paths are sealed before publication to renderers. */
internal class VectorStoreTheme(
    val paths: List<DashPath>,
    val background: List<Op>,
    val layers: List<Op>,
    val navigation: Boolean
) {
    enum class Signal { DRIVE, REGEN }
    enum class Value { DURATION, PEAK, PEAK_KM, DISTANCE, VOLTAGE, LOAD_LABEL }
    data class Paint(val color: DashColor, val signal: Signal? = null, val threshold: Double = 0.0, val active: DashColor = color)
    data class Ink(val path: Int, val color: DashColor)
    data class TextStyle(val x: Double, val y: Double, val size: Double, val color: DashColor, val align: DashTextAlign,
                         val skew: Double)

    sealed interface Op
    data class Rect(val frame: DashRect, val color: DashColor) : Op
    data class FillPath(val path: Int, val paint: Paint) : Op
    data class StrokePath(val path: Int, val color: DashColor, val width: Double) : Op
    data class Circle(val x: Double, val y: Double, val radius: Double, val color: DashColor) : Op
    data class Line(val x1: Double, val y1: Double, val x2: Double, val y2: Double, val width: Double, val paint: Paint) : Op
    data class Text(val text: String, val style: TextStyle) : Op
    data class Reading(val key: Value, val style: TextStyle, val fitWidth: Double, val lengthScale: Double, val padding: Double) : Op
    data class Speed(val box: DashRect, val color: DashColor, val digits: List<Int>, val advance: Double, val tail: Double,
                     val stretch: Double, val leftGap: Double, val rightGap: Double) : Op
    data class Power(val x: Double, val y: Double, val size: Double, val color: DashColor, val skew: Double) : Op
    data class Portrait(val rightShift: Double, val inks: List<Ink>) : Op
    data class Tires(val frame: DashRect, val color: DashColor) : Op
    data class NosTrack(val x1: Double, val y1: Double, val x2: Double, val y2: Double, val labelX: Double, val labelY: Double) : Op
    data class NosArc(val cx: Double, val cy: Double, val radius: Double, val start: Double, val end: Double,
                      val labelX: Double, val labelY: Double) : Op

    companion object {
        const val MAX_PACKAGE_BYTES = 2 * 1024 * 1024
        private const val MAX_PATHS = 160
        private const val MAX_PATH_COMMANDS = 30_000
        private const val MAX_DRAW_OPS = 180

        fun readPaths(reader: JsonReader): List<DashPath> {
            var commandCount = 0
            return reader.vectorArray(MAX_PATHS) {
                val path = DashPath()
                var first = true
                reader.beginArray()
                while (reader.hasNext()) {
                    if (++commandCount > MAX_PATH_COMMANDS) invalid()
                    reader.beginArray()
                    val operation = reader.vectorString(1)
                    if (first && operation != "M") invalid()
                    when (operation) {
                        "M" -> path.moveTo(reader.coordinate(), reader.coordinate())
                        "L" -> path.lineTo(reader.coordinate(), reader.coordinate())
                        "Q" -> path.quadTo(reader.coordinate(), reader.coordinate(), reader.coordinate(), reader.coordinate())
                        "Z" -> path.close()
                        else -> invalid()
                    }
                    reader.endArray()
                    first = false
                }
                reader.endArray()
                if (first) invalid()
                path.seal()
            }
        }

        fun readOps(reader: JsonReader): List<Op> = reader.vectorArray(MAX_DRAW_OPS) {
            reader.beginArray()
            val op = when (reader.vectorString(10)) {
                "rect" -> Rect(reader.vectorRect(), reader.vectorColor())
                "path" -> FillPath(reader.pathId(), reader.vectorPaint())
                "stroke" -> StrokePath(reader.pathId(), reader.vectorColor(), reader.positive(256.0))
                "circle" -> Circle(reader.coordinate(), reader.coordinate(), reader.positive(4096.0), reader.vectorColor())
                "line" -> Line(reader.coordinate(), reader.coordinate(), reader.coordinate(), reader.coordinate(),
                    reader.positive(256.0), reader.vectorPaint())
                "text" -> Text(reader.vectorString(80), reader.vectorTextStyle())
                "value" -> Reading(reader.vectorValue(), reader.vectorTextStyle(), reader.vectorNumber(0.0, 4096.0),
                    reader.vectorNumber(0.001, 4.0), reader.vectorNumber(0.0, 4.0))
                "speed" -> readSpeed(reader)
                "power" -> Power(reader.coordinate(), reader.coordinate(), reader.positive(256.0),
                    reader.vectorColor(), reader.vectorNumber(-1.0, 1.0))
                "portrait" -> readPortrait(reader)
                "tires" -> Tires(reader.vectorRect(), reader.vectorColor())
                "nosTrack" -> NosTrack(reader.coordinate(), reader.coordinate(), reader.coordinate(), reader.coordinate(),
                    reader.coordinate(), reader.coordinate())
                "nosArc" -> {
                    val cx = reader.coordinate()
                    val cy = reader.coordinate()
                    val radius = reader.positive(4096.0)
                    val start = reader.vectorNumber(-720.0, 720.0)
                    val end = reader.vectorNumber(-720.0, 720.0)
                    if (end < start) invalid()
                    NosArc(cx, cy, radius, start, end, reader.coordinate(), reader.coordinate())
                }
                else -> invalid()
            }
            reader.endArray()
            op
        }

        fun validated(paths: List<DashPath>, background: List<Op>, layers: List<Op>, navigation: Boolean): VectorStoreTheme {
            if (background.size + layers.size > MAX_DRAW_OPS || layers.none { it is Speed }) invalid()
            for (op in background + layers) {
                when (op) {
                    is FillPath -> if (op.path !in paths.indices) invalid()
                    is StrokePath -> if (op.path !in paths.indices) invalid()
                    is Portrait -> if (op.inks.any { it.path !in paths.indices }) invalid()
                    is Speed -> if (op.digits.any { it !in paths.indices }) invalid()
                    else -> Unit
                }
            }
            return VectorStoreTheme(paths, background, layers, navigation)
        }

        private fun readSpeed(reader: JsonReader): Speed {
            val box = reader.vectorRect()
            val color = reader.vectorColor()
            val digits = reader.vectorArray(10) { reader.pathId() }
            if (digits.size != 10) invalid()
            return Speed(box, color, digits, reader.positive(1024.0), reader.positive(1024.0),
                reader.vectorNumber(0.01, 4.0), reader.vectorNumber(-256.0, 256.0), reader.vectorNumber(-256.0, 256.0))
        }

        private fun readPortrait(reader: JsonReader): Portrait {
            val shift = reader.coordinate()
            val inks = reader.vectorArray(64) {
                reader.beginArray()
                val ink = Ink(reader.pathId(), reader.vectorColor())
                reader.endArray()
                ink
            }
            return Portrait(shift, inks)
        }

        private fun JsonReader.pathId(): Int {
            val index = vectorNumber(0.0, (MAX_PATHS - 1).toDouble())
            return index.toInt().takeIf { it.toDouble() == index } ?: invalid()
        }

        private fun JsonReader.vectorRect(): DashRect {
            beginArray()
            val frame = DashRect(coordinate(), coordinate(), positive(4096.0), positive(4096.0))
            endArray()
            return frame
        }

        private fun JsonReader.vectorColor(): DashColor {
            beginArray()
            val color = DashColor(vectorNumber(0.0, 255.0), vectorNumber(0.0, 255.0),
                vectorNumber(0.0, 255.0), vectorNumber(0.0, 1.0))
            endArray()
            return color
        }

        private fun JsonReader.vectorPaint(): Paint {
            val color = vectorColor()
            if (!hasNext()) return Paint(color)
            beginArray()
            val signal = when (vectorString(5)) {
                "drive" -> Signal.DRIVE
                "regen" -> Signal.REGEN
                else -> invalid()
            }
            val threshold = vectorNumber(0.0, 1.0)
            val active = vectorColor()
            endArray()
            return Paint(color, signal, threshold, active)
        }

        private fun JsonReader.vectorTextStyle(): TextStyle {
            val x = coordinate()
            val y = coordinate()
            val size = positive(256.0)
            val color = vectorColor()
            val align = when (vectorString(6)) {
                "left" -> DashTextAlign.LEFT
                "center" -> DashTextAlign.CENTER
                "right" -> DashTextAlign.RIGHT
                else -> invalid()
            }
            return TextStyle(x, y, size, color, align, vectorNumber(-1.0, 1.0))
        }

        private fun JsonReader.vectorValue(): Value = when (vectorString(10)) {
            "duration" -> Value.DURATION
            "peak" -> Value.PEAK
            "peakKm" -> Value.PEAK_KM
            "distance" -> Value.DISTANCE
            "voltage" -> Value.VOLTAGE
            "loadLabel" -> Value.LOAD_LABEL
            else -> invalid()
        }

        private fun JsonReader.coordinate(): Double = vectorNumber(-4096.0, 4096.0)

        private fun JsonReader.positive(max: Double): Double = vectorNumber(0.0, max).takeIf { it > 0 } ?: invalid()

        private fun JsonReader.vectorNumber(min: Double, max: Double): Double {
            if (peek() != JsonToken.NUMBER) invalid()
            val number = nextDouble()
            if (!number.isFinite() || number !in min..max) invalid()
            return number
        }

        private fun JsonReader.vectorString(limit: Int): String {
            if (peek() != JsonToken.STRING) invalid()
            val text = nextString()
            if (text.codePointCount(0, text.length) > limit) invalid()
            return text
        }

        private inline fun <T> JsonReader.vectorArray(limit: Int, readElement: () -> T): List<T> {
            val elements = ArrayList<T>()
            beginArray()
            while (hasNext()) {
                if (elements.size >= limit) invalid()
                elements.add(readElement())
            }
            endArray()
            return elements
        }

        private fun invalid(): Nothing = throw IOException("向量主题格式不兼容")
    }
}
