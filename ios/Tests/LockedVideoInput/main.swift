import CoreMedia
import CoreVideo
import Foundation

let width = 848, height = 480
func pixels(_ format: OSType) -> CVPixelBuffer {
    var result: CVPixelBuffer?
    let attributes = [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary
    let code = CVPixelBufferCreate(nil, width, height, format, attributes, &result)
    if code != kCVReturnSuccess {
        print("IOSurface allocation returned", code, "using CPU-addressable memory for conversion test")
        precondition(CVPixelBufferCreate(nil, width, height, format, nil, &result) == kCVReturnSuccess)
    }
    return result!
}

let bgra = pixels(kCVPixelFormatType_32BGRA)
let nv12 = pixels(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
precondition(CVPixelBufferLockBaseAddress(bgra, []) == kCVReturnSuccess)
let bytes = CVPixelBufferGetBaseAddress(bgra)!.assumingMemoryBound(to: UInt8.self)
let bars: [(UInt8, UInt8, UInt8)] = [(0, 0, 0), (255, 255, 255), (0, 0, 255), (255, 0, 0)]
for row in 0..<height {
    for col in 0..<width {
        let (b, g, r) = bars[col / (width / 4)]
        let i = row * CVPixelBufferGetBytesPerRow(bgra) + col * 4
        bytes[i] = b
        bytes[i + 1] = g
        bytes[i + 2] = r
        bytes[i + 3] = 255
    }
}
CVPixelBufferUnlockBaseAddress(bgra, [])

try DashboardNV12Conversion().convert(bgra, into: nv12)
precondition(CVPixelBufferLockBaseAddress(nv12, .readOnly) == kCVReturnSuccess)
let expected = [(16,128,128), (235,128,128), (81,90,240), (41,240,110)]
let y = CVPixelBufferGetBaseAddressOfPlane(nv12, 0)!.assumingMemoryBound(to: UInt8.self)
let uv = CVPixelBufferGetBaseAddressOfPlane(nv12, 1)!.assumingMemoryBound(to: UInt8.self)
for row in [0, height / 2, height - 1] {
    for (n, (yp, cb, cr)) in expected.enumerated() {
        let col = n * width / 4 + 2
        let c = (row / 2) * CVPixelBufferGetBytesPerRowOfPlane(nv12, 1) + col
        precondition(abs(Int(y[row * CVPixelBufferGetBytesPerRowOfPlane(nv12, 0) + col]) - yp) <= 1)
        precondition(abs(Int(uv[c]) - cb) <= 1 && abs(Int(uv[c + 1]) - cr) <= 1)
    }
}
CVPixelBufferUnlockBaseAddress(nv12, .readOnly)
print("PASS: real 848x480 BGRA → NV12 black, white, red and blue bars, luma/chroma ranges and per-plane strides")

if CommandLine.arguments.contains("--encode") {
    let received = DispatchSemaphore(value: 0)
    // Feed the same pixels through both production configurations and require a
    // decodable recovery keyframe from each. Requires an available VT encoder.
    var failures = 0
    for fallback in [false, true] {
        do {
            let encoder = try H264Encoder(width: width, height: height, fps: 15, bitrate: 1_600_000, useNV12: fallback) { result in
                guard case .success(let frame) = result else { fatalError("VideoToolbox callback: " + String(describing: result)) }
                precondition(frame.isKeyframe && [5,7,8].allSatisfy { H264AnnexB.containsNAL(type: $0, in: frame.data) })
                received.signal()
            }
            try encoder.encode(bgra, presentationTime: CMTime(value: 1, timescale: 15), forceKeyframe: true)
            encoder.complete()
            precondition(received.wait(timeout: .now() + 3) == .success)
            print("PASS: VideoToolbox keyframe, NV12 =", fallback)
        } catch {
            print("VideoToolbox NV12 =", fallback, error.localizedDescription)
            failures += 1
        }
    }
    if failures > 0 { exit(1) }
}
