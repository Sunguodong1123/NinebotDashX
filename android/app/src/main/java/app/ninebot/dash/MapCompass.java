package app.ninebot.dash;

import android.content.Context;
import android.hardware.GeomagneticField;
import android.hardware.Sensor;
import android.hardware.SensorEvent;
import android.hardware.SensorEventListener;
import android.hardware.SensorManager;
import android.location.Location;
import android.os.SystemClock;
import android.view.Surface;
import android.view.WindowManager;
import java.util.HashSet;

/** The preview and the projection service share one compass while either one uses location. */
final class MapCompass implements SensorEventListener {
    private final SensorManager sensors;
    private final WindowManager windows;
    private final HashSet<Context> owners = new HashSet<>();
    private final float[] matrix = new float[9], oriented = new float[9], angles = new float[3];
    private Location fieldOrigin;
    private float declination;
    private boolean enabled=true;
    private volatile float heading = Float.NaN;
    private volatile long measuredAt;

    MapCompass(Context context) {
        sensors = context.getSystemService(SensorManager.class);
        windows = context.getSystemService(WindowManager.class);
    }
    void setEnabled(boolean enabled) {
        if (this.enabled==enabled) return;
        this.enabled=enabled;
        if (owners.isEmpty()) return;
        if (enabled) start(); else stop();
    }
    void enable(Context owner) {
        if (owners.add(owner) && owners.size()==1 && enabled) start();
    }
    void disable(Context owner) {
        if (owners.remove(owner) && owners.isEmpty() && enabled) stop();
    }
    private void start() {
        if (sensors!=null) {
            Sensor sensor=sensors.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR);
            if (sensor!=null) sensors.registerListener(this,sensor,SensorManager.SENSOR_DELAY_UI);
        }
    }
    private void stop() {
        if (sensors!=null) sensors.unregisterListener(this);
        heading=Float.NaN;
    }
    void location(Location fix) {
        if (fieldOrigin != null && fieldOrigin.distanceTo(fix) < 5000
                && Math.abs(fix.getTime()-fieldOrigin.getTime()) < 86400000L) return;
        declination = new GeomagneticField((float)fix.getLatitude(), (float)fix.getLongitude(),
                (float)fix.getAltitude(), fix.getTime()).getDeclination();
        fieldOrigin = new Location(fix);
    }
    float degrees() {
        return SystemClock.elapsedRealtime()-measuredAt <= 12000 ? heading : Float.NaN;
    }
    @Override public void onSensorChanged(SensorEvent e) {
        if (e.accuracy == SensorManager.SENSOR_STATUS_UNRELIABLE) { heading=Float.NaN; return; }
        SensorManager.getRotationMatrixFromVector(matrix, e.values);
        int x=SensorManager.AXIS_X, y=SensorManager.AXIS_Y;
        switch (windows.getDefaultDisplay().getRotation()) {
            case Surface.ROTATION_90: x=SensorManager.AXIS_Y; y=SensorManager.AXIS_MINUS_X; break;
            case Surface.ROTATION_180: x=SensorManager.AXIS_MINUS_X; y=SensorManager.AXIS_MINUS_Y; break;
            case Surface.ROTATION_270: x=SensorManager.AXIS_MINUS_Y; y=SensorManager.AXIS_X; break;
            default: break;
        }
        if (!SensorManager.remapCoordinateSystem(matrix,x,y,oriented)) return;
        SensorManager.getOrientation(oriented,angles);
        heading = ((float)Math.toDegrees(angles[0])+declination+360f)%360f;
        measuredAt = e.timestamp/1000000L;
    }
    @Override public void onAccuracyChanged(Sensor sensor, int accuracy) {}
}
