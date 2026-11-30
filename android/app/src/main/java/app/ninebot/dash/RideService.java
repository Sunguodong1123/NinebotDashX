package app.ninebot.dash;

import android.Manifest;
import android.app.*;
import android.bluetooth.*;
import android.content.*;
import android.content.pm.*;
import android.location.*;
import android.os.*;

/** Runs projection after the UI is backgrounded. Audio playback is owned by the user's music app. */
public final class RideService extends Service {
    static final String START="project", PAIR="pair", STOP="stop";
    static volatile Ride ride=new Ride();
    static volatile boolean active,pairing;
    static volatile String status="未开始投屏";
    private final Handler main=new Handler(Looper.getMainLooper());
    private VehicleLink vehicle;private CastSession cast;
    private LocationManager locations;private PowerManager.WakeLock lock;private int epoch;
    private String address="",name="";private boolean wants,retry;
    private final LocationListener gps=new LocationListener(){
        public void onLocationChanged(Location location){
            RideNavigation.get(RideService.this).locate(location);
            long stamp=location.getElapsedRealtimeNanos()/1000000;
            long now=SystemClock.elapsedRealtime();
            if(now-stamp>=2500||!location.hasSpeed()||location.hasAccuracy()&&location.getAccuracy()>60
                ||location.hasSpeedAccuracy()&&location.getSpeedAccuracyMetersPerSecond()>3)return;
            ride.gps(stamp,location.getSpeed()*3.6,location.hasBearing()?location.getBearing():Double.NaN,location.hasAltitude()?location.getAltitude():Double.NaN,now);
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
    @Override public int onStartCommand(Intent intent,int flags,int startId){
        if(intent==null||STOP.equals(intent.getAction())){halt();status="已停止";stopSelf();return START_NOT_STICKY;}
        if(active||pairing)return START_NOT_STICKY;
        boolean pair=PAIR.equals(intent.getAction());address=intent.getStringExtra("address");name=intent.getStringExtra("name");
        boolean location=checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION)==PackageManager.PERMISSION_GRANTED;
        try{
            int type=ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE;
            if(location&&!pair)type|=ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION;
            status=pair?"正在连接所选车辆":"等待仪表连接";
            if(Build.VERSION.SDK_INT>=29)startForeground(5,notification(status),type);else startForeground(5,notification(status));
            active=!pair;pairing=pair;wants=true;retry=!pair&&getSharedPreferences("dash",0).getBoolean("reconnect",true);
            ride=new Ride();ride.setHybrid(getSharedPreferences("dash",0).getBoolean("hybridSpeed",true));epoch++;
            if(!pair){
                lock=getSystemService(PowerManager.class).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK,"NinebotDashX:projection");lock.acquire();
                if(location)RideNavigation.get(this).compass.enable(this);
                if(location&&locations.isProviderEnabled(LocationManager.GPS_PROVIDER))locations.requestLocationUpdates(LocationManager.GPS_PROVIDER,500,0,gps);
            }
            if(address!=null&&!address.isEmpty())connect(pair);else if(!pair)startVideo();else throw new IllegalStateException("请选择车辆");
        }catch(Exception e){fail(e.getMessage());}
        return START_NOT_STICKY;
    }
    private void connect(boolean pair){
        if(!wants)return;
        final int generation=epoch;
        try{
            BluetoothDevice device=getSystemService(BluetoothManager.class).getAdapter().getRemoteDevice(address);
            vehicle=new VehicleLink(this,device,name,pair,ride,new VehicleLink.Events(){
                public void status(String s){if(wants&&generation==epoch)show(s);}
                public CastSession.StatusSample statusSample(){return wants&&generation==epoch&&cast!=null?cast.statusSample():null;}
                public void paired(){if(generation!=epoch)return;
                    getSharedPreferences("dash",0).edit().putString("address",address).putString("name",name).apply();
                    halt();RideService.status="P 键配对已确认 · "+name;stopSelf();}
                public void projection(boolean on){
                    if(!wants||generation!=epoch)return;
                    if(on)startVideo();else{PhoneMapService.end(RideService.this);ride.pause(SystemClock.elapsedRealtime());if(cast!=null)cast.enable(false);
                        if(!retry)fail("仪表已退出投屏");else show("待机 · 等待原仪表重新上电");}
                }
                public void ended(boolean canRetry,String why){
                    if(!wants||generation!=epoch)return;
                    PhoneMapService.end(RideService.this);
                    if(cast!=null)cast.enable(false);ride.pause(SystemClock.elapsedRealtime());
                    if(retry&&canRetry){show(why+" · 等待原车重连");main.postDelayed(()->{if(wants&&generation==epoch)connect(false);},4000);}
                    else fail(why);
                }
            });vehicle.start();
        }catch(Exception e){fail(e.getMessage());}
    }
    private void startVideo(){
        try{
            if(cast!=null){cast.enable(true);show("已开启投屏，等待仪表心跳");return;}
            int generation=epoch;show("已开启投屏，等待仪表 Wi-Fi 与心跳");
            cast=new CastSession(this,ride,new CastSession.Listener(){
                void post(Runnable r){main.post(()->{if(generation==epoch&&wants)r.run();});}
                public void message(String s){post(()->show(s));}
                public void heartbeat(){post(()->show("投屏中 · 已收到五寸仪表心跳"));}
                public void lost(){post(()->{PhoneMapService.end(RideService.this);if(!retry)fail("仪表心跳中断");else show("等待仪表心跳恢复");});}
                public void returned(){post(()->{if(retry&&vehicle!=null)vehicle.wake();});}
            },true);cast.start();
        }catch(Exception e){fail(e.getMessage());}
    }
    private void fail(String why){halt();status=why==null?"连接失败":why;stopSelf();}
    private void halt(){
        PhoneMapService.end(this);
        epoch++;wants=false;main.removeCallbacksAndMessages(null);
        if(cast!=null){cast.finish();cast=null;}if(vehicle!=null){vehicle.close();vehicle=null;}
        RideNavigation.get(this).compass.disable(this);
        if(locations!=null)locations.removeUpdates(gps);if(lock!=null&&lock.isHeld())lock.release();lock=null;
        ride.pause(SystemClock.elapsedRealtime());active=false;pairing=false;stopForeground(STOP_FOREGROUND_REMOVE);
    }
    public void onDestroy(){halt();super.onDestroy();}
    public IBinder onBind(Intent i){return null;}
}
