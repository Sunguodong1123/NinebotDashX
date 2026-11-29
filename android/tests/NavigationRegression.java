package app.ninebot.dash;

import org.json.*;

public final class NavigationRegression {
    private static RideRoute route(String... lines)throws Exception {
        JSONArray steps=new JSONArray();
        for(String p:lines)steps.put(new JSONObject().put("polyline",p).put("navi",new JSONObject().put("action","左转")).put("road_name","测试路"));
        return new RideRoute(new JSONObject().put("steps",steps).put("cost",new JSONObject().put("duration","400")));
    }
    private static void check(boolean value){if(!value)throw new AssertionError();}
    public static void main(String[] args)throws Exception {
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
        System.out.println("Passed Android navigation geometry, turnarounds, intersections and API route parsing");
    }
}
