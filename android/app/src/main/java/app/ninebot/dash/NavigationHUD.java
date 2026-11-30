package app.ninebot.dash;

import android.graphics.*;
import android.os.BatteryManager;
import android.os.SystemClock;
import java.util.Locale;

final class NavigationHUD {
    private static final int WHITE=Color.WHITE, CYAN=0xff11d6ee, DIM=0xffa7b4cb, GREEN=0xff30e694, GOLD=0xffffbf29;
    private final Paint p=new Paint(Paint.ANTI_ALIAS_FLAG|Paint.FILTER_BITMAP_FLAG);
    private final Rect ink=new Rect();
    private final Typeface bold=Typeface.create("sans-serif-black",Typeface.NORMAL);
    private final ColorMatrixColorFilter darkMap=new ColorMatrixColorFilter(new float[]{
        -.09f,-.177f,-.033f,0,80,-.132f,-.260f,-.048f,0,120,-.18f,-.354f,-.066f,0,166,0,0,0,1,0});
    private long batteryAt=-60000;
    private int phoneBattery=-1;

    private void text(Canvas c,String s,float x,float y,float w,float h,int color,float align,boolean italic){
        if(s.isEmpty()||w<=0)return;
        p.setTypeface(bold);p.setTextSize(100);p.setTextSkewX(italic?-.17f:0);p.setStyle(Paint.Style.FILL);p.setColor(color);
        p.getTextBounds(s,0,s.length(),ink);if(ink.isEmpty())return;
        float scale=Math.min(w/ink.width(),h/ink.height());
        c.save();c.translate(x+(w-ink.width()*scale)*align,y+(h-ink.height()*scale)/2);
        c.scale(scale,scale);c.drawText(s,-ink.left,-ink.top,p);c.restore();
    }
    private void line(Canvas c,float x,float y,float u,float v,int color,float width){
        p.setStyle(Paint.Style.STROKE);p.setColor(color);p.setStrokeWidth(width);c.drawLine(x,y,u,v,p);
    }
    private static Path polygon(float... points){
        Path path=new Path();path.moveTo(points[0],points[1]);for(int i=2;i<points.length;i+=2)path.lineTo(points[i],points[i+1]);path.close();return path;
    }
    private void fill(Canvas c,Path shape,int color){p.setColor(color);p.setStyle(Paint.Style.FILL);c.drawPath(shape,p);}
    private float y(float dx){return 275+83*(float)Math.pow(Math.abs(dx)/407,1.32);}
    private float thick(float dx){return 22-16*Math.abs(dx)/407;}
    private Path wing(float from,float to){
        Path path=new Path();path.moveTo(424+from,y(from));
        for(int i=1;i<=24;i++){float dx=from+(to-from)*i/24;path.lineTo(424+dx,y(dx));}
        for(int i=24;i>=0;i--){float dx=from+(to-from)*i/24;path.lineTo(424+dx,y(dx)+thick(dx));}
        path.close();return path;
    }
    private void drawWing(Canvas c,Ride r){
        fill(c,wing(-407,407),0xff18202e);fill(c,wing(-407,-318),0xff63283c);fill(c,wing(318,407),0xff63283c);
        for(int i=-20;i<20;i++){float a=i*407f/20,b=(i+1)*407f/20;line(c,424+a,y(a),424+b,y(b),0xff298393,1.5f);}
        float level=(float)(Double.isFinite(r.power)?Math.max(r.output(),r.recovery()):Math.min(1,Math.abs(r.g)));
        float dx=407*level;if(dx<=1)return;
        int edge=r.power<0?GREEN:blend(CYAN,0xffff243a,Math.max(0,(level-.68f)/.32f));
        p.setShader(new LinearGradient(424-dx,0,424+dx,0,new int[]{edge,blend(edge,WHITE,.77f),edge},null,Shader.TileMode.CLAMP));
        fill(c,wing(-dx,dx),WHITE);p.setShader(null);
        for(float d:new float[]{-dx,dx})line(c,424+d,y(d)-1,424+d,y(d)+thick(d)+1,WHITE,2);
    }
    private int blend(int a,int b,float t){
        return Color.rgb(Math.round(Color.red(a)*(1-t)+Color.red(b)*t),Math.round(Color.green(a)*(1-t)+Color.green(b)*t),Math.round(Color.blue(a)*(1-t)+Color.blue(b)*t));
    }
    private void number(Canvas c,String value,String unit,float x,float y,float w,float h,float align,int color){
        p.setTypeface(bold);p.setTextSkewX(-.17f);p.setTextSize(100);
        p.getTextBounds(value,0,value.length(),ink);float nw=h*ink.width()/Math.max(1,ink.height());
        p.getTextBounds(unit,0,unit.length(),ink);float uw=h*.43f*ink.width()/Math.max(1,ink.height());
        float gap=h*.16f,scale=Math.min(1,w/(nw+uw+gap)),left=x+(w-(nw+uw+gap)*scale)*align;
        text(c,value,left,y,nw*scale,h,color,.5f,true);
        text(c,unit,left+(nw+gap)*scale,y+.55f*h,uw*scale,.43f*h,DIM,0,true);
    }
    void draw(Canvas c,Ride r,RideNavigation nav){
        if(nav.enabled()){
            RideNavigation.Frame f=nav.frame;
            if(r.demo&&!f.active)f=RideNavigation.demo();
            if(nav.car()) drawCarMap(c,nav,r); else drawMap(c,f,r,nav);
        }
        float fraction=(float)Math.max(0,Math.min(1,r.speed/Math.max(1,r.limit))),cy=236-150*fraction;
        for(int sign:new int[]{1,-1}){
            int x=424-167*sign;
            line(c,x,84,x,236,0xff26303c,3);line(c,x,84,x,115,0xff733247,3);
            for(int i=0;i<=8;i++){float tick=236-i*18.75f;line(c,x,tick,x+sign*(i%2==0?15:10),tick,tick>=cy?CYAN:0xff505866,2);}
            line(c,x,cy,x,236,CYAN,3);fill(c,polygon(x+sign*20,cy,x+sign*12,cy-5,x+sign*12,cy+5),WHITE);
        }
        p.setShadowLayer(7,0,0,0xaa16d8ed);text(c,Ride.fmt("%.0f",r.speed),278,102,292,117,WHITE,.5f,true);p.clearShadowLayer();
        text(c,"K M / H",360,240,128,12,DIM,.5f,true);drawWing(c,r);
        boolean motor=Double.isFinite(r.power);
        number(c,motor?Ride.fmt("%.0f",r.power):Ride.fmt("%.2f",r.g),motor?"W":"G",270,337,308,motor?47:42,.5f,r.power<0?GREEN:WHITE);
        text(c,!motor?"纵向加速度":r.power<0?"动能回收":Ride.fmt("实时功率 · 峰值 %.0fW",r.peakPower),264,407,320,12,DIM,.5f,false);
        text(c,"里程",24,380,98,12,DIM,0,false);number(c,Ride.fmt("%.1f",r.km),"km",24,408,121,23,0,WHITE);
        text(c,"极速",161,380,85,12,DIM,0,false);text(c,Ride.fmt("%.1f",r.peak),161,408,97,23,GOLD,0,true);
        boolean phone=!Double.isFinite(r.battery);
        double percent=phone?phonePercent(nav):r.battery;
        text(c,phone?"手机电量":"车电",576,380,111,12,DIM,1,false);text(c,percent>=0&&percent<=100?Ride.fmt("%.0f%%",percent):"—",570,408,117,23,GREEN,1,true);
        line(c,593,437,687,437,0xff1c2530,3);if(percent>=0&&percent<=100)line(c,593,437,(float)(593+.94*percent),437,GREEN,3);
        boolean range=Double.isFinite(r.range);
        text(c,range?"续航":"均速",729,380,94,12,DIM,1,false);
        number(c,Ride.fmt("%.1f",range?r.range:r.avg()),range?"km":"km/h",703,408,120,23,1,range?WHITE:CYAN);
        text(c,r.demo?Ride.fmt("● 模拟 · 均速 %.1f",r.avg()):r.gpsTime>=0?"● 定位":"等待定位",24,449,186,11,DIM,0,false);
        if(r.gpsTime>=0||r.demo)text(c,r.field("heading"),610,449,213,11,DIM,1,false);
    }
    static final int MAP_WIDTH=218, MAP_HEIGHT=216;
    private final Matrix pitchMatrix = pitchMatrix();
    private static Matrix pitchMatrix() {
        Matrix matrix = new Matrix();
        matrix.setValues(new float[]{1,0,0, 0,.72f,0, 0,-1f/440f,1});
        return matrix;
    }
    private final Rect mapRect=new Rect(12,49,12+MAP_WIDTH,49+MAP_HEIGHT);
    private void drawCarMap(Canvas c,RideNavigation nav,Ride ride){
        Rect box=mapRect;
        c.save();c.clipRect(box);c.drawColor(0xff0c151d);
        if(!PhoneMapService.drawIfSharing(c,box)){
            if (nav.followProvider()) {
                CruiseMapPage page = nav.webPage;
                android.location.Location fix = nav.rawFix;
                boolean fresh = fix != null && SystemClock.elapsedRealtime()-fix.getElapsedRealtimeNanos()/1000000 < 30000;
                Bitmap image = fresh && page != null ? page.image(fix, nav.provider) : null;
                if (image != null) {
                    p.setColorFilter(null); p.setColor(WHITE); p.setFilterBitmap(true);
                    c.drawBitmap(image, null, box, p);
                } else {
                    String status = "正在加载"+nav.provider.label+"地图";
                    if (!fresh) status = "等待手机定位";
                    else if (page == null || !page.active) status = "请从 DashX 开始共享地图";
                    else if (page.failed) status = nav.provider.label+"地图网页暂不可用";
                    text(c,status,box.left+4,box.exactCenterY()-9,box.width()-8,16,DIM,.5f,false);
                }
                c.restore();
                return;
            }
            CarCruiseMap map=nav.cruise;
            android.location.Location fix=nav.rawFix;
            PointF pin=map!=null&&fix!=null&&SystemClock.elapsedRealtime()-fix.getElapsedRealtimeNanos()/1000000<30000?
                map.position(fix):null;
            if(pin!=null&&pin.x>=0&&pin.y>=0&&pin.x<map.image.getWidth()&&pin.y<map.image.getHeight()){
                boolean pitched=nav.mapMode()==RideNavigation.PERSPECTIVE;
                p.setColorFilter(darkMap);p.setColor(WHITE);p.setStyle(Paint.Style.FILL);
                float cx=box.exactCenterX(), cy=box.exactCenterY();
                double heading=nav.travelDegrees(Double.NaN);
                float rotation=nav.headingUp() && Double.isFinite(heading)?(float)heading:0;
                c.save();c.translate(cx,cy);
                if(pitched)c.concat(pitchMatrix);
                c.rotate(-rotation);
                c.drawBitmap(map.image,null,new RectF(-pin.x,-pin.y,map.image.getWidth()-pin.x,map.image.getHeight()-pin.y),p);
                c.restore();p.setColorFilter(null);
                positionMarker(c,cx,cy,heading-rotation);
                if(nav.simple()){
                    p.setColor(0xcc000000);c.drawRect(box.left,box.top,box.right,box.top+40,p);
                    text(c,"自由巡航",box.left+8,box.top+7,108,23,WHITE,0,false);
                    text(c,ride.field("heading"),box.left+116,box.top+12,92,16,CYAN,1,false);
                }
                p.setColor(0xdf111822);c.drawRect(box.left,box.bottom-16,box.right,box.bottom,p);
                text(c,"© OpenStreetMap contributors",box.left+4,box.bottom-15,box.width()-8,12,WHITE,0,false);
            }else text(c,fix==null?"等待手机定位":nav.cruiseFailed?"街道地图暂不可用":"正在加载街道地图",
                box.left+4,box.exactCenterY()-9,box.width()-8,16,DIM,.5f,false);
        }
        c.restore();
    }
    private void positionMarker(Canvas c,float x,float y,double degrees){
        if(!Double.isFinite(degrees)){
            p.setStyle(Paint.Style.FILL);p.setColor(WHITE);c.drawCircle(x,y,6.5f,p);
            p.setColor(CYAN);c.drawCircle(x,y,4.5f,p);return;
        }
        c.save();c.translate(x,y);c.rotate((float)degrees);
        fill(c,polygon(0,-10,-9,10,0,6,9,10),CYAN);fill(c,polygon(0,-5,-5,6,0,3,5,6),WHITE);
        c.restore();
    }
    private int phonePercent(RideNavigation nav){
        long now=SystemClock.elapsedRealtime();
        if(now-batteryAt>=30000){batteryAt=now;BatteryManager bm=nav.context.getSystemService(BatteryManager.class);
            phoneBattery=bm==null?-1:bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY);}
        return phoneBattery;
    }
    private void drawMap(Canvas c,RideNavigation.Frame f,Ride r,RideNavigation nav){
        boolean simple=nav.simple();c.save();c.clipRect(mapRect);
        if(!simple||!f.active){
            double heading=r.demo?r.heading:nav.travelDegrees(Math.toDegrees(f.bearing));
            float rotation=nav.headingUp()?(float)heading:0;
            c.save();c.translate(117,205);if(nav.mapMode()==RideNavigation.PERSPECTIVE)c.concat(pitchMatrix);c.rotate(-rotation);
            RideNavigation.Tile tile=nav.tile;
            double mpp=Math.max(.15,Math.cos(Math.toRadians(f.center.lat))*(tile!=null && tile.baidu ? 1 : 1.19432857));
            if(nav.streets()&&tile!=null&&tile.center.meters(f.center)<170){
                float x=(float)(tile.center.east(f.center)/mpp),y=(float)(-tile.center.north(f.center)/mpp);
                p.setColorFilter(darkMap);p.setColor(WHITE);p.setStyle(Paint.Style.FILL);c.drawBitmap(tile.image,null,new RectF(x-256,y-256,x+256,y+256),p);p.setColorFilter(null);
            }else{
                p.setColor(0xff103945);p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(1.5f);
                for(int rad:new int[]{44,85})c.drawArc(-rad,-rad,rad,rad,208,124,false,p);
                line(c,-100,0,100,0,0xff103945,1);line(c,0,-150,0,90,0xff103945,1);
            }
            Path route=new Path();boolean first=true;
            for(RideRoute.Point q:f.line){
                float x=(float)(q.east(f.center)/mpp),y=(float)(-q.north(f.center)/mpp);
                if(first)route.moveTo(x,y);else route.lineTo(x,y);first=false;
            }
            p.setStyle(Paint.Style.STROKE);p.setStrokeJoin(Paint.Join.ROUND);
            for(int width:new int[]{8,4,1}){p.setStrokeWidth(width);p.setColor(width==8?0x6622cfe8:width==4?CYAN:WHITE);c.drawPath(route,p);}
            c.restore();
            if(tile!=null && tile.baidu && tile.center.meters(f.center)<170)text(c,"© 百度地图",16,222,100,10,DIM,0,false);
            positionMarker(c,117,205,heading-rotation);
            double north=Math.toRadians(rotation);
            text(c,"N",111-70*(float)Math.sin(north),199-70*(float)Math.cos(north),13,10,0xffff6576,.5f,false);
        }
        p.setStyle(Paint.Style.FILL);p.setShader(new LinearGradient(0,57,0,141,Color.BLACK,Color.TRANSPARENT,Shader.TileMode.CLAMP));c.drawRect(12,49,230,141,p);p.setShader(null);
        line(c,17,50,46,50,0xff16616a,2);line(c,189,50,218,50,0xff16616a,2);
        String distance=f.next<1000?Math.round(f.next)+"米":Ride.fmt("%.1f公里",f.next/1000);
        String title=!f.active?"自由巡航":f.arrived?"已到达终点":f.near?"即将到达":f.off?"偏航重算":distance;
        String turn=RideNavigation.turn(f.arrow);
        if(simple&&f.active){
            c.save();c.translate(77,68);c.scale(2.1f,2.1f);
            if("←".equals(f.arrow)||"→".equals(f.arrow)){
                if("→".equals(f.arrow)){c.translate(32,0);c.scale(-1,1);}
                p.setStrokeCap(Paint.Cap.ROUND);p.setShadowLayer(5,0,0,CYAN);
                for(int width:new int[]{8,4}){
                    int color=width==8?0xff10515a:CYAN;
                    line(c,27,36,27,14,color,width);line(c,27,14,3,14,color,width);line(c,3,14,14,3,color,width);line(c,3,14,14,25,color,width);
                }
                p.clearShadowLayer();p.setStrokeCap(Paint.Cap.BUTT);
            }else text(c,f.arrow,0,0,32,38,CYAN,.5f,false);
            c.restore();
            text(c,title,18,164,194,36,WHITE,.5f,false);line(c,71,213,160,213,0xff24515b,1);
            text(c,Ride.fmt("余 %.1fkm",f.remaining/1000),17,231,196,21,CYAN,.5f,false);
            c.restore();return;
        }else{
            if(f.active&&("←".equals(f.arrow)||"→".equals(f.arrow))){
                int sign="←".equals(f.arrow)?-1:1,start=30-sign*12,end=30+sign*12;
                line(c,start,105,start,84,CYAN,4);line(c,start,84,end,84,CYAN,4);line(c,end,84,end-sign*11,74,CYAN,4);line(c,end,84,end-sign*11,94,CYAN,4);
            }else text(c,f.active?f.arrow:"↑",14,67,32,38,CYAN,.5f,false);
            text(c,title,59,60,156,27,WHITE,0,false);
            String road=f.active?(f.road.contains(turn)?f.road:turn+" "+f.road):"航向 "+r.field("heading");
            text(c,road.length()>10?road.substring(0,9)+"…":road,59,97,149,16,WHITE,0,false);
        }
        text(c,f.active?Ride.fmt("余 %.1fkm",f.remaining/1000):nav.prefs.getBoolean("nav.bike",false)?"自行车模式":"电动车模式",16,248,108,12,DIM,0,false);
        long minutes=Math.max(0,(long)Math.ceil((f.eta-System.currentTimeMillis())/60000.0));
        String eta=f.eta<=0?"":minutes<60?"约"+minutes+"分":"约"+minutes/60+"时"+minutes%60+"分";
        text(c,f.active?eta:"待设导航",129,248,89,12,f.active?CYAN:DIM,1,false);
        c.restore();
    }
}
