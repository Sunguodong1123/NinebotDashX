import Foundation
import UIKit
import CoreVideo

// Compile with the production renderer for Mac Catalyst, so both output paths use UIKit.
var clock = DashboardClock()
var parts = DateComponents()
parts.year = 2026
parts.month = 11
parts.day = 28
parts.hour = 23
parts.minute = 59
parts.second = 0
let start = Calendar.current.date(from: parts)!
func systemTime(_ date: Date) -> String {
    DateFormatter.localizedString(from: date, dateStyle: .none, timeStyle: .short)
}
let beforeMidnight = clock.label(at: start)
precondition(beforeMidnight == systemTime(start))
precondition(clock.label(at: start.addingTimeInterval(59)) == beforeMidnight)
let midnight = clock.label(at: start.addingTimeInterval(60))
precondition(midnight != beforeMidnight && midnight == systemTime(start.addingTimeInterval(60)))
precondition(clock.label(at: start) == beforeMidnight, "clock corrections can run backward")
let oldZone = NSTimeZone.default
let instant = start.addingTimeInterval(20)
NSTimeZone.default = TimeZone(secondsFromGMT: 0)!
clock.invalidate()
let utc = clock.label(at: instant)
NSTimeZone.default = TimeZone(secondsFromGMT: 8 * 3600)!
clock.invalidate()
precondition(clock.label(at: instant) == systemTime(instant) && clock.label(at: instant) != utc)
NSTimeZone.default = oldZone
clock.invalidate()
print("System time before/after midnight:", beforeMidnight, midnight)

let renderer = DashboardRenderer()
let width = DashboardRenderer.width, height = DashboardRenderer.height
let size = CGSize(width: width, height: height)
let colorSpace = CGColorSpaceCreateDeviceRGB()
let format = UIGraphicsImageRendererFormat()
format.scale = 1
let wallpaper = UIGraphicsImageRenderer(size: size, format: format).image { context in
    UIColor(white: 0.95, alpha: 1).setFill()
    context.fill(CGRect(origin: .zero, size: size))
}
func rgba(_ image: CGImage) -> [UInt8] {
    var data = [UInt8](repeating: 0, count: width * height * 4)
    data.withUnsafeMutableBytes {
        let ctx = CGContext(data: $0.baseAddress, width: width, height: height,
                            bitsPerComponent: 8, bytesPerRow: width * 4, space: colorSpace,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.draw(image, in: CGRect(origin: .zero, size: size))
    }
    return data
}
var snap = TelemetrySnapshot()
snap.timestamp = start
snap.tripDurationSec = 4920
snap.speedKph = 25
snap.batteryPercent = 89
snap.vehicleRangeKm = 83
snap.vehiclePowerWatts = 1200
snap.hasGPSFix = true
for theme in DashboardTheme.allCases {
    for background: UIImage? in [nil, wallpaper] {
        func draw(_ text: String?) -> [UInt8] {
            snap.clockText = text
            let preview = renderer.renderPreviewImage(snapshot: snap, theme: theme, wallpaper: background)!
            let expected = rgba(preview.cgImage!)
            var raw: CVPixelBuffer?
            precondition(CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &raw) == kCVReturnSuccess)
            let buffer = raw!
            precondition(renderer.render(snapshot: snap, theme: theme, into: buffer, wallpaper: background))
            CVPixelBufferLockBaseAddress(buffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
            let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
                                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                space: colorSpace,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            precondition(expected == rgba(ctx.makeImage()!), "preview and video must display the same clock")
            return expected
        }
        let hidden = draw(nil)
        let first = draw("19:58")
        let next = draw("19:59")
        let localized = draw("下午11:59")
        precondition(hidden != first && first != next && localized != next)
        for y in 0..<height {
            for x in 0..<width where !(172..<254).contains(x) || !(8..<34).contains(y) {
                let i = (y * width + x) * 4
                precondition(hidden[i...i+2] == localized[i...i+2], "clock appears outside its top-row slot")
            }
        }
    }
    print("PASS", theme.title, "preview and video, clock on/off, minute change, plain and custom wallpapers")
}
