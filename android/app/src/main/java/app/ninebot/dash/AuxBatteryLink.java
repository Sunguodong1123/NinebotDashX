package app.ninebot.dash;

import android.Manifest;
import android.app.Activity;
import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothDevice;
import android.bluetooth.BluetoothGatt;
import android.bluetooth.BluetoothGattCallback;
import android.bluetooth.BluetoothGattCharacteristic;
import android.bluetooth.BluetoothGattDescriptor;
import android.bluetooth.BluetoothGattService;
import android.bluetooth.BluetoothManager;
import android.bluetooth.BluetoothProfile;
import android.bluetooth.BluetoothStatusCodes;
import android.bluetooth.le.BluetoothLeScanner;
import android.bluetooth.le.ScanCallback;
import android.bluetooth.le.ScanFilter;
import android.bluetooth.le.ScanRecord;
import android.bluetooth.le.ScanResult;
import android.bluetooth.le.ScanSettings;
import android.content.Context;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;

import java.util.Collections;
import java.util.Locale;
import java.util.UUID;

/** Auxiliary BLE sessions are independent of the vehicle GATT session and scoped to an active ride service. */
final class AuxBatteryLink implements AutoCloseable {
    static final UUID ANT_SERVICE = UUID.fromString("0000ffe0-0000-1000-8000-00805f9b34fb");
    static final String XIAOHA_IDENTIFIER = "aux.xiaoha.identifier";
    private static final UUID ANT_CHANNEL = UUID.fromString("0000ffe1-0000-1000-8000-00805f9b34fb");
    private static final UUID CCCD = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb");
    private static final long ANT_TIMEOUT = 12_000;
    private static final long XIAOHA_RETRY = 7_000;

    enum Source {
        ANT("蚂蚁 ANT BMS", "aux.ant"), XIAOHA("小哈锂电", "aux.xiaoha");

        final String label;
        final String key;

        Source(String label, String key) {
            this.label = label;
            this.key = key;
        }

        String address(SharedPreferences prefs) {
            String address = prefs.getString(key + ".address", "").toUpperCase(Locale.ROOT);
            return BluetoothAdapter.checkBluetoothAddress(address) ? address : "";
        }

        String enabledAddress(SharedPreferences prefs) {
            return prefs.getBoolean(key + ".enabled", true) ? address(prefs) : "";
        }

        String name(SharedPreferences prefs) { return prefs.getString(key + ".name", label); }
    }

    private final Context context;
    private final Ride ride;
    private final SharedPreferences prefs;
    private final BluetoothAdapter adapter;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final AuxBatteryProtocol.AntParser parser = new AuxBatteryProtocol.AntParser();
    private boolean running;

    private String antAddress = "";
    private BluetoothGatt antGatt;
    private BluetoothGattCharacteristic writer, reader;
    private BluetoothGattDescriptor subscription;
    private boolean subscribed, writePending;
    private long antWaitSince;
    private long antRetryAt;
    private long antBackoff = 2_000;

    private String xiaohaAddress = "";
    private String xiaohaIdentifier = "";
    private BluetoothLeScanner scanner;
    private ScanCallback xiaohaScan;
    private long xiaohaWaitSince;
    private long xiaohaRetryAt;

    AuxBatteryLink(Context owner, Ride ride) {
        context = owner.getApplicationContext();
        this.ride = ride;
        prefs = settings(context);
        BluetoothManager manager = context.getSystemService(BluetoothManager.class);
        adapter = manager == null ? null : manager.getAdapter();
    }

    static SharedPreferences settings(Context context) {
        return context.getSharedPreferences("dash", Context.MODE_PRIVATE);
    }

    static boolean configured(Context context) {
        SharedPreferences prefs = settings(context);
        return !Source.ANT.enabledAddress(prefs).isEmpty()
            || (!Source.XIAOHA.enabledAddress(prefs).isEmpty()
                && !prefs.getString(XIAOHA_IDENTIFIER, "").isEmpty());
    }

    static void showSettings(Activity activity, Runnable preferencesChanged) {
        AuxBatteryPicker.show(activity, preferencesChanged);
    }

    void start() {
        if (running) return;
        running = true;
        refresh();
    }

    /** Called on the service's main thread after a saved selection changes. */
    void refresh() {
        if (!running) return;
        String ant = Source.ANT.enabledAddress(prefs);
        if (!ant.equals(antAddress)) {
            closeAnt();
            antAddress = ant;
            antRetryAt = 0;
            antBackoff = 2_000;
        }

        String identifier = prefs.getString(XIAOHA_IDENTIFIER, "");
        String xiaoha = identifier.isEmpty() ? "" : Source.XIAOHA.enabledAddress(prefs);
        if (!xiaoha.equals(xiaohaAddress) || !identifier.equals(xiaohaIdentifier)) {
            stopXiaoha();
            xiaohaAddress = xiaoha;
            xiaohaIdentifier = identifier;
            xiaohaRetryAt = 0;
        }

        main.removeCallbacks(tick);
        if (!antAddress.isEmpty() || !xiaohaAddress.isEmpty()) main.post(tick);
    }

    private final Runnable tick = new Runnable() {
        @Override public void run() {
            if (!running) return;
            long now = SystemClock.elapsedRealtime();
            try {
                if (adapter == null || !canConnect(context) || !adapter.isEnabled()) {
                    closeAnt();
                    stopXiaoha();
                } else {
                    if (!antAddress.isEmpty()) tickAnt(now);
                    if (!xiaohaAddress.isEmpty()) tickXiaoha(now);
                }
            } catch (SecurityException revoked) {
                closeAnt();
                stopXiaoha();
            }
            main.postDelayed(this, 1_000);
        }
    };

    static boolean canScan(Context context) {
        return granted(context, Build.VERSION.SDK_INT >= 31
            ? Manifest.permission.BLUETOOTH_SCAN : Manifest.permission.ACCESS_FINE_LOCATION);
    }

    static boolean canConnect(Context context) {
        return Build.VERSION.SDK_INT < 31 || granted(context, Manifest.permission.BLUETOOTH_CONNECT);
    }

    private static boolean granted(Context context, String permission) {
        return context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED;
    }

    private void tickAnt(long now) {
        if (antGatt == null) {
            if (now < antRetryAt) return;
            try {
                BluetoothDevice device = adapter.getRemoteDevice(antAddress);
                antWaitSince = now;
                antGatt = device.connectGatt(context, false, antCallbacks,
                    BluetoothDevice.TRANSPORT_LE, BluetoothDevice.PHY_LE_1M_MASK, main);
            } catch (RuntimeException e) {
                reconnectAnt();
                return;
            }
            if (antGatt == null) reconnectAnt();
        } else if (now - antWaitSince >= ANT_TIMEOUT) {
            reconnectAnt();
        } else if (subscribed && !writePending) {
            pollAnt();
        }
    }

    private final BluetoothGattCallback antCallbacks = new BluetoothGattCallback() {
        @Override public void onConnectionStateChange(BluetoothGatt gatt, int status, int state) {
            if (!running || gatt != antGatt) return;
            if (status != BluetoothGatt.GATT_SUCCESS || state == BluetoothProfile.STATE_DISCONNECTED) {
                reconnectAnt();
            } else if (state == BluetoothProfile.STATE_CONNECTED) {
                try {
                    if (!gatt.discoverServices()) reconnectAnt();
                } catch (RuntimeException e) {
                    reconnectAnt();
                }
            }
        }

        @Override public void onServicesDiscovered(BluetoothGatt gatt, int status) {
            if (!running || gatt != antGatt) return;
            if (status != BluetoothGatt.GATT_SUCCESS) {
                reconnectAnt();
                return;
            }
            try {
                subscribeAnt(gatt);
            } catch (RuntimeException e) {
                reconnectAnt();
            }
        }

        @Override public void onDescriptorWrite(BluetoothGatt gatt, BluetoothGattDescriptor descriptor, int status) {
            if (!running || gatt != antGatt || descriptor != subscription) return;
            subscription = null;
            if (status != BluetoothGatt.GATT_SUCCESS) {
                reconnectAnt();
                return;
            }
            subscribed = true;
            pollAnt();
        }

        @Override public void onCharacteristicWrite(BluetoothGatt gatt, BluetoothGattCharacteristic characteristic, int status) {
            if (!running || gatt != antGatt || characteristic != writer) return;
            writePending = false;
            if (status != BluetoothGatt.GATT_SUCCESS) reconnectAnt();
        }

        @Override public void onCharacteristicChanged(BluetoothGatt gatt, BluetoothGattCharacteristic characteristic) {
            receiveAnt(gatt, characteristic, characteristic.getValue());
        }

        @Override public void onCharacteristicChanged(BluetoothGatt gatt, BluetoothGattCharacteristic characteristic, byte[] value) {
            receiveAnt(gatt, characteristic, value);
        }
    };

    private void subscribeAnt(BluetoothGatt gatt) {
        BluetoothGattService service = gatt.getService(ANT_SERVICE);
        if (service == null) {
            reconnectAnt();
            return;
        }
        int writable = BluetoothGattCharacteristic.PROPERTY_WRITE | BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE;
        int notifies = BluetoothGattCharacteristic.PROPERTY_NOTIFY | BluetoothGattCharacteristic.PROPERTY_INDICATE;
        for (BluetoothGattCharacteristic characteristic : service.getCharacteristics()) {
            if (!ANT_CHANNEL.equals(characteristic.getUuid())) continue;
            if (writer == null && (characteristic.getProperties() & writable) != 0) writer = characteristic;
            if (reader == null && (characteristic.getProperties() & notifies) != 0) reader = characteristic;
        }
        if (writer == null || reader == null) {
            reconnectAnt();
            return;
        }
        subscription = reader.getDescriptor(CCCD);
        if (subscription == null || !gatt.setCharacteristicNotification(reader, true)) {
            reconnectAnt();
            return;
        }

        byte[] enable = (reader.getProperties() & BluetoothGattCharacteristic.PROPERTY_NOTIFY) != 0
            ? BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE : BluetoothGattDescriptor.ENABLE_INDICATION_VALUE;
        boolean queued;
        if (Build.VERSION.SDK_INT >= 33) {
            queued = gatt.writeDescriptor(subscription, enable) == BluetoothStatusCodes.SUCCESS;
        } else {
            subscription.setValue(enable);
            queued = gatt.writeDescriptor(subscription);
        }
        if (!queued) reconnectAnt();
    }

    private void pollAnt() {
        BluetoothGatt gatt = antGatt;
        if (gatt == null || writer == null || !subscribed) return;
        try {
            int type = (writer.getProperties() & BluetoothGattCharacteristic.PROPERTY_WRITE) != 0
                ? BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT : BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE;
            byte[] query = AuxBatteryProtocol.antRealtimeRequest();
            boolean queued;
            writePending = type == BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT;
            if (Build.VERSION.SDK_INT >= 33) {
                queued = gatt.writeCharacteristic(writer, query, type) == BluetoothStatusCodes.SUCCESS;
            } else {
                writer.setWriteType(type);
                writer.setValue(query);
                queued = gatt.writeCharacteristic(writer);
            }
            if (!queued) writePending = false; // Retry a busy adapter at the next poll.
        } catch (RuntimeException e) {
            reconnectAnt();
        }
    }

    private void receiveAnt(BluetoothGatt gatt, BluetoothGattCharacteristic characteristic, byte[] value) {
        if (!running || gatt != antGatt || characteristic != reader || !subscribed) return;
        AuxBatteryProtocol.AntReading reading = parser.append(value);
        if (reading == null) return;
        antWaitSince = SystemClock.elapsedRealtime();
        antBackoff = 2_000;
        ride.recordAntBattery(reading, antWaitSince);
    }

    private void reconnectAnt() {
        closeAnt();
        antRetryAt = SystemClock.elapsedRealtime() + antBackoff;
        antBackoff = Math.min(30_000, antBackoff * 2);
    }

    private void closeAnt() {
        BluetoothGatt previous = antGatt;
        antGatt = null;
        writer = reader = null;
        subscription = null;
        subscribed = writePending = false;
        parser.clear();
        ride.clearAntBattery();
        if (previous != null) {
            try { previous.disconnect(); } catch (RuntimeException ignored) {}
            try { previous.close(); } catch (RuntimeException ignored) {}
        }
    }

    private void tickXiaoha(long now) {
        if (!canScan(context)) {
            stopXiaoha();
            return;
        }
        if (xiaohaScan != null) {
            if (now - xiaohaWaitSince < 45_000) return;
            stopXiaoha(); // A filtered scan can silently stop on some phones.
        }
        if (now < xiaohaRetryAt) return;
        xiaohaRetryAt = now + XIAOHA_RETRY;
        BluetoothLeScanner candidate = adapter.getBluetoothLeScanner();
        if (candidate == null) return;
        ScanCallback callback = new ScanCallback() {
            @Override public void onScanResult(int type, ScanResult result) {
                main.post(() -> receiveXiaoha(this, result));
            }
            @Override public void onScanFailed(int error) {
                main.post(() -> {
                    if (xiaohaScan != this) return;
                    stopXiaoha();
                    xiaohaRetryAt = SystemClock.elapsedRealtime() + XIAOHA_RETRY;
                });
            }
        };
        scanner = candidate;
        xiaohaScan = callback;
        xiaohaWaitSince = now;
        try {
            ScanFilter filter = new ScanFilter.Builder().setDeviceAddress(xiaohaAddress).build();
            ScanSettings mode = new ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_POWER).build();
            candidate.startScan(Collections.singletonList(filter), mode, callback);
        } catch (RuntimeException e) {
            stopXiaoha();
        }
    }

    private void receiveXiaoha(ScanCallback callback, ScanResult result) {
        if (!running || xiaohaScan != callback || !canScan(context) || !canConnect(context)
                || !xiaohaAddress.equals(result.getDevice().getAddress())) return;
        ScanRecord record = result.getScanRecord();
        AuxBatteryProtocol.XiaohaReading reading = AuxBatteryProtocol.XiaohaReading.parse(
            record == null ? null : record.getDeviceName());
        if (reading == null || !xiaohaIdentifier.equals(reading.identifier)) return;
        long receivedAt = result.getTimestampNanos() / 1_000_000;
        long now = SystemClock.elapsedRealtime();
        if (receivedAt <= 0 || receivedAt > now || now - receivedAt >= 30_000) return;
        xiaohaWaitSince = now;
        ride.recordXiaohaBattery(reading.percent, receivedAt);
    }

    private void stopXiaoha() {
        ScanCallback callback = xiaohaScan;
        BluetoothLeScanner previous = scanner;
        xiaohaScan = null;
        scanner = null;
        ride.clearXiaohaBattery();
        if (callback != null && previous != null) {
            try { previous.stopScan(callback); } catch (RuntimeException ignored) {}
        }
    }

    @Override public void close() {
        running = false;
        main.removeCallbacksAndMessages(null);
        closeAnt();
        stopXiaoha();
        antAddress = xiaohaAddress = xiaohaIdentifier = "";
    }
}
