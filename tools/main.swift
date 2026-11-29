import UIKit
import Foundation

var slots = [[Any]]()
var recordLayout = false
let dir = URL(fileURLWithPath: CommandLine.arguments[1])
let renderer = DashboardRenderer()
for theme in DashboardTheme.allCases where theme != .navHUD {
    var zero = TelemetrySnapshot()
    zero.timestamp = Date(timeIntervalSinceReferenceDate: 2)
    zero.clockText = "19:42"
    func write(_ s:TelemetrySnapshot, _ key:String) throws {
        let image = renderer.renderPreviewImage(snapshot:s,theme:theme)!
        try image.pngData()!.write(to:dir.appendingPathComponent(theme.rawValue+"_"+key+".png"))
    }
    try write(zero,"base")
    for n in 1...40 {
        var s = zero
        s.speedKph = Double(n)*2
        try write(s,"s"+String(n))
    }
    for n in -8...20 where n != 0 {
        var s = zero
        s.vehiclePowerWatts = n > 0 ? Double(n)*100 : Double(n)*75
        s.cockpitPowerMix=1; s.cockpitLastWatts=s.vehiclePowerWatts!
        try write(s,"p"+String(n))
    }
    for n in -10...10 where n != 0 {
        var s = zero
        s.longitudinalG=Double(n)/10
        try write(s,"g"+String(n))
    }
    for n in 1...20 {
        var s=zero
        s.batteryPercent=n*5
        try write(s,"b"+String(n))
    }
    if theme == .firefly {
        for n in 0..<20 {
            var s=zero
            s.timestamp=Date(timeIntervalSinceReferenceDate:Double(n)*0.205)
            try write(s,"f"+String(n))
        }
    }
    var presets:[String:[[Any]]] = [:]
    for limit in SpeedometerScale.presets {
        var s=zero
        s.dialLimit=limit
        s.isSimulated=true; s.hasGPSFix=true; s.speedKph=43.7
        s.tripDistanceKm=12.34;s.maxSpeedKph=67.8;s.avgSpeedKph=31.2;s.tripDurationSec=732
        s.vehiclePowerWatts=1456;s.peakPowerWatts=3421;s.peakRegenWatts=765
        s.batteryPercent=87;s.batteryVoltage=79.4;s.vehicleRangeKm=62.3
        s.headingDegrees=128;s.altitudeMeters=287;s.longitudinalG = -0.37
        s.cockpitPowerMix=1;s.cockpitLastWatts=1456
        slots=[];recordLayout=true
        _=renderer.renderPreviewImage(snapshot:s,theme:theme)
        recordLayout=false;presets[String(limit)]=slots
    }
    try JSONSerialization.data(withJSONObject:presets).write(to:dir.appendingPathComponent(theme.rawValue+".json"))
}
