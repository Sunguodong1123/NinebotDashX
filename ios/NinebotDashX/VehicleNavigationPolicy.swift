import Foundation

enum DashboardStatusTheme: UInt8 {
    case day = 0
    case night = 1

    static let board: UInt8 = 0x23
    static let command: UInt8 = 0x06
    static let index: UInt8 = 0xf7

    var request: VehicleBLEFrame {
        // setDashNaviTheme only sets the TFT day/night bit during projection.
        VehicleBLEFrame(src: 0x3e, dst: Self.board, command: Self.command, index: Self.index,
                        payload: Data([1, 0, rawValue, 0]))
    }
}

struct DashboardStatusThemeSync {
    private var lastRequested: DashboardStatusTheme?
    private var candidate: DashboardStatusTheme?
    private var lastSample: TimeInterval?
    private var candidateSince: TimeInterval = 0

    mutating func observe(luminance: Int, at time: TimeInterval) {
        if let lastSample {
            guard time > lastSample else { return }
            if time - lastSample > 2 { candidate = nil }
        }
        lastSample = time
        let wanted: DashboardStatusTheme
        if let lastRequested {
            if luminance <= 112 { wanted = .night }
            else if luminance >= 152 { wanted = .day }
            else { wanted = lastRequested }
        } else {
            wanted = luminance < 132 ? .night : .day
        }
        if wanted == lastRequested {
            candidate = nil
        } else if wanted != candidate {
            candidate = wanted
            candidateSince = time
        }
    }

    func pending(at now: TimeInterval) -> DashboardStatusTheme? {
        guard let lastSample, now >= lastSample, now - lastSample <= 2,
              lastRequested == nil || lastSample - candidateSince >= 2 else { return nil }
        return candidate
    }

    mutating func attempted(_ mode: DashboardStatusTheme) {
        lastRequested = mode
        candidate = nil
    }
}

enum VehicleNavigationPolicy {
    static func permits(_ frame: VehicleBLEFrame, pairing: Bool, authenticated: Bool, wantsNavigation: Bool,
                        projectionIsActive: Bool = false, probingParkedDisplay: Bool = false) -> Bool {
        guard frame.src == 0x3e else { return false }
        switch (frame.dst, frame.command, frame.index) {
        case (0x04, 0x5b, 0):
            return !authenticated && frame.payload.isEmpty
        case (0x04, 0x5c, 0):
            return pairing && !authenticated && frame.payload.count == 32
        case (0x04, 0x5d, 0):
            return !authenticated && (1...64).contains(frame.payload.count)
        case (StockVehicleField.display, StockVehicleField.read, _),
             (StockVehicleField.bluetooth, StockVehicleField.read, _):
            guard authenticated, wantsNavigation, !pairing,
                  let field = StockVehicleField(rawValue: frame.index),
                  projectionIsActive || (probingParkedDisplay && field == .battery) else { return false }
            return frame == field.request
        case (DashboardStatusTheme.board, DashboardStatusTheme.command, DashboardStatusTheme.index):
            return authenticated && wantsNavigation && projectionIsActive && !pairing
                && (frame == DashboardStatusTheme.day.request || frame == DashboardStatusTheme.night.request)
        case (0x23, 0x71, 0):
            return authenticated && frame.payload == Data([wantsNavigation ? 1 : 0])
        case (0x23, 0x71, 0x30):
            return authenticated && wantsNavigation && frame.payload == Data([1])
        case (0x23, 0x71, 0xff):
            return authenticated && !wantsNavigation && frame.payload.isEmpty
        default:
            return false
        }
    }

    static func isNavigationStartAcknowledgement(_ frame: VehicleBLEFrame) -> Bool {
        frame.src == 0x23 && frame.dst == 0x3e && frame.command == 0x71 && frame.index == 0
            && (frame.payload.isEmpty || frame.payload == Data([0]) || frame.payload == Data([1]))
    }
}
