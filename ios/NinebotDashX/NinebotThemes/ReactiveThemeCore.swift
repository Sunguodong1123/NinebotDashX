// Adapted from zyfzsi/NinebotDash v1.6.0, commit 4ed3b90.
// Original source: https://github.com/zyfzsi/NinebotDash
// SPDX-License-Identifier: GPL-3.0-only

import Foundation

// MARK: - Reactive Theme Core (Cross-Platform Single Source of Truth)
//
// Provides:
//   1) `DashScaleMetrics`: Optical & human-factor auto-scaling across arbitrary screen resolutions & PPI.
//   2) `DashReactiveSignals`: Deterministic capability/data availability detection per frame.
//   3) `ReactiveThemeState`: Shared dt-decoupled motion & component-presence state bus (zero per-theme boilerplate).
//   4) `DashThemePalette` & `DashThemeContext`: Semantic styling tokens & unified widget context.

struct DashScaleMetrics: Equatable, Sendable {
    let widthScale: Double
    let heightScale: Double
    let geomScale: Double
    let fontScale: Double
    let isCompactScreen: Bool
    let isWideScreen: Bool
}

func computeScaleMetrics(screen: DashScreenProfile) -> DashScaleMetrics {
    let ws = dMax(0.25, screen.width / 848.0)
    let hs = dMax(0.25, screen.height / 480.0)
    let gs = dMin(ws, hs)
    let compact = screen.height < 340.0 || screen.physicalInches <= 4.5
    let wide = (screen.width / dMax(1.0, screen.height)) > 1.82
    let fs: Double
    if gs >= 1.0 {
        fs = 1.0 + (gs - 1.0) * 0.92
    } else {
        // Human-factor legibility compensation for compact displays (e.g. 4.3" 480x272)
        fs = dMax(0.56, gs * 1.12)
    }
    return DashScaleMetrics(
        widthScale: ws,
        heightScale: hs,
        geomScale: gs,
        fontScale: fs,
        isCompactScreen: compact,
        isWideScreen: wide
    )
}

/// Scales a reference 848x480 geometric dimension proportionally without aspect distortion.
func mPx(_ m: DashScaleMetrics, _ v: Double) -> Double {
    return v * m.geomScale
}

/// Scales a horizontal span proportionally to screen width.
func mWx(_ m: DashScaleMetrics, _ v: Double) -> Double {
    return v * m.widthScale
}

/// Scales a vertical span proportionally to screen height.
func mHy(_ m: DashScaleMetrics, _ v: Double) -> Double {
    return v * m.heightScale
}

/// Scales font size with small-screen human-factor legibility floor.
func mSp(_ m: DashScaleMetrics, _ pt: Double) -> Double {
    let floorPt = m.isCompactScreen ? 8.5 : 11.0
    return dMax(floorPt, pt * m.fontScale)
}

/// Scales stroke width while enforcing >= 1.4px floor so H.264/JPEG 4:2:0 never crushes lines.
func mLine(_ m: DashScaleMetrics, _ w: Double) -> Double {
    return dMax(1.4, w * m.geomScale)
}

struct DashReactiveSignals: Equatable, Sendable {
    let isNavActive: Bool
    let hasPower: Bool
    let hasBLEMode: Bool
    let hasVehicleBattery: Bool
    let hasRange: Bool
    let hasVoltage: Bool
}

func evaluateReactiveSignals(
    s: NinebotThemeTelemetry,
    bat: BatteryPresentation
) -> DashReactiveSignals {
    let hasPower = s.vehiclePowerWatts != nil
    let hasBLE = s.bleConnected || (s.isSimulated && hasPower)
    return DashReactiveSignals(
        isNavActive: s.showsNavigation,
        hasPower: hasPower,
        hasBLEMode: hasBLE,
        hasVehicleBattery: bat.hasData,
        hasRange: s.vehicleRangeKm != nil,
        hasVoltage: bat.voltageText != nil
    )
}

/// Shared per-renderer stateful animation bus. Automatically snaps on first frame, long gaps,
/// theme switches, or screen profile switches so new themes need zero custom `*FXState` classes.
final class ReactiveThemeState {
    var activeThemeKey: String = ""
    var activeScreenId: String = ""
    var lastStamp: Double = -1.0
    var lastInput: NinebotThemeTelemetry?
    var dt: Double = 0.0
    var didSnap: Bool = true

    // Smooth component presence channels [0.0 ... 1.0]
    var navMix: Double = 0.0
    var powerMix: Double = 1.0
    var bleMix: Double = 0.0
    var batteryMix: Double = 0.0

    // Normalized continuous telemetry channels [0.0 ... 1.0]
    var speedFrac: Double = 0.0
    var loadOutFrac: Double = 0.0
    var loadRegenFrac: Double = 0.0
    var loadHoldFrac: Double = 0.0
    var scaleKW: Double = 0.5
    var redlineGlow: Double = 0.0
    var batFrac: Double = 0.0
    var deltaSpeedFrac: Double = 0.0
    var headingSmooth: Double = 0.0
    var gPeak: Double = 0.0
    var gPeakStamp: Double = 0.0
    var ambientPhase: Double = 0.0

    // Continuous 3D shuttle / starfield channels shared across dynamic themes
    var warpPhase: Double = 0.0
    var starPhase: Double = 0.0
    var railPulsePhase: Double = 0.0
    var lastHeading: Double = -1.0
    var rollOffset: Double = 0.0
    var warpSurge: Double = 0.0

    // Keep the previous power reading while fading to the G-force view.
    var lastValidPowerWatts: Double = 0.0

    init() {}
}

struct DashThemePalette: Equatable, Sendable {
    let isDark: Bool
    let bgPrimary: DashColor
    let surfaceFill: DashColor
    let surfaceStroke: DashColor
    let trackFill: DashColor
    let textPrimary: DashColor
    let textSecondary: DashColor
    let textMuted: DashColor
    let accentPrimary: DashColor
    let accentSecondary: DashColor
    let accentWarn: DashColor
    let accentDanger: DashColor
    let accentRegen: DashColor
}

struct DashThemeContext {
    let screen: DashScreenProfile
    let metrics: DashScaleMetrics
    let s: NinebotThemeTelemetry
    let signals: DashReactiveSignals
    let power: PowerReading
    let battery: BatteryPresentation
    let fx: ReactiveThemeState
    let now: Double
}

func reactiveExpEase(_ cur: Double, _ target: Double, _ dt: Double, _ tau: Double) -> Double {
    let safeTau = dMax(0.008, tau)
    let a = 1.0 - dExp(-dt / safeTau)
    return cur + (target - cur) * a
}

/// Evaluates signals, advances `ReactiveThemeState` with dt-independent smoothing, and returns a unified `DashThemeContext`.
func beginReactiveThemeFrame(
    themeKey: String,
    canvas: NinebotThemeCanvas,
    state: ReactiveThemeState,
    powerFX: PowerFXState,
    s: NinebotThemeTelemetry
) -> DashThemeContext {
    let screen = canvas.screen
    let metrics = computeScaleMetrics(screen: screen)
    let power = computePowerReading(state: powerFX, s: s)
    let bat = resolveBatteryPresentation(s: s)
    let sig = evaluateReactiveSignals(s: s, bat: bat)
    let now = snapshotClockSec(s)

    // Preview and projection can consume the same frame at different times.
    if state.lastInput == s && state.activeThemeKey == themeKey && state.activeScreenId == screen.id {
        return DashThemeContext(screen: screen, metrics: metrics, s: s, signals: sig,
                                power: power, battery: bat, fx: state, now: now)
    }
    state.lastInput = s

    let contextSwitched = (state.activeThemeKey != themeKey) || (state.activeScreenId != screen.id)
    let rawDt = (state.lastStamp > 0.0 && now > state.lastStamp) ? (now - state.lastStamp) : -1.0
    let snap = contextSwitched || rawDt <= 0.0 || rawDt > 2.0
    let dt = snap ? 0.0 : rawDt

    state.activeThemeKey = themeKey
    state.activeScreenId = screen.id
    state.lastStamp = now
    state.dt = dt
    state.didSnap = snap

    if let liveW = s.vehiclePowerWatts {
        state.lastValidPowerWatts = liveW
    }

    let targetNav = sig.isNavActive ? 1.0 : 0.0
    let targetPower = sig.hasPower ? 1.0 : 0.0
    let targetBLE = sig.hasBLEMode ? 1.0 : 0.0
    let targetBatMix = sig.hasVehicleBattery ? 1.0 : 0.0

    let maxScale = dMax(s.minimumReactiveSpeedScale, s.maxScaleKmh)
    let speed = dMax(0.0, s.speedKmh)
    let targetSpeed = dClamp(speed / maxScale, 0.0, 1.0)
    let targetScaleKW = dMax(0.5, power.outputScale / 1000.0)
    let targetDelta = dClamp((speed - s.avgSpeedKmh) / 28.0, -1.0, 1.0)
    let headingNorm = dRem(dRem(s.headingDegrees, 360.0) + 360.0, 360.0)

    let gDead = 0.03
    let gSpan = 0.55
    let gRaw = s.longitudinalG
    let gPos = gRaw > gDead ? dClamp((gRaw - gDead) / gSpan, 0.0, 1.0) : 0.0
    let gNeg = gRaw < -gDead ? dClamp((-gRaw - gDead) / gSpan, 0.0, 1.0) : 0.0
    let absG = dAbs(gRaw)
    if snap || absG >= state.gPeak {
        state.gPeak = absG > gDead ? absG : 0.0
        state.gPeakStamp = now
    } else if s.speedKmh < 0.5 && s.tripDistanceKm < 0.01 {
        state.gPeak = 0.0
    } else if now - state.gPeakStamp > 0.9 {
        state.gPeak = dMax(absG > gDead ? absG : 0.0, state.gPeak - 0.34 * dt)
    }
    let gPeakFrac = state.gPeak > gDead ? dClamp((state.gPeak - gDead) / gSpan, 0.0, 1.0) : 0.0

    let targetOut = sig.hasPower ? power.outputFrac : gPos
    let targetReg = sig.hasPower ? power.regenFrac : gNeg
    let targetHold = sig.hasPower ? power.holdFrac : gPeakFrac
    let targetRedline = dClamp((targetOut - 0.74) / 0.26, 0.0, 1.0)
    let targetSurge = dClamp(targetSpeed * 0.72 + targetOut * 0.42 - targetReg * 0.22, 0.0, 1.0)

    let targetBatFrac: Double
    if let pct = bat.percent {
        targetBatFrac = dClamp(toDouble(pct) / 100.0, 0.0, 1.0)
    } else {
        if let volt = bat.voltageVolts {
            let nom = toDouble(s.batteryNominalVoltage ?? 72)
            let lo = nom * 0.88
            let hi = nom * 1.14
            targetBatFrac = dClamp((volt - lo) / dMax(1.0, hi - lo), 0.0, 1.0)
        } else if s.batteryLevel >= 0.0 {
            targetBatFrac = dClamp(s.batteryLevel, 0.0, 1.0)
        } else {
            targetBatFrac = 0.0
        }
    }

    if snap {
        state.navMix = targetNav
        state.powerMix = targetPower
        state.bleMix = targetBLE
        state.batteryMix = targetBatMix
        state.speedFrac = targetSpeed
        state.loadOutFrac = targetOut
        state.loadRegenFrac = targetReg
        state.loadHoldFrac = targetHold
        state.scaleKW = targetScaleKW
        state.redlineGlow = targetRedline
        state.batFrac = targetBatFrac
        state.deltaSpeedFrac = targetDelta
        state.headingSmooth = headingNorm
        state.ambientPhase = 0.0
        let seed = dAbs(s.tripDistanceKm * 3.17 + speed * 0.037 + dAbs(now) * 0.07)
        state.warpPhase = dRem(seed, 1.0)
        state.starPhase = dRem(seed * 1.43 + 0.27, 1.0)
        state.railPulsePhase = dRem(seed * 1.85 + 0.51, 1.0)
        state.rollOffset = 0.0
        state.lastHeading = headingNorm
        state.warpSurge = targetSurge
    } else {
        state.navMix = reactiveExpEase(state.navMix, targetNav, dt, 0.20)
        state.powerMix = reactiveExpEase(state.powerMix, targetPower, dt, 0.18)
        state.bleMix = reactiveExpEase(state.bleMix, targetBLE, dt, 0.20)
        state.batteryMix = reactiveExpEase(state.batteryMix, targetBatMix, dt, 0.22)
        state.speedFrac = reactiveExpEase(state.speedFrac, targetSpeed, dt, targetSpeed >= state.speedFrac ? 0.055 : 0.14)
        state.loadOutFrac = reactiveExpEase(state.loadOutFrac, targetOut, dt, targetOut >= state.loadOutFrac ? 0.045 : 0.15)
        state.loadRegenFrac = reactiveExpEase(state.loadRegenFrac, targetReg, dt, targetReg >= state.loadRegenFrac ? 0.050 : 0.16)
        state.loadHoldFrac = reactiveExpEase(state.loadHoldFrac, targetHold, dt, targetHold >= state.loadHoldFrac ? 0.035 : 0.18)
        state.scaleKW = reactiveExpEase(state.scaleKW, targetScaleKW, dt, 0.26)
        state.redlineGlow = reactiveExpEase(state.redlineGlow, targetRedline, dt, targetRedline >= state.redlineGlow ? 0.09 : 0.22)
        state.batFrac = reactiveExpEase(state.batFrac, targetBatFrac, dt, 0.25)
        state.deltaSpeedFrac = reactiveExpEase(state.deltaSpeedFrac, targetDelta, dt, 0.14)
        state.warpSurge = reactiveExpEase(state.warpSurge, targetSurge, dt, targetSurge >= state.warpSurge ? 0.07 : 0.18)

        var dHeadSmooth = headingNorm - state.headingSmooth
        if dHeadSmooth > 180.0 {
            dHeadSmooth -= 360.0
        }
        if dHeadSmooth < -180.0 {
            dHeadSmooth += 360.0
        }
        let aHead = 1.0 - dExp(-dt / 0.16)
        state.headingSmooth = dRem(dRem(state.headingSmooth + dHeadSmooth * aHead, 360.0) + 360.0, 360.0)

        let speedCurve = state.speedFrac * (0.45 + 0.55 * state.speedFrac)
        let gateRate = dMax(0.12, 0.20 + 1.95 * speedCurve + 1.00 * state.loadOutFrac - 0.10 * state.loadRegenFrac)
        state.warpPhase = dRem(state.warpPhase + gateRate * dt, 1.0)
        state.starPhase = dRem(state.starPhase + gateRate * 1.55 * dt, 1.0)
        state.railPulsePhase = dRem(state.railPulsePhase + gateRate * 1.30 * dt, 1.0)

        if state.lastHeading >= 0.0 && dt > 0.005 {
            var dTurn = headingNorm - state.lastHeading
            if dTurn > 180.0 {
                dTurn -= 360.0
            }
            if dTurn < -180.0 {
                dTurn += 360.0
            }
            let turnRate = dTurn / dt
            let speedWeight = dClamp(speed / 25.0, 0.0, 1.0)
            let targetRoll = dClamp(-turnRate * 0.28 * speedWeight, -14.0, 14.0)
            state.rollOffset = reactiveExpEase(state.rollOffset, targetRoll, dt, 0.24)
        }
        state.lastHeading = headingNorm
        state.ambientPhase = dRem(state.ambientPhase + dt * (0.65 + targetOut * 1.85), 1.0)
    }

    return DashThemeContext(
        screen: screen,
        metrics: metrics,
        s: s,
        signals: sig,
        power: power,
        battery: bat,
        fx: state,
        now: now
    )
}
