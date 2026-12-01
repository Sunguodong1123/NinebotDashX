package app.ninebot.dash;

import android.content.Intent;
import android.location.Location;
import android.net.Uri;
import android.os.Bundle;
import android.os.SystemClock;

/** Opens a standalone route in the user's chosen phone map app. */
final class CarMapAction {
    private final MainActivity host;
    String draft = "";

    CarMapAction(MainActivity host) {
        this.host = host;
    }

    void restore(Bundle state) {
        if (state != null) draft = state.getString("carDestinationDraft", "");
    }

    void save(Bundle state) {
        state.putString("carDestinationDraft", draft);
    }

    void open(String destination) {
        RideNavigation nav = RideNavigation.get(host);
        if (!nav.enabled() || !nav.car()) return;
        String mapPackage = nav.provider == NavigationProvider.BAIDU ? "com.baidu.BaiduMap" : "com.autonavi.minimap";
        Intent intent;
        String place = destination.trim();
        if (place.isEmpty()) {
            intent = host.getPackageManager().getLaunchIntentForPackage(mapPackage);
        } else {
            Location fix = nav.rawFix;
            boolean fresh = fix != null && SystemClock.elapsedRealtime() - fix.getElapsedRealtimeNanos() / 1_000_000 < 30_000;
            String origin = fresh ? new RideRoute.Point(fix.getLongitude(), fix.getLatitude()).latitudeFirst() : "我的位置";
            intent = new Intent(Intent.ACTION_VIEW, Uri.parse(nav.provider.carURL(place, origin))).setPackage(mapPackage);
        }
        if (intent == null || intent.resolveActivity(host.getPackageManager()) == null) {
            host.toast("请先安装或更新所选地图 App");
            return;
        }
        try { host.startActivity(intent); }
        catch (RuntimeException e) { host.toast("无法打开地图"); }
    }
}
