package app.ninebot.dash

import android.graphics.Canvas
import android.graphics.Color
import com.zyfzsi.ninebotdash.core.battery.BatterySourceKind
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySource
import com.zyfzsi.ninebotdash.core.telemetry.TirePressureReading
import com.zyfzsi.ninebotdash.renderer.AdaptiveTextContrast
import com.zyfzsi.ninebotdash.renderer.AndroidDashCanvas
import com.zyfzsi.ninebotdash.renderer.DashCanvas
import com.zyfzsi.ninebotdash.renderer.DashColor
import com.zyfzsi.ninebotdash.renderer.DashFontWeight
import com.zyfzsi.ninebotdash.renderer.DashRect
import com.zyfzsi.ninebotdash.renderer.DashTextAlign
import com.zyfzsi.ninebotdash.renderer.generated.PowerFXState
import com.zyfzsi.ninebotdash.renderer.generated.ReactiveThemeState
import com.zyfzsi.ninebotdash.renderer.rgba
import java.util.function.Consumer
import kotlin.math.roundToInt

/** Stateful visual effects shared by the phone preview and the physical projection renderer. */
internal class SyncedDashboardThemes {
    private val power = PowerFXState()
    private val reactive = ReactiveThemeState()
    private val storeThemes = StoreThemeRenderer()
    private var drawingSurface: AndroidDashCanvas? = null

    fun draw(
        canvas: Canvas,
        ride: Ride,
        theme: String,
        style: ThemeResources.Style,
        now: Long,
        navigationActive: Boolean,
        phoneBattery: Int,
        powerDisplay: LivePowerDisplay,
        nos: DashboardNOS,
        nosStrength: Double,
        wallpaperVisible: Boolean,
        hasNOSWallpaper: Boolean,
        adaptiveText: AdaptiveTextContrast?,
        wallpaper: Runnable,
        navigation: Consumer<DashRect>,
        storeTheme: ThemeStore.Theme?
    ) {
        val currentBattery = ride.battery.takeIf { it.isFinite() }?.roundToInt()
        val heading = ride.heading.takeIf { ride.gpsTime >= 0 && it.isFinite() }
        val speedSource = ride.field("source")
        val nosGlowIntensity = ride.nosGlowIntensity(now)
        val nosReleaseStart = ride.nosReleaseStart(now)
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
            powerDisplay = powerDisplay,
            powerScaleOverride = if (theme == "virtualCockpit") {
                powerDisplay.driveWatts.toDouble()
            } else null,
            peakPowerWatts = ride.peakPower,
            peakRegenWatts = ride.peakRegen,
            vehicleBatteryPercent = currentBattery,
            vehicleBatteryVoltage = ride.batteryVoltage.takeIf(Double::isFinite),
            batterySourceKind = when {
                currentBattery == null -> BatterySourceKind.NONE
                ride.demo -> BatterySourceKind.DEMO
                ride.batterySource == Ride.BatterySource.VEHICLE -> BatterySourceKind.VEHICLE_BLE
                ride.batterySource == Ride.BatterySource.ANT -> BatterySourceKind.SMART_BMS
                ride.batterySource == Ride.BatterySource.XIAOHA -> BatterySourceKind.XIAOHA_BLE
                else -> BatterySourceKind.NONE
            },
            vehicleRangeKm = ride.range.takeIf { it.isFinite() },
            bleConnected = ride.authenticated,
            batteryLevel = if (phoneBattery in 0..100) phoneBattery / 100.0 else -1.0,
            speedHistory = ride.history().asList(),
            timestampMs = now,
            isSimulated = ride.demo,
            maxScaleKmh = ride.limit.toDouble(),
            navigationActive = navigationActive,
            usesVehicleTripDistance = ride.usesVehicleTripDistance(),
            durationLabel = ride.field("timeLabel"),
            speedSourceLabel = speedSource,
            needleGlow = style.needleGlow?.toFloat(),
            tirePressure = TirePressureReading(
                frontPressureBar = ride.tires?.frontPressure?.takeIf(Double::isFinite),
                frontTemperatureC = ride.tires?.frontTemperature?.takeIf(Double::isFinite),
                rearPressureBar = ride.tires?.rearPressure?.takeIf(Double::isFinite),
                rearTemperatureC = ride.tires?.rearTemperature?.takeIf(Double::isFinite)
            ),
            nosPercent = ride.nosPercent(now),
            nosReleasing = nosReleaseStart >= 0,
            nosGlowIntensity = nosGlowIntensity * nosStrength
        )
        val surface = drawingSurface ?: AndroidDashCanvas(canvas).also { drawingSurface = it }
        surface.bind(canvas, wallpaperVisible, adaptiveText)
        val usesCenterNOSGlow = nosReleaseStart >= 0 && !hasNOSWallpaper && nosStrength > 0.0
        val themedCanvas = DashXCanvas(surface, canvas, style, wallpaper, navigation, usesCenterNOSGlow) {
            nos.drawBackdrop(canvas, now, nosReleaseStart, nosGlowIntensity, nosStrength,
                theme == "daylight", hasNOSWallpaper)
        }
        val restoreTo = canvas.save()
        try {
            if (storeTheme != null) {
                storeThemes.draw(theme, storeTheme, themedCanvas, canvas, surface, frame, power, reactive, hasNOSWallpaper)
            } else {
                GeneratedDashboardThemeRegistry.draw(theme, themedCanvas, power, reactive, frame)
            }
        } finally {
            canvas.restoreToCount(restoreTo)
        }
    }
}

private class DashXCanvas(
    private val canvas: DashCanvas,
    private val surface: Canvas,
    private val style: ThemeResources.Style,
    private val wallpaper: Runnable,
    private val navigation: Consumer<DashRect>,
    override val usesCenterNOSGlow: Boolean,
    private val nosBackdrop: () -> Unit
) : DashCanvas by canvas {
    override fun drawWallpaper() = wallpaper.run()

    override fun drawNOSBackdrop() = nosBackdrop()

    override fun drawNavigationViewport(bounds: DashRect, alpha: Double) {
        if (alpha >= 0.99) {
            navigation.accept(bounds)
            return
        }
        val saved = surface.saveLayerAlpha(
            bounds.minX.toFloat(), bounds.minY.toFloat(), bounds.maxX.toFloat(), bounds.maxY.toFloat(),
            (alpha.coerceIn(0.0, 1.0) * 255).roundToInt()
        )
        try {
            navigation.accept(bounds)
        } finally {
            surface.restoreToCount(saved)
        }
    }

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
