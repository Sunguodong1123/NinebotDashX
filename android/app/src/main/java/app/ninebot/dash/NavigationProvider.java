package app.ninebot.dash;

import java.nio.charset.StandardCharsets;
import org.json.*;

enum NavigationProvider {
    AMAP("高德", "Key", "restapi.amap.com", "amap.web.v1", "nav.recent", "https://console.amap.com/dev/key/app"),
    BAIDU("百度", "AK", "api.map.baidu.com", "baidu.web.v1", "nav.recent.baidu", "https://lbsyun.baidu.com/apiconsole/key");

    final String label, credential, host, keySlot, history, console;

    NavigationProvider(String label, String credential, String host, String keySlot, String history, String console) {
        this.label = label;
        this.credential = credential;
        this.host = host;
        this.keySlot = keySlot;
        this.history = history;
        this.console = console;
    }

    static final class Request {
        final String path;
        final String[] params;
        Request(String path, String... params) {
            this.path = path;
            this.params = params;
        }
    }

    static final class Error extends Exception {
        Error(String message) { super(message); }
    }

    String cruiseURL(RideRoute.Point gps) {
        if (this == BAIDU) {
            return "https://api.map.baidu.com/marker?location=" + gps.latitudeFirst()
                    + "&coord_type=wgs84&title=" + encode("当前位置") + "&content=" + encode("自由巡航")
                    + "&output=html&src=webapp.NinebotDashX.cruise";
        }
        return "https://uri.amap.com/marker?position=" + gps.query()
                + "&coordinate=wgs84&callnative=0&src=NinebotDashX";
    }

    String carURL(String place, String origin) {
        String name = encode(place.trim());
        if (this == AMAP)
            return "androidamap://keywordNavi?sourceApplication=NinebotDashX&style=0&keyword=" + name;
        return "baidumap://map/direction?mode=driving&coord_type=wgs84&src=andr.dash.NinebotDashX&origin="
                + encode(origin) + "&destination=" + name;
    }
    private static String encode(String value) {
        try { return java.net.URLEncoder.encode(value,"UTF-8").replace("+","%20"); }
        catch (java.io.UnsupportedEncodingException e) { throw new AssertionError(e); }
    }

    Request search(String text, RideRoute.Point near, String city) throws Error {
        if (this == AMAP) {
            return new Request("/v3/assistant/inputtips", "keywords", text, "datatype", "poi",
                    "location", near == null ? "" : near.query());
        }
        if (!city.isEmpty()) {
            return new Request("/place/v3/region", "query", text, "region", city, "ret_coordtype", "gcj02ll", "output", "json");
        }
        if (near == null) throw new Error("正在等待定位，也可以填写搜索城市");
        return new Request("/place/v3/around", "query", text, "location", near.latitudeFirst(), "coord_type", "2",
                "ret_coordtype", "gcj02ll", "radius", "30000", "output", "json");
    }

    Request directions(RideRoute.Point from, RideRoute.Point to, boolean bike) {
        if (this == BAIDU) {
            return new Request("/direction/v2/riding", "origin", from.latitudeFirst(), "destination", to.latitudeFirst(),
                    "coord_type", "gcj02", "ret_coordtype", "gcj02", "riding_type", bike ? "0" : "1", "output", "json");
        }
        return new Request("/v5/direction/" + (bike ? "bicycling" : "electrobike"), "origin", from.query(),
                "destination", to.query(), "show_fields", "cost,navi,polyline");
    }

    Request tile(RideRoute.Point center) {
        if (this == BAIDU) {
            return new Request("/staticimage/v2", "center", center.query(), "coordtype", "gcj02ll",
                    "zoom", "18", "width", "512", "height", "512");
        }
        return new Request("/v3/staticmap", "location", center.query(), "zoom", "17", "size", "512*512", "scale", "1");
    }

    JSONObject json(byte[] bytes) throws JSONException, Error {
        JSONObject obj = new JSONObject(new String(bytes, StandardCharsets.UTF_8));
        String status = obj.optString("status");
        if (!(this == BAIDU ? "0" : "1").equals(status)) {
            if (this == BAIDU && "2001".equals(status)) throw new Error("百度没有找到可用的骑行路线");
            String code = this == AMAP ? obj.optString("infocode", status) : status;
            throw new Error(label + "请求失败（" + (code.isEmpty() ? "未知状态" : code) + "）");
        }
        return obj;
    }

    JSONArray places(JSONObject obj) throws JSONException {
        JSONArray found = new JSONArray();
        JSONArray list = obj.optJSONArray(this == BAIDU ? "results" : "tips");
        if (list == null) return found;
        for (int i = 0; i < list.length(); i++) {
            JSONObject tip = list.optJSONObject(i);
            if (tip == null || RideRoute.string(tip, "name").isEmpty()) continue;
            String location = RideRoute.string(tip, "location");
            String district = RideRoute.string(tip, "district");
            if (this == BAIDU) {
                JSONObject p = tip.optJSONObject("location");
                if (p == null) continue;
                location = new RideRoute.Point(p.optDouble("lng"), p.optDouble("lat")).query();
                district = RideRoute.string(tip, "city") + RideRoute.string(tip, "area");
            }
            if (RideRoute.Point.parse(location) == null) continue;
            found.put(new JSONObject().put("name", tip.getString("name")).put("district", district)
                    .put("address", RideRoute.string(tip, "address")).put("location", location));
        }
        return found;
    }

    RideRoute route(JSONObject obj) throws JSONException, Error {
        JSONObject result = obj.optJSONObject(this == BAIDU ? "result" : "route");
        JSONArray paths = result == null ? null : result.optJSONArray(this == BAIDU ? "routes" : "paths");
        if (paths == null || paths.length() == 0) throw new Error("没有可用的骑行路线");
        return new RideRoute(paths.getJSONObject(0), this);
    }
}
