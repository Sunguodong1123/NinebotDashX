import CoreMedia
import CoreVideo
import Foundation

/// Owns the UDP 5012/5013 streaming pipeline toward the 5-inch dashboard:
/// heartbeat on 5013, H.264 packets on 5012, loss/RTT supervision.
final class NinebotStreamer {
    static let heartbeatTimeout: TimeInterval = 4

    enum State: Equatable {
        case idle
        case retrying(String)
        case waitingReply
        case streaming
        case failed(String)
    }

    struct Config {
        var dashboardIP = "192.168.1.1"
        var resumingAfterPower = false
        var fps: Int = 15
        var bitrateKbps: Int = 1600
    }

    struct StreamStats {
        var framesSent: UInt64 = 0
        var packetsSent: UInt64 = 0
        var bytesSent: UInt64 = 0
        var dashboardLossReports: UInt64 = 0
        var rttMs: Double = 0
        var lastHeartbeatReplyAt: Date?
        var fpsActual: Double = 0
    }

    private let stateLock = NSLock()
    private var currentState: State = .idle
    var state: State { stateLock.withLock { currentState } }
    private(set) var stats = StreamStats()
    private var config = Config()
    private var sessionID = UUID()
    private var openFailures = 0
    private var initialRebinds = 0
    private var temporaryVideoPort = false
    private var openedAt: TimeInterval = 0
    private var retryTask: DispatchWorkItem?
    var onStateChange: ((UUID, State) -> Void)?
    var onLog: ((String) -> Void)?
    var onDashboardFeedback: ((String) -> Void)?
    var onConfirmedHeartbeat: (@MainActor (UUID, TimeInterval) -> Void)?

    private var videoSocket: NinebotUDPSocket?
    private var controlSocket: NinebotUDPSocket?
    private var encoder: H264Encoder?
    private var encoderGeneration: UInt64 = 0
    private var encoderRetry: DispatchWorkItem?
    private var encoderRetries = 0
    private var consecutiveDrops = 0
    private var backgrounded = false
    private var useNV12 = false
    private let packetizer = NinebotH264Packetizer()
    private let queue = DispatchQueue(label: "ninebot.streamer", qos: .userInitiated)
    private var heartbeatTimer: DispatchSourceTimer?
    private var lastHeartbeatTick: TimeInterval?
    private var resumeGraceUntil: TimeInterval = 0
    private var lastReplyUptime: TimeInterval?
    private var heartbeatCounter: UInt32 = 0
    private var heartbeatSentAt: [UInt32: TimeInterval] = [:]
    private var running = false
    private var lastFrameAt: TimeInterval = 0
    private var frameCountWindow: [TimeInterval] = []
    private var firstHeartbeatLogged = false
    private var firstReplyLogged = false
    private var waitingKeyframe = true
    private var controlPoll: DispatchSourceTimer?
    /// Latest accepted encoded frame; dropped silently when the encoder is busy.
    private struct InputFrame {
        let buffer: CVPixelBuffer
        let timestamp: Int64
        let forceKeyframe: Bool
    }
    private let inputLock = NSLock()
    private var acceptingFrames = false
    private var newestInput: InputFrame?
    private var drainScheduled = false
    private var pendingBuffer: CVPixelBuffer?
    private var pendingTimestampMs: Int64 = 0
    private var pendingKeyframe = false
    private var submittedAt: TimeInterval?

    // MARK: lifecycle

    func start(config: Config = Config(), sessionID: UUID = UUID()) {
        queue.async { [weak self] in self?._start(config: config, sessionID: sessionID) }
    }

    private func _start(config: Config, sessionID: UUID) {
        guard !running else { return }
        running = true
        self.config = config
        self.sessionID = sessionID
        openFailures = 0
        initialRebinds = 0
        useNV12 = backgrounded && config.resumingAfterPower
        if useNV12 { onLog?("锁屏中恢复投屏，从首帧使用 NV12 输入") }
        encoderRetries = 0
        stats = StreamStats()
        openTransport()
    }

    private func openTransport() {
        firstHeartbeatLogged = false
        firstReplyLogged = false
        waitingKeyframe = true
        openedAt = ProcessInfo.processInfo.systemUptime
        lastHeartbeatTick = nil
        resumeGraceUntil = 0
        lastReplyUptime = nil
        heartbeatSentAt.removeAll(keepingCapacity: true)
        frameCountWindow.removeAll(keepingCapacity: true)
        lastFrameAt = 0
        do {
            let control = try NinebotUDPSocket(localIP: "0.0.0.0", localPort: NinebotH264Packetizer.controlPort,
                                               remoteIP: config.dashboardIP, remotePort: NinebotH264Packetizer.controlPort)
            let videoPort = NinebotH264Packetizer.videoPort
            let video: NinebotUDPSocket
            temporaryVideoPort = false
            do {
                video = try NinebotUDPSocket(localIP: "0.0.0.0", localPort: videoPort,
                                             remoteIP: config.dashboardIP, remotePort: videoPort)
            } catch NinebotSocketError.portInUse(let port) where port == videoPort && openFailures >= 3 {
                video = try NinebotUDPSocket(localIP: "0.0.0.0", localPort: 0,
                                             remoteIP: config.dashboardIP, remotePort: videoPort)
                temporaryVideoPort = true
                onLog?("手机 5012 仍被占用，临时使用系统分配的视频源端口。等待仪表 5013 心跳后再发画面。")
            }

            controlSocket = control
            videoSocket = video
            inputLock.withLock { acceptingFrames = true }
            openFailures = 0

            setState(.waitingReply)
            startHeartbeat()
            startControlPolling(control)
            openEncoder()
            onLog?("九号 5 寸推流已启动：目标 \(config.dashboardIP) UDP 5012/5013")
        } catch {
            let message = error.localizedDescription
            if (error as? NinebotSocketError)?.canRetryOpening == true, openFailures < 3 {
                let delay = [1, 3, 6][openFailures]
                openFailures += 1
                retry(after: delay, message: "\(message) \(delay) 秒后重试（\(openFailures)/3）。")
            } else if config.resumingAfterPower, (error as? NinebotSocketError)?.isRouteUnavailable == true {
                retry(after: 12, message: "车辆已重新上线，等待仪表 Wi-Fi 路由就绪，12 秒后再试。")
            } else {
                running = false
                setState(.failed(message))
                onLog?("投屏启动失败：\(message)")
            }
        }
    }

    private func retry(after seconds: Int, message: String) {
        closeTransport(notifyDashboard: false)
        setState(.retrying(message))
        onLog?(message)
        let id = sessionID
        let task = DispatchWorkItem { [weak self] in
            guard let self, self.running, self.sessionID == id else { return }
            self.retryTask = nil
            self.openTransport()
        }
        retryTask = task
        queue.asyncAfter(deadline: .now() + .seconds(seconds), execute: task)
    }

    func stop(notifyDashboard: Bool = true) {
        queue.async { [weak self] in self?._stop(notifyDashboard: notifyDashboard) }
    }

    private func _stop(notifyDashboard: Bool) {
        guard running else { setState(.idle); return }
        running = false
        retryTask?.cancel()
        retryTask = nil
        closeTransport(notifyDashboard: notifyDashboard)
        setState(.idle)
        onLog?("已停止九号仪表推流")
    }

    private func closeTransport(notifyDashboard: Bool) {
        inputLock.withLock {
            acceptingFrames = false
            newestInput = nil
        }
        controlPoll?.cancel()
        controlPoll = nil
        heartbeatTimer?.cancel(); heartbeatTimer = nil
        if notifyDashboard, let control = controlSocket {
            do {
                try control.send(NinebotH264Packetizer.bye)
                onLog?("已发送停止信号，本次累计发送 \(stats.framesSent) 帧")
            } catch { onLog?("仪表停止信号发送失败：\(error.localizedDescription)") }
        }
        discardEncoder()
        videoSocket?.close(); videoSocket = nil
        controlSocket?.close(); controlSocket = nil
        pendingBuffer = nil
        pendingKeyframe = false
    }

    // MARK: frame input — safe to call from any thread

    func submitFrame(_ pixelBuffer: CVPixelBuffer, timestampMs: Int64, forceKeyframe: Bool = false) {
        let schedule = inputLock.withLock {
            guard acceptingFrames else { return false }
            newestInput = InputFrame(buffer: pixelBuffer, timestamp: timestampMs,
                                     forceKeyframe: forceKeyframe || newestInput?.forceKeyframe == true)
            guard !drainScheduled else { return false }
            drainScheduled = true
            return true
        }
        if schedule { queue.async { [weak self] in self?.takeNewestFrame() } }
    }

    private func takeNewestFrame() {
        let frame = inputLock.withLock {
            defer { newestInput = nil; drainScheduled = false }
            return newestInput
        }
        guard let frame, videoSocket != nil, !temporaryVideoPort || state == .streaming else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastFrameAt >= 0.92 / Double(config.fps) else { return }
        lastFrameAt = now
        pendingBuffer = frame.buffer
        pendingTimestampMs = frame.timestamp
        pendingKeyframe = pendingKeyframe || frame.forceKeyframe
        if let submittedAt, now - submittedAt >= 2 {
            recoverEncoder("H.264 已有新画面等待，上一帧超过 2 秒没有回调")
        } else {
            pumpEncode()
        }
    }

    func setBackgrounded(_ value: Bool) {
        queue.async { [weak self] in
            guard let self, self.backgrounded != value else { return }
            self.backgrounded = value
            guard self.running, self.videoSocket != nil else { return }
            self.onLog?(value ? "投屏进入后台" : "投屏回到前台")
            if !value {
                self.waitingKeyframe = true
                if self.encoderRetry != nil {
                    self.discardEncoder()
                    self.useNV12 = false
                    self.encoderRetries = 0
                    self.openEncoder()
                }
            }
        }
    }

    private func discardEncoder() {
        encoderGeneration &+= 1
        encoderRetry?.cancel()
        encoderRetry = nil
        encoder?.invalidate()
        encoder = nil
        submittedAt = nil
        consecutiveDrops = 0
        waitingKeyframe = true
    }

    private func openEncoder() {
        guard running, videoSocket != nil else { return }
        let generation = encoderGeneration
        do {
            encoder = try H264Encoder(width: DashboardRenderer.width, height: DashboardRenderer.height,
                                      fps: config.fps, bitrate: config.bitrateKbps * 1000, useNV12: useNV12) { [weak self] result in
                self?.queue.async { [weak self] in
                    guard let self, self.running, self.encoderGeneration == generation else { return }
                    self.handleEncoded(result)
                }
            }
            pumpEncode()
        } catch {
            recoverEncoder(error.localizedDescription)
        }
    }

    private func recoverEncoder(_ message: String) {
        discardEncoder()
        let keepTryingInBackground = backgrounded && (stats.framesSent > 0 || config.resumingAfterPower)
        if keepTryingInBackground && !useNV12 {
            useNV12 = true
            onLog?("后台画面已中断，切换到 CPU 转换的 NV12 视频输入")
        }
        guard encoderRetries < 3 || keepTryingInBackground else {
            running = false
            closeTransport(notifyDashboard: true)
            let reason = "H.264 编码器重试 3 次后仍失败：" + message
            onLog?(reason)
            setState(.failed(reason))
            return
        }
        let delay = encoderRetries < 3 ? 1 << encoderRetries : 15
        encoderRetries = min(encoderRetries + 1, 4)
        if encoderRetries == 4 {
            onLog?("\(message)；后台保留心跳，15 秒后再次尝试编码")
        } else {
            onLog?("\(message)；\(delay) 秒后重建 H.264 编码器（\(encoderRetries)/3）")
        }
        let generation = encoderGeneration
        let task = DispatchWorkItem { [weak self] in
            guard let self, self.running, self.encoderGeneration == generation else { return }
            self.encoderRetry = nil
            self.openEncoder()
        }
        encoderRetry = task
        queue.asyncAfter(deadline: .now() + .seconds(delay), execute: task)
    }

    private func pumpEncode() {
        guard submittedAt == nil, let buffer = pendingBuffer, let encoder else { return }
        pendingBuffer = nil
        let forceKeyframe = pendingKeyframe || waitingKeyframe
        pendingKeyframe = false
        submittedAt = ProcessInfo.processInfo.systemUptime
        let time = CMTime(value: pendingTimestampMs, timescale: 1000)
        do {
            try encoder.encode(buffer, presentationTime: time, forceKeyframe: forceKeyframe)
        } catch {
            recoverEncoder(error.localizedDescription)
        }
    }

    private func handleEncoded(_ result: Result<H264EncodedFrame, Error>) {
        submittedAt = nil
        switch result {
        case .success(let frame):
            consecutiveDrops = 0
            if !waitingKeyframe || frame.isKeyframe { send(encoded: frame) }
        case .failure(H264EncoderError.frameDropped):
            consecutiveDrops += 1
            if consecutiveDrops >= max(config.fps * 2, 10) {
                recoverEncoder("H.264 连续丢弃 \(consecutiveDrops) 帧")
                return
            }
        case .failure(let error):
            recoverEncoder(error.localizedDescription)
            return
        }
        pumpEncode()
    }

    private func send(encoded: H264EncodedFrame) {
        guard let video = videoSocket else { return }
        do {
            let timestampMs = UInt32(truncatingIfNeeded: CMTimeConvertScale(encoded.presentationTime,
                                                                          timescale: 1000, method: .default).value)
            let packets = packetizer.packets(for: encoded.data, timestampMilliseconds: timestampMs,
                                             isKeyframe: encoded.isKeyframe, repeatKeyframe: false)
            for packet in packets { try video.send(packet) }
            guard !packets.isEmpty else { return }
            if encoded.isKeyframe {
                waitingKeyframe = false
                if encoderRetries > 0 {
                    encoderRetries = 0
                    onLog?("H.264 编码已恢复，已重新发送完整关键帧")
                }
            }
            stats.framesSent &+= 1
            if stats.framesSent == 1 { onLog?("首帧 H.264 已发送至仪表视频端口 5012（\(packets.count) 个 UDP 包）") }
            stats.packetsSent &+= UInt64(packets.count)
            stats.bytesSent &+= UInt64(encoded.data.count)
            let now = ProcessInfo.processInfo.systemUptime
            frameCountWindow.append(now)
            frameCountWindow = frameCountWindow.filter { now - $0 < 3 }
            stats.fpsActual = Double(frameCountWindow.count) / 3.0
        } catch {
            onLog?("视频发送失败：\(error.localizedDescription)，等待下一关键帧自动恢复")
            waitingKeyframe = true
        }
    }

    // MARK: heartbeat / control

    private func startHeartbeat() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.2, repeating: 1.0)
        timer.setEventHandler { [weak self] in self?.sendHeartbeat() }
        timer.resume()
        heartbeatTimer = timer
    }

    private func sendHeartbeat() {
        guard let control = controlSocket else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if let previous = lastHeartbeatTick, now - previous > 4 {
            heartbeatSentAt.removeAll(keepingCapacity: true)
            resumeGraceUntil = now + 4
        }
        lastHeartbeatTick = now
        heartbeatCounter &+= 1
        do {
            try control.send(NinebotH264Packetizer.heartbeat(counter: heartbeatCounter))
            heartbeatSentAt[heartbeatCounter] = ProcessInfo.processInfo.systemUptime
            heartbeatSentAt = heartbeatSentAt.filter { heartbeatCounter &- $0.key < 32 }
            if !firstHeartbeatLogged {
                firstHeartbeatLogged = true
                onLog?("已发送首个 UDP 5013 心跳包")
            }
        } catch {
            onLog?("心跳发送异常：\(error.localizedDescription)")
        }
        guard now >= resumeGraceUntil else { return }
        if lastReplyUptime == nil, initialRebinds < 2,
           ProcessInfo.processInfo.systemUptime - openedAt >= (initialRebinds == 0 ? 8 : 16) {
            initialRebinds += 1
            retry(after: 1, message: "首次心跳尚无回应，正在重新连接仪表 Wi-Fi 路由（\(initialRebinds)/2）。")
            return
        }
        if config.resumingAfterPower, lastReplyUptime == nil, initialRebinds >= 2, now - openedAt >= 20 {
            retry(after: 1, message: "重投仍在等待仪表首个心跳，重新选择 Wi-Fi 路由。")
            return
        }
        if state == .streaming, let last = lastReplyUptime, now - last > Self.heartbeatTimeout {
            onLog?("超过 4 秒未收到仪表心跳回应，等待重连…")
            setState(.waitingReply)
        }
    }

    private func startControlPolling(_ control: NinebotUDPSocket) {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(40), leeway: .milliseconds(8))
        timer.setEventHandler { [weak self, weak control] in
            guard let self, let control, self.controlSocket === control else { return }
            // recv is nonblocking. Limit each turn so a busy dashboard cannot starve video or STOP.
            for _ in 0..<32 {
                guard let data = try? control.receive() else { break }
                self.handleControl(data)
            }
        }
        controlPoll = timer
        timer.resume()
    }

    private func handleControl(_ data: Data) {
        if let counter = NinebotH264Packetizer.heartbeatReplyCounter(data) {
            let now = ProcessInfo.processInfo.systemUptime
            guard let sent = heartbeatSentAt.removeValue(forKey: counter), now - sent <= 3 else { return }
            lastReplyUptime = now
            stats.lastHeartbeatReplyAt = Date()
            stats.rttMs = (ProcessInfo.processInfo.systemUptime - sent) * 1000
            if state == .waitingReply {
                waitingKeyframe = true
                if !firstReplyLogged {
                    firstReplyLogged = true
                    onLog?("收到九号仪表心跳回应 (counter=\(counter))")
                }
                setState(.streaming)
            }
            if let notify = onConfirmedHeartbeat {
                let id = sessionID
                DispatchQueue.main.async { notify(id, now) }
            }
            return
        }
        let bytes = [UInt8](data)
        guard bytes.count >= 8 else { return }
        // dashboard feedback: best-effort, mirrors the original app's log strings
        switch bytes[1] {
        case 0xd1:
            stats.dashboardLossReports &+= 1
            onLog?("收到仪表 5013 丢包报告 (value=\(bytes[4]))")
        case 0xd2 where bytes.count >= 12:
            let kbps = Int(readLE32(bytes, at: 8))
            if kbps > 0 {
                onDashboardFeedback?("仪表请求码率 \(kbps)")
                onLog?("收到仪表 5013 请求码率：\(kbps) kbps")
            }
        case 0xd3 where bytes.count >= 12:
            let fps = Int(readLE32(bytes, at: 8))
            if fps > 0 {
                onDashboardFeedback?("仪表请求帧率 \(fps)")
                onLog?("收到仪表 5013 请求帧率：\(fps)")
            }
        default:
            onLog?("收到未知 5013 报文 (\(bytes.prefix(4).map { String(format: "%02x", $0) }.joined(separator: " ")))")
        }
    }

    private func readLE32(_ bytes: [UInt8], at index: Int) -> UInt32 {
        UInt32(bytes[index]) | UInt32(bytes[index + 1]) << 8 | UInt32(bytes[index + 2]) << 16 | UInt32(bytes[index + 3]) << 24
    }

    private func setState(_ next: State) {
        guard state != next else { return }
        stateLock.withLock { currentState = next }
        let handler = onStateChange
        let id = sessionID
        DispatchQueue.main.async { handler?(id, next) }
    }
}
