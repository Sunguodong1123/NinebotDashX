// From NinebotDash v1.5.2 (6f69fda), zyfzsi and contributors, GPL-3.0.
// NinebotDashX uses its own telemetry, wallpaper and navigation; local adaptations are noted.
package com.zyfzsi.ninebotdash.core.battery

/** Active resolved source supplying the dashboard's vehicle battery readout. */
enum class BatterySourceKind(val rawValue: String, val shortTag: String) {
    NONE("none", "电量"),
    DEMO("demo", "车电"),
    VEHICLE_BLE("vehicle_ble", "车电"),
    SMART_BMS("smart_bms", "BMS"),
    XIAOHA_BLE("xiaoha_ble", "小哈"),
    VOLTAGE_ESTIMATED("voltage_estimated", "估算");

    companion object {
        fun fromRaw(raw: String?): BatterySourceKind =
            entries.firstOrNull { it.rawValue == raw } ?: NONE
    }
}
