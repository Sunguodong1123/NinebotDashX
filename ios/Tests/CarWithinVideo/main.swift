import CoreGraphics
import CoreVideo
import Foundation

// One baseline 32x16 I_PCM picture. Each 16x16 macroblock has a constant luma.
let sps = Data([0x67, 0x42, 0xc0, 0x0a, 0xda, 0x2e, 0x40])
let pps = Data([0x68, 0xce, 0x3c, 0x80])
var picture = Data([0x65, 0xb8, 0x4a, 0x0d, 0x00])
for luma: UInt8 in [40, 200] {
    if luma == 200 { picture.append(contentsOf: [0x0d, 0x00]) }
    picture.append(Data(repeating: luma, count: 256))
    picture.append(Data(repeating: 128, count: 128))
}
picture.append(0x80)
let start = Data([0, 0, 0, 1])
let short = Data([0, 0, 1])
let unit = start + sps + short + pps + start + picture
let nals = try H264AnnexB.units(in: unit)
precondition(nals == [sps, pps, picture])
precondition((try? H264AnnexB.units(in: start + short + picture)) == nil)

var avcC = Data([1, 0x42, 0xc0, 10, 0xff, 0xe1, 0, UInt8(sps.count)]) + sps
avcC.append(contentsOf: [1, 0, UInt8(pps.count)])
avcC.append(pps)
let formatMessage = ["decoder": "webcodecs", "codec": "avc1.42c00a", "description": avcC.base64EncodedString()]
let streamFormat = try CarWithinStreamFormat(message: formatMessage)
var count = UInt32(picture.count).bigEndian
let prefix = withUnsafeBytes(of: &count) { Data($0) }
let idrPacket = Data([1]) + Data(repeating: 0, count: 8) + prefix + picture
let streamImage = try streamFormat.accessUnit(idrPacket)
precondition(streamImage == start + sps + start + pps + start + picture)
let streamDelta = try streamFormat.accessUnit(Data(repeating: 0, count: 9) + Data([0,0,0,2,0x41,0x80]))
precondition(streamDelta == start + Data([0x41,0x80]))
let audio = try streamFormat.accessUnit(Data([3,0]))
precondition(audio == nil)
precondition((try? streamFormat.accessUnit(Data([1]))) == nil)
precondition((try? streamFormat.accessUnit(Data(repeating: 0, count: 9) + Data([0,0,1,0,0]))) == nil)
var hevc = formatMessage
hevc["codec"] = "hvc1.1.6"
precondition((try? CarWithinStreamFormat(message: hevc)) == nil)
print("PASS CarWithin format, keyframe parameter sets, delta frames, skipped audio and malformed packet rejection")

let size = CGSize(width: 218, height: 216)
let request = DispatchSemaphore(value: 0)
let probe = CarWithinMapVideo(size: size, requestKeyframe: { request.signal() }, onError: { _ in })
probe.appendH264(short + Data([0x41, 0x80]))
precondition(request.wait(timeout: .now() + 2) == .success)
precondition(probe.displayFrame().image == nil)
probe.stop()
print("PASS mixed Annex B framing, missing-keyframe recovery and empty dashboard before IDR")

// Exercise recovery independently of whether this host can allocate a VT session.
final class InterruptibleDecoder: CarMapFrameDecoding {
    let output: (CVPixelBuffer) -> Void
    let failure: (Error) -> Void
    init(output: @escaping (CVPixelBuffer) -> Void, failure: @escaping (Error) -> Void) {
        self.output = output
        self.failure = failure
    }
    func decode(_ data: Data, presentationTimeMicroseconds: Int64, isKeyframe: Bool) throws {
        if !isKeyframe { failure(CarWithinH264DecoderError.decode(-12911)); return }
        var pixels: CVPixelBuffer?
        precondition(CVPixelBufferCreate(nil, 32, 16, kCVPixelFormatType_32BGRA, nil, &pixels) == kCVReturnSuccess)
        output(pixels!)
    }
    func waitForFrames() {}
    func invalidate() {}
}

func waitForImage(_ source: CarWithinMapVideo) {
    let deadline = ProcessInfo.processInfo.systemUptime + 2
    while ProcessInfo.processInfo.systemUptime < deadline {
        let frame = source.displayFrame()
        if frame.image != nil && !frame.recovering { return }
        Thread.sleep(forTimeInterval: 0.01)
    }
    preconditionFailure("IDR did not restore the image")
}

let requestSent = DispatchSemaphore(value: 0)
let errorLogged = DispatchSemaphore(value: 0)
let created = DispatchSemaphore(value: 0)
var first = true
let interrupted = CarWithinMapVideo(size: size, requestKeyframe: { requestSent.signal() },
    onError: { _ in errorLogged.signal() }, makeDecoder: { _, output, failure in
        created.signal()
        if first { first = false; throw CarWithinH264DecoderError.create(-12911) }
        return InterruptibleDecoder(output: output, failure: failure)
    })
interrupted.appendH264(unit)
precondition(created.wait(timeout: .now() + 2) == .success)
precondition(errorLogged.wait(timeout: .now() + 2) == .success)
precondition(requestSent.wait(timeout: .now() + 2) == .success)
interrupted.appendH264(unit)
precondition(created.wait(timeout: .now() + 0.25) == .timedOut)
precondition(requestSent.wait(timeout: .now() + 2) == .success)
interrupted.appendH264(unit)
waitForImage(interrupted)
precondition(created.wait(timeout: .now() + 1) == .success)
precondition(requestSent.wait(timeout: .now() + 1.15) == .timedOut)
interrupted.appendH264(short + Data([0x41, 0x80]))
precondition(requestSent.wait(timeout: .now() + 1) == .success)
let held = interrupted.displayFrame()
precondition(held.recovering && held.image != nil)
for _ in 1..<8 { precondition(requestSent.wait(timeout: .now() + 1.5) == .success) }
precondition(requestSent.wait(timeout: .now() + 1.15) == .timedOut)
let expired = interrupted.displayFrame()
precondition(expired.recovering && expired.image == nil)
interrupted.appendH264(start + picture)
waitForImage(interrupted)
interrupted.stop()
precondition(interrupted.displayFrame().image == nil)
print("PASS injected -12911, 500ms creation backoff, idle retries, eight-request limit, stale frame expiry and natural IDR recovery")
if CommandLine.arguments.contains("--recovery-only") { exit(0) }

let media = CarWithinMapVideo(size: size, requestKeyframe: {}, onError: {
    FileHandle.standardError.write(Data(("VideoToolbox: " + $0.localizedDescription + "\n").utf8))
})
// Some senders deliver parameter sets in separate callbacks.
media.appendH264(start + sps)
media.appendH264(short + pps)
media.appendH264(start + picture)
let deadline = ProcessInfo.processInfo.systemUptime + 3
while media.displayFrame().image == nil && ProcessInfo.processInfo.systemUptime < deadline {
    Thread.sleep(forTimeInterval: 0.01)
}
guard let decoded = media.displayFrame().image else {
    fputs("No decoded frame from VideoToolbox.\n", stderr)
    exit(1)
}
precondition(decoded.width == 32 && decoded.height == 16)
var pixels = [UInt8](repeating: 0, count: 32 * 16 * 4)
pixels.withUnsafeMutableBytes {
    let context = CGContext(data: $0.baseAddress, width: 32, height: 16, bitsPerComponent: 8, bytesPerRow: 128,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.draw(decoded, in: CGRect(x: 0, y: 0, width: 32, height: 16))
}
precondition(pixels[4 * 8] < 80 && pixels[4 * 24] > 170)
media.stop()
precondition(media.displayFrame().image == nil)
media.appendH264(unit)
Thread.sleep(forTimeInterval: 0.05)
precondition(media.displayFrame().image == nil)
print("PASS decoded real H.264 to left/right calibration pixels and discarded input after stop")
