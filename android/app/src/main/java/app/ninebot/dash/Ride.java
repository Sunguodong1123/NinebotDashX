package app.ninebot.dash;

import java.util.*;
import java.text.SimpleDateFormat;

final class Ride {
    double speed, peak, km, heading, altitude, g, peakPower, peakRegen;
    double power=Double.NaN, battery=Double.NaN, range=Double.NaN;
    long gpsTime=-1, lastBeat=-1, segment=-1, elapsed, powerAt=-1, batteryAt=-1, rangeAt=-1;
    boolean moving, demo, authenticated;
    int limit=80;
    private final ArrayDeque<Double> history=new ArrayDeque<>();

    synchronized void heartbeat(long now) {
        expire(now);
        if(segment<0) segment=now;
        lastBeat=now;
    }
    synchronized void pause(long now) {
        if(segment>=0) elapsed+=Math.max(0,Math.min(now,lastBeat+3500)-segment);
        segment=-1;lastBeat=-1;
    }
    synchronized void expire(long now) {
        if(lastBeat>=0 && now-lastBeat>3500) pause(now);
    }
    synchronized void gps(long sample, double kph, double course, double meters) {
        if(!Double.isFinite(kph)||sample<=gpsTime) return;
        double gap=gpsTime<0?0:(sample-gpsTime)/1000.0;
        double previous=speed;
        moving=kph>=(moving?1.4:2.2);
        speed=moving?Math.max(0,kph):0;
        g=gap>0 && gap<=3 ? Math.max(-1,Math.min(1,(speed-previous)/3.6/gap/9.80665)):0;
        if(segment>=0 && sample>=segment && gap>0 && gap<=4 && sample-lastBeat<=3500){
            double dt=Math.min(gap,(sample-segment)/1000.0);
            km+=(speed+previous)*0.5*dt/3600.0;peak=Math.max(peak,speed);
        }
        gpsTime=sample;heading=course;altitude=meters;
        if(history.size()==36)history.removeFirst();
        history.add(speed);
    }
    synchronized void reading(int field,double value,long now) {
        switch(field){
            case 0xb5:battery=value;batteryAt=now;break;
            case 0xbd:power=value;powerAt=now;peakPower=Math.max(peakPower,value);peakRegen=Math.max(peakRegen,-value);break;
            case 0x25:case 0xaf:range=value;rangeAt=now;break;
        }
    }
    synchronized void clearVehicle(){authenticated=false;batteryAt=rangeAt=powerAt=-1;}
    synchronized Ride snapshot(long now,int maximum){
        expire(now);
        Ride r=new Ride();
        r.limit=maximum;r.km=km;r.peak=peak;r.elapsed=elapsed+(segment<0?0:Math.max(0,now-segment));
        r.gpsTime=gpsTime>=0 && now-gpsTime<=3500?gpsTime:-1;r.speed=r.gpsTime<0?0:speed;r.g=r.gpsTime<0?0:g;
        r.heading=heading;r.altitude=altitude;r.authenticated=authenticated;
        r.power=powerAt>=0&&now-powerAt<2500?power:Double.NaN;
        r.battery=batteryAt>=0&&now-batteryAt<9000?battery:Double.NaN;
        r.range=rangeAt>=0&&now-rangeAt<9000?range:Double.NaN;
        r.peakPower=peakPower;r.peakRegen=peakRegen;r.history.addAll(history);return r;
    }
    static Ride demo(long now,int max){
        Ride r=new Ride();r.demo=true;r.limit=max;r.gpsTime=now;
        double t=now/1000.0;
        r.speed=Math.max(0,(.48+.48*Math.sin(t*.32))*max);r.peak=max*.96;
        r.elapsed=(long)((480+t%120)*1000);r.km=r.elapsed/3600000.0*max*.41;
        r.g=.33*Math.cos(t*.32);r.heading=(t*1.8)%360;r.altitude=32;
        r.power=1100+2000*Math.sin(t*.49);r.peakPower=3100;r.peakRegen=900;r.battery=86;r.range=62.5;
        for(int i=35;i>=0;i--)r.history.add((.48+.48*Math.sin((t-i)*.32))*max);
        return r;
    }
    double[] history(){double[] values=new double[history.size()];int i=0;for(double v:history)values[i++]=v;return values;}
    double avg(){return elapsed>0?km*3600000/elapsed:0;}
    double ref(){return Math.max(2000,Math.ceil(peakPower/500)*500);}
    double output(){return Double.isNaN(power)?0:Math.min(1,Math.max(0,power/ref()));}
    double recovery(){return Double.isNaN(power)?0:Math.min(1,Math.max(0,-power/Math.max(600,Math.ceil(peakRegen/200)*200)));}
    static String fmt(String pattern,Object...args){return String.format(Locale.US,pattern,args);}
    static String watts(double n) {return Double.isNaN(n)?"—":Math.abs(n)>=1000?fmt("%.1f kW",n/1000):fmt("%.0f W",n);}
    String field(String key,String clock){
        boolean hasPower=Double.isFinite(power), hasBattery=Double.isFinite(battery),fix=gpsTime>=0;
        String level=!hasPower?"功率":power< -15?"回收":power<=15?"待命":output()<.30?"ECO":output()<.60?"SPORT":output()<.85?"BOOST":"MAX";
        String unit=hasPower&&Math.abs(power)>=1000?"kW":"W";
        int d=((int)Math.round(heading)%360+360)%360;String compass=fix&&Double.isFinite(heading)?new String[]{"N","NE","E","SE","S","SW","W","NW"}[((d+22)/45)%8]:"—";
        switch(key){
            case "range":return Double.isFinite(range)?fmt("%.1f km",range):"—";
            case "heading":return compass.equals("—")?compass:compass+" "+d+"°";
            case "compass":return compass;
            case "clock":return clock;
            case "time":long t=elapsed/1000;return t<3600?fmt("%02d:%02d",t/60,t%60):fmt("%d:%02d:%02d",t/3600,t/60%60,t%60);
            case "trip2":return fmt("%.2f",km);case "trip1":return fmt("%.1f",km);
            case "peak":return fmt("%.1f",peak);case "mean":return fmt("%.1f",avg());
            case "regen":return hasPower||peakRegen>0?watts(-peakRegen):"—";case "peakPower":return hasPower||peakPower>0?watts(peakPower):"—";
            case "reference":return fmt("%.0f W",ref());
            case "peakWattsUnit":case "peakWatts":return hasPower||peakPower>0?fmt("%.0f",peakPower)+(key.endsWith("Unit")?" W":""):"—";
            case "wattsUnit":case "watts":return hasPower?fmt("%.0f",power)+(key.endsWith("Unit")?" W":""):"—";
            case "battery":case "batteryPct":return hasBattery?fmt("%.0f",battery)+(key.endsWith("Pct")?"%":""):"—";
            case "altitude":return fix&&Double.isFinite(altitude)?fmt("%.0f m",altitude):"—";
            case "g":return fmt("%+.2f",g);case "delta":return fmt("%+.1f",speed-avg());
            case "source":return demo?"模拟骑行":authenticated?"BLE 实时":fix?"GPS 实时":"等待数据";
            case "chargeState":return !hasBattery?"—":battery>=70?"充足":battery<=20?"偏低":"正常";
            case "powerCaption":return hasPower?level+"  "+unit:"功率";
            case "level":return level;case "levelCN":return level.equals("ECO")?"经济":level.equals("SPORT")?"运动":level.equals("BOOST")?"推背":level.equals("MAX")?"全力":level;
            case "powerNumber":return !hasPower?"—":unit.equals("W")?fmt("%.0f",power):fmt("%.1f",power/1000);
            case "powerUnit":return hasPower?unit:"";case "power":return watts(power);
            case "speedInt":return String.valueOf(Math.round(speed*10)/10);case "speedDec":return "."+Math.round(speed*10)%10;
            case "speed":return fmt("%.0f",speed);case "peakInt":return fmt("%.0f",peak);case "meanInt":return fmt("%.0f",avg());
            case "band":return speed>=limit*.5?"S":"D";case "direction":return g<0?"减速":"加速";case "state":return speed<1?"驻车":g<-.06?"减速":g>.06?"加速":"九号运动";
            case "auxTitle":return hasPower?"实时功率":"纵向加速度";case "aux":return hasPower?fmt("%.0f",power):fmt("%+.2f",g);
            case "auxUnit":return hasPower?"W":"G";case "auxRef":return hasPower?fmt("%.0f W",ref()):"±1.00 G";
            default:if(key.startsWith("mark"))return new java.text.DecimalFormat("0.##",new java.text.DecimalFormatSymbols(Locale.US)).format(ref()/1000*Integer.parseInt(key.substring(4))/3);throw new IllegalArgumentException(key);
        }
    }
}
