package app.ninebot.dash;

import android.app.Activity;
import android.content.Intent;
import android.media.projection.MediaProjectionManager;
import android.os.*;

final class CarMapAction {
    static final int REQUEST = 39;
    private static final String[] PACKAGES = {"com.autonavi.minimap", "com.baidu.BaiduMap"};
    private final MainActivity host;
    private String status = "";
    private String target;
    private String routeUri;
    String draft = "";
    private boolean requesting, launching, startingService;
    private int sharingGeneration;
    private long deadline;

    CarMapAction(MainActivity host) {
        this.host = host;
    }

    void restore(Bundle state) {
        if (state == null) return;
        draft = state.getString("carDestinationDraft", "");
        if (!RideNavigation.get(host).enabled()) return;
        routeUri = state.getString("carRouteUri");
        target = state.getString("carMapTarget");
        requesting = state.getBoolean("carMapConsent");
    }
    void save(Bundle state) {
        state.putString("carDestinationDraft", draft);
        if (requesting) {
            state.putString("carMapTarget", target);
            state.putString("carRouteUri", routeUri);
        }
        state.putBoolean("carMapConsent", requesting);
    }
    boolean busy() { return target != null || requesting || launching || startingService || PhoneMapService.sharing(); }
    String status() { return status; }
    void choose() { choose("", false); }

    void choose(String destination, boolean phoneOnly) {
        RideNavigation nav = RideNavigation.get(host);
        if (!nav.enabled()) return;
        if (busy()) {
            cancel();
            return;
        }
        if (!nav.car()) return;
        String selected = PACKAGES[nav.provider==NavigationProvider.BAIDU?1:0];
        String link = null;
        String place = destination.trim();
        if (!place.isEmpty()) {
            android.location.Location fix = nav.rawFix;
            String origin = fix != null && SystemClock.elapsedRealtime()-fix.getElapsedRealtimeNanos()/1000000 < 30000
                    ? new RideRoute.Point(fix.getLongitude(), fix.getLatitude()).latitudeFirst() : "我的位置";
            link = nav.provider.carURL(place, origin);
        }
        final String selectedUri = link;
        Intent intent = mapIntent(selected, selectedUri);
        if (intent == null || intent.resolveActivity(host.getPackageManager()) == null) {
            host.toast("请先安装或更新所选地图 App"); return;
        }
        if (phoneOnly) {
            try { host.startActivity(intent); }
            catch (RuntimeException e) { host.toast("无法打开地图"); }
            return;
        }
        final int generation = ++sharingGeneration;
        host.connectForCarMap(() -> {
            if (generation != sharingGeneration || !nav.enabled() || !nav.car()) return;
            nav.prefs.edit().putInt("theme",RideNavigation.THEME).apply();
            target = selected;
            routeUri = selectedUri;
            deadline = SystemClock.elapsedRealtime() + 35_000;
            update();
        });
    }
    void cancel() {
        sharingGeneration++;
        target = null;
        routeUri = null;
        startingService = false;
        requesting = false;
        launching = false;
        status = "";
        PhoneMapService.end(host);
    }
    private Intent mapIntent(String app, String link) {
        return link == null ? host.getPackageManager().getLaunchIntentForPackage(app) :
                new Intent(Intent.ACTION_VIEW, android.net.Uri.parse(link)).setPackage(app);
    }

    void update() {
        if (!RideNavigation.get(host).enabled()) return;
        String label = "自由巡航";
        if (target != null && !requesting && !launching) {
            if (SystemClock.elapsedRealtime() > deadline) {
                target = null;
                host.toast("仪表尚未回应，请检查车辆投屏和仪表 Wi-Fi");
            } else if (RideService.active && RideService.ride.dashboardOnline(SystemClock.elapsedRealtime())) {
                requesting = true;
                MediaProjectionManager manager = host.getSystemService(MediaProjectionManager.class);
                try { host.startActivityForResult(manager.createScreenCaptureIntent(), REQUEST); }
                catch (RuntimeException e) { requesting = false; target = null; host.toast("系统屏幕共享暂不可用"); }
            }
        }
        if (PhoneMapService.sharing()) label = "正在共享手机地图";
        else if (requesting || launching || startingService) label = "等待系统确认";
        else if (target != null) label = "等待仪表回应";
        status = label;
    }

    void result(int code, Intent grant) {
        final String selected = target, link = routeUri;
        boolean wasRequesting = requesting;
        routeUri = null;
        target = null;
        requesting = false;
        if (!wasRequesting || !RideNavigation.get(host).enabled() ||
                code != Activity.RESULT_OK || grant == null || selected == null) return;
        final int generation = sharingGeneration;
        startingService = true;
        ResultReceiver reply = new ResultReceiver(new Handler(Looper.getMainLooper())) {
            @Override protected void onReceiveResult(int result, Bundle details) {
                if (generation != sharingGeneration || !startingService) return;
                startingService = false;
                if (result != Activity.RESULT_OK) {
                    if (!host.isDestroyed()) host.toast(details == null ? "共享启动失败" : details.getString("error", "共享启动失败"));
                    return;
                }
                RideNavigation nav=RideNavigation.get(host);
                Intent map = nav.enabled()&&nav.car()?mapIntent(selected,link):null;
                if (host.isFinishing() || host.isDestroyed() || map == null || !PhoneMapService.sharing() || !RideService.active) {
                    PhoneMapService.end(host); return;
                }
                try {
                    launching = true;
                    host.startActivity(map);
                }
                catch (RuntimeException error) { launching = false; PhoneMapService.end(host); host.toast("无法打开地图"); }
            }
        };
        try {
            host.startForegroundService(new Intent(host, PhoneMapService.class).putExtra("grant", grant).putExtra("reply", reply));
        } catch (RuntimeException e) { startingService = false; host.toast("系统未允许启动屏幕共享"); }
    }

    void stopped() {
        if (launching) { launching = false; PhoneMapService.allowMapFrames(); }
        if (!requesting) target = null;
    }
    void returned() {
        if (PhoneMapService.transmitting()) PhoneMapService.end(host);
    }
}
