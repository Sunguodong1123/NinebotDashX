import Foundation

// Run with the production models, frame and policy. See README for the swiftc command.
var polls = StockVehicleTelemetry()
var messages: [String] = []
func request(_ time: Double, _ writable: Bool = true) -> StockVehicleField? {
    polls.next(at: time, canSend: writable) { messages.append($0) }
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
    for index: UInt8 in [0x27, 0x5e, 0, 255] {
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
    [0x5a,0xa5,1,0x3e,1,1,0xbd,2], [0x5a,0xa5,1,0x3e,1,1,0xaf,2], [0x5a,0xa5,1,0x3e,1,1,0x26,2]
])
precondition(allowed(VehicleBLEFrame(src: 0x3e, dst: 0x23, command: 0x71, index: 0, payload: Data([1])), active: false))
precondition(allowed(VehicleBLEFrame(src: 0x3e, dst: 0x23, command: 0x71, index: 0, payload: Data([0])), projection: false))
print("Five exact read frames permitted in the active authenticated session; navigation unaffected.")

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
precondition(request(0.395) == .power)
reply(.power, [0x12,0xfd], at: 0.4)
precondition(polls.readings(at: 0.41).watts == -750)
precondition(request(0.66) == .power)
reply(.power, [0, 0], at: 0.68)
precondition(polls.readings(at: 0.7).watts == 0 && messages.count == 4)
precondition(polls.readings(at: 3.3).watts == nil && polls.readings(at: 3.3).batteryPercent == 89)
precondition(polls.readings(at: 9.09).batteryPercent == nil && polls.readings(at: 9.09).rangeKm == nil)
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
for now in [20.0, 40, 60, 80] {
    let field = request(now)!
    slowOrder.append(field)
    reply(field, [1,0], at: now + 0.01)
}
precondition(slowOrder == [.power, .speed, .battery, .range])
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
precondition(request(0.06) == .preciseRange)
reply(.range, [0x39,0x03], at: 0.07)
precondition(polls.readings(at: 0.07).rangeKm == nil)
reply(.preciseRange, [0x7a,0x02], at: 0.08)
precondition(messages.last?.contains("63.4 km [7A 02]") == true)
let reading = polls.readings(at: 0.1)
precondition(reading.rangeMode == .precise && reading.rangeKm == 63.4)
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
precondition(request(1.02) == .preciseRange)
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
precondition(estimate(0, 0.9, 0) == (0, .bluetooth) && estimate(1, 1.1, 1) == (0, .bluetooth))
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

var gpsOnlyPoller = StockVehicleTelemetry()
for tick in 0..<100 {
    let now = Double(tick) / 10
    if let field = gpsOnlyPoller.next(at: now, canSend: true, includeSpeed: false, report: { _ in }) {
        precondition(field != .speed)
        gpsOnlyPoller.accept(VehicleBLEFrame(src: 1,dst: 0x3e,command: 4,index: field.rawValue,payload: Data([0,0])), at: now+0.01) { _ in }
    }
}
precondition(polls.readings(at: 100).speedKph == nil)
print("PASS hybrid crossover, distinct GPS fixes, stationary zero, fallback and GPS-only polling")
