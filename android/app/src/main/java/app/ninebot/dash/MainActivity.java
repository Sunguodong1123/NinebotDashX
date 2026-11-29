package app.ninebot.dash;

import android.Manifest;
import android.app.*;
import android.content.*;
import android.content.pm.*;
import android.graphics.*;
import android.location.*;
import android.net.Uri;
import android.os.*;
import android.view.*;
import android.widget.*;
import java.util.*;

public final class MainActivity extends Activity {
    private SharedPreferences prefs;private LinearLayout root;private Preview preview;private TextView status,chosen,speedSource;private Button start;private Switch demo;
    HomeUpdateBanner updateBanner;
    private Spinner themePicker;
    private boolean wantsNavigationGPS;
    private final LocationListener navigationGPS=new LocationListener(){
        public void onLocationChanged(Location l){RideNavigation.get(MainActivity.this).locate(l);}
        public void onStatusChanged(String p,int s,Bundle b){} public void onProviderEnabled(String p){} public void onProviderDisabled(String p){}
    };
    private void startNavigationGPS(){
        if(!wantsNavigationGPS||checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION)!=PackageManager.PERMISSION_GRANTED)return;
        LocationManager lm=getSystemService(LocationManager.class);
        if(lm.isProviderEnabled(LocationManager.GPS_PROVIDER))lm.requestLocationUpdates(LocationManager.GPS_PROVIDER,750,0,navigationGPS);
    }
    void syncNavigationTheme(){
        int wanted=prefs.getInt("theme",3);
        if(themePicker!=null && themePicker.getSelectedItemPosition()!=wanted)themePicker.setSelection(wanted);
    }
    private VehiclePicker picker;private Runnable pending;private boolean visible;private int wallTheme;
    private final Handler ui=new Handler(Looper.getMainLooper());
    private final Runnable tick=new Runnable(){public void run(){if(!visible)return;
        String label=RideService.status;if(!label.contentEquals(status.getText()))status.setText(label);
        boolean busy=RideService.active||RideService.pairing;String action=busy?"停止当前连接":"开始投屏到九号 5 寸仪表";if(!action.contentEquals(start.getText()))start.setText(action);
        if(busy&&demo.isChecked())demo.setChecked(false);
        String vehicle=prefs.getString("name","尚未选择车辆");if(!vehicle.contentEquals(chosen.getText()))chosen.setText(vehicle);
        String source="当前来源 · "+(demo.isChecked()?"模拟骑行":RideService.ride.speedSourceAt(SystemClock.elapsedRealtime()));
        if(!source.contentEquals(speedSource.getText()))speedSource.setText(source);
        if(RideNavigation.get(MainActivity.this).destination!=null && themePicker!=null && prefs.getInt("theme",3)==RideNavigation.THEME)syncNavigationTheme();
        preview.requestFrame();ui.postDelayed(this,125);
    }};
    int dp(int v){return Math.round(v*getResources().getDisplayMetrics().density);}
    TextView label(String value,int size){TextView v=new TextView(this);v.setText(value);v.setTextSize(size);v.setTextColor(0xffe5eff8);v.setPadding(0,dp(12),0,dp(5));root.addView(v);return v;}
    Button button(String title,View.OnClickListener action){Button b=new Button(this);b.setText(title);b.setAllCaps(false);b.setOnClickListener(action);root.addView(b);return b;}
    Switch option(String title,String key,boolean value){Switch s=new Switch(this);s.setText(title);s.setChecked(prefs.getBoolean(key,value));s.setPadding(0,dp(9),0,dp(9));root.addView(s);s.setOnCheckedChangeListener((btn,on)->prefs.edit().putBoolean(key,on).apply());return s;}
    public void onCreate(Bundle state){super.onCreate(state);prefs=getSharedPreferences("dash",0);if(state!=null)wallTheme=state.getInt("wallTheme",0);
        ScrollView scroll=new ScrollView(this);scroll.setBackgroundColor(0xff0b111b);root=new LinearLayout(this);root.setOrientation(LinearLayout.VERTICAL);root.setPadding(dp(16),dp(10),dp(16),dp(32));scroll.addView(root);setContentView(scroll);
        label("NinebotDashX",27);updateBanner=new HomeUpdateBanner(this);root.addView(updateBanner);label("五寸仪表实时预览",17);
        preview=new Preview();root.addView(preview);
        demo=new Switch(this);demo.setText("模拟骑行");root.addView(demo);demo.setOnCheckedChangeListener((b,on)->{if(on&&(RideService.active||RideService.pairing)){b.setChecked(false);toast("请先停止实车连接");}});
        status=label(RideService.status,15);
        start=button("开始投屏到九号 5 寸仪表",v->{if(RideService.active||RideService.pairing){startService(new Intent(this,RideService.class).setAction(RideService.STOP));return;}
            String address=prefs.getString("address","");
            if(address.isEmpty()){
                new AlertDialog.Builder(this).setTitle("选择投屏方式").setItems(new String[]{"配对自己的九号车辆","已用九号出行开启投屏，直接连仪表 Wi-Fi"},(d,i)->{if(i==0)choose();else check(false,()->launch(false,"",""));}).show();
            }else check(true,()->launch(false,address,prefs.getString("name","")));
        });start.setBackgroundTintList(android.content.res.ColorStateList.valueOf(0xff43c8e9));start.setTextColor(0xff061420);
        label("车辆蓝牙连接",18);chosen=label("",14);button("选择车辆 / P 键配对",v->choose());
        button("连接仪表 Wi-Fi",v->startActivity(new Intent(android.provider.Settings.ACTION_WIFI_SETTINGS)));
        button("高德骑行导航",v->check(false,()->{
            wantsNavigationGPS=true;startNavigationGPS();new NavigationDialog(this);
        }));
        label("仪表主题",18);
        Spinner themes=new Spinner(this);themePicker=themes;ArrayAdapter<String> themesAdapter=new ArrayAdapter<>(this,android.R.layout.simple_spinner_dropdown_item,Dashboard.NAMES);themes.setAdapter(themesAdapter);root.addView(themes);themes.setSelection(prefs.getInt("theme",3));
        themes.setOnItemSelectedListener(listener(i->prefs.edit().putInt("theme",i).apply()));
        label("测速模式",16);
        Spinner speedMode=new Spinner(this);
        speedMode.setAdapter(new ArrayAdapter<>(this,android.R.layout.simple_spinner_dropdown_item,new String[]{"仅 GPS","蓝牙＋GPS"}));
        root.addView(speedMode);
        speedMode.setSelection(prefs.getBoolean("hybridSpeed",true)?1:0);
        speedMode.setOnItemSelectedListener(listener(i->{
            boolean hybrid=i==1;
            prefs.edit().putBoolean("hybridSpeed",hybrid).apply();
            RideService.ride.setHybrid(hybrid);
        }));
        speedSource=label("",14);
        label("速度表最高刻度",16);String[] limits=new String[Dashboard.LIMITS.length];int current=0;
        for(int i=0;i<limits.length;i++){limits[i]=Dashboard.LIMITS[i]+" km/h";if(prefs.getInt("scale",80)==Dashboard.LIMITS[i])current=i;}
        Spinner scale=new Spinner(this);scale.setAdapter(new ArrayAdapter<>(this,android.R.layout.simple_spinner_dropdown_item,limits));root.addView(scale);scale.setSelection(current);scale.setOnItemSelectedListener(listener(i->prefs.edit().putInt("scale",Dashboard.LIMITS[i]).apply()));
        button("为当前主题选择照片或 GIF",v->{wallTheme=prefs.getInt("theme",3);Intent i=new Intent(Intent.ACTION_OPEN_DOCUMENT).setType("image/*").addCategory(Intent.CATEGORY_OPENABLE);startActivityForResult(i,8);});
        button("恢复当前主题默认壁纸",v->prefs.edit().remove("wall."+Dashboard.IDS[prefs.getInt("theme",3)]).apply());
        option("精准续航通道（按车型支持）","precise",false).setOnCheckedChangeListener((b,on)->{prefs.edit().putBoolean("precise",on).apply();synchronized(RideService.ride){RideService.ride.rangeAt=-1;}});
        option("仪表重新上电后重投","reconnect",true);
        label("应用更新",18);
        button("检查更新",v->ReleaseUpdates.check(this,(Button)v));
    }
    private interface Choice {void select(int value);}
    private AdapterView.OnItemSelectedListener listener(Choice cb){return new AdapterView.OnItemSelectedListener(){
        public void onNothingSelected(AdapterView<?> p){}public void onItemSelected(AdapterView<?> p,View v,int i,long id){cb.select(i);}
    };}
    private void choose(){
        if(RideService.active||RideService.pairing){toast("请先停止当前连接");return;}
        check(true,()->{picker=new VehiclePicker(this,(d,n)->new AlertDialog.Builder(this).setTitle("配对 "+n).setMessage("保持车辆上电。看到「车机已就绪」后短按车上的 P 键，确认本机配对。")
                .setPositiveButton("建立配对",(dlg,i)->launch(true,d.getAddress(),n)).setNegativeButton("取消",null).show());picker.show();});
    }
    private void launch(boolean pairing,String addr,String name){demo.setChecked(false);startForegroundService(new Intent(this,RideService.class)
        .setAction(pairing?RideService.PAIR:RideService.START).putExtra("address",addr).putExtra("name",name));}
    private void check(boolean bluetooth,Runnable next){
        ArrayList<String> missing=new ArrayList<>();
        if(bluetooth&&Build.VERSION.SDK_INT>=31)for(String p:new String[]{Manifest.permission.BLUETOOTH_SCAN,Manifest.permission.BLUETOOTH_CONNECT})if(checkSelfPermission(p)!=PackageManager.PERMISSION_GRANTED)missing.add(p);
        if(checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION)!=PackageManager.PERMISSION_GRANTED){missing.add(Manifest.permission.ACCESS_FINE_LOCATION);missing.add(Manifest.permission.ACCESS_COARSE_LOCATION);}
        if(missing.isEmpty()){next.run();return;}pending=next;requestPermissions(missing.toArray(new String[0]),7);
    }
    public void onRequestPermissionsResult(int request,String[] names,int[] grants){super.onRequestPermissionsResult(request,names,grants);if(request!=7)return;
        Runnable action=pending;pending=null;for(int result:grants)if(result!=PackageManager.PERMISSION_GRANTED){toast("车辆扫描需要附近设备权限，GPS 车速需要精确位置权限");return;}if(action!=null&&grants.length>0)action.run();}
    protected void onActivityResult(int req,int result,Intent data){super.onActivityResult(req,result,data);if(req!=8||result!=RESULT_OK||data==null||data.getData()==null)return;
        Uri uri=data.getData();try{getContentResolver().takePersistableUriPermission(uri,Intent.FLAG_GRANT_READ_URI_PERMISSION);prefs.edit().putString("wall."+Dashboard.IDS[wallTheme],uri.toString()).apply();}
        catch(SecurityException e){toast("无法保存此图片的读取权限");}}
    protected void onSaveInstanceState(Bundle out){super.onSaveInstanceState(out);out.putInt("wallTheme",wallTheme);}
    void toast(String text){Toast.makeText(this,text,Toast.LENGTH_LONG).show();}
    protected void onResume(){super.onResume();visible=true;updateBanner.check();wantsNavigationGPS|=RideNavigation.get(this).destination!=null;startNavigationGPS();ui.post(tick);}
    protected void onPause(){super.onPause();visible=false;getSystemService(LocationManager.class).removeUpdates(navigationGPS);ui.removeCallbacks(tick);}
    protected void onDestroy(){preview.worker.shutdown();if(picker!=null)picker.dismiss();super.onDestroy();}
    final class Preview extends View {
        final java.util.concurrent.ExecutorService worker=java.util.concurrent.Executors.newSingleThreadExecutor();
        final Dashboard dash=new Dashboard(MainActivity.this);
        final Paint paint=new Paint(Paint.FILTER_BITMAP_FLAG);
        final Rect visibleArea=new Rect(), destination=new Rect();
        Bitmap front, spare;
        boolean busy;
        String error;
        Preview(){
            super(MainActivity.this);
            // Composite a cached frame. Drawing into a software layer also isolates the
            // two reusable bitmaps from deferred reads by the hardware compositor.
            setLayerType(View.LAYER_TYPE_SOFTWARE,null);
        }
        protected void onMeasure(int width,int height){int w=MeasureSpec.getSize(width);setMeasuredDimension(w,Math.max(1,w*480/848));}
        void requestFrame(){
            if(busy || !isShown() || !getLocalVisibleRect(visibleArea))return;
            long now=SystemClock.elapsedRealtime();
            int limit=prefs.getInt("scale",80);String id=Dashboard.IDS[prefs.getInt("theme",3)];
            String wallpaper=prefs.getString("wall."+id,"");
            Ride ride=demo.isChecked()?Ride.demo(now,limit):RideService.ride.snapshot(now,limit);
            Bitmap next=spare;spare=null;busy=true;
            worker.execute(()->{
                Bitmap frame=next!=null?next:Bitmap.createBitmap(848,480,Bitmap.Config.ARGB_8888);
                String problem=null;
                try{dash.draw(new Canvas(frame),ride,id,wallpaper,now);}
                catch(Exception e){problem=e.getMessage()==null?"资源加载失败":e.getMessage();}
                String result=problem;
                ui.post(()->{
                    busy=false;
                    if(isDestroyed())return;
                    if(result==null){spare=front;front=frame;}else spare=frame;
                    error=result;invalidate();
                });
            });
        }
        protected void onDraw(Canvas c){
            if(front!=null){
                destination.set(0,0,getWidth(),getHeight());
                c.drawBitmap(front,null,destination,paint);
            }else if(error!=null){
                paint.setColor(0xffeeeeee);paint.setTextSize(dp(14));c.drawText(error,8,getHeight()/2f,paint);
            }
        }
    }
}
