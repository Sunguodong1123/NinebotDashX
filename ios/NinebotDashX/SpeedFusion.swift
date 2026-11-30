import CoreLocation
import CoreMotion
import Foundation

/// GPS + 50Hz IMU speed fusion with simple latency compensation.
/// Provides phone motion and timestamped GPS fixes to the dashboard.
final class SpeedFusionEngine: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var speedKph: Double = 0
    @Published private(set) var longitudinalG: Double = 0
    @Published private(set) var leanAngleDeg: Double = 0
    private(set) var altitudeMeters: Double?
    @Published private(set) var headingDegrees: Double = 0
    @Published private(set) var hasGPSFix = false
    @Published private(set) var locationReady = false

    var onHeading: ((Double) -> Void)?
    var onLocation: ((CLLocation) -> Void)?
    var onLog: ((String) -> Void)?

    private let locationManager = CLLocationManager()
    private let motionManager = CMMotionManager()
    private var rawGPSSpeedKph: Double = 0
    private var lastGPSAt: Date?
    func speedFix(at now: Date) -> (kph: Double, time: TimeInterval)? {
        guard let lastGPSAt, (0..<2.5).contains(now.timeIntervalSince(lastGPSAt)) else { return nil }
        return (rawGPSSpeedKph, lastGPSAt.timeIntervalSinceReferenceDate)
    }
    private var accelerationDisplay = AccelerationDisplayFilter()
    private var fusionTimer: Timer?
    private var running = false
    /// IMU-integrated speed offset, resynced to GPS continuously.
    private var imuSpeedKph: Double = 0
    private var lastIMUAt: TimeInterval?
    private var stationaryFilter = StationarySpeedFilter()

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.activityType = .otherNavigation
        locationManager.distanceFilter = kCLDistanceFilterNone
    }

    func start() {
        guard !running else { return }
        running = true
        switch locationManager.authorizationStatus {
        case .notDetermined: locationManager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            locationReady = true
            locationManager.startUpdatingLocation()
            locationManager.startUpdatingHeading()
        default:
            onLog?("未获得定位权限，请在系统设置中开启位置权限以读取 GPS 速度")
        }
        if motionManager.isDeviceMotionAvailable {
            motionManager.deviceMotionUpdateInterval = 1.0 / 50.0
            motionManager.startDeviceMotionUpdates(using: .xArbitraryZVertical)
        } else {
            onLog?("设备不支持 CoreMotion 惯导，将退化为纯 GPS 测速")
        }
        let timer = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in self?.tick() }
        fusionTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func stop() {
        running = false
        fusionTimer?.invalidate(); fusionTimer = nil
        locationManager.stopUpdatingLocation()
        locationManager.stopUpdatingHeading()
        motionManager.stopDeviceMotionUpdates()
        lastGPSAt = nil
        lastIMUAt = nil
        imuSpeedKph = 0
        speedKph = 0
        hasGPSFix = false
        stationaryFilter = StationarySpeedFilter()
        accelerationDisplay = AccelerationDisplayFilter()
        longitudinalG = 0
    }

    /// Call when streaming to keep location alive in background (requires background mode).
    func setBackgroundLocationEnabled(_ enabled: Bool) {
        if #available(iOS 9.0, *) {
            locationManager.allowsBackgroundLocationUpdates = enabled
        }
        locationManager.pausesLocationUpdatesAutomatically = !enabled
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            locationReady = true
            if running {
                locationManager.startUpdatingLocation()
                locationManager.startUpdatingHeading()
            }
            onLog?("GPS 定位权限已就绪（车载高敏模式 + 50Hz 惯导融合）")
        case .denied, .restricted:
            locationReady = false
            lastGPSAt = nil
            hasGPSFix = false
            onLog?("未获得定位权限，请在系统设置中开启位置权限以读取 GPS 速度")
        default: break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last, latest.horizontalAccuracy >= 0, latest.horizontalAccuracy < 40 else { return }
        onLocation?(latest)
        hasGPSFix = true
        altitudeMeters = latest.verticalAccuracy >= 0 ? latest.altitude : nil
        guard latest.speed.isFinite, (0...300).contains(latest.speed * 3.6), latest.speedAccuracy <= 3,
              lastGPSAt.map({ latest.timestamp > $0 }) ?? true else { return }
        rawGPSSpeedKph = latest.speed * 3.6
        lastGPSAt = latest.timestamp
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading heading: CLHeading) {
        guard heading.headingAccuracy >= 0 else { return }
        headingDegrees = heading.trueHeading >= 0 ? heading.trueHeading : heading.magneticHeading
        if heading.headingAccuracy <= 45 { onHeading?(headingDegrees) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        lastGPSAt = nil
        hasGPSFix = false
    }

    private func tick() {
        guard running else { return }
        let gpsKph = speedFix(at: Date())?.kph
        let uptime = ProcessInfo.processInfo.systemUptime
        let motion = motionManager.deviceMotion.flatMap { sample in
            (0..<0.5).contains(uptime - sample.timestamp) ? sample : nil
        }
        if let motion {
            let dt = min(0.1, max(0, motion.timestamp - (lastIMUAt ?? motion.timestamp)))
            lastIMUAt = motion.timestamp
            // forward accel: project user acceleration onto gravity-corrected forward axis.
            // xArbitraryZVertical: z vertical, x/y horizontal but arbitrary heading.
            let ux = motion.userAcceleration.x, uy = motion.userAcceleration.y
            let horizontal = (ux * ux + uy * uy).squareRoot()
            // sign: use direction of travel estimate; simple heuristic — assume accel forward unless braking peak
            let signedG = horizontal * (ux + uy >= 0 ? 1 : -1)
            // Core Motion already reports userAcceleration in G.
            longitudinalG = accelerationDisplay.update(signedG, at: motion.timestamp)
            // integrate IMU speed, anchored to GPS
            if stationaryFilter.shouldZeroInertialSpeed(gpsKph: gpsKph, horizontalAccelerationG: horizontal) {
                imuSpeedKph = 0
            } else {
                imuSpeedKph = max(0, imuSpeedKph + signedG * dt * 3.6)
                if let gpsKph {
                    imuSpeedKph += (gpsKph - imuSpeedKph) * min(1, dt * 2.0)
                }
            }
            // lean estimate from gravity in device x-plane
            let gx = motion.gravity.x
            leanAngleDeg = atan2(gx, motion.gravity.z) * 180 / .pi
        } else {
            accelerationDisplay = AccelerationDisplayFilter()
            longitudinalG = 0
            lastIMUAt = nil
            imuSpeedKph = gpsKph ?? 0
        }
        speedKph = stationaryFilter.update(gpsKph: gpsKph, inertialKph: motion == nil ? nil : imuSpeedKph)
    }
}

/// Simulated ride for preview/demo.
final class DemoRideSimulator {
    private(set) var active = false
    private var startedAt: TimeInterval = 0
    private var distanceKm: Double = 0
    private var previousTime: TimeInterval = 0
    private var peakSpeed: Double = 0
    private var peakOutput: Double = 0
    private var peakRecovery: Double = 0
    private var accelerationDisplay = AccelerationDisplayFilter()

    func setActive(_ value: Bool) {
        if value && !active {
            startedAt = ProcessInfo.processInfo.systemUptime
            distanceKm = 0
            previousTime = 0
            peakSpeed = 0
            peakOutput = 0
            peakRecovery = 0
        }
        active = value
    }

    // The simulated segment follows the reference recording through boost, recovery,
    // and light throttle. This profile is used exclusively by the preview simulator.
    private static let profile: [(time: Double, speed: Double, watts: Double)] = [
        (0, 0, 0), (2, 9, 1600), (5, 29, 3100), (7, 34, 400), (9, 24, -1100),
        (11, 10, -799), (12.5, 18, 1250), (14, 31, 1800), (15, 37, 2600),
        (16, 44, 3200), (17, 53, 3400), (18, 60, 3200), (19, 65, 2500),
        (20, 66, 1000), (20.1, 66, 604), (20.2, 66, 135), (20.3, 66, -8),
        (20.5, 66, -306), (21, 64, -522), (22, 58, -877), (23, 50, -976),
        (24, 43, -825), (25, 38, -519), (26, 35, -171), (26.2, 34, -129),
        (26.4, 34, 706), (27, 34, 1000), (28, 36, 1200), (29, 37, 1100),
        (35, 78, 3600), (38, 88, 2600), (41, 88, 200), (46, 52, -1500),
        (52, 9, -640), (54, 0, 0), (56, 0, 0)
    ]

    static func reading(at elapsed: TimeInterval) -> (speed: Double, watts: Double, g: Double) {
        let phase = max(0,elapsed).truncatingRemainder(dividingBy:56)
        let next = profile.firstIndex { $0.time > phase } ?? profile.count-1
        let a = profile[next-1], b = profile[next]
        let duration = b.time-a.time
        let f = (phase-a.time)/duration
        return (a.speed+(b.speed-a.speed)*f, a.watts+(b.watts-a.watts)*f,
                (b.speed-a.speed)/(3.6*9.81*duration))
    }

    func snapshot(into s: inout TelemetrySnapshot) {
        guard active else { return }
        let t = ProcessInfo.processInfo.systemUptime - startedAt
        let reading = Self.reading(at: t)
        let speed = reading.speed
        let dt = min(1, max(0, t - previousTime))
        previousTime = t
        distanceKm += speed / 3600 * dt
        s.speedKph = speed
        s.tripDistanceKm = distanceKm
        peakSpeed = max(peakSpeed, speed)
        s.maxSpeedKph = peakSpeed
        s.tripDurationSec = t
        s.vehiclePowerWatts = reading.watts
        let watts = s.vehiclePowerWatts ?? 0
        peakOutput = max(peakOutput, watts)
        peakRecovery = max(peakRecovery, -watts)
        s.peakPowerWatts = peakOutput
        s.peakRegenWatts = peakRecovery
        s.headingDegrees = (115+t*1.8).truncatingRemainder(dividingBy:360)
        s.altitudeMeters = 42+3*sin(t/20)
        s.longitudinalG = accelerationDisplay.update(reading.g, at: t)
        s.batteryPercent = max(5, 88 - Int(t / 60))
        s.batteryVoltage = 71.2 - speed * 0.02
        s.batteryCurrentAmps = (s.vehiclePowerWatts ?? 0) / max(50, s.batteryVoltage ?? 72)
        s.batterySource = .antBMS
        s.batteryTempMax = 31
        s.batteryCellDeltaV = 0.012
        s.vehicleRangeKm = Double(s.batteryPercent ?? 0) * 0.72
        s.stockVehicle.tires = .example
        s.isSimulated = true
        s.hasGPSFix = true
    }
}
