import Foundation

// Run with the production models, frame and policy. See README for the swiftc command.
var polls = StockVehicleTelemetry()
var messages: [String] = []
func request(_ time: Double, _ writable: Bool = true, includeTires: Bool = false) -> StockVehicleField? {
    polls.next(at: time, canSend: writable, includeTires: includeTires) { messages.append($0) }
}
func reply(_ field: StockVehicleField, _ bytes: [UInt8], at time: Double,
           source: UInt8 = 1, destination: UInt8 = 0x3e, command: UInt8 = 4) {
    let original = VehicleBLEFrame(src: source, dst: destination, command: command,
                                   index: field.rawValue, payload: Data(bytes))
    let decoded = try! VehicleBLEFrame.decode(original.encode())
    polls.accept(decoded, at: time) { messages.append($0) }
}
func allowed(_ frame: VehicleBLEFrame, signedIn: Bool = true, projection: Bool = true,
             active: Bool = true, pairing: Bool = false) -> Bool {
    VehicleNavigationPolicy.permits(frame, pairing: pairing, authenticated: signedIn,
                                   wantsNavigation: projection, projectionIsActive: active)
}

for field in StockVehicleField.allCases {
    let frame = field.request
    for signedIn in [false, true] {
        for wants in [false, true] {
            let permitted = VehicleNavigationPolicy.permits(frame, pairing: false, authenticated: signedIn,
                wantsNavigation: wants, projectionIsActive: false, probingParkedDisplay: true)
            precondition(permitted == (signedIn && wants && field == .battery))
        }
    }
    precondition(allowed(frame) && !allowed(frame, signedIn: false) && !allowed(frame, active: false))
    precondition(!allowed(frame, projection: false) && !allowed(frame, pairing: true))
    for byte: UInt8 in [0, 1, 3, 4, 8, 255] {
        precondition(!allowed(VehicleBLEFrame(src: frame.src, dst: frame.dst, command: frame.command,
                                             index: frame.index, payload: Data([byte]))))
    }
    for index: UInt8 in [0x27, 0x5f, 0, 255] {
        precondition(!allowed(VehicleBLEFrame(src: frame.src, dst: frame.dst, command: frame.command,
                                             index: index, payload: frame.payload)))
    }
    for cmd: UInt8 in [2, 3, 4] {
        precondition(!allowed(VehicleBLEFrame(src: frame.src, dst: frame.dst, command: cmd,
                                             index: frame.index, payload: frame.payload)))
    }
}
precondition(StockVehicleField.allCases.map { Array(try! $0.request.encode()) } == [
    [0x5a,0xa5,1,0x3e,1,1,0xb5,2], [0x5a,0xa5,1,0x3e,1,1,0x25,2],
    [0x5a,0xa5,1,0x3e,1,1,0xbd,2], [0x5a,0xa5,1,0x3e,1,1,0xaf,2], [0x5a,0xa5,1,0x3e,1,1,0x26,2],
    [0x5a,0xa5,1,0x3e,4,1,0x8a,10],
    [0x5a,0xa5,1,0x3e,1,1,0xb9,2], [0x5a,0xa5,1,0x3e,1,1,0xba,2],
    [0x5a,0xa5,1,0x3e,1,1,0x5e,2]
])
precondition(!allowed(VehicleBLEFrame(src: 0x3e, dst: 1, command: 1, index: 0x8a, payload: Data([10]))))
precondition(!allowed(VehicleBLEFrame(src: 0x3e, dst: 4, command: 1, index: 0xb5, payload: Data([2]))))
precondition(allowed(VehicleBLEFrame(src: 0x3e, dst: 0x23, command: 0x71, index: 0, payload: Data([1])), active: false))
precondition(allowed(VehicleBLEFrame(src: 0x3e, dst: 0x23, command: 0x71, index: 0, payload: Data([0])), projection: false))
print("Exact stock read frames permitted in the active authenticated session; navigation unaffected.")

precondition(request(0, false) == nil && request(0) == .battery)
reply(.battery, [89, 0], at: 0.01, source: 4)
reply(.battery, [89, 0], at: 0.02, destination: 1)
reply(.battery, [89, 0], at: 0.03, command: 2)
reply(.range, [0x3e,3], at: 0.04)
precondition(request(0.05) == nil && polls.readings(at: 0.05).batteryPercent == nil)
reply(.battery, [89, 0], at: 0.06)
precondition(request(0.07) == .range)
reply(.range, [0x3e,3], at: 0.08)
precondition(request(0.14) == .power)
reply(.power, [0xdc,5], at: 0.15)
precondition(request(0.19) == .speed)
reply(.speed, [0xf0, 0], at: 0.195)
let initial = polls.readings(at: 0.2)
precondition(initial.batteryPercent == 89 && initial.rangeKm == 83 && initial.watts == 1500 && initial.speedKph == 24)
var dash = TelemetrySnapshot()
dash.speedKph = 27.5
initial.apply(to: &dash)
precondition(dash.speedKph == 27.5 && dash.vehiclePowerWatts == 1500 && dash.batteryPercent == 89)
precondition(dash.vehicleRangeKm == 83 && dash.batterySource == .vehicleBLE && dash.stockVehicle.rangeKm == 83)
precondition(request(0.205) == .tripDistance)
reply(.runningTime, [0x06,0x07], at: 0.207)
reply(.tripDistance, [0x5d,0], at: 0.21)
precondition(request(0.22) == .runningTime)
reply(.runningTime, [0x06,0x07], at: 0.23)
let tripReadings = polls.readings(at: 0.24)
precondition(tripReadings.tripDistanceKm == 9.3 && tripReadings.runningTimeSec == 1798)
precondition(request(0.25) == .nos)
reply(.nos, [100,1], at: 0.26)
precondition(request(0.395) == .power)
reply(.power, [0x12,0xfd], at: 0.4)
precondition(polls.readings(at: 0.41).watts == -750)
precondition(request(0.51) == .nos)
reply(.nos, [100,1], at: 0.52)
precondition(request(0.66) == .power)
reply(.power, [0, 0], at: 0.68)
precondition(polls.readings(at: 0.7).watts == 0 && messages.count == 7)
precondition(polls.readings(at: 3.3).watts == nil && polls.readings(at: 3.3).batteryPercent == 89)
precondition(polls.readings(at: 9.09).batteryPercent == nil && polls.readings(at: 9.09).rangeKm == nil)
var tripDisplay = TelemetrySnapshot()
tripDisplay.tripDistanceKm = 1.25
tripDisplay.tripDurationSec = 83
tripReadings.apply(to: &tripDisplay)
precondition(tripDisplay.displayedTripDistanceKm == 9.3 && tripDisplay.displayedTripDurationSec == 1798)
tripDisplay.isSimulated = true
precondition(tripDisplay.displayedTripDistanceKm == 1.25 && tripDisplay.displayedTripDurationSec == 83)
tripDisplay.isSimulated = false
polls.readings(at: 9.22).apply(to: &tripDisplay)
precondition(tripDisplay.displayedTripDistanceKm == 1.25 && tripDisplay.displayedTripDurationSec == 1798)
polls.readings(at: 9.24).apply(to: &tripDisplay)
precondition(tripDisplay.displayedTripDistanceKm == 1.25 && tripDisplay.displayedTripDurationSec == 83)
StockVehicleReadings(tripDistanceKm: 0, runningTimeSec: 0).apply(to: &tripDisplay)
precondition(tripDisplay.displayedTripDistanceKm == 0 && tripDisplay.displayedTripDurationSec == 0)
print("89%, 83 km, 1500 W, regen, valid zero, independent expiry and original speed passed.")

polls = StockVehicleTelemetry()
precondition(request(10) == .battery)
reply(.battery, [55], at: 10.81)
precondition(polls.readings(at: 10.81).batteryPercent == nil && request(10.82) == .range)
reply(.range, [0xff,0xff], at: 10.83)
precondition(request(10.84) == .power)
reply(.power, [9], at: 10.85)
precondition(request(10.86) == .speed)
reply(.speed, [0xff,0xff], at: 10.87)
precondition(request(10.88) == .tripDistance)
reply(.tripDistance, [0xff,0xff], at: 10.89)
precondition(request(10.90) == .runningTime)
reply(.runningTime, [1], at: 10.91)
precondition(request(10.92) == .nos)
reply(.nos, [0xff,0xff], at: 10.93)
precondition(polls.readings(at: 11).tripDistanceKm == nil && polls.readings(at: 11).runningTimeSec == nil)
precondition(request(11) == nil && request(14.83) == .battery)
reply(.battery, [255,0], at: 14.84)
precondition(polls.readings(at: 14.84).batteryPercent == nil)
precondition(request(14.85) == .range)
reply(.range, [0,0], at: 14.86)
precondition(request(14.87) == .power)
reply(.power, [0,0], at: 14.88)
precondition(polls.readings(at: 14.9).rangeKm == 0 && polls.readings(at: 14.9).watts == 0)
precondition(request(14.90) == .speed)
reply(.speed, [0,0], at: 14.91)
precondition(request(30) == .battery)
reply(.battery, [0], at: 30.01)
precondition(polls.readings(at: 30.01).batteryPercent == 0)
polls = StockVehicleTelemetry()
reply(.battery, [99], at: 30.02)
precondition(polls.readings(at: 30.02).batteryPercent == nil && request(30.03) == .battery)
var fallback = TelemetrySnapshot()
fallback.batteryPercent = 70
fallback.batterySource = .antBMS
fallback.vehiclePowerWatts = 45
StockVehicleReadings(rangeKm: 42).apply(to: &fallback)
precondition(fallback.batteryPercent == 70 && fallback.batterySource == .antBMS)
precondition(fallback.vehiclePowerWatts == 45 && fallback.vehicleRangeKm == 42)
StockVehicleReadings(batteryPercent: 0, watts: 0).apply(to: &fallback)
precondition(fallback.batteryPercent == 0 && fallback.vehiclePowerWatts == 0 && fallback.batterySource == .vehicleBLE)
print("Backpressure, expired and malformed replies, partial support, reconnect and per-field fallback passed.")


polls = StockVehicleTelemetry()
precondition(request(0) == .battery)
polls.sendFailed(at: 0) { messages.append($0) }
precondition(request(0.01) == .range)
reply(.range, [5,0], at: 0.02)
var slowOrder: [StockVehicleField] = []
for now in [20.0, 40, 60, 80, 100, 120, 140] {
    let field = request(now)!
    slowOrder.append(field)
    reply(field, [1,0], at: now + 0.01)
}
precondition(slowOrder == [.power, .speed, .tripDistance, .runningTime, .nos, .battery, .range])
print("Transport failure and sparse dashboard ticks do not starve other fields.")

polls = StockVehicleTelemetry()
precondition(request(0) == .battery)
reply(.battery, [88], at: 0.01)
precondition(request(0.02) == .range)
reply(.range, [0x39, 0x03], at: 0.03)
precondition(polls.readings(at: 0.04).rangeKm == 82.5)
polls.selectRange(.precise)
precondition(polls.readings(at: 0.04).rangeKm == nil && polls.readings(at: 0.04).batteryPercent == 88)
precondition(request(0.04) == .power)
reply(.power, [0,0], at: 0.05)
precondition(request(0.052) == .speed)
reply(.speed, [0,0], at: 0.055)
precondition(request(0.056) == .tripDistance)
reply(.tripDistance, [0,0], at: 0.057)
precondition(request(0.058) == .runningTime)
reply(.runningTime, [0,0], at: 0.059)
precondition(request(0.06) == .nos)
reply(.nos, [0,1], at: 0.061)
precondition(request(0.062) == .preciseRange)
reply(.range, [0x39,0x03], at: 0.07)
precondition(polls.readings(at: 0.07).rangeKm == nil)
reply(.preciseRange, [0x7a,0x02], at: 0.08)
precondition(messages.last?.contains("63.4 km [7A 02]") == true)
let reading = polls.readings(at: 0.1)
precondition(reading.rangeMode == .precise && reading.rangeKm == 63.4)
precondition(reading.tripDistanceKm == 0 && reading.runningTimeSec == 0)
reading.apply(to: &dash)
precondition(StockVehicleReadings.rangeText(dash.vehicleRangeKm) == "63.4 km")
precondition(StockVehicleReadings.rangeText(StockVehicleField.preciseRange.decode(Data([0x76,0x02]))) == "63.0 km")
precondition(StockVehicleReadings.rangeText(StockVehicleField.preciseRange.decode(Data([0xff,0xff]))) == "—")
precondition(StockVehicleReadings.rangeText(StockVehicleField.preciseRange.decode(Data([0,0]))) == "0.0 km")
polls.selectRange(.standard)
precondition(polls.readings(at: 0.12).rangeKm == nil && request(0.12) == .range)
polls.selectRange(.precise)
polls.selectRange(.standard)
reply(.range, [0x39,0x03], at: 0.14)
precondition(polls.readings(at: 0.14).rangeKm == nil && request(0.15) == .range)
polls.selectRange(.precise)
precondition(request(0.16) == nil && request(1.0) == .power)
reply(.power, [42,0], at: 1.01)
precondition(request(1.012) == .speed)
reply(.speed, [0,0], at: 1.015)
precondition(request(1.02) == .nos)
reply(.nos, [0,1], at: 1.022)
precondition(request(1.025) == .preciseRange)
reply(.preciseRange, [0xff,0xff], at: 1.03)
precondition(polls.readings(at: 1.04).rangeKm == nil && polls.readings(at: 1.04).watts == 42)
polls = StockVehicleTelemetry(rangeMode: .precise)
precondition(request(2) == .battery)
reply(.battery, [88], at: 2.01)
precondition(request(2.02) == .preciseRange && request(2.83) == .power)
precondition(polls.readings(at: 2.84).rangeKm == nil)
print("PASS precise range mode, decimal dashboard formatting, rapid switch, missing and late replies, and reconnect")

var selector = DashboardSpeedSelector()
func estimate(_ wheel: Double?, _ gps: Double?, _ fix: Double?) -> (Double, DashboardSpeedSource) {
    selector.select(bluetooth: wheel, gps: gps, fixTime: fix, phoneSpeed: gps ?? 0)
}
precondition(StockVehicleField.speed.decode(Data([0xf5,0])) == 24.5)
precondition(StockVehicleField.speed.decode(Data([0xff,0xff])) == nil && StockVehicleField.speed.decode(Data([1])) == nil)
precondition(estimate(0, 0.9, 0) == (0, .bluetooth))
precondition(estimate(0.4, 1.1, 0.25) == (0, .bluetooth))
precondition(estimate(1, 1.1, 0.5) == (1, .bluetooth))
precondition(estimate(2, 0, 0.75) == (2, .bluetooth))
precondition(estimate(1, 0, 1) == (1, .bluetooth))
precondition(estimate(0, 0.9, 1.25) == (0, .bluetooth))
precondition(selector.select(bluetooth: nil, gps: 0.9, fixTime: 1.5, phoneSpeed: 0) == (0, .gps))
precondition(estimate(1, nil, nil) == (1, .bluetooth))
precondition(estimate(24, 24.5, 2) == (24.25, .blended))
precondition(estimate(24, 28, 3) == (24, .bluetooth))
precondition(estimate(24, 28, 3) == (24, .bluetooth))
precondition(estimate(24, 29, 4) == (29, .gps))
precondition(estimate(21, 23.5, 5) == (23.5, .gps))
precondition(estimate(21, 22, 6) == (22, .gps))
precondition(estimate(21, 22, 6) == (22, .gps))
precondition(estimate(21, 22, 7) == (22, .gps))
precondition(estimate(21, 22, 8) == (21, .bluetooth))
precondition(estimate(18, nil, nil) == (18, .bluetooth))
precondition(estimate(nil, 17, 9) == (17, .gps))
precondition(estimate(nil, nil, nil) == (0, .waiting))

precondition(selector.select(bluetooth: nil, gps: 0, fixTime: 12, phoneSpeed: 0,
                             compensatedGPSSpeed: 3) == (3, .gps))
precondition(selector.select(bluetooth: nil, gps: nil, fixTime: nil, phoneSpeed: 0,
                             compensatedGPSSpeed: 3) == (0, .waiting))
precondition(selector.select(bluetooth: 20, gps: 23, fixTime: 13, phoneSpeed: 23,
                             compensatedGPSSpeed: 28) == (20, .bluetooth))
precondition(selector.select(bluetooth: 24, gps: 24.5, fixTime: 14, phoneSpeed: 24.5,
                             compensatedGPSSpeed: 28) == (26, .blended))
precondition(selector.select(bluetooth: 24, gps: 26, fixTime: 15, phoneSpeed: 26,
                             compensatedGPSSpeed: 29) == (24, .bluetooth))
precondition(selector.select(bluetooth: 24, gps: 27, fixTime: 16, phoneSpeed: 27,
                             compensatedGPSSpeed: 30) == (30, .gps))

var gpsOnlyPoller = StockVehicleTelemetry()
for tick in 0..<100 {
    let now = Double(tick) / 10
    if let field = gpsOnlyPoller.next(at: now, canSend: true, includeSpeed: false, includeTires: false, report: { _ in }) {
        precondition(field != .speed)
        gpsOnlyPoller.accept(VehicleBLEFrame(src: 1,dst: 0x3e,command: 4,index: field.rawValue,payload: Data([0,0])), at: now+0.01) { _ in }
    }
}
precondition(polls.readings(at: 100).speedKph == nil)
print("PASS hybrid crossover, BLE crawl and stationary zero, distinct GPS fixes, fallback and GPS-only polling")

var detector = HardBrakingDetector()
for sample in 0...8 {
    detector.ingest(forwardG: -0.5, angularRate: 1.4, at: Double(sample) * 0.02)
}
precondition(detector.eventAt == nil)
for sample in 0...5 {
    detector.ingest(forwardG: -0.36, angularRate: 0.25, at: 1 + Double(sample) * 0.02)
}
let brakeEvent = detector.eventAt!
detector.ingest(forwardG: -0.5, angularRate: 0.1, at: 1.12)
precondition(detector.eventAt == brakeEvent)
for sample in 0...8 {
    detector.ingest(forwardG: 0, angularRate: 0.1, at: 1.14 + Double(sample) * 0.02)
}
for sample in 0...5 {
    detector.ingest(forwardG: -0.36, angularRate: 0.25, at: 1.34 + Double(sample) * 0.02)
}
precondition(detector.eventAt! > brakeEvent)

var brakePoller = StockVehicleTelemetry()
func brakeRequest(_ now: Double, event: Double? = nil, hybrid: Bool = true) -> StockVehicleField? {
    brakePoller.next(at: now, canSend: true, includeSpeed: hybrid, includeTires: false,
                     brakingSince: event, report: { _ in })
}
func brakeReply(_ field: StockVehicleField, word: UInt8, at now: Double) {
    brakePoller.accept(VehicleBLEFrame(src: 1, dst: 0x3e, command: 4, index: field.rawValue,
                                       payload: Data([word, 0])), at: now) { _ in }
}
precondition(brakeRequest(0) == .battery)
precondition(brakeRequest(0.1, event: 0.05) == nil)
brakeReply(.battery, word: 70, at: 0.12)
precondition(brakeRequest(0.13, event: 0.05) == .speed)
brakeReply(.speed, word: 100, at: 0.14)
precondition(brakePoller.readings(at: 0.15).speedRequestAt == 0.13)
precondition(brakeRequest(0.15, event: 0.05) == .range)
precondition(brakePoller.readings(at: 1.65).speedRequestAt == nil)
brakePoller = StockVehicleTelemetry()
precondition(brakeRequest(0.13, event: 0.05, hybrid: false) == .battery)
brakePoller = StockVehicleTelemetry()
precondition(brakeRequest(0.13, event: 0.05) == .speed)
precondition(brakeRequest(1, event: 0.05) == .battery)
brakeReply(.battery, word: 70, at: 1.01)
precondition(brakeRequest(1.04, event: 1.03) == .range, "Urgent read must respect speed failure backoff")

var brakeSelector = DashboardSpeedSelector()
func brakingSpeed(_ wheel: Double?, _ gps: Double?, _ fix: Double, requestAt: Double?, now: Double)
    -> (Double, DashboardSpeedSource) {
    brakeSelector.select(bluetooth: wheel, gps: gps, fixTime: fix, phoneSpeed: gps ?? 0,
                         wheelRequestAt: requestAt, now: now)
}
precondition(brakingSpeed(24, 31, 12, requestAt: 1, now: 1.1) == (24, .bluetooth))
precondition(brakingSpeed(24, 32, 13, requestAt: 1.5, now: 1.9) == (32, .gps))
precondition(brakeSelector.brakingRead(for: 2, enabled: true, previousWheel: 24, at: 2.01) == 2)
precondition(brakingSpeed(10, 32, 13, requestAt: 1.99, now: 2.02) == (32, .gps))
precondition(brakingSpeed(24, 32, 13, requestAt: 2.03, now: 2.04) == (32, .gps))
precondition(brakingSpeed(10, 32, 13, requestAt: 2.2, now: 2.3) == (10, .bluetooth))
precondition(brakingSpeed(9, 32, 14, requestAt: 3.9, now: 4) == (9, .bluetooth))
precondition(brakingSpeed(9, 12, 15, requestAt: 4.3, now: 4.4) == (9, .bluetooth))
precondition(brakingSpeed(9, 12, 15, requestAt: 4.3, now: 4.5) == (9, .bluetooth))
precondition(brakingSpeed(24, 31, 16, requestAt: 4.9, now: 5) == (24, .bluetooth))
precondition(brakingSpeed(24, 33, 17, requestAt: 5.9, now: 6) == (33, .gps))
precondition(brakeSelector.brakingRead(for: 6.1, enabled: true, previousWheel: 24, at: 6.2) == 6.1)
precondition(brakingSpeed(10, 32, 18, requestAt: 6.3, now: 6.4) == (10, .bluetooth))
precondition(brakingSpeed(nil, 18, 19, requestAt: nil, now: 8) == (18, .gps))
precondition(brakeSelector.brakingRead(for: 6.1, enabled: true, previousWheel: 24, at: 8) == nil)
print("PASS hard braking, legacy wheel cap, fresh priority query, stale GPS rebound, and BLE loss")

let packet: [UInt8] = [1, 0, 130, 120, 70, 65, 0, 0, 0, 0]
let expected = StockTires(frontPressureBar: 2.4, frontTemperatureC: 25, rearPressureBar: 2.6, rearTemperatureC: 30)
precondition(StockTires.decode(Data(packet)) == expected)
precondition(StockTires.decode(Data(packet.dropLast())) == nil)
precondition(StockTires.decode(Data(packet + [255, 255])) == expected)
precondition(StockTires.decode(Data(repeating: 0, count: 10))?.hasSamples == false)
precondition(StockTires.decode(Data([0, 0, 0, 122, 0, 35, 0, 0, 0, 0])) ==
             StockTires(frontPressureBar: 2.44, frontTemperatureC: -5))
let tireAlerts: [(Double?, Double?, Int)] = [
    (nil, nil, 0), (1.85, 51, 0), (3.10, nil, 0),
    (1.84, nil, 1), (1.55, nil, 1), (3.35, nil, 1), (nil, 52, 1),
    (1.54, nil, 2), (3.36, nil, 2), (nil, 62, 2), (3.20, 62, 2)
]
for (pressure, temperature, level) in tireAlerts {
    precondition(StockTires.alertLevel(pressureBar: pressure, temperatureC: temperature) == level)
}
polls = StockVehicleTelemetry()
reply(.tires, packet, at: 0, source: 4)
precondition(!polls.readings(at: 0).tires.hasSamples)
for (offset, field) in [StockVehicleField.battery, .range, .power, .speed].enumerated() {
    let now = Double(offset) / 50
    precondition(request(now, includeTires: true) == field)
    reply(field, [55, 0], at: now + 0.01)
}
precondition(request(0.1, includeTires: true) == .tires)
reply(.tires, packet, at: 0.11)
reply(.tires, packet, at: 0.12, source: 4, destination: 1)
reply(.tires, packet, at: 0.13, source: 4, command: 2)
reply(.tires, [1, 2], at: 0.14, source: 4)
precondition(!polls.readings(at: 0.15).tires.hasSamples)
reply(.tires, packet, at: 1.2, source: 4)
precondition(polls.readings(at: 76.19).tires == expected)
precondition(!polls.readings(at: 76.21).tires.hasSamples)

polls = StockVehicleTelemetry()
var tireAttempts: [Double] = []
for tick in 0..<3800 {
    let now = Double(tick) / 10
    guard let field = polls.next(at: now, canSend: true, includeSpeed: false, report: { _ in }) else { continue }
    if field == .tires {
        tireAttempts.append(now)
    } else {
        precondition(field != .speed)
        reply(field, [55, 0], at: now + 0.01)
    }
}
precondition(tireAttempts.count == 3 && tireAttempts[1] - tireAttempts[0] >= 60 &&
             tireAttempts[2] - tireAttempts[1] >= 300)
print("PASS OEM tire payload, strict matching, missing samples, expiry and unsupported-board backoff")

precondition(StockVehicleField.nos.decode(Data([0, 1])) == 0)
precondition(StockVehicleField.nos.decode(Data([100, 1])) == 100)
for invalid: [UInt8] in [[100, 0], [255, 0], [101, 1], [255, 255], [1], [1, 1, 0]] {
    precondition(StockVehicleField.nos.decode(Data(invalid)) == nil)
}

polls = StockVehicleTelemetry()
func reachStockField(_ target: StockVehicleField = .nos, after start: TimeInterval,
                     watts: Int16, remaining: UInt8 = 100) -> TimeInterval {
    let bits = UInt16(bitPattern: watts)
    for offset in 0..<100 {
        let now = start + Double(offset) * 0.04
        guard let field = request(now) else { continue }
        if field == target { return now }
        let payload: [UInt8]
        switch field {
        case .power: payload = [UInt8(truncatingIfNeeded: bits), UInt8(bits >> 8)]
        case .nos: payload = [remaining, 1]
        default: payload = [0, 0]
        }
        reply(field, payload, at: now + 0.01)
    }
    preconditionFailure("waiting for \(target) request")
}

var time = reachStockField(after: 0, watts: 1600)
reply(.nos, [100,1], at: time + 0.01, source: 4)
precondition(polls.readings(at: time + 0.01).nosPercent == nil)
reply(.nos, [100,1], at: time + 0.02)
let firstNos = polls.readings(at: time + 0.02)
precondition(firstNos.nosPercent == 100 && firstNos.nosReleaseStartedAt == nil)

time = reachStockField(after: time + 0.4, watts: 1600)
let onset = time + 0.01
reply(.nos, [94,1], at: onset)
precondition(polls.readings(at: time + 0.02).nosReleaseStartedAt == onset)
time = reachStockField(after: time + 0.4, watts: 1600)
reply(.nos, [90,1], at: time + 0.01)
var nosFrame = TelemetrySnapshot()
polls.readings(at: time + 0.02).apply(to: &nosFrame)
precondition(nosFrame.stockVehicle.nosPercent == 90 && nosFrame.stockVehicle.nosReleaseStartedAt == onset)
precondition(polls.readings(at: time + 1.3).nosReleaseStartedAt == nil)

time = reachStockField(after: time + 0.4, watts: 1600)
reply(.nos, [91,1], at: time + 0.01)
precondition(polls.readings(at: time + 0.02).nosReleaseStartedAt == nil)
time = reachStockField(after: time + 0.4, watts: -400)
reply(.nos, [84,1], at: time + 0.01)
precondition(polls.readings(at: time + 0.02).nosPercent == 84 && polls.readings(at: time + 0.02).nosReleaseStartedAt == nil)

time = reachStockField(after: time + 2.6, watts: 1600)
precondition(polls.readings(at: time).nosPercent == nil)
reply(.nos, [75,1], at: time + 0.01)
precondition(polls.readings(at: time + 0.02).nosReleaseStartedAt == nil)
time = reachStockField(after: time + 0.4, watts: 1600)
reply(.nos, [68,1], at: time + 0.01)
precondition(polls.readings(at: time + 0.02).nosReleaseStartedAt != nil)
time = reachStockField(after: time + 0.4, watts: 1600)
reply(.nos, [255,255], at: time + 0.01)
precondition(polls.readings(at: time + 0.02).nosPercent == nil && polls.readings(at: time + 0.02).nosReleaseStartedAt == nil)
polls = StockVehicleTelemetry()
time = reachStockField(after: time + 0.1, watts: 1600)
reply(.nos, [56,1], at: time + 0.01)
precondition(polls.readings(at: time + 0.02).nosReleaseStartedAt == nil)

for (initialWatts, replyDelay, confirm): (Int16, Double, Bool) in [
    (0, 0.02, true), (0, 0.43, false), (-400, 0.02, false)
] {
    polls = StockVehicleTelemetry()
    time = reachStockField(after: 0, watts: initialWatts)
    reply(.nos, [100,1], at: time + 0.01)
    let nextNos = reachStockField(after: time + 0.26, watts: initialWatts)
    precondition(nextNos - time < 0.5)
    reply(.nos, [99,1], at: nextNos + 0.01)
    precondition(polls.readings(at: nextNos + 0.01).nosReleaseStartedAt == nil)
    let nextPower = reachStockField(.power, after: nextNos + replyDelay,
                                    watts: initialWatts, remaining: 99)
    reply(.power, [0x40,0x06], at: nextPower + 0.01)
    precondition(polls.readings(at: nextPower + 0.01).nosReleaseStartedAt == (confirm ? nextPower + 0.01 : nil))
}

polls = StockVehicleTelemetry()
time = reachStockField(after: 0, watts: 1600)
reply(.nos, [100,1], at: time + 0.01)
let missedNos = reachStockField(after: time + 0.26, watts: 1600)
let retryNos = reachStockField(after: missedNos + 0.36, watts: 1600)
precondition(retryNos - missedNos < 0.6 && polls.readings(at: retryNos).nosPercent == 100)
reply(.nos, [99,1], at: retryNos + 0.01)
precondition(polls.readings(at: retryNos + 0.02).nosReleaseStartedAt == retryNos + 0.01)
let secondMiss = reachStockField(after: retryNos + 0.26, watts: 1600)
let secondRetry = reachStockField(after: secondMiss + 0.36, watts: 1600)
precondition(request(secondRetry + 0.36) != .nos && polls.readings(at: secondRetry + 0.36).nosPercent == nil)

polls = StockVehicleTelemetry()
var nosAttempts: [TimeInterval] = []
var speedReads = 0
for tick in 0..<3800 {
    let now = Double(tick) / 10
    guard let field = request(now) else { continue }
    if field == .nos {
        nosAttempts.append(now)
    } else {
        if field == .speed { speedReads += 1 }
        reply(field, [0,0], at: now + 0.01)
    }
}
precondition(nosAttempts.count == 3 && nosAttempts[1] - nosAttempts[0] >= 60 &&
             nosAttempts[2] - nosAttempts[1] >= 300 && speedReads > 400)
print("PASS NOS decoding, inferred release, expiry, reconnect and independent read backoff")

let statusRequests: [(DashboardStatusTheme, [UInt8])] = [(.day, [1, 0, 0, 0]), (.night, [1, 0, 1, 0])]
for (mode, payload) in statusRequests {
    let frame = mode.request
    precondition(frame.src == 0x3e && frame.dst == 0x23 && frame.command == 6 && frame.index == 0xf7)
    precondition(frame.payload == Data(payload) && allowed(frame))
    precondition(!allowed(frame, signedIn: false) && !allowed(frame, projection: false) &&
                 !allowed(frame, active: false) && !allowed(frame, pairing: true))
}
precondition(!allowed(VehicleBLEFrame(src: 0x3e, dst: 0x23, command: 6, index: 0xf7, payload: Data([3, 0, 1, 0]))))
var status = DashboardStatusThemeSync()
status.observe(luminance: 0, at: 0)
precondition(status.pending(at: 0) == .night)
status.attempted(.night)
status.observe(luminance: 255, at: 1)
status.observe(luminance: 130, at: 2)
precondition(status.pending(at: 2) == nil)
status.observe(luminance: 170, at: 3)
status.observe(luminance: 152, at: 4)
precondition(status.pending(at: 4) == nil)
status.observe(luminance: 210, at: 5)
precondition(status.pending(at: 5) == .day && status.pending(at: 7.01) == nil)
status.attempted(.day)
status.observe(luminance: 113, at: 6)
precondition(status.pending(at: 6) == nil)
status.observe(luminance: 112, at: 7)
status.observe(luminance: 70, at: 10)
precondition(status.pending(at: 10) == nil)
status.observe(luminance: 0, at: 11)
status.observe(luminance: 0, at: 12)
precondition(status.pending(at: 12) == .night)
print("PASS exact active-session color payload, hysteresis, stale samples and switch dwell")
