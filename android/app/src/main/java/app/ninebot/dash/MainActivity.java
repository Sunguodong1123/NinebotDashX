package app.ninebot.dash;

import android.Manifest;
import android.app.*;
import android.content.*;
import android.content.pm.*;
import android.graphics.*;
import android.location.*;
import android.net.Uri;
import android.os.*;
import android.text.InputType;
import android.view.*;
import android.widget.*;
import java.util.*;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public final class MainActivity extends Activity {
    private static final int WALLPAPER_REQUEST = 8;
    private SharedPreferences prefs;private LinearLayout root;private Preview preview;private TextView status,chosen,speedSource;private Button start;private Switch demo;
    HomeUpdateBanner updateBanner;
    CarMapAction carMap;
    private CruiseMapPage cruisePage;
    private Ride.AccelerationDisplayFilter demoAcceleration = new Ride.AccelerationDisplayFilter();
    private long demoStartedAt;
    private LinearLayout page;
    private TextView navLine,navTitle;
    private TextView batterySummary;
    private AuxBatteryLink previewBatteries;
    private Ride batteryRide;
    private long nextBatteryRefresh;
    private Button navAction,endNav;
    private Button[] themeButtons;
    private int selectedTheme = Integer.MIN_VALUE;
    private Button themeStoreButton;
    void startNavigationLocation(){
        RideNavigation nav=RideNavigation.get(this);
        if(!nav.enabled())return;
        check(false,()->{if(nav.enabled()){wantsNavigationGPS=true;startNavigationGPS();}});
    }
    private void openNavigation(){
        RideNavigation nav=RideNavigation.get(this);
        if(!nav.enabled())return;
        new NavigationDialog(this);
        if(nav.hasKey()||nav.car())startNavigationLocation();
    }
    private void setNavigationEnabled(boolean enabled){
        RideNavigation nav=RideNavigation.get(this);
        nav.setEnabled(enabled);
        cruisePage.active=enabled&&visible;
        if(!enabled)LocalCarLifeService.end(this);
        else if(Dashboard.selectedUsesMap(this, prefs)){
            wantsNavigationGPS=true;
            startNavigationGPS();
        }
        updateNav();
        preview.requestFrame();
    }
    private android.graphics.drawable.GradientDrawable rounded(int color,int radius){
        android.graphics.drawable.GradientDrawable d=new android.graphics.drawable.GradientDrawable();d.setColor(color);d.setCornerRadius(dp(radius));return d;
    }
    private void card(){
        root=new LinearLayout(this);root.setOrientation(LinearLayout.VERTICAL);root.setPadding(dp(14),dp(9),dp(14),dp(14));
        root.setBackground(rounded(0xff161b25,18));LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-1,-2);lp.bottomMargin=dp(16);page.addView(root,lp);
    }
    private void updateNav(){
        RideNavigation nav=RideNavigation.get(this);
        boolean enabled=nav.enabled();
        navTitle.setVisibility(enabled?View.VISIBLE:View.GONE);
        navLine.setVisibility(enabled?View.VISIBLE:View.GONE);
        navAction.setVisibility(enabled?View.VISIBLE:View.GONE);
        if(!enabled){
            endNav.setVisibility(View.GONE);
            return;
        }
        boolean active=nav.destination!=null;
        String summary=nav.car()?"自由巡航 · "+nav.basemapDescription():active?"目的地："+nav.destination.optString("name")+"\n"+nav.summary():nav.hasKey()?"已就绪 · 点击搜索目的地开始骑行导航":"未配置"+nav.provider.label+" "+nav.provider.credential+" · 点击配置";
        String title=nav.car()?nav.provider.label+"汽车导航　汽车":nav.provider.label+"骑行导航　"+(nav.prefs.getBoolean("nav.bike",false)?"自行车":"电动车");
        if(nav.car() && LocalCarLifeService.running()) summary="本机 CarLife · 在手机上操作";
        if(!title.contentEquals(navTitle.getText()))navTitle.setText(title);
        if(!summary.contentEquals(navLine.getText()))navLine.setText(summary);
        String action=nav.car()?"设目的地":active?"换地点":nav.hasKey()?"设目的地":"去配置";
        if(!action.contentEquals(navAction.getText()))navAction.setText(action);
        endNav.setVisibility(active?View.VISIBLE:View.GONE);
    }
    private boolean wantsNavigationGPS;
    private final LocationListener navigationGPS=new LocationListener(){
        public void onLocationChanged(Location l){
            RideNavigation.get(MainActivity.this).locate(l);
            if(!RideService.active && l.hasSpeed() && l.hasAccuracy() && l.getAccuracy()<=40){
                RideService.reportGps(MainActivity.this,l,SystemClock.elapsedRealtime());
            }
        }
        public void onStatusChanged(String p,int s,Bundle b){} public void onProviderEnabled(String p){} public void onProviderDisabled(String p){}
    };
    private void startNavigationGPS(){
        if(!wantsNavigationGPS||checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION)!=PackageManager.PERMISSION_GRANTED)return;
        RideNavigation.get(this).compass.enable(this);
        LocationManager lm=getSystemService(LocationManager.class);
        if(lm.isProviderEnabled(LocationManager.GPS_PROVIDER)){
            lm.requestLocationUpdates(LocationManager.GPS_PROVIDER,750,0,navigationGPS);
            RideService.SpeedMotion.get(this).enable(this);
        }
    }
    void syncNavigationTheme(){
        if (themeButtons == null) return;
        ThemeStore.Installed storeTheme = Dashboard.selectedStoreTheme(this, prefs);
        int wanted = storeTheme == null ? Dashboard.builtInIndex(prefs) : -1;
        String storeTitle = storeTheme == null ? "主题商店" : "主题商店 · " + storeTheme.getEntry().getTitle();
        if (!storeTitle.contentEquals(themeStoreButton.getText())) themeStoreButton.setText(storeTitle);
        if (wanted == selectedTheme) return;
        for(int i=0;i<themeButtons.length;i++){
            themeButtons[i].setBackground(rounded(i==wanted?0xff1c4658:0xff232832,11));
            themeButtons[i].setTextColor(i==wanted?0xff37ceef:0xffeeeeee);
        }
        selectedTheme=wanted;
    }
    private VehiclePicker picker;
    private P2pPicker p2pPicker;
    private Button wifiMode, reconnectWifi, switchWifiGroup, directWifiCast;
    private Spinner projectionFrameRate;
    private Runnable pending;
    private boolean visible;
    private final ExecutorService autoProjectionWorker = Executors.newSingleThreadExecutor();
    private P2pLink autoProjectionLink;
    private boolean autoProjectionProbeRunning;
    private int autoProjectionGeneration;
    private long autoProjectionRetryAt;
    private String wallTheme;
    private boolean wallNOS;
    private final Handler ui=new Handler(Looper.getMainLooper());
    private final Runnable tick=new Runnable(){public void run(){if(!visible)return;
        String label=RideService.status;if(!label.contentEquals(status.getText()))status.setText(label);
        boolean busy=RideService.active||RideService.pairing;String action=busy?"停止当前连接":"开始投屏到九号 5 寸仪表";if(!action.contentEquals(start.getText()))start.setText(action);
        if(busy&&demo.isChecked())demo.setChecked(false);
        directWifiCast.setEnabled(!RideService.pairing);
        projectionFrameRate.setEnabled(!busy);
        P2pLink.GroupConflict conflict = RideService.p2pConflict;
        switchWifiGroup.setVisibility(conflict != null && conflict.approvalKey() != null ? View.VISIBLE : View.GONE);
        String vehicle=prefs.getString("name","尚未选择车辆");if(!vehicle.contentEquals(chosen.getText()))chosen.setText(vehicle);
        String source="当前来源 · "+(demo.isChecked()?"模拟骑行":RideService.ride.speedSourceAt(SystemClock.elapsedRealtime()));
        if(!source.contentEquals(speedSource.getText()))speedSource.setText(source);
        updateNav();syncNavigationTheme();
        long now = SystemClock.elapsedRealtime();
        if (now >= nextBatteryRefresh) {
            nextBatteryRefresh = now + 1000;
            syncPreviewBatteries();
            updateBatterySummary(now);
        }
        String theme = Dashboard.selectedId(MainActivity.this, prefs);
        boolean warpTunnel = Dashboard.WARP_TUNNEL.equals(theme);
        preview.setWarpAnimation(warpTunnel);
        if (!warpTunnel) preview.requestFrame();
        ThemeStore.Installed storeTheme = Dashboard.selectedStoreTheme(MainActivity.this, prefs);
        String nativeRenderer = storeTheme == null ? null : storeTheme.getNativeRendererId();
        boolean animatedTheme = storeTheme != null && nativeRenderer == null
            ? storeTheme.getTheme().isAnimated()
            : GeneratedDashboardThemeRegistry.isContinuousDynamic(nativeRenderer == null ? theme : nativeRenderer);
        boolean animatedPreview=demo.isChecked()||RideService.active
            || animatedTheme
            || MotionWallpaper.ORDINARY.isAnimating(prefs.getString(WallpaperMedia.preferenceKey(theme, false), ""));
        ui.postDelayed(this,!warpTunnel && animatedPreview?66:125);
    }};
    int dp(int v){return Math.round(v*getResources().getDisplayMetrics().density);}
    TextView label(String value,int size){TextView v=new TextView(this);v.setText(value);v.setTextSize(size);v.setTextColor(0xffe5eff8);v.setPadding(0,dp(12),0,dp(5));root.addView(v);return v;}
    Button button(String title,View.OnClickListener action){Button b=new Button(this);b.setText(title);b.setAllCaps(false);b.setOnClickListener(action);root.addView(b);return b;}
    Switch option(String title,String key,boolean value){Switch s=new Switch(this);s.setText(title);s.setChecked(prefs.getBoolean(key,value));s.setPadding(0,dp(9),0,dp(9));root.addView(s);s.setOnCheckedChangeListener((btn,on)->prefs.edit().putBoolean(key,on).apply());return s;}
    public void onCreate(Bundle state){super.onCreate(state);prefs=getSharedPreferences("dash",0);if(state!=null){
        wallTheme=state.getString("wallThemeId");
        wallNOS=state.getBoolean("wallNOS",false);
    }
        ScrollView scroll=new ScrollView(this);scroll.setBackgroundColor(0xff0b111b);root=new LinearLayout(this);root.setOrientation(LinearLayout.VERTICAL);root.setPadding(dp(16),dp(10),dp(16),dp(32));scroll.addView(root);
        FrameLayout stack = new FrameLayout(this);
        FrameLayout webHost = new FrameLayout(this);
        int densityWidth = dp(360), densityHeight = dp(356);
        stack.addView(webHost, new FrameLayout.LayoutParams(densityWidth, densityHeight));
        webHost.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS);
        stack.addView(scroll);
        setContentView(stack);
        cruisePage = new CruiseMapPage(webHost);
        RideNavigation.get(this).webPage = cruisePage;
        page=root;
        TextView title=label("NinebotDashX",22);title.setGravity(Gravity.CENTER);title.setTypeface(Typeface.DEFAULT_BOLD);title.setPadding(0,dp(12),0,dp(20));
        updateBanner=new HomeUpdateBanner(this);page.addView(updateBanner);
        card();LinearLayout header=new LinearLayout(this);header.setGravity(Gravity.CENTER_VERTICAL);root.addView(header);
        TextView heading=new TextView(this);heading.setText("仪表实时预览");heading.setTextSize(17);heading.setTypeface(Typeface.DEFAULT_BOLD);
        header.addView(heading,new LinearLayout.LayoutParams(0,-2,1));
        demo=new Switch(this);demo.setText("5 寸 · 模拟骑行");header.addView(demo);
        demo.setOnCheckedChangeListener((button, enabled) -> {
            if (enabled && (RideService.active || RideService.pairing)) {
                button.setChecked(false);
                toast("请先停止实车连接");
                return;
            }
            demoAcceleration = new Ride.AccelerationDisplayFilter();
            demoStartedAt = enabled ? SystemClock.elapsedRealtime() : 0;
        });
        preview=new Preview();preview.setBackground(rounded(0xff000000,13));preview.setClipToOutline(true);root.addView(preview);
        card();
        status=label(RideService.status,15);
        start=button("开始投屏到九号 5 寸仪表",v->{if(RideService.active||RideService.pairing){startService(new Intent(this,RideService.class).setAction(RideService.STOP));return;}
            String address=prefs.getString("address","");
            if(address.isEmpty()){
                new AlertDialog.Builder(this).setTitle("选择投屏方式").setItems(new String[]{"配对自己的九号车辆","已用九号出行开启投屏，直接连仪表 Wi-Fi"},(d,i)->{if(i==0)choose();else startWifiOnly();}).show();
            }else checkProjection(true,()->launch(false,address,prefs.getString("name","")));
        });start.setBackgroundTintList(android.content.res.ColorStateList.valueOf(0xff43c8e9));start.setTextColor(0xff061420);
        directWifiCast = button("直接用仪表 Wi-Fi 投屏", v -> new AlertDialog.Builder(this)
            .setTitle("直接用仪表 Wi-Fi 投屏")
            .setMessage("先在车机或九号出行开启投屏，并连接仪表热点或选好 Wi-Fi Direct 仪表。此方式使用手机定位测速。")
            .setPositiveButton("开始投屏", (dialog, which) -> startWifiOnly())
            .setNegativeButton("取消", null).show());
        card();navTitle=label("导航",17);
        option("启用导航",RideNavigation.ENABLED_KEY,true).setOnCheckedChangeListener((b,on)->setNavigationEnabled(on));
        navLine=label("",13);navAction=button("设目的地",v->openNavigation());
        endNav=button("结束导航",v->RideNavigation.get(this).stop());endNav.setTextColor(0xffff6068);
        carMap=new CarMapAction(this);carMap.restore(state);
        updateNav();
        card();label("九号蓝牙连接",18);chosen=label("",14);button("连接 / 管理配对车辆",v->choose());
        button("蚂蚁 BMS / 小哈电池", v -> check(true, () ->
            AuxBatteryLink.showSettings(this, this::refreshBatterySettings)));
        batterySummary = label("", 14);
        batterySummary.setVisibility(View.GONE);
        button("连接仪表 Wi-Fi",v->startActivity(new Intent(android.provider.Settings.ACTION_WIFI_SETTINGS)));
        wifiMode=button("",v->chooseInstrumentWiFi());
        reconnectWifi = button("一键重连 Wi-Fi Direct 仪表", v -> reconnectInstrument());
        switchWifiGroup = button("切换到所选 Wi-Fi Direct 仪表", v -> confirmWifiGroupSwitch());
        switchWifiGroup.setVisibility(View.GONE);
        option("连上已选 Wi-Fi Direct 仪表时自动投屏", AutoProjectionGate.ENABLED_KEY, false)
            .setOnCheckedChangeListener((view, enabled) -> {
                SharedPreferences.Editor settings = prefs.edit().putBoolean(AutoProjectionGate.ENABLED_KEY, enabled);
                if (enabled) settings.remove(AutoProjectionGate.HANDLED_PEER_KEY);
                settings.apply();
                autoProjectionGeneration++;
                autoProjectionRetryAt = 0;
                ui.removeCallbacks(autoProjectionProbe);
                if (visible && enabled) ui.post(autoProjectionProbe);
            });
        updateInstrumentWiFi();
        addProjectionFrameRate();
        card();label("仪表 UI 主题",17);
        themeStoreButton = button("主题商店", v -> new ThemeStoreDialog(this, this::selectStoreTheme).show());
        themeButtons=new Button[Dashboard.NAMES.length];
        LinearLayout row=null;
        for(int i=0;i<themeButtons.length;i++){
            if(i%2==0){row=new LinearLayout(this);root.addView(row);}
            final int id=i;Button b=new Button(this);themeButtons[i]=b;b.setAllCaps(false);b.setTextSize(14);
            String subtitle=Dashboard.SUBTITLES[i];
            b.setText(Dashboard.NAMES[i]+"\n"+subtitle);LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(0,dp(56),1);lp.setMargins(dp(2),dp(3),dp(2),dp(3));row.addView(b,lp);
            b.setOnClickListener(v->{
                prefs.edit().putInt("theme", id).remove(ThemeStore.SELECTION).apply();
                syncNavigationTheme();
                if (id == RideNavigation.THEME && (RideNavigation.get(this).hasKey() || RideNavigation.get(this).car()))
                    startNavigationLocation();
                preview.requestFrame();
            });
        }syncNavigationTheme();card();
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
        addSpeedSensitivitySettings();
        label("速度表最高刻度",16);String[] limits=new String[Dashboard.LIMITS.length];int current=0;
        for(int i=0;i<limits.length;i++){limits[i]=Dashboard.LIMITS[i]+" km/h";if(prefs.getInt("scale",80)==Dashboard.LIMITS[i])current=i;}
        Spinner scale=new Spinner(this);scale.setAdapter(new ArrayAdapter<>(this,android.R.layout.simple_spinner_dropdown_item,limits));root.addView(scale);scale.setSelection(current);scale.setOnItemSelectedListener(listener(i->prefs.edit().putInt("scale",Dashboard.LIMITS[i]).apply()));
        addLivePowerSettings();
        button("为当前主题选择照片或视频", v -> chooseWallpaper(false));
        button("恢复当前主题默认壁纸", v -> clearWallpaper(false));
        addNOSEffectSetting();
        button("选择当前主题的氮气释放壁纸", v -> chooseWallpaper(true));
        button("清除当前主题的氮气释放壁纸", v -> clearWallpaper(true));
        option("精准续航通道（按车型支持）","precise",false).setOnCheckedChangeListener((b,on)->{prefs.edit().putBoolean("precise",on).apply();synchronized(RideService.ride){RideService.ride.rangeAt=-1;}});
        option("仪表重新上电后重投","reconnect",true);
        label("应用更新",18);
        button("检查更新",v->ReleaseUpdates.check(this,(Button)v));
    }

    private void selectStoreTheme(ThemeStore.Installed installed) {
        if (!ThemeStore.get(this).select(installed.getEntry().getId())) return;
        syncNavigationTheme();
        if (installed.getTheme().getHasNavigation() && RideNavigation.get(this).enabled()) startNavigationLocation();
        preview.requestFrame();
    }

    void refreshStoreTheme() {
        if (isDestroyed()) return;
        syncNavigationTheme();
        preview.requestFrame();
    }

    private void chooseWallpaper(boolean nos) {
        wallTheme = Dashboard.selectedId(this, prefs);
        wallNOS = nos;
        Intent picker = new Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*")
            .putExtra(Intent.EXTRA_MIME_TYPES, new String[]{"image/*", "video/*"})
            .addCategory(Intent.CATEGORY_OPENABLE)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION);
        startActivityForResult(picker, WALLPAPER_REQUEST);
    }

    private void clearWallpaper(boolean nos) {
        String theme = Dashboard.selectedId(this, prefs);
        prefs.edit().remove(WallpaperMedia.preferenceKey(theme, nos)).apply();
        preview.requestFrame();
    }

    private void refreshBatterySettings() {
        if (RideService.active) startService(new Intent(this, RideService.class).setAction(RideService.REFRESH_BATTERIES));
        else {
            syncPreviewBatteries();
            if (previewBatteries != null) previewBatteries.refresh();
        }
        updateBatterySummary(SystemClock.elapsedRealtime());
    }

    private void syncPreviewBatteries() {
        if (!visible || RideService.active || RideService.pairing || !AuxBatteryLink.configured(this)
            || !AuxBatteryLink.canConnect(this)) {
            closePreviewBatteries();
            return;
        }
        Ride current = RideService.ride;
        if (previewBatteries == null || batteryRide != current) {
            closePreviewBatteries();
            batteryRide = current;
            previewBatteries = new AuxBatteryLink(this, current);
            previewBatteries.start();
        }
    }

    private void closePreviewBatteries() {
        if (previewBatteries != null) {
            previewBatteries.close();
            previewBatteries = null;
            batteryRide = null;
        }
    }

    private void updateBatterySummary(long now) {
        Ride current = RideService.ride;
        AuxBatteryProtocol.AntReading ant = current.freshAntBattery(now);
        Integer xiaoha = current.freshXiaohaBattery(now);
        ArrayList<String> readings = new ArrayList<>(2);
        if (ant != null) {
            String text = String.format(Locale.getDefault(), "蚂蚁 %d%% · %.1f V · %+.1f A", ant.percent, ant.voltage, ant.current);
            if (ant.maximumTemperature != null) text += String.format(Locale.getDefault(), " · %.0f°C", ant.maximumTemperature);
            readings.add(text);
        }
        if (xiaoha != null) readings.add("小哈 " + xiaoha + "%");
        String summary = String.join("\n", readings);
        if (summary.isEmpty() && AuxBatteryLink.configured(this)) summary = "等待已选电池的数据";
        batterySummary.setText(summary);
        batterySummary.setVisibility(summary.isEmpty() ? View.GONE : View.VISIBLE);
    }

    private void addProjectionFrameRate() {
        label("投屏帧率", 16);
        projectionFrameRate = new Spinner(this);
        int[] rates = CastSession.FRAME_RATES;
        String[] labels = new String[rates.length];
        int current = CastSession.configuredFrameRate(prefs);
        int selected = 0;
        for (int i = 0; i < rates.length; i++) {
            labels[i] = rates[i] + " FPS";
            if (rates[i] == current) selected = i;
        }
        projectionFrameRate.setAdapter(new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, labels));
        root.addView(projectionFrameRate);
        projectionFrameRate.setSelection(selected);
        projectionFrameRate.setOnItemSelectedListener(listener(i ->
            prefs.edit().putInt(CastSession.FRAME_RATE_KEY, rates[i]).apply()));
    }

    private void addSpeedSensitivitySettings() {
        RideService.SpeedMotion motion = RideService.SpeedMotion.get(this);
        Switch enabled = option("车速灵敏度优化", RideService.SpeedMotion.ENABLED_KEY, true);
        TextView title = label("加速跟手度", 14);
        Spinner picker = new Spinner(this);
        RideService.SpeedMotion.Sensitivity[] levels = RideService.SpeedMotion.Sensitivity.values();
        String[] labels = Arrays.stream(levels).map(level -> level.label).toArray(String[]::new);
        picker.setAdapter(new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, labels));
        root.addView(picker);
        picker.setSelection(RideService.SpeedMotion.Sensitivity.fromPreferences(prefs).ordinal());
        picker.setOnItemSelectedListener(listener(index -> {
            RideService.SpeedMotion.Sensitivity level = levels[index];
            prefs.edit().putInt(RideService.SpeedMotion.SENSITIVITY_KEY, level.lagMillis).apply();
            motion.setSensitivity(level);
        }));
        int visibility = enabled.isChecked() ? View.VISIBLE : View.GONE;
        title.setVisibility(visibility);
        picker.setVisibility(visibility);
        enabled.setOnCheckedChangeListener((button, on) -> {
            prefs.edit().putBoolean(RideService.SpeedMotion.ENABLED_KEY, on).apply();
            motion.setEnabled(on);
            title.setVisibility(on ? View.VISIBLE : View.GONE);
            picker.setVisibility(on ? View.VISIBLE : View.GONE);
        });
    }

    private void addLivePowerSettings() {
        Switch percentage = option("实时功率显示为 W%", LivePowerDisplay.ENABLED_KEY, false);
        Button reference = button("", view -> editLivePowerReferences((Button) view));
        updateLivePowerReferenceLabel(reference, LivePowerDisplay.fromPreferences(prefs));
        percentage.setOnCheckedChangeListener((view, enabled) -> {
            prefs.edit().putBoolean(LivePowerDisplay.ENABLED_KEY, enabled).apply();
            preview.requestFrame();
        });
    }

    private void addNitroChoice(String title, String key, String[] values, String[] labels) {
        Spinner picker = new Spinner(this);
        picker.setId(View.generateViewId());
        label(title, 16).setLabelFor(picker.getId());
        picker.setAdapter(new ArrayAdapter<>(this, android.R.layout.simple_spinner_dropdown_item, labels));
        root.addView(picker);
        int selected = java.util.Arrays.asList(values).indexOf(prefs.getString(key, values[0]));
        picker.setSelection(Math.max(0, selected));
        picker.setOnItemSelectedListener(listener(index -> {
            if (!values[index].equals(prefs.getString(key, values[0]))) {
                prefs.edit().putString(key, values[index]).apply();
                preview.requestFrame();
            }
        }));
    }

    private void addNOSEffectSetting() {
        addNitroChoice("氮气触发模式", Dashboard.NOS_TRIGGER_KEY,
            new String[]{"auto", "factory", "algorithm"}, new String[]{"自动", "仅原厂", "仅算法"});
        addNitroChoice("氮气特效", Dashboard.NOS_STYLE_KEY,
            new String[]{"redGlow", "purpleWarp"}, new String[]{"特效一 · 红光", "特效二 · 紫色穿梭"});
        int initial = Dashboard.nosEffectPercent(prefs);
        TextView title = label("氮气动效强度 " + initial + "%", 16);
        SeekBar slider = new SeekBar(this);
        slider.setId(View.generateViewId());
        title.setLabelFor(slider.getId());
        slider.setMax(Dashboard.MAX_NOS_EFFECT_PERCENT / Dashboard.NOS_EFFECT_PERCENT_STEP);
        slider.setProgress(initial / Dashboard.NOS_EFFECT_PERCENT_STEP);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) slider.setStateDescription(initial + "%");
        root.addView(slider);
        slider.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar bar, int progress, boolean fromUser) {
                if (!fromUser) return;
                int percent = progress * Dashboard.NOS_EFFECT_PERCENT_STEP;
                prefs.edit().putInt(Dashboard.NOS_EFFECT_STRENGTH_KEY, percent).apply();
                title.setText("氮气动效强度 " + percent + "%");
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) slider.setStateDescription(percent + "%");
                preview.requestFrame();
            }

            @Override public void onStartTrackingTouch(SeekBar bar) {}
            @Override public void onStopTrackingTouch(SeekBar bar) {}
        });
    }

    private void updateLivePowerReferenceLabel(Button button, LivePowerDisplay display) {
        button.setText("输出 " + display.getDriveWatts() + " W    回收 " + display.getRegenWatts() + " W");
    }

    private void editLivePowerReferences(Button reference) {
        LivePowerDisplay display = LivePowerDisplay.fromPreferences(prefs);
        LinearLayout fields = new LinearLayout(this);
        fields.setOrientation(LinearLayout.VERTICAL);
        fields.setPadding(dp(24), dp(8), dp(24), dp(8));
        EditText drive = addPowerReferenceField(fields, "输出基准（W）", display.getDriveWatts());
        EditText regen = addPowerReferenceField(fields, "回收基准（W）", display.getRegenWatts());

        AlertDialog dialog = new AlertDialog.Builder(this)
                .setTitle("功率基准")
                .setView(fields)
                .setNegativeButton("取消", null)
                .setNeutralButton("恢复默认", (prompt, which) -> saveLivePowerReferences(reference,
                        LivePowerDisplay.DEFAULT_DRIVE_WATTS, LivePowerDisplay.DEFAULT_REGEN_WATTS))
                .setPositiveButton("保存", null)
                .create();
        dialog.setOnShowListener(ignored -> dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(view -> {
            int driveWatts = readPowerReference(drive);
            int regenWatts = readPowerReference(regen);
            if (driveWatts <= 0 || regenWatts <= 0) return;
            saveLivePowerReferences(reference, driveWatts, regenWatts);
            dialog.dismiss();
        }));
        dialog.show();
    }

    private void saveLivePowerReferences(Button reference, int driveWatts, int regenWatts) {
        prefs.edit().putInt(LivePowerDisplay.DRIVE_WATTS_KEY, driveWatts)
                .putInt(LivePowerDisplay.REGEN_WATTS_KEY, regenWatts).apply();
        updateLivePowerReferenceLabel(reference, LivePowerDisplay.fromPreferences(prefs));
        preview.requestFrame();
    }

    private EditText addPowerReferenceField(LinearLayout parent, String name, int value) {
        TextView title = new TextView(this);
        title.setText(name);
        EditText field = new EditText(this);
        field.setId(View.generateViewId());
        field.setSingleLine(true);
        field.setInputType(InputType.TYPE_CLASS_NUMBER);
        field.setText(String.valueOf(value));
        title.setLabelFor(field.getId());
        parent.addView(title);
        parent.addView(field, new LinearLayout.LayoutParams(-1, -2));
        return field;
    }

    private int readPowerReference(EditText field) {
        try {
            int watts = Integer.parseInt(field.getText().toString().trim());
            if (watts > 0 && watts <= LivePowerDisplay.MAX_REFERENCE_WATTS) return watts;
        } catch (NumberFormatException ignored) {
            // Keep the dialog open so the reference value can be corrected.
        }
        field.setError("请输入 1 到 " + LivePowerDisplay.MAX_REFERENCE_WATTS + " 之间的整数");
        return 0;
    }

    private interface Choice {void select(int value);}
    private AdapterView.OnItemSelectedListener listener(Choice cb){return new AdapterView.OnItemSelectedListener(){
        public void onNothingSelected(AdapterView<?> p){}public void onItemSelected(AdapterView<?> p,View v,int i,long id){cb.select(i);}
    };}
    @Override protected void onStop() {
        if (p2pPicker != null) p2pPicker.dismiss();
        super.onStop();
    }

    private void updateInstrumentWiFi() {
        String selected = prefs.getString("p2pPeer", "");
        wifiMode.setText(selected.isEmpty() ? "仪表网络 · 普通 Wi-Fi"
            : "Wi-Fi Direct · " + prefs.getString("p2pPeerName", selected));
        reconnectWifi.setVisibility(selected.isEmpty() ? View.GONE : View.VISIBLE);
    }

    private void startWifiOnly() {
        if (RideService.pairing) { toast("请先结束车辆配对"); return; }
        checkProjection(false, () -> launchProjection(RideService.WIFI_ONLY, "", "", ""));
    }

    private void reconnectInstrument() {
        if (RideService.pairing) { toast("请先结束车辆配对"); return; }
        if (prefs.getString("p2pPeer", "").isEmpty()) return;
        checkProjection(false, () -> launchProjection(RideService.RECONNECT, optionalVehicleAddress(),
            prefs.getString("name", ""), ""));
    }

    private String optionalVehicleAddress() {
        if (Build.VERSION.SDK_INT >= 31 &&
            checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED) return "";
        return prefs.getString("address", "");
    }

    private void confirmWifiGroupSwitch() {
        P2pLink.GroupConflict conflict = RideService.p2pConflict;
        if (conflict == null || conflict.approvalKey() == null) return;
        String key = conflict.approvalKey();
        new AlertDialog.Builder(this).setTitle("切换 Wi-Fi Direct 连接")
            .setMessage("将断开当前直连组「" + conflict.ownerName() + "」，再连接你选择的仪表。")
            .setPositiveButton("切换仪表", (dialog, which) -> startService(
                new Intent(this, RideService.class).setAction(RideService.SWITCH_P2P).putExtra("groupApproval", key)))
            .setNegativeButton("取消", null).show();
    }

    private final Runnable autoProjectionProbe = new Runnable() {
        @Override public void run() {
            if (!visible || !prefs.getBoolean(AutoProjectionGate.ENABLED_KEY, false)) return;
            ui.postDelayed(this, 2200);
            String peer = prefs.getString("p2pPeer", "");
            if (!canProbeAutoProjection(peer) || autoProjectionProbeRunning) return;
            int generation = autoProjectionGeneration;
            autoProjectionProbeRunning = true;
            autoProjectionWorker.execute(() -> {
                P2pLink.Connection connection = null;
                try {
                    if (autoProjectionLink == null) autoProjectionLink = new P2pLink(getApplicationContext());
                    connection = autoProjectionLink.inspectConnection(peer);
                } catch (P2pLink.GroupConflict e) {
                    // The selected instrument is no longer the current group.
                    connection = new P2pLink.Connection(false, null);
                } catch (java.io.IOException | InterruptedException | RuntimeException ignored) {
                    // Keep the previous observation when Android cannot report the group.
                }
                P2pLink.Connection observed = connection;
                ui.post(() -> {
                    autoProjectionProbeRunning = false;
                    if (generation == autoProjectionGeneration && observed != null && canProbeAutoProjection(peer)) {
                        onAutoProjectionConnection(peer, observed);
                    }
                });
            });
        }
    };

    private boolean canProbeAutoProjection(String peer) {
        if (!visible || !hasWindowFocus() || pending != null || RideService.active || RideService.pairing
            || demo.isChecked() || peer.isEmpty() || SystemClock.elapsedRealtime() < autoProjectionRetryAt
            || !peer.equalsIgnoreCase(prefs.getString("p2pPeer", ""))
            || !prefs.getBoolean(AutoProjectionGate.ENABLED_KEY, false)) return false;
        String permission = Build.VERSION.SDK_INT >= 33 ? Manifest.permission.NEARBY_WIFI_DEVICES
            : Manifest.permission.ACCESS_FINE_LOCATION;
        return checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED;
    }

    private void onAutoProjectionConnection(String peer, P2pLink.Connection observed) {
        String handled = prefs.getString(AutoProjectionGate.HANDLED_PEER_KEY, "");
        AutoProjectionGate.Decision decision = AutoProjectionGate.evaluate(peer, handled,
            observed.selectedGroup, observed.route != null);
        switch (decision) {
            case CLEAR:
                prefs.edit().remove(AutoProjectionGate.HANDLED_PEER_KEY).apply();
                break;
            case START:
                launchProjection(RideService.AUTO, optionalVehicleAddress(), prefs.getString("name", ""), peer);
                break;
            case WAIT:
                break;
        }
    }

    private void chooseInstrumentWiFi() {
        new AlertDialog.Builder(this).setTitle("仪表网络")
            .setItems(new String[]{"选择 Wi-Fi Direct 仪表", "使用普通 Wi-Fi"}, (dialog, index) -> {
                if (index == 1) {
                    prefs.edit().remove("p2pPeer").remove("p2pPeerName")
                        .remove(AutoProjectionGate.HANDLED_PEER_KEY).apply();
                    updateInstrumentWiFi();
                    return;
                }
                check(false, true, Build.VERSION.SDK_INT < 33, () -> {
                    p2pPicker = new P2pPicker(this, (address, name) -> {
                        SharedPreferences.Editor settings = prefs.edit().putString("p2pPeer", address)
                            .putString("p2pPeerName", name);
                        if (!address.equalsIgnoreCase(prefs.getString("p2pPeer", ""))) {
                            settings.remove(AutoProjectionGate.HANDLED_PEER_KEY);
                        }
                        settings.apply();
                        updateInstrumentWiFi();
                    });
                    p2pPicker.show();
                });
            }).show();
    }

    private void choose(){
        if(RideService.active||RideService.pairing){toast("请先停止当前连接");return;}
        check(true,()->{picker=new VehiclePicker(this,(d,n)->new AlertDialog.Builder(this).setTitle("配对 "+n).setMessage("保持车辆上电。看到「车机已就绪」后短按车上的 P 键，确认本机配对。")
                .setPositiveButton("建立配对",(dlg,i)->launch(true,d.getAddress(),n)).setNegativeButton("取消",null).show());picker.show();});
    }
    private void launch(boolean pairing, String address, String name) {
        launchProjection(pairing ? RideService.PAIR : RideService.START, address, name, "");
    }

    private void launchProjection(String action, String address, String name, String automaticPeer) {
        boolean pair = RideService.PAIR.equals(action);
        if (RideService.pairing || (pair && RideService.active)) return;
        Intent request = new Intent(this, RideService.class).setAction(action)
            .putExtra("address", address).putExtra("name", name).putExtra("automaticPeer", automaticPeer);
        String peer = prefs.getString("p2pPeer", "");
        try {
            closePreviewBatteries();
            demo.setChecked(false);
            if (RideService.active) startService(request);
            else startForegroundService(request);
            if (!pair && !peer.isEmpty()) prefs.edit().putString(AutoProjectionGate.HANDLED_PEER_KEY, peer).apply();
        } catch (IllegalStateException | SecurityException e) {
            if (RideService.AUTO.equals(action)) autoProjectionRetryAt = SystemClock.elapsedRealtime() + 15_000;
            else toast("无法启动投屏，请在 DashX 前台重试");
        }
    }
    private void check(boolean bluetooth, Runnable next) {
        check(bluetooth, false, true, next);
    }

    private void checkProjection(boolean bluetooth, Runnable next) {
        check(bluetooth, !prefs.getString("p2pPeer", "").isEmpty(), true, next);
    }

    private void check(boolean bluetooth, boolean nearbyWifi, boolean location, Runnable next) {
        ArrayList<String> missing = new ArrayList<>();
        if (bluetooth && Build.VERSION.SDK_INT >= 31) {
            for (String permission : new String[]{Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT}) {
                if (checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED) missing.add(permission);
            }
        }
        if (nearbyWifi && Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.NEARBY_WIFI_DEVICES) != PackageManager.PERMISSION_GRANTED) {
            missing.add(Manifest.permission.NEARBY_WIFI_DEVICES);
        }
        if (location && checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            missing.add(Manifest.permission.ACCESS_FINE_LOCATION);
            missing.add(Manifest.permission.ACCESS_COARSE_LOCATION);
        }
        if (missing.isEmpty()) { next.run(); return; }
        pending = next;
        requestPermissions(missing.toArray(new String[0]), 7);
    }

    public void onRequestPermissionsResult(int request, String[] names, int[] grants) {
        super.onRequestPermissionsResult(request, names, grants);
        if (request != 7) return;
        Runnable action = pending;
        pending = null;
        for (int i = 0; i < grants.length; i++) {
            if (grants[i] == PackageManager.PERMISSION_GRANTED) continue;
            toast(Manifest.permission.NEARBY_WIFI_DEVICES.equals(names[i])
                ? "Wi-Fi Direct 投屏需要附近设备权限" : "车辆扫描需要附近设备权限，GPS 车速需要精确位置权限");
            return;
        }
        if (action != null && grants.length > 0) action.run();
    }
    protected void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        if (request != WALLPAPER_REQUEST || result != RESULT_OK || data == null || data.getData() == null) return;
        if (wallTheme == null) return;
        Uri uri = data.getData();
        try {
            getContentResolver().takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION);
            prefs.edit().putString(WallpaperMedia.preferenceKey(wallTheme, wallNOS), uri.toString()).apply();
            preview.requestFrame();
        } catch (SecurityException e) {
            toast("无法保存此壁纸的读取权限");
        }
    }

    protected void onSaveInstanceState(Bundle out) {
        super.onSaveInstanceState(out);
        out.putString("wallThemeId", wallTheme);
        out.putBoolean("wallNOS", wallNOS);
        carMap.save(out);
    }
    void toast(String text){Toast.makeText(this,text,Toast.LENGTH_LONG).show();}
    protected void onResume(){super.onResume();visible=true;nextBatteryRefresh=0;RideNavigation nav=RideNavigation.get(this);cruisePage.active=nav.enabled();updateBanner.check();wantsNavigationGPS|=nav.destination!=null || Dashboard.selectedUsesMap(this, prefs);startNavigationGPS();ui.post(tick);ui.post(autoProjectionProbe);}
    protected void onPause(){super.onPause();visible=false;preview.setWarpAnimation(false);closePreviewBatteries();cruisePage.active=false;RideNavigation.get(this).compass.disable(this);RideService.SpeedMotion.get(this).disable(this);getSystemService(LocationManager.class).removeUpdates(navigationGPS);ui.removeCallbacks(tick);ui.removeCallbacks(autoProjectionProbe);autoProjectionGeneration++;}
    protected void onDestroy(){
        if (RideNavigation.get(this).webPage == cruisePage) RideNavigation.get(this).webPage = null;
        cruisePage.reset();
        autoProjectionWorker.execute(() -> {
            if (autoProjectionLink != null) autoProjectionLink.close();
        });
        autoProjectionWorker.shutdown();
        preview.worker.shutdown();if(picker!=null)picker.dismiss();super.onDestroy();}
    final class Preview extends View {
        private static final int WARP_PREVIEW_FPS = 20;
        final java.util.concurrent.ExecutorService worker=java.util.concurrent.Executors.newSingleThreadExecutor();
        final Dashboard dash=new Dashboard(MainActivity.this);
        final Paint paint=new Paint(Paint.FILTER_BITMAP_FLAG);
        final Rect visibleArea=new Rect(), destination=new Rect();
        Bitmap front, spare;
        boolean busy;
        String error;
        private boolean warpAnimation;
        private long nextWarpFrameAt;
        private final Runnable warpFrame = new Runnable() {
            @Override public void run() {
                if (!visible || !warpAnimation) return;
                requestFrame();
                int rate = RideService.active ? CastSession.configuredFrameRate(prefs) : WARP_PREVIEW_FPS;
                long interval = (1000L + rate / 2) / rate;
                long now = SystemClock.uptimeMillis();
                nextWarpFrameAt += interval;
                if (nextWarpFrameAt <= now) nextWarpFrameAt = now + interval;
                ui.postAtTime(this, nextWarpFrameAt);
            }
        };
        Preview(){
            super(MainActivity.this);
            // Composite a cached frame. Drawing into a software layer also isolates the
            // two reusable bitmaps from deferred reads by the hardware compositor.
            setLayerType(View.LAYER_TYPE_SOFTWARE,null);
        }
        protected void onMeasure(int width,int height){int w=MeasureSpec.getSize(width);setMeasuredDimension(w,Math.max(1,w*480/848));}
        void setWarpAnimation(boolean enabled) {
            if (warpAnimation == enabled) return;
            warpAnimation = enabled;
            if (enabled) {
                nextWarpFrameAt = SystemClock.uptimeMillis();
                ui.post(warpFrame);
            } else {
                ui.removeCallbacks(warpFrame);
            }
        }
        void requestFrame(){
            if(busy || !isShown() || !getLocalVisibleRect(visibleArea))return;
            long now=SystemClock.elapsedRealtime();
            int limit=prefs.getInt("scale",80);String id=Dashboard.selectedId(MainActivity.this, prefs);
            Ride ride=demo.isChecked()?Ride.demo(now,limit,demoAcceleration,Math.max(0,now-demoStartedAt))
                :RideService.ride.previewSnapshot(now,limit,!RideService.active&&!RideService.pairing);
            boolean mirrorsWarp = Dashboard.WARP_TUNNEL.equals(id) && RideService.active && !ride.demo;
            Bitmap next=spare;spare=null;busy=true;
            worker.execute(()->{
                Bitmap frame=next!=null?next:Bitmap.createBitmap(848,480,Bitmap.Config.ARGB_8888);
                String problem=null;
                try{
                    Canvas target = new Canvas(frame);
                    if (!mirrorsWarp || !RideService.copyWarpProjection(target)) {
                        dash.draw(target,frame,ride,id,now);
                    }
                }
                catch(Exception e){problem=e.getMessage()==null?"资源加载失败":e.getMessage();}
                String result=problem;
                ui.post(()->{
                    busy=false;
                    if(isDestroyed())return;
                    if(result==null){
                        boolean example=ride.showsTireExample();
                        if(!id.equals(Dashboard.selectedId(MainActivity.this, prefs))
                                || ride.demo!=demo.isChecked() || (example&&(RideService.active||RideService.pairing))){
                            spare=frame;
                            return;
                        }
                        spare=front;front=frame;
                    }else spare=frame;
                    error=result;postInvalidateOnAnimation();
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
