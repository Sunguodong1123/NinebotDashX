package app.ninebot.dash;

import android.content.*;
import android.content.res.AssetManager;
import android.graphics.*;
import android.net.Uri;
import android.os.Build;
import android.util.LruCache;
import com.zyfzsi.ninebotdash.renderer.DashRect;
import org.json.*;
import java.io.*;
import java.util.*;

final class Dashboard {
    static final String[] IDS={"sport","trackpro","daylight","bmwSport","hyperdrive","firefly","blade","kinetik","virtualCockpit","navHUD","warpTunnel"};
    static final String[] NAMES={"运动霓虹","赛道遥测","极简高亮","宝马运动","超维引擎","流萤·萨姆","锋线竞速","动能竞速","超跑座舱","战机导航","曲速穿梭"};
    static final int[] LIMITS={25,40,60,80,100,120};
    private static final Typeface TIRE_PRESSURE_FONT = Typeface.create("sans-serif-black", Typeface.NORMAL);
    private static final Typeface TIRE_TEMPERATURE_FONT = Build.VERSION.SDK_INT >= Build.VERSION_CODES.P
            ? Typeface.create(Typeface.DEFAULT, 800, false) : Typeface.DEFAULT_BOLD;
    private final NavigationHUD navHUD=new NavigationHUD();
    private final SyncedDashboardThemes syncedThemes=new SyncedDashboardThemes();
    private final DashboardNOS nos=new DashboardNOS();
    private final Context context;
    private final SharedPreferences prefs;
    private final AssetManager assets;
    private final Paint p=new Paint(Paint.ANTI_ALIAS_FLAG|Paint.FILTER_BITMAP_FLAG);
    private final Rect glyph=new Rect();
    private final Paint tireText = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final LruCache<String,Bitmap> images=new LruCache<String,Bitmap>(12*1024){
        protected int sizeOf(String k, Bitmap v){return Math.max(1,v.getAllocationByteCount()/1024);}
    };
    private String id="", uri="";
    private JSONObject layouts, layers;
    private int selectedLimit;
    private List<Slot> slots=new ArrayList<>();
    private Bitmap backdrop,wall,motionFrame;
    private String motionMime;
    private Movie movie;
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
    private void wallpaper(String next){
        if(next.equals(uri))return;
        uri=next;
        wall=null;
        movie=null;
        motionFrame=null;
        motionMime=null;
        if(next.isEmpty())return;
        try{
            ContentResolver cr=context.getContentResolver();
            Uri source=Uri.parse(next);
            String declared="content".equals(source.getScheme())?cr.getType(source):null;
            if(declared!=null && declared.startsWith("video/")){
                motionMime=declared;
                return;
            }
            BitmapFactory.Options opts=new BitmapFactory.Options();
            opts.inJustDecodeBounds=true;
            try(InputStream in=cr.openInputStream(source)){BitmapFactory.decodeStream(in,null,opts);}
            String mime=opts.outMimeType!=null?opts.outMimeType:declared;
            if(MotionWallpaper.supportsImageMime(mime))motionMime=mime;
            else if(MotionWallpaper.supportsImageMime(declared))motionMime=declared;
            if(opts.outWidth<=0 || opts.outHeight<=0){
                if(mime==null || "application/octet-stream".equals(mime))motionMime="";
                return;
            }
            if("image/gif".equalsIgnoreCase(opts.outMimeType) && (long)opts.outWidth*opts.outHeight<=4000000){
                try(InputStream in=cr.openInputStream(source)){movie=Movie.decodeStream(in);}
            }
            if(movie==null){
                opts.inJustDecodeBounds=false;opts.inSampleSize=1;
                while(Math.max(opts.outWidth,opts.outHeight)/opts.inSampleSize>1800)opts.inSampleSize*=2;
                try(InputStream in=cr.openInputStream(source)){wall=BitmapFactory.decodeStream(in,null,opts);}
            }
        }catch(Exception ignored){
            wall=null;
            movie=null;
        }
    }

    private boolean hasWallpaper(){return wall!=null || movie!=null || motionFrame!=null;}

    void draw(Canvas canvas,Ride r,String theme,String wallpaper,long now)throws Exception{
        LivePowerDisplay powerDisplay=LivePowerDisplay.fromPreferences(prefs);
        ThemeResources.Style style=ThemeResources.current(context).themes.get(theme);
        if(style==null)style=ThemeResources.DEFAULT;
        wallpaper(wallpaper.isEmpty() && style.gif!=null ? Uri.fromFile(style.gif).toString() : wallpaper);
        motionFrame=motionMime==null?null:MotionWallpaper.frame(context,uri,motionMime,now);
        Ride.TireReadings tires=r.tires==null?Ride.TireReadings.EMPTY:r.tires;
        if(theme.equals("firefly")){
            prepare(theme,r.limit);
            canvas.drawBitmap(backdrop,0,0,null);
            drawWallpaper(canvas,now);
            nos.drawBackdrop(canvas,r.nosGlowIntensity(now),false);
            drawFireflyLayers(canvas,r,now);
            for(Slot slot:slots)drawSlot(canvas,r,style,slot,powerDisplay);
            nos.drawFireflyArc(canvas,r.nosPercent(now),r.nosReleasing(now));
            drawTires(canvas,theme,tires,new DashRect(20,373,184,39));
        }else{
            RideNavigation nav=RideNavigation.get(context);
            boolean navigationActive=nav.enabled()
                && (theme.equals("navHUD") || (!nav.car() && nav.frame.active));
            int phoneBattery=navHUD.phonePercent(nav);
            syncedThemes.draw(canvas,r,theme,style,now,navigationActive,phoneBattery,powerDisplay,nos,
                ()->drawWallpaper(canvas,now),
                viewport->navHUD.drawMapPanel(canvas,r,nav,viewport));
            if(hasWallpaper()){
                // The OEM status row uses the wallpaper's own brightness.
                canvas.save();
                canvas.clipRect(0,0,848,48);
                drawWallpaper(canvas,now,Color.WHITE);
                canvas.restore();
            }
        }
        p.setStyle(Paint.Style.FILL);p.setTextSkewX(0);
    }
    private void drawWallpaper(Canvas canvas,long now){
        drawWallpaper(canvas,now,0x55ffffff);
    }
    private void drawWallpaper(Canvas canvas,long now,int tint){
        if(!hasWallpaper())return;
        Bitmap image=motionFrame!=null?motionFrame:wall;
        int w=movie!=null?movie.width():image.getWidth(), h=movie!=null?movie.height():image.getHeight();
        if(w<=0||h<=0)return;
        float scale=Math.max(848f/w,480f/h);
        canvas.save();
        canvas.translate((848-w*scale)/2,(480-h*scale)/2);
        canvas.scale(scale,scale);
        p.setColor(tint);p.setStyle(Paint.Style.FILL);
        if(movie!=null){movie.setTime((int)(now%Math.max(1,movie.duration())));movie.draw(canvas,0,0,p);}
        else canvas.drawBitmap(image,null,new Rect(0,0,w,h),p);
        canvas.restore();
    }
    private void drawTires(Canvas canvas,String theme,Ride.TireReadings tires,DashRect bounds) {
        if(!tires.hasSample() || bounds.getWidth()<=0 || bounds.getHeight()<=0)return;
        boolean light="daylight".equals(theme);
        int numberInk=light?0xff101521:0xfff3f8ff;
        int unitInk=light?0xff303e55:0xffc6d4e7;
        int shadow=hasWallpaper()?(light?0xd9ffffff:0xd9000000):0;
        float scale=(float)Math.min(1,Math.min(bounds.getWidth()/172,bounds.getHeight()/36));
        float column=Math.min((float)bounds.getWidth()/scale/2,100);
        canvas.save();
        canvas.clipRect((float)bounds.getMinX(),(float)bounds.getMinY(),(float)bounds.getMaxX(),(float)bounds.getMaxY());
        canvas.translate((float)bounds.getMidX(),(float)bounds.getMidY());
        canvas.scale(scale,scale);
        float left=-(column+82)/2;
        drawTireGroup(canvas,left,"F",tires.frontPressureText,tires.frontTemperatureText,
            tires.frontPressure,tires.frontTemperature,numberInk,unitInk,shadow,light);
        drawTireGroup(canvas,left+column,"R",tires.rearPressureText,tires.rearTemperatureText,
            tires.rearPressure,tires.rearTemperature,numberInk,unitInk,shadow,light);
        canvas.restore();
    }
    private void drawTireGroup(Canvas canvas,float x,String wheel,String pressure,String temperature,
                               double pressureBar,double temperatureC,int numberInk,int unitInk,int shadow,boolean light) {
        int level=Ride.TireReadings.alertLevel(pressureBar,temperatureC);
        int tempLevel=Ride.TireReadings.alertLevel(Double.NaN,temperatureC);
        int alertInk=tireAlertInk(level,numberInk,light);
        tireText.setTypeface(TIRE_PRESSURE_FONT);
        tireText.setColor(numberInk);
        drawTireInk(canvas,wheel,x,-8,16,16,Paint.Align.CENTER,shadow);
        if(level>0){
            tireText.setColor(alertInk);
            canvas.drawCircle(x+8,13,2.5f,tireText);
        }
        tireText.setColor(Double.isFinite(pressureBar)?alertInk:numberInk);
        drawTireInk(canvas,pressure,x+18,-16,38,16,Paint.Align.RIGHT,shadow);
        tireText.setTypeface(TIRE_TEMPERATURE_FONT);
        tireText.setColor(tireAlertInk(tempLevel,numberInk,light));
        drawTireInk(canvas,temperature,x+18,2,38,14,Paint.Align.RIGHT,shadow);
        tireText.setColor(unitInk);
        drawTireInk(canvas,"bar",x+59,-10,23,10,Paint.Align.LEFT,shadow);
        drawTireInk(canvas,"°C",x+59,6,23,10,Paint.Align.LEFT,shadow);
    }
    private int tireAlertInk(int level,int normal,boolean light) {
        if(level==2)return light?0xffb31729:0xffff6576;
        if(level==1)return light?0xffa94b00:0xffffbc58;
        return normal;
    }
    private void drawTireInk(Canvas canvas,String value,float x,float y,float width,float height,
                             Paint.Align align,int shadow) {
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
        if(shadow!=0)tireText.setShadowLayer(2/scale,0,0,shadow);
        canvas.drawText(value,-glyph.left,-glyph.top,tireText);
        tireText.clearShadowLayer();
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
    private void drawSlot(Canvas canvas,Ride r,ThemeResources.Style style,Slot s,LivePowerDisplay powerDisplay) {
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
        canvas.save();canvas.translate(s.x+dx+(patch==null?0:patch.dx),s.y+(patch==null?0:patch.dy));canvas.scale(scale,scale);canvas.drawText(text,-glyph.left,-glyph.top,p);canvas.restore();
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
