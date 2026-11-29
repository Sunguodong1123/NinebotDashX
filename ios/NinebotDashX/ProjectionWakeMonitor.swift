import Foundation

/// Wait for a sustained absence before a new response can count as a power cycle.
struct ProjectionWakeGate {
    private(set) var armed = false
    private(set) var returned = false
    private var lostBluetoothLink = false
    private var firstMiss: TimeInterval?
    private var misses = 0
    private var offline = false
    private var replies = 0

    mutating func arm(knownOffline: Bool = false) {
        guard !armed else { return }
        self = Self()
        armed = true
        offline = knownOffline
    }
    mutating func disconnected() {
        if armed { lostBluetoothLink = true }
    }
    // Called only after the saved vehicle completes authentication on its new connection.
    mutating func authenticatedReconnect() {
        if armed && lostBluetoothLink { returned = true }
        lostBluetoothLink = false
    }
    mutating func missed(at now: TimeInterval) {
        guard armed else { return }
        if firstMiss == nil { firstMiss = now }
        misses += 1
        replies = 0
        if misses >= 3, let start = firstMiss, now - start >= 3 { offline = true }
    }
    mutating func interruptedObservation() {
        firstMiss = nil
        misses = 0
        replies = 0
    }

    mutating func replied() {
        guard armed else { return }
        if offline {
            replies += 1
            if replies >= 2 { returned = true }
        }
        misses = 0
        firstMiss = nil
    }
}

/// Sample the already-paired display while Wi-Fi projection is closed. Each miss
/// represents an actual unanswered read, never an interval spent suspended by iOS.
struct StandbyDisplayProbe {
    private var gate = ProjectionWakeGate()
    private var sentAt: TimeInterval?
    private var nextSend: TimeInterval = 0

    mutating func begin(at now: TimeInterval) {
        self = Self()
        gate.arm()
        nextSend = now + 2   // Let replies from the last active telemetry cycle drain.
    }

    mutating func shouldSend(at now: TimeInterval, writable: Bool) -> Bool {
        guard gate.armed, !gate.returned, now >= nextSend else { return false }
        if now - nextSend > 2 {
            gate.interruptedObservation()
        } else if sentAt != nil {
            gate.missed(at: now)
        }
        sentAt = nil
        nextSend = now + 2
        guard writable else { gate.interruptedObservation(); return false }
        sentAt = now
        return true
    }

    mutating func sendFailed() {
        sentAt = nil
        gate.interruptedObservation()
    }

    mutating func received(at now: TimeInterval) -> Bool {
        guard let sentAt, (0..<1.5).contains(now - sentAt) else { return false }
        self.sentAt = nil
        gate.replied()
        return gate.returned
    }
}

/// Main queue only. Opens just the control socket during standby; a new route after a power cycle
/// gets a fresh socket. Only a recent matching counter can advance the wake gate.
final class DashboardWakeProbe {
    var onLog: ((String) -> Void)?
    private var lastError: String?
    private var gate = ProjectionWakeGate()
    private var socket: NinebotUDPSocket?
    private var counter: UInt32 = UInt32.random(in: 1...0x7fff_ffff)
    private var pending: (counter: UInt32, sent: TimeInterval)?
    private var nextSend: TimeInterval = 0
    private var nextRead: TimeInterval = 0
    private var reopenAt: TimeInterval = 0

    func reset() {
        socket?.close()
        socket = nil
        pending = nil
        gate = ProjectionWakeGate()
        nextSend = 0
        nextRead = 0
        reopenAt = 0
        lastError = nil
    }

    func begin(knownOffline: Bool) {
        reset()
        gate.arm(knownOffline: knownOffline)
    }

    func detectsReturn(ip: String, now: TimeInterval) -> Bool {
        guard gate.armed, !gate.returned else { return false }
        if nextSend > 0, now - nextSend > 2 {
            pending = nil
            gate.interruptedObservation()
        }
        if now >= nextRead, let socket, let pending {
            nextRead = now + 0.2
            for _ in 0..<12 {
                guard let data = try? socket.receive() else { break }
                if now - pending.sent <= 2.4,
                   NinebotH264Packetizer.heartbeatReplyCounter(data) == pending.counter {
                    self.pending = nil
                    gate.replied()
                    reopenAt = now + 10
                    if gate.returned { return true }
                    break
                }
            }
        }
        guard now >= nextSend else { return false }
        nextSend = now + 2
        if pending != nil { gate.missed(at: now); pending = nil }
        if now >= reopenAt {
            socket?.close()
            socket = nil
            reopenAt = now + 10
        }
        do {
            if socket == nil {
                socket = try NinebotUDPSocket(localIP: "0.0.0.0", localPort: NinebotH264Packetizer.controlPort,
                                             remoteIP: ip, remotePort: NinebotH264Packetizer.controlPort)
            }
            counter &+= 1
            try socket?.send(NinebotH264Packetizer.heartbeat(counter: counter), retryOnBackpressure: false)
            lastError = nil
            pending = (counter, now)
        } catch {
            if (error as? NinebotSocketError)?.isRouteUnavailable == true {
                gate.missed(at: now)
            } else {
                gate.interruptedObservation()
            }
            let reason = error.localizedDescription
            if lastError != reason { onLog?("待机心跳暂不可用：\(reason)") }
            lastError = reason
            socket?.close()
            socket = nil
        }
        return false
    }
}

