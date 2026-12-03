import CoreMedia
import CoreVideo
import Foundation

// Test doubles keep the hardware encoder and network outside the scheduling regression test.
// NinebotStreamer and its packetizer are compiled directly from the application sources.
enum DashboardRenderer { static let width = 848, height = 480 }
enum H264EncoderError: Error { case frameDropped }
enum SimulatedEncoderFault: LocalizedError {
    case unavailable
    var errorDescription: String? { "Test encoder unavailable (-12915)" }
}
struct H264EncodedFrame {
    let data: Data
    let isKeyframe: Bool
    let presentationTime: CMTime
}
final class H264Encoder {
    static var dropNext = false
    static var requests: [Bool] = []
    enum Fault { case none, submit, callback, silent }
    static var fault = Fault.none
    static var rejectCreation = false
    static var inputs: [Bool] = []
    static var timestamps: [Int64] = []
    static var sendLateOutput: (() -> Void)?
    private let handler: (Result<H264EncodedFrame, Error>) -> Void
    init(width: Int, height: Int, fps: Int, bitrate: Int, useNV12: Bool,
         output: @escaping (Result<H264EncodedFrame, Error>) -> Void) throws {
        handler = output
        try NinebotUDPSocket.lock.withLock {
            Self.inputs.append(useNV12)
            if Self.rejectCreation { throw SimulatedEncoderFault.unavailable }
        }
    }
    func encode(_ pixelBuffer: CVPixelBuffer, presentationTime: CMTime, forceKeyframe: Bool) throws {
        let fault = NinebotUDPSocket.lock.withLock {
            Self.timestamps.append(presentationTime.value)
            defer { Self.fault = .none }
            return Self.fault
        }
        switch fault {
        case .none: break
        case .submit: throw SimulatedEncoderFault.unavailable
        case .callback: handler(.failure(SimulatedEncoderFault.unavailable)); return
        case .silent:
            let handler = self.handler
            NinebotUDPSocket.lock.withLock {
                Self.sendLateOutput = { handler(.failure(SimulatedEncoderFault.unavailable)) }
            }
            return
        }
        let drop = NinebotUDPSocket.lock.withLock {
            Self.requests.append(forceKeyframe)
            defer { Self.dropNext = false }
            return Self.dropNext
        }
        if drop { handler(.failure(H264EncoderError.frameDropped)); return }
        handler(.success(H264EncodedFrame(data: Data([0, 0, 0, 1, 0x65, 0x88]),
                                          isKeyframe: forceKeyframe, presentationTime: presentationTime)))
    }
    func invalidate() {}
}
final class NinebotUDPSocket {
    static let lock = NSLock()
    static var replies = true
    static var byes = 0
    static var heartbeats = 0
    static var firstFrames = 0
    static var sockets = 0
    static var openings: [(UInt16,UInt16)] = []
    static var blocked: UInt16?
    static var noRoute = false
    private var counted = false
    let remotePort: UInt16
    private var inbox: [Data] = []
    init(localIP: String, localPort: UInt16, remoteIP: String, remotePort: UInt16) throws {
        self.remotePort = remotePort
        try Self.lock.withLock {
            Self.openings.append((localPort, remotePort))
            if localPort == Self.blocked { throw NinebotSocketError.portInUse(localPort) }
            if Self.noRoute { throw NinebotSocketError.operation("连接", ENETUNREACH) }
            counted = true
            Self.sockets += 1
        }
    }
    deinit { if counted { Self.lock.withLock { Self.sockets -= 1 } } }
    func send(_ data: Data, retryOnBackpressure: Bool = true) throws {
        if remotePort == 5012 {
            precondition(data.count == 26 && data[0] == 0x90)
            precondition(data.suffix(6) == Data([0, 0, 0, 1, 0x65, 0x88]))
            if data[17] & 1 == 1 { Self.lock.withLock { Self.firstFrames += 1 } }
        } else if data == NinebotH264Packetizer.bye {
            Self.lock.withLock { Self.byes += 1 }
        } else {
            let respond = Self.lock.withLock { Self.heartbeats += 1; return Self.replies }
            if respond { var reply = data; reply[7] = 1; inbox.append(reply) }
        }
    }
    func receive() throws -> Data? { inbox.isEmpty ? nil : inbox.removeFirst() }
    func close() {}
}
func waitFor(_ test: () -> Bool, timeout: TimeInterval = 3, line: UInt = #line) {
    let end = ProcessInfo.processInfo.systemUptime + timeout
    while !test() {
        precondition(ProcessInfo.processInfo.systemUptime < end, "stream queue failed to make progress at check on line \(line)")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
    }
}
setbuf(stdout, nil)
let streamer = NinebotStreamer()
var pb: CVPixelBuffer?
precondition(CVPixelBufferCreate(nil,16,16,kCVPixelFormatType_32BGRA,nil,&pb) == kCVReturnSuccess)
let pixels = pb!
var confirmedSessions: [UUID] = []
streamer.onConfirmedHeartbeat = { id, _ in confirmedSessions.append(id) }
for pass in 1...2 {
    let id = UUID()
    streamer.start(sessionID: id)
    waitFor { streamer.state == .streaming && confirmedSessions.last == id }
    streamer.submitFrame(pixels, timestampMs: Int64(pass * 1000))
    waitFor { NinebotUDPSocket.lock.withLock { NinebotUDPSocket.firstFrames == pass } }
    if pass == 1 {
        // A slow render followed by a fast render delivers two correctly paced frames close together.
        streamer.submitFrame(pixels, timestampMs: 1067)
        waitFor { NinebotUDPSocket.lock.withLock { H264Encoder.timestamps.suffix(2) == [1000, 1067] } }
    }
    streamer.stop()
    waitFor { streamer.state == .idle && NinebotUDPSocket.lock.withLock { NinebotUDPSocket.byes == pass && NinebotUDPSocket.sockets == 0 } }
}
NinebotUDPSocket.lock.withLock { NinebotUDPSocket.replies = false }
let silentID = UUID()
streamer.start(sessionID: silentID)
waitFor { streamer.state == .waitingReply && NinebotUDPSocket.lock.withLock { NinebotUDPSocket.heartbeats >= 4 } }
streamer.stop()
waitFor { streamer.state == .idle && NinebotUDPSocket.lock.withLock { NinebotUDPSocket.sockets == 0 } }
precondition(!confirmedSessions.contains(silentID))
streamer.onConfirmedHeartbeat = nil
print("PASS: first heartbeat, matched reply, 5012 keyframe, BYE, restart, and STOP with a silent peer")


// Deterministic standby probes use the real packetizer and matched responses.
let probe = DashboardWakeProbe()
let ip = "192.168.1.1"
var now: TimeInterval = 100
func advanceProbe(_ ticks: Int) -> Int {
    var events = 0
    for _ in 0..<ticks {
        now += 0.25
        if probe.detectsReturn(ip: ip, now: now) { events += 1 }
    }
    return events
}
func replies(_ enabled: Bool) {
    NinebotUDPSocket.lock.withLock { NinebotUDPSocket.replies = enabled }
}
replies(true)
probe.begin(knownOffline: false)
precondition(advanceProbe(64) == 0, "an exit on a live dashboard must not restart it")
replies(false)
precondition(advanceProbe(4) == 0)
replies(true)
precondition(advanceProbe(32) == 0, "brief drop must not rearm navigation")
replies(false)
precondition(advanceProbe(52) == 0)
replies(true)
precondition(advanceProbe(36) == 1, "cold dashboard must restore once")
precondition(advanceProbe(28) == 0)
probe.reset()
precondition(advanceProbe(40) == 0)
precondition(NinebotUDPSocket.lock.withLock { NinebotUDPSocket.sockets == 0 })
probe.begin(knownOffline: true)
precondition(advanceProbe(2) == 0, "one heartbeat is insufficient")
precondition(advanceProbe(20) == 1)
probe.reset()

var ble = ProjectionWakeGate()
ble.arm()
ble.authenticatedReconnect()
precondition(!ble.returned)
ble.disconnected()
precondition(!ble.returned)
ble.authenticatedReconnect()
precondition(ble.returned, "a verified fast reboot must not be missed")

var display = StandbyDisplayProbe()
display.begin(at: 0)
for time in stride(from: 2.0, through: 10, by: 2) {
    precondition(display.shouldSend(at: time, writable: true))
    precondition(!display.received(at: time + 0.1), "a continuously live display must stay parked")
}
precondition(display.shouldSend(at: 12, writable: true))
precondition(display.shouldSend(at: 45, writable: true)) // suspended between polls
precondition(!display.received(at: 45.1))
precondition(!display.shouldSend(at: 47, writable: false))
precondition(display.shouldSend(at: 49, writable: true))
display.sendFailed()
precondition(!display.received(at: 49.2))
for time in [51.0, 53, 55, 57, 59] { precondition(display.shouldSend(at: time, writable: true)) }
precondition(!display.received(at: 59.1) && !display.received(at: 59.2))
precondition(display.shouldSend(at: 61, writable: true))
precondition(display.received(at: 61.1))
precondition(!display.shouldSend(at: 64, writable: true))
print("PASS standby display: BLE retains its link, Wi-Fi silent, display cycles, delayed/duplicate reads and one resume")

replies(true)
streamer.start()
waitFor { streamer.state == .streaming }
replies(false)
waitFor({ streamer.state == .waitingReply }, timeout: 7)
let previousByes = NinebotUDPSocket.lock.withLock { NinebotUDPSocket.byes }
streamer.stop(notifyDashboard: false)
waitFor { streamer.state == .idle }
precondition(NinebotUDPSocket.lock.withLock { NinebotUDPSocket.byes == previousByes })
probe.begin(knownOffline: true)
precondition(advanceProbe(60) == 0)
replies(true)
precondition(advanceProbe(30) == 1)
probe.reset()
streamer.start()
waitFor { streamer.state == .streaming }
streamer.submitFrame(pixels, timestampMs: 20000)
waitFor { NinebotUDPSocket.lock.withLock { NinebotUDPSocket.firstFrames == 3 } }
streamer.stop()
waitFor { streamer.state == .idle }
precondition(NinebotUDPSocket.lock.withLock { NinebotUDPSocket.byes == previousByes + 1 })
print("PASS: live dashboard exit, short dropout, power return, single resume, first keyframe, cancellation and released sockets")


func isRetrying(_ streamer: NinebotStreamer) -> Bool {
    if case .retrying = streamer.state { return true }
    return false
}

// A failed video bind must release an already-open control socket. It can recover
// after the other app exits, and a manual STOP must cancel delayed retries.
for port: UInt16 in [5012,5013] {
    NinebotUDPSocket.lock.withLock { NinebotUDPSocket.blocked = port }
    streamer.start()
    waitFor { isRetrying(streamer) && NinebotUDPSocket.lock.withLock { NinebotUDPSocket.sockets == 0 } }
    guard case .retrying(let message) = streamer.state else { fatalError("missing port status") }
    precondition(message.contains(String(port)))
    NinebotUDPSocket.lock.withLock { NinebotUDPSocket.blocked = nil }
    waitFor { streamer.state == .streaming }
    streamer.stop()
    waitFor { streamer.state == .idle }
}

NinebotUDPSocket.lock.withLock { NinebotUDPSocket.noRoute = true }
streamer.start()
waitFor { isRetrying(streamer) }
NinebotUDPSocket.lock.withLock { NinebotUDPSocket.noRoute = false }
waitFor { streamer.state == .streaming }
streamer.stop()
waitFor { streamer.state == .idle }
NinebotUDPSocket.lock.withLock { NinebotUDPSocket.blocked = 5013 }
streamer.start()
waitFor { isRetrying(streamer) }
streamer.stop()
waitFor { streamer.state == .idle }
let countAfterStop = NinebotUDPSocket.lock.withLock { NinebotUDPSocket.openings.count }
NinebotUDPSocket.lock.withLock { NinebotUDPSocket.blocked = nil }
RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.4))
precondition(NinebotUDPSocket.lock.withLock { NinebotUDPSocket.openings.count == countAfterStop })

// An occupied local probe port measures nothing about a vehicle's power state.
probe.begin(knownOffline: false)
NinebotUDPSocket.lock.withLock { NinebotUDPSocket.blocked = 5013 }
precondition(advanceProbe(60) == 0)
NinebotUDPSocket.lock.withLock { NinebotUDPSocket.blocked = nil }
precondition(advanceProbe(32) == 0)
probe.reset()

replies(false)
NinebotUDPSocket.lock.withLock { H264Encoder.dropNext = true; H264Encoder.requests = [] }
streamer.start()
waitFor { streamer.state == .waitingReply }
for i in 1...3 {
    streamer.submitFrame(pixels, timestampMs: Int64(i * 100))
    waitFor { NinebotUDPSocket.lock.withLock { H264Encoder.requests.count == i } }
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.12))
}
precondition(NinebotUDPSocket.lock.withLock { H264Encoder.requests == [true,true,false] })
replies(true)
waitFor { streamer.state == .streaming }
streamer.submitFrame(pixels,timestampMs:500)
waitFor { NinebotUDPSocket.lock.withLock { H264Encoder.requests.count == 4 } }
precondition(NinebotUDPSocket.lock.withLock { H264Encoder.requests.last == true })
streamer.stop()
waitFor { streamer.state == .idle }

// A functioning Wi-Fi route can appear after the original sockets were opened.
replies(false)
let beforeCold = NinebotUDPSocket.lock.withLock { NinebotUDPSocket.openings.count }
streamer.start()
waitFor { streamer.state == .waitingReply }
waitFor({ isRetrying(streamer) },timeout:12)
replies(true)
waitFor { streamer.state == .streaming }
precondition(NinebotUDPSocket.lock.withLock {
    let ports = NinebotUDPSocket.openings.dropFirst(beforeCold)
    return ports.count == 4 && ports.allSatisfy { $0.0 == $0.1 }
})
streamer.stop()
waitFor { streamer.state == .idle }
print("PASS: fixed 5012/5013, occupied ports, retry cancellation, Wi-Fi route, probe conflict, dropped first keyframe and late heartbeat")

for occupied: UInt16 in [5012,5013] {
    NinebotUDPSocket.lock.withLock { NinebotUDPSocket.blocked = occupied }
    replies(false)
    streamer.start()
    waitFor { isRetrying(streamer) }
    if occupied == 5012 {
        waitFor({ streamer.state == .waitingReply }, timeout: 13)
        precondition(NinebotUDPSocket.lock.withLock { NinebotUDPSocket.openings.last?.0 == 0 })
        let attempts = NinebotUDPSocket.lock.withLock { H264Encoder.requests.count }
        streamer.submitFrame(pixels, timestampMs: 900)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
        precondition(NinebotUDPSocket.lock.withLock { H264Encoder.requests.count == attempts })
        replies(true)
        waitFor { streamer.state == .streaming }
        streamer.submitFrame(pixels, timestampMs: 1400)
        waitFor { NinebotUDPSocket.lock.withLock { H264Encoder.requests.count == attempts + 1 } }
    } else {
        waitFor({
            if case .failed(let message) = streamer.state { return message.contains("5013") }
            return false
        }, timeout: 13)
        precondition(NinebotUDPSocket.lock.withLock { NinebotUDPSocket.sockets == 0 })
    }
    streamer.stop()
    waitFor { streamer.state == .idle }
    NinebotUDPSocket.lock.withLock { NinebotUDPSocket.blocked = nil }
}
print("PASS: sustained video-port conflict uses compatibility source only after heartbeat; persistent control conflict exits cleanly")


// Exercise the phone's lifecycle sequence with controlled VideoToolbox failures:
// show a frame, enter background, lose encoding, and resume on the same sockets.
let lock = NinebotUDPSocket.lock
var recoveryLog: [String] = []
streamer.onLog = { message in lock.withLock { recoveryLog.append(message) } }
replies(true)
streamer.start()
waitFor { streamer.state == .streaming }
let initialPorts = lock.withLock { NinebotUDPSocket.openings.count }
let initialInputs = lock.withLock { H264Encoder.inputs.count }
let initialFrames = lock.withLock { NinebotUDPSocket.firstFrames }
let boundary = Int64(UInt32.max)
streamer.submitFrame(pixels, timestampMs: boundary - 100)
waitFor { lock.withLock { NinebotUDPSocket.firstFrames == initialFrames + 1 } }
streamer.setBackgrounded(true)
func deliver(_ time: Int64, fault: H264Encoder.Fault = .none) {
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.09))
    lock.withLock { H264Encoder.fault = fault }
    streamer.submitFrame(pixels, timestampMs: time)
}
deliver(boundary + 100, fault: .submit)
waitFor { lock.withLock { recoveryLog.contains { $0.contains("切换到 CPU") } } }
deliver(boundary + 200)
waitFor { lock.withLock { NinebotUDPSocket.firstFrames == initialFrames + 2 } }
precondition(lock.withLock {
    H264Encoder.inputs.count == initialInputs + 1 && H264Encoder.inputs.last == true &&
    H264Encoder.timestamps.suffix(3) == [boundary - 100, boundary + 100, boundary + 200]
})

deliver(boundary + 300, fault: .silent)
waitFor { lock.withLock { H264Encoder.sendLateOutput != nil } }
RunLoop.main.run(until: Date(timeIntervalSinceNow: 2.1))
deliver(boundary + 2600)
waitFor { lock.withLock { NinebotUDPSocket.firstFrames == initialFrames + 3 } }
let late = lock.withLock { H264Encoder.sendLateOutput }
late?()
RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.12))
precondition(lock.withLock { H264Encoder.inputs.count == initialInputs + 2 })

lock.withLock { H264Encoder.rejectCreation = true }
deliver(boundary + 3000, fault: .callback)
waitFor({ lock.withLock { recoveryLog.contains { $0.contains("15 秒后再次") } } }, timeout: 9)
precondition(streamer.state == .streaming)
let heartbeatsWhileLocked = lock.withLock { NinebotUDPSocket.heartbeats }
waitFor { lock.withLock { NinebotUDPSocket.heartbeats > heartbeatsWhileLocked } }
lock.withLock { H264Encoder.rejectCreation = false }
streamer.setBackgrounded(false)
deliver(boundary + 12000)
waitFor { lock.withLock { NinebotUDPSocket.firstFrames == initialFrames + 4 } }
precondition(lock.withLock {
    H264Encoder.inputs.last == false && NinebotUDPSocket.openings.count == initialPorts
})
print("PASS: screen-lock submit failure, NV12 retry, missing and late callbacks, prolonged background outage, immediate foreground recovery, intact UDP sockets and 64-bit timestamps")

deliver(boundary + 12500, fault: .submit)
waitFor { lock.withLock { recoveryLog.last?.contains("1/3") == true } }
streamer.stop()
waitFor { streamer.state == .idle }
let afterStop = lock.withLock { H264Encoder.inputs.count }
RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.3))
precondition(lock.withLock { H264Encoder.inputs.count == afterStop })
lock.withLock { H264Encoder.rejectCreation = true }
streamer.start()
waitFor({
    if case .failed(let message) = streamer.state { return message.contains("-12915") }
    return false
}, timeout: 9)
precondition(lock.withLock { NinebotUDPSocket.sockets == 0 })
print("PASS: STOP cancels encoder retry; persistent foreground failure reports its code and releases ports")

var rebootConfig = NinebotStreamer.Config()
rebootConfig.resumingAfterPower = true
let lastKeyframes = NinebotUDPSocket.lock.withLock {
    H264Encoder.rejectCreation = false
    NinebotUDPSocket.noRoute = true
    return NinebotUDPSocket.firstFrames
}
streamer.setBackgrounded(true)
streamer.start(config: rebootConfig)
waitFor({
    if case .retrying(let message) = streamer.state { return message.contains("12 秒") }
    return false
}, timeout: 16)
NinebotUDPSocket.lock.withLock { NinebotUDPSocket.noRoute = false; NinebotUDPSocket.replies = true }
waitFor({ streamer.state == .streaming }, timeout: 16)
streamer.submitFrame(pixels, timestampMs: 1000)
waitFor { NinebotUDPSocket.lock.withLock { NinebotUDPSocket.firstFrames > lastKeyframes } }
precondition(NinebotUDPSocket.lock.withLock { H264Encoder.inputs.last == true })
streamer.stop()
waitFor { streamer.state == .idle }
print("PASS restored ride survives route loss beyond initial retries and resumes with heartbeat and keyframe")
