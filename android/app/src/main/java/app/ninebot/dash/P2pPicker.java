package app.ninebot.dash;

import android.app.Activity;
import android.app.AlertDialog;
import android.net.wifi.p2p.WifiP2pDevice;
import android.net.wifi.p2p.WifiP2pManager;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.widget.ArrayAdapter;
import android.widget.ListView;
import android.widget.Toast;

import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;

/** Discovers Wi-Fi Direct peers for explicit selection. The projection service owns connections. */
final class P2pPicker {
    interface Select { void device(String address, String name); }

    private final Activity activity;
    private final Select select;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final List<WifiP2pDevice> peers = new ArrayList<>();
    private WifiP2pManager manager;
    private WifiP2pManager.Channel channel;
    private AlertDialog dialog;
    private ArrayAdapter<String> rows;
    private boolean discovering;

    P2pPicker(Activity activity, Select select) {
        this.activity = activity;
        this.select = select;
    }

    void show() {
        manager = activity.getSystemService(WifiP2pManager.class);
        if (manager == null) {
            Toast.makeText(activity, "此手机无法使用 Wi-Fi Direct", Toast.LENGTH_LONG).show();
            return;
        }
        try {
            channel = manager.initialize(activity.getApplicationContext(), Looper.getMainLooper(), this::channelLost);
        } catch (RuntimeException e) {
            channel = null;
        }
        if (channel == null) {
            Toast.makeText(activity, "无法开启 Wi-Fi Direct，请检查手机 Wi-Fi", Toast.LENGTH_LONG).show();
            return;
        }

        rows = new ArrayAdapter<>(activity, android.R.layout.simple_list_item_1);
        ListView list = new ListView(activity);
        list.setAdapter(rows);
        dialog = new AlertDialog.Builder(activity)
            .setTitle("选择自己的 Wi-Fi Direct 仪表")
            .setMessage("先开启仪表投屏。只选择你自己的仪表。")
            .setView(list)
            .setNegativeButton("取消", null)
            .create();
        dialog.setOnDismissListener(d -> stop());
        list.setOnItemClickListener((parent, view, position, id) -> {
            WifiP2pDevice peer = peers.get(position);
            dialog.dismiss();
            select.device(peer.deviceAddress, name(peer));
        });
        dialog.show();
        discover.run();
        refresh.run();
    }

    void dismiss() {
        if (dialog != null) dialog.dismiss();
        else stop();
    }

    private boolean active() {
        return channel != null && dialog != null && dialog.isShowing();
    }

    private final Runnable discover = new Runnable() {
        @Override public void run() {
            if (!active()) return;
            try {
                manager.discoverPeers(channel, new WifiP2pManager.ActionListener() {
                    @Override public void onSuccess() { discovering = active(); }
                    @Override public void onFailure(int reason) {
                        if (active() && peers.isEmpty()) dialog.setMessage("暂未发现仪表，请确认 Wi-Fi、定位和仪表投屏已开启。");
                    }
                });
            } catch (RuntimeException e) {
                if (active()) dialog.setMessage("无法搜索仪表，请检查 Wi-Fi 和附近设备权限。");
            }
            main.postDelayed(this, 20000);
        }
    };

    private final Runnable refresh = new Runnable() {
        @Override public void run() {
            if (!active()) return;
            try { manager.requestPeers(channel, available -> update(available.getDeviceList())); }
            catch (RuntimeException e) {
                if (active()) dialog.setMessage("无法读取 Wi-Fi Direct 设备，请检查系统权限。");
            }
            main.postDelayed(this, 1500);
        }
    };

    private void update(java.util.Collection<WifiP2pDevice> available) {
        if (!active()) return;
        peers.clear();
        for (WifiP2pDevice peer : available) {
            if (peer.deviceAddress != null && peer.deviceAddress.matches("(?i)([0-9a-f]{2}:){5}[0-9a-f]{2}")) {
                peers.add(peer);
            }
        }
        peers.sort(Comparator.comparing(P2pPicker::name).thenComparing(peer -> peer.deviceAddress));
        rows.setNotifyOnChange(false);
        rows.clear();
        for (WifiP2pDevice peer : peers) rows.add(name(peer) + "\n" + peer.deviceAddress);
        rows.notifyDataSetChanged();
    }

    private static String name(WifiP2pDevice peer) {
        return peer.deviceName == null || peer.deviceName.isEmpty() ? "未命名设备" : peer.deviceName;
    }

    private void channelLost() {
        main.removeCallbacksAndMessages(null);
        channel = null;
        if (dialog != null && dialog.isShowing()) dialog.setMessage("Wi-Fi Direct 已停用，请返回后重试。");
    }

    private void stop() {
        main.removeCallbacksAndMessages(null);
        WifiP2pManager.Channel old = channel;
        channel = null;
        dialog = null;
        if (old != null) {
            if (discovering) {
                try { manager.stopPeerDiscovery(old, null); } catch (RuntimeException ignored) {}
            }
            if (Build.VERSION.SDK_INT >= 27) old.close();
        }
        discovering = false;
    }
}
