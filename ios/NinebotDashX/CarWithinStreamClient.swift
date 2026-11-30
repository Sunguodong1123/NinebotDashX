import Foundation
import CoreGraphics

/// CarWithin v1.0.6 VideoOutputServer's WebCodecs format uses one complete AVC sample per message.
struct CarWithinStreamFormat {
    let header: Data

    init(message: [String: Any]) throws {
        guard message["decoder"] as? String == "webcodecs",
              let codec = message["codec"] as? String, codec.lowercased().hasPrefix("avc") else {
            throw StreamIssue("请在 CarWithin 的画面设置中选择 H.264")
        }
        guard let text = message["description"] as? String, text.utf8.count <= 131072,
              let bytes = Data(base64Encoded: text) else { throw StreamIssue("缺少 H.264 视频参数") }
        let config = try CarWithinAVCConfigurationRecord(data: bytes)
        guard config.nalUnitHeaderLength == 4 else { throw StreamIssue("CarWithin 视频长度格式不兼容") }
        var prefix = Data()
        for nal in config.parameterSets {
            prefix.append(contentsOf: [0, 0, 0, 1])
            prefix.append(nal)
        }
        header = prefix
    }

    func accessUnit(_ packet: Data) throws -> Data? {
        guard let kind = packet.first else { throw StreamIssue("CarWithin 视频包为空") }
        if kind == 3 { return nil } // Audio stays with CarWithin.
        guard (kind == 0 || kind == 1), packet.count > 9, packet.count <= 8 * 1024 * 1024 else {
            throw StreamIssue("CarWithin 视频包格式不兼容")
        }
        let picture = try H264AnnexB.convertFromAVCC(Data(packet.dropFirst(9)))
        return kind == 1 ? header + picture : picture
    }
}

private struct StreamIssue: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// Read-only video viewer on this iPhone's loopback interface.
actor CarWithinStreamClient {
    typealias VideoHandler = @MainActor (CarWithinMapVideo?) -> Void
    typealias StatusHandler = @MainActor (String) -> Void
    private let port: UInt16
    private let size: CGSize
    private let videoChanged: VideoHandler
    private let report: StatusHandler
    private let diagnostic: StatusHandler
    private let viewer = UUID()
    private var socket: URLSessionWebSocketTask?
    private var lastVideo = -Double.infinity
    private var currentMedia: CarWithinMapVideo?
    private var lastRequest = -Double.infinity
    private var receivedPicture = false

    init(port: UInt16, size: CGSize, videoChanged: @escaping VideoHandler,
         report: @escaping StatusHandler, diagnostic: @escaping StatusHandler) {
        self.port = port
        self.size = size
        self.videoChanged = videoChanged
        self.report = report
        self.diagnostic = diagnostic
    }

    func run() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        configuration.connectionProxyDictionary = [:]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        var delay = 1
        let url = URL(string: "ws://127.0.0.1:\(port)/stream")!
        while !Task.isCancelled {
            let task = session.webSocketTask(with: url)
            task.maximumMessageSize = 8 * 1024 * 1024
            socket = task
            lastVideo = ProcessInfo.processInfo.systemUptime
            lastRequest = -Double.infinity
            receivedPicture = false
            await report("正在连接本机 CarWithin · \(port)")
            task.resume()
            let watchdog = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    guard !Task.isCancelled, let self else { return }
                    await self.checkConnection(task)
                }
            }
            var failure = ""
            do {
                try await withTaskCancellationHandler(operation: { try await self.receive(task) }, onCancel: {
                    task.cancel(with: .goingAway, reason: nil)
                })
            } catch {
                failure = (error as? StreamIssue)?.errorDescription ?? "请确认原版 CarWithin 已启动，并已开启局域网接收页"
            }
            watchdog.cancel()
            task.cancel(with: .goingAway, reason: nil)
            socket = nil
            currentMedia = nil
            await videoChanged(nil)
            guard !Task.isCancelled else { return }
            if receivedPicture { delay = 1 }
            await report(failure + " · \(delay) 秒后重连")
            try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000)
            delay = min(delay * 2, 8)
        }
    }

    private func checkConnection(_ task: URLSessionWebSocketTask) async {
        guard socket === task else { return }
        let age = ProcessInfo.processInfo.systemUptime - lastVideo
        if age >= 15 { task.cancel(with: .goingAway, reason: nil) }
        else if age >= 3 {
            currentMedia?.markStreamStalled()
            await requestKeyframe(task)
        }
    }

    private func requestKeyframe(_ task: URLSessionWebSocketTask) async {
        guard socket === task, task.state == .running else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastRequest >= 0.9 else { return }
        lastRequest = now
        try? await task.send(.string(#"{"type":"keyframe","reason":"DashX 等待地图画面"}"#))
    }

    private func receive(_ task: URLSessionWebSocketTask) async throws {
        let ready = #"{"type":"ready","decoder":"webcodecs","audioClock":false,"viewer":"\#(viewer.uuidString)"}"#
        try await task.send(.string(ready))
        try await task.send(.string(#"{"type":"display","w":848,"h":480,"sw":848,"sh":480,"dpr":1,"hz":30,"h265":false,"fullscreen":false}"#))
        await report("已连接 CarWithin，等待实时画面")
        var format: CarWithinStreamFormat?
        var media: CarWithinMapVideo?
        defer { media?.stop() }
        while !Task.isCancelled {
            let message = try await task.receive()
            try Task.checkCancellation()
            switch message {
            case .string(let text):
                guard text.utf8.count <= 192 * 1024,
                      let object = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
                    throw StreamIssue("CarWithin 视频格式消息无效")
                }
                guard object["type"] as? String == "format" else { continue }
                format = try CarWithinStreamFormat(message: object)
                media?.stop()
                let next = CarWithinMapVideo(size: size, requestKeyframe: { [weak self, weak task] in
                    guard let self, let task else { return }
                    Task { await self.requestKeyframe(task) }
                }, onError: { [diagnostic] error in
                    let message = "CarWithin 地图解码：" + error.localizedDescription
                    Task { @MainActor in diagnostic(message) }
                })
                media = next
                currentMedia = next
                await videoChanged(next)
            case .data(let bytes):
                guard let format, let media, let au = try format.accessUnit(bytes) else { continue }
                media.appendH264(au)
                lastVideo = ProcessInfo.processInfo.systemUptime
                if !receivedPicture { receivedPicture = true; await report("正在接收 CarPlay 实时视频") }
            @unknown default:
                throw StreamIssue("CarWithin 消息格式不兼容")
            }
        }
    }
}
