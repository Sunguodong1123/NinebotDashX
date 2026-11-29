package app.ninebot.dash;

import android.content.*;
import android.graphics.*;
import android.location.Location;
import android.net.*;
import android.os.*;
import org.json.*;
import java.net.*;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.concurrent.*;

final class RideNavigation {
    static final int THEME=9;
    private static RideNavigation instance;
    static synchronized RideNavigation get(Context ctx) {
        if(instance==null)instance=new RideNavigation(ctx.getApplicationContext());
        return instance;
    }
    static final class Frame {
        String arrow="↑",road="";
        boolean active,arrived,near,off;
        double next,remaining,bearing;
        long eta;
        RideRoute.Point center=new RideRoute.Point(0,0);
        List<RideRoute.Point> line=Collections.emptyList();
    }
    static Frame demo() {
        Frame f=new Frame();f.active=true;f.arrow="←";f.road="望京街";
        double phase=SystemClock.elapsedRealtime()/1000.0%90;
        f.next=10*Math.max(1,Math.ceil((360-phase*3.9)/10));f.remaining=2900+f.next;
        f.eta=System.currentTimeMillis()+(long)(Math.ceil(f.remaining/360)*60000);
        f.center=new RideRoute.Point(116.4,39.9);f.line=Arrays.asList(f.center,new RideRoute.Point(116.4,39.9+f.next/111320),new RideRoute.Point(116.398,39.9+f.next/111320));
        return f;
    }
    static final class Tile {
        final RideRoute.Point center; final Bitmap image;
        Tile(RideRoute.Point p,Bitmap b){center=p;image=b;}
    }
    final SharedPreferences prefs;
    final Context context;
    final Handler main=new Handler(Looper.getMainLooper());
    private final ExecutorService network=Executors.newFixedThreadPool(3);
    private final OwnerKeys secret;
    private volatile String key="";
    private int searchID,planID,tileID,previousTheme=-1,misses;
    private boolean planning,loadingMap,routeBike;
    private long lastFix=-1,lastMap=-60000,lastPlan=-60000;
    private double progress;
    private RideRoute.Point latest,previous;
    private RideRoute route;
    JSONObject destination;
    volatile Tile tile;
    volatile Frame frame=new Frame();
    String message="", keyStatus="";
    boolean verifying;
    Runnable changed;
    JSONArray results=new JSONArray(),recent;
    RideNavigation(Context c) {
        context=c;prefs=c.getSharedPreferences("dash",0);secret=new OwnerKeys(c);
        try { byte[] data=secret.load("amap.web.v1");if(data!=null)key=new String(data,StandardCharsets.UTF_8); }
        catch(Exception ignored) {}
        try { recent=new JSONArray(prefs.getString("nav.recent","[]")); } catch(JSONException e){recent=new JSONArray();}
    }
    boolean hasKey(){return !key.isEmpty();}
    String maskedKey() { return key.length()>8 ? key.substring(0,4)+"****"+key.substring(key.length()-4) : "••••"; }
    String distance(JSONObject p) {
        RideRoute.Point point=RideRoute.Point.parse(p.optString("location"));
        return point!=null && latest!=null && SystemClock.elapsedRealtime()-lastFix<30000 ? Ride.fmt("%.1fkm",point.meters(latest)/1000) : "";
    }
    void clearRecent() { recent=new JSONArray();prefs.edit().remove("nav.recent").apply();say(""); }
    void removeKey() {
        if(verifying)return;
        try {secret.save("amap.web.v1",new byte[0]);key="";keyStatus="";search("");stop();}
        catch(Exception e){keyStatus="移除 Key 失败";say("");}
    }
    void verify(String value,Runnable success) {
        final String candidate=value.trim();
        if(candidate.isEmpty()||verifying)return;
        verifying=true;keyStatus="正在验证 Key…";say("");
        network.execute(()->{
            try {
                parseJSON(fetchUsing(candidate,"/v3/assistant/inputtips","keywords","地铁站","datatype","poi"));
                secret.save("amap.web.v1",candidate.getBytes(StandardCharsets.UTF_8));
                main.post(()->{key=candidate;verifying=false;keyStatus="验证成功";success.run();say("");});
            }catch(Exception e){main.post(()->{verifying=false;keyStatus=error(e);say("");});}
        });
    }
    boolean streets(){return prefs.getBoolean("nav.streets",true);}
    void streets(boolean on){
        prefs.edit().putBoolean("nav.streets",on).apply();tileID++;loadingMap=false;tile=null;lastMap=-60000;if(on)updateMap();
    }
    private void say(String s) {message=s;if(changed!=null)changed.run();}
    boolean simple(){return prefs.getBoolean("nav.simple",false);}
    void simple(boolean on) {
        prefs.edit().putBoolean("nav.simple",on).apply();tileID++;loadingMap=false;tile=null;lastMap=-60000;if(!on)updateMap();
    }
    private byte[] fetch(String path,String... args)throws Exception {
        return fetchUsing(key,path,args);
    }
    private byte[] fetchUsing(String token,String path,String... args)throws Exception {
        if(token.isEmpty())throw new NavError("请先填写高德 Web 服务 Key");
        Uri.Builder uri=new Uri.Builder().scheme("https").authority("restapi.amap.com").path(path).appendQueryParameter("key",token);
        for(int i=0;i<args.length;i+=2) if(!args[i+1].isEmpty())uri.appendQueryParameter(args[i],args[i+1]);
        URL url=new URL(uri.build().toString());
        ConnectivityManager cm=context.getSystemService(ConnectivityManager.class);
        Network chosen=cm.getActiveNetwork();
        if(!validated(cm,chosen))for(Network n:cm.getAllNetworks()){if(validated(cm,n)){chosen=n;break;}}
        HttpURLConnection con=(HttpURLConnection)(chosen==null?url.openConnection():chosen.openConnection(url));
        con.setConnectTimeout(7000);con.setReadTimeout(9000);con.setInstanceFollowRedirects(false);con.setUseCaches(false);
        try {
            if(con.getResponseCode()!=200)throw new NavError("高德网络请求失败");
            try(InputStream in=con.getInputStream();ByteArrayOutputStream out=new ByteArrayOutputStream()) {
                byte[] b=new byte[8192];int n;
                while((n=in.read(b))!=-1){if(out.size()+n>4*1024*1024)throw new IOException();out.write(b,0,n);}
                return out.toByteArray();
            }
        }finally{con.disconnect();}
    }
    private static boolean validated(ConnectivityManager cm,Network n) {
        NetworkCapabilities cap=cm.getNetworkCapabilities(n);
        return cap!=null&&cap.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)&&cap.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET);
    }
    static final class NavError extends Exception {NavError(String s){super(s);}}
    private JSONObject json(String path,String... args)throws Exception{
        return parseJSON(fetch(path,args));
    }
    private static JSONObject parseJSON(byte[] bytes)throws Exception {
        JSONObject obj=new JSONObject(new String(bytes,StandardCharsets.UTF_8));
        if(!"1".equals(obj.optString("status")))throw new NavError("高德返回 "+obj.optString("infocode","无有效结果"));
        return obj;
    }
    private static String error(Exception e){return e instanceof NavError?e.getMessage():"无法读取高德数据，请检查网络与路线";}
    void search(String query) {
        final int id=++searchID;results=new JSONArray();
        if(query.trim().isEmpty()){say("");return;}
        final String loc=latest!=null && SystemClock.elapsedRealtime()-lastFix<20000?latest.query():"";
        main.postDelayed(()->{
            if(id!=searchID)return;
            network.execute(()->{
                try {
                    JSONArray tips=json("/v3/assistant/inputtips","keywords",query,"datatype","poi","location",loc).optJSONArray("tips"),found=new JSONArray();
                    if(tips!=null)for(int i=0;i<tips.length();i++){JSONObject tip=tips.optJSONObject(i);
                        if(tip!=null&&!RideRoute.string(tip,"name").isEmpty()&&RideRoute.Point.parse(RideRoute.string(tip,"location"))!=null)
                            found.put(new JSONObject().put("name",tip.getString("name")).put("district",RideRoute.string(tip,"district")) .put("address",RideRoute.string(tip,"address")).put("location",tip.getString("location")));}
                    main.post(()->{if(id==searchID){results=found;say(found.length()==0?"没有找到地点，请加上城市或街道名":"");}});
                }catch(Exception e){main.post(()->{if(id==searchID)say(error(e));});}
            });
        },350);
    }
    static String turn(String arrow) {
        switch(arrow){case "←":return "左转";case "→":return "右转";case "↖":return "向左前方";case "↗":return "向右前方";case "↙":return "向左后方";case "↘":return "向右后方";case "↶":return "掉头";default:return "直行";}
    }
    String summary(){
        Frame f=frame;
        return Ride.fmt("剩余 %.1f 公里",f.remaining/1000)+(f.eta>0?" · 约 "+Math.max(0,(long)Math.ceil((f.eta-System.currentTimeMillis())/60000.0))+" 分钟":"")
                +" · "+(f.arrived?"已到达终点":f.off?"偏航重算":Math.round(f.next)+" 米后"+turn(f.arrow));
    }
    void start(JSONObject place) {
        if(latest==null || SystemClock.elapsedRealtime()-lastFix>15000){say("正在等待精确定位，请到开阔处重试");return;}
        plan(place,latest,prefs.getBoolean("nav.bike",false),false);
    }
    private void plan(JSONObject place,RideRoute.Point origin,boolean bike,boolean again) {
        int id=++planID;planning=true;say(again?"正在重新规划路线":"正在规划路线");
        network.execute(()->{
            try {
                JSONObject obj=json("/v5/direction/"+(bike?"bicycling":"electrobike"),"origin",origin.query(),"destination",place.getString("location"),"show_fields","cost,navi,polyline");
                JSONArray paths=obj.getJSONObject("route").optJSONArray("paths");
                if(paths==null||paths.length()==0)throw new NavError("没有可用的骑行路线");
                RideRoute parsed=new RideRoute(paths.getJSONObject(0));
                main.post(()->{
                    if(id!=planID)return;
                    route=parsed;routeBike=bike;destination=place;progress=0;previous=null;misses=0;frame=new Frame();
                    JSONArray hist=new JSONArray().put(place);
                    for(int i=0;i<recent.length()&&hist.length()<5;i++){JSONObject p=recent.optJSONObject(i);if(p!=null&&!p.optString("location").equals(place.optString("location")))hist.put(p);}
                    recent=hist;if(previousTheme<0)previousTheme=prefs.getInt("theme",3);
                    prefs.edit().putString("nav.recent",hist.toString()).putInt("theme",THEME).apply();
                    tileID++;tile=null;loadingMap=false;lastMap=-60000;planning=false;searchID++;results=new JSONArray();
                    update(latest==null?origin:latest,true);say(frame.arrived?"已到达目的地":"路线已就绪："+place.optString("name"));
                });
            }catch(Exception e){main.post(()->{if(id==planID){planning=false;say(error(e));}});}
        });
    }
    void stop() {
        planID++;tileID++;planning=loadingMap=false;route=null;destination=null;tile=null;frame=new Frame();previous=null;
        if(previousTheme>=0&&prefs.getInt("theme",3)==THEME)prefs.edit().putInt("theme",previousTheme).apply();
        previousTheme=-1;say("");
    }
    void locate(Location fix) {
        long stamp=fix.getElapsedRealtimeNanos()/1000000,age=SystemClock.elapsedRealtime()-stamp;
        if(age<0||age>12000||!fix.hasAccuracy()||fix.getAccuracy()>40||stamp<=lastFix)return;
        latest=RideRoute.Point.gps(fix.getLongitude(),fix.getLatitude());lastFix=stamp;
        if(route==null){
            Frame f=new Frame();f.center=latest;f.bearing=fix.hasBearing()?Math.toRadians(fix.getBearing()):frame.bearing;
            frame=f;if(prefs.getInt("theme",3)==THEME)updateMap();
        }else update(latest,fix.getAccuracy()<=30);
    }
    private void update(RideRoute.Point p,boolean accurate) {
        if(route==null||frame.arrived)return;
        RideRoute.Match m=route.match(p,progress,previous==null?0:previous.meters(p),previous);previous=p;
        long now=SystemClock.elapsedRealtime();
        if(m.gap>55) {
            if(accurate)misses++;
            if(misses>=3) {
                Frame off=new Frame();off.active=true;off.off=true;off.remaining=route.total-progress;off.center=p;frame=off;
                if(!planning&&now-lastPlan>=25000){lastPlan=now;plan(destination,p,routeBike,true);}
            }
            return;
        }
        progress=m.along;misses=0;
        RideRoute.Step step=route.steps.get(route.steps.size()-1);
        for(RideRoute.Step s:route.steps)if(s.end>progress+2){step=s;break;}
        Frame f=new Frame();f.active=true;f.arrow=RideRoute.arrow(step.action);f.road=step.road.isEmpty()?step.action:step.road;
        f.next=Math.max(0,step.end-progress);f.remaining=Math.max(0,route.total-progress);
        f.near=f.remaining<100&&step.end==route.total;
        f.arrived=accurate&&f.remaining<22&&p.meters(route.points.get(route.points.size()-1))<25;
        f.center=m.center;f.bearing=m.bearing;
        ArrayList<RideRoute.Point> line=new ArrayList<>();line.add(m.center);
        for(int i=m.segment;i<route.points.size();i++){line.add(route.points.get(i));if(route.lengths.get(i)-progress>700)break;}
        f.line=line;
        if(route.seconds>0)f.eta=System.currentTimeMillis()+(long)(1000*route.seconds*f.remaining/route.total);
        frame=f;if(f.arrived)say("已到达目的地");updateMap();
    }
    private void updateMap() {
        long now=SystemClock.elapsedRealtime();
        if(!hasKey()||latest==null||(!frame.active&&prefs.getInt("theme",3)!=THEME)||!streets()||frame.arrived||simple()||loadingMap||now-lastMap<12000)return;
        RideRoute.Point center=frame.center;
        if(tile!=null&&tile.center.meters(center)<115)return;
        loadingMap=true;lastMap=now;int id=++tileID;
        network.execute(()->{
            Bitmap image=null;
            try { byte[] bytes=fetch("/v3/staticmap","location",center.query(),"zoom","17","size","512*512","scale","1");
                image=BitmapFactory.decodeByteArray(bytes,0,bytes.length); }catch(Exception ignored){}
            Bitmap result=image;
            main.post(()->{if(id!=tileID)return;loadingMap=false;if(result!=null&&!simple())tile=new Tile(center,result);});
        });
    }
}
