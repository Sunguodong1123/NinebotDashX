package app.ninebot.dash;

import org.json.*;
import java.util.*;

final class RideRoute {
    static final class Point {
        final double lon,lat;
        Point(double lon,double lat) { this.lon=lon; this.lat=lat; }
        String query() { return String.format(Locale.US,"%.6f,%.6f",lon,lat); }
        String latitudeFirst() { return String.format(Locale.US,"%.6f,%.6f",lat,lon); }
        static Point parse(String pair) {
            String[] p=pair.split(",");
            if (p.length!=2) return null;
            try {
                double x=Double.parseDouble(p[0]), y=Double.parseDouble(p[1]);
                return Math.abs(x)<=180 && Math.abs(y)<=85 ? new Point(x,y) : null;
            } catch (NumberFormatException e) { return null; }
        }
        static Point gps(double lon,double lat) {
            if(lon<72.004||lon>137.8347||lat<0.8293||lat>55.8271) return new Point(lon,lat);
            double x=lon-105,y=lat-35, pi=Math.PI;
            double wave=(20*Math.sin(6*x*pi)+20*Math.sin(2*x*pi))*2/3;
            double a=-100+2*x+3*y+.2*y*y+.1*x*y+.2*Math.sqrt(Math.abs(x))+wave;
            double b=300+x+2*y+.1*x*x+.1*x*y+.1*Math.sqrt(Math.abs(x))+wave;
            double dy=a+(20*Math.sin(y*pi)+40*Math.sin(y*pi/3)+160*Math.sin(y*pi/12)+320*Math.sin(y*pi/30))*2/3;
            double dx=b+(20*Math.sin(x*pi)+40*Math.sin(x*pi/3)+150*Math.sin(x*pi/12)+300*Math.sin(x*pi/30))*2/3;
            double r=lat*pi/180,m=1-.006693421622965943*Math.pow(Math.sin(r),2);
            return new Point(lon+dx*180*Math.sqrt(m)/(6378245*Math.cos(r)*pi),
                    lat+dy*180*m*Math.sqrt(m)/(6378245*(1-.006693421622965943)*pi));
        }
        double east(Point origin) { return (lon-origin.lon)*111320*Math.cos(Math.toRadians(origin.lat)); }
        double north(Point origin) { return (lat-origin.lat)*111320; }
        double meters(Point origin) { return Math.hypot(east(origin),north(origin)); }
    }
    static final class Step {
        final double end;
        final String action,road;
        Step(double end,String action,String road) { this.end=end;this.action=action;this.road=road; }
    }
    static final class Match {
        final int segment;
        final double along,gap,bearing;
        final Point center;
        Match(int segment,double along,double gap,Point center,double bearing) {
            this.segment=segment;this.along=along;this.gap=gap;this.center=center;this.bearing=bearing;
        }
    }
    final List<Point> points=new ArrayList<>();
    final List<Double> lengths=new ArrayList<>();
    final List<Step> steps=new ArrayList<>();
    final double total,seconds;
    static String string(JSONObject obj,String name) { return obj!=null && obj.opt(name) instanceof String ? obj.optString(name) : ""; }
    RideRoute(JSONObject path) throws JSONException {
        this(path, NavigationProvider.AMAP);
    }
    RideRoute(JSONObject path, NavigationProvider provider) throws JSONException {
        boolean baidu = provider == NavigationProvider.BAIDU;
        JSONArray raw=path.getJSONArray("steps");
        double along=0;
        for(int i=0;i<raw.length();i++) {
            JSONObject step=raw.getJSONObject(i);
            double start=along;
            for(String pair:string(step,baidu ? "path" : "polyline").split(";")) {
                Point p=Point.parse(pair);
                if(p==null) continue;
                if(!points.isEmpty()) {
                    double gap=p.meters(points.get(points.size()-1));
                    if(gap==0) continue;
                    along+=gap;
                }
                points.add(p);lengths.add(along);
            }
            if(along<=start) continue;
            String action=baidu ? string(step,"turn_type") : string(step.optJSONObject("navi"),"action");
            String hint=string(step,baidu ? "instructions" : "instruction").replaceAll("<[^>]+>","");
            steps.add(new Step(along,action.isEmpty()?hint:action,string(step,baidu ? "name":"road_name")));
        }
        if(points.size()<2 || steps.isEmpty()) throw new JSONException("地图服务未返回可导航的路线");
        total=along;
        JSONObject cost=path.optJSONObject("cost");
        seconds=baidu ? path.optDouble("duration",0) : cost==null?0:cost.optDouble("duration",0);
    }
    Match match(Point fix,double previous,double travel,Point from) {
        Match best=null;
        double bestScore=Double.POSITIVE_INFINITY;
        for(int i=1;i<points.size();i++) {
            Point a=points.get(i-1), b=points.get(i);
            double x=b.east(a), y=b.north(a), qx=fix.east(a), qy=fix.north(a);
            double t=Math.min(1,Math.max(0,(qx*x+qy*y)/Math.max(.000001,x*x+y*y)));
            double along=lengths.get(i-1)+t*(lengths.get(i)-lengths.get(i-1));
            double gap=Math.hypot(qx-t*x,qy-t*y);
            double jump=Math.max(0,Math.abs(along-previous)-Math.max(35,travel*2));
            double directionPenalty=0;
            if(from!=null && travel>=5) {
                double cosine=(fix.east(from)*x+fix.north(from)*y)/(travel*Math.max(.001,Math.hypot(x,y)));
                directionPenalty=Math.max(0,-cosine)*24;
            }
            double score=gap+directionPenalty+Math.min(90,jump*.65)+Math.min(20,Math.max(0,previous-along-12));
            if(score<bestScore) {
                bestScore=score;
                best=new Match(i,along,gap,new Point(a.lon+t*(b.lon-a.lon),a.lat+t*(b.lat-a.lat)),Math.atan2(x,y));
            }
        }
        return best;
    }
    static String arrow(String action) {
        if(action.contains("掉头")||action.contains("调头"))return "↶";
        if(action.contains("左"))return action.contains("前")?"↖":action.contains("后")?"↙":"←";
        if(action.contains("右"))return action.contains("前")?"↗":action.contains("后")?"↘":"→";
        return "↑";
    }
}
