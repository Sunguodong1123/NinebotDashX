package app.ninebot.dash;

import org.json.*;

public final class NavigationRegression {
    private static RideRoute route(String... lines)throws Exception {
        JSONArray steps=new JSONArray();
        for(String p:lines)steps.put(new JSONObject().put("polyline",p).put("navi",new JSONObject().put("action","左转")).put("road_name","测试路"));
        return new RideRoute(new JSONObject().put("steps",steps).put("cost",new JSONObject().put("duration","400")));
    }
    private static String param(NavigationProvider.Request req,String name) {
        for(int i=0;i<req.params.length;i+=2)if(name.equals(req.params[i]))return req.params[i+1];
        return null;
    }
    private static void check(boolean value){if(!value)throw new AssertionError();}
    public static void main(String[] args)throws Exception {
        String place="北京 A+B & C#东门?一号";
        for (NavigationProvider provider : NavigationProvider.values()) {
            java.net.URI route=java.net.URI.create(provider.carURL("  "+place+"  ","39.700000,116.200000"));
            String param=provider==NavigationProvider.AMAP?"keyword=":"destination=";
            String encoded=route.getRawQuery().split(param,2)[1];
            if(route.getFragment()!=null||!place.equals(java.net.URLDecoder.decode(encoded,"UTF-8")))
                throw new AssertionError("Destination did not survive URI encoding");
        }
        RideRoute r=route("116,40;116,40.001;116,40.002","116,40.002;116,40.001;116,40");
        check(r.points.size()==5 && r.seconds==400);
        RideRoute.Point midpoint=new RideRoute.Point(116,40.001);
        RideRoute.Match outward=r.match(midpoint,100,11,new RideRoute.Point(116,40.0009));
        RideRoute.Match back=r.match(midpoint,320,11,new RideRoute.Point(116,40.0011));
        check(outward.segment<=2 && back.segment>2 && back.along-outward.along>210);
        RideRoute cross=route("116,39.999;116,40.001;116.001,40.001;116.001,40;115.999,40");
        RideRoute.Point intersection=new RideRoute.Point(116,40);
        check(cross.match(intersection,100,10,new RideRoute.Point(116,39.9999)).segment==1);
        check(cross.match(intersection,490,10,new RideRoute.Point(116.0001,40)).segment==4);
        check(r.match(new RideRoute.Point(116.002,40.001),100,10,null).gap>150);
        RideRoute.Point beijing=RideRoute.Point.gps(116.404,39.915);
        check(Math.abs(beijing.lon-116.410244)<.00001 && Math.abs(beijing.lat-39.916404)<.00001);
        check("↖".equals(RideRoute.arrow("向左前方行驶")) && "→".equals(RideRoute.arrow("右转")));
        boolean invalid=false;try{route("");}catch(JSONException expected){invalid=true;}check(invalid);
        NavigationProvider baidu=NavigationProvider.BAIDU, amap=NavigationProvider.AMAP;
        RideRoute.Point origin=new RideRoute.Point(116.4,39.9), end=new RideRoute.Point(116.42,39.91);
        NavigationProvider.Request around=baidu.search("车站",origin,"");
        check("/place/v3/around".equals(around.path) && "39.900000,116.400000".equals(param(around,"location")));
        NavigationProvider.Request city=baidu.search("车站",null,"成都");
        check("/place/v3/region".equals(city.path) && "gcj02ll".equals(param(city,"ret_coordtype")));
        check("1".equals(param(baidu.directions(origin,end,false),"riding_type")));
        check("0".equals(param(baidu.directions(origin,end,true),"riding_type")));
        check(end.latitudeFirst().equals(param(baidu.directions(origin,end,false),"destination")));
        check(end.query().equals(param(amap.directions(origin,end,false),"destination")));
        check(origin.query().equals(param(baidu.tile(origin),"center")));
        check("amap.web.v1".equals(amap.keySlot) && !amap.keySlot.equals(baidu.keySlot) && !amap.history.equals(baidu.history));
        JSONObject poi=new JSONObject().put("name","西门").put("location",new JSONObject().put("lng",116.42).put("lat",39.91));
        JSONArray found=baidu.places(new JSONObject().put("results",new JSONArray().put(poi).put(new JSONObject().put("name","缺坐标"))));
        check(found.length()==1 && end.query().equals(found.getJSONObject(0).getString("location")));
        JSONArray bdSteps=new JSONArray().put(new JSONObject().put("name","测试路").put("turn_type","左前方转弯")
                .put("path","116.4,39.9;116.405,39.905")).put(new JSONObject().put("instructions","<b>右转</b>").put("path","116.405,39.905;116.42,39.91"));
        JSONObject bdRoute=new JSONObject().put("duration",181).put("steps",bdSteps);
        JSONObject response=new JSONObject().put("status",0).put("result",new JSONObject().put("routes",new JSONArray().put(bdRoute)));
        RideRoute bd=baidu.route(baidu.json(response.toString().getBytes("UTF-8")));
        check(bd.points.get(0).meters(origin)==0 && bd.points.get(2).meters(end)==0 && bd.seconds==181);
        check("↖".equals(RideRoute.arrow(bd.steps.get(0).action)) && "右转".equals(bd.steps.get(1).action));
        boolean rejected=false;
        try {baidu.json(new JSONObject().put("status",302).toString().getBytes("UTF-8"));} catch(NavigationProvider.Error expected){rejected=true;}
        check(rejected);
        for (NavigationProvider source : NavigationProvider.values()) {
            java.net.URI cruise = new java.net.URI(source.cruiseURL(new RideRoute.Point(116.2,39.7)));
            String query = cruise.getQuery();
            check("https".equals(cruise.getScheme()) && "/marker".equals(cruise.getPath()));
            check(!query.contains("ak=") && !query.contains("key="));
            if (source == amap) {
                check("uri.amap.com".equals(cruise.getHost()) && query.contains("position=116.200000,39.700000"));
                check(query.contains("coordinate=wgs84") && query.contains("callnative=0"));
            } else {
                check("api.map.baidu.com".equals(cruise.getHost()) && query.contains("location=39.700000,116.200000"));
                check(query.contains("coord_type=wgs84") && query.contains("output=html"));
            }
        }
        System.out.println("Passed key-free car cruise URL checks for both map providers");
        System.out.println("Passed Baidu and AMap request, coordinate, POI, credential namespace, route and error checks");
        System.out.println("Passed Android navigation geometry, turnarounds, intersections and API route parsing");
    }
}
