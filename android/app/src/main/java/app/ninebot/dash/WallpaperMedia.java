package app.ninebot.dash;

import android.content.ContentResolver;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Movie;
import android.net.Uri;
import android.util.LruCache;

import java.io.InputStream;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** Static images and GIFs, with a MIME hint for video or a Motion Photo track. */
final class WallpaperMedia {
    static final WallpaperMedia EMPTY = new WallpaperMedia(null, null, null);
    private static final ExecutorService NOS_LOADER = Executors.newSingleThreadExecutor(task ->
        new Thread(task, "DashNOSWallpaper"));
    private static final LruCache<String, Pending> nosMedia = new LruCache<>(2);

    final Bitmap image;
    final Movie movie;
    final String motionMime;

    private WallpaperMedia(Bitmap image, Movie movie, String motionMime) {
        this.image = image;
        this.movie = movie;
        this.motionMime = motionMime;
    }

    static String preferenceKey(String theme, boolean nos) {
        return (nos ? "wall.nos." : "wall.") + theme;
    }

    static synchronized WallpaperMedia nos(Context context, String source) {
        if (source.isEmpty()) return EMPTY;
        Pending pending = nosMedia.get(source);
        if (pending == null) {
            Pending request = new Pending();
            nosMedia.put(source, request);
            Context application = context.getApplicationContext();
            NOS_LOADER.execute(() -> {
                synchronized (WallpaperMedia.class) {
                    if (nosMedia.get(source) != request) return;
                }
                request.media = read(application, source);
            });
            pending = request;
        }
        return pending.media;
    }

    private static final class Pending {
        volatile WallpaperMedia media = EMPTY;
    }

    static WallpaperMedia read(Context context, String source) {
        if (source.isEmpty()) return EMPTY;
        String motionMime = null;
        try {
            ContentResolver resolver = context.getContentResolver();
            Uri uri = Uri.parse(source);
            String declared = "content".equals(uri.getScheme()) ? resolver.getType(uri) : null;
            if (declared != null && declared.startsWith("video/")) {
                return new WallpaperMedia(null, null, declared);
            }
            BitmapFactory.Options options = new BitmapFactory.Options();
            options.inJustDecodeBounds = true;
            try (InputStream in = resolver.openInputStream(uri)) {
                BitmapFactory.decodeStream(in, null, options);
            }
            String mime = options.outMimeType != null ? options.outMimeType : declared;
            if (MotionWallpaper.supportsImageMime(mime)) motionMime = mime;
            else if (MotionWallpaper.supportsImageMime(declared)) motionMime = declared;
            if (options.outWidth <= 0 || options.outHeight <= 0) {
                if (mime == null || "application/octet-stream".equals(mime)) motionMime = "";
                return new WallpaperMedia(null, null, motionMime);
            }
            Movie movie = null;
            if ("image/gif".equalsIgnoreCase(options.outMimeType)
                    && (long)options.outWidth * options.outHeight <= 4_000_000) {
                try (InputStream in = resolver.openInputStream(uri)) {
                    movie = Movie.decodeStream(in);
                }
                if (movie != null && (movie.width() <= 0 || movie.height() <= 0)) movie = null;
            }
            Bitmap image = null;
            if (movie == null) {
                options.inJustDecodeBounds = false;
                options.inSampleSize = 1;
                while (Math.max(options.outWidth, options.outHeight) / options.inSampleSize > 1800) {
                    options.inSampleSize *= 2;
                }
                try (InputStream in = resolver.openInputStream(uri)) {
                    image = BitmapFactory.decodeStream(in, null, options);
                }
            }
            return new WallpaperMedia(image, movie, motionMime);
        } catch (Exception ignored) {
            return new WallpaperMedia(null, null, motionMime);
        }
    }

    boolean canDraw(Bitmap frame) {
        return frame != null || image != null || movie != null;
    }
}
