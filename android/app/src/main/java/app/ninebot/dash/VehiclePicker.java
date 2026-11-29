package app.ninebot.dash;

import android.app.*;
import android.bluetooth.*;
import android.bluetooth.le.*;
import android.content.*;
import android.os.*;
import android.widget.*;
import java.util.*;

final class VehiclePicker {
    interface Select {void device(BluetoothDevice d,String name);}
    final Activity a;final Select select;
    private final Handler h=new Handler(Looper.getMainLooper());
    private BluetoothLeScanner scanner;private AlertDialog dialog;private ArrayAdapter<String> rows;
    private final LinkedHashMap<String,BluetoothDevice> devices=new LinkedHashMap<>();
    private final Map<String,String> names=new HashMap<>();private final Set<String> connected=new HashSet<>(),identified=new HashSet<>();
    VehiclePicker(Activity a,Select cb){this.a=a;select=cb;}
    static boolean supported(ScanRecord record){
        if(record==null)return false;
        for(int id:new int[]{0x424e,0x434e,0x0f1f}){
            byte[] p=record.getManufacturerSpecificData(id);
            if(p==null||p.length<(id==0x434e?4:id==0x424e?3:2))continue;
            int sum=0;for(int i=0;i<p.length-1;i++)sum+=p[i]&255;
            if(((~sum)&255)!=(p[p.length-1]&255))continue;
            int version=id==0x424e?p[1]&255:id==0x434e?p[2]&255:p[0]&15;
            if(version==2)return true;
        }return false;
    }
    void show(){
        BluetoothManager manager=a.getSystemService(BluetoothManager.class);BluetoothAdapter adapter=manager.getAdapter();
        if(adapter==null||!adapter.isEnabled()){Toast.makeText(a,"请先打开手机蓝牙",Toast.LENGTH_LONG).show();return;}
        rows=new ArrayAdapter<>(a,android.R.layout.simple_list_item_1);
        String saved=a.getSharedPreferences("dash",0).getString("address","");
        for(BluetoothDevice device:manager.getConnectedDevices(BluetoothProfile.GATT)){
            String addr=device.getAddress();connected.add(addr);
            if(addr.equals(saved))identified.add(addr);
            add(device,device.getName());
        }
        ListView list=new ListView(a);list.setAdapter(rows);
        dialog=new AlertDialog.Builder(a).setTitle("选择车辆 · 扫描中").setView(list).setNegativeButton("取消",null).create();
        dialog.setOnDismissListener(d->stop());dialog.show();
        list.setOnItemClickListener((v,item,pos,id)->{
            BluetoothDevice d=new ArrayList<>(devices.values()).get(pos);
            if(!identified.contains(d.getAddress())){Toast.makeText(a,"等待这台设备的九号 V2 广播，再选择配对",Toast.LENGTH_LONG).show();return;}
            String label=names.get(d.getAddress());dialog.dismiss();select.device(d,label);
        });
        scanner=adapter.getBluetoothLeScanner();if(scanner!=null)scanner.startScan(null,new ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build(),scan);
        h.postDelayed(()->{stop();if(dialog!=null&&dialog.isShowing())dialog.setTitle(rows.isEmpty()?"未发现车辆 · 请确认车辆已上电":"选择车辆 · 扫描完成");},18000);
    }
    void dismiss(){if(dialog!=null&&dialog.isShowing())dialog.dismiss();else stop();}
    private void stop(){h.removeCallbacksAndMessages(null);if(scanner!=null){try{scanner.stopScan(scan);}catch(RuntimeException ignored){}scanner=null;}}
    private void add(BluetoothDevice d,String name){
        String addr=d.getAddress();devices.put(addr,d);
        if(name!=null&&!name.isEmpty())names.put(addr,name);
        rows.clear();
        for(String key:devices.keySet()){
            String state=connected.contains(key)?"手机已连接":"附近车辆";
            if(!identified.contains(key))state+=" · 等待九号广播";
            rows.add(names.getOrDefault(key,"未命名设备")+"  ·  "+key.substring(key.length()-5)+"\n"+state);
        }
    }
    private final ScanCallback scan=new ScanCallback(){
        public void onScanResult(int type,ScanResult r){
            ScanRecord record=r.getScanRecord();if(!supported(record))return;
            String label=record.getDeviceName();if(label==null||label.isEmpty())label=r.getDevice().getName();
            if(label==null||label.trim().isEmpty())return;
            identified.add(r.getDevice().getAddress());add(r.getDevice(),label);
        }
        public void onScanFailed(int error){if(dialog!=null&&dialog.isShowing())dialog.setTitle("扫描失败 · "+error);}
    };
}
