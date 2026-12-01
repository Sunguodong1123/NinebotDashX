package app.ninebot.dash;

import android.Manifest;
import android.content.Context;
import android.content.pm.PackageManager;
import android.net.IpPrefix;
import android.net.wifi.WpsInfo;
import android.net.wifi.p2p.WifiP2pConfig;
import android.net.wifi.p2p.WifiP2pDevice;
import android.net.wifi.p2p.WifiP2pDeviceList;
import android.net.wifi.p2p.WifiP2pGroup;
import android.net.wifi.p2p.WifiP2pInfo;
import android.net.wifi.p2p.WifiP2pManager;
import android.os.Build;
import android.os.Looper;
import android.os.SystemClock;

import java.io.IOException;
import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.InterfaceAddress;
import java.net.NetworkInterface;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Base64;
import java.util.Locale;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.Consumer;
import java.util.regex.Pattern;

/** Owns the Wi-Fi Direct channel used by the projection worker. */
final class P2pLink implements AutoCloseable {
    private static final Pattern MAC = Pattern.compile("(?:[0-9A-F]{2}:){5}[0-9A-F]{2}");
    private static final int SUCCESS = -1;
    private static final long DISCOVERY_INTERVAL_MS = 12_000;
    private static final long DISCOVERY_RETRY_MS = 3_000;
    private static final long DISCOVERY_WARMUP_MS = 350;
    private static final long JOIN_TIMEOUT_MS = 22_000;
    private static final long JOIN_RETRY_MS = 5_000;
    private static final long REMOVAL_TIMEOUT_MS = 6_000;

    static final class Route {
        final InetAddress peer;
        final InetAddress local;

        Route(InetAddress peer, InetAddress local) {
            this.peer = peer;
            this.local = local;
        }
    }

    static final class Connection {
        final boolean selectedGroup;
        final Route route;

        Connection(boolean selectedGroup, Route route) {
            this.selectedGroup = selectedGroup;
            this.route = route;
        }
    }

    static final class GroupConflict extends IOException {
        private final String ownerName;
        private final String ownerAddress;
        private final String approvalKey;

        private GroupConflict(String selectedPeer, WifiP2pGroup group) {
            super("当前 Wi-Fi Direct 组不是所选仪表");
            WifiP2pDevice owner = group.getOwner();
            String deviceName = owner == null ? "" : trimmed(owner.deviceName);
            String networkName = group.getNetworkName();
            String iface = group.getInterface();
            ownerName = displayName(deviceName.isEmpty() ? trimmed(networkName) : deviceName);
            ownerAddress = owner == null ? "" : normalizedMac(owner.deviceAddress);
            // Android only exposes a group-wide remove operation. Tie consent to the observed group.
            approvalKey = trimmed(networkName).isEmpty() || trimmed(iface).isEmpty() ? null : groupKey(
                selectedPeer, ownerAddress, networkName, iface, String.valueOf(group.getNetworkId()),
                Boolean.toString(group.isGroupOwner()));
        }

        String ownerName() { return ownerName; }
        String ownerAddress() { return ownerAddress; }
        String approvalKey() { return approvalKey; }

        private boolean matches(String key) {
            return approvalKey != null && approvalKey.equals(key);
        }
    }

    private final Context context;
    private final WifiP2pManager manager;
    private WifiP2pManager.Channel channel;
    private AtomicBoolean channelDisconnected;
    private String selected;
    private boolean discovering;
    private long nextDiscoveryAt;
    private long peersReadyAt;
    private long joinDeadline;
    private long retryJoinAt;
    private String joinError;
    private String removingGroup;
    private long removalDeadline;

    P2pLink(Context context) {
        this.context = context;
        manager = context.getSystemService(WifiP2pManager.class);
    }

    Route route(String selectedPeer) throws IOException, InterruptedException {
        return route(selectedPeer, null);
    }

    /** approvedGroupKey authorizes only the reported conflict for this call. */
    Route route(String selectedPeer, String approvedGroupKey) throws IOException, InterruptedException {
        selectedPeer = prepare(selectedPeer);
        if (!selectedPeer.equals(selected)) {
            resetJoinAttempt();
            selected = selectedPeer;
            removingGroup = null;
        }

        WifiP2pGroup group = currentGroup();
        long now = SystemClock.elapsedRealtime();
        if (group != null && !belongsTo(group, selectedPeer)) {
            clearJoinState();
            GroupConflict conflict = new GroupConflict(selectedPeer, group);
            if (conflict.matches(removingGroup) && now < removalDeadline) {
                throw new IOException("正在断开原来的 Wi-Fi Direct 组");
            }
            removingGroup = null;
            if (!conflict.matches(approvedGroupKey)) throw conflict;

            removingGroup = conflict.approvalKey();
            removalDeadline = now + REMOVAL_TIMEOUT_MS;
            int result = action(listener -> manager.removeGroup(channel, listener));
            if (result != SUCCESS) {
                removingGroup = null;
                throw new IOException("未能断开原来的 Wi-Fi Direct 组（" + reason(result) + "）");
            }
            throw new IOException("正在断开原来的 Wi-Fi Direct 组");
        }

        removingGroup = null;
        if (group != null) {
            clearJoinState();
            Route route = addressRoute(group);
            if (route != null) return route;
            throw new IOException("已加入仪表 Wi-Fi Direct，等待分配 IP");
        }
        requestSelectedPeerJoin(selectedPeer, now);
        throw new IOException("正在加入所选仪表 Wi-Fi Direct");
    }

    /** Passive observations never start discovery, join or remove a group. */
    Connection inspectConnection(String selectedPeer) throws IOException, InterruptedException {
        selectedPeer = prepare(selectedPeer);
        WifiP2pGroup group = currentGroup();
        if (group == null) return new Connection(false, null);
        if (!belongsTo(group, selectedPeer)) throw new GroupConflict(selectedPeer, group);
        return new Connection(true, addressRoute(group));
    }

    Route connectedRoute(String selectedPeer) throws IOException, InterruptedException {
        return inspectConnection(selectedPeer).route;
    }

    private String prepare(String selectedPeer) throws IOException {
        String address = normalizedMac(selectedPeer);
        if (!MAC.matcher(address).matches() || address.equals("02:00:00:00:00:00")
                || address.equals("00:00:00:00:00:00") || address.equals("FF:FF:FF:FF:FF:FF")) {
            throw new IOException("请重新选择 Wi-Fi Direct 仪表");
        }
        String permission = Build.VERSION.SDK_INT >= 33
            ? Manifest.permission.NEARBY_WIFI_DEVICES : Manifest.permission.ACCESS_FINE_LOCATION;
        if (context.checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED) {
            throw new IOException("请授权附近设备或精确位置，再连接 Wi-Fi Direct 仪表");
        }
        ensureChannel();
        return address;
    }

    private WifiP2pGroup currentGroup() throws IOException, InterruptedException {
        return read(callback -> manager.requestGroupInfo(channel, callback::accept));
    }

    private static boolean belongsTo(WifiP2pGroup group, String address) {
        WifiP2pDevice owner = group.getOwner();
        return !group.isGroupOwner() && owner != null && address.equals(normalizedMac(owner.deviceAddress));
    }

    private Route addressRoute(WifiP2pGroup group) throws IOException, InterruptedException {
        WifiP2pInfo info = read(callback -> manager.requestConnectionInfo(channel, callback::accept));
        if (info == null || !info.groupFormed || info.isGroupOwner
                || !(info.groupOwnerAddress instanceof Inet4Address)) return null;

        String interfaceName = trimmed(group.getInterface());
        NetworkInterface iface = interfaceName.isEmpty() ? null : NetworkInterface.getByName(interfaceName);
        if (iface == null) return null;
        for (InterfaceAddress address : iface.getInterfaceAddresses()) {
            InetAddress local = address.getAddress();
            int prefix = address.getNetworkPrefixLength();
            if (local instanceof Inet4Address && !local.equals(info.groupOwnerAddress)
                    && prefix > 0 && new IpPrefix(local, prefix).contains(info.groupOwnerAddress)) {
                return new Route(info.groupOwnerAddress, local);
            }
        }
        return null;
    }

    private void requestSelectedPeerJoin(String peer, long now) throws IOException, InterruptedException {
        if (joinDeadline != 0) {
            if (now < joinDeadline) throw new IOException("正在加入所选仪表 Wi-Fi Direct");
            resetJoinAttempt();
            deferJoin(now, "加入所选仪表超时，稍后重试");
        }
        if (now < retryJoinAt) throw new IOException(joinError);

        if (now >= nextDiscoveryAt) {
            nextDiscoveryAt = now + DISCOVERY_RETRY_MS;
            discovering = false;
            int result = action(listener -> manager.discoverPeers(channel, listener));
            if (result != SUCCESS) {
                throw new IOException("暂时无法搜索仪表（" + reason(result) + "），稍后重试");
            }
            discovering = true;
            nextDiscoveryAt = now + DISCOVERY_INTERVAL_MS;
            peersReadyAt = SystemClock.elapsedRealtime() + DISCOVERY_WARMUP_MS;
        }
        if (!discovering || now < peersReadyAt) throw new IOException("正在搜索已选 Wi-Fi Direct 仪表");

        WifiP2pDeviceList list = read(callback -> manager.requestPeers(channel, callback::accept));
        boolean seen = list != null && list.getDeviceList().stream().anyMatch(device ->
            peer.equals(normalizedMac(device.deviceAddress)) && device.status != WifiP2pDevice.UNAVAILABLE);
        if (!seen) {
            throw new IOException("正在搜索已选 Wi-Fi Direct 仪表，请确认仪表投屏已开启");
        }

        WifiP2pConfig config = new WifiP2pConfig();
        config.deviceAddress = peer;
        config.wps.setup = WpsInfo.PBC;
        config.groupOwnerIntent = 0;
        joinDeadline = SystemClock.elapsedRealtime() + JOIN_TIMEOUT_MS;
        discovering = false; // Android pauses peer discovery while handling the connect request.
        int result = action(listener -> manager.connect(channel, config, listener));
        if (result != SUCCESS) {
            joinDeadline = 0;
            nextDiscoveryAt = 0;
            deferJoin(SystemClock.elapsedRealtime(), "加入所选仪表失败（" + reason(result) + "），稍后重试");
            throw new IOException(joinError);
        }
    }

    private void deferJoin(long now, String error) {
        retryJoinAt = now + JOIN_RETRY_MS;
        joinError = error;
    }

    /** Invoked on the projection worker to bypass its own discovery/join backoff. */
    void resetJoinAttempt() {
        if (channel != null) {
            try {
                if (joinDeadline != 0) manager.cancelConnect(channel, null);
                else if (discovering) manager.stopPeerDiscovery(channel, null);
            } catch (RuntimeException ignored) {
                // A lost channel or revoked permission will be reported on the next request.
            }
        }
        clearJoinState();
    }

    private void clearJoinState() {
        discovering = false;
        nextDiscoveryAt = 0;
        peersReadyAt = 0;
        joinDeadline = 0;
        retryJoinAt = 0;
        joinError = null;
    }

    private void ensureChannel() throws IOException {
        if (manager == null) throw new IOException("此手机不支持 Wi-Fi Direct");
        if (channel != null && !channelDisconnected.get()) return;
        close();
        AtomicBoolean lost = new AtomicBoolean();
        try {
            channel = manager.initialize(context, Looper.getMainLooper(), () -> lost.set(true));
        } catch (RuntimeException failure) {
            throw new IOException("无法启动 Wi-Fi Direct", failure);
        }
        channelDisconnected = lost;
        if (channel == null) throw new IOException("无法启动 Wi-Fi Direct");
    }

    private static String reason(int code) {
        switch (code) {
            case WifiP2pManager.BUSY: return "系统忙";
            case WifiP2pManager.P2P_UNSUPPORTED: return "设备不支持";
            default: return "系统错误 " + code;
        }
    }

    private static int action(Consumer<WifiP2pManager.ActionListener> request)
            throws IOException, InterruptedException {
        return read(complete -> request.accept(new WifiP2pManager.ActionListener() {
            @Override public void onSuccess() { complete.accept(SUCCESS); }
            @Override public void onFailure(int reason) { complete.accept(reason); }
        }));
    }

    private static <T> T read(Consumer<Consumer<T>> request) throws IOException, InterruptedException {
        AtomicReference<T> value = new AtomicReference<>();
        CountDownLatch done = new CountDownLatch(1);
        try {
            request.accept(result -> {
                value.set(result);
                done.countDown();
            });
        } catch (RuntimeException failure) {
            throw new IOException("无法访问 Wi-Fi Direct，请检查网络和权限", failure);
        }
        if (!done.await(2, TimeUnit.SECONDS)) throw new IOException("等待 Wi-Fi Direct 状态超时");
        return value.get();
    }

    private static String trimmed(String value) { return value == null ? "" : value.trim(); }

    private static String normalizedMac(String value) { return trimmed(value).toUpperCase(Locale.ROOT); }

    private static String displayName(String value) {
        String clean = value.replaceAll("[\\p{Cntrl}\\p{Cf}]", "").trim();
        int length = Math.min(80, clean.codePointCount(0, clean.length()));
        return clean.substring(0, clean.offsetByCodePoints(0, length));
    }

    private static String groupKey(String... fields) {
        StringBuilder identity = new StringBuilder();
        for (String field : fields) {
            identity.append(field.length()).append(':').append(field);
        }
        try {
            byte[] bytes = identity.toString().getBytes(StandardCharsets.UTF_8);
            return Base64.getUrlEncoder().withoutPadding().encodeToString(
                MessageDigest.getInstance("SHA-256").digest(bytes));
        } catch (NoSuchAlgorithmException impossible) {
            throw new AssertionError(impossible);
        }
    }

    @Override public void close() {
        resetJoinAttempt();
        selected = null;
        removingGroup = null;
        if (channel != null) {
            if (Build.VERSION.SDK_INT >= 27) {
                try { channel.close(); } catch (RuntimeException ignored) {}
            }
            channel = null;
        }
        channelDisconnected = null;
    }
}
