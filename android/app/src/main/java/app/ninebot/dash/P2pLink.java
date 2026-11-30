package app.ninebot.dash;

import android.Manifest;
import android.content.Context;
import android.content.pm.PackageManager;
import android.net.IpPrefix;
import android.net.wifi.WpsInfo;
import android.net.wifi.p2p.WifiP2pConfig;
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
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.Consumer;

/** Owns the Wi-Fi Direct channel used by the projection worker. */
final class P2pLink implements AutoCloseable {
    static final class Route {
        final InetAddress peer;
        final InetAddress local;

        Route(InetAddress peer, InetAddress local) {
            this.peer = peer;
            this.local = local;
        }
    }

    private static final class JoinAttempt {
        final String peer;
        final long startedAt;
        volatile String error;

        JoinAttempt(String peer, long startedAt) {
            this.peer = peer;
            this.startedAt = startedAt;
        }
    }

    private final Context context;
    private final WifiP2pManager manager;
    private WifiP2pManager.Channel channel;
    private volatile boolean disconnected;
    private JoinAttempt join;
    private long lastDiscovery;

    P2pLink(Context context) {
        this.context = context;
        manager = context.getSystemService(WifiP2pManager.class);
    }

    Route route(String selectedPeer) throws IOException, InterruptedException {
        if (!selectedPeer.matches("(?i)([0-9a-f]{2}:){5}[0-9a-f]{2}")) {
            throw new IOException("请重新选择 Wi-Fi Direct 仪表");
        }
        String permission = Build.VERSION.SDK_INT >= 33
            ? Manifest.permission.NEARBY_WIFI_DEVICES : Manifest.permission.ACCESS_FINE_LOCATION;
        if (context.checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED) {
            throw new IOException("请授权附近设备或精确位置，再连接 Wi-Fi Direct 仪表");
        }
        ensureChannel();
        WifiP2pGroup group = read(callback -> manager.requestGroupInfo(channel, callback::accept));
        if (group != null) {
            if (group.isGroupOwner() || group.getOwner() == null
                || !selectedPeer.equalsIgnoreCase(group.getOwner().deviceAddress)) {
                throw new IOException("当前 Wi-Fi Direct 组不是所选仪表，请先断开该组");
            }
            join = null;
            WifiP2pInfo info = read(callback -> manager.requestConnectionInfo(channel, callback::accept));
            if (info != null && info.groupFormed && !info.isGroupOwner && info.groupOwnerAddress instanceof Inet4Address) {
                String interfaceName = group.getInterface();
                NetworkInterface iface = interfaceName == null ? null : NetworkInterface.getByName(interfaceName);
                if (iface != null) {
                    for (InterfaceAddress address : iface.getInterfaceAddresses()) {
                        InetAddress local = address.getAddress();
                        int prefix = address.getNetworkPrefixLength();
                        if (local instanceof Inet4Address && !local.equals(info.groupOwnerAddress)
                            && prefix > 0 && new IpPrefix(local, prefix).contains(info.groupOwnerAddress)) {
                            return new Route(info.groupOwnerAddress, local);
                        }
                    }
                }
            }
            throw new IOException("已加入仪表 Wi-Fi Direct，等待分配 IP");
        }
        long now = SystemClock.elapsedRealtime();
        JoinAttempt previous = join;
        boolean samePeer = previous != null && selectedPeer.equalsIgnoreCase(previous.peer);
        String error = samePeer ? previous.error : null;
        if (error != null && now - lastDiscovery >= 12_000) {
            manager.discoverPeers(channel, null);
            lastDiscovery = now;
        }
        long retryDelay = error == null ? 30_000 : 8_000;
        if (!samePeer || (now - previous.startedAt >= retryDelay && now - lastDiscovery >= 2_000)) {
            JoinAttempt attempt = new JoinAttempt(selectedPeer, now);
            WifiP2pConfig config = new WifiP2pConfig();
            config.deviceAddress = selectedPeer;
            config.wps.setup = WpsInfo.PBC;
            config.groupOwnerIntent = 0;
            manager.connect(channel, config, new WifiP2pManager.ActionListener() {
                @Override
                public void onSuccess() {}
                @Override
                public void onFailure(int reason) {
                    attempt.error = "加入仪表 Wi-Fi Direct 失败（" + reason + "），正在重试";
                }
            });
            join = attempt;
            error = attempt.error;
        }
        throw new IOException(error == null ? "正在加入所选仪表 Wi-Fi Direct" : error);
    }

    private void ensureChannel() throws IOException {
        if (manager == null) throw new IOException("此手机不支持 Wi-Fi Direct");
        if (channel != null && !disconnected) return;
        close();
        disconnected = false;
        channel = manager.initialize(context, Looper.getMainLooper(), () -> disconnected = true);
        if (channel == null) throw new IOException("无法启动 Wi-Fi Direct");
    }

    private static <T> T read(Consumer<Consumer<T>> request) throws IOException, InterruptedException {
        AtomicReference<T> value = new AtomicReference<>();
        CountDownLatch done = new CountDownLatch(1);
        request.accept(result -> {
            value.set(result);
            done.countDown();
        });
        if (!done.await(2, TimeUnit.SECONDS)) throw new IOException("等待 Wi-Fi Direct 状态超时");
        return value.get();
    }

    @Override public void close() {
        join = null;
        lastDiscovery = 0;
        if (channel != null) {
            if (Build.VERSION.SDK_INT >= 27) channel.close();
            channel = null;
        }
    }
}
