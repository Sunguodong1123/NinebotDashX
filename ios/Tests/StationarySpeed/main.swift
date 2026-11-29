import Foundation

var filter = StationarySpeedFilter()
var trip = TripStats(heartbeatTimeout: 4)
trip.confirmHeartbeat(at: 0)
let drift = [0.0, 0.52, 1.24, 0.75, 1.45, 0.95, 0.12]
for tick in 0..<4500 {
    let now = Double(tick) / 50
    if tick.isMultiple(of: 50) { trip.confirmHeartbeat(at: now) }
    let gps = drift[(tick / 50) % drift.count]
    let speed = filter.update(gpsKph: gps, inertialKph: 1.1)
    precondition(speed == 0 && filter.shouldZeroInertialSpeed(gpsKph: gps, horizontalAccelerationG: 0.012))
    trip.record(speed: speed, watts: nil, at: now)
}
precondition(trip.duration(at: 90) == 90 && trip.distanceKm == 0 && trip.maxSpeedKph == 0)
precondition(filter.update(gpsKph: 2.1, inertialKph: 3) == 0)
precondition(filter.update(gpsKph: 2.3, inertialKph: 2) > 1.5)
precondition(filter.update(gpsKph: 1.9, inertialKph: 1.8) > 1.5)
precondition(abs(filter.update(gpsKph: 25, inertialKph: 23) - 24.4) < 0.000001)
precondition(filter.update(gpsKph: 1.4, inertialKph: 1.4) == 0)
precondition(filter.update(gpsKph: 1.9, inertialKph: 2.4) == 0)
precondition(filter.update(gpsKph: 8, inertialKph: nil) == 8)
precondition(filter.update(gpsKph: nil, inertialKph: nil) == 0)
precondition(filter.update(gpsKph: 1.4, inertialKph: nil) == 0)
precondition(filter.shouldZeroInertialSpeed(gpsKph: nil, horizontalAccelerationG: 0.02))
precondition(!filter.shouldZeroInertialSpeed(gpsKph: nil, horizontalAccelerationG: 0.12))
precondition(filter.update(gpsKph: nil, inertialKph: 0.7) == 0)
precondition(filter.update(gpsKph: nil, inertialKph: 4.5) == 4.5)
precondition(filter.update(gpsKph: nil, inertialKph: 1.4) == 0)
print("PASS stationary drift, 90 seconds of connected idle time without distance, stop/start hysteresis, normal speed, GPS-only, IMU fallback and loss of sensors")
