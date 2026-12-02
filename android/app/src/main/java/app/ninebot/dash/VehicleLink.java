package app.ninebot.dash;

import android.bluetooth.*;
import android.content.*;
import android.os.*;
import java.util.*;
import java.nio.charset.StandardCharsets;

/** One selected vehicle, one serialized GATT connection and one outstanding telemetry read. */
final class VehicleLink {
    static final UUID SERVICE=uart(1),WRITE=uart(2),NOTIFY=uart(3),CCCD=UUID.fromString("00002902-0000-1000-8000-00805f9b34fb");
    private static final int DISPLAY_BOARD=0x01;
    private static final int TIRE_BOARD=0x04, TIRE_REGISTER=0x8a, TIRE_TIMEOUT=1250;
    private static final long TIRE_INTERVAL=30_000;
    private static final long GEN2_TRIP_INTERVAL=2_500;
    private static final int NOS_TIMEOUT=350;
    private static final long NOS_INTERVAL=250, NOS_RETRY_DELAY=125;
    private static final long WHEEL_INTERVAL=500, WHEEL_RETRY_DELAY=4000;
    private static final long IDLE_TICK_INTERVAL=125, NOS_TICK_INTERVAL=75;
    static UUID uart(int i){return UUID.fromString("6e40000"+i+"-b5a3-f393-e0a9-e50e24dcca9e");}
    interface Events {void status(String s);CastSession.StatusSample statusSample();void projection(boolean active);void paired();void ended(boolean retry,String why);}
    enum Phase {DISCOVER,PREPARE,PAIR,AUTH,OPEN,ACTIVE,STANDBY,CLOSED}
    final Handler h=new Handler(Looper.getMainLooper());
    final Context context;final Ride ride;final Events events;final BluetoothDevice device;final OwnerKeys keys;final boolean pair;
    BluetoothGatt gatt;BluetoothGattCharacteristic write;Phase phase=Phase.DISCOVER;
    OwnerSession crypto;byte[] name,nonce,sn,candidate,pending=new byte[0];
    final ArrayDeque<byte[]> queue=new ArrayDeque<>();
    long deadline,nextCommand,writeAt,readAt;int mtu=23,reading=-1,slot;boolean busy,readyForP;
    final long[] next=new long[256];
    private final DashboardStatusTheme statusTheme=new DashboardStatusTheme();
    private boolean statusWrite;
    private int tireMisses;
    private int nosMisses;
    private boolean nosTimeoutRetried;
    private final int[] gen2TripMisses=new int[2];
    private long wheelRetryAt;
    static long now(){return SystemClock.elapsedRealtime();}
    VehicleLink(Context c,BluetoothDevice d,String vehicleName,boolean pairing,Ride r,Events e){
        context=c;device=d;events=e;ride=r;pair=pairing;keys=new OwnerKeys(c);
        byte[] b=vehicleName.getBytes(StandardCharsets.UTF_8);name=Arrays.copyOfRange(b,Math.max(0,b.length-16),b.length);
    }
    void start(){
        try{crypto=new OwnerSession(name);deadline=now()+18000;gatt=device.connectGatt(context,false,callback,BluetoothDevice.TRANSPORT_LE,BluetoothDevice.PHY_LE_1M_MASK,h);
            if(gatt==null)throw new IllegalStateException("系统未建立 GATT 连接");h.post(tick);}
        catch(Exception e){end(false,e.getMessage());}
    }
    private void phase(Phase p,int timeout){phase=p;deadline=now()+timeout;nextCommand=now()+2000;}
    private final BluetoothGattCallback callback=new BluetoothGattCallback(){
        @Override public void onConnectionStateChange(BluetoothGatt g,int status,int state){
            if(g!=gatt)return;
            if(status!=0||state==BluetoothProfile.STATE_DISCONNECTED){end(!pair,"车辆蓝牙已断开");return;}
            if(state==BluetoothProfile.STATE_CONNECTED){events.status("正在发现九号蓝牙服务");if(!g.discoverServices())end(true,"服务发现失败");}
        }
        @Override public void onServicesDiscovered(BluetoothGatt g,int status){
            if(g!=gatt)return;
            BluetoothGattService s=g.getService(SERVICE);
            if(status!=0||s==null||(write=s.getCharacteristic(WRITE))==null||s.getCharacteristic(NOTIFY)==null){end(false,"所选设备没有九号指令服务");return;}
            if(!g.requestMtu(247))subscribe(g);
        }
        @Override public void onMtuChanged(BluetoothGatt g,int size,int status){if(g!=gatt)return;mtu=status==0?size:23;subscribe(g);}
        @Override public void onDescriptorWrite(BluetoothGatt g,BluetoothGattDescriptor d,int status){
            if(g!=gatt||phase!=Phase.DISCOVER)return;
            try{if(status!=0)throw new Exception("通知订阅失败");phase(Phase.PREPARE,8000);send(4,0x5b,0);}
            catch(Exception e){end(false,e.getMessage());}
        }
        @Override public void onCharacteristicWrite(BluetoothGatt g,BluetoothGattCharacteristic c,int status){
            if(g!=gatt)return;
            boolean optional=statusWrite;
            statusWrite=false;busy=false;
            if(status!=0&&!optional){end(true,"蓝牙写入失败 "+status);return;}
            pump();
        }
        @Override public void onCharacteristicChanged(BluetoothGatt g,BluetoothGattCharacteristic c){if(g==gatt&&NOTIFY.equals(c.getUuid()))received(c.getValue());}
        @Override public void onCharacteristicChanged(BluetoothGatt g,BluetoothGattCharacteristic c,byte[] data){if(g==gatt&&NOTIFY.equals(c.getUuid()))received(data);}
    };
    private void subscribe(BluetoothGatt g){
        BluetoothGattCharacteristic c=g.getService(SERVICE).getCharacteristic(NOTIFY);
        BluetoothGattDescriptor d=c.getDescriptor(CCCD);
        if(d==null||!g.setCharacteristicNotification(c,true)){end(false,"设备不支持通知");return;}
        d.setValue(BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE);
        if(!g.writeDescriptor(d))end(true,"无法订阅车辆通知");
    }
    private void send(int dst,int command,int index,byte... payload)throws Exception{
        byte[] frame=crypto.send(dst,command,index,payload);int n=Math.max(20,Math.min(512,mtu-3));
        for(int off=0;off<frame.length;off+=n)queue.add(Arrays.copyOfRange(frame,off,Math.min(frame.length,off+n)));
        pump();
    }
    private void pump(){
        if(gatt==null||busy||queue.isEmpty())return;
        if(!writeFrame(queue.remove(),false))end(true,"蓝牙发送队列不可用");
    }
    private boolean writeFrame(byte[] bytes,boolean optional){
        write.setWriteType((write.getProperties()&BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE)!=0?BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE:BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT);
        write.setValue(bytes);busy=true;statusWrite=optional;writeAt=now();
        if(gatt.writeCharacteristic(write))return true;
        busy=false;statusWrite=false;
        return false;
    }
    private void sendStatusTheme(DashboardStatusTheme.Mode mode)throws Exception{
        // The four-byte payload fits a single ATT write even at the minimum MTU.
        byte[] frame=crypto.send(DashboardStatusTheme.BOARD,DashboardStatusTheme.COMMAND,DashboardStatusTheme.REGISTER,mode.payload());
        statusTheme.sent(mode);
        writeFrame(frame,true);
    }
    private void received(byte[] bytes){
        if(bytes==null||phase==Phase.CLOSED)return;
        byte[] all=Arrays.copyOf(pending,pending.length+bytes.length);System.arraycopy(bytes,0,all,pending.length,bytes.length);
        int i=0;
        try{while(i+2<all.length){
            if(all[i]!=0x5a||all[i+1]!=(byte)0xa5||(all[i+2]&255)>242){i++;continue;}
            int len=(all[i+2]&255)+13;if(i+len>all.length)break;
            handle(crypto.receive(Arrays.copyOfRange(all,i,i+len)));i+=len;
            if(phase==Phase.CLOSED)return;
        }pending=Arrays.copyOfRange(all,i,all.length);}
        catch(Exception e){end(false,e.getMessage());}
    }
    private void auth()throws Exception{crypto.setKey(candidate,nonce);phase(Phase.AUTH,8000);send(4,0x5d,0,sn);}
    private void open()throws Exception{statusTheme.reset();phase(Phase.OPEN,12000);events.status("已认证，等待仪表开启投屏");send(0x23,0x71,0,(byte)1);}
    void wake(){if(phase==Phase.STANDBY){try{open();}catch(Exception e){end(true,e.getMessage());}}}
    private void handle(byte[] b)throws Exception{
        if(b.length<4||(b[1]&255)!=0x3e)return;
        int src=b[0]&255,cmd=b[2]&255,index=b[3]&255;byte[] data=Arrays.copyOfRange(b,4,b.length);
        if(src==4&&cmd==0x5b&&phase==Phase.PREPARE){
            if(data.length<=16||data.length>80)throw new Exception("车辆身份参数长度无效");
            nonce=Arrays.copyOf(data,16);sn=Arrays.copyOfRange(data,16,data.length);crypto.begin(nonce);
            candidate=keys.load(device.getAddress());
            if(!pair&&candidate!=null&&index!=0){auth();return;}
            if(!pair)throw new Exception("请先在「选择车辆」中完成 P 键配对");
            candidate=keys.candidate(device.getAddress());crypto.setKey(name,nonce);phase(Phase.PAIR,65000);
            events.status("等待车机就绪，请稍候");send(4,0x5c,0,candidate);return;
        }
        if(src==4&&cmd==0x5c&&phase==Phase.PAIR){
            if(index==1)auth();else if(index==0&&!readyForP){readyForP=true;events.status("车机已就绪，请短按车上的 P 键");}return;
        }
        if(src==4&&cmd==0x5d&&phase==Phase.AUTH){
            if(index!=1)throw new Exception("车辆拒绝本机配对记录。请在车辆设置中确认配对状态");
            if(pair){close();events.paired();return;}
            synchronized(ride){ride.authenticated=true;}open();return;
        }
        if(src==0x23&&cmd==0x71){
            if(phase==Phase.OPEN&&index==0){
                phase=Phase.ACTIVE;
                ride.setBrakeAssistAvailable(true);
                events.projection(true);
            }
            else if((phase==Phase.ACTIVE||phase==Phase.OPEN)&&index==255&&data.length==1&&data[0]==0){
                phase=Phase.STANDBY;
                ride.setBrakeAssistAvailable(false);
                statusTheme.reset();
                if(reading==TIRE_REGISTER||Ride.isGen2TripRegister(reading)||reading==Ride.NOS_REGISTER
                        ||reading==Ride.WHEEL_SPEED_REGISTER)reading=-1;
                ride.clearTires();
                ride.clearGen2Trip();
                ride.clearNos();
                events.projection(false);
            }
            else if((phase==Phase.ACTIVE||phase==Phase.OPEN)&&index==0x30)send(0x23,0x71,0x30,(byte)1);
            return;
        }
        long time=now();
        if(phase==Phase.ACTIVE&&cmd==4&&index==reading&&time-readAt<readTimeout(index)){
            if(index==TIRE_REGISTER){
                // rTirePressureRealTimeInfo belongs to the BLE board, not the display's 0x8A field.
                Ride.TireReadings tires=src==TIRE_BOARD?Ride.TireReadings.decode(data):null;
                if(tires!=null){
                    reading=-1;
                    tireMisses=0;
                    ride.tireReading(tires,time);
                }
                return;
            }
            if(src!=DISPLAY_BOARD)return;
            if(index==Ride.NOS_REGISTER){
                reading=-1;
                if(ride.readNos(data,time)){
                    nosTimeoutRetried=false;
                    nosMisses=0;
                }else backoffNos(time);
                return;
            }
            if(Ride.isGen2TripRegister(index)){
                if(data.length!=Ride.GEN2_READ_LENGTH)return;
                reading=-1;
                if(ride.readGen2Trip(index,data,time))gen2TripMisses[index-Ride.GEN2_TRIP_DISTANCE]=0;
                else backoffGen2Trip(index,time);
                return;
            }
            boolean precise=context.getSharedPreferences("dash",0).getBoolean("precise",false);
            if((index==0xaf&&!precise)||(index==0x25&&precise)){reading=-1;return;}
            reading=-1;
            if(index==Ride.WHEEL_SPEED_REGISTER){
                double speed=Ride.decodeWheel(data);
                ride.wheelReading(speed,time,readAt);
                if(!Double.isFinite(speed))deferWheelRead(time);
            }else if(index==0xb5&&data.length>=1&&data.length<=2&&(data[0]&255)<=100)ride.reading(index,data[0]&255,now());
            else if(index==0xbd){
                double watts=data.length==2?(short)((data[0]&255)+((data[1]&255)*256)):Double.NaN;
                ride.reading(index,watts,time);
            }else if(data.length==2){int word=(data[0]&255)+(data[1]&255)*256;
                if(word!=65535)ride.reading(index,word*.1,now());}
        }
    }
    private static int readTimeout(int register){
        if(register==Ride.NOS_REGISTER)return NOS_TIMEOUT;
        return register==TIRE_REGISTER?TIRE_TIMEOUT:900;
    }
    private void backoffNos(long now){
        nosMisses=Math.min(2,nosMisses+1);
        next[Ride.NOS_REGISTER]=now+(nosMisses==1?60_000:300_000);
    }
    private void timeoutNos(long now){
        if(!nosTimeoutRetried&&ride.nosPercent(now)!=null){
            nosTimeoutRetried=true;
            ride.clearNosRelease();
            next[Ride.NOS_REGISTER]=now+NOS_RETRY_DELAY;
        }else{
            ride.clearNos();
            backoffNos(now);
        }
    }
    private void backoffGen2Trip(int register,long now){
        int index=register-Ride.GEN2_TRIP_DISTANCE;
        int misses=Math.min(2,gen2TripMisses[index]+1);
        gen2TripMisses[index]=misses;
        next[register]=now+(misses==1?60_000:300_000);
    }
    private void deferWheelRead(long time){
        wheelRetryAt=time+WHEEL_RETRY_DELAY;
        next[Ride.WHEEL_SPEED_REGISTER]=wheelRetryAt;
    }
    private void requestWheelSpeed(long time)throws Exception{
        reading=Ride.WHEEL_SPEED_REGISTER;
        next[reading]=time+WHEEL_INTERVAL;
        send(DISPLAY_BOARD,1,reading,(byte)2);
        readAt=writeAt;
    }
    private final Runnable tick=new Runnable(){public void run(){
        if(phase==Phase.CLOSED)return;
        long t=now();
        try{
            if(busy&&t-writeAt>4000){end(true,"蓝牙写入超时");return;}
            if(phase!=Phase.ACTIVE&&phase!=Phase.STANDBY&&t>=deadline){end(!pair,"车辆响应超时");return;}
            CastSession.StatusSample sample=phase==Phase.ACTIVE?events.statusSample():null;
            if(sample!=null)statusTheme.observe(sample.luminance,sample.sampledAt);
            if(!busy&&queue.isEmpty()){
                if(phase==Phase.PAIR&&t>=nextCommand){nextCommand=t+2000;send(4,0x5c,0,candidate);}
                if(phase==Phase.OPEN&&t>=nextCommand){nextCommand=t+2000;send(0x23,0x71,0,(byte)1);}
                if(phase==Phase.ACTIVE){
                    if(reading>=0&&t-readAt>=readTimeout(reading)){
                        if(reading==TIRE_REGISTER){
                            tireMisses=Math.min(2,tireMisses+1);
                            next[reading]=t+(tireMisses==1?60_000:300_000);
                        }else if(Ride.isGen2TripRegister(reading))backoffGen2Trip(reading,t);
                        else if(reading==Ride.NOS_REGISTER)timeoutNos(t);
                        else if(reading==Ride.WHEEL_SPEED_REGISTER)deferWheelRead(t);
                        else {
                            next[reading]=t+4000;
                            if(reading==0xbd)ride.clearNosRelease();
                        }
                        reading=-1;
                    }
                    boolean precise=context.getSharedPreferences("dash",0).getBoolean("precise",false);
                    int[] fields={0xb5,precise?0xaf:0x25,0xbd,Ride.WHEEL_SPEED_REGISTER,TIRE_REGISTER,Ride.GEN2_TRIP_DISTANCE,Ride.GEN2_RUNNING_TIME,Ride.NOS_REGISTER};
                    DashboardStatusTheme.Mode mode=sample!=null&&reading<0?statusTheme.pending(t):null;
                    if(reading<0&&t>=wheelRetryAt&&ride.takeBrakeWheelRefresh(t))requestWheelSpeed(t);
                    else if(mode!=null)sendStatusTheme(mode);
                    else if(reading<0)for(int n=0;n<fields.length;n++){int f=fields[(slot+n)%fields.length];if(t<next[f] || (f==Ride.WHEEL_SPEED_REGISTER && !ride.usesWheel()))continue;
                        slot=(slot+n+1)%fields.length;
                        if(f==Ride.WHEEL_SPEED_REGISTER)requestWheelSpeed(t);
                        else {
                            reading=f;readAt=t;
                            if(f==TIRE_REGISTER){
                                next[f]=t+TIRE_INTERVAL;
                                send(TIRE_BOARD,1,f,(byte)Ride.TireReadings.LENGTH);
                            }else if(Ride.isGen2TripRegister(f)){
                                next[f]=t+GEN2_TRIP_INTERVAL;
                                send(DISPLAY_BOARD,1,f,(byte)Ride.GEN2_READ_LENGTH);
                            }else{
                                next[f]=t+(f==Ride.NOS_REGISTER?NOS_INTERVAL:f==0xbd?250:2500);
                                send(DISPLAY_BOARD,1,f,(byte)2);
                            }
                        }
                        break;
                    }
                }
            }
        }catch(Exception e){end(false,e.getMessage());return;}
        if(phase!=Phase.CLOSED){
            boolean activeNos=phase==Phase.ACTIVE&&ride.nosPercent(t)!=null;
            h.postDelayed(this,activeNos?NOS_TICK_INTERVAL:IDLE_TICK_INTERVAL);
        }
    }};
    void close(){phase=Phase.CLOSED;statusTheme.reset();h.removeCallbacks(tick);queue.clear();ride.clearVehicle();
        BluetoothGatt g=gatt;gatt=null;if(g!=null){try{g.disconnect();}finally{g.close();}}}
    private void end(boolean retry,String why){if(phase==Phase.CLOSED)return;close();events.ended(retry,why==null?"车辆连接失败":why);}
}
