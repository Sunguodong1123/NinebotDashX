import CoreVideo
import UIKit

let renderer = DashboardRenderer()
let width = DashboardRenderer.width
let height = DashboardRenderer.height
let clockSlot = CGRect(x: 172, y: 8, width: 82, height: 26)

func pixels(_ image: UIImage, in rect: CGRect) -> Data {
    let crop = image.cgImage!.cropping(to: rect)!
    let width = crop.width
    let height = crop.height
    var pixels = Data(count: width * height * 4)
    pixels.withUnsafeMutableBytes { bytes in
        let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    return pixels
}

var snapshot = TelemetrySnapshot()
snapshot.tripDurationSec = 4920
snapshot.speedKph = 25
for theme in DashboardTheme.allCases {
    var buffer: CVPixelBuffer?
    precondition(CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &buffer) == kCVReturnSuccess)
    func capture(at minute: TimeInterval) -> (preview: Data, projection: Data) {
        snapshot.timestamp = Date(timeIntervalSinceReferenceDate: minute)
        let preview = renderer.renderPreviewImage(snapshot: snapshot, theme: theme)!
        precondition(renderer.render(snapshot: snapshot, theme: theme, into: buffer!))
        let projection = renderer.previewFrame(from: buffer!)!
        return (pixels(preview, in: clockSlot), pixels(projection, in: clockSlot))
    }
    let first = capture(at: 120)
    let second = capture(at: 180)
    precondition(first.preview == second.preview && first.projection == second.projection)
    print("PASS", theme.title, "no wall-clock overlay in preview or projection")
}

let frame = renderer.makePixelBuffer()!
let statusArea = CGRect(x: 12, y: 0, width: 262, height: 38)
for theme in DashboardTheme.allCases where theme != .firefly {
    for (color, expected) in [(UIColor.black, DashboardStatusTheme.night), (.white, .day)] {
        let wallpaper = UIGraphicsImageRenderer(size: CGSize(width: 848, height: 480)).image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 848, height: 480))
        }
        let phone = renderer.renderPreviewImage(snapshot: snapshot, theme: theme, wallpaper: wallpaper)!
        var sharedPreview: UIImage?
        var luminance: Int?
        precondition(renderer.render(snapshot: snapshot, theme: theme, into: frame, wallpaper: wallpaper,
                                     capturePreview: { sharedPreview = $0 }, captureStatusLuminance: { luminance = $0 }))
        let projection = renderer.previewFrame(from: frame)!
        precondition(pixels(phone, in: statusArea) == pixels(wallpaper, in: statusArea))
        precondition(pixels(phone, in: statusArea) == pixels(projection, in: statusArea))
        precondition(pixels(sharedPreview!, in: statusArea) == pixels(projection, in: statusArea))
        var sync = DashboardStatusThemeSync()
        sync.observe(luminance: luminance!, at: 0)
        precondition(sync.pending(at: 0) == expected, "\(theme): wrong OEM status colors")
    }
}
print("PASS black and white wallpapers select the original instrument theme for all synchronized dashboards")
