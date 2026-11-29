import Foundation

/// Zero-velocity lock for the live dashboard. The simulator supplies its own speed.
struct StationarySpeedFilter {
    private static let stopKph = 1.5
    private static let startKph = 2.2
    private var stopped = true

    /// Small vibrations must not build up an inertial speed during a long stop.
    func shouldZeroInertialSpeed(gpsKph: Double?, horizontalAccelerationG: Double) -> Bool {
        stopped && (gpsKph ?? 0) <= Self.stopKph && abs(horizontalAccelerationG) < 0.035
    }

    mutating func update(gpsKph: Double?, inertialKph: Double?) -> Double {
        let speed: Double
        switch (gpsKph, inertialKph) {
        case let (gps?, imu?): speed = 0.7 * gps + 0.3 * imu
        case let (gps?, nil): speed = gps
        case let (nil, imu?): speed = imu
        case (nil, nil):
            stopped = true
            return 0
        }

        if stopped {
            // Prefer a fresh GPS fix over accumulated IMU drift when starting.
            stopped = (gpsKph ?? speed) < Self.startKph
        } else {
            stopped = speed <= Self.stopKph
        }
        return stopped ? 0 : speed
    }
}
