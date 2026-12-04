package app.ninebot.dash;

import android.content.*;
import android.content.res.AssetManager;
import android.graphics.*;
import android.net.Uri;
import android.os.Build;
import android.util.LruCache;
import com.zyfzsi.ninebotdash.renderer.AdaptiveTextContrast;
import com.zyfzsi.ninebotdash.renderer.DashRect;
import org.json.*;
import java.io.*;
import java.util.*;

final class Dashboard {
    static final String[] IDS = GeneratedDashboardThemeRegistry.ids;
    static final String[] NAMES = GeneratedDashboardThemeRegistry.names;
    static final String[] SUBTITLES = GeneratedDashboardThemeRegistry.subtitles;
    static final String WARP_TUNNEL = "warpTunnel";
    static final int[] LIMITS={25,40,60,80,100,120};
    static final String NOS_TRIGGER_KEY = "nosTriggerMode";
    static final String NOS_STYLE_KEY = "nosEffectStyle";
    static final String NOS_EFFECT_STRENGTH_KEY = "nosEffectStrength";
    static final int NOS_EFFECT_PERCENT_STEP = 10;
    static final int MAX_NOS_EFFECT_PERCENT = 200;

    static int nosEffectPercent(SharedPreferences prefs) {
        int percent = Math.max(0, Math.min(MAX_NOS_EFFECT_PERCENT, prefs.getInt(NOS_EFFECT_STRENGTH_KEY, 100)));
        return Math.round((float) percent / NOS_EFFECT_PERCENT_STEP) * NOS_EFFECT_PERCENT_STEP;
    }

    static int builtInIndex(SharedPreferences prefs) {
        int index = prefs.getInt("theme", 3);
        return index >= 0 && index < IDS.length ? index : 3;
    }

    static ThemeStore.Installed selectedStoreTheme(Context context, SharedPreferences prefs) {
        String id = prefs.getString(ThemeStore.SELECTION, null);
        return id == null ? null : ThemeStore.get(context).find(id);
    }

    static String selectedId(Context context, SharedPreferences prefs) {
        ThemeStore.Installed selected = selectedStoreTheme(context, prefs);
        return selected == null ? IDS[builtInIndex(prefs)] : ThemeStore.PREFIX + selected.getEntry().getId();
    }

    static boolean selectedUsesMap(Context context, SharedPreferences prefs) {
        ThemeStore.Installed selected = selectedStoreTheme(context, prefs);
        return selected == null ? builtInIndex(prefs) == RideNavigation.THEME : selected.getTheme().getHasNavigation();
    }

    private static final Typeface TIRE_PRESSURE_FONT = Typeface.create("sans-serif-black", Typeface.NORMAL);
    private static final Typeface TIRE_TEMPERATURE_FONT = Build.VERSION.SDK_INT >= Build.VERSION_CODES.P
            ? Typeface.create(Typeface.DEFAULT, 800, false) : Typeface.DEFAULT_BOLD;
    private final NavigationHUD navHUD=new NavigationHUD();
    private final SyncedDashboardThemes syncedThemes=new SyncedDashboardThemes();
    private final DashboardNOS nos=new DashboardNOS();
    private final NitroWarpEffect nitroWarp = new NitroWarpEffect();
    private NitroSimulation nitroSimulation;
    private boolean factoryNitroSeen;
    private String lastTriggerMode = "";

    private final Context context;
    private final SharedPreferences prefs;
    private final AssetManager assets;
    private final Paint p=new Paint(Paint.ANTI_ALIAS_FLAG|Paint.FILTER_BITMAP_FLAG);
    private final Paint wallpaperPaint=new Paint(Paint.ANTI_ALIAS_FLAG|Paint.FILTER_BITMAP_FLAG);
    private final Rect glyph=new Rect();
    private final Paint tireText = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final LruCache<String,Bitmap> images=new LruCache<String,Bitmap>(12*1024){
        protected int sizeOf(String k, Bitmap v){return Math.max(1,v.getAllocationByteCount()/1024);}
    };
    private String id="", ordinaryWallpaperUri="";
    private JSONObject layouts, layers;
    private int selectedLimit;
    private List<Slot> slots=new ArrayList<>();
    private Bitmap backdrop, wallpaperFrame;
    private WallpaperMedia ordinaryWallpaper = WallpaperMedia.EMPTY;
    private WallpaperMedia visibleWallpaper = WallpaperMedia.EMPTY;
    private long wallpaperPlayhead;
    Dashboard(Context ctx){
        context=ctx.getApplicationContext();
        assets=context.getAssets();
        prefs=context.getSharedPreferences("dash",Context.MODE_PRIVATE);
        tireText.setTextSize(100);
    }
    static final class Slot{
        final String value;final float x,y,w,h;final int color,align;final boolean italic,outline;final Typeface font;
        Slot(JSONArray a)throws JSONException{
            value=a.getString(0);x=(float)a.getDouble(1);y=(float)a.getDouble(2);w=(float)a.getDouble(3);h=(float)a.getDouble(4);
            color=(int)Long.parseLong(a.getString(5),16);align=a.getInt(6);italic=a.getBoolean(7);outline=a.getBoolean(9);
            font=Typeface.create(a.getDouble(8)>.5?"sans-serif-black":"sans-serif-medium",Typeface.NORMAL);
        }
        String value(Ride r, LivePowerDisplay powerDisplay){
            if(value.equals("{power}"))
                return Double.isFinite(r.power) ? powerDisplay.integerValue(r.power)+" "+powerDisplay.getUnit()
                    : Ride.fmt("%+.2f G",r.g);
            if(value.equals("{levelCN}") && !Double.isFinite(r.power))return "纵向加速度";
            if(value.equals("车电"))return "电量";
            if(value.equals("骑行时长"))return r.field("timeLabel");
            int start=value.indexOf('{');if(start<0)return value;
            StringBuilder result=new StringBuilder();int pos=0;
            while(start>=0){int end=value.indexOf('}',start);result.append(value,pos,start).append(r.field(value.substring(start+1,end)));pos=end+1;start=value.indexOf('{',pos);}
            return result.append(value,pos,value.length()).toString();
        }
    }
    private JSONObject json(String file)throws Exception{
        try(InputStream in=assets.open(file);ByteArrayOutputStream data=new ByteArrayOutputStream()){
            byte[] buf=new byte[8192];for(int n;(n=in.read(buf))!=-1;)data.write(buf,0,n);
            return new JSONObject(data.toString("UTF-8"));
        }
    }
    private Bitmap image(String name)throws IOException{
        String path=id+"/"+name+".png";Bitmap bitmap=images.get(path);
        if(bitmap==null){try(InputStream in=assets.open(path)){bitmap=BitmapFactory.decodeStream(in);}
            if(bitmap==null)throw new IOException(path);bitmap.setDensity(Bitmap.DENSITY_NONE);images.put(path,bitmap);}
        return bitmap;
    }
    private void layer(Canvas c,String key)throws Exception{
        JSONArray xy=layers.optJSONArray(key);if(xy!=null)c.drawBitmap(image(key),xy.getInt(0),xy.getInt(1),null);
    }
    private void prepare(String theme,int limit)throws Exception{
        if(!theme.equals(id)){id=theme;layouts=json(id+"/text.json");layers=json(id+"/layers.json");backdrop=image("base");selectedLimit=0;}
        if(selectedLimit!=limit){
            JSONArray rows=layouts.getJSONArray(String.valueOf(limit));slots=new ArrayList<>(rows.length());
            for(int i=0;i<rows.length();i++)slots.add(new Slot(rows.getJSONArray(i)));selectedLimit=limit;
        }
    }
    private boolean selectWallpaper(String theme, ThemeResources.Style style, long now, long releaseStart) {
        String ordinaryUri = prefs.getString(WallpaperMedia.preferenceKey(theme, false), "");
        if (ordinaryUri.isEmpty() && style.gif != null) ordinaryUri = Uri.fromFile(style.gif).toString();
        if (!ordinaryUri.equals(ordinaryWallpaperUri)) {
            ordinaryWallpaperUri = ordinaryUri;
            ordinaryWallpaper = WallpaperMedia.read(context, ordinaryUri);
        }
        String releaseUri = prefs.getString(WallpaperMedia.preferenceKey(theme, true), "");
        WallpaperMedia release = WallpaperMedia.nos(context, releaseUri);
        Bitmap releaseFrame = release.motionMime == null ? null
            : MotionWallpaper.NOS.frame(context, releaseUri, release.motionMime, now, releaseStart);
        if (releaseStart >= 0 && release.canDraw(releaseFrame)) {
            visibleWallpaper = release;
            wallpaperFrame = releaseFrame;
            wallpaperPlayhead = now - releaseStart;
            return true;
        }
        visibleWallpaper = ordinaryWallpaper;
        wallpaperFrame = ordinaryWallpaper.motionMime == null ? null
            : MotionWallpaper.ORDINARY.frame(context, ordinaryWallpaperUri, ordinaryWallpaper.motionMime, now, -1);
        wallpaperPlayhead = now;
        return false;
    }

    private boolean hasWallpaper(){return visibleWallpaper.canDraw(wallpaperFrame);}

    void draw(Canvas canvas,Bitmap frame,Ride r,String theme,long now)throws Exception{
        ThemeStore.Installed installed = null;
        if (theme.startsWith(ThemeStore.PREFIX)) {
            installed = ThemeStore.get(context).find(theme.substring(ThemeStore.PREFIX.length()));
            if (installed == null) theme = IDS[builtInIndex(prefs)];
        }
        String nativeRenderer = installed == null ? null : installed.getNativeRendererId();
        ThemeStore.Theme storeTheme = installed != null && nativeRenderer == null ? installed.getTheme() : null;
        boolean reservesStatusRow = storeTheme != null && storeTheme.getVector() != null
            && storeTheme.getVector().getSchema() == 3;
        LivePowerDisplay powerDisplay=LivePowerDisplay.fromPreferences(prefs);
        ThemeResources.Style style=ThemeResources.current(context).themes.get(theme);
        if(style==null)style=ThemeResources.DEFAULT;
        String triggerMode = prefs.getString(NOS_TRIGGER_KEY, "auto");
        if (!triggerMode.equals(lastTriggerMode)) {
            lastTriggerMode = triggerMode;
            nitroSimulation = null;
        }
        factoryNitroSeen = r.authenticated && !r.demo && (factoryNitroSeen || r.hasFactoryNosSample());
        if (!r.demo && ("algorithm".equals(triggerMode) || ("auto".equals(triggerMode) && !factoryNitroSeen))) {
            if (nitroSimulation == null) nitroSimulation = new NitroSimulation();
            nitroSimulation.apply(r, now);
        } else {
            nitroSimulation = null;
        }
        long nosReleaseStart = r.nosReleaseStart(now);
        double nosStrength = nosEffectPercent(prefs) / 100.0;
        boolean hasNOSWallpaper = selectWallpaper(theme, style, now, nosReleaseStart);
        boolean purpleWarp = !hasNOSWallpaper && "purpleWarp".equals(prefs.getString(NOS_STYLE_KEY, "redGlow"));
        double redStrength = purpleWarp || hasNOSWallpaper ? 0 : nosStrength;
        boolean wallpaperVisible = hasWallpaper();
        AdaptiveTextContrast adaptiveText = wallpaperVisible ? new AdaptiveTextContrast(frame) : null;
        Ride.TireReadings tires=r.tires==null?Ride.TireReadings.EMPTY:r.tires;
        if(theme.equals("firefly")){
            prepare(theme,r.limit);
            canvas.drawBitmap(backdrop,0,0,null);
            drawWallpaper(canvas);
            nos.drawBackdrop(canvas, now, nosReleaseStart, r.nosGlowIntensity(now), redStrength, false, hasNOSWallpaper);
            drawFireflyLayers(canvas,r,now);
            for(Slot slot:slots)drawSlot(canvas,r,style,slot,powerDisplay,adaptiveText);
            nos.drawFireflyArc(canvas,r.nosPercent(now),r.nosReleasing(now));
            drawTires(canvas,theme,tires,new DashRect(20,373,184,39),adaptiveText);
        }else{
            RideNavigation nav=RideNavigation.get(context);
            // Original and vector layouts reserve the navigation viewport only while navigating.
            boolean navigationActive;
            if (nativeRenderer != null || (storeTheme != null && storeTheme.getVector() != null)) {
                navigationActive = nav.enabled() && (storeTheme == null || storeTheme.getHasNavigation())
                    && (nav.car() || nav.frame.active);
            } else {
                navigationActive = nav.enabled() && (storeTheme != null ? storeTheme.getHasNavigation()
                    : theme.equals("navHUD") || (!nav.car() && nav.frame.active));
            }
            int phoneBattery=navHUD.phonePercent(nav);
            String renderer = nativeRenderer == null ? theme : nativeRenderer;
            syncedThemes.draw(canvas,r,renderer,style,now,navigationActive,phoneBattery,powerDisplay,nos,
                redStrength,wallpaperVisible,hasNOSWallpaper,adaptiveText,()->drawWallpaper(canvas),
                viewport->navHUD.drawMapPanel(canvas,r,nav,viewport), storeTheme);
            if(wallpaperVisible && !reservesStatusRow){
                // The OEM status row uses the wallpaper's own brightness.
                canvas.save();
                canvas.clipRect(0,0,848,48);
                drawWallpaper(canvas);
                canvas.restore();
            }
        }
        if (purpleWarp && nosStrength > 0) {
            nitroWarp.draw(canvas, r, powerDisplay, now, nosReleaseStart, nosStrength);
        } else {
            nitroWarp.reset();
            if (!reservesStatusRow && nosReleaseStart >= 0 && !hasNOSWallpaper) {
                nos.drawCenterWaveKeepouts(canvas, now, nosReleaseStart, redStrength, theme.equals("daylight"));
            }
        }
        p.setStyle(Paint.Style.FILL);p.setTextSkewX(0);
    }
    private void drawWallpaper(Canvas canvas){
        if(!hasWallpaper())return;
        Movie movie=visibleWallpaper.movie;
        Bitmap image=wallpaperFrame!=null?wallpaperFrame:visibleWallpaper.image;
        int w=movie!=null?movie.width():image.getWidth(), h=movie!=null?movie.height():image.getHeight();
        if(w<=0||h<=0)return;
        float scale=Math.max(848f/w,480f/h);
        canvas.save();
        canvas.translate((848-w*scale)/2,(480-h*scale)/2);
        canvas.scale(scale,scale);
        if(movie!=null){
            // NOS GIFs are shared by the phone preview and the projection renderer.
            synchronized (movie) {
                movie.setTime((int)(wallpaperPlayhead%Math.max(1,movie.duration())));
                movie.draw(canvas,0,0,wallpaperPaint);
            }
        }
        else canvas.drawBitmap(image,null,new Rect(0,0,w,h),wallpaperPaint);
        canvas.restore();
    }
    private void drawTires(Canvas canvas,String theme,Ride.TireReadings tires,DashRect bounds,
                           AdaptiveTextContrast adaptiveText) {
        if(!tires.hasSample() || bounds.getWidth()<=0 || bounds.getHeight()<=0)return;
        boolean light="daylight".equals(theme);
        int numberInk=light?0xff101521:0xfff3f8ff;
        int unitInk=light?0xff303e55:0xffc6d4e7;
        float scale=(float)Math.min(1,Math.min(bounds.getWidth()/172,bounds.getHeight()/36));
        float column=Math.min((float)bounds.getWidth()/scale/2,100);
        canvas.save();
        canvas.clipRect((float)bounds.getMinX(),(float)bounds.getMinY(),(float)bounds.getMaxX(),(float)bounds.getMaxY());
        canvas.translate((float)bounds.getMidX(),(float)bounds.getMidY());
        canvas.scale(scale,scale);
        float left=-(column+82)/2;
        drawTireGroup(canvas,left,"F",tires.frontPressureText,tires.frontTemperatureText,
            tires.frontPressure,tires.frontTemperature,numberInk,unitInk,adaptiveText,light);
        drawTireGroup(canvas,left+column,"R",tires.rearPressureText,tires.rearTemperatureText,
            tires.rearPressure,tires.rearTemperature,numberInk,unitInk,adaptiveText,light);
        canvas.restore();
    }
    private void drawTireGroup(Canvas canvas,float x,String wheel,String pressure,String temperature,
                               double pressureBar,double temperatureC,int numberInk,int unitInk,
                               AdaptiveTextContrast adaptiveText,boolean light) {
        int level=Ride.TireReadings.alertLevel(pressureBar,temperatureC);
        int tempLevel=Ride.TireReadings.alertLevel(Double.NaN,temperatureC);
        int alertInk=tireAlertInk(level,numberInk,light);
        tireText.setTypeface(TIRE_PRESSURE_FONT);
        tireText.setColor(numberInk);
        drawTireInk(canvas,wheel,x,-8,16,16,Paint.Align.CENTER,adaptiveText);
        if(level>0){
            tireText.setColor(alertInk);
            canvas.drawCircle(x+8,13,2.5f,tireText);
        }
        tireText.setColor(Double.isFinite(pressureBar)?alertInk:numberInk);
        drawTireInk(canvas,pressure,x+18,-16,38,16,Paint.Align.RIGHT,adaptiveText);
        tireText.setTypeface(TIRE_TEMPERATURE_FONT);
        tireText.setColor(tireAlertInk(tempLevel,numberInk,light));
        drawTireInk(canvas,temperature,x+18,2,38,14,Paint.Align.RIGHT,adaptiveText);
        tireText.setColor(unitInk);
        drawTireInk(canvas,"bar",x+59,-10,23,10,Paint.Align.LEFT,adaptiveText);
        drawTireInk(canvas,"°C",x+59,6,23,10,Paint.Align.LEFT,adaptiveText);
    }
    private int tireAlertInk(int level,int normal,boolean light) {
        if(level==2)return light?0xffb31729:0xffff6576;
        if(level==1)return light?0xffa94b00:0xffffbc58;
        return normal;
    }
    private void drawTireInk(Canvas canvas,String value,float x,float y,float width,float height,
                             Paint.Align align,AdaptiveTextContrast adaptiveText) {
        float alignment=align==Paint.Align.RIGHT?1:align==Paint.Align.CENTER?.5f:0;
        if(value.equals("—")){
            float dashWidth=Math.min(width,height*1.05f);
            float left=x+(width-dashWidth)*alignment, top=y+height*.47f;
            canvas.drawRect(left,top,left+dashWidth,top+Math.max(1,height*.08f),tireText);
            return;
        }
        tireText.getTextBounds(value,0,value.length(),glyph);
        if(glyph.isEmpty())return;
        float scale=Math.min(width/glyph.width(),height/glyph.height());
        float offset=(width-glyph.width()*scale)*alignment;
        canvas.save();
        canvas.translate(x+offset,y+(height-glyph.height()*scale)/2);
        canvas.scale(scale,scale);
        int ink=tireText.getColor();
        if(adaptiveText!=null){
            tireText.setColor(adaptiveText.drawEdge(canvas,tireText,value,-glyph.left,-glyph.top,
                0,0,glyph.width(),glyph.height(),ink,glyph.height(),true));
        }
        canvas.drawText(value,-glyph.left,-glyph.top,tireText);
        tireText.setColor(ink);
        canvas.restore();
    }
    private void drawFireflyLayers(Canvas canvas,Ride r,long now)throws Exception{
        layer(canvas,"f"+((now/205)%20));
        layer(canvas,"s"+Math.min(40,Math.max(0,Math.round(r.speed/r.limit*40))));
        if(r.output()>0||r.recovery()>0)
            layer(canvas,"p"+(r.power<0?-Math.round(r.recovery()*8):Math.round(r.output()*20)));
        long level = Math.round(Math.abs(r.g) * 10);
        layer(canvas, "g" + (r.g < 0 ? -level : level));
        if(Double.isFinite(r.battery))layer(canvas,"b"+Math.round(r.battery/5));
        drawChart(canvas,r,new float[]{630,351,190,36});
    }
    private void drawSlot(Canvas canvas,Ride r,ThemeResources.Style style,Slot s,LivePowerDisplay powerDisplay,
                          AdaptiveTextContrast adaptiveText) {
        String text=s.value(r,powerDisplay);if(text.isEmpty())return;
        p.setColor(s.color);p.setTypeface(s.font);p.setTextSize(100);p.setTextSkewX(s.italic?-.17f:0);
        p.setStyle(s.outline?Paint.Style.STROKE:Paint.Style.FILL);p.setStrokeWidth(2);
        if(r.power<0&&(s.value.contains("{power")||s.value.contains("{watts")))p.setColor(0xff30e694);
        if(s.value.equals("{band}")&&r.speed>=r.limit*.5)p.setColor(0xffffa63d);
        ThemeResources.Slot patch=style.slot(s.x,s.y);
        if(patch!=null && patch.color!=null)p.setColor(patch.color);
        p.getTextBounds(text,0,text.length(),glyph);if(glyph.isEmpty())return;
        float scale=Math.min(s.w/glyph.width(),s.h/glyph.height()),inkWidth=glyph.width()*scale;
        float dx=s.align==1?(s.w-inkWidth)/2:s.align==2?s.w-inkWidth:0;
        canvas.save();
        canvas.translate(s.x+dx+(patch==null?0:patch.dx),s.y+(patch==null?0:patch.dy));
        canvas.scale(scale,scale);
        if(adaptiveText!=null && !s.outline){
            p.setColor(adaptiveText.drawEdge(canvas,p,text,-glyph.left,-glyph.top,
                0,0,glyph.width(),glyph.height(),p.getColor(),glyph.height(),true));
        }
        canvas.drawText(text,-glyph.left,-glyph.top,p);
        canvas.restore();
    }
    private void drawChart(Canvas c,Ride r,float[] b){
        double[] speeds=r.history();if(speeds.length<2)return;
        Path path=new Path();for(int i=0;i<speeds.length;i++){
            float x=b[0]+b[2]*(1-(speeds.length-1-i)/35f),y=b[1]+b[3]*(1-(float)Math.min(1,speeds[i]/r.limit));
            if(i==0)path.moveTo(x,y);else path.lineTo(x,y);
        }
        p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(2.5f);p.setColor(0xff3ad8e7);c.drawPath(path,p);p.setStyle(Paint.Style.FILL);
    }
}
