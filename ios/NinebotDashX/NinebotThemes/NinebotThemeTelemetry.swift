import Foundation

enum NinebotThemeSpeedSource {
    case demo, gpsIMU, vehicleBLE, externalController
}

enum NinebotThemeBatterySource {
    case none, demo, vehicleBLE, smartBMS, xiaohaBLE, voltageEstimated
}

/// Snapshot of the DashX values consumed by the shared theme drawing code.
struct NinebotThemeTelemetry: Equatable {
    let speedKmh: Double
    let maxSpeedKmh: Double
    let avgSpeedKmh: Double
    let tripDistanceKm: Double
    let tripDurationSec: TimeInterval
    let usesVehicleTripDistance: Bool
    let usesVehicleRunningTime: Bool
    let altitudeMeters: Double
    let altitudeText: String
    let headingDegrees: Double
    let gpsAccuracyMeters: Double
    let hasGPSFix: Bool
    let longitudinalG: Double
    let telemetrySource: NinebotThemeSpeedSource
    let vehiclePowerWatts: Double?
    let powerPercentDisplay: PowerPercentDisplay?
    let displayedOutputWatts: Double?
    let peakPowerWatts: Double
    let peakRegenWatts: Double
    let vehicleBatteryPercent: Int?
    let vehicleBatteryVoltage: Double?
    let batterySourceKind: NinebotThemeBatterySource
    let vehicleRangeKm: Double?
    let vehicleMainPowerOn: Bool?
    let bleConnected: Bool
    let batteryLevel: Double
    let speedHistory: [Double]
    let timestamp: Date
    let isSimulated: Bool
    let maxScaleKmh: Double
    let powerScaleOverride: Double?
    let showsNavigation: Bool
    let tires: StockTires
    let nosPercent: Int?
    let nosReleasing: Bool
    let nosGlowIntensity: Double

    var batteryNominalVoltage: Int? { nil }
    var batteryIsEstimated: Bool { batterySourceKind == .voltageEstimated }

    init(_ snapshot: TelemetrySnapshot, mapAccuracy: Double?, theme: DashboardTheme, showsNavigation: Bool = false) {
        speedKmh = snapshot.speedKph.isFinite ? max(0, snapshot.speedKph) : 0
        maxSpeedKmh = snapshot.maxSpeedKph.isFinite ? max(speedKmh, snapshot.maxSpeedKph) : speedKmh
        avgSpeedKmh = snapshot.avgSpeedKph.isFinite ? max(0, snapshot.avgSpeedKph) : 0
        tripDistanceKm = max(0, snapshot.displayedTripDistanceKm)
        tripDurationSec = max(0, snapshot.displayedTripDurationSec)
        usesVehicleTripDistance = !snapshot.isSimulated && snapshot.stockVehicle.tripDistanceKm != nil
        usesVehicleRunningTime = snapshot.vehicleRunningTimeSec != nil
        let altitude = snapshot.altitudeMeters.flatMap { $0.isFinite ? $0 : nil }
        altitudeMeters = altitude ?? 0
        altitudeText = altitude.map(fmt0) ?? "--"
        headingDegrees = snapshot.headingDegrees.isFinite ? snapshot.headingDegrees : 0
        gpsAccuracyMeters = mapAccuracy.flatMap { $0.isFinite ? $0 : nil } ?? -1
        hasGPSFix = snapshot.hasGPSFix
        longitudinalG = snapshot.longitudinalG.isFinite ? snapshot.longitudinalG : 0
        isSimulated = snapshot.isSimulated
        switch snapshot.speedSource {
        case _ where snapshot.isSimulated: telemetrySource = .demo
        case .bluetooth, .blended: telemetrySource = .vehicleBLE
        case .gps, .waiting: telemetrySource = .gpsIMU
        }
        vehiclePowerWatts = snapshot.vehiclePowerWatts.flatMap { $0.isFinite ? $0 : nil }
        powerPercentDisplay = snapshot.powerPercentDisplay
        if (theme == .sport || theme == .bmwSport), let output = snapshot.roundDialOutput, output.isFinite {
            displayedOutputWatts = min(1, max(0, output)) * MotorPowerGauge(snapshot).outputScale
        } else {
            displayedOutputWatts = nil
        }
        peakPowerWatts = snapshot.peakPowerWatts.isFinite ? max(0, snapshot.peakPowerWatts) : 0
        peakRegenWatts = snapshot.peakRegenWatts.isFinite ? -abs(snapshot.peakRegenWatts) : 0
        vehicleBatteryPercent = snapshot.batteryPercent
        vehicleBatteryVoltage = snapshot.batteryVoltage.flatMap { $0.isFinite ? $0 : nil }
        switch snapshot.batterySource {
        case _ where snapshot.isSimulated: batterySourceKind = .demo
        case .none: batterySourceKind = .none
        case .antBMS: batterySourceKind = .smartBMS
        case .xiaoha: batterySourceKind = .xiaohaBLE
        case .vehicleBLE: batterySourceKind = .vehicleBLE
        case .voltageEstimate: batterySourceKind = .voltageEstimated
        }
        vehicleRangeKm = snapshot.vehicleRangeKm.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        vehicleMainPowerOn = snapshot.bleConnected ? true : nil
        bleConnected = snapshot.bleConnected
        batteryLevel = snapshot.phonePercent.map { Double(min(100, max(0, $0))) / 100 } ?? -1
        speedHistory = snapshot.speedHistory.map { $0.isFinite ? $0 : 0 }
        timestamp = snapshot.timestamp
        self.showsNavigation = showsNavigation
        tires = snapshot.stockVehicle.tires
        nosPercent = snapshot.stockVehicle.nosPercent
        nosReleasing = snapshot.stockVehicle.nosReleaseStartedAt != nil
        nosGlowIntensity = snapshot.nosGlowIntensity
        maxScaleKmh = Double(SpeedometerScale.maximum(for: snapshot.dialLimit))
        powerScaleOverride = theme == .virtualCockpit ? snapshot.cockpitReferenceWatts.flatMap {
            TelemetrySnapshot.validPowerReference.contains($0) ? Double($0) : nil
        } : nil
    }

    var formattedDuration: String {
        guard tripDurationSec.isFinite else { return "00:00" }
        let seconds = Int(min(tripDurationSec, 359_999_999))
        return seconds < 3600
            ? String(format: "%02d:%02d", seconds / 60, seconds % 60)
            : String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }

    var rideDurationLabel: String { usesVehicleRunningTime ? "运行时长" : "骑行时长" }

    var compassLabel: String {
        let degrees = (headingDegrees.truncatingRemainder(dividingBy: 360) + 360)
            .truncatingRemainder(dividingBy: 360)
        return ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][Int((degrees + 22.5) / 45) % 8]
    }

    static func formatPower(_ power: Double?, compact: Bool = false) -> String {
        guard let power else { return compact ? "--" : "-- W" }
        if abs(power.rounded()) >= 1000 {
            return String(format: compact ? "%.1fkW" : "%.1f kW", power.rounded() / 1000)
        }
        return String(format: compact ? "%.0fW" : "%.0f W", power)
    }
}
