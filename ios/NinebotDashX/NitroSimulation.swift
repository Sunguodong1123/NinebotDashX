// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// Algorithm adapted from zyfzsi/NinebotDash v1.6.4.
enum NitroTriggerMode: String {
    case auto, factory, algorithm
}

enum NitroEffectStyle: String {
    case redGlow, purpleWarp
}

struct NitroSimulation {
    private var tank = 100.0
    private var onset: TimeInterval?
    private var triggerHold = 0.0
    private var dropGrace = 0.0
    private var lastUpdate: TimeInterval?
    private var previousSpeed: Double?
    private var smoothedAccelKmhPerSec = 0.0
    private var learnedPeakWatts = 0.0
    private var fastPowerWatts = 0.0
    private var hasPowerHistory = false

    mutating func apply(to snapshot: inout TelemetrySnapshot, at now: TimeInterval) {
        let dt = min(0.25, max(0.001, now - (lastUpdate ?? now)))
        lastUpdate = now
        let speed = max(0, snapshot.speedKph)
        let powerWatts = snapshot.vehiclePowerWatts
        let voltageVolts = snapshot.batteryVoltage
        let longitudinalG = snapshot.longitudinalG
        if let previousSpeed {
            let raw = min(45, max(-45, (speed - previousSpeed) / dt))
            smoothedAccelKmhPerSec += (raw - smoothedAccelKmhPerSec) * (1 - exp(-dt / 0.14))
        }
        previousSpeed = speed

        let voltageFloor = Self.inferReferencePowerFloor(
            voltageVolts: voltageVolts
        )

        var dPowerDt = 0.0
        if let w = powerWatts {
            if hasPowerHistory {
                let prevFast = fastPowerWatts
                let pAlpha = 1.0 - exp(-dt / 0.10)
                fastPowerWatts += (w - fastPowerWatts) * pAlpha
                dPowerDt = (fastPowerWatts - prevFast) / dt
            } else {
                hasPowerHistory = true
                fastPowerWatts = w
            }

            let basePeak = max(learnedPeakWatts, voltageFloor)
            if fastPowerWatts > basePeak {
                let upAlpha = 1.0 - exp(-dt / 0.22)
                learnedPeakWatts = basePeak + (fastPowerWatts - basePeak) * upAlpha
            } else {
                learnedPeakWatts = max(voltageFloor, basePeak * (1.0 - 0.0012 * dt))
            }
        } else {
            hasPowerHistory = false
        }

        let effectiveRefPower = max(voltageFloor, learnedPeakWatts)

        let entryPowerRatio = 0.74
        let holdPowerRatio = 0.52
        let entryG = 0.16
        let entryAccel = 5.0
        let debounceSec = 0.20

        let brakingOrStopped = speed < 5.0
            || (powerWatts ?? 10.0) < -25.0
            || smoothedAccelKmhPerSec < -3.0
            || longitudinalG < -0.08

        let rawTrigger: Bool
        let rawHold: Bool

        if let watts = powerWatts {
            let ratio = watts / max(300.0, effectiveRefPower)
            let highOutputTrigger = speed >= 8.0
                && ratio >= entryPowerRatio
                && (smoothedAccelKmhPerSec >= 0.8 || ratio >= min(0.92, entryPowerRatio + 0.12))
            let punchTrigger = speed >= 6.0
                && ratio >= (entryPowerRatio - 0.14)
                && dPowerDt >= 0.42 * effectiveRefPower
                && smoothedAccelKmhPerSec >= 3.6
            rawTrigger = !brakingOrStopped && watts > 80.0 && (highOutputTrigger || punchTrigger)
            rawHold = !brakingOrStopped && watts > 50.0 && ratio >= holdPowerRatio
        } else {
            rawTrigger = !brakingOrStopped
                && speed >= 10.0
                && (longitudinalG >= entryG || smoothedAccelKmhPerSec >= entryAccel)
            rawHold = !brakingOrStopped
                && speed >= 6.5
                && (longitudinalG >= max(0.05, entryG * 0.42) || smoothedAccelKmhPerSec >= max(1.0, entryAccel * 0.30))
        }


        if onset != nil {
            tank = max(0, tank - 20 * dt)
            dropGrace = rawHold ? 0 : dropGrace + dt
            if tank <= 0.01 || brakingOrStopped || dropGrace >= 0.22 {
                onset = nil
                triggerHold = 0
                dropGrace = 0
            }
        } else {
            let recovering = (powerWatts ?? 0) < -40 || longitudinalG < -0.10
            tank = min(100, tank + (recovering ? 14 : 6.5) * dt)
            triggerHold = rawTrigger && tank >= 35 ? triggerHold + dt : max(0, triggerHold - dt * 2)
            if triggerHold >= debounceSec { onset = now }
        }

        snapshot.stockVehicle.nosPercent = Int(tank.rounded())
        snapshot.stockVehicle.nosReleaseStartedAt = onset
    }

    private static func inferReferencePowerFloor(voltageVolts: Double?) -> Double {
        if let v = voltageVolts, v >= 20.0 {
            if v <= 57.5 { return 650.0 }
            if v <= 69.5 { return 1200.0 }
            return 1800.0
        }
        return 800.0
    }
}
