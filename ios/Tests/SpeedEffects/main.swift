import Foundation
import CoreVideo
import UIKit

// Exercise the same display peak, speed and user scale that the controller passes on every frame.
var tracker = SpeedEffectsTracker()
func sample(_ speed: Double,_ peak: Double,_ t: Double, scale: Int = 80, enabled: Bool = true) -> SpeedEffectsFrame {
    tracker.sample(speed:speed, peak:peak, scale:scale, uptime:t, enabled:enabled)
}
precondition(!sample(50,50,0).isAnimating)
precondition(sample(60,60,0.2).recordProgress == 0)
precondition(sample(60,60,0.5).intensity == 0)
let advancing = sample(65,65,0.8)
precondition(abs((advancing.recordProgress ?? 0)-0.5)<0.001 && advancing.intensity>0)
precondition(sample(45,65,2).recordProgress == nil)
precondition(sample(65.01,65.01,3).recordProgress == nil, "unchanged displayed tenth")
precondition(sample(65.1,65.1,4).recordProgress == 0)
precondition(!sample(20,20,4.1).isAnimating, "clearing the trip clears the effect")
precondition(!sample(121,121,5,scale:100,enabled:false).isAnimating)
precondition(sample(121,121,6,scale:100).recordProgress == nil, "enabling must not replay an old record")
precondition(sample(20,121,7,scale:25).intensity > 0)
precondition(sample(20,121,8,scale:120).intensity == 0)
precondition(sample(110,121,9).intensity == 1)
precondition(!sample(.nan,121,10).isAnimating)

let renderer = DashboardRenderer()
var snap = TelemetrySnapshot()
snap.speedKph = 76
snap.maxSpeedKph = 76
snap.vehiclePowerWatts = -1000
snap.timestamp = Date(timeIntervalSinceReferenceDate: 33)
snap.cockpitPowerMix = 1
snap.cockpitLastWatts = -1000
snap.hasGPSFix = true
let size = CGSize(width:848,height:480)
func pixels(_ cg: CGImage) -> Data {
    var data = Data(count:848*480*4)
    data.withUnsafeMutableBytes { buffer in
        let ctx = CGContext(data:buffer.baseAddress,width:848,height:480,bitsPerComponent:8,bytesPerRow:848*4,
                            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.draw(cg,in:CGRect(origin:.zero,size:size))
    }
    return data
}
func draw(_ theme:DashboardTheme,_ fx:SpeedEffectsFrame,_ background:UIImage?) -> Data {
    snap.speedEffects = fx
    let image = renderer.renderPreviewImage(snapshot:snap,theme:theme,wallpaper:background)!
    var buffer: CVPixelBuffer?
    precondition(CVPixelBufferCreate(nil,848,480,kCVPixelFormatType_32BGRA,nil,&buffer)==kCVReturnSuccess)
    precondition(renderer.render(snapshot:snap,theme:theme,into:buffer!,wallpaper:background))
    CVPixelBufferLockBaseAddress(buffer!, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer!, .readOnly) }
    let ctx = CGContext(data:CVPixelBufferGetBaseAddress(buffer!),width:848,height:480,bitsPerComponent:8,
                        bytesPerRow:CVPixelBufferGetBytesPerRow(buffer!),space:CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo:CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    let phone = pixels(image.cgImage!)
    precondition(phone == pixels(ctx.makeImage()!), "\(theme) preview and video input diverged")
    return phone
}
func differences(_ a: Data, _ b: Data) -> Int {
    a.withUnsafeBytes { (pa:UnsafeRawBufferPointer) in
        b.withUnsafeBytes { (pb:UnsafeRawBufferPointer) in
            let left=pa.bindMemory(to:UInt32.self),right=pb.bindMemory(to:UInt32.self)
            var count=0
            for i in left.indices where left[i] != right[i] { count += 1 }
            return count
        }
    }
}
let format = UIGraphicsImageRendererFormat()
format.scale = 1
let wallpaper = UIGraphicsImageRenderer(size:size,format:format).image { ctx in
    UIColor.darkGray.setFill();ctx.fill(CGRect(origin:.zero,size:size))
}
for theme in DashboardTheme.allCases {
    for bg:UIImage? in [nil,wallpaper] {
        // Freeze all fields (including the date used by the character and star effects).
        let plain = draw(theme,SpeedEffectsFrame(),bg)
        let early = draw(theme,sample(76,121,16.32),bg)
        let later = draw(theme,sample(76,121,17.04),bg)
        precondition(differences(plain,early)>20 && differences(early,later)>20,"no moving redline in \(theme)")
        let recordA=draw(theme,SpeedEffectsFrame(recordProgress:0.20),bg)
        let recordB=draw(theme,SpeedEffectsFrame(recordProgress:0.70),bg)
        precondition(differences(recordA,recordB)>15,"no moving record cue in \(theme)")
        precondition(draw(theme,sample(60,121,19),bg)==plain,"a held record must leave the display once the highlight finishes")
    }
    print("PASS \(theme.title) moving redline and new peak, preview/video parity, default/custom background")
}
