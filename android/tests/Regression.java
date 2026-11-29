package app.ninebot.dash;

import java.util.*;
import java.nio.charset.StandardCharsets;

public final class Regression {
    static void check(boolean pass,String message){if(!pass)throw new AssertionError(message);}
    static byte[] hex(String s){byte[] b=new byte[s.length()/2];for(int i=0;i<b.length;i++)b[i]=(byte)Integer.parseInt(s.substring(i*2,i*2+2),16);return b;}
    static byte[] ascii(String s){return s.getBytes(StandardCharsets.UTF_8);}
    static void same(byte[] actual,String expected){check(Arrays.equals(actual,hex(expected)),"wire vector");}
    public static void main(String[] args)throws Exception{
        Ride r=new Ride();r.gps(1000,1,0,20);r.gps(2000,0.9,0,20);
        check(r.snapshot(2500,80).speed==0&&r.snapshot(2500,80).elapsed==0,"stationary before projection");
        r.heartbeat(3000);r.gps(3100,12,20,30);r.heartbeat(4000);
        check(r.snapshot(4500,80).elapsed==1500&&r.peak==12,"confirmed ride");
        r.pause(4600);check(r.snapshot(9000,80).elapsed==1600,"standby timer");
        r.heartbeat(10000);check(r.snapshot(10500,80).elapsed==2100,"resume timer");
        r.reading(0x25,82.5,10500);r.reading(0xb5,88,10500);r.reading(0xbd,-475,10500);
        Ride fresh=r.snapshot(11000,80);check(fresh.field("range","").equals("82.5 km")&&fresh.field("watts","").equals("-475"),"vehicle readings");
        check(r.snapshot(20000,80).field("range","").equals("—"),"stale range");
        check(r.snapshot(11000,80).field("source","").equals("等待车速"),"demo isolated");
        Ride hybrid=new Ride();
        check(Ride.decodeWheel(hex("f500"))==24.5 && Double.isNaN(Ride.decodeWheel(hex("ffff"))) && Double.isNaN(Ride.decodeWheel(hex("01"))),"wheel decoding");
        hybrid.heartbeat(1000);
        hybrid.gps(1000,1,0,0); hybrid.reading(0x26,0,1000);
        hybrid.reading(0x26,1,1500);
        check(hybrid.snapshot(1500,80).speed==0,"parked wheel jitter");
        hybrid.gps(2000,24.5,0,0); hybrid.reading(0x26,24,2000);
        check(hybrid.snapshot(2100,80).speed==24.25,"fractional blend");
        hybrid.gps(2500,28,0,0);
        check(hybrid.snapshot(2800,80).speed==24,"repeated frame cannot confirm GPS");
        hybrid.reading(0x26,24,2950); hybrid.gps(3000,29,0,0);
        check(hybrid.snapshot(3100,80).speed==29,"GPS passes clipped wheel");
        hybrid.heartbeat(4000);
        for(int t=4000;t<=6000;t+=500){
            hybrid.reading(0x26,21,t); hybrid.gps(t,22,0,0);
            check(hybrid.snapshot(t,80).speed==(t<6000?22:21),"low GPS hysteresis");
        }
        check(hybrid.km>0 && hybrid.peak==29,"mixed trip");
        hybrid.setHybrid(false);
        hybrid.reading(0x26,5,6100);
        check(hybrid.snapshot(6100,80).speed==22 && !hybrid.usesWheel(),"live switch GPS only");
        check(hybrid.snapshot(8500,80).speed==0,"stale GPS");
        hybrid.setHybrid(true); hybrid.reading(0x26,12,8600); hybrid.heartbeat(8700);
        hybrid.reading(0x26,14,8900);
        check(hybrid.snapshot(9000,80).speed==14,"wheel without GPS");
        check(hybrid.snapshot(10400,80).field("source","").equals("等待车速"),"wheel expiry");
        hybrid.gps(10400,18,0,0); hybrid.reading(0x26,10,10400); hybrid.clearVehicle();
        check(hybrid.snapshot(10500,80).speed==18,"GPS after disconnect");
        // Fixtures generated independently by iOS build 30, entirely synthetic.
        OwnerSession crypto=new OwnerSession(ascii("DASH-TEST"));
        same(crypto.send(4,0x5b,0),"5aa50011438f60000062ff0000");
        byte[] nonce=new byte[16],key=new byte[32];for(int i=0;i<nonce.length;i++)nonce[i]=(byte)i;for(int i=0;i<key.length;i++)key[i]=(byte)(i+50);
        crypto.begin(nonce);crypto.setKey(key,nonce);
        same(crypto.send(4,0x5d,0,ascii("DEMO0000000001")),"5aa50e41ce4ae7f34d2c1cb2d366ba57557a7bc153f68c8fc40002");
        byte[] response=hex("5aa5004e9fa5779ca311340003"),bad=response.clone();bad[7]^=1;
        try{crypto.receive(bad);throw new AssertionError("bad auth accepted");}catch(java.security.GeneralSecurityException expected){}
        same(crypto.receive(response),"043e5d01");
        try{crypto.receive(response);throw new AssertionError("duplicate accepted");}catch(java.security.GeneralSecurityException expected){}
        byte[] beat=NinebotProtocol.heartbeat(321);
        check(NinebotProtocol.heartbeatReply(beat)<0,"request is not a reply");beat[7]=1;
        check(NinebotProtocol.heartbeatReply(beat)==321,"matched heartbeat");
        byte[] avc=Avc.annexB(hex("0000000265aa"));same(avc,"0000000165aa");check(Avc.hasNal(avc,5),"keyframe");
        byte[] large=new byte[2801];new Random(5).nextBytes(large);ArrayList<byte[]> packets=new ArrayList<>();
        new NinebotProtocol().sendFrame(large,334,true,false,packets::add);
        check(packets.size()==3&&(packets.get(0)[17]&16)!=0&&(packets.get(2)[17]&8)!=0,"video boundaries");
        java.io.ByteArrayOutputStream copy=new java.io.ByteArrayOutputStream();
        for(byte[] p:packets)copy.write(p,20,p.length-20);check(Arrays.equals(copy.toByteArray(),large),"packet payloads");
        System.out.println("PASS · ride timing, stationary speed, sample freshness, iOS crypto fixtures, heartbeat, AVC and UDP.");
    }
}
