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
    static final String ENABLED_KEY="nav.enabled";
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
        final RideRoute.Point center; final Bitmap image; final boolean baidu;
        Tile(RideRoute.Point p,Bitmap b,boolean baidu){center=p;image=b;this.baidu=baidu;}
    }
    final SharedPreferences prefs;
    final Context context;
    final MapCompass compass;
    private volatile float lastCourse=Float.NaN;
    final Handler main=new Handler(Looper.getMainLooper());
    private final ExecutorService network=Executors.newFixedThreadPool(3);
    private final OwnerKeys secret;
    private String key="";
    NavigationProvider provider;
    private int searchID,planID,tileID,themeBeforeCar=-1,misses;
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
        context=c;compass=new MapCompass(c);prefs=c.getSharedPreferences("dash",0);secret=new OwnerKeys(c);
        compass.setEnabled(enabled());
        provider = "baidu".equals(prefs.getString("nav.provider","")) ? NavigationProvider.BAIDU : NavigationProvider.AMAP;
        loadProfile();
    }
    private void loadProfile() {
        key="";
        if (car()) { recent=new JSONArray(); return; }
        try { byte[] data=secret.load(provider.keySlot);if(data!=null)key=new String(data,StandardCharsets.UTF_8); }
        catch(Exception ignored) {}
        try { recent=new JSONArray(prefs.getString(provider.history,"[]")); } catch(JSONException e){recent=new JSONArray();}
    }
    void select(NavigationProvider value) {
        if(verifying || provider==value)return;
        searchID++;results=new JSONArray();if(!car())stop();
        provider=value;prefs.edit().putString("nav.provider",value==NavigationProvider.BAIDU?"baidu":"amap").apply();
        loadProfile();keyStatus="";lastPlan=lastMap=-60000;
        tileID++;loadingMap=false;tile=null;resetCruise();
        if(latest!=null){frame.center=latest;updateMap();}
        say("");
    }
    boolean enabled(){ return prefs.getBoolean(ENABLED_KEY,true); }
    void setEnabled(boolean value) {
        if (enabled()==value) return;
        prefs.edit().putBoolean(ENABLED_KEY,value).apply();
        compass.setEnabled(value);
        if (value) return;
        searchID++; results=new JSONArray();
        stop(false);
        resetCruise();
    }
    boolean car(){ return prefs.getBoolean("nav.car",false); }
    boolean followProvider() { return prefs.getBoolean("nav.followProvider",true); }
    boolean headingUp() { return prefs.getBoolean("nav.headingUp",true); }
    void followProvider(boolean follow) {
        if(followProvider()==follow)return;
        prefs.edit().putBoolean("nav.followProvider",follow).apply();resetCruise();say("");
    }
    String basemapDescription() {
        return followProvider() ? provider.label + "地图网页版" : "OpenStreetMap";
    }
    double travelDegrees(double fallback) {
        Location fix=rawFix;
        if(fix!=null && SystemClock.elapsedRealtime()-fix.getElapsedRealtimeNanos()/1000000<12000 && reliableCourse(fix))
            return fix.getBearing();
        float sensor=compass.degrees();
        if(Float.isFinite(sensor))return sensor;
        return Float.isFinite(lastCourse)?lastCourse:fallback;
    }
    private boolean reliableCourse(Location fix){
        return fix.hasSpeed() && fix.getSpeed()>=1.2f && fix.hasBearing() &&
                (!fix.hasBearingAccuracy() || fix.getBearingAccuracyDegrees()<45);
    }
    int mode(){ return car()?2:prefs.getBoolean("nav.bike",false)?1:0; }
    volatile CarCruiseMap cruise;
    volatile CruiseMapPage webPage;
    volatile Location rawFix;
    volatile boolean cruiseFailed;
    private long cruiseAt = -60000;
    private int cruiseID;
    private boolean cruiseLoading;
    void setMode(int mode) {
        if (mode == mode()) return;
        searchID++; results = new JSONArray();
        stop();
        SharedPreferences.Editor edit = prefs.edit().putBoolean("nav.car",mode == 2);
        if (mode == 2) {
            if (Dashboard.selectedStoreTheme(context, prefs) == null) {
                themeBeforeCar = Dashboard.builtInIndex(prefs);
                edit.putInt("theme", THEME);
            }
        } else edit.putBoolean("nav.bike", mode == 1);
        edit.apply();
        loadProfile();
        resetCruise();
        say("");
    }
    private void resetCruise() {
        if (webPage != null) webPage.reset();
        cruiseID++; cruiseLoading=false; cruiseAt=-60000; cruise=null; cruiseFailed=false;
        updateCruise();
    }
    private void updateCruise() {
        Location fix = rawFix;
        long now = SystemClock.elapsedRealtime();
        if (!enabled() || !car() || !Dashboard.selectedUsesMap(context, prefs) || fix==null || now-fix.getElapsedRealtimeNanos()/1000000>30000
            || LocalCarLifeService.running()) return;
        if (followProvider()) {
            if (webPage != null) webPage.locate(fix, provider);
            return;
        }
        if (cruiseLoading || now-cruiseAt<(cruiseFailed?30000:4000)) return;
        if (cruise != null && cruise.origin.distanceTo(fix)<55) return;
        int id=++cruiseID;
        boolean pitched=mapMode()==PERSPECTIVE;
        cruiseLoading=true; cruiseAt=now;
        network.execute(()->{
            CarCruiseMap result;
            try { result=CarCruiseMap.load(this,fix,pitched?576:432,pitched?576:432); }
            catch (Exception error) { result=null; }
            CarCruiseMap loaded=result;
            main.post(()->{if (id==cruiseID) {
                cruiseLoading=false; cruiseFailed=loaded==null;
                if(loaded!=null)cruise=loaded;
            }});
        });
    }
    boolean hasKey(){return !key.isEmpty();}
    String maskedKey() { return key.length()>8 ? key.substring(0,4)+"****"+key.substring(key.length()-4) : "••••"; }
    String distance(JSONObject p) {
        RideRoute.Point point=RideRoute.Point.parse(p.optString("location"));
        return point!=null && latest!=null && SystemClock.elapsedRealtime()-lastFix<30000 ? Ride.fmt("%.1fkm",point.meters(latest)/1000) : "";
    }
    void clearRecent() { recent=new JSONArray();prefs.edit().remove(provider.history).apply();say(""); }
    void removeKey() {
        if(verifying)return;
        try {secret.save(provider.keySlot,new byte[0]);key="";keyStatus="";search("");if(!car())stop();resetCruise();}
        catch(Exception e){keyStatus="移除 Key 失败";say("");}
    }
    void verify(String value,Runnable success) {
        final String candidate=value.trim();
        if(car()||candidate.isEmpty()||verifying)return;
        final NavigationProvider source=provider;
        verifying=true;keyStatus="正在验证 Key…";say("");
        network.execute(()->{
            try {
                source.json(fetch(source,candidate,source.search("地铁站",null,"北京")));
                secret.save(source.keySlot,candidate.getBytes(StandardCharsets.UTF_8));
                main.post(()->{key=candidate;verifying=false;keyStatus="验证成功";resetCruise();success.run();say("");});
            }catch(Exception e){main.post(()->{verifying=false;keyStatus=error(e);say("");});}
        });
    }
    boolean streets(){return prefs.getBoolean("nav.streets",true);}
    void streets(boolean on){
        prefs.edit().putBoolean("nav.streets",on).apply();tileID++;loadingMap=false;tile=null;lastMap=-60000;if(on)updateMap();
    }
    private void say(String s) {message=s;if(changed!=null)changed.run();}
    static final int FLAT=0, PERSPECTIVE=1, SIMPLE=2;
    int mapMode() { return prefs.getInt("nav.mapMode",prefs.getBoolean("nav.simple",false)?SIMPLE:FLAT); }
    boolean simple(){return mapMode()==SIMPLE;}
    void setMapMode(int mode) {
        if (mode==mapMode()) return;
        prefs.edit().putInt("nav.mapMode",mode).apply();
        tileID++;loadingMap=false;tile=null;lastMap=-60000;updateMap();resetCruise();
    }
    private byte[] fetch(NavigationProvider source, String token, NavigationProvider.Request request)throws Exception {
        if(token.isEmpty())throw new NavigationProvider.Error("请先配置" + source.label + "地图凭据");
        Uri.Builder uri=new Uri.Builder().scheme("https").authority(source.host).path(request.path)
                .appendQueryParameter(source==NavigationProvider.BAIDU ? "ak" : "key",token);
        String[] args=request.params;
        for(int i=0;i<args.length;i+=2) if(!args[i+1].isEmpty())uri.appendQueryParameter(args[i],args[i+1]);
        URL url=new URL(uri.build().toString());
        HttpURLConnection con=openNetwork(url);
        con.setUseCaches(false);
        try {
            if(con.getResponseCode()!=200)throw new NavigationProvider.Error(source.label + "网络请求失败");
            try(InputStream in=con.getInputStream();ByteArrayOutputStream out=new ByteArrayOutputStream()) {
                byte[] b=new byte[8192];int n;
                while((n=in.read(b))!=-1){if(out.size()+n>4*1024*1024)throw new IOException();out.write(b,0,n);}
                return out.toByteArray();
            }
        }finally{con.disconnect();}
    }
    HttpURLConnection openNetwork(URL url) throws IOException {
        ConnectivityManager cm=context.getSystemService(ConnectivityManager.class);
        Network chosen=cm.getActiveNetwork();
        if(!validated(cm,chosen))for(Network n:cm.getAllNetworks()){if(validated(cm,n)){chosen=n;break;}}
        HttpURLConnection con=(HttpURLConnection)(chosen==null?url.openConnection():chosen.openConnection(url));
        con.setConnectTimeout(7000);con.setReadTimeout(9000);con.setInstanceFollowRedirects(false);
        return con;
    }
    private static boolean validated(ConnectivityManager cm,Network n) {
        NetworkCapabilities cap=cm.getNetworkCapabilities(n);
        return cap!=null&&cap.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)&&cap.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET);
    }
    private static String error(Exception e){return e instanceof NavigationProvider.Error ? e.getMessage() : "无法读取地图数据，请检查网络与路线";}
    void search(String query) { search(query,""); }
    void search(String query, String city) {
        if(!enabled())return;
        final int id=++searchID;results=new JSONArray();
        if(query.trim().isEmpty()){say("");return;}
        final RideRoute.Point near=SystemClock.elapsedRealtime()-lastFix<20000 ? latest : null;
        final NavigationProvider source=provider;
        final String token=key;
        main.postDelayed(()->{
            if(id!=searchID)return;
            network.execute(()->{
                try {
                    JSONObject response=source.json(fetch(source,token,source.search(query,near,city.trim())));
                    JSONArray found=source.places(response);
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
        if(!enabled()||car())return;
        if(latest==null || SystemClock.elapsedRealtime()-lastFix>15000){say("正在等待精确定位，请到开阔处重试");return;}
        plan(place,latest,prefs.getBoolean("nav.bike",false),false);
    }
    private void plan(JSONObject place,RideRoute.Point origin,boolean bike,boolean again) {
        int id=++planID;planning=true;say(again?"正在重新规划路线":"正在规划路线");
        final NavigationProvider source=provider;
        final String token=key;
        network.execute(()->{
            try {
                RideRoute.Point end=RideRoute.Point.parse(place.optString("location"));
                if(end==null)throw new NavigationProvider.Error("目的地坐标无效");
                JSONObject response=source.json(fetch(source,token,source.directions(origin,end,bike)));
                RideRoute parsed=source.route(response);
                main.post(()->{
                    if(id!=planID)return;
                    route=parsed;routeBike=bike;destination=place;progress=0;previous=null;misses=0;frame=new Frame();
                    JSONArray hist=new JSONArray().put(place);
                    for(int i=0;i<recent.length()&&hist.length()<5;i++){JSONObject p=recent.optJSONObject(i);if(p!=null&&!p.optString("location").equals(place.optString("location")))hist.put(p);}
                    recent=hist;
                    prefs.edit().putString(source.history,hist.toString()).apply();
                    tileID++;tile=null;loadingMap=false;lastMap=-60000;planning=false;searchID++;results=new JSONArray();
                    update(latest==null?origin:latest,true);say(frame.arrived?"已到达目的地":"路线已就绪："+place.optString("name"));
                });
            }catch(Exception e){main.post(()->{if(id==planID){planning=false;say(error(e));}});}
        });
    }
    void stop() {
        stop(true);
    }
    private void stop(boolean restoreTheme) {
        planID++;tileID++;planning=loadingMap=false;route=null;destination=null;tile=null;frame=new Frame();previous=null;
        if (restoreTheme && themeBeforeCar >= 0 && Dashboard.selectedStoreTheme(context, prefs) == null
            && Dashboard.builtInIndex(prefs) == THEME) prefs.edit().putInt("theme", themeBeforeCar).apply();
        themeBeforeCar=-1;say("");
    }
    void locate(Location fix) {
        if(!enabled())return;
        long stamp=fix.getElapsedRealtimeNanos()/1000000,age=SystemClock.elapsedRealtime()-stamp;
        if(age<0||age>12000||!fix.hasAccuracy()||fix.getAccuracy()>40||stamp<=lastFix)return;
        rawFix=new Location(fix);
        compass.location(fix);
        if(reliableCourse(fix))lastCourse=fix.getBearing();
        latest=RideRoute.Point.gps(fix.getLongitude(),fix.getLatitude());lastFix=stamp;
        if(route==null){
            Frame f=new Frame();f.center=latest;f.bearing=fix.hasBearing()?Math.toRadians(fix.getBearing()):frame.bearing;
            frame=f;if(car())updateCruise();else if(Dashboard.selectedUsesMap(context, prefs))updateMap();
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
        if(!enabled()||car()||!hasKey()||latest==null||(!frame.active&&!Dashboard.selectedUsesMap(context, prefs))||!streets()||frame.arrived||(simple()&&frame.active)||loadingMap||now-lastMap<12000)return;
        RideRoute.Point center=frame.center;
        if(tile!=null&&tile.center.meters(center)<115)return;
        loadingMap=true;lastMap=now;int id=++tileID;
        final NavigationProvider source=provider;
        final String token=key;
        network.execute(()->{
            Bitmap image=null;
            try { byte[] bytes=fetch(source,token,source.tile(center));
                image=BitmapFactory.decodeByteArray(bytes,0,bytes.length); }catch(Exception ignored){}
            Bitmap result=image;
            main.post(()->{if(id!=tileID)return;loadingMap=false;if(result!=null&&!(simple()&&frame.active))tile=new Tile(center,result,source==NavigationProvider.BAIDU);});
        });
    }
}
