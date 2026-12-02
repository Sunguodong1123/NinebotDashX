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
        case value(ValueKey, TextStyle, fitWidth: Double, lengthScale: Double, padding: Double)
        case speed(CGRect, Color, [Int], advance: Double, tail: Double, stretch: Double, leftGap: Double, rightGap: Double)
        case power(Double, Double, Double, Color, Double)
        case portrait(Double, [Ink])
        case tires(CGRect, Color)
        case nosTrack(Double, Double, Double, Double, Double, Double)
        case nosArc(Double, Double, Double, Double, Double, Double, Double)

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
                self = .value(key, style, fitWidth: fit, lengthScale: scale, padding: padding)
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
            default:
                throw ThemeStoreError.invalid
            }
            try fields.requireEnd()
        }

        func hasValidReferences(pathCount: Int) -> Bool {
            func valid(_ index: Int) -> Bool { index >= 0 && index < pathCount }
            switch self {
            case .path(let index, _, _), .stroke(let index, _, _): return valid(index)
            case .speed(_, _, let digits, _, _, _, _, _): return digits.allSatisfy(valid)
            case .portrait(_, let inks): return inks.allSatisfy { valid($0.path) }
            default: return true
            }
        }

        var displaysSpeed: Bool {
            if case .speed = self { return true }
            return false
        }
    }

    private enum CodingKeys: String, CodingKey { case paths, background, layers, navigation }
    let paths: [[Curve]]
    let background: [Operation]
    let layers: [Operation]
    let navigation: Bool

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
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

    func requireEnd() throws {
        guard isAtEnd else { throw ThemeStoreError.invalid }
    }
}
