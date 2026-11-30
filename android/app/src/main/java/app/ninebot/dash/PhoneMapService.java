package app.ninebot.dash;

import android.app.*;
import android.content.*;
import android.content.pm.ServiceInfo;
import android.content.res.Configuration;
import android.graphics.*;
import android.hardware.display.DisplayManager;
import android.hardware.display.VirtualDisplay;
import android.media.Image;
import android.media.ImageReader;
import android.media.projection.MediaProjection;
import android.media.projection.MediaProjectionManager;
import android.os.*;
import android.util.DisplayMetrics;
import android.view.WindowManager;
import java.nio.ByteBuffer;

/** One user-approved display share. The ride's existing video encoder consumes these frames. */
public final class PhoneMapService extends Service {
    private static final int NOTIFICATION = 39;
    private static volatile PhoneMapService current;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Paint filter = new Paint(Paint.FILTER_BITMAP_FLAG);
    private final Rect destination = new Rect();
    private MediaProjection projection;
    private VirtualDisplay display;
    private ImageReader reader;
    private Bitmap latest;
    private ByteBuffer packed;
    private volatile boolean sendFrames;
    private int density;
    private final MediaProjection.Callback callbacks = new MediaProjection.Callback() {
        @Override public void onStop() { finishShare(); }
        @Override public void onCapturedContentResize(int width, int height) {
            if (display != null) resize(width, height);
        }
    };
    private final BroadcastReceiver lock = new BroadcastReceiver() {
        public void onReceive(Context context, Intent intent) { finishShare(); }
    };

    @Override public void onCreate() {
        super.onCreate();
        getSystemService(NotificationManager.class).createNotificationChannel(
            new NotificationChannel("car-map", "汽车地图共享", NotificationManager.IMPORTANCE_LOW));
        registerReceiver(lock, new IntentFilter(Intent.ACTION_SCREEN_OFF));
    }

    static boolean sharing() { return current != null; }

    static boolean transmitting() {
        PhoneMapService session = current;
        return session != null && session.sendFrames;
    }

    static void allowMapFrames() {
        PhoneMapService session = current;
        if (session != null) synchronized (session) {
            if (session.reader == null) return;
            try (Image previous = session.reader.acquireLatestImage()) { /* Discard the DashX screen. */ }
            session.sendFrames = true;
        }
    }

    static void end(Context context) {
        PhoneMapService session = current;
        if (session != null) session.finishShare();
        else context.stopService(new Intent(context, PhoneMapService.class));
    }

    @Override public int onStartCommand(Intent intent, int flags, int id) {
        if (intent == null || "stop".equals(intent.getAction())) { finishShare(); return START_NOT_STICKY; }
        ResultReceiver reply = intent.getParcelableExtra("reply");
        try {
            PendingIntent stop = PendingIntent.getService(this, 39, new Intent(this, PhoneMapService.class).setAction("stop"), PendingIntent.FLAG_IMMUTABLE);
            Notification notice = new Notification.Builder(this, "car-map").setSmallIcon(android.R.drawable.ic_menu_mapmode)
                .setContentTitle("正在向九号仪表共享手机地图").setOngoing(true)
                .addAction(new Notification.Action.Builder(null, "结束共享", stop).build()).build();
            if (Build.VERSION.SDK_INT >= 29) startForeground(NOTIFICATION, notice, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION);
            else startForeground(NOTIFICATION, notice);
            if (!RideNavigation.get(this).enabled()) throw new IllegalStateException("导航已关闭");
            if (projection != null || !RideService.active) throw new IllegalStateException("请先连接车辆");
            Intent grant = intent.getParcelableExtra("grant");
            if (grant == null) throw new IllegalStateException("需要系统屏幕共享确认");
            projection = getSystemService(MediaProjectionManager.class).getMediaProjection(Activity.RESULT_OK, grant);
            if (projection == null) throw new IllegalStateException("系统未允许共享");
            projection.registerCallback(callbacks, main);
            DisplayMetrics metrics = displayMetrics();
            density = metrics.densityDpi;
            resize(metrics.widthPixels, metrics.heightPixels);
            if (display == null) throw new IllegalStateException("无法建立共享画面");
            current = this;
            if (reply != null) reply.send(Activity.RESULT_OK, null);
        } catch (RuntimeException e) {
            Bundle details = new Bundle();
            details.putString("error", e.getLocalizedMessage());
            if (reply != null) reply.send(Activity.RESULT_CANCELED, details);
            finishShare();
        }
        return START_NOT_STICKY;
    }

    private DisplayMetrics displayMetrics() {
        DisplayMetrics metrics = new DisplayMetrics();
        getSystemService(WindowManager.class).getDefaultDisplay().getRealMetrics(metrics);
        return metrics;
    }

    @Override public void onConfigurationChanged(Configuration configuration) {
        super.onConfigurationChanged(configuration);
        if (Build.VERSION.SDK_INT < 34 && display != null) {
            DisplayMetrics metrics = displayMetrics();
            resize(metrics.widthPixels, metrics.heightPixels);
        }
    }

    private synchronized void resize(int width, int height) {
        if (projection == null || width <= 0 || height <= 0) return;
        float scale = Math.min(1f, 848f / Math.max(width, height));
        int w = Math.max(1, Math.round(width * scale)), h = Math.max(1, Math.round(height * scale));
        if (reader != null && w == reader.getWidth() && h == reader.getHeight()) return;
        ImageReader previous = reader;
        reader = ImageReader.newInstance(w, h, PixelFormat.RGBA_8888, 2);
        try {
            if (display == null) {
                display = projection.createVirtualDisplay("NinebotDashX car map", w, h, density,
                    DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, reader.getSurface(), null, main);
            } else {
                display.resize(w, h, density);
                display.setSurface(reader.getSurface());
            }
            latest = null;
            packed = null;
        } catch (RuntimeException error) {
            finishShare();
        } finally {
            if (previous != null) previous.close();
        }
    }

    static boolean drawIfSharing(Canvas canvas, Rect box) {
        PhoneMapService session = current;
        return session != null && session.draw(canvas, box);
    }

    private synchronized boolean draw(Canvas canvas, Rect box) {
        if (current != this || reader == null || !sendFrames) return false;
        try (Image image = reader.acquireLatestImage()) {
            if (image != null) updateBitmap(image);
        }
        if (latest == null) return false;
        float scale = Math.min((float) box.width() / latest.getWidth(), (float) box.height() / latest.getHeight());
        int width = Math.round(latest.getWidth() * scale), height = Math.round(latest.getHeight() * scale);
        int x = box.left + (box.width() - width) / 2, y = box.top + (box.height() - height) / 2;
        destination.set(x, y, x + width, y + height);
        canvas.drawBitmap(latest, null, destination, filter);
        return true;
    }

    private void updateBitmap(Image image) {
        int w = image.getWidth(), h = image.getHeight(), row = w * 4;
        Image.Plane plane = image.getPlanes()[0];
        if (plane.getPixelStride() != 4) return;
        ByteBuffer source = plane.getBuffer();
        if (latest == null) latest = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
        if (plane.getRowStride() == row) {
            latest.copyPixelsFromBuffer(source);
            return;
        }
        if (packed == null) packed = ByteBuffer.allocateDirect(row * h);
        int base = source.position(), limit = source.limit();
        packed.clear();
        for (int y = 0; y < h; y++) {
            int start = base + y * plane.getRowStride();
            source.limit(limit).position(start).limit(start + row);
            packed.put(source);
        }
        packed.flip();
        latest.copyPixelsFromBuffer(packed);
    }

    private void finishShare() {
        release();
        stopForeground(STOP_FOREGROUND_REMOVE);
        stopSelf();
    }

    private synchronized void release() {
        if (current == this) current = null;
        if (display != null) { display.release(); display = null; }
        if (reader != null) { reader.close(); reader = null; }
        if (projection != null) {
            projection.unregisterCallback(callbacks);
            projection.stop();
            projection = null;
        }
        packed = null;
        latest = null;
        sendFrames = false;
    }

    @Override public void onDestroy() {
        unregisterReceiver(lock);
        release();
        super.onDestroy();
    }
    @Override public IBinder onBind(Intent i) { return null; }
}
