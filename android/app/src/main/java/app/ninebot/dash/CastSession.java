package app.ninebot.dash;

import android.content.*;
import android.graphics.*;
import android.media.*;
import android.net.*;
import android.os.*;
import java.net.*;
import java.nio.ByteBuffer;
import java.io.*;
import java.util.*;

/** All socket, renderer and encoder operations are owned by this thread. */
final class CastSession extends Thread {
    static final String FRAME_RATE_KEY = "projection.fps";
    static final int[] FRAME_RATES = {12, 15, 20, 25, 30};
    private static final long WARP_PREVIEW_LIFETIME_MS = 250;

    static int configuredFrameRate(SharedPreferences prefs) {
        int rate = prefs.getInt(FRAME_RATE_KEY, 15);
        for (int supported : FRAME_RATES) {
            if (supported == rate) return rate;
        }
        return 15;
    }

    interface Listener {
        void message(String text);
        void heartbeat();
        void lost();
        void returned();
        void p2pConflict(P2pLink.GroupConflict conflict);
    }
    private final Context context;private final Listener listener;private final Ride ride;
    private final SharedPreferences prefs;
    private final int frameRate;
    private final long framePeriodNs;
    private volatile boolean running=true,videoEnabled;
    private volatile int videoGeneration;
    private volatile StatusSample statusSample;
    private final Object warpPreviewLock = new Object();
    private volatile long warpPreviewRequestedThrough = -1;
    private Bitmap warpPreview;
    private Canvas warpPreviewCanvas;
    private long warpPreviewAt = -1;
    private int warpPreviewGeneration = -1;
    private final InetAddress peer;
    private volatile String automaticPeer;
    private final java.util.concurrent.atomic.AtomicReference<String> approvedGroup = new java.util.concurrent.atomic.AtomicReference<>();
    private final java.util.concurrent.atomic.AtomicBoolean restartP2p = new java.util.concurrent.atomic.AtomicBoolean();
    private P2pLink.GroupConflict reportedConflict;
    static final class StatusSample {
        final int generation, luminance;
        final long sampledAt;

        StatusSample(int generation,int luminance,long sampledAt) {
            this.generation=generation;
            this.luminance=luminance;
            this.sampledAt=sampledAt;
        }
    }
    private static final class Route {
        final Network network;
        final InetAddress peer;
        final InetAddress local;

        Route(Network network, InetAddress peer, InetAddress local) {
            this.network = network;
            this.peer = peer;
            this.local = local;
        }

        boolean sameAs(Route other) {
            return Objects.equals(network, other.network) && peer.equals(other.peer)
                && Objects.equals(local, other.local);
        }
    }
    private int counter;
    private volatile long standbyAt=-1;
    CastSession(Context c, Ride ride, Listener events, String automaticPeer) throws UnknownHostException {
        super("Five-inch dashboard");
        context = c;
        this.ride = ride;
        listener = events;
        this.automaticPeer = automaticPeer;
        videoEnabled = true;
        prefs = c.getSharedPreferences("dash", 0);
        frameRate = configuredFrameRate(prefs);
        framePeriodNs = (1_000_000_000L + frameRate / 2) / frameRate;
        peer = InetAddress.getByName("192.168.1.1");
    }

    void allowManualRoute() { automaticPeer = ""; }

    void requestP2pReconnect() { restartP2p.set(true); }

    void approveP2pConflict(String key) {
        approvedGroup.set(key);
        requestP2pReconnect();
    }

    private void reportP2pConflict(P2pLink.GroupConflict current) {
        if (current == null ? reportedConflict == null :
            reportedConflict != null && Objects.equals(current.approvalKey(), reportedConflict.approvalKey())
                && current.ownerAddress().equals(reportedConflict.ownerAddress())) return;
        reportedConflict = current;
        listener.p2pConflict(current);
    }
    void enable(boolean on){
        if(videoEnabled==on)return;
        if(!on)standbyAt=SystemClock.elapsedRealtime();
        videoGeneration++;
        statusSample=null;
        videoEnabled=on;
    }
    void finish(){running=false;interrupt();}
    StatusSample statusSample(){
        StatusSample sample=statusSample;
        return running&&videoEnabled&&sample!=null&&sample.generation==videoGeneration?sample:null;
    }
    boolean copyWarpPreview(Canvas destination) {
        long now = SystemClock.elapsedRealtime();
        warpPreviewRequestedThrough = now + WARP_PREVIEW_LIFETIME_MS;
        synchronized (warpPreviewLock) {
            if (!running || !videoEnabled || warpPreviewGeneration != videoGeneration
                || now - warpPreviewAt >= WARP_PREVIEW_LIFETIME_MS) return false;
            destination.drawBitmap(warpPreview, 0f, 0f, null);
            return true;
        }
    }

    private void publishWarpPreview(Bitmap frame, int generation) {
        long now = SystemClock.elapsedRealtime();
        if (now > warpPreviewRequestedThrough || !videoEnabled || generation != videoGeneration) return;
        synchronized (warpPreviewLock) {
            if (warpPreview == null) {
                warpPreview = Bitmap.createBitmap(frame.getWidth(), frame.getHeight(), Bitmap.Config.ARGB_8888);
                warpPreviewCanvas = new Canvas(warpPreview);
            }
            warpPreviewCanvas.drawBitmap(frame, 0f, 0f, null);
            warpPreviewAt = now;
            warpPreviewGeneration = generation;
        }
    }
    private Route route(P2pLink p2p)throws IOException,InterruptedException{
        String selection = prefs.getString("p2pPeer", "");
        String expected = automaticPeer;
        if (!expected.isEmpty() && !expected.equalsIgnoreCase(selection)) {
            reportP2pConflict(null);
            throw new IOException("自动投屏的仪表已变更，请停止本次连接");
        }
        if (!selection.isEmpty()) {
            if (restartP2p.getAndSet(false)) p2p.resetJoinAttempt();
            try {
                P2pLink.Route direct = p2p.route(selection, approvedGroup.getAndSet(null));
                reportP2pConflict(null);
                return new Route(null, direct.peer, direct.local);
            } catch (P2pLink.GroupConflict conflict) {
                reportP2pConflict(conflict);
                throw conflict;
            } catch (IOException e) {
                reportP2pConflict(null);
                throw e;
            }
        }
        approvedGroup.set(null);
        reportP2pConflict(null);
        p2p.close();
        ConnectivityManager cm=(ConnectivityManager)context.getSystemService(Context.CONNECTIVITY_SERVICE);
        for(Network network:cm.getAllNetworks()){
            NetworkCapabilities caps=cm.getNetworkCapabilities(network);LinkProperties props=cm.getLinkProperties(network);
            if(caps==null||!caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)||props==null)continue;
            for(LinkAddress addr:props.getLinkAddresses()){
                if(addr.getAddress() instanceof Inet4Address && addr.getPrefixLength()>0 && !addr.getAddress().equals(peer)
                    &&new IpPrefix(addr.getAddress(),addr.getPrefixLength()).contains(peer))return new Route(network,peer,null);
            }
        }
        throw new IOException("等待手机连接仪表 Wi-Fi");
    }
    private DatagramSocket socket(Route route,int port)throws IOException{
        DatagramSocket s=new DatagramSocket(null);
        try{s.bind(new InetSocketAddress(route.local,port));if(route.network!=null)route.network.bindSocket(s);s.connect(route.peer,port);s.setSoTimeout(3);return s;}
        catch(IOException|RuntimeException e){s.close();throw e;}
    }
    @Override public void run(){
        try(P2pLink p2p=new P2pLink(context)){
            while(running){
                try{
                    Route current=route(p2p);
                    try(DatagramSocket control=socket(current,5013);DatagramSocket video=socket(current,5012)){
                        stream(current,p2p,control,video);
                    }
                }catch(Exception e){if(running){ride.pause(SystemClock.elapsedRealtime());listener.message(e.getMessage()==null?"等待仪表网络":e.getMessage());}}
                if(running)try{Thread.sleep(1600);}catch(InterruptedException ignored){}
            }
        }
    }
    private void stream(Route current,P2pLink p2p,DatagramSocket control,DatagramSocket video)throws Exception{
        Dashboard dashboard=new Dashboard(context);NinebotProtocol protocol=new NinebotProtocol();
        Map<Integer,Long> probes=new HashMap<>();long nextBeat=0,lastReply=-1;
        boolean online=false,standbySilent=false;int standbyReplies=0;long nextRouteCheck=SystemClock.elapsedRealtime()+3000;
        VideoEncoder encoder=null;long nextFrameNs=0,encoderRetry=0,nextSample=0;int failures=0;
        try{
            while(running){
                long now=SystemClock.elapsedRealtime();
                if(now>=nextRouteCheck){nextRouteCheck=now+3000;if(!current.sameAs(route(p2p)))throw new IOException("仪表 Wi-Fi 已变化，重新绑定");}
                if(videoEnabled){standbySilent=false;standbyReplies=0;}
                else if(now-Math.max(standbyAt,lastReply)>3200){standbySilent=true;standbyReplies=0;}
                if(now>=nextBeat){
                    nextBeat=now+1000;int sent=++counter;byte[] hb=NinebotProtocol.heartbeat(sent);
                    try{control.send(new DatagramPacket(hb,hb.length));probes.put(sent,now);}catch(PortUnreachableException ignored){}
                    probes.values().removeIf(at->now-at>3200);
                }
                for(int i=0;i<8;i++){
                    DatagramPacket reply=new DatagramPacket(new byte[64],64);
                    try{control.receive(reply);}catch(SocketTimeoutException|PortUnreachableException e){break;}
                    if(reply.getLength()!=20)continue;
                    int id=NinebotProtocol.heartbeatReply(Arrays.copyOf(reply.getData(),20));
                    if(id<0||probes.remove(id)==null)continue;
                    lastReply=now;
                    if(videoEnabled){ride.heartbeat(now);if(!online){online=true;listener.heartbeat();}standbyReplies=0;}
                    else if(standbySilent&&++standbyReplies==2){listener.returned();}
                }
                if(online && (now-lastReply>3500||!videoEnabled)){online=false;statusSample=null;ride.pause(now);standbyReplies=0;if(videoEnabled)listener.lost();}
                long nowNs = SystemClock.elapsedRealtimeNanos();
                if(videoEnabled && nowNs>=nextFrameNs && now>=encoderRetry){
                    nextFrameNs += framePeriodNs;
                    if (nextFrameNs <= nowNs) nextFrameNs = nowNs + framePeriodNs;
                    try{
                        if(encoder==null)encoder=new VideoEncoder(frameRate);
                        int limit = prefs.getInt("scale", 80);
                        String id = Dashboard.selectedId(context, prefs);
                        int generation=videoGeneration;
                        Ride frame=ride.snapshot(now,limit);
                        dashboard.draw(encoder.canvas,encoder.pixels,frame,id,now);
                        if (online && Dashboard.WARP_TUNNEL.equals(id)) publishWarpPreview(encoder.pixels, generation);
                        encoder.frame(now,protocol,video);failures=0;
                        long renderedAt=SystemClock.elapsedRealtime();
                        if(online&&frame.authenticated&&videoEnabled&&generation==videoGeneration&&renderedAt>=nextSample){
                            statusSample=new StatusSample(generation,statusLuminance(encoder.pixels),renderedAt);
                            nextSample=renderedAt+DashboardStatusTheme.SAMPLE_INTERVAL;
                        }
                    }catch(PortUnreachableException e){if(encoder!=null)encoder.keyframe();nextFrameNs=nowNs+220_000_000L;}
                    catch(IllegalStateException|IOException e){if(encoder!=null){encoder.close();encoder=null;}encoderRetry=now+Math.min(8000,1000L<<Math.min(3,failures++));listener.message("重试视频编码 · "+e.getMessage());}
                }else if(!videoEnabled&&encoder!=null){encoder.close();encoder=null;}
                long waitMs = videoEnabled && now >= encoderRetry
                    ? (nextFrameNs - SystemClock.elapsedRealtimeNanos()) / 1_000_000 : 15;
                Thread.sleep(Math.max(1, Math.min(15, waitMs)));
            }
        }finally{statusSample=null;if(encoder!=null)encoder.close();if(!running){byte[] bye=NinebotProtocol.bye();try{control.send(new DatagramPacket(bye,bye.length));}catch(Exception ignored){}}}
    }
    private static int statusLuminance(Bitmap frame) {
        int sum=0,count=0;
        for(int y=8;y<=32;y+=8)for(int x=20;x<=252;x+=16){
            sum+=DashboardStatusTheme.luminance(frame.getPixel(x,y));
            count++;
        }
        return sum/count;
    }
    private static final class VideoEncoder implements AutoCloseable{
        MediaCodec codec;GpuEncoderSurface surface;byte[] config={};
        final Bitmap pixels=Bitmap.createBitmap(848,480,Bitmap.Config.ARGB_8888);final Canvas canvas=new Canvas(pixels);
        final MediaCodec.BufferInfo info=new MediaCodec.BufferInfo();
        final ByteArrayOutputStream fragments=new ByteArrayOutputStream();long fragmentPts=-1,first=-1;boolean partialKey;
        VideoEncoder(int frameRate)throws IOException{
            try{
                codec=MediaCodec.createEncoderByType("video/avc");MediaFormat f=MediaFormat.createVideoFormat("video/avc",848,480);
                f.setInteger(MediaFormat.KEY_COLOR_FORMAT,MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface);f.setInteger(MediaFormat.KEY_BIT_RATE,1900000);
                f.setInteger(MediaFormat.KEY_FRAME_RATE,frameRate);f.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL,1);f.setInteger(MediaFormat.KEY_PROFILE,MediaCodecInfo.CodecProfileLevel.AVCProfileBaseline);
                codec.configure(f,null,null,MediaCodec.CONFIGURE_FLAG_ENCODE);surface=new GpuEncoderSurface(codec.createInputSurface(),848,480);codec.start();
            }catch(IOException|RuntimeException e){close();throw e;}
        }
        void keyframe(){Bundle b=new Bundle();b.putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME,0);codec.setParameters(b);}
        void frame(long now,NinebotProtocol protocol,DatagramSocket video)throws Exception{
            surface.submit(pixels,now*1000,true);
            for(int n=0;n<32;n++){
                int i=codec.dequeueOutputBuffer(info,0);
                if(i==MediaCodec.INFO_TRY_AGAIN_LATER)return;
                if(i==MediaCodec.INFO_OUTPUT_FORMAT_CHANGED){
                    config=new byte[0];MediaFormat actual=codec.getOutputFormat();
                    for(String key:new String[]{"csd-0","csd-1"})if(actual.containsKey(key))config=Avc.join(config,Avc.annexB(Avc.bytes(actual.getByteBuffer(key))));
                    continue;
                }if(i<0)continue;
                byte[] frame;try{ByteBuffer data=codec.getOutputBuffer(i);if(data==null||info.size==0)continue;data.position(info.offset);data.limit(info.offset+info.size);frame=Avc.bytes(data);}finally{codec.releaseOutputBuffer(i,false);}
                if((info.flags&MediaCodec.BUFFER_FLAG_CODEC_CONFIG)!=0){config=Avc.annexB(frame);continue;}
                if(fragments.size()>0&&fragmentPts!=info.presentationTimeUs){fragments.reset();partialKey=false;keyframe();}
                partialKey|=(info.flags&MediaCodec.BUFFER_FLAG_KEY_FRAME)!=0;fragmentPts=info.presentationTimeUs;fragments.write(frame);
                if((info.flags&MediaCodec.BUFFER_FLAG_PARTIAL_FRAME)!=0)continue;
                byte[] bytes=Avc.annexB(fragments.toByteArray());fragments.reset();
                boolean key=partialKey||Avc.hasNal(bytes,5);partialKey=false;
                if(key&&(!Avc.hasNal(bytes,7)||!Avc.hasNal(bytes,8)))bytes=Avc.join(config,bytes);
                if(key&&(!Avc.hasNal(bytes,7)||!Avc.hasNal(bytes,8))){keyframe();continue;}
                if(first<0)first=info.presentationTimeUs;
                protocol.sendFrame(bytes,Math.max(0,(info.presentationTimeUs-first)/1000),key,true,
                    packet->video.send(new DatagramPacket(packet,packet.length)));
            }
        }
        public void close(){try{if(surface!=null)surface.close();}finally{if(codec!=null){try{codec.stop();}catch(RuntimeException ignored){}codec.release();}pixels.recycle();}}
    }
}
