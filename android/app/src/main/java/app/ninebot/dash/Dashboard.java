package app.ninebot.dash;

import android.content.*;
import android.content.res.AssetManager;
import android.graphics.*;
import android.net.Uri;
import android.os.Build;
import android.util.LruCache;
import org.json.*;
import java.io.*;
import java.util.*;

final class Dashboard {
    static final String[] IDS={"sport","trackpro","daylight","bmwSport","hyperdrive","firefly","blade","kinetik","virtualCockpit","navHUD"};
    static final String[] NAMES={"运动霓虹","赛道遥测","极简高亮","宝马运动","超维引擎","流萤·萨姆","锋线竞速","动能竞速","超跑座舱","战机导航"};
    static final int[] LIMITS={25,40,60,80,100,120};
    private static final Typeface TIRE_PRESSURE_FONT = Typeface.create("sans-serif-black", Typeface.NORMAL);
    private static final Typeface TIRE_TEMPERATURE_FONT = Build.VERSION.SDK_INT >= Build.VERSION_CODES.P
            ? Typeface.create(Typeface.DEFAULT, 800, false) : Typeface.DEFAULT_BOLD;
    private final NavigationHUD navHUD=new NavigationHUD();
    private final Context context;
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
    private Bitmap backdrop,wall;
    private Movie movie;
    Dashboard(Context ctx){
        context=ctx.getApplicationContext();
        assets=context.getAssets();
        tireText.setTextSize(100);
    }
    static final class Slot{
        final String value;final float x,y,w,h;final int color,align;final boolean italic,outline;final Typeface font;
        Slot(JSONArray a)throws JSONException{
            value=a.getString(0);x=(float)a.getDouble(1);y=(float)a.getDouble(2);w=(float)a.getDouble(3);h=(float)a.getDouble(4);
            color=(int)Long.parseLong(a.getString(5),16);align=a.getInt(6);italic=a.getBoolean(7);outline=a.getBoolean(9);
            font=Typeface.create(a.getDouble(8)>.5?"sans-serif-black":"sans-serif-medium",Typeface.NORMAL);
        }
        String value(Ride r){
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
        if(next.equals(uri))return;uri=next;wall=null;movie=null;if(next.isEmpty())return;
        try{
            ContentResolver cr=context.getContentResolver();Uri source=Uri.parse(next);
            BitmapFactory.Options opts=new BitmapFactory.Options();opts.inJustDecodeBounds=true;
            try(InputStream in=cr.openInputStream(source)){BitmapFactory.decodeStream(in,null,opts);}
            if("image/gif".equalsIgnoreCase(opts.outMimeType)&&opts.outWidth>0 && opts.outHeight>0 && (long)opts.outWidth*opts.outHeight<=4000000){
                try(InputStream in=cr.openInputStream(source)){movie=Movie.decodeStream(in);}
            }
            if(movie==null){
                opts.inJustDecodeBounds=false;opts.inSampleSize=1;
                while(Math.max(opts.outWidth,opts.outHeight)/opts.inSampleSize>1800)opts.inSampleSize*=2;
                try(InputStream in=cr.openInputStream(source)){wall=BitmapFactory.decodeStream(in,null,opts);}
            }
        }catch(Exception ignored){wall=null;movie=null;}
    }
    void draw(Canvas canvas,Ride r,String theme,String wallpaper,long now)throws Exception{
        boolean navigating=theme.equals("navHUD");
        if(!navigating)prepare(theme,r.limit);
        ThemeResources.Style style=ThemeResources.current(context).themes.get(theme);
        if(style==null)style=ThemeResources.DEFAULT;
        wallpaper(wallpaper.isEmpty() && style.gif!=null ? Uri.fromFile(style.gif).toString() : wallpaper);
        if(navigating)canvas.drawColor(0xff000000);else canvas.drawBitmap(backdrop,0,0,null);
        if(wall!=null||movie!=null){
            int w=movie!=null?movie.width():wall.getWidth(), h=movie!=null?movie.height():wall.getHeight();
            if(w>0&&h>0){float scale=Math.max(848f/w,480f/h);canvas.save();canvas.translate((848-w*scale)/2,(480-h*scale)/2);canvas.scale(scale,scale);
                p.setColor(0x55ffffff);p.setStyle(Paint.Style.FILL);if(movie!=null){movie.setTime((int)(now%Math.max(1,movie.duration())));movie.draw(canvas,0,0,p);}else canvas.drawBitmap(wall,null,new Rect(0,0,w,h),p);canvas.restore();}
        }
        if(navigating){
            navHUD.draw(canvas,r,RideNavigation.get(context));
        }else{
            drawThemeLayers(canvas,r,style,now);
            for(Slot slot:slots)drawSlot(canvas,r,style,slot);
        }
        drawTires(canvas,theme,r.tires==null?Ride.TireReadings.EMPTY:r.tires);
        p.setStyle(Paint.Style.FILL);p.setTextSkewX(0);
    }
    private void drawTires(Canvas canvas,String theme,Ride.TireReadings tires) {
        int x,y,width=156;
        switch(theme){
            case "sport": x=338;y=432;break;
            case "trackpro": x=437;y=287;break;
            case "daylight": x=635;y=419;break;
            case "bmwSport": x=240;y=248;break;
            case "hyperdrive": x=180;y=431;break;
            case "firefly": x=34;y=379;break;
            case "blade": x=641;y=427;break;
            case "kinetik": x=245;y=420;break;
            case "virtualCockpit": x=150;y=437;width=126;break;
            default: x=346;y=432;break;
        }
        boolean light="daylight".equals(theme);
        int shadow=wall==null&&movie==null?0:light?0x80ffffff:0xa0000000;
        float column=width/2f;
        drawTireGroup(canvas,x,y,column,"F",tires.frontPressureText,tires.frontTemperatureText,light,shadow);
        drawTireGroup(canvas,x+column,y,column,"R",tires.rearPressureText,tires.rearTemperatureText,light,shadow);
    }
    private void drawTireGroup(Canvas canvas,float x,float y,float column,String wheel,String pressure,
                               String temperature,boolean light,int shadow) {
        float innerWidth=Math.min(64,column-4);
        float left=x+(column-innerWidth)/2;
        tireText.setTypeface(TIRE_PRESSURE_FONT);
        tireText.setColor(light?0xff17283e:0xffe8f0fa);
        drawTireInk(canvas,wheel,left,y+9.5f,12,12,true,shadow);
        drawTireInk(canvas,pressure,left+16,y+4,innerWidth-16,10.5f,false,shadow);
        tireText.setTypeface(TIRE_TEMPERATURE_FONT);
        tireText.setColor(light?0xff465767:0xffa7b4cb);
        drawTireInk(canvas,temperature,left+16,y+17,innerWidth-16,9.5f,false,shadow);
    }
    private void drawTireInk(Canvas canvas,String value,float x,float y,float width,float height,
                             boolean center,int shadow) {
        tireText.getTextBounds(value,0,value.length(),glyph);
        if(glyph.isEmpty())return;
        float scale=Math.min(width/glyph.width(),height/glyph.height());
        float offset=center?(width-glyph.width()*scale)/2:0;
        canvas.save();
        canvas.translate(x+offset,y+(height-glyph.height()*scale)/2);
        canvas.scale(scale,scale);
        if(shadow!=0)tireText.setShadowLayer(2/scale,0,1/scale,shadow);
        canvas.drawText(value,-glyph.left,-glyph.top,tireText);
        tireText.clearShadowLayer();
        canvas.restore();
    }
    private void drawThemeLayers(Canvas canvas,Ride r,ThemeResources.Style style,long now)throws Exception{
        if(id.equals("firefly"))layer(canvas,"f"+((now/205)%20));
        layer(canvas,"s"+Math.min(40,Math.max(0,Math.round(r.speed/r.limit*40))));
        if(id.equals("virtualCockpit")&&Double.isFinite(r.power)||r.output()>0||r.recovery()>0)
            layer(canvas,"p"+(r.power<0?-Math.round(r.recovery()*8):Math.round(r.output()*20)));
        if (!id.equals("virtualCockpit") || !Double.isFinite(r.power)) {
            long level = Math.round(Math.abs(r.g) * 10);
            layer(canvas, "g" + (r.g < 0 ? -level : level));
        }
        if(Double.isFinite(r.battery))layer(canvas,"b"+Math.round(r.battery/5));
        float[] chart=id.equals("sport")?new float[]{630,350,188,100}:id.equals("hyperdrive")?new float[]{532,379,282,62}:id.equals("firefly")?new float[]{630,351,190,36}:null;
        if(chart!=null)drawChart(canvas,r,chart);
        if(id.equals("virtualCockpit") && style.needleGlow!=null && style.needleGlow>0) {
            double sampled=Math.min(40,Math.max(0,Math.round(r.speed/r.limit*40)))/40.0;
            double angle=Math.toRadians(-130+260*sampled-90);
            float x=(float)Math.cos(angle), y=(float)Math.sin(angle);
            p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(2);p.setColor(0xffff4040);
            p.setShadowLayer(style.needleGlow,0,0,0xffff2440);
            canvas.drawLine(420+x*104,247+y*104,420+x*177,247+y*177,p);
            p.clearShadowLayer();
        }
    }
    private void drawSlot(Canvas canvas,Ride r,ThemeResources.Style style,Slot s) {
        String text=s.value(r);if(text.isEmpty())return;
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
