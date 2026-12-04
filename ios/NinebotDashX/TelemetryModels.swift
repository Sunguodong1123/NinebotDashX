import Foundation

enum SpeedometerScale {
    static let presets = [25, 40, 60, 80, 100, 120]
    static let defaultMaximum = 80
    static let validRange = 1...300

    static func maximum(for value: Int) -> Int {
        validRange.contains(value) ? value : defaultMaximum
    }

    static func parse(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.allSatisfy({ $0.isNumber }),
              let number = Int(trimmed), validRange.contains(number) else { return nil }
        return number
    }

    /// Keep the exact last label even when the maximum is between two round ticks.
    static func marks(upTo maximum: Int, intervals: Int = 12) -> [Int] {
        let steps = [1, 2, 5, 10, 20, 25, 50, 100]
        let step = steps.first { $0 * intervals >= maximum } ?? 100
        var values = Array(stride(from: 0, to: maximum, by: step))
        if let last = values.last, last > 0, (maximum - last) * 2 < step {
            values.removeLast()
        }
        values.append(maximum)
        return values
    }
}

/// Power levels use separate discharge and recovery scales. Trip peaks set the scale,
/// while the current signed reading controls the direction, label and active segments.
struct MotorPowerGauge {
    enum Level: Equatable {
        case unavailable, idle, recovery, eco, sport, boost, maximum

        var name: String {
            switch self {
            case .unavailable, .idle: return "功率"
            case .recovery: return "回收"
            case .eco: return "ECO"
            case .sport: return "SPORT"
            case .boost: return "BOOST"
            case .maximum: return "MAX"
            }
        }

        var chineseName: String {
            switch self {
            case .idle: return "待命"
            case .eco: return "经济"
            case .sport: return "运动"
            case .boost: return "推背"
            case .maximum: return "全力"
            default: return name
            }
        }
    }

    let watts: Double?
    let outputScale: Double
    let recoveryScale: Double
    let output: Double
    let recovery: Double
    let hold: Double
    let level: Level

    init(_ s: TelemetrySnapshot) {
        watts = s.vehiclePowerWatts.flatMap { $0.isFinite ? $0 : nil }
        let current = watts ?? 0
        let held = max(0, s.heldOutputWatts)
        outputScale = max(2000, ceil(max(current, held, s.peakPowerWatts)/500)*500)
        recoveryScale = max(600, ceil(max(-current, abs(s.peakRegenWatts))/200)*200)
        output = current > 15 ? min(1, current/outputScale) : 0
        recovery = current < -15 ? min(1, -current/recoveryScale) : 0
        hold = watts == nil ? 0 : min(1, held/outputScale)
        if watts == nil { level = .unavailable }
        else if current < -15 { level = .recovery }
        else if current <= 15 { level = .idle }
        else if output < 0.30 { level = .eco }
        else if output < 0.60 { level = .sport }
        else if output < 0.85 { level = .boost }
        else { level = .maximum }
    }

    /// Interpolate the drawn arc between telemetry packets while the numerical readout stays live.
    func easedDialOutput(from previous: Double, elapsed: TimeInterval) -> Double {
        guard output > 0 else { return 0 }
        let difference = output - previous
        if abs(difference) < 0.002 { return output }
        let duration = difference > 0 ? 0.14 : 0.10
        return output - difference * exp(-max(0, elapsed) / duration)
    }

    static func display(_ value: Double?) -> (number: String, unit: String) {
        guard let value, value.isFinite else { return ("—", "W") }
        let w = value.rounded()
        if abs(w) >= 1000 { return (String(format:"%.1f",w/1000), "kW") }
        return (String(format:"%.0f",w == 0 ? 0 : w), "W")
    }
}

/// Short-lived white marker on the power scale, independent of the trip maximum.
struct MotorPowerPeakHold {
    private var watts = 0.0
    private var captured = 0.0
    private var previous: TimeInterval?

    mutating func update(_ sample: Double?, at now: TimeInterval) -> Double {
        guard let sample, sample.isFinite else { self = Self(); return 0 }
        let current = max(0, sample)
        let last = previous ?? now
        if previous == nil || now < last || now-last >= 2 || current >= watts {
            watts = current
            captured = now
        } else {
            let decayTime = max(0, now-max(last, captured+0.9))
            watts = max(current, watts-2600*decayTime)
        }
        previous = now
        return watts
    }
}

struct PowerPercentDisplay: Equatable {
    static let defaultDriveWatts = 4200
    static let defaultRegenWatts = 1000
    let driveWatts: Int
    let regenWatts: Int

    init(driveWatts: Int = Self.defaultDriveWatts, regenWatts: Int = Self.defaultRegenWatts) {
        let range = TelemetrySnapshot.validPowerReference
        self.driveWatts = range.contains(driveWatts) ? driveWatts : Self.defaultDriveWatts
        self.regenWatts = range.contains(regenWatts) ? regenWatts : Self.defaultRegenWatts
    }

    func text(for watts: Double) -> String {
        guard watts.isFinite else { return "—" }
        let reference = watts < 0 ? regenWatts : driveWatts
        let boundedWatts = min(Double(driveWatts), max(-Double(regenWatts), watts))
        let percent = (boundedWatts * 100 / Double(reference)).rounded()
        return String(format: "%.0f", percent == 0 ? 0 : percent)
    }
}

enum NOSGlowPulse {
    private static let period: TimeInterval = 1.02

    private static func elapsedInPulse(at now: TimeInterval, since releaseStart: TimeInterval?) -> TimeInterval? {
        guard let releaseStart, releaseStart.isFinite, now.isFinite, now >= releaseStart else { return nil }
        return (now - releaseStart).truncatingRemainder(dividingBy: period)
    }

    static func intensity(at now: TimeInterval, since releaseStart: TimeInterval?) -> Double {
        guard let elapsed = elapsedInPulse(at: now, since: releaseStart) else { return 0 }
        return smooth(elapsed / 0.17) * (1 - smooth((elapsed - 0.21) / 0.49))
    }

    static func phase(at now: TimeInterval, since releaseStart: TimeInterval?) -> Double? {
        elapsedInPulse(at: now, since: releaseStart).map { $0 / period }
    }

    private static func smooth(_ fraction: Double) -> Double {
        let fraction = min(1, max(0, fraction))
        return fraction * fraction * (3 - 2 * fraction)
    }
}

/// One immutable frame of everything the dashboard draws.
struct TelemetrySnapshot {
    static let validPowerReference = 1...100_000
    var powerPercentReference = PowerPercentDisplay()
    var powerPercentEnabled = false
    var powerPercentDisplay: PowerPercentDisplay? {
        powerPercentEnabled ? powerPercentReference : nil
    }
    var nosGlowIntensity: Double = 0
    var nosEffectStrength: Double = 1
    var centerNOSPhase: Double?
    var nitroWarpElapsed: TimeInterval?
    var nitroWarpFade: Double = 1
    var cockpitPowerMix: Double = 0
    var cockpitLastWatts: Double = 0
    var dialLimit = SpeedometerScale.defaultMaximum
    var heldOutputWatts = 0.0
    var roundDialOutput: Double?
    var speedHistory: [Double] = []
    var speedSource: DashboardSpeedSource = .waiting
    var speedKph: Double = 0
    var maxSpeedKph: Double = 0
    var avgSpeedKph: Double = 0
    var tripDistanceKm: Double = 0
    var tripDurationSec: Double = 0
    var altitudeMeters: Double?
    var headingDegrees: Double = 0
    var longitudinalG: Double = 0
    var leanAngleDeg: Double = 0
    var hasGPSFix: Bool = false

    /// Signed motor watts: positive discharge, negative regen. nil = unknown.
    var vehiclePowerWatts: Double? = nil
    var peakPowerWatts: Double = 0
    var peakRegenWatts: Double = 0

    /// 0-100, nil = no source
    var batteryPercent: Int? = nil
    var batteryVoltage: Double? = nil
    var batteryCurrentAmps: Double? = nil
    var batteryTempMax: Double? = nil
    var batteryCellDeltaV: Double? = nil
    var batterySource: BatterySource = .none
    var vehicleRangeKm: Double? = nil
    var stockVehicle = StockVehicleReadings()
    var displayedTripDistanceKm: Double {
        (isSimulated ? nil : stockVehicle.tripDistanceKm) ?? tripDistanceKm
    }
    var vehicleRunningTimeSec: TimeInterval? { isSimulated ? nil : stockVehicle.runningTimeSec }
    var displayedTripDurationSec: TimeInterval { vehicleRunningTimeSec ?? tripDurationSec }

    var bleConnected: Bool = false
    var antBMSConnected: Bool = false
    var dashboardConnected: Bool = false
    var isSimulated: Bool = false
    var timestamp: Date = Date()
    var phonePercent: Int?

    enum BatterySource: String {
        case none, antBMS, xiaoha, vehicleBLE, voltageEstimate
    }
}

/// Real trip intervals use the streamer's monotonic heartbeat timestamps.
struct TripStats {
    private let heartbeatTimeout: TimeInterval
    private var lastHeartbeat: TimeInterval?
    private var segmentStart: TimeInterval?
    private var accumulated: TimeInterval = 0
    private var lastSample: TimeInterval?
    private var awaitingNewRide = false
    private(set) var maxSpeedKph: Double = 0
    private(set) var distanceKm: Double = 0
    private(set) var peakPowerWatts: Double = 0
    private(set) var peakRegenWatts: Double = 0

    init(heartbeatTimeout: TimeInterval) {
        self.heartbeatTimeout = heartbeatTimeout
    }

    mutating func waitForNewRide(at now: TimeInterval) {
        pause(at: now)
        awaitingNewRide = true
    }

    mutating func confirmHeartbeat(at now: TimeInterval) {
        if awaitingNewRide { self = TripStats(heartbeatTimeout: heartbeatTimeout) }
        if let lastHeartbeat {
            guard now > lastHeartbeat else { return }
            if now - lastHeartbeat > heartbeatTimeout { pause(at: now) }
        }
        if segmentStart == nil {
            segmentStart = now
            lastSample = now
        }
        lastHeartbeat = now
    }

    func duration(at now: TimeInterval) -> TimeInterval {
        guard let segmentStart, let lastHeartbeat else { return accumulated }
        return accumulated + max(0, min(now, lastHeartbeat + heartbeatTimeout) - segmentStart)
    }

    mutating func pause(at now: TimeInterval) {
        accumulated = duration(at: now)
        segmentStart = nil
        lastHeartbeat = nil
        lastSample = nil
    }

    mutating func record(speed: Double, watts: Double?, at now: TimeInterval) {
        guard let lastHeartbeat, now - lastHeartbeat <= heartbeatTimeout,
              let previous = lastSample, now >= previous else { return }
        distanceKm += speed / 3600 * min(1, now - previous)
        lastSample = now
        maxSpeedKph = max(maxSpeedKph, speed)
        if let watts {
            peakPowerWatts = max(peakPowerWatts, watts)
            peakRegenWatts = min(peakRegenWatts, watts)
        }
    }

    mutating func reset(at now: TimeInterval) {
        let reply = lastHeartbeat
        self = TripStats(heartbeatTimeout: heartbeatTimeout)
        if let reply, now - reply <= heartbeatTimeout {
            segmentStart = now
            lastSample = now
            lastHeartbeat = reply
        }
    }
}

enum DashboardSpeedSource: String {
    case waiting = "等待车速"
    case bluetooth = "蓝牙车速"
    case blended = "混合车速"
    case gps = "GPS 车速"
}

enum SpeedSensitivityLevel: Double, CaseIterable {
    case light = 0.8
    case standard = 1.4
    case strong = 2.0

    var title: String {
        switch self {
        case .light: return "轻度"
        case .standard: return "标准"
        case .strong: return "激进"
        }
    }
}

struct HardBrakingDetector {
    private var lastSample: TimeInterval?
    private var brakingSince: TimeInterval?
    private var releasedSince: TimeInterval?
    private var latched = false
    private(set) var eventAt: TimeInterval?

    mutating func ingest(forwardG: Double, angularRate: Double, at time: TimeInterval) {
        if let lastSample {
            guard time > lastSample else { return }
            if time - lastSample > 0.1 {
                brakingSince = nil
                releasedSince = nil
            }
        }
        lastSample = time
        if latched {
            releasedSince = forwardG > -0.12 && angularRate <= 1 ? (releasedSince ?? time) : nil
            if let releasedSince, time - releasedSince >= 0.15 {
                latched = false
                self.releasedSince = nil
            }
            return
        }
        guard forwardG <= -0.30, angularRate <= 1 else {
            brakingSince = nil
            return
        }
        let start = brakingSince ?? time
        brakingSince = start
        if time - start >= 0.08 {
            eventAt = time
            brakingSince = nil
            latched = true
        }
    }
}

/// Advance hysteresis only on distinct GPS fixes, independently of the render frame rate.
struct DashboardSpeedSelector {
    private var high = false
    private var previousFix: TimeInterval?
    private var aboveSince: TimeInterval?
    private var belowSince: TimeInterval?
    private var lastBrakeEvent: TimeInterval?
    private var brakePriority: (onset: TimeInterval, confirmed: Bool)?
    private static let brakeReadWindow: TimeInterval = 1.5

    mutating func brakingRead(for event: TimeInterval?, enabled: Bool,
                             previousWheel: Double?, at now: TimeInterval) -> TimeInterval? {
        let isNew = event != lastBrakeEvent
        lastBrakeEvent = event
        guard enabled else { brakePriority = nil; return nil }
        if let brakePriority, !brakePriority.confirmed, now - brakePriority.onset >= Self.brakeReadWindow {
            self.brakePriority = nil
        }
        if isNew, brakePriority == nil, let event, (0..<Self.brakeReadWindow).contains(now - event),
           let previousWheel, previousWheel >= 8 {
            brakePriority = (event, false)
        }
        return brakePriority.flatMap { $0.confirmed ? nil : $0.onset }
    }

    mutating func select(bluetooth: Double?, gps: Double?, fixTime: TimeInterval?,
                         phoneSpeed: Double, compensatedGPSSpeed: Double? = nil,
                         wheelRequestAt: TimeInterval? = nil, now: TimeInterval = 0) -> (Double, DashboardSpeedSource) {
        guard let bluetooth else {
            resetGPSPreference()
            if brakePriority?.confirmed == true { brakePriority = nil }
            return gps == nil ? (0, .waiting) : (compensatedGPSSpeed ?? phoneSpeed, .gps)
        }
        // Wheel telemetry remains useful below the phone GPS/IMU's stationary threshold.
        let wheel = bluetooth < 0.5 ? 0 : bluetooth

        if var priority = brakePriority {
            // The high-speed wheel field may be capped. Use it here once it confirms low speed.
            if bluetooth < 23, let wheelRequestAt, wheelRequestAt >= priority.onset,
               priority.confirmed || now - priority.onset < Self.brakeReadWindow {
                priority.confirmed = true
                resetGPSPreference(consuming: fixTime)
                if now - priority.onset < Self.brakeReadWindow || gps.map({ $0 > wheel + 4 }) == true {
                    brakePriority = priority
                    return (wheel, .bluetooth)
                }
                brakePriority = nil
            } else if priority.confirmed {
                resetGPSPreference(consuming: fixTime)
                brakePriority = nil
            }
        }

        guard let gps, let fixTime else {
            resetGPSPreference()
            return (wheel, .bluetooth)
        }
        if previousFix != fixTime {
            if let previousFix, fixTime - previousFix >= 2.5 || fixTime < previousFix {
                high = false
                aboveSince = nil
                belowSince = nil
            }
            previousFix = fixTime
            aboveSince = gps >= 25 ? (aboveSince ?? fixTime) : nil
            belowSince = gps < 23 ? (belowSince ?? fixTime) : nil
            if let aboveSince, fixTime - aboveSince >= 0.4 { high = true }
            if let belowSince, fixTime - belowSince >= 2 { high = false }
        }
        if high { return (compensatedGPSSpeed ?? (gps <= 1.5 ? 0 : gps), .gps) }
        if gps > 24 && gps < 25 {
            return (wheel + ((compensatedGPSSpeed ?? gps) - wheel) * (gps - 24), .blended)
        }
        return (wheel, .bluetooth)
    }

    private mutating func resetGPSPreference(consuming fixTime: TimeInterval? = nil) {
        high = false
        previousFix = fixTime
        aboveSince = nil
        belowSince = nil
    }
}
