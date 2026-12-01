package app.ninebot.dash;

import android.app.Activity;
import android.app.AlertDialog;
import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothManager;
import android.bluetooth.le.BluetoothLeScanner;
import android.bluetooth.le.ScanCallback;
import android.bluetooth.le.ScanRecord;
import android.bluetooth.le.ScanResult;
import android.bluetooth.le.ScanSettings;
import android.content.SharedPreferences;
import android.os.Handler;
import android.os.Looper;
import android.os.ParcelUuid;
import android.widget.ArrayAdapter;
import android.widget.ListView;
import android.widget.Toast;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/** Device setup is separate from read sessions and saves only an explicit user's choice. */
final class AuxBatteryPicker {
    private static final ParcelUuid ANT_UUID = new ParcelUuid(AuxBatteryLink.ANT_SERVICE);

    private AuxBatteryPicker() {}

    static void show(Activity activity, Runnable changed) {
        SharedPreferences prefs = AuxBatteryLink.settings(activity);
        AuxBatteryLink.Source[] sources = AuxBatteryLink.Source.values();
        String[] labels = new String[sources.length];
        for (int i = 0; i < sources.length; i++) {
            AuxBatteryLink.Source source = sources[i];
            labels[i] = source.label + " · " + (source.address(prefs).isEmpty() ? "未选择"
                : source.name(prefs) + (source.enabledAddress(prefs).isEmpty() ? "（已暂停）" : ""));
        }
        new AlertDialog.Builder(activity).setTitle("辅助电池遥测")
            .setItems(labels, (dialog, which) -> manage(activity, sources[which], prefs, changed))
            .setNegativeButton("关闭", null).show();
    }

    private static void manage(Activity activity, AuxBatteryLink.Source source,
                               SharedPreferences prefs, Runnable changed) {
        if (source.address(prefs).isEmpty()) {
            pick(activity, source, prefs, changed);
            return;
        }
        boolean enabled = !source.enabledAddress(prefs).isEmpty();
        String[] actions = {"选择其他设备", enabled ? "暂停读取" : "恢复读取", "忘记所选设备"};
        new AlertDialog.Builder(activity).setTitle(source.label)
            .setItems(actions, (dialog, which) -> {
                if (which == 0) {
                    pick(activity, source, prefs, changed);
                } else {
                    SharedPreferences.Editor edit = prefs.edit();
                    if (which == 1) {
                        edit.putBoolean(source.key + ".enabled", !enabled);
                    } else {
                        edit.remove(source.key + ".address").remove(source.key + ".name")
                            .remove(source.key + ".enabled");
                        if (source == AuxBatteryLink.Source.XIAOHA) edit.remove(AuxBatteryLink.XIAOHA_IDENTIFIER);
                    }
                    edit.apply();
                    if (changed != null) changed.run();
                }
            }).setNegativeButton("关闭", null).show();
    }

    private static void pick(Activity activity, AuxBatteryLink.Source source,
                             SharedPreferences prefs, Runnable changed) {
        if (!AuxBatteryLink.canScan(activity) || !AuxBatteryLink.canConnect(activity)) {
            toast(activity, "请允许蓝牙扫描权限后再选择电池");
            return;
        }
        BluetoothManager manager = activity.getSystemService(BluetoothManager.class);
        BluetoothAdapter adapter = manager == null ? null : manager.getAdapter();
        BluetoothLeScanner scanner;
        try {
            scanner = adapter == null || !adapter.isEnabled() ? null : adapter.getBluetoothLeScanner();
        } catch (RuntimeException e) {
            scanner = null;
        }
        if (scanner == null) {
            toast(activity, "请打开手机蓝牙");
            return;
        }
        new Search(activity, source, prefs, changed, scanner).show();
    }

    private static void toast(Activity activity, String message) {
        Toast.makeText(activity, message, Toast.LENGTH_LONG).show();
    }

    private static final class Candidate {
        final String address, title, name, identifier;

        Candidate(String address, String title, String name, String identifier) {
            this.address = address;
            this.title = title;
            this.name = name;
            this.identifier = identifier;
        }
    }

    private static final class Search {
        private final Activity activity;
        private final AuxBatteryLink.Source source;
        private final SharedPreferences prefs;
        private final Runnable changed;
        private final BluetoothLeScanner scanner;
        private final Handler main = new Handler(Looper.getMainLooper());
        private final Map<String, Candidate> devices = new LinkedHashMap<>();
        private final ArrayAdapter<String> rows;
        private List<Candidate> displayed = new ArrayList<>();
        private AlertDialog dialog;
        private boolean scanning;

        Search(Activity activity, AuxBatteryLink.Source source, SharedPreferences prefs,
               Runnable changed, BluetoothLeScanner scanner) {
            this.activity = activity;
            this.source = source;
            this.prefs = prefs;
            this.changed = changed;
            this.scanner = scanner;
            rows = new ArrayAdapter<>(activity, android.R.layout.simple_list_item_1);
        }

        void show() {
            ListView list = new ListView(activity);
            list.setAdapter(rows);
            dialog = new AlertDialog.Builder(activity).setTitle("选择自己的" + source.label)
                .setView(list).setNegativeButton("取消", null).create();
            dialog.setOnDismissListener(ignored -> {
                stop();
                main.removeCallbacksAndMessages(null);
                dialog = null;
            });
            list.setOnItemClickListener((parent, view, position, id) -> {
                if (position < displayed.size()) select(displayed.get(position));
            });
            dialog.show();
            dialog.setTitle("正在搜索" + source.label + "…");
            try {
                scanning = true;
                scanner.startScan(null, new ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY)
                    .build(), callback);
                main.postDelayed(() -> finish(devices.isEmpty() ? "未找到，请确认电池已开启蓝牙"
                    : "选择自己的" + source.label), 15_000);
            } catch (RuntimeException error) {
                finish("无法搜索电池，请检查蓝牙和附近设备权限");
            }
        }

        private final ScanCallback callback = new ScanCallback() {
            @Override public void onScanResult(int type, ScanResult result) { main.post(() -> observe(result)); }
            @Override public void onScanFailed(int error) {
                main.post(() -> {
                    if (scanning) finish(devices.isEmpty() ? "搜索失败，请检查系统蓝牙" : "选择自己的" + source.label);
                });
            }
        };

        private void observe(ScanResult result) {
            if (!scanning || dialog == null || !dialog.isShowing() || activity.isFinishing()) return;
            String address = result.getDevice().getAddress();
            ScanRecord record = result.getScanRecord();
            if (!BluetoothAdapter.checkBluetoothAddress(address) || record == null) return;
            String name = record.getDeviceName();
            Candidate item;
            if (source == AuxBatteryLink.Source.XIAOHA) {
                AuxBatteryProtocol.XiaohaReading reading = AuxBatteryProtocol.XiaohaReading.parse(name);
                if (reading == null) return;
                String label = displayName(reading.identifier);
                item = new Candidate(address, label + " · " + reading.percent + "%", label, reading.identifier);
            } else {
                String label = displayName(name);
                List<ParcelUuid> services = record.getServiceUuids();
                if (!label.toUpperCase(Locale.ROOT).startsWith("ANT")
                        && (services == null || !services.contains(ANT_UUID))) return;
                if (label.isEmpty()) label = "未命名 FFE0 设备";
                item = new Candidate(address, label, label, "");
            }
            Candidate previous = devices.put(address, item);
            if (previous != null && previous.title.equals(item.title)) return;
            displayed = new ArrayList<>(devices.values());
            rows.setNotifyOnChange(false);
            rows.clear();
            for (Candidate device : displayed) rows.add(device.title + "\n" + device.address);
            rows.notifyDataSetChanged();
        }

        private void select(Candidate device) {
            SharedPreferences.Editor edit = prefs.edit()
                .putString(source.key + ".address", device.address)
                .putString(source.key + ".name", device.name)
                .putBoolean(source.key + ".enabled", true);
            if (source == AuxBatteryLink.Source.XIAOHA) {
                edit.putString(AuxBatteryLink.XIAOHA_IDENTIFIER, device.identifier);
            }
            edit.apply();
            dialog.dismiss();
            if (changed != null) changed.run();
        }

        private void finish(String title) {
            stop();
            if (dialog != null && dialog.isShowing()) dialog.setTitle(title);
        }

        private void stop() {
            if (!scanning) return;
            scanning = false;
            try { scanner.stopScan(callback); } catch (RuntimeException ignored) {}
        }
    }

    private static String displayName(String name) {
        return name == null ? "" : name.replaceAll("[\\p{Cntrl}\\p{Cf}]", "").trim();
    }
}
