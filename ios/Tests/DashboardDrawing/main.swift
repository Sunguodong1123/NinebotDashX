import UIKit
import CoreVideo

func pixels(_ image: CGImage) -> [UInt8] {
    let w = 106, h = 60
    var rgba = [UInt8](repeating: 0, count: w*h*4)
    rgba.withUnsafeMutableBytes { bytes in
        let context = CGContext(data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: w*4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.draw(image, in: CGRect(x: 0,y: 0,width: w,height: h))
    }
    return rgba
}

DispatchQueue.global(qos: .userInitiated).async {
    precondition(!Thread.isMainThread)
    let renderer = DashboardRenderer()
    var snapshot = TelemetrySnapshot()
    snapshot.speedKph = 24.5
    snapshot.vehiclePowerWatts = 538
    snapshot.timestamp = Date(timeIntervalSinceReferenceDate: 10)
    let raw = Data(#"{"schema":1,"revision":1,"themes":{"virtualCockpit":{"slots":{"329,218":{"dx":18,"color":"FF2244"}},"needleGlow":20}}}"#.utf8)
    let style = try! ThemeResources.parse(raw).themes["virtualCockpit"]!
    for theme in DashboardTheme.allCases {
        autoreleasepool {
            let active = theme == .virtualCockpit ? style : ThemeStyle()
            let preview = renderer.renderPreviewImage(snapshot:snapshot,theme:theme,style:active)!.cgImage!
            // CI environments can lack the IOSurface service. Exercise the same
            // BGRA byte layout in a heap-backed buffer in that case.
            var heap: CVPixelBuffer?
            CVPixelBufferCreate(nil,848,480,kCVPixelFormatType_32BGRA,nil,&heap)
            let target = renderer.makePixelBuffer() ?? heap!
            precondition(renderer.render(snapshot:snapshot,theme:theme,into:target,style:active))
            let image = renderer.previewFrame(from: target)!.cgImage!
            let ref = pixels(preview), shared = pixels(image)
            let error = zip(ref,shared).reduce(0.0) { $0 + Double(abs(Int($1.0)-Int($1.1))) } / Double(ref.count)
            precondition(error < 8, "\(theme): frame mismatch \(error)")
            if theme == .virtualCockpit {
                let base = renderer.renderPreviewImage(snapshot:snapshot,theme:theme)!.cgImage!
                precondition(pixels(base) != ref, "Style did not change the rendered dashboard")
            }
            print("\(theme.rawValue): mean pixel difference \(error)")
        }
    }
    print("PASS off-main drawing, shared projection frames and hot style changes")
    exit(0)
}
dispatchMain()

