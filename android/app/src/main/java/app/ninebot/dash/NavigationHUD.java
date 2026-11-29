package app.ninebot.dash;

import android.graphics.*;
import java.text.DateFormat;
import java.util.*;

final class NavigationHUD {
    private static final int CYAN=0xff30def7, WHITE=0xffffffff, DIM=0xffbdc6ce;
    private final Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG|Paint.FILTER_BITMAP_FLAG);
    private final DateFormat time=DateFormat.getTimeInstance(DateFormat.SHORT);
    private void text(Canvas c,String value,float x,float baseline,float maxWidth,int size,int color) {
        paint.setColor(color);paint.setStyle(Paint.Style.FILL);paint.setTypeface(Typeface.DEFAULT_BOLD);
        paint.setTextAlign(Paint.Align.CENTER);paint.setTextSize(size);
        float measured=paint.measureText(value);
        if(measured>maxWidth && measured>0)paint.setTextSize(Math.max(13,size*maxWidth/measured));
        c.drawText(value,x,baseline,paint);
    }
    private void box(Canvas c,float x,float y,float right,float bottom,int color){
        paint.setStyle(Paint.Style.FILL);paint.setColor(color);c.drawRect(x,y,right,bottom,paint);
    }
    private static String fmt(String pattern,double value){return String.format(Locale.getDefault(),pattern,value);}
    private static String distance(double m){return m<1000?Math.round(m)+" m":fmt("%.1f km",m/1000);}
    void draw(Canvas c,Ride ride,RideNavigation nav,String clock) {
        RideNavigation.Frame f=nav.frame;boolean simple=nav.simple();
        if(ride.demo&&!f.active)f=RideNavigation.demo();
        c.save();c.clipRect(14,63,282,328);c.drawColor(0xff000000);
        if(!simple){
            c.save();c.translate(148,233);c.rotate((float)-Math.toDegrees(f.bearing));
            double mpp=Math.max(.15,Math.cos(Math.toRadians(f.center.lat))*1.19432857);
            RideNavigation.Tile tile=nav.tile;
            if(tile!=null&&tile.center.meters(f.center)<170){
                float x=(float)(tile.center.east(f.center)/mpp),y=(float)(-tile.center.north(f.center)/mpp);
                paint.setColor(WHITE);c.drawBitmap(tile.image,null,new RectF(x-256,y-256,x+256,y+256),paint);c.drawColor(0x99000000);
            }else{
                paint.setColor(0xff103b44);paint.setStrokeWidth(1);
                for(int v=-400;v<=400;v+=32){c.drawLine(v,-400,v,400,paint);c.drawLine(-400,v,400,v,paint);}
            }
            Path line=new Path();boolean first=true;
            for(RideRoute.Point p:f.line){float x=(float)(p.east(f.center)/mpp),y=(float)(-p.north(f.center)/mpp);
                if(first)line.moveTo(x,y);else line.lineTo(x,y);first=false;}
            paint.setColor(CYAN);paint.setStyle(Paint.Style.STROKE);paint.setStrokeWidth(6);c.drawPath(line,paint);
            c.restore();
            Path mark=new Path();mark.moveTo(148,219);mark.lineTo(138,245);mark.lineTo(148,240);mark.lineTo(158,245);mark.close();
            paint.setColor(WHITE);paint.setStyle(Paint.Style.FILL);c.drawPath(mark,paint);
        }
        if(!f.active)text(c,"雷达巡航",148,105,258,23,CYAN);
        else{
            if(f.near||f.arrived){if(!simple)box(c,14,63,282,125,0xd9000000);
                text(c,f.arrived?"已到达终点":"即将到达终点",148,simple?186:109,258,31,WHITE);}
            else if(simple){text(c,f.off?"…":f.arrow,148,185,250,108,CYAN);text(c,f.off?"正在重算":distance(f.next),148,252,255,46,WHITE);}
            else{box(c,14,63,282,148,0xcd000000);text(c,f.off?"…":f.arrow,51,113,68,47,CYAN);
                text(c,f.off?"偏航重算":distance(f.next),182,105,187,36,WHITE);text(c,f.road,148,138,255,21,WHITE);}
            if(!(simple&&(f.near||f.arrived))){box(c,14,292,282,328,0xd9000000);
                String footer="剩余 "+fmt("%.1f km",f.remaining/1000);
                if(!simple&&f.eta>0)footer+="  "+time.format(new Date(f.eta));
                text(c,footer,148,318,259,19,WHITE);}
        }
        c.restore();
        text(c,clock,212,31,76,18,WHITE);text(c,"NAV HUD",424,99,220,24,CYAN);
        text(c,fmt("%.0f",ride.speed),424,214,274,100,WHITE);text(c,"km/h",424,252,170,23,DIM);
        text(c,Double.isFinite(ride.power)?fmt("%.0f W",ride.power):fmt("%+.2f G",ride.g),424,319,262,35,CYAN);
        Path wing=new Path();wing.moveTo(26,366);wing.lineTo(352,344);wing.lineTo(424,361);wing.lineTo(496,344);wing.lineTo(822,366);
        paint.setStyle(Paint.Style.STROKE);paint.setColor(CYAN);paint.setStrokeWidth(3);c.drawPath(wing,paint);
        String[] names={"里程","极速","车电","续航"},values={fmt("%.2f km",ride.km),fmt("%.1f km/h",ride.peak),
                Double.isFinite(ride.battery)?fmt("%.0f%%",ride.battery):"—",Double.isFinite(ride.range)?fmt("%.1f km",ride.range):"—"};
        for(int i=0;i<4;i++){int x=i*207+111;text(c,names[i],x,406,196,18,DIM);text(c,values[i],x,450,196,30,WHITE);}
    }
}
