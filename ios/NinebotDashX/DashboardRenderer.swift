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

    /// Draw one frame; returns the same pixel buffer it drew into.
    @discardableResult
    func render(snapshot: TelemetrySnapshot, theme: DashboardTheme, into pixelBuffer: CVPixelBuffer, wallpaper: UIImage? = nil, style: ThemeStyle = ThemeStyle(), guidance: GuidanceFrame? = nil, enhanceClusterIcons: Bool = false) -> Bool {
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
        theme.draw(on: canvas, snapshot: snapshot, enhanceClusterIcons: enhanceClusterIcons)
        return true
    }

    /// The encoder can recycle its buffer as soon as encoding completes. Give the
    /// phone preview its own immutable bytes without running the theme draw twice.
    func previewFrame(from buffer: CVPixelBuffer) -> UIImage? {
        guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let row = CVPixelBufferGetBytesPerRow(buffer), h = CVPixelBufferGetHeight(buffer)
        guard let base = CVPixelBufferGetBaseAddress(buffer),
              let provider = CGDataProvider(data: Data(bytes: base, count: row * h) as CFData),
              let image = CGImage(width: CVPixelBufferGetWidth(buffer), height: h, bitsPerComponent: 8,
                bitsPerPixel: 32, bytesPerRow: row, space: colorSpace,
                bitmapInfo: [.byteOrder32Little, CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)],
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return UIImage(cgImage: image)
    }

    /// Preview image for the phone UI (rendered independently at lower cadence).
    func renderPreviewImage(snapshot: TelemetrySnapshot, theme: DashboardTheme, wallpaper: UIImage? = nil, style: ThemeStyle = ThemeStyle(), guidance: GuidanceFrame? = nil) -> UIImage? {
        let size = CGSize(width: Self.width, height: Self.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let canvas = DashCanvas(ctx: ctx.cgContext, size: size, wallpaper: wallpaper)
            canvas.guidance = guidance
        canvas.themeStyle = style
            theme.draw(on: canvas, snapshot: snapshot)
        }
        return image
    }
}
