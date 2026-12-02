package app.ninebot.dash;

import android.content.ContentResolver;
import android.content.Context;
import android.content.res.AssetFileDescriptor;
import android.graphics.Bitmap;
import android.media.MediaMetadataRetriever;
import android.net.Uri;
import android.os.Build;
import android.os.SystemClock;

import java.io.IOException;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;

/** Shares a muted, asynchronous wallpaper frame between the phone preview and the projector. */
final class MotionWallpaper {
    static final MotionWallpaper ORDINARY = new MotionWallpaper(false);
    static final MotionWallpaper NOS = new MotionWallpaper(true);
    private static final long SAMPLE_INTERVAL_MS = 100;
    private static final long DECODER_IDLE_MS = 5000;
    private static final long MAX_SOURCE_PIXELS = 10_000_000;
    private static final long MAX_API_26_PIXELS = 2_200_000;
    private static final int MAX_FRAME_EDGE = 960;
    private final boolean releaseOnly;
    private final ScheduledExecutorService worker;
    private Entry selection;
    private boolean sampling, idleCheckScheduled;
    private long lastRequestAt;
    // Only the wallpaper worker accesses the retriever or replaces the native decoder.
    private Decoder decoder;

    private MotionWallpaper(boolean releaseOnly) {
        this.releaseOnly = releaseOnly;
        worker = Executors.newSingleThreadScheduledExecutor(task ->
            new Thread(task, releaseOnly ? "DashNOSVideo" : "DashWallpaper"));
    }

    static boolean supportsImageMime(String mime) {
        return "image/jpeg".equals(mime) || "image/heic".equals(mime)
            || "image/heif".equals(mime) || "image/avif".equals(mime);
    }

    synchronized Bitmap frame(Context context, String source, String mime, long now, long releaseStart) {
        if (selection == null || !selection.source.equals(source)) {
            selection = new Entry(context.getApplicationContext(), source, mime, now);
        }
        Entry requested = selection;
        long timeline = releaseOnly ? releaseStart : requested.startedAt;
        // Preload the first video frame for a short release without advancing the animation.
        boolean firstFrame = releaseOnly && requested.firstFrame == null;
        boolean needsSamples = !requested.unavailable && (timeline >= 0 || firstFrame);
        if (needsSamples) {
            lastRequestAt = SystemClock.elapsedRealtime();
            if (!idleCheckScheduled) {
                idleCheckScheduled = true;
                worker.schedule(this::closeWhenIdle, DECODER_IDLE_MS, TimeUnit.MILLISECONDS);
            }
        }
        if (needsSamples && !sampling && now >= requested.nextSampleAt) {
            sampling = true;
            requested.nextSampleAt = now + SAMPLE_INTERVAL_MS;
            worker.execute(() -> sample(requested, now, timeline, firstFrame));
        }
        if (!releaseOnly || (timeline >= 0 && requested.frameTimeline == timeline)) return requested.frame;
        return requested.firstFrame;
    }

    synchronized boolean isAnimating(String source) {
        return selection != null && selection.source.equals(source) && selection.frame != null && !selection.unavailable;
    }

    private void sample(Entry entry, long uptime, long timeline, boolean firstFrame) {
        Bitmap bitmap = null;
        boolean prepared = false;
        try {
            if (decoder == null || decoder.entry != entry) {
                closeDecoder();
                decoder = Decoder.open(entry);
            }
            if (decoder != null) {
                prepared = true;
                bitmap = decoder.frame(firstFrame ? 0 : Math.max(0, uptime - timeline));
            }
        } catch (IOException | RuntimeException e) {
            closeDecoder();
        } finally {
            synchronized (this) {
                sampling = false;
                if (entry == selection) {
                    if (bitmap != null) {
                        if (firstFrame) entry.firstFrame = bitmap;
                        else {
                            entry.frame = bitmap;
                            entry.frameTimeline = timeline;
                        }
                        entry.failedFrames = 0;
                    } else if (!prepared || ++entry.failedFrames >= 4) {
                        entry.unavailable = true;
                    } else {
                        entry.nextSampleAt = Math.max(entry.nextSampleAt, uptime + 500);
                    }
                }
            }
        }
    }

    private void closeWhenIdle() {
        synchronized (this) {
            long remaining = DECODER_IDLE_MS - (SystemClock.elapsedRealtime() - lastRequestAt);
            if (remaining > 0) {
                worker.schedule(this::closeWhenIdle, remaining, TimeUnit.MILLISECONDS);
                return;
            }
            idleCheckScheduled = false;
        }
        closeDecoder();
    }

    private void closeDecoder() {
        if (decoder == null) return;
        release(decoder.retriever);
        decoder = null;
    }

    private static void release(MediaMetadataRetriever retriever) {
        try { retriever.release(); } catch (IOException | RuntimeException ignored) {}
    }

    private static final class Entry {
        final Context context;
        final String source;
        final String mime;
        final long startedAt;
        Bitmap frame, firstFrame;
        long nextSampleAt, frameTimeline = -1;
        int failedFrames;
        boolean unavailable;

        Entry(Context context, String source, String mime, long startedAt) {
            this.context = context;
            this.source = source;
            this.mime = mime;
            this.startedAt = startedAt;
        }
    }

    private static final class Decoder {
        final Entry entry;
        final MediaMetadataRetriever retriever;
        final long duration;
        final int width, height;

        static Decoder open(Entry entry) throws IOException {
            Uri uri = Uri.parse(entry.source);
            MediaMetadataRetriever retriever = new MediaMetadataRetriever();
            boolean keep = false;
            try {
                if (supportsImageMime(entry.mime)) {
                    ContentResolver resolver = entry.context.getContentResolver();
                    try (AssetFileDescriptor asset = resolver.openAssetFileDescriptor(uri, "r")) {
                        MotionPhotoVideo video = asset == null ? null : MotionPhotoVideo.find(asset, entry.mime);
                        if (video == null) return null;
                        retriever.setDataSource(asset.getFileDescriptor(), video.offset, video.length);
                    }
                } else {
                    retriever.setDataSource(entry.context, uri);
                }
                Decoder result = new Decoder(entry, retriever);
                keep = true;
                return result;
            } finally {
                if (!keep) release(retriever);
            }
        }

        Decoder(Entry entry, MediaMetadataRetriever retriever) throws IOException {
            this.entry = entry;
            this.retriever = retriever;
            duration = value(retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION));
            int sourceWidth = (int)value(retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH));
            int sourceHeight = (int)value(retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT));
            long pixels = (long)sourceWidth * sourceHeight;
            if (duration <= 0 || duration > Long.MAX_VALUE / 1000 || sourceWidth <= 0 || sourceHeight <= 0
                || pixels > MAX_SOURCE_PIXELS || (Build.VERSION.SDK_INT < 27 && pixels > MAX_API_26_PIXELS)) {
                throw new IOException("当前设备无法解码该壁纸视频");
            }
            double scale = Math.min(1, MAX_FRAME_EDGE / (double)Math.max(sourceWidth, sourceHeight));
            int rotation = (int)value(retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION));
            boolean swapAxes = rotation == 90 || rotation == 270;
            width = Math.max(1, (int)Math.round((swapAxes ? sourceHeight : sourceWidth) * scale));
            height = Math.max(1, (int)Math.round((swapAxes ? sourceWidth : sourceHeight) * scale));
        }

        Bitmap frame(long elapsed) {
            long micros = (elapsed % duration) * 1000;
            int option = MediaMetadataRetriever.OPTION_CLOSEST;
            if (Build.VERSION.SDK_INT >= 27) {
                return retriever.getScaledFrameAtTime(micros, option, width, height);
            }
            Bitmap source = retriever.getFrameAtTime(micros, option);
            if (source == null || Math.max(source.getWidth(), source.getHeight()) <= MAX_FRAME_EDGE) return source;
            double scale = MAX_FRAME_EDGE / (double)Math.max(source.getWidth(), source.getHeight());
            Bitmap resized = Bitmap.createScaledBitmap(source, Math.max(1, (int)Math.round(source.getWidth() * scale)),
                Math.max(1, (int)Math.round(source.getHeight() * scale)), true);
            if (resized != source) source.recycle();
            return resized;
        }

        private long value(String metadata) {
            if (metadata == null) return 0;
            try { return Long.parseLong(metadata); } catch (NumberFormatException e) { return 0; }
        }
    }
}
