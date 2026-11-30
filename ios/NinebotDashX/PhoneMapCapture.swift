import Accelerate
import CoreImage
import CoreVideo
import VideoToolbox

/// Converts decoded video pixels into an upright image for the dashboard map slot.
/// Call from a serial video queue. No screen capture or GPS fix is required here.
final class MapVideoFrameFitter {
    private let space = CGColorSpaceCreateDeviceRGB()
    private let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

    private var rgbScratch: CGContext?

    private func frameImage(_ source: CVPixelBuffer) -> CGImage? {
        let type = CVPixelBufferGetPixelFormatType(source)
        let fullRange = type == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        guard fullRange || type == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange else {
            var image: CGImage?
            guard VTCreateCGImageFromCVPixelBuffer(source, options: nil, imageOut: &image) == noErr else { return nil }
            return image
        }
        // Captured NV12 must also be drawable when the GPU is unavailable in the background.
        let w = CVPixelBufferGetWidth(source), h = CVPixelBufferGetHeight(source)
        if rgbScratch?.width != w || rgbScratch?.height != h {
            rgbScratch = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                   bytesPerRow: 0, space: space, bitmapInfo: bitmapInfo)
        }
        guard let rgbScratch, let bytes = rgbScratch.data,
              CVPixelBufferLockBaseAddress(source, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(source, .readOnly) }
        func plane(_ index: Int) -> vImage_Buffer {
            vImage_Buffer(data: CVPixelBufferGetBaseAddressOfPlane(source, index),
                          height: UInt(CVPixelBufferGetHeightOfPlane(source, index)),
                          width: UInt(CVPixelBufferGetWidthOfPlane(source, index)),
                          rowBytes: CVPixelBufferGetBytesPerRowOfPlane(source, index))
        }
        var y = plane(0), uv = plane(1)
        var out = vImage_Buffer(data: bytes, height: UInt(h), width: UInt(w), rowBytes: rgbScratch.bytesPerRow)
        let matrix = CVBufferCopyAttachment(source, kCVImageBufferYCbCrMatrixKey, nil) as? String
        let coefficients = matrix == kCVImageBufferYCbCrMatrix_ITU_R_601_4 as String
            ? kvImage_YpCbCrToARGBMatrix_ITU_R_601_4 : kvImage_YpCbCrToARGBMatrix_ITU_R_709_2
        var range = vImage_YpCbCrPixelRange(Yp_bias: fullRange ? 0 : 16, CbCr_bias: 128,
                                            YpRangeMax: fullRange ? 255 : 235, CbCrRangeMax: fullRange ? 255 : 240,
                                            YpMax: 255, YpMin: 0, CbCrMax: 255, CbCrMin: 0)
        var conversion = vImage_YpCbCrToARGB()
        let flags = vImage_Flags(kvImageNoFlags)
        guard vImageConvert_YpCbCrToARGB_GenerateConversion(coefficients!, &range, &conversion,
                kvImage420Yp8_CbCr8, kvImageARGB8888, flags) == kvImageNoError,
              vImageConvert_420Yp8_CbCr8ToARGB8888(&y, &uv, &out, &conversion, [3, 2, 1, 0], 255, flags) == kvImageNoError else { return nil }
        return rgbScratch.makeImage()
    }

    func mapImage(from source: CVPixelBuffer, orientation: Int32? = nil, fitting size: CGSize) -> CGImage? {
        guard size.width.isFinite, size.height.isFinite, size.width >= 1, size.height >= 1,
              let image = frameImage(source) else { return nil }
        let original = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let transform = if let orientation, orientation != 1 {
            CIImage(color: .black).cropped(to: original).orientationTransform(forExifOrientation: orientation)
        } else {
            CGAffineTransform.identity
        }
        let rotated = original.applying(transform)
        let scale = min(1, size.width / rotated.width, size.height / rotated.height)
        let width = max(1, Int((rotated.width * scale).rounded()))
        let height = max(1, Int((rotated.height * scale).rounded()))
        guard let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                     bytesPerRow: 0, space: space, bitmapInfo: bitmapInfo) else { return nil }
        canvas.scaleBy(x: CGFloat(width) / rotated.width, y: CGFloat(height) / rotated.height)
        canvas.translateBy(x: -rotated.minX, y: -rotated.minY)
        canvas.concatenate(transform)
        canvas.interpolationQuality = .medium
        canvas.draw(image, in: original)
        return canvas.makeImage()
    }
}


/// One handle per decoded CarPlay video stream. The receiver owns the handle and
/// feeds it on its serial decoder queue. The dashboard reads the latest frame.
final class DashboardMapVideoFrames {
    private let fitter = MapVideoFrameFitter()
    private let size: CGSize
    private let lock = NSLock()
    private var latest: CGImage?

    init(size: CGSize) { self.size = size }

    func appendDecodedFrame(_ pixels: CVPixelBuffer, orientation: Int32? = nil) {
        let image = fitter.mapImage(from: pixels, orientation: orientation, fitting: size)
        lock.lock()
        latest = image
        lock.unlock()
    }

    func clear() {
        lock.lock()
        latest = nil
        lock.unlock()
    }

    func latestImage() -> CGImage? {
        lock.lock()
        defer { lock.unlock() }
        return latest
    }
}
