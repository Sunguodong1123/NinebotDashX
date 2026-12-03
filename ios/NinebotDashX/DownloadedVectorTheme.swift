import Foundation

/// The store sends an ordered drawing description. Geometry has no access to app state.
struct DownloadedVectorTheme: Decodable, Sendable {
    struct Color: Decodable, Sendable {
        let red: Double
        let green: Double
        let blue: Double
        let alpha: Double

        init(from decoder: Decoder) throws {
            var values = try decoder.unkeyedContainer()
            red = try values.number(in: 0...255)
            green = try values.number(in: 0...255)
            blue = try values.number(in: 0...255)
            alpha = try values.number(in: 0...1)
            try values.requireEnd()
        }
    }

    enum Curve: Decodable, Sendable {
        case move(Double, Double)
        case line(Double, Double)
        case quad(Double, Double, Double, Double)
        case close

        init(from decoder: Decoder) throws {
            var values = try decoder.unkeyedContainer()
            switch try values.decode(String.self) {
            case "M": self = try .move(values.coordinate(), values.coordinate())
            case "L": self = try .line(values.coordinate(), values.coordinate())
            case "Q": self = try .quad(values.coordinate(), values.coordinate(), values.coordinate(), values.coordinate())
            case "Z": self = .close
            default: throw ThemeStoreError.invalid
            }
            try values.requireEnd()
        }
    }

    enum Alignment: String, Decodable, Sendable {
        case left, center, right
    }

    enum ValueKey: String, Decodable, Sendable {
        case duration, peak, peakKm, distance, voltage, loadLabel
        case powerSign, powerNumber, powerUnit, powerCaption, batteryPercent, range
        case frontPressure, frontTemperature, rearPressure, rearTemperature

        var requiresV3: Bool {
            switch self {
            case .duration, .peak, .peakKm, .distance, .voltage, .loadLabel: return false
            default: return true
            }
        }
    }

    struct PaintColor: Decodable, Sendable {
        let normal: Color
        let regen: Color
        let nos: Color

        init(from decoder: Decoder) throws {
            var values = try decoder.unkeyedContainer()
            normal = try values.decode(Color.self)
            regen = try values.decode(Color.self)
            nos = try values.decode(Color.self)
            try values.requireEnd()
        }
    }

    struct GradientStop: Decodable, Sendable {
        let position: Double
        let color: PaintColor

        init(from decoder: Decoder) throws {
            var values = try decoder.unkeyedContainer()
            position = try values.number(in: 0...1)
            color = try values.decode(PaintColor.self)
            try values.requireEnd()
        }
    }

    struct Modifier: Decodable, Sendable {
        enum Signal: String, Decodable, Sendable { case drive, regen }
        let signal: Signal
        let threshold: Double
        let activeColor: Color

        init(from decoder: Decoder) throws {
            var values = try decoder.unkeyedContainer()
            signal = try values.decode(Signal.self)
            threshold = try values.number(in: 0...1)
            activeColor = try values.decode(Color.self)
            try values.requireEnd()
        }
    }

    struct TextStyle: Sendable {
        let x: Double
        let y: Double
        let size: Double
        let color: Color
        let align: Alignment
        let skew: Double

        init(from values: inout UnkeyedDecodingContainer) throws {
            x = try values.coordinate()
            y = try values.coordinate()
            size = try values.positive(maximum: 256)
            color = try values.decode(Color.self)
            align = try values.decode(Alignment.self)
            skew = try values.number(in: -1...1)
        }
    }

    struct Ink: Decodable, Sendable {
        let path: Int
        let color: Color

        init(from decoder: Decoder) throws {
            var values = try decoder.unkeyedContainer()
            path = try values.pathIndex()
            color = try values.decode(Color.self)
            try values.requireEnd()
        }
    }

    enum Operation: Decodable, Sendable {
        case rect(CGRect, Color)
        case path(Int, Color, Modifier?)
        case stroke(Int, Color, Double)
        case circle(Double, Double, Double, Color)
        case line(Double, Double, Double, Double, Double, Color, Modifier?)
        case text(String, TextStyle)
        case value(ValueKey, TextStyle, fitWidth: Double, lengthScale: Double, padding: Double, navYOffset: Double?)
        case speed(CGRect, Color, [Int], advance: Double, tail: Double, stretch: Double, leftGap: Double, rightGap: Double)
        case power(Double, Double, Double, Color, Double)
        case portrait(Double, [Ink])
        case tires(CGRect, Color)
        case nosTrack(Double, Double, Double, Double, Double, Double)
        case nosArc(Double, Double, Double, Double, Double, Double, Double)
        case paintLinear(Int, Double, Double, Double, Double, [GradientStop])
        case paintRadial(Int, Double, Double, Double, Double, [GradientStop])
        case paintStroke(Int, Double, PaintColor)
        case nosBar(CGRect, Double, Double, Double, Color, Color)
        case batteryBar(CGRect, Color, Color)

        init(from decoder: Decoder) throws {
            var fields = try decoder.unkeyedContainer()
            switch try fields.decode(String.self) {
            case "rect":
                self = try .rect(fields.rect(), fields.decode(Color.self))
            case "path":
                let index = try fields.pathIndex()
                let color = try fields.decode(Color.self)
                self = try .path(index, color, fields.isAtEnd ? nil : fields.decode(Modifier.self))
            case "stroke":
                self = try .stroke(fields.pathIndex(), fields.decode(Color.self), fields.positive(maximum: 256))
            case "circle":
                self = try .circle(fields.coordinate(), fields.coordinate(), fields.positive(maximum: 4096),
                                   fields.decode(Color.self))
            case "line":
                let x1 = try fields.coordinate()
                let y1 = try fields.coordinate()
                let x2 = try fields.coordinate()
                let y2 = try fields.coordinate()
                let width = try fields.positive(maximum: 256)
                let color = try fields.decode(Color.self)
                self = try .line(x1, y1, x2, y2, width, color, fields.isAtEnd ? nil : fields.decode(Modifier.self))
            case "text":
                let literal = try fields.decode(String.self)
                guard literal.unicodeScalars.count <= 80 else { throw ThemeStoreError.invalid }
                self = try .text(literal, TextStyle(from: &fields))
            case "value":
                let key = try fields.decode(ValueKey.self)
                let style = try TextStyle(from: &fields)
                let fit = try fields.number(in: 0...4096)
                let scale = try fields.number(in: 0.001...4)
                let padding = try fields.number(in: 0...4)
                self = try .value(key, style, fitWidth: fit, lengthScale: scale, padding: padding,
                                  navYOffset: fields.isAtEnd ? nil : fields.number(in: -480...480))
            case "speed":
                let frame = try fields.rect()
                let color = try fields.decode(Color.self)
                let digits = try fields.decode([Int].self)
                guard digits.count == 10 else { throw ThemeStoreError.invalid }
                let advance = try fields.positive(maximum: 1024)
                let tail = try fields.positive(maximum: 1024)
                let stretch = try fields.number(in: 0.01...4)
                let left = try fields.number(in: -256...256)
                let right = try fields.number(in: -256...256)
                self = .speed(frame, color, digits, advance: advance, tail: tail, stretch: stretch,
                              leftGap: left, rightGap: right)
            case "power":
                self = try .power(fields.coordinate(), fields.coordinate(), fields.positive(maximum: 256),
                                  fields.decode(Color.self), fields.number(in: -1...1))
            case "portrait":
                let translation = try fields.coordinate()
                let inks = try fields.decode([Ink].self)
                guard (1...64).contains(inks.count) else { throw ThemeStoreError.invalid }
                self = .portrait(translation, inks)
            case "tires":
                self = try .tires(fields.rect(), fields.decode(Color.self))
            case "nosTrack":
                self = try .nosTrack(fields.coordinate(), fields.coordinate(), fields.coordinate(),
                                     fields.coordinate(), fields.coordinate(), fields.coordinate())
            case "nosArc":
                let cx = try fields.coordinate()
                let cy = try fields.coordinate()
                let radius = try fields.positive(maximum: 4096)
                let start = try fields.number(in: -720...720)
                let end = try fields.number(in: -720...720)
                let labelX = try fields.coordinate()
                let labelY = try fields.coordinate()
                guard end > start, end - start <= 360 else { throw ThemeStoreError.invalid }
                self = .nosArc(cx, cy, radius, start, end, labelX, labelY)
            case "paintLinear":
                let path = try fields.pathIndex()
                let x1 = try fields.coordinate()
                let y1 = try fields.coordinate()
                let x2 = try fields.coordinate()
                let y2 = try fields.coordinate()
                guard x1 != x2 || y1 != y2 else { throw ThemeStoreError.invalid }
                self = try .paintLinear(path, x1, y1, x2, y2, fields.gradient())
            case "paintRadial":
                self = try .paintRadial(fields.pathIndex(), fields.coordinate(), fields.coordinate(),
                                        fields.positive(maximum: 4096), fields.positive(maximum: 4096),
                                        fields.gradient())
            case "paintStroke":
                self = try .paintStroke(fields.pathIndex(), fields.positive(maximum: 256), fields.decode(PaintColor.self))
            case "nosBar":
                self = try .nosBar(fields.rect(), fields.coordinate(), fields.coordinate(),
                                    fields.positive(maximum: 256), fields.decode(Color.self), fields.decode(Color.self))
            case "batteryBar":
                self = try .batteryBar(fields.rect(), fields.decode(Color.self), fields.decode(Color.self))
            default:
                throw ThemeStoreError.invalid
            }
            try fields.requireEnd()
        }

        func hasValidReferences(pathCount: Int) -> Bool {
            func valid(_ index: Int) -> Bool { index >= 0 && index < pathCount }
            switch self {
            case .path(let index, _, _), .stroke(let index, _, _), .paintStroke(let index, _, _),
                 .paintLinear(let index, _, _, _, _, _), .paintRadial(let index, _, _, _, _, _): return valid(index)
            case .speed(_, _, let digits, _, _, _, _, _): return digits.allSatisfy(valid)
            case .portrait(_, let inks): return inks.allSatisfy { valid($0.path) }
            default: return true
            }
        }

        func pathCost(in paths: [[Curve]]) -> Int {
            switch self {
            case .path(let index, _, _), .stroke(let index, _, _), .paintStroke(let index, _, _),
                 .paintLinear(let index, _, _, _, _, _), .paintRadial(let index, _, _, _, _, _):
                return paths[index].count
            case .speed(_, _, let digits, _, _, _, _, _):
                return 4 * (digits.map { paths[$0].count }.max() ?? 0)
            case .portrait(_, let inks):
                return inks.reduce(0) { $0 + paths[$1.path].count }
            default: return 0
            }
        }

        var requiresV3: Bool {
            switch self {
            case .value(let key, _, _, _, _, let offset): return key.requiresV3 || offset != nil
            case .paintLinear, .paintRadial, .paintStroke, .nosBar, .batteryBar: return true
            default: return false
            }
        }

        var isDecoration: Bool {
            switch self {
            case .rect, .path, .stroke, .circle, .line, .text, .paintLinear, .paintRadial, .paintStroke: return true
            default: return false
            }
        }

        var displaysSpeed: Bool {
            if case .speed = self { return true }
            return false
        }
    }

    private enum CodingKeys: String, CodingKey { case schema, paths, background, layers, navigation, navigationFrame }
    let schema: Int
    let paths: [[Curve]]
    let background: [Operation]
    let layers: [Operation]
    let navigation: Bool
    let navigationFrame: CGRect?

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        let schema = try fields.decodeIfPresent(Int.self, forKey: .schema) ?? 2
        guard schema == 2 || schema == 3 else { throw ThemeStoreError.invalid }
        self.schema = schema
        var pathValues = try fields.nestedUnkeyedContainer(forKey: .paths)
        guard let pathCount = pathValues.count, pathCount > 0 && pathCount <= 160 else { throw ThemeStoreError.invalid }
        var paths: [[Curve]] = []
        var curveCount = 0
        while !pathValues.isAtEnd {
            var items = try pathValues.nestedUnkeyedContainer()
            guard let count = items.count, count > 0, count <= 30_000 - curveCount else { throw ThemeStoreError.invalid }
            var path: [Curve] = []
            var hasStart = false
            while !items.isAtEnd {
                let curve = try items.decode(Curve.self)
                switch curve {
                case .move: hasStart = true
                case .line, .quad: guard hasStart else { throw ThemeStoreError.invalid }
                case .close:
                    guard hasStart else { throw ThemeStoreError.invalid }
                    hasStart = false
                }
                path.append(curve)
            }
            paths.append(path)
            curveCount += count
        }
        self.paths = paths
        background = try Self.operations(fields.nestedUnkeyedContainer(forKey: .background),
                                         maximum: 180, pathCount: pathCount)
        layers = try Self.operations(fields.nestedUnkeyedContainer(forKey: .layers),
                                     maximum: 180 - background.count, pathCount: pathCount)
        navigation = try fields.decode(Bool.self, forKey: .navigation)
        if fields.contains(.navigationFrame) {
            guard schema == 3, navigation else { throw ThemeStoreError.invalid }
            var rawFrame = try fields.nestedUnkeyedContainer(forKey: .navigationFrame)
            let frame = try CGRect(x: rawFrame.coordinate(), y: rawFrame.coordinate(),
                                   width: rawFrame.positive(maximum: 848), height: rawFrame.positive(maximum: 480))
            try rawFrame.requireEnd()
            guard frame.minX >= 0, frame.maxX <= 848, frame.minY >= 48, frame.maxY <= 480 else {
                throw ThemeStoreError.invalid
            }
            navigationFrame = frame
        } else {
            navigationFrame = nil
        }
        let commands = background + layers
        if schema == 2 {
            guard !commands.contains(where: \.requiresV3) else { throw ThemeStoreError.invalid }
        } else {
            guard background.allSatisfy(\.isDecoration),
                  commands.reduce(0, { $0 + $1.pathCost(in: paths) }) <= 60_000 else {
                throw ThemeStoreError.invalid
            }
        }
        guard layers.contains(where: \.displaysSpeed) else { throw ThemeStoreError.invalid }
    }

    private static func operations(_ input: UnkeyedDecodingContainer, maximum: Int,
                                   pathCount: Int) throws -> [Operation] {
        guard let count = input.count, count <= maximum else { throw ThemeStoreError.invalid }
        var input = input
        var operations: [Operation] = []
        while !input.isAtEnd {
            let operation = try input.decode(Operation.self)
            guard operation.hasValidReferences(pathCount: pathCount) else { throw ThemeStoreError.invalid }
            operations.append(operation)
        }
        return operations
    }
}

private extension UnkeyedDecodingContainer {
    mutating func number(in range: ClosedRange<Double>) throws -> Double {
        let value = try decode(Double.self)
        guard value.isFinite, range.contains(value) else { throw ThemeStoreError.invalid }
        return value
    }

    mutating func positive(maximum: Double) throws -> Double {
        let value = try number(in: 0...maximum)
        guard value > 0 else { throw ThemeStoreError.invalid }
        return value
    }

    mutating func coordinate() throws -> Double { try number(in: -4096...4096) }

    mutating func rect() throws -> CGRect {
        var rect = try nestedUnkeyedContainer()
        let result = try CGRect(x: rect.coordinate(), y: rect.coordinate(),
                                width: rect.positive(maximum: 4096), height: rect.positive(maximum: 4096))
        try rect.requireEnd()
        return result
    }

    mutating func pathIndex() throws -> Int {
        let value = try decode(Int.self)
        guard (0..<160).contains(value) else { throw ThemeStoreError.invalid }
        return value
    }

    mutating func gradient() throws -> [DownloadedVectorTheme.GradientStop] {
        var values = try nestedUnkeyedContainer()
        guard let count = values.count, (2...8).contains(count) else { throw ThemeStoreError.invalid }
        var stops: [DownloadedVectorTheme.GradientStop] = []
        while !values.isAtEnd {
            let stop = try values.decode(DownloadedVectorTheme.GradientStop.self)
            guard stops.last.map({ $0.position < stop.position }) ?? (stop.position == 0) else {
                throw ThemeStoreError.invalid
            }
            stops.append(stop)
        }
        guard stops.last?.position == 1 else { throw ThemeStoreError.invalid }
        return stops
    }

    func requireEnd() throws {
        guard isAtEnd else { throw ThemeStoreError.invalid }
    }
}
