package app.ninebot.dash

import android.graphics.Canvas
import android.graphics.Color
import com.zyfzsi.ninebotdash.core.battery.BatterySourceKind
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySource
import com.zyfzsi.ninebotdash.renderer.AndroidDashCanvas
import com.zyfzsi.ninebotdash.renderer.DashCanvas
import com.zyfzsi.ninebotdash.renderer.DashColor
import com.zyfzsi.ninebotdash.renderer.DashFontWeight
import com.zyfzsi.ninebotdash.renderer.DashTextAlign
import com.zyfzsi.ninebotdash.renderer.generated.*
import com.zyfzsi.ninebotdash.renderer.rgba
import kotlin.math.roundToInt

/** Stateful visual effects shared by the phone preview and the physical projection renderer. */
internal class SyncedDashboardThemes {
    private val power = PowerFXState()
    private val blade = BladeFXState()
    private val kinetik = KinetikFXState()
    private val cockpit = VirtualCockpitFXState()
    private val fighter = NavHudFXState()
    private val warp = WarpTunnelFXState()
    private var drawingSurface: AndroidDashCanvas? = null

    fun draw(
        canvas: Canvas,
        ride: Ride,
        theme: String,
        style: ThemeResources.Style,
        now: Long,
        navigationActive: Boolean,
        phoneBattery: Int,
        wallpaper: Runnable,
        navigation: Runnable
    ) {
        val currentBattery = ride.battery.takeIf { it.isFinite() }?.roundToInt()
        val heading = ride.heading.takeIf { ride.gpsTime >= 0 && it.isFinite() }
        val speedSource = ride.field("source")
        val frame = TelemetrySnapshot(
            speedKmh = ride.speed,
            maxSpeedKmh = ride.peak,
            avgSpeedKmh = ride.avg(),
            tripDistanceKm = ride.tripDistanceKm(),
            tripDurationSec = ride.tripDurationSeconds(),
            altitudeMeters = if (ride.gpsTime >= 0) ride.altitude else Double.NaN,
            headingDegrees = heading ?: 0.0,
            hasHeading = heading != null,
            hasGPSFix = ride.gpsTime >= 0,
            longitudinalG = ride.g,
            telemetrySource = when (speedSource) {
                "蓝牙车速" -> TelemetrySource.VEHICLE_BLE
                "模拟骑行" -> TelemetrySource.DEMO
                else -> TelemetrySource.GPS_IMU
            },
            vehiclePowerWatts = ride.power.takeIf { it.isFinite() },
            peakPowerWatts = ride.peakPower,
            peakRegenWatts = ride.peakRegen,
            vehicleBatteryPercent = currentBattery,
            batterySourceKind = when {
                currentBattery == null -> BatterySourceKind.NONE
                ride.demo -> BatterySourceKind.DEMO
                else -> BatterySourceKind.VEHICLE_BLE
            },
            vehicleRangeKm = ride.range.takeIf { it.isFinite() },
            bleConnected = ride.authenticated,
            batteryLevel = if (phoneBattery in 0..100) phoneBattery / 100.0 else -1.0,
            speedHistory = ride.history().asList(),
            timestampMs = now,
            isSimulated = ride.demo,
            maxScaleKmh = ride.limit.toDouble(),
            navigationActive = navigationActive,
            durationLabel = ride.field("timeLabel"),
            speedSourceLabel = speedSource,
            needleGlow = style.needleGlow?.toFloat()
        )
        val surface = drawingSurface?.apply { bind(canvas) }
            ?: AndroidDashCanvas(canvas).also { drawingSurface = it }
        val themedCanvas = DashXCanvas(surface, style, wallpaper)
        val restoreTo = canvas.save()
        try {
            when (theme) {
                "sport" -> drawCyberSportTheme(themedCanvas, power, frame)
                "trackpro" -> drawTrackProTheme(themedCanvas, power, frame)
                "daylight" -> drawDaylightCleanTheme(themedCanvas, power, frame)
                "bmwSport" -> drawMotoSportTheme(themedCanvas, power, frame)
                "hyperdrive" -> drawHyperdriveTheme(themedCanvas, power, frame)
                "blade" -> drawBladeSportTheme(themedCanvas, power, blade, frame)
                "kinetik" -> drawKinetikRaceTheme(themedCanvas, power, kinetik, frame)
                "virtualCockpit" -> drawVirtualCockpitTheme(themedCanvas, power, cockpit, frame)
                "navHUD" -> drawNavHudTheme(themedCanvas, power, fighter, frame, navigation::run)
                "warpTunnel" -> drawWarpTunnelTheme(themedCanvas, power, warp, frame)
                else -> error("未知仪表主题")
            }
        } finally {
            canvas.restoreToCount(restoreTo)
        }
    }
}

private class DashXCanvas(
    private val canvas: DashCanvas,
    private val style: ThemeResources.Style,
    private val wallpaper: Runnable
) : DashCanvas by canvas {
    override fun drawWallpaper() = wallpaper.run()

    override fun drawText(
        text: String, x: Double, y: Double, size: Double, weight: DashFontWeight,
        color: DashColor, align: DashTextAlign, monoDigits: Boolean, glowColor: DashColor?,
        skew: Double, kern: Double, strokeColor: DashColor?, strokeWidthPercent: Double
    ) {
        val slot = style.slot(x.toFloat(), y.toFloat())
        canvas.drawText(
            text, x + (slot?.dx ?: 0), y + (slot?.dy ?: 0), size, weight,
            slot?.color?.let(::slotColor) ?: color, align, monoDigits, glowColor,
            skew, kern, strokeColor, strokeWidthPercent
        )
    }

    override fun drawGradientText(
        text: String, x: Double, y: Double, size: Double, colors: List<DashColor>,
        glowColor: DashColor, skew: Double, align: DashTextAlign, kern: Double, horizontal: Boolean
    ) {
        val slot = style.slot(x.toFloat(), y.toFloat())
        canvas.drawGradientText(
            text, x + (slot?.dx ?: 0), y + (slot?.dy ?: 0), size,
            slot?.color?.let { listOf(slotColor(it)) } ?: colors, glowColor, skew, align, kern, horizontal
        )
    }

    private fun slotColor(argb: Int) =
        rgba(Color.red(argb).toDouble(), Color.green(argb).toDouble(), Color.blue(argb).toDouble())
}
