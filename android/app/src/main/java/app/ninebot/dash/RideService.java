package app.ninebot.dash;

import android.Manifest;
import android.app.*;
import android.bluetooth.*;
import android.content.*;
import android.content.pm.*;
import android.graphics.Canvas;
import android.hardware.Sensor;
import android.hardware.SensorEvent;
import android.hardware.SensorEventListener;
import android.hardware.SensorManager;
import android.location.*;
import android.os.*;
import com.zyfzsi.ninebotdash.core.telemetry.SpeedFusionEngine;
import java.util.Collections;
import java.util.IdentityHashMap;
import java.util.Set;

/** Runs projection after the UI is backgrounded. Audio playback is owned by the user's music app. */
public final class RideService extends Service {
    static final String START = "project", PAIR = "pair", STOP = "stop";
    static final String WIFI_ONLY = "wifiOnly", RECONNECT = "reconnectP2p", AUTO = "autoProject";
    static final String SWITCH_P2P = "switchP2p";
    static final String REFRESH_BATTERIES = "refreshBatteries";
    static volatile Ride ride=new Ride();
    static volatile boolean active,pairing;
    static volatile String status="未开始投屏";
    static volatile P2pLink.GroupConflict p2pConflict;
    private static volatile CastSession projectionPreview;
    private final Handler main=new Handler(Looper.getMainLooper());
    private VehicleLink vehicle;private CastSession cast;
    private AuxBatteryLink batteries;
    private LocationManager locations;private PowerManager.WakeLock lock;private int epoch;
    private String address="",name="";private boolean wants,retry;
    private boolean wifiFirst;
    private String automaticPeer = "";
    private final LocationListener gps=new LocationListener(){
        public void onLocationChanged(Location location){
            RideNavigation.get(RideService.this).locate(location);
            long stamp=location.getElapsedRealtimeNanos()/1000000;
            long now=SystemClock.elapsedRealtime();
            if(now-stamp>=Ride.GPS_SPEED_LIFETIME||!location.hasSpeed()||location.hasAccuracy()&&location.getAccuracy()>60
                ||location.hasSpeedAccuracy()&&location.getSpeedAccuracyMetersPerSecond()>3)return;
            reportGps(RideService.this,location,now);
        }
        public void onStatusChanged(String p,int s,Bundle b){} public void onProviderEnabled(String p){}public void onProviderDisabled(String p){}
    };
    @Override public void onCreate(){
        super.onCreate();NotificationManager nm=getSystemService(NotificationManager.class);
        nm.createNotificationChannel(new NotificationChannel("ride","仪表投屏",NotificationManager.IMPORTANCE_LOW));
        locations=getSystemService(LocationManager.class);
    }
    private Notification notification(String text){
        PendingIntent open=PendingIntent.getActivity(this,1,new Intent(this,MainActivity.class),PendingIntent.FLAG_IMMUTABLE);
        PendingIntent stop=PendingIntent.getService(this,2,new Intent(this,RideService.class).setAction(STOP),PendingIntent.FLAG_IMMUTABLE);
        return new Notification.Builder(this,"ride").setSmallIcon(android.R.drawable.stat_sys_data_bluetooth).setContentTitle("NinebotDashX").setContentText(text)
            .setContentIntent(open).setOngoing(true).setOnlyAlertOnce(true).addAction(new Notification.Action.Builder(null,"停止",stop).build()).build();
    }
    private void show(String message){if(message==null||message.equals(status))return;status=message;if(active||pairing)getSystemService(NotificationManager.class).notify(5,notification(message));}
    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        String action = intent == null ? null : intent.getAction();
        SharedPreferences settings = getSharedPreferences("dash", 0);
        String peer = settings.getString("p2pPeer", "");
        if (action == null || STOP.equals(action)) {
            if (STOP.equals(action) && active && !peer.isEmpty()) {
                settings.edit().putString(AutoProjectionGate.HANDLED_PEER_KEY, peer).apply();
            }
            halt();
            status = "已停止";
            stopSelf();
            return START_NOT_STICKY;
        }
        if (REFRESH_BATTERIES.equals(action)) {
            if (active && batteries != null) batteries.refresh();
            else if (!active && !pairing) stopSelf(startId);
            return START_NOT_STICKY;
        }
        if (SWITCH_P2P.equals(action)) {
            P2pLink.GroupConflict conflict = p2pConflict;
            String key = intent.getStringExtra("groupApproval");
            if (active && cast != null && key != null && conflict != null && key.equals(conflict.approvalKey())) {
                cast.approveP2pConflict(key);
                show("正在切换到所选 Wi-Fi Direct 仪表");
            }
            return START_NOT_STICKY;
        }
        if (active || pairing) {
            if (active && WIFI_ONLY.equals(action)) switchToWifiOnly();
            else if (active && RECONNECT.equals(action) && !peer.isEmpty()) {
                startManualWifiVideo();
                if (cast != null) cast.requestP2pReconnect();
            }
            return START_NOT_STICKY;
        }

        boolean pair = PAIR.equals(action);
        boolean reconnect = RECONNECT.equals(action);
        boolean auto = AUTO.equals(action);
        String requestedPeer = intent.getStringExtra("automaticPeer");
        if ((auto && (peer.isEmpty() || !peer.equalsIgnoreCase(requestedPeer)
            || !settings.getBoolean(AutoProjectionGate.ENABLED_KEY, false))) || (reconnect && peer.isEmpty())) {
            stopSelf();
            return START_NOT_STICKY;
        }
        wifiFirst = reconnect || auto || WIFI_ONLY.equals(action);
        automaticPeer = auto ? peer : "";
        String requestedAddress = intent.getStringExtra("address");
        address = !WIFI_ONLY.equals(action) && requestedAddress != null ? requestedAddress : "";
        name = intent.getStringExtra("name");
        boolean location = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED;
        try {
            int type = ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE;
            if (location && !pair) type |= ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION;
            status = pair ? "正在连接所选车辆" : "等待仪表连接";
            if (Build.VERSION.SDK_INT >= 29) startForeground(5, notification(status), type);
            else startForeground(5, notification(status));
            active = !pair;
            pairing = pair;
            wants = true;
            retry = !pair && settings.getBoolean("reconnect", true);
            ride = new Ride();
            ride.setHybrid(settings.getBoolean("hybridSpeed", true));
            epoch++;
            if (!pair) {
                if (batteries != null) batteries.close();
                batteries = new AuxBatteryLink(this, ride);
                batteries.start();
                if (!peer.isEmpty()) settings.edit().putString(AutoProjectionGate.HANDLED_PEER_KEY, peer).apply();
                lock = getSystemService(PowerManager.class).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "NinebotDashX:projection");
                lock.acquire();
                if (location) RideNavigation.get(this).compass.enable(this);
                if (location && locations.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
                    locations.requestLocationUpdates(LocationManager.GPS_PROVIDER, 500, 0, gps);
                    SpeedMotion.get(this).enable(this);
                }
                if (wifiFirst || address.isEmpty()) startVideo();
            }
            if (!address.isEmpty()) connect(pair);
            else if (pair) throw new IllegalStateException("请选择车辆");
        } catch (Exception e) {
            fail(e.getMessage());
        }
        return START_NOT_STICKY;
    }

    private void switchToWifiOnly() {
        address = "";
        disconnectVehicle();
        startManualWifiVideo();
    }

    private void startManualWifiVideo() {
        wifiFirst = true;
        automaticPeer = "";
        if (cast != null) cast.allowManualRoute();
        startVideo();
    }

    private void disconnectVehicle() {
        VehicleLink current = vehicle;
        vehicle = null;
        if (current != null) {
            try { current.close(); } catch (SecurityException ignored) {
                // Android may revoke Bluetooth permission before the current GATT closes.
            }
        }
    }

    private void connect(boolean pair){
        if (!wants || address.isEmpty()) return;
        if (wifiFirst && Build.VERSION.SDK_INT >= 31 &&
            checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED) {
            return;
        }
        final int generation=epoch;
        try{
            BluetoothDevice device=getSystemService(BluetoothManager.class).getAdapter().getRemoteDevice(address);
            vehicle=new VehicleLink(this,device,name,pair,ride,new VehicleLink.Events(){
                public void status(String s) {
                    if (wants && generation == epoch && (!wifiFirst || cast == null)) show(s);
                }
                public CastSession.StatusSample statusSample(){return wants&&generation==epoch&&cast!=null?cast.statusSample():null;}
                public void paired(){if(generation!=epoch)return;
                    getSharedPreferences("dash",0).edit().putString("address",address).putString("name",name).apply();
                    halt();RideService.status="P 键配对已确认 · "+name;stopSelf();}
                public void projection(boolean on){
                    if(!wants||generation!=epoch||address.isEmpty())return;
                    if(on)startVideo();else{ride.pause(SystemClock.elapsedRealtime());if(cast!=null)cast.enable(false);
                        if(!retry)fail("仪表已退出投屏");else show("待机 · 等待原仪表重新上电");}
                }
                public void ended(boolean canRetry, String why) {
                    if (!wants || generation != epoch || address.isEmpty()) return;
                    vehicle = null;
                    if (!wifiFirst) {
                        if (cast != null) cast.enable(false);
                        ride.pause(SystemClock.elapsedRealtime());
                        if (!retry || !canRetry) { fail(why); return; }
                        show(why + " · 等待原车重连");
                    }
                    if (retry && canRetry) {
                        main.postDelayed(() -> {
                            if (wants && generation == epoch) connect(false);
                        }, 4000);
                    }
                }
            });vehicle.start();
        } catch (Exception e) {
            disconnectVehicle();
            if (!wifiFirst) fail(e.getMessage());
        }
    }
    private void startVideo(){
        try{
            if (cast != null) {
                cast.enable(true);
                if (!ride.dashboardOnline(SystemClock.elapsedRealtime())) show("已开启投屏，等待仪表心跳");
                return;
            }
            int generation=epoch;show("已开启投屏，等待仪表 Wi-Fi 与心跳");
            cast=new CastSession(this,ride,new CastSession.Listener(){
                void post(Runnable r){main.post(()->{if(generation==epoch&&wants)r.run();});}
                public void message(String s){post(()->show(s));}
                public void heartbeat(){post(()->show("投屏中 · 已收到五寸仪表心跳"));}
                public void lost(){post(()->{if(!retry)fail("仪表心跳中断");else show("等待仪表心跳恢复");});}
                public void returned(){post(()->{if(retry&&vehicle!=null)vehicle.wake();});}
                public void p2pConflict(P2pLink.GroupConflict conflict){post(()->p2pConflict=conflict);}
            },automaticPeer);
            projectionPreview = cast;
            cast.start();
        }catch(Exception e){fail(e.getMessage());}
    }
    static boolean copyWarpProjection(Canvas destination) {
        CastSession source = projectionPreview;
        return source != null && source.copyWarpPreview(destination);
    }
    private void fail(String why){halt();status=why==null?"连接失败":why;stopSelf();}
    private void halt(){
        epoch++;wants=false;p2pConflict=null;main.removeCallbacksAndMessages(null);
        if(cast!=null){projectionPreview=null;cast.finish();cast=null;}disconnectVehicle();
        if (batteries != null) { batteries.close(); batteries = null; }
        RideNavigation.get(this).compass.disable(this);
        SpeedMotion.get(this).disable(this);
        if(locations!=null)locations.removeUpdates(gps);if(lock!=null&&lock.isHeld())lock.release();lock=null;
        ride.pause(SystemClock.elapsedRealtime());active=false;pairing=false;stopForeground(STOP_FOREGROUND_REMOVE);
    }
    public void onDestroy(){halt();super.onDestroy();}
    public IBinder onBind(Intent i){return null;}

    static void reportGps(Context owner, Location fix, long now) {
        Ride current = ride;
        long stamp = fix.getElapsedRealtimeNanos() / 1_000_000;
        double course = fix.hasBearing() ? fix.getBearing() : Double.NaN;
        double altitude = fix.hasAltitude() ? fix.getAltitude() : Double.NaN;
        if (current.gps(stamp, fix.getSpeed() * 3.6, course, altitude, now)) {
            SpeedMotion.get(owner).gps(current, fix, stamp, now);
        }
    }

    // The preview and service share one sensor subscription. Raw GPS remains the source
    // for speed arbitration and recording, even while a predicted value is on screen.
    static final class SpeedMotion implements SensorEventListener {
        static final String ENABLED_KEY = "speedMotion";
        static final String SENSITIVITY_KEY = "speedMotionLagMillis";
        private static final int SENSOR_PERIOD_US = 20_000;
        private static final long SENSOR_LIFETIME_NS = 250_000_000;
        private static SpeedMotion instance;

        enum Sensitivity {
            LIGHT("轻度", 800), STANDARD("标准", 1400), AGGRESSIVE("激进", 2000);

            final String label;
            final int lagMillis;

            Sensitivity(String label, int lagMillis) {
                this.label = label;
                this.lagMillis = lagMillis;
            }

            static Sensitivity fromPreferences(SharedPreferences prefs) {
                int lag = prefs.getInt(SENSITIVITY_KEY, STANDARD.lagMillis);
                for (Sensitivity level : values()) {
                    if (level.lagMillis == lag) return level;
                }
                return STANDARD;
            }
        }

        static synchronized SpeedMotion get(Context context) {
            if (instance == null) instance = new SpeedMotion(context.getApplicationContext());
            return instance;
        }

        private final SensorManager sensors;
        private final SpeedFusionEngine fusion = new SpeedFusionEngine();
        private final Set<Context> owners = Collections.newSetFromMap(new IdentityHashMap<>());
        private final float[] rotation = new float[9];
        private boolean enabled;
        private HandlerThread thread;
        private long startedAt, rotationAt = -1, gyroAt = -1, lastFix = -1, motionAt = -1;
        private double gyroRate;
        private Ride target;
        private Location lastLocation;

        private SpeedMotion(Context context) {
            sensors = context.getSystemService(SensorManager.class);
            SharedPreferences prefs = context.getSharedPreferences("dash", 0);
            enabled = prefs.getBoolean(ENABLED_KEY, true);
            setSensitivity(Sensitivity.fromPreferences(prefs));
        }

        synchronized void setSensitivity(Sensitivity level) {
            fusion.setGpsInternalLagSeconds(level.lagMillis / 1000.0);
        }

        synchronized void setEnabled(boolean enabled) {
            this.enabled = enabled;
            updateSensors();
        }

        synchronized void enable(Context owner) {
            if (owners.add(owner)) updateSensors();
        }

        synchronized void disable(Context owner) {
            if (owners.remove(owner)) updateSensors();
        }

        private void updateSensors() {
            if (!enabled || owners.isEmpty()) {
                stopSensors();
                return;
            }
            if (thread != null || sensors == null) return;
            Sensor orientation = sensors.getDefaultSensor(Sensor.TYPE_GAME_ROTATION_VECTOR);
            if (orientation == null) orientation = sensors.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR);
            Sensor acceleration = sensors.getDefaultSensor(Sensor.TYPE_LINEAR_ACCELERATION);
            Sensor gyro = sensors.getDefaultSensor(Sensor.TYPE_GYROSCOPE);
            if (orientation == null || acceleration == null || gyro == null) return;

            thread = new HandlerThread("DashX Speed Motion");
            thread.start();
            Handler handler = new Handler(thread.getLooper());
            startedAt = SystemClock.elapsedRealtimeNanos();
            if (!sensors.registerListener(this, orientation, SENSOR_PERIOD_US, handler)
                    || !sensors.registerListener(this, acceleration, SENSOR_PERIOD_US, handler)
                    || !sensors.registerListener(this, gyro, SENSOR_PERIOD_US, handler)) {
                stopSensors();
            }
        }

        private void stopSensors() {
            if (thread == null) return;
            sensors.unregisterListener(this);
            thread.quitSafely();
            thread = null;
            rotationAt = gyroAt = -1;
            resetFusion(null);
        }

        private void resetFusion(Ride ride) {
            if (target != null) {
                target.clearPhoneSpeedPrediction();
                target.clearBrakeAssist();
            }
            fusion.reset();
            target = ride;
            lastFix = motionAt = -1;
            lastLocation = null;
        }

        synchronized void gps(Ride ride, Location fix, long stamp, long now) {
            if (thread == null || ride != RideService.ride) return;
            if (target != ride || (lastFix >= 0 && stamp - lastFix >= Ride.GPS_SPEED_LIFETIME)) {
                resetFusion(ride);
            }
            if (stamp <= lastFix) return;
            lastFix = stamp;
            lastLocation = new Location(fix);
            anchorGps(lastLocation, now);
        }

        private void anchorGps(Location fix, long now) {
            double accuracy = fix.hasSpeedAccuracy() ? fix.getSpeedAccuracyMetersPerSecond() : 1;
            Double course = fix.hasBearing() ? (double) fix.getBearing() : null;
            double courseAccuracy = fix.hasBearingAccuracy() ? fix.getBearingAccuracyDegrees() : -1;
            fusion.ingestGPSSpeed(fix.getSpeed(), accuracy, (now - lastFix) / 1000.0,
                                  now / 1000.0, course, courseAccuracy);
        }

        @Override public synchronized void onSensorChanged(SensorEvent event) {
            long stamp = event.timestamp;
            if (thread == null || stamp < startedAt || event.values.length < 3) return;
            float x = event.values[0], y = event.values[1], z = event.values[2];
            if (!Float.isFinite(x) || !Float.isFinite(y) || !Float.isFinite(z)) return;
            switch (event.sensor.getType()) {
                case Sensor.TYPE_GAME_ROTATION_VECTOR:
                case Sensor.TYPE_ROTATION_VECTOR:
                    SensorManager.getRotationMatrixFromVector(rotation, event.values);
                    rotationAt = stamp;
                    break;
                case Sensor.TYPE_GYROSCOPE:
                    gyroRate = Math.hypot(Math.hypot(x, y), z);
                    gyroAt = stamp;
                    break;
                case Sensor.TYPE_LINEAR_ACCELERATION:
                    double ax = rotation[0] * x + rotation[1] * y + rotation[2] * z;
                    double ay = rotation[3] * x + rotation[4] * y + rotation[5] * z;
                    long now = stamp / 1_000_000;
                    if (target == null || target != RideService.ride || lastLocation == null || now < lastFix
                            || now - lastFix >= Ride.GPS_SPEED_LIFETIME
                            || !freshSensor(stamp, rotationAt) || !freshSensor(stamp, gyroAt)
                            || stamp <= motionAt || !Double.isFinite(ax) || !Double.isFinite(ay)) return;
                    if (motionAt >= 0 && stamp - motionAt >= SENSOR_LIFETIME_NS) {
                        // Resume with the current fix after stale motion rather than reusing old velocity.
                        target.clearPhoneSpeedPrediction();
                        fusion.reset();
                        anchorGps(lastLocation, now);
                    }
                    motionAt = stamp;
                    fusion.ingestHorizontalWorldAccel(ax, ay, gyroRate, stamp / 1_000_000_000.0);
                    target.predictPhoneSpeed(fusion.getSpeedKmh(), now, lastFix);
                    long deliveredAt = SystemClock.elapsedRealtime();
                    if (deliveredAt >= now && deliveredAt - now <= SENSOR_LIFETIME_NS / 1_000_000) {
                        // The fusion diagnostic is signed only after it learns the direction of travel.
                        double forwardG = fusion.getDiagnostics().getLastForwardAccelMps2() / SensorManager.GRAVITY_EARTH;
                        target.observeBraking(forwardG, gyroRate, now);
                    }
                    break;
                default:
                    break;
            }
        }

        private static boolean freshSensor(long stamp, long sample) {
            return sample >= 0 && Math.abs(stamp - sample) < SENSOR_LIFETIME_NS;
        }

        @Override public void onAccuracyChanged(Sensor sensor, int accuracy) {}
    }
}
