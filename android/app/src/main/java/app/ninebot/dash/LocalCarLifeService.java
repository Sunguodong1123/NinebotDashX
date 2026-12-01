package app.ninebot.dash;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Rect;
import android.graphics.RectF;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.SystemClock;
import com.example.carwithin.vendor.carlife.CarLifeLink;
import com.example.carwithin.vendor.media.H264Decoder;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** The phone's car-link component feeds a local CarLife receiver. DashX reuses the resulting video as a map source. */
public final class LocalCarLifeService extends Service {
    private static final String EXTRA_SOURCE = "source";
    private static final String CHANNEL = "local-carlife";
    private static final String STOP = "app.ninebot.dash.STOP_LOCAL_CARLIFE";
    private static final int NOTIFICATION = 40;
    private static final int WIDTH = 848;
    private static final int HEIGHT = 480;
    private static final int FPS = 20;
    private static final int MAX_ACCESS_UNIT = 2 * 1024 * 1024;
    private static final String STOPPED = "本机 CarLife 已停止";

    enum Source {
        OPPO("OPPO Car+", false),
        XIAOMI("小米 CarWith（实验）", true),
        OTHER("其他 CarLife（实验）", true);

        final String label;
        final boolean modernHandshake;

        Source(String label, boolean modernHandshake) {
            this.label = label;
            this.modernHandshake = modernHandshake;
        }

        @Override public String toString() {
            return label;
        }
    }

    private static volatile LocalCarLifeService current;
    private static volatile String status = "本机 CarLife 尚未启动";

    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService connection = Executors.newSingleThreadExecutor(task ->
        new Thread(task, "dashx-carlife"));
    private volatile Session session;
    private Source source;

    static void begin(Context context, Source source) {
        context.startForegroundService(new Intent(context, LocalCarLifeService.class).putExtra(EXTRA_SOURCE, source.name()));
    }

    static void end(Context context) {
        context.stopService(new Intent(context, LocalCarLifeService.class));
    }

    static boolean running() {
        return current != null;
    }

    static Source activeSource() {
        LocalCarLifeService service = current;
        return service == null ? null : service.source;
    }

    static String status() {
        return status;
    }

    private static Session activeSession() {
        LocalCarLifeService service = current;
        return service == null ? null : service.session;
    }

    static boolean drawInstrumentFrame(Canvas canvas, Rect bounds) {
        Session active = activeSession();
        return active != null && active.draw(canvas, bounds.left, bounds.top, bounds.right, bounds.bottom, null);
    }

    static boolean drawPreview(Canvas canvas, RectF bounds, RectF displayed) {
        Session active = activeSession();
        return active != null && active.draw(canvas, bounds.left, bounds.top, bounds.right, bounds.bottom, displayed);
    }

    static boolean touch(int action, float x, float y) {
        Session active = activeSession();
        return active != null && active.touch(action, x, y);
    }

    @Override public IBinder onBind(Intent intent) {
        return null;
    }

    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent == null || STOP.equals(intent.getAction())) {
            finish(STOPPED);
            return START_NOT_STICKY;
        }
        if (session != null) return START_NOT_STICKY;

        try {
            showNotification();
            RideNavigation navigation = RideNavigation.get(this);
            if (!navigation.enabled() || !navigation.car()) {
                finish("请先打开汽车导航");
                return START_NOT_STICKY;
            }
            source = Source.valueOf(intent.getStringExtra(EXTRA_SOURCE));
            Session started = new Session(source.modernHandshake);
            session = started;
            status = "等待手机系统的 CarLife 连接";
            current = this;
            navigation.prefs.edit().putInt("theme", RideNavigation.THEME).apply();
            connection.execute(() -> started.link.connect(45_000));
            main.postDelayed(() -> {
                if (session == started && !started.hasFrame()) connection.execute(started.link::requestKeyframe);
            }, 50_000);
            main.postDelayed(() -> {
                if (session == started && !started.hasFrame()) finish("未收到 CarLife 画面，请检查手机系统的 CarLife 连接界面");
            }, 75_000);
        } catch (RuntimeException unavailable) {
            finish("本机 CarLife 未能启动，请重新打开连接面板");
        }
        return START_NOT_STICKY;
    }

    private void showNotification() {
        getSystemService(NotificationManager.class).createNotificationChannel(
            new NotificationChannel(CHANNEL, "本机 CarLife", NotificationManager.IMPORTANCE_LOW));
        PendingIntent open = PendingIntent.getActivity(this, NOTIFICATION,
            new Intent(this, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE);
        PendingIntent stop = PendingIntent.getService(this, NOTIFICATION,
            new Intent(this, LocalCarLifeService.class).setAction(STOP), PendingIntent.FLAG_IMMUTABLE);
        Notification notice = new Notification.Builder(this, CHANNEL)
            .setSmallIcon(android.R.drawable.ic_menu_mapmode)
            .setContentTitle("本机 CarLife 正在运行")
            .setContentIntent(open)
            .setOngoing(true)
            .addAction(new Notification.Action.Builder(null, "停止 CarLife", stop).build())
            .build();
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIFICATION, notice, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE);
        } else {
            startForeground(NOTIFICATION, notice);
        }
    }

    private void finish(String reason) {
        clearSession(reason);
        stopForeground(STOP_FOREGROUND_REMOVE);
        stopSelf();
    }

    private void clearSession(String reason) {
        Session ending = session;
        session = null;
        if (current == this) current = null;
        status = reason;
        main.removeCallbacksAndMessages(null);
        if (ending != null) {
            ending.stop();
            connection.execute(ending::release);
        }
    }

    @Override public void onDestroy() {
        if (session != null) clearSession(STOPPED);
        connection.shutdown();
        super.onDestroy();
    }

    private final class Session implements CarLifeLink.Callback, H264Decoder.Listener {
        final CarLifeLink link;
        private final H264Decoder decoder = new H264Decoder(this);
        private final Object decoderLock = new Object();
        private final Object frameLock = new Object();
        private final Canvas frameCanvas = new Canvas();
        private final Paint frameFilter = new Paint(Paint.FILTER_BITMAP_FLAG);
        private final RectF drawBounds = new RectF();
        private Bitmap latest;
        private volatile boolean stopped;
        private int videoWidth = WIDTH;
        private int videoHeight = HEIGHT;
        private long lastPts;
        private byte[] sps;
        private byte[] pps;
        private boolean startedDecoding;

        Session(boolean modernHandshake) {
            link = modernHandshake ? new CarLifeLink(this, 1280, 720, 30, true)
                : new CarLifeLink(this, WIDTH, HEIGHT, FPS, false);
        }

        @Override public void onState(String message) {
            main.post(() -> {
                if (session == this && !hasFrame()) status = message;
            });
        }

        @Override public void onVideoInit(int width, int height, int fps) {
            if (width < 16 || width > 3840 || height < 16 || height > 2160) {
                fail("此 CarLife 画面尺寸不受支持");
                return;
            }
            synchronized (decoderLock) {
                videoWidth = width;
                videoHeight = height;
            }
            onState("CarLife 已连接，正在等待画面");
        }

        @Override public void onVideoFrame(byte[] data, long timestamp) {
            if (data == null || data.length == 0 || data.length > MAX_ACCESS_UNIT) return;
            synchronized (decoderLock) {
                if (stopped) return;
                try {
                    byte[] bytes = Avc.annexB(data);
                    byte[] serial = Avc.parameterSet(bytes, 7);
                    byte[] picture = Avc.parameterSet(bytes, 8);
                    if (serial != null) sps = serial;
                    if (picture != null) pps = picture;
                    if (!startedDecoding) {
                        if (sps == null || pps == null || !Avc.hasNal(bytes, 5)) return;
                        if (serial == null || picture == null) {
                            bytes = Avc.join(Avc.join(sps, pps), bytes);
                        }
                        startedDecoding = true;
                    }
                    lastPts = Math.max(lastPts + 1, SystemClock.elapsedRealtimeNanos() / 1000);
                    decoder.feed(bytes, 0, bytes.length, lastPts, videoWidth, videoHeight);
                } catch (IllegalArgumentException invalidFrame) {
                    fail("CarLife 画面格式不受支持");
                }
            }
        }

        @Override public void onClosed(String reason) {
            fail(reason);
        }

        @Override public void onDecoderReady(int width, int height) { }

        @Override public void onFrameRendered(long totalFrames, int luminance) { }

        @Override public void onDecoderError(String message) {
            fail("无法解码此 CarLife 画面");
        }

        @Override public void onBitmap(Bitmap bitmap) {
            boolean first;
            synchronized (frameLock) {
                if (stopped) return;
                first = latest == null;
                if (first || latest.getWidth() != bitmap.getWidth() || latest.getHeight() != bitmap.getHeight()) {
                    frameCanvas.setBitmap(null);
                    if (latest != null) latest.recycle();
                    latest = Bitmap.createBitmap(bitmap.getWidth(), bitmap.getHeight(), Bitmap.Config.ARGB_8888);
                    frameCanvas.setBitmap(latest);
                }
                frameCanvas.drawBitmap(bitmap, 0, 0, null);
            }
            if (first) main.post(() -> {
                if (session == this) status = "CarLife 已连接，可在手机上触控";
            });
        }

        boolean hasFrame() {
            synchronized (frameLock) {
                return latest != null && !stopped;
            }
        }

        boolean draw(Canvas canvas, float left, float top, float right, float bottom, RectF displayed) {
            synchronized (frameLock) {
                if (latest == null || stopped) return false;
                float scale = Math.min((right - left) / latest.getWidth(), (bottom - top) / latest.getHeight());
                float width = latest.getWidth() * scale;
                float height = latest.getHeight() * scale;
                float x = (left + right - width) / 2;
                float y = (top + bottom - height) / 2;
                drawBounds.set(x, y, x + width, y + height);
                canvas.drawBitmap(latest, null, drawBounds, frameFilter);
                if (displayed != null) displayed.set(drawBounds);
                return true;
            }
        }

        boolean touch(int action, float x, float y) {
            if (!hasFrame()) return false;
            int width = link.getCanvasWidth();
            int height = link.getCanvasHeight();
            return width > 0 && height > 0
                && link.touch(action, Math.round(x * (width - 1)), Math.round(y * (height - 1)));
        }

        private void fail(String message) {
            main.post(() -> {
                if (session == this) finish(message);
            });
        }

        void stop() {
            stopped = true;
            link.stop();
        }

        void release() {
            synchronized (decoderLock) {
                decoder.release();
                sps = null;
                pps = null;
            }
            synchronized (frameLock) {
                frameCanvas.setBitmap(null);
                if (latest != null) latest.recycle();
                latest = null;
            }
        }
    }
}
