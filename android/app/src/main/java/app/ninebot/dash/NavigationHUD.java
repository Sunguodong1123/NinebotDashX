package app.ninebot.dash;

import android.graphics.*;
import android.os.BatteryManager;
import android.os.SystemClock;
import com.zyfzsi.ninebotdash.renderer.DashRect;
import java.util.Locale;

final class NavigationHUD {
    private static final int WHITE=Color.WHITE, CYAN=0xff11d6ee, DIM=0xffa7b4cb;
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
    void drawMapPanel(Canvas c,Ride r,RideNavigation nav,DashRect viewport){
        if(!nav.enabled() || viewport.getWidth()<=0 || viewport.getHeight()<=0)return;
        float scale=(float)Math.min(viewport.getWidth()/MAP_WIDTH,viewport.getHeight()/MAP_HEIGHT);
        c.save();
        c.clipRect((float)viewport.getMinX(),(float)viewport.getMinY(),(float)viewport.getMaxX(),(float)viewport.getMaxY());
        c.translate((float)viewport.getMidX(),(float)viewport.getMidY());
        c.scale(scale,scale);
        c.translate(-mapRect.exactCenterX(),-mapRect.exactCenterY());
        if (nav.car()) {
            drawCarMap(c, nav, r);
        } else {
            RideNavigation.Frame frame = nav.frame;
            if (r.demo && !frame.active) frame = RideNavigation.demo();
            drawMap(c, frame, r, nav);
        }
        c.restore();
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
        if(!LocalCarLifeService.drawInstrumentFrame(c,box)){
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
    int phonePercent(RideNavigation nav){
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
