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
    private let referenceThemes = NinebotThemeRenderer()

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

    /// Draw into the supplied video frame and optionally copy the phone preview.
    @discardableResult
    func render(snapshot: TelemetrySnapshot, theme: DashboardTheme, into pixelBuffer: CVPixelBuffer,
                wallpaper: UIImage? = nil, style: ThemeStyle = ThemeStyle(), guidance: GuidanceFrame? = nil,
                showsNavigation: Bool = true, capturePreview: ((UIImage?) -> Void)? = nil,
                captureStatusLuminance: ((Int) -> Void)? = nil, downloaded: DownloadedThemeStore.Installed? = nil) -> Bool {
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
        draw(theme, downloaded: downloaded, on: canvas, snapshot: snapshot, showsNavigation: showsNavigation)
        capturePreview?(image(from: pixelBuffer, base: base))
        captureStatusLuminance?(statusLuminance(base: base, bytesPerRow: bytesPerRow))
        return true
    }

    // Sample the video under the physical instrument's status row, using BGRA pixel order.
    private func statusLuminance(base: UnsafeRawPointer, bytesPerRow: Int) -> Int {
        var sum = 0
        var count = 0
        for y in stride(from: 8, through: 32, by: 8) {
            let row = base.advanced(by: y * bytesPerRow)
            for x in stride(from: 20, through: 252, by: 16) {
                let pixel = row.advanced(by: x * 4)
                let b = Int(pixel.load(fromByteOffset: 0, as: UInt8.self))
                let g = Int(pixel.load(fromByteOffset: 1, as: UInt8.self))
                let r = Int(pixel.load(fromByteOffset: 2, as: UInt8.self))
                sum += (54 * r + 183 * g + 19 * b) >> 8
                count += 1
            }
        }
        return sum / count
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
                            showsNavigation: Bool = true, downloaded: DownloadedThemeStore.Installed? = nil) -> UIImage? {
        let size = CGSize(width: Self.width, height: Self.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        if wallpaper != nil || (theme == .warpTunnel && downloaded == nil) {
            format.preferredRange = .standard
        }
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let canvas = DashCanvas(ctx: ctx.cgContext, size: size, wallpaper: wallpaper)
            canvas.guidance = guidance
            canvas.themeStyle = style
            draw(theme, downloaded: downloaded, on: canvas, snapshot: snapshot, showsNavigation: showsNavigation)
        }
        return image
    }

    private func draw(_ theme: DashboardTheme, downloaded: DownloadedThemeStore.Installed?, on canvas: DashCanvas,
                      snapshot: TelemetrySnapshot, showsNavigation: Bool) {
        defer { canvas.drawNitroWarp(snapshot) }
        let storeDrawing = downloaded?.referenceDrawing
        if let downloaded, storeDrawing == nil {
            downloaded.bundle.draw(on: canvas, snapshot: snapshot, showsNavigation: showsNavigation)
        } else {
            theme.draw(on: canvas, snapshot: snapshot, showsNavigation: showsNavigation,
                       reference: referenceThemes, storeDrawing: storeDrawing)
        }
    }
}
