import CoreMedia
import CoreVideo
import Darwin
import Foundation

// Real Darwin sockets; the network regression is independent of hardware encoding.
enum DashboardRenderer { static let width = 848, height = 480 }
enum H264EncoderError: Error { case frameDropped }
struct H264EncodedFrame { let data: Data; let isKeyframe: Bool; let presentationTime: CMTime }
final class H264Encoder {
    init(width: Int, height: Int, fps: Int, bitrate: Int, useNV12: Bool,
         output: @escaping (Result<H264EncodedFrame, Error>) -> Void) throws {}
    func encode(_ buffer: CVPixelBuffer, presentationTime: CMTime, forceKeyframe: Bool) throws {}
    func invalidate() {}
}

func waitFor(_ condition: () -> Bool, seconds: TimeInterval = 3) {
    let limit = ProcessInfo.processInfo.systemUptime + seconds
    while !condition() {
        precondition(ProcessInfo.processInfo.systemUptime < limit, "UDP test timed out")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
    }
}

let loopback = "127.0.0.1"
let peer = Darwin.socket(AF_INET, SOCK_DGRAM, 0)
precondition(peer >= 0)
defer { Darwin.close(peer) }
var address = sockaddr_in()
address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
address.sin_family = sa_family_t(AF_INET)
precondition(inet_pton(AF_INET, loopback, &address.sin_addr) == 1)
var length = socklen_t(MemoryLayout<sockaddr_in>.size)
precondition(withUnsafeMutablePointer(to: &address) {
    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.bind(peer, $0, length) == 0 && Darwin.getsockname(peer, $0, &length) == 0
    }
})
let peerPort = UInt16(bigEndian: address.sin_port)
precondition(peerPort != 5012 && peerPort != 5013)

for port: UInt16 in [5012, 5013] {
    let channel = try NinebotUDPSocket(localIP: loopback, localPort: port, remoteIP: loopback, remotePort: peerPort)
    try channel.send(Data([0x55]))
    var source = sockaddr_in()
    var byte: UInt8 = 0
    waitFor {
        withUnsafeMutablePointer(to: &source) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.recvfrom(peer, &byte, 1, MSG_DONTWAIT, $0, &length) == 1
            }
        }
    }
    precondition(byte == 0x55 && UInt16(bigEndian: source.sin_port) == port)
    let sender = NinebotStreamer()
    var config = NinebotStreamer.Config()
    config.dashboardIP = loopback
    sender.start(config: config)
    waitFor {
        if case .retrying(let message) = sender.state { return message.contains(String(port)) }
        return false
    }
    let other: UInt16 = port == 5012 ? 5013 : 5012
    let partial = try NinebotUDPSocket(localIP: loopback, localPort: other, remoteIP: loopback, remotePort: peerPort)
    partial.close()
    channel.close()
    waitFor { sender.state == .waitingReply }
    for fixed: UInt16 in [5012, 5013] {
        do {
            _ = try NinebotUDPSocket(localIP: loopback, localPort: fixed, remoteIP: loopback, remotePort: peerPort)
            fatalError("active streamer did not reserve port")
        } catch NinebotSocketError.portInUse(let observed) { precondition(observed == fixed) }
    }
    sender.stop(notifyDashboard: false)
    waitFor { sender.state == .idle }
    for fixed: UInt16 in [5012, 5013] {
        let available = try NinebotUDPSocket(localIP: loopback, localPort: fixed, remoteIP: loopback, remotePort: peerPort)
        available.close()
    }
    print("PASS real UDP source", port, "kernel EADDRINUSE, partial setup rollback, retry after release, STOP releases both")
}
