// From NinebotDash v1.5.2 (6f69fda), zyfzsi and contributors, GPL-3.0.
// NinebotDashX uses its own telemetry, wallpaper and navigation; local adaptations are noted.
package com.zyfzsi.ninebotdash.core.telemetry

import app.ninebot.dash.LivePowerDisplay
import com.zyfzsi.ninebotdash.core.battery.BatterySourceKind
import java.util.Locale
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt

/** Active primary speed/telemetry source feeding the dashboard. */
enum class TelemetrySource(val rawValue: String, val shortLabel: String) {
    DEMO("demo", "模拟"),
    GPS_IMU("gps_imu", "GPS"),
    VEHICLE_BLE("vehicle_ble", "BLE"),
    EXTERNAL_CONTROLLER("external_controller", "外控");

    val isDirectBLE: Boolean
        get() = this == VEHICLE_BLE || this == EXTERNAL_CONTROLLER

    companion object {
        fun fromRaw(raw: String?): TelemetrySource? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** Fresh or explicitly simulated front/rear TPMS values. */
data class TirePressureReading(
    val frontPressureBar: Double? = null,
    val frontTemperatureC: Double? = null,
    val rearPressureBar: Double? = null,
    val rearTemperatureC: Double? = null
) {
    val hasSamples: Boolean
        get() = frontPressureBar != null || frontTemperatureC != null ||
            rearPressureBar != null || rearTemperatureC != null
}

/** Immutable telemetry frame consumed by the offscreen renderer. */
data class TelemetrySnapshot(
    val speedKmh: Double = 0.0,
    val maxSpeedKmh: Double = 0.0,
    val avgSpeedKmh: Double = 0.0,
    val tripDistanceKm: Double = 0.0,
    val tripDurationSec: Double = 0.0,
    val altitudeMeters: Double = 0.0,
    val headingDegrees: Double = 0.0,
    val gpsAccuracyMeters: Double = -1.0,
    val hasGPSFix: Boolean = false,
    val hasHeading: Boolean = false,
    val leanAngleDeg: Double = 0.0,
    val maxLeftLeanDeg: Double = 0.0,
    val maxRightLeanDeg: Double = 0.0,
    val longitudinalG: Double = 0.0,
    val telemetrySource: TelemetrySource = TelemetrySource.GPS_IMU,
    val vehiclePowerWatts: Double? = null,
    val peakPowerWatts: Double = 0.0,
    val peakRegenWatts: Double = 0.0,
    val vehicleBatteryPercent: Int? = null,
    val vehicleBatteryVoltage: Double? = null,
    val batterySourceKind: BatterySourceKind = BatterySourceKind.NONE,
    val batteryNominalVoltage: Int? = null,
    val batteryIsEstimated: Boolean = false,
    val vehicleRangeKm: Double? = null,
    val vehicleMainPowerOn: Boolean? = null,
    val bleConnected: Boolean = false,
    val batteryLevel: Double = -1.0,
    val isCharging: Boolean = false,
    val speedHistory: List<Double> = emptyList(),
    val timestampMs: Long = System.currentTimeMillis(),
    val isSimulated: Boolean = false,
    val dashboardConnected: Boolean = false,
    val maxScaleKmh: Double = 80.0,
    val navigationActive: Boolean = false,
    val durationLabel: String = "骑行时长",
    val speedSourceLabel: String = "等待车速",
    val needleGlow: Float? = null,
    val powerDisplay: LivePowerDisplay = LivePowerDisplay.WATTS,
    val usesVehicleTripDistance: Boolean = false,
    val tirePressure: TirePressureReading = TirePressureReading(),
    val nosPercent: Int? = null,
    val nosReleasing: Boolean = false,
    val nosGlowIntensity: Double = 0.0,
    val powerScaleOverride: Double? = null,
    val displayedOutputWatts: Double? = null
) {
    val minimumReactiveSpeedScale: Double get() = 1.0

    val compassLabel: String
        get() {
            if (!hasHeading) return "—"
            val normalized = ((headingDegrees % 360.0) + 360.0) % 360.0
            val dirs = arrayOf("N", "NE", "E", "SE", "S", "SW", "W", "NW")
            val idx = ((normalized + 22.5) / 45.0).toInt() % 8
            return dirs[idx]
        }

    val formattedDuration: String
        get() {
            val total = max(0, tripDurationSec.toInt())
            val hours = total / 3600
            val minutes = (total % 3600) / 60
            val seconds = total % 60
            return if (hours > 0) {
                String.format(Locale.US, "%d:%02d:%02d", hours, minutes, seconds)
            } else {
                String.format(Locale.US, "%02d:%02d", minutes, seconds)
            }
        }

    companion object {
        fun formatPower(watts: Double?, compact: Boolean = false): String {
            if (watts == null) return if (compact) "--" else "-- W"
            val rounded = watts.roundToInt()
            return if (abs(rounded) >= 1000) {
                val kw = rounded / 1000.0
                if (compact) String.format(Locale.US, "%.1fkW", kw)
                else String.format(Locale.US, "%.1f kW", kw)
            } else {
                if (compact) "${rounded}W" else "$rounded W"
            }
        }
    }
}
