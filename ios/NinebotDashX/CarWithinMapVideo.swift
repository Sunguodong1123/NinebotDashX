import Foundation
import CoreGraphics
import CoreVideo
import VideoToolbox

protocol CarMapFrameDecoding: AnyObject {
    func decode(_ data: Data, presentationTimeMicroseconds: Int64, isKeyframe: Bool) throws
    func waitForFrames()
    func invalidate()
}
extension CarWithinH264Decoder: CarMapFrameDecoding {}

/// One handle for one established session. Input is a complete Annex B access unit.
final class CarWithinMapVideo {
    typealias MakeDecoder = (Data, @escaping (CVPixelBuffer) -> Void, @escaping (Error) -> Void) throws -> CarMapFrameDecoding
    private let frames: DashboardMapVideoFrames
    private let makeDecoder: MakeDecoder?
    private let requestKeyframe: () -> Void
    private let onError: (Error) -> Void
    private let worker = DispatchQueue(label: "dash.carplay.map.decode", qos: .userInitiated)
    private let lock = NSLock()
    // Admission, VT callback results, and state visible to the dashboard.
    private var pending = 0
    private var gapScheduled = false
    private var closed = false
    private var recoveringSince: TimeInterval?
    private var decoded: CVPixelBuffer?
    private var decodeError: Error?

    // Only the serial worker owns the decoder and retry timer.
    private var decoder: CarMapFrameDecoding?
    private var preferHardware: Bool
    private var sps: Data?
    private var pps: Data?
    private var retry: DispatchSourceTimer?
    private var attempts = 0
    private var lastFailure = -Double.infinity
    private var lastLog = -Double.infinity

    init(size: CGSize, preferHardware: Bool = false, requestKeyframe: @escaping () -> Void,
         onError: @escaping (Error) -> Void, makeDecoder: MakeDecoder? = nil) {
        frames = DashboardMapVideoFrames(size: size)
        self.preferHardware = preferHardware
        self.makeDecoder = makeDecoder
        self.requestKeyframe = requestKeyframe
        self.onError = onError
    }

    func displayFrame() -> (image: CGImage?, recovering: Bool) {
        lock.withLock {
            guard !closed else { return (nil, false) }
            if let since = recoveringSince, ProcessInfo.processInfo.systemUptime - since >= 2 {
                return (nil, true)
            }
            return (frames.latestImage(), recoveringSince != nil)
        }
    }

    func appendH264(_ data: Data) {
        lock.lock()
        defer { lock.unlock() }
        guard !closed else { return }
        guard pending < 6, data.count <= 8 * 1024 * 1024 else {
            // Schedule the discontinuity even if no subsequent packet arrives.
            if !gapScheduled {
                gapScheduled = true
                worker.async { [self] in
                    lock.withLock { gapScheduled = false }
                    invalidateDecoder()
                    requireKeyframe()
                }
            }
            return
        }
        pending += 1
        worker.async { [self] in
            defer { lock.withLock { pending -= 1 } }
            guard !isClosed else { return }
            do { try consume(data) }
            catch {
                invalidateDecoder()
                if preferHardware, let failure = error as? CarWithinH264DecoderError {
                    switch failure {
                    case .create, .decode(kVTInvalidSessionErr), .decode(kVTVideoDecoderNotAvailableNowErr),
                         .decode(kVTVideoDecoderMalfunctionErr):
                        preferHardware = false
                    default:
                        break
                    }
                }
                let now = ProcessInfo.processInfo.systemUptime
                lastFailure = now
                guard !isClosed else { return }
                if now - lastLog >= 4 { lastLog = now; onError(error) }
                requireKeyframe()
            }
        }
    }

    func markStreamStalled() {
        worker.async { [weak self] in
            guard let self, self.lock.withLock({ !self.closed && self.recoveringSince == nil }) else { return }
            self.invalidateDecoder()
            self.requireKeyframe()
        }
    }

    func stop() {
        lock.withLock { closed = true; recoveringSince = nil }
        frames.clear()
        worker.async { [self] in
            cancelRetries()
            invalidateDecoder()
            frames.clear()
        }
    }

    private var isClosed: Bool { lock.withLock { closed } }

    private func invalidateDecoder() {
        decoder?.invalidate()
        decoder = nil
        lock.withLock { decoded = nil; decodeError = nil }
    }

    private func requireKeyframe() {
        let start = lock.withLock {
            guard !closed, recoveringSince == nil else { return false }
            recoveringSince = ProcessInfo.processInfo.systemUptime
            return true
        }
        guard start else { return }
        attempts = 0
        let timer = DispatchSource.makeTimerSource(queue: worker)
        timer.setEventHandler { [weak self] in self?.sendRequest() }
        timer.schedule(deadline: .now() + 1, repeating: .seconds(1))
        retry = timer
        timer.resume()
        sendRequest()
    }

    private func sendRequest() {
        guard !isClosed, attempts < 8 else { return }
        attempts += 1
        requestKeyframe()
        if attempts == 8 { cancelRetries() }
    }

    private func cancelRetries() {
        retry?.cancel()
        retry = nil
    }

    private func consume(_ data: Data) throws {
        let units = try H264AnnexB.units(in: data)
        var sample = Data()
        var idr = false
        var hasSlice = false
        for nal in units {
            let type = nal[nal.startIndex] & 0x1f
            if type == 7 || type == 8 {
                guard nal.count >= (type == 7 ? 4 : 2), nal.count <= Int(UInt16.max) else {
                    throw CarWithinH264DecoderError.invalidConfiguration
                }
                if (type == 7 ? sps : pps) != nal {
                    if decoder != nil { invalidateDecoder(); requireKeyframe() }
                    if type == 7 { sps = nal } else { pps = nal }
                }
                continue
            }
            if type == 1 || type == 5 { hasSlice = true }
            if type == 5 { idr = true }
            var length = UInt32(nal.count).bigEndian
            withUnsafeBytes(of: &length) { sample.append(contentsOf: $0) }
            sample.append(nal)
        }
        guard hasSlice else { return }
        if decoder == nil {
            guard idr, let sps, let pps, ProcessInfo.processInfo.systemUptime - lastFailure >= 0.5 else {
                requireKeyframe()
                return
            }
            var configuration = Data([1, sps[1], sps[2], sps[3], 0xff, 0xe1])
            func addParameter(_ data: Data) {
                var size = UInt16(data.count).bigEndian
                withUnsafeBytes(of: &size) { configuration.append(contentsOf: $0) }
                configuration.append(data)
            }
            addParameter(sps)
            configuration.append(1)
            addParameter(pps)
            let output: (CVPixelBuffer) -> Void = { [weak self] pixels in
                guard let self else { return }
                self.lock.withLock { self.decoded = pixels }
            }
            let failure: (Error) -> Void = { [weak self] error in
                guard let self else { return }
                self.lock.withLock { self.decodeError = error }
            }
            if let makeDecoder {
                decoder = try makeDecoder(configuration, output, failure)
            } else {
                decoder = try CarWithinH264Decoder(configuration: configuration, output: output, failure: failure,
                                                  preferHardware: preferHardware)
            }
        }
        guard let decoder else { return }
        let time = Int64(DispatchTime.now().uptimeNanoseconds / 1000)
        try decoder.decode(sample, presentationTimeMicroseconds: time, isKeyframe: idr)
        decoder.waitForFrames()
        let (pixels, error) = lock.withLock {
            defer { decoded = nil; decodeError = nil }
            return (decoded, decodeError)
        }
        if let error { throw error }
        guard !isClosed, let pixels else { return }
        frames.appendDecodedFrame(pixels)
        lock.withLock { recoveringSince = nil }
        cancelRetries()
    }
}
