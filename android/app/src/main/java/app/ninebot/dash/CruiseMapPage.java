package app.ninebot.dash;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.location.Location;
import android.os.SystemClock;
import android.view.ViewGroup;
import android.webkit.*;
import android.widget.FrameLayout;

/** Shares the provider's complete public mobile page with the dashboard renderer. */
final class CruiseMapPage {
    private final FrameLayout host;
    private WebView web;
    private Location origin;
    private NavigationProvider source;
    private long started;
    volatile boolean active;
    volatile boolean failed;
    private volatile Shot shot;

    private static final class Shot {
        final Bitmap bitmap;
        final Location origin;
        final NavigationProvider source;
        Shot(Bitmap bitmap, Location origin, NavigationProvider source) {
            this.bitmap = bitmap; this.origin = origin; this.source = source;
        }
    }

    CruiseMapPage(FrameLayout host) { this.host = host; }

    Bitmap image(Location fix, NavigationProvider source) {
        Shot current = shot;
        return current != null && current.source == source && current.origin.distanceTo(fix) < 160
                ? current.bitmap : null;
    }

    void reset() {
        if (web != null) {
            web.stopLoading();
            host.removeView(web);
            web.destroy();
            web = null;
        }
        origin = null; source = null; failed = false; shot = null;
    }

    void locate(Location fix, NavigationProvider provider) {
        if (!active || !host.isAttachedToWindow() || host.getWidth() == 0) return;
        long now = SystemClock.elapsedRealtime();
        if (provider == source && origin != null) {
            long age = now - started;
            if (age < (failed ? 30000 : 12000)) return;
            if (!failed && origin.distanceTo(fix) < 65 && (age < 30000 || shot != null && shot.origin == origin)) return;
        }
        Shot previous = source == provider ? shot : null;
        reset();
        shot = previous;
        origin = new Location(fix); source = provider; started = now;
        WebView page = new WebView(host.getContext());
        web = page;
        page.getSettings().setJavaScriptEnabled(true);
        page.getSettings().setDomStorageEnabled(true);
        page.getSettings().setAllowFileAccess(false);
        page.getSettings().setAllowContentAccess(false);
        page.getSettings().setGeolocationEnabled(false);
        page.getSettings().setMediaPlaybackRequiresUserGesture(true);
        page.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest request) {
                return !"https".equals(request.getUrl().getScheme());
            }
            @Override public void onReceivedError(WebView v, WebResourceRequest request, WebResourceError error) {
                if (v == web && request.isForMainFrame()) failed = true;
            }
            @Override public void onReceivedHttpError(WebView v, WebResourceRequest request, WebResourceResponse response) {
                if (v == web && request.isForMainFrame()) failed = true;
            }
            @Override public boolean onRenderProcessGone(WebView v, RenderProcessGoneDetail detail) {
                if (v == web) {
                    reset();
                    failed = true; started = SystemClock.elapsedRealtime();
                    source = provider; origin = new Location(fix);
                }
                return true;
            }
            @Override public void onPageFinished(WebView v, String url) {
                if (v != web || failed) return;
                for (int delay : new int[]{1000, 3000, 8000, 16000}) {
                    v.postDelayed(() -> {
                        if (web != v || !active || failed) return;
                        v.postVisualStateCallback(0, new WebView.VisualStateCallback() {
                            @Override public void onComplete(long id) { capture(v); }
                        });
                    }, delay);
                }
            }
        });
        host.addView(page, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        page.loadUrl(provider.cruiseURL(new RideRoute.Point(fix.getLongitude(), fix.getLatitude())));
    }

    private void capture(WebView page) {
        if (web != page || !active || failed || page.getWidth() == 0 || page.getHeight() == 0) return;
        Bitmap image = Bitmap.createBitmap(360, 356, Bitmap.Config.ARGB_8888);
        Canvas canvas = new Canvas(image);
        canvas.scale(360f/page.getWidth(), 356f/page.getHeight());
        page.draw(canvas);
        shot = new Shot(image, origin, source);
    }
}
