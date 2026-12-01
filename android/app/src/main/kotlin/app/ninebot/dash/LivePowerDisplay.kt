package app.ninebot.dash

import android.content.SharedPreferences
import com.zyfzsi.ninebotdash.renderer.roundInt

data class LivePowerDisplay(
    val percentage: Boolean,
    val driveWatts: Int,
    val regenWatts: Int
) {
    val unit: String get() = if (percentage) "W%" else "W"

    fun integerValue(watts: Double?): String {
        if (watts == null || !watts.isFinite()) return "--"
        if (!percentage) return roundInt(watts).toString()
        val reference = if (watts < 0) regenWatts else driveWatts
        val percent = (watts * 100 / reference).coerceIn(-100.0, 100.0)
        return roundInt(percent).toString()
    }

    companion object {
        const val ENABLED_KEY = "power.percent"
        const val DRIVE_WATTS_KEY = "power.driveWatts"
        const val REGEN_WATTS_KEY = "power.regenWatts"
        const val DEFAULT_DRIVE_WATTS = 4200
        const val DEFAULT_REGEN_WATTS = 1000
        const val MAX_REFERENCE_WATTS = 100_000

        @JvmField
        val WATTS = LivePowerDisplay(false, DEFAULT_DRIVE_WATTS, DEFAULT_REGEN_WATTS)

        @JvmStatic
        fun fromPreferences(prefs: SharedPreferences): LivePowerDisplay {
            if (!prefs.getBoolean(ENABLED_KEY, false)) return WATTS
            return LivePowerDisplay(
                percentage = true,
                driveWatts = prefs.getInt(DRIVE_WATTS_KEY, DEFAULT_DRIVE_WATTS)
                    .takeIf { it in 1..MAX_REFERENCE_WATTS } ?: DEFAULT_DRIVE_WATTS,
                regenWatts = prefs.getInt(REGEN_WATTS_KEY, DEFAULT_REGEN_WATTS)
                    .takeIf { it in 1..MAX_REFERENCE_WATTS } ?: DEFAULT_REGEN_WATTS
            )
        }
    }
}
