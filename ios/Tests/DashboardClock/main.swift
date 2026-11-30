import CoreVideo
import UIKit

let renderer = DashboardRenderer()
let width = DashboardRenderer.width
let height = DashboardRenderer.height
let clockSlot = CGRect(x: 172, y: 8, width: 82, height: 26)

func clockArea(_ image: UIImage) -> Data {
    let crop = image.cgImage!.cropping(to: clockSlot)!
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
        return (clockArea(preview), clockArea(projection))
    }
    let first = capture(at: 120)
    let second = capture(at: 180)
    precondition(first.preview == second.preview && first.projection == second.projection)
    print("PASS", theme.title, "no wall-clock overlay in preview or projection")
}
