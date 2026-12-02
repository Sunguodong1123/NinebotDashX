import Foundation

/// Read-only fields used by the dashboard in an authenticated V2 session.
enum StockVehicleField: UInt8, CaseIterable {
    case battery = 0xb5
    case range = 0x25
    case power = 0xbd
    case preciseRange = 0xaf
    case speed = 0x26
    case tires = 0x8a
    case tripDistance = 0xb9
    case runningTime = 0xba
    case nos = 0x5e

    static let display: UInt8 = 0x01
    static let bluetooth: UInt8 = 0x04
    static let phone: UInt8 = 0x3e
    static let read: UInt8 = 0x01
    static let reply: UInt8 = 0x04

    private var board: UInt8 { self == .tires ? Self.bluetooth : Self.display }

    var request: VehicleBLEFrame {
        // rTirePressureRealTimeInfo is on the Bluetooth board.
        VehicleBLEFrame(src: Self.phone, dst: board, command: Self.read, index: rawValue,
                        payload: Data([self == .tires ? UInt8(StockTires.payloadLength) : 2]))
    }

    func matchesReply(_ frame: VehicleBLEFrame) -> Bool {
        frame.src == board && frame.dst == Self.phone && frame.command == Self.reply && frame.index == rawValue
    }

    var interval: TimeInterval {
        switch self {
        case .tires: return 30
        case .speed: return 0.5
        case .power, .nos: return 0.25
        default: return 2.5
        }
    }
    var lifetime: TimeInterval {
        switch self {
        case .tires: return 75
        case .speed: return 1.5
        case .power, .nos: return 2.5
        default: return 9
        }
    }
    var timeout: TimeInterval {
        switch self {
        case .tires: return 1.25
        case .tripDistance, .runningTime: return 0.5
        case .nos: return 0.35
        default: return 0.8
        }
    }
    var label: String {
        switch self {
        case .battery: return "原厂电量"
        case .range: return "常规续航 0x25"
        case .preciseRange: return "精准续航 0xAF"
        case .power: return "车辆功率"
        case .speed: return "车辆速度 0x26"
        case .tires: return "原厂胎压与胎温"
        case .tripDistance: return "原车本次里程"
        case .runningTime: return "原车运行时长"
        case .nos: return "原厂 NOS 余量"
        }
    }

    func decode(_ bytes: Data) -> Double? {
        guard let low = bytes.first else { return nil }
        if self == .battery {
            return bytes.count <= 2 && low <= 100 ? Double(low) : nil
        }
        guard bytes.count == 2 else { return nil }
        let word = UInt16(low) | (UInt16(bytes[bytes.index(after: bytes.startIndex)]) << 8)
        switch self {
        // The authenticated Gen2 MMAX90 capture reports trip distance in tenths of a km.
        case .range, .preciseRange, .tripDistance: return word == .max ? nil : Double(word) / 10
        case .runningTime: return word == .max ? nil : Double(word)
        case .power: return Double(Int16(bitPattern: word))
        case .speed: return word <= 3000 ? Double(word) / 10 : nil
        // OpenNinebot's MMAX90 Gen2 mapping. Drop unknown encodings and sentinels.
        case .nos: return (256...356).contains(word) ? Double(word - 256) : nil
        case .battery, .tires: return nil
        }
    }
}

struct StockTires: Equatable {
    static let payloadLength = 10
    static let example = Self(frontPressureBar: 2.4, frontTemperatureC: 25,
                              rearPressureBar: 2.6, rearTemperatureC: 30)
    var frontPressureBar: Double?
    var frontTemperatureC: Double?
    var rearPressureBar: Double?
    var rearTemperatureC: Double?

    var hasSamples: Bool {
        frontPressureBar != nil || frontTemperatureC != nil || rearPressureBar != nil || rearTemperatureC != nil
    }

    // NinebotDash v1.6.0 TPMS display thresholds.
    static func alertLevel(pressureBar: Double?, temperatureC: Double?) -> Int {
        let pressure = pressureBar ?? .nan
        let temperature = temperatureC ?? .nan
        if (pressure.isFinite && (pressure < 1.55 || pressure > 3.35)) ||
            (temperature.isFinite && temperature >= 62) {
            return 2
        }
        if (pressure.isFinite && (pressure < 1.85 || pressure > 3.10)) ||
            (temperature.isFinite && temperature >= 52) {
            return 1
        }
        return 0
    }

    static func decode(_ data: Data) -> Self? {
        guard data.count >= payloadLength else { return nil }
        let bytes = Array(data.prefix(6))
        func sample(_ offset: Int) -> Double? {
            bytes[offset] == 0 ? nil : Double(bytes[offset])
        }
        // M5 P tire_pressure layout. Each word stores rear in the low byte and front in the high byte.
        return Self(frontPressureBar: sample(3).map { $0 / 50 },
                    frontTemperatureC: sample(5).map { $0 - 40 },
                    rearPressureBar: sample(2).map { $0 / 50 },
                    rearTemperatureC: sample(4).map { $0 - 40 })
    }
}

struct StockVehicleReadings {
    var batteryPercent: Int?
    var rangeKm: Double?
    var watts: Double?
    var speedKph: Double?
    var speedRequestAt: TimeInterval?
    var rangeMode: VehicleRangeMode = .standard
    var tires = StockTires()
    var tripDistanceKm: Double?
    var runningTimeSec: TimeInterval?
    var nosPercent: Int?
    var nosReleaseStartedAt: TimeInterval?

    static func rangeText(_ km: Double?) -> String {
        km.map { String(format: "%.1f km", $0) } ?? "—"
    }

    func apply(to snapshot: inout TelemetrySnapshot) {
        if let batteryPercent {
            snapshot.batteryPercent = batteryPercent
            snapshot.batterySource = .vehicleBLE
        }
        if let watts { snapshot.vehiclePowerWatts = watts }
        snapshot.vehicleRangeKm = rangeKm
        snapshot.stockVehicle = self
    }
}

enum VehicleRangeMode: String, CaseIterable {
    case standard = "常规"
    case precise = "精准"

    var field: StockVehicleField { self == .precise ? .preciseRange : .range }
}

struct StockVehicleTelemetry {
    private struct Sample {
        let value: Double
        let time: TimeInterval
        let requestAt: TimeInterval
    }

    private var samples: [StockVehicleField: Sample] = [:]
    private var tireSample: (value: StockTires, time: TimeInterval)?
    private var due: [StockVehicleField: TimeInterval] = [:]
    private var failed: Set<StockVehicleField> = []
    private var cursor = 0
    private var pending: (field: StockVehicleField, requestedAt: TimeInterval, deadline: TimeInterval)?
    private var expeditedBrakeAt: TimeInterval?
    private var nosRelease: (onset: TimeInterval, expires: TimeInterval)?
    private var pendingNosDropAt: TimeInterval?
    private var retriedNosTimeout = false
    private static let nosDecreaseWindow: TimeInterval = 1.6
    private static let nosPowerWindow: TimeInterval = 1.25
    private static let nosPowerConfirmationWindow: TimeInterval = 0.4
    private static let nosReleaseHold: TimeInterval = 1.25

    private(set) var rangeMode: VehicleRangeMode
    private var pendingRangeObsolete = false

    init(rangeMode: VehicleRangeMode = .standard) {
        self.rangeMode = rangeMode
    }

    func hasReadInFlight(at now: TimeInterval) -> Bool {
        pending.map { now < $0.deadline } ?? false
    }

    func needsBrakeSpeedRead(since onset: TimeInterval?) -> Bool {
        guard let onset, onset != expeditedBrakeAt, !failed.contains(.speed) else { return false }
        return samples[.speed].map { $0.requestAt < onset } ?? true
    }

    mutating func selectRange(_ mode: VehicleRangeMode) {
        guard mode != rangeMode else { return }
        if pending?.field == rangeMode.field { pendingRangeObsolete = true }
        samples[rangeMode.field] = nil
        rangeMode = mode
        due[mode.field] = nil
        failed.remove(mode.field)
    }

    // One outstanding read. Each missing field backs off independently so the other fields still progress.
    mutating func next(at now: TimeInterval, canSend: Bool, includeSpeed: Bool = true,
                       includeTires: Bool = true, brakingSince: TimeInterval? = nil,
                       report: (String) -> Void) -> StockVehicleField? {
        if let request = pending {
            guard now >= request.deadline else { return nil }
            if pendingRangeObsolete {
                pending = nil
                pendingRangeObsolete = false
            } else if request.field == .nos, !retriedNosTimeout,
                      let lastNos = samples[.nos],
                      (0..<StockVehicleField.nos.lifetime).contains(now - lastNos.time) {
                // Give late replies time to drain before retrying a known-supported read.
                retriedNosTimeout = true
                pending = nil
                due[.nos] = now + 0.125
                clearNosRelease()
            } else {
                deferField(request.field, at: now, reason: "等待回包超时", report: report)
            }
        }
        guard canSend else { return nil }
        if includeSpeed, needsBrakeSpeedRead(since: brakingSince) {
            expeditedBrakeAt = brakingSince
            return beginRead(.speed, at: now)
        }
        let fields: [StockVehicleField] = [.battery, rangeMode.field, .power, .speed, .tires,
                                          .tripDistance, .runningTime, .nos]
        for offset in fields.indices {
            let index = (cursor + offset) % fields.count
            let field = fields[index]
            guard (field != .speed || includeSpeed), (field != .tires || includeTires),
                  now >= due[field, default: 0] else { continue }
            cursor = (index + 1) % fields.count
            return beginRead(field, at: now)
        }
        return nil
    }

    private mutating func beginRead(_ field: StockVehicleField, at now: TimeInterval) -> StockVehicleField {
        pending = (field, now, now + field.timeout)
        due[field] = now + field.interval
        return field
    }

    mutating func sendFailed(at now: TimeInterval, report: (String) -> Void) {
        if let field = pending?.field {
            deferField(field, at: now, reason: "本次读取未能发出", report: report)
        }
    }

    mutating func accept(_ frame: VehicleBLEFrame, at now: TimeInterval, report: (String) -> Void) {
        guard let request = pending, now < request.deadline, request.field.matchesReply(frame) else { return }
        if pendingRangeObsolete {
            pending = nil
            pendingRangeObsolete = false
            return
        }
        let field = request.field
        if field == .tires {
            guard let reading = StockTires.decode(frame.payload) else { return }
            pending = nil
            let recovered = failed.remove(field) != nil
            if reading.hasSamples && (tireSample?.value.hasSamples != true || recovered) {
                report("原厂胎压与胎温已收到有效回包")
            }
            tireSample = (reading, now)
            return
        }
        guard let value = field.decode(frame.payload) else {
            samples[field] = nil
            deferField(field, at: now, reason: "车辆返回的数值无效", report: report)
            return
        }
        pending = nil
        let recovered = failed.remove(field) != nil
        if samples[field] == nil || recovered {
            if field == rangeMode.field {
                let raw = frame.payload.map { String(format: "%02X", $0) }.joined(separator: " ")
                report("\(field.label)已收到有效回包 \(StockVehicleReadings.rangeText(value)) [\(raw)]")
            } else {
                report("\(field.label)已收到有效回包")
            }
        }
        if field == .nos {
            retriedNosTimeout = false
            observeNos(value, at: now)
        } else if field == .power {
            if value <= 0 {
                clearNosRelease()
            } else {
                if (recentNosPower(at: now) ?? 0) <= 0 { nosRelease = nil }
                let dropAt = pendingNosDropAt
                pendingNosDropAt = nil
                if let dropAt, (0..<Self.nosPowerConfirmationWindow).contains(now - dropAt) {
                    confirmNosRelease(at: now)
                }
            }
        }
        samples[field] = Sample(value: value, time: now, requestAt: request.requestedAt)
    }

    private func recentNosPower(at now: TimeInterval) -> Double? {
        guard let power = samples[.power],
              (0..<Self.nosPowerWindow).contains(now - power.time) else { return nil }
        return power.value
    }

    // NOS and power are polled separately. A drop may arrive just before the drive-power reply.
    private mutating func observeNos(_ remaining: Double, at now: TimeInterval) {
        guard let previous = samples[.nos], now > previous.time, now - previous.time < Self.nosDecreaseWindow,
              remaining <= previous.value else {
            clearNosRelease()
            return
        }
        let power = recentNosPower(at: now) ?? 0
        guard remaining < previous.value else {
            if power <= 0 { nosRelease = nil }
            return
        }
        if power > 0 {
            pendingNosDropAt = nil
            confirmNosRelease(at: now)
        } else {
            nosRelease = nil
            pendingNosDropAt = power == 0 ? now : nil
        }
    }

    private mutating func confirmNosRelease(at now: TimeInterval) {
        let onset = nosRelease.flatMap { now < $0.expires ? $0.onset : nil } ?? now
        nosRelease = (onset, now + Self.nosReleaseHold)
    }

    private mutating func clearNosRelease() {
        nosRelease = nil
        pendingNosDropAt = nil
    }

    private mutating func deferField(_ field: StockVehicleField, at now: TimeInterval,
                                     reason: String, report: (String) -> Void) {
        pending = nil
        if field == .nos {
            samples[.nos] = nil
            retriedNosTimeout = false
        }
        if field == .nos || field == .power { clearNosRelease() }
        let first = failed.insert(field).inserted
        let slowerRetry = field == .tires || field == .tripDistance || field == .runningTime || field == .nos
        due[field] = now + (slowerRetry ? (first ? 60 : 300) : (first ? 4 : 15))
        if first { report("\(field.label)：\(reason)，稍后再试") }
    }

    func readings(at now: TimeInterval) -> StockVehicleReadings {
        func value(_ field: StockVehicleField) -> Double? {
            guard let sample = samples[field], now >= sample.time, now - sample.time < field.lifetime else { return nil }
            return sample.value
        }
        let tires: StockTires
        if let tireSample, now >= tireSample.time, now - tireSample.time < StockVehicleField.tires.lifetime {
            tires = tireSample.value
        } else {
            tires = StockTires()
        }
        let nos = value(.nos).map(Int.init)
        let releaseOnset = nos != nil && (recentNosPower(at: now) ?? 0) > 0 ? nosRelease.flatMap {
            ($0.onset..<$0.expires).contains(now) ? $0.onset : nil
        } : nil
        let speed = value(.speed)
        return StockVehicleReadings(batteryPercent: value(.battery).map(Int.init), rangeKm: value(rangeMode.field),
                                    watts: value(.power), speedKph: speed, speedRequestAt: speed == nil ? nil : samples[.speed]?.requestAt,
                                    rangeMode: rangeMode, tires: tires,
                                    tripDistanceKm: value(.tripDistance), runningTimeSec: value(.runningTime),
                                    nosPercent: nos, nosReleaseStartedAt: releaseOnset)
    }
}
