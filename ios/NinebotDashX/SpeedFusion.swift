import CoreLocation
import CoreMotion
import Foundation

/// GPS + 50 Hz inertial speed estimation with GPS latency compensation.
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
    var usesInertialSpeed = true {
        didSet {
            guard oldValue != usesInertialSpeed else { return }
            publishSpeed(at: Date(), uptime: ProcessInfo.processInfo.systemUptime)
        }
    }
    var gpsInternalLagSeconds: Double {
        get { estimator.gpsInternalLagSeconds }
        set { estimator.gpsInternalLagSeconds = newValue.isFinite ? newValue : 1.4 }
    }

    private static let gpsTimeout: TimeInterval = 2.5
    private static let motionTimeout: TimeInterval = 0.5
    private let locationManager = CLLocationManager()
    private let motionManager = CMMotionManager()
    // The estimator also supplies signed acceleration when inertial speed display is disabled.
    private let estimator = InertialSpeedEstimator()
    private var lastGPSLocation: CLLocation?
    private var lastIMUAt: TimeInterval?
    private var accelerationDisplay = AccelerationDisplayFilter()
    private var brakingDetector = HardBrakingDetector()
    var brakingEventAt: TimeInterval? { brakingDetector.eventAt }
    private var stationaryFilter = StationarySpeedFilter()
    private var fusionTimer: Timer?
    private var running = false

    func speedFix(at now: Date) -> (kph: Double, time: TimeInterval)? {
        guard let fix = freshGPSLocation(at: now) else { return nil }
        return (fix.speed * 3.6, fix.timestamp.timeIntervalSinceReferenceDate)
    }

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.activityType = .automotiveNavigation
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
        lastGPSLocation = nil
        lastIMUAt = nil
        estimator.reset()
        speedKph = 0
        hasGPSFix = false
        stationaryFilter = StationarySpeedFilter()
        accelerationDisplay = AccelerationDisplayFilter()
        brakingDetector = HardBrakingDetector()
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
            lastGPSLocation = nil
            hasGPSFix = false
            speedKph = 0
            onLog?("未获得定位权限，请在系统设置中开启位置权限以读取 GPS 速度")
        default: break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard running, let latest = locations.last, (0..<40).contains(latest.horizontalAccuracy) else { return }
        hasGPSFix = true
        altitudeMeters = latest.verticalAccuracy >= 0 ? latest.altitude : nil
        let now = Date()
        let uptime = ProcessInfo.processInfo.systemUptime
        let fixAge = now.timeIntervalSince(latest.timestamp)
        if (0..<Self.gpsTimeout).contains(fixAge),
           (0...300).contains(latest.speed * 3.6), latest.speedAccuracy <= 3,
           lastGPSLocation.map({ latest.timestamp > $0.timestamp }) ?? true {
            if freshGPSLocation(at: now) == nil {
                estimator.reset()
            }
            lastGPSLocation = latest
            ingestGPSSpeed(latest, fixAge: fixAge, uptime: uptime)
            publishSpeed(at: now, uptime: uptime)
        }
        onLocation?(latest)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading heading: CLHeading) {
        guard heading.headingAccuracy >= 0 else { return }
        headingDegrees = heading.trueHeading >= 0 ? heading.trueHeading : heading.magneticHeading
        if heading.headingAccuracy <= 45 { onHeading?(headingDegrees) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        lastGPSLocation = nil
        hasGPSFix = false
        speedKph = 0
    }

    private func tick() {
        guard running else { return }
        let now = Date()
        let uptime = ProcessInfo.processInfo.systemUptime
        if let motion = motionManager.deviceMotion, (0..<Self.motionTimeout).contains(uptime - motion.timestamp) {
            if motion.timestamp > (lastIMUAt ?? -.infinity) {
                if let lastIMUAt, motion.timestamp - lastIMUAt >= Self.motionTimeout {
                    resetEstimatorForMotionGap(at: now, uptime: uptime)
                }
                lastIMUAt = motion.timestamp
                ingestMotion(motion)
                longitudinalG = accelerationDisplay.update(estimator.forwardG, at: motion.timestamp)
                leanAngleDeg = motion.attitude.roll * 180 / .pi
            }
        } else if lastIMUAt != nil {
            resetEstimatorForMotionGap(at: now, uptime: uptime)
            lastIMUAt = nil
            longitudinalG = 0
        }
        publishSpeed(at: now, uptime: uptime)
    }

    private func freshGPSLocation(at now: Date) -> CLLocation? {
        guard let lastGPSLocation,
              (0..<Self.gpsTimeout).contains(now.timeIntervalSince(lastGPSLocation.timestamp)) else { return nil }
        return lastGPSLocation
    }

    private func ingestGPSSpeed(_ location: CLLocation, fixAge: TimeInterval, uptime: TimeInterval) {
        estimator.ingestGPSSpeed(
            gpsSpeedMps: location.speed,
            speedAccuracyMps: location.speedAccuracy,
            fixAgeSeconds: fixAge,
            uptime: uptime,
            courseDegrees: location.course >= 0 ? location.course : nil,
            courseAccuracyDeg: location.courseAccuracy
        )
    }

    private func resetEstimatorForMotionGap(at now: Date, uptime: TimeInterval) {
        estimator.reset()
        accelerationDisplay = AccelerationDisplayFilter()
        brakingDetector = HardBrakingDetector()
        if let location = freshGPSLocation(at: now) {
            ingestGPSSpeed(location, fixAge: now.timeIntervalSince(location.timestamp), uptime: uptime)
        }
    }

    private func publishSpeed(at now: Date, uptime: TimeInterval) {
        let gpsKph = speedFix(at: now)?.kph
        let gpsOnlySpeed = stationaryFilter.update(gpsKph: gpsKph, inertialKph: nil)
        let hasRecentMotion = lastIMUAt.map { (0..<Self.motionTimeout).contains(uptime - $0) } ?? false
        speedKph = usesInertialSpeed && gpsKph != nil && hasRecentMotion ? estimator.speedKmh : gpsOnlySpeed
    }

    // Device-to-world projection from NinebotDash v1.6.0, commit 4ed3b90 (GPL-3.0-only).
    private func ingestMotion(_ motion: CMDeviceMotion) {
        let rotation = motion.rotationRate
        let rotationMagnitude = hypot(hypot(rotation.x, rotation.y), rotation.z)
        let ax = -motion.userAcceleration.x * 9.80665
        let ay = -motion.userAcceleration.y * 9.80665
        let az = -motion.userAcceleration.z * 9.80665
        let matrix = motion.attitude.rotationMatrix
        let gravity = motion.gravity
        // Choose the transform that maps gravity closest to vertical in the horizontal reference frame.
        let gzTranspose = matrix.m13 * gravity.x + matrix.m23 * gravity.y + matrix.m33 * gravity.z
        let gzDirect = matrix.m31 * gravity.x + matrix.m32 * gravity.y + matrix.m33 * gravity.z
        let worldX: Double
        let worldY: Double
        if abs(gzTranspose + 1) <= abs(gzDirect + 1) {
            worldX = matrix.m11 * ax + matrix.m21 * ay + matrix.m31 * az
            worldY = matrix.m12 * ax + matrix.m22 * ay + matrix.m32 * az
        } else {
            worldX = matrix.m11 * ax + matrix.m12 * ay + matrix.m13 * az
            worldY = matrix.m21 * ax + matrix.m22 * ay + matrix.m23 * az
        }
        estimator.ingestHorizontalWorldAccel(
            axMps2: worldX,
            ayMps2: worldY,
            rotationRateMag: rotationMagnitude,
            uptime: motion.timestamp
        )
        if usesInertialSpeed {
            brakingDetector.ingest(forwardG: estimator.diagnostics.lastForwardAccelMps2 / 9.80665,
                                   angularRate: rotationMagnitude, at: motion.timestamp)
        } else {
            brakingDetector = HardBrakingDetector()
        }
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

    func snapshot(into s: inout TelemetrySnapshot, at now: TimeInterval) {
        guard active else { return }
        let t = max(0, now - startedAt)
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
        let phase = t.truncatingRemainder(dividingBy: 56)
        let secondsFromRelease = phase - 2
        let releaseDuration = 2.8
        if (0..<releaseDuration).contains(secondsFromRelease) {
            s.stockVehicle.nosPercent = 100 - Int((58 * secondsFromRelease / releaseDuration).rounded())
            s.stockVehicle.nosReleaseStartedAt = startedAt + (t / 56).rounded(.down) * 56 + 2
        } else {
            s.stockVehicle.nosPercent = secondsFromRelease < 0
                ? 100 : min(100, 42 + Int((secondsFromRelease - releaseDuration) * 1.2))
            s.stockVehicle.nosReleaseStartedAt = nil
        }
        s.isSimulated = true
        s.hasGPSFix = true
    }
}
