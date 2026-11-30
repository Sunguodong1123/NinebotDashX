import CoreVideo
import Foundation

func buffer(_ width: Int, _ height: Int, _ format: OSType = kCVPixelFormatType_32BGRA) -> CVPixelBuffer {
    var result: CVPixelBuffer?
    precondition(CVPixelBufferCreate(nil, width, height, format, nil, &result) == kCVReturnSuccess)
    return result!
}

func rgb(_ image: CGImage, x: Int, y: Int) -> UInt32 {
    let pixel = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1))!
    var value: UInt32 = 0
    withUnsafeMutableBytes(of: &value) { data in
        let ctx = CGContext(data: data.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue)!
        ctx.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    }
    return value & 0xffffff
}

let portrait = buffer(240, 480)
CVPixelBufferLockBaseAddress(portrait, [])
for y in 0..<480 {
    let row = CVPixelBufferGetBaseAddress(portrait)!.advanced(by: y * CVPixelBufferGetBytesPerRow(portrait))
    for x in 0..<240 {
        row.storeBytes(of: UInt32(y < 240 ? 0xffff0000 : 0xff00ff00), toByteOffset: x * 4, as: UInt32.self)
    }
}
CVPixelBufferUnlockBaseAddress(portrait, [])
let frames = DashboardMapVideoFrames(size: CGSize(width: 218, height: 216))
precondition(frames.latestImage() == nil)
frames.appendDecodedFrame(portrait)
let upright = frames.latestImage()!
precondition(upright.width == 108 && upright.height == 216)
precondition(rgb(upright, x: 20, y: 20) == 0xff0000 && rgb(upright, x: 20, y: 196) == 0x00ff00)
frames.appendDecodedFrame(portrait, orientation: 6)
let rotated = frames.latestImage()!
precondition(rotated.width == 218 && rotated.height == 109)
precondition(rgb(rotated, x: 20, y: 54) == 0x00ff00 && rgb(rotated, x: 198, y: 54) == 0xff0000)
for format in [kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange] {
    let frame = buffer(848, 480, format)
    CVPixelBufferLockBaseAddress(frame, [])
    let luma = CVPixelBufferGetBaseAddressOfPlane(frame, 0)!
    let stride = CVPixelBufferGetBytesPerRowOfPlane(frame, 0)
    for y in 0..<480 {
        memset(luma.advanced(by: y * stride), y < 240 ? (format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange ? 235 : 255) : 16, 848)
    }
    memset(CVPixelBufferGetBaseAddressOfPlane(frame, 1)!, 128,
           CVPixelBufferGetBytesPerRowOfPlane(frame, 1) * CVPixelBufferGetHeightOfPlane(frame, 1))
    CVPixelBufferUnlockBaseAddress(frame, [])
    frames.appendDecodedFrame(frame)
    let picture = frames.latestImage()!
    precondition(picture.width == 218 && picture.height == 123)
    precondition(rgb(picture, x: 100, y: 10) & 0xff > 240)
    precondition(rgb(picture, x: 100, y: 110) & 0xff < 25)
}
frames.clear()
precondition(frames.latestImage() == nil)
print("PASS portrait rotation, 848×480 NV12 video/full range, dashboard dimensions and frame clearing")
