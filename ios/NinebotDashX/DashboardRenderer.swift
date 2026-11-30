import CoreGraphics
import Foundation
import UIKit

/// Renders 848x480 dashboard frames into CVPixelBuffers for the H.264 encoder,
/// and exposes the latest rendered UIImage for the in-app preview.
// Render targets and contexts belong to each call. The shared Core Video pool is thread-safe.
final class DashboardRenderer: @unchecked Sendable {
    static let width = 848
    static let height = 480

    private let pixelBufferPool: CVPixelBufferPool?
    private let colorSpace = CGColorSpaceCreateDeviceRGB()

    // The five-inch instrument overlays its own status icons and time after decoding video.
    private static let statusShade: CGGradient = {
        let tint = rgb(0x343a42)
        return CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: [tint.cgColor, tint.cgColor, tint.withAlphaComponent(0).cgColor] as CFArray,
                          locations: [0, 0.66, 1])!
    }()

    private static let iconLight: CGGradient = {
        let tint = rgb(0x94aab6)
        let colors = [0.69, 0.54, 0.20, 0.0].map { tint.withAlphaComponent($0).cgColor }
        return CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray,
                          locations: [0, 0.48, 0.78, 1])!
    }()

    init() {
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Self.width,
            kCVPixelBufferHeightKey as String: Self.height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ]
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(nil, nil, attrs as CFDictionary, &pool)
        pixelBufferPool = pool
    }

    func makePixelBuffer() -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        guard let pool = pixelBufferPool else { return nil }
        let status = CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        return status == kCVReturnSuccess ? buffer : nil
    }

    /// Draw into the supplied video frame. Capture the phone preview before shading the cluster status area.
    @discardableResult
    func render(snapshot: TelemetrySnapshot, theme: DashboardTheme, into pixelBuffer: CVPixelBuffer,
                wallpaper: UIImage? = nil, style: ThemeStyle = ThemeStyle(), guidance: GuidanceFrame? = nil,
                showsNavigation: Bool = true,
                enhanceClusterIcons: Bool = false, capturePreview: ((UIImage?) -> Void)? = nil) -> Bool {
        guard CVPixelBufferLockBaseAddress(pixelBuffer, []) == kCVReturnSuccess else { return false }
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return false }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        guard let ctx = CGContext(data: base, width: Self.width, height: Self.height,
                                  bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                                  space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return false }
        // flip: CG origin is bottom-left in this memory layout; flip so y grows downward
        ctx.translateBy(x: 0, y: CGFloat(Self.height))
        ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = .identity
        UIGraphicsPushContext(ctx)
        defer { UIGraphicsPopContext() }
        let canvas = DashCanvas(ctx: ctx, size: CGSize(width: Self.width, height: Self.height), wallpaper: wallpaper)
        canvas.guidance = guidance
        canvas.themeStyle = style
        theme.draw(on: canvas, snapshot: snapshot, showsNavigation: showsNavigation)
        capturePreview?(image(from: pixelBuffer, base: base))
        if enhanceClusterIcons {
            lightIconArea(ctx, centerX: 96, radiusX: 80)
            lightIconArea(ctx, centerX: 357, radiusX: 105)
        } else {
            ctx.saveGState()
            ctx.setBlendMode(.darken)
            ctx.addPath(CGPath(roundedRect: CGRect(x: -9, y: -9, width: 285, height: 57),
                               cornerWidth: 9, cornerHeight: 9, transform: nil))
            ctx.clip()
            ctx.drawLinearGradient(Self.statusShade, start: .zero, end: CGPoint(x: 0, y: 48), options: [])
            ctx.restoreGState()
        }
        return true
    }

    private func lightIconArea(_ ctx: CGContext, centerX: CGFloat, radiusX: CGFloat) {
        ctx.saveGState()
        ctx.setBlendMode(.lighten)
        ctx.translateBy(x: centerX, y: 12)
        ctx.scaleBy(x: radiusX, y: 24)
        ctx.drawRadialGradient(Self.iconLight, startCenter: .zero, startRadius: 0,
                               endCenter: .zero, endRadius: 1, options: [])
        ctx.restoreGState()
    }

    func previewFrame(from buffer: CVPixelBuffer) -> UIImage? {
        guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        return image(from: buffer, base: base)
    }

    /// Give the image its own bytes so the video buffer can be changed or recycled.
    private func image(from buffer: CVPixelBuffer, base: UnsafeMutableRawPointer) -> UIImage? {
        let row = CVPixelBufferGetBytesPerRow(buffer), h = CVPixelBufferGetHeight(buffer)
        guard let provider = CGDataProvider(data: Data(bytes: base, count: row * h) as CFData),
              let image = CGImage(width: CVPixelBufferGetWidth(buffer), height: h, bitsPerComponent: 8,
                bitsPerPixel: 32, bytesPerRow: row, space: colorSpace,
                bitmapInfo: [.byteOrder32Little, CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)],
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return UIImage(cgImage: image)
    }

    /// Preview image for the phone UI (rendered independently at lower cadence).
    func renderPreviewImage(snapshot: TelemetrySnapshot, theme: DashboardTheme, wallpaper: UIImage? = nil,
                            style: ThemeStyle = ThemeStyle(), guidance: GuidanceFrame? = nil,
                            showsNavigation: Bool = true) -> UIImage? {
        let size = CGSize(width: Self.width, height: Self.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let canvas = DashCanvas(ctx: ctx.cgContext, size: size, wallpaper: wallpaper)
            canvas.guidance = guidance
            canvas.themeStyle = style
            theme.draw(on: canvas, snapshot: snapshot, showsNavigation: showsNavigation)
        }
        return image
    }
}
