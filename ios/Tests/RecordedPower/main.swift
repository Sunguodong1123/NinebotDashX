import Foundation
import CoreVideo
import UIKit

var snap = TelemetrySnapshot()
snap.timestamp = Date(timeIntervalSinceReferenceDate: 88.1)
snap.speedKph = 53
snap.longitudinalG = 0.26
snap.peakPowerWatts = 3400
snap.peakRegenWatts = 1100
snap.cockpitPowerMix = 1

// Same trip scales as the BMW clip. Unit conversion is independent of the mode.
let recording: [(Double,String,String,MotorPowerGauge.Level)] = [
    (1800,"1.8","kW",.sport), (2600,"2.6","kW",.boost), (3200,"3.2","kW",.maximum),
    (3400,"3.4","kW",.maximum), (2500,"2.5","kW",.boost), (1000,"1.0","kW",.eco),
    (604,"604","W",.eco), (135,"135","W",.eco), (-8,"-8","W",.idle),
    (-522,"-522","W",.recovery), (-877,"-877","W",.recovery),
    (-976,"-976","W",.recovery), (-1100,"-1.1","kW",.recovery), (1200,"1.2","kW",.sport)
]
for (watts,number,unit,level) in recording {
    snap.vehiclePowerWatts = watts
    let gauge = MotorPowerGauge(snap)
    precondition(gauge.level == level && gauge.outputScale == 3500 && gauge.recoveryScale == 1200)
    precondition(MotorPowerGauge.display(watts) == (number,unit))
    precondition(gauge.output == 0 || gauge.recovery == 0)
}
for (watts,level): (Double,MotorPowerGauge.Level) in [(15,.idle),(-15,.idle),(-16,.recovery),(1049,.eco),(1050,.sport),(2100,.boost),(2975,.maximum)] {
    snap.vehiclePowerWatts = watts
    precondition(MotorPowerGauge(snap).level == level)
}
snap.vehiclePowerWatts = nil
precondition(MotorPowerGauge(snap).level == .unavailable && MotorPowerGauge(snap).hold == 0)
precondition(MotorPowerGauge.display(nil).number == "—")
precondition(MotorPowerGauge.display(999.5) == ("1.0","kW"))
precondition(MotorPowerGauge.display(-0.3) == ("0","W"))
var hold = MotorPowerPeakHold()
precondition(hold.update(3400,at:0)==3400)
precondition(hold.update(500,at:0.8)==3400)
precondition(abs(hold.update(-522,at:1.1)-2880)<0.001)
precondition(hold.update(nil,at:1.2)==0)
precondition(hold.update(1400,at:1.3)==1400)
precondition(hold.update(-522,at:10)==0)
print("PASS observed levels, signed W/kW, auto scales, peak hold and source loss")

let percentages = PowerPercentDisplay()
for (watts, text) in [(0.0, "0"), (86, "2"), (4200, "100"), (4500, "100"),
                      (-10, "-1"), (-250, "-25"), (-1000, "-100"), (-1250, "-100"), (-0.3, "0")] {
    precondition(percentages.text(for: watts) == text)
}
let custom = PowerPercentDisplay(driveWatts: 5000, regenWatts: 2000)
precondition(custom.text(for: 3000) == "60" && custom.text(for: -500) == "-25")
precondition(PowerPercentDisplay(driveWatts: 0, regenWatts: -1) == percentages)
precondition(percentages.text(for: .nan) == "—")
print("PASS W% reference values, signed recovery, saturation, and custom reference values")

var cockpit = snap
cockpit.vehiclePowerWatts = 2100
let cockpitPower = PowerFXState()
func cockpitReading(_ theme: DashboardTheme = .virtualCockpit) -> PowerReading {
    computePowerReading(state: cockpitPower, s: NinebotThemeTelemetry(cockpit, mapAccuracy: nil, theme: theme))
}
let defaultScale = cockpitReading()
precondition(defaultScale.outputScale == 4200 && defaultScale.outputFrac == 0.5)
cockpit.powerPercentReference = custom
let changedScale = cockpitReading()
precondition(changedScale.outputScale == 5000 && abs(changedScale.outputFrac - 0.42) < 0.0001)
let wattsText = splitPowerValue(cockpit.vehiclePowerWatts, percentage: cockpit.powerPercentDisplay, compact: false)
precondition(wattsText.value == "2100" && wattsText.unit == "W")
cockpit.powerPercentEnabled = true
let percentScale = cockpitReading()
precondition(percentScale.outputScale == changedScale.outputScale && percentScale.outputFrac == changedScale.outputFrac)
let percentText = splitPowerValue(cockpit.vehiclePowerWatts, percentage: cockpit.powerPercentDisplay, compact: false)
precondition(percentText.value == "42" && percentText.unit == "W%")
precondition(cockpitReading(.sport).outputScale == adaptivePowerOutputScale(cockpit.peakPowerWatts))
cockpit.vehiclePowerWatts = -500
let percentRecovery = cockpitReading()
cockpit.powerPercentEnabled = false
let wattsRecovery = cockpitReading()
precondition(wattsRecovery.regenScale == percentRecovery.regenScale && wattsRecovery.outputScale == 5000)
print("PASS cockpit drive scale uses the same saved reference for watts and W%")

let renderer = DashboardRenderer()
func pixels(_ image:CGImage) -> Data {
    let width = image.width, height = image.height
    var data = Data(count: width * height * 4)
    data.withUnsafeMutableBytes { buf in
        let ctx = CGContext(data:buf.baseAddress,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,
                            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.draw(image,in:CGRect(x:0,y:0,width:width,height:height))
    }
    return data
}
// The region only contains the relevant power readout. Keep speed, date, trip peak and G fixed.
let regions: [(DashboardTheme,CGRect)] = [
    (.bmwSport,CGRect(x:463,y:130,width:142,height:102)),
    (.sport,CGRect(x:37,y:111,width:166,height:104)),
    (.trackpro,CGRect(x:626,y:284,width:190,height:55)),
    (.daylight,CGRect(x:628,y:322,width:190,height:60)),
    (.hyperdrive,CGRect(x:231,y:327,width:138,height:55)),
    (.firefly,CGRect(x:107,y:326,width:153,height:55)),
    (.blade,CGRect(x:485,y:195,width:117,height:42)),
    (.kinetik,CGRect(x:327,y:315,width:191,height:39)),
    (.virtualCockpit,CGRect(x:48,y:137,width:140,height:52)),
    (.navHUD,CGRect(x:315,y:321,width:222,height:78)),
    (.warpTunnel,CGRect(x:319,y:340,width:211,height:59))
]
for (theme,region) in regions {
    var previous:Data?
    for watts:Double? in [1000,1800,2600,3400,-522,-976,0,nil] {
        snap.vehiclePowerWatts = watts
        snap.cockpitLastWatts = watts ?? 0
        snap.cockpitPowerMix = watts == nil ? 0 : 1
        let phone=renderer.renderPreviewImage(snapshot:snap,theme:theme)!.cgImage!
        var raw:CVPixelBuffer?
        precondition(CVPixelBufferCreate(nil,848,480,kCVPixelFormatType_32BGRA,nil,&raw)==kCVReturnSuccess)
        let buffer=raw!
        precondition(renderer.render(snapshot:snap,theme:theme,into:buffer))
        CVPixelBufferLockBaseAddress(buffer,.readOnly)
        let ctx=CGContext(data:CVPixelBufferGetBaseAddress(buffer),width:848,height:480,bitsPerComponent:8,
                          bytesPerRow:CVPixelBufferGetBytesPerRow(buffer),space:CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo:CGImageAlphaInfo.premultipliedFirst.rawValue|CGBitmapInfo.byteOrder32Little.rawValue)!
        precondition(pixels(phone)==pixels(ctx.makeImage()!))
        CVPixelBufferUnlockBaseAddress(buffer,.readOnly)
        let crop=phone.cropping(to:region)!
        var zone=Data(count:crop.width*crop.height*4)
        zone.withUnsafeMutableBytes { buf in
            let c=CGContext(data:buf.baseAddress,width:crop.width,height:crop.height,bitsPerComponent:8,bytesPerRow:crop.width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
            c.draw(crop,in:CGRect(origin:.zero,size:region.size))
        }
        precondition(previous != zone,"power region did not change in \(theme)")
        previous=zone
    }
    print("PASS \(theme.title) 8 power states, preview and video input")
}

for (theme, region) in regions {
    for watts in [4500.0, -250.0] {
        var frame = snap
        frame.vehiclePowerWatts = watts
        frame.cockpitLastWatts = watts
        frame.cockpitPowerMix = 1
        let wattsImage = DashboardRenderer().renderPreviewImage(snapshot: frame, theme: theme)!.cgImage!
        frame.powerPercentEnabled = true
        let percentRenderer = DashboardRenderer()
        let percentImage = percentRenderer.renderPreviewImage(snapshot: frame, theme: theme)!.cgImage!
        precondition(pixels(wattsImage.cropping(to: region)!) != pixels(percentImage.cropping(to: region)!),
                     "W% display did not change the power region in \(theme)")
        let videoRenderer = DashboardRenderer()
        let buffer = videoRenderer.makePixelBuffer()!
        precondition(videoRenderer.render(snapshot: frame, theme: theme, into: buffer))
        precondition(pixels(percentImage) == pixels(videoRenderer.previewFrame(from: buffer)!.cgImage!),
                     "W% preview and projection did not match in \(theme)")
    }
}
print("PASS W% output and recovery in preview and video for every theme")

// Measure only pixels outside the power ticks. This distinguishes a diffuse halo from a change of tick color.
func outerRed(_ image: CGImage, center: CGPoint, radius: CGFloat) -> (light: Int, area: Int) {
    let data = pixels(image)
    var light = 0
    var area = 0
    for y in (Int(center.y - radius - 23))..<Int(center.y + radius * 0.65) {
        for x in (Int(center.x + 7))..<Int(center.x + radius + 25) {
            let distance = hypot(CGFloat(x) - center.x, CGFloat(y) - center.y)
            guard distance > radius + 9 && distance < radius + 26 else { continue }
            let offset = (y * 848 + x) * 4
            let red = max(0, Int(data[offset]) - Int(data[offset + 1]))
            light += red
            if red > 12 { area += 1 }
        }
    }
    return (light, area)
}

snap.roundDialOutput = nil
snap.heldOutputWatts = 3400
for (theme, center, radius): (DashboardTheme, CGPoint, CGFloat) in [
    (.bmwSport, CGPoint(x: 532, y: 198), 56), (.sport, CGPoint(x: 119, y: 174), 61)
] {
    func halo(_ watts: Double?) -> (light: Int, area: Int) {
        snap.vehiclePowerWatts = watts
        let image = renderer.renderPreviewImage(snapshot: snap, theme: theme)!.cgImage!
        return outerRed(image, center: center, radius: radius)
    }
    let active = [1800.0, 2300, 2600, 2900, 3100, 3400].map { halo($0) }
    let dark = halo(0)
    // The adopted glow changes color as well as radius, so red intensity need not grow monotonically.
    precondition(Set(active.map(\.light)).count >= 4)
    precondition(active.map(\.light).max()! > dark.light)
    precondition(active.map(\.light).max()! > halo(-522).light)
    precondition(active.map(\.light).max()! > halo(nil).light)
    print("PASS \(theme.title) bloom responds to load and is distinct from recovery or unavailable power")
}

// One large step in reported power should still generate intermediate frames; switching to regen clears immediately.
snap.vehiclePowerWatts = 3400
let rising = MotorPowerGauge(snap)
var blended = 0.0
var readings: [Int] = []
for _ in 0..<16 {
    let next = rising.easedDialOutput(from: blended, elapsed: 1.0/15)
    precondition(next >= blended && next <= rising.output)
    blended = next
    snap.roundDialOutput = blended
    let themeSnapshot = NinebotThemeTelemetry(snap, mapAccuracy: nil, theme: .bmwSport)
    let power = computePowerReading(state: PowerFXState(), s: themeSnapshot)
    precondition(abs(power.outputFrac - blended) < 0.001, "rendered arc must follow eased output")
    let image = renderer.renderPreviewImage(snapshot: snap, theme: .bmwSport)!.cgImage!
    readings.append(outerRed(image, center: CGPoint(x:532,y:198), radius:56).light)
}
precondition(Set(readings).count > 5 && readings.last! > readings.first!)
snap.vehiclePowerWatts = 2300
let falling = MotorPowerGauge(snap)
let release = falling.easedDialOutput(from: blended, elapsed: 1.0/15)
precondition(release < blended && release > falling.output)
snap.vehiclePowerWatts = -522
precondition(MotorPowerGauge(snap).easedDialOutput(from: release, elapsed: 1.0/15) == 0)
print("PASS real-time packet step, intermediate glow frames and release")

precondition(adaptivePowerOutputScale(400) == 500)
precondition(adaptivePowerOutputScale(4300) == 4500)
precondition(adaptivePowerOutputScale(20_001) == 21_000)
precondition(adaptivePowerRegenScale(120) == 200)
precondition(adaptivePowerRegenScale(1100) == 1250)
print("PASS reference output and regeneration scales across commuter and performance ranges")
