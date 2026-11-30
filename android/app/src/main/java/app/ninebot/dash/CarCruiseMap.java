package app.ninebot.dash;

import android.graphics.*;
import android.location.Location;
import android.net.http.HttpResponseCache;
import java.io.*;
import java.net.*;

/** A north-up street map containing only the tiles visible in the instrument map panel. */
final class CarCruiseMap {
    private static final int ZOOM = 16, TILES = 1 << ZOOM;
    private static final double WORLD = TILES * 256.0;
    final Bitmap image;
    final double x, y;
    final Location origin;

    CarCruiseMap(Location fix, Bitmap image) {
        origin = new Location(fix);
        this.image = image;
        x = worldX(fix); y = worldY(fix);
    }
    private static double worldX(Location fix) { return (fix.getLongitude()+180) / 360 * WORLD; }
    private static double worldY(Location fix) {
        double lat = Math.toRadians(Math.max(-85.0511, Math.min(85.0511, fix.getLatitude())));
        return (1 - Math.log(Math.tan(Math.PI/4 + lat/2))/Math.PI) * WORLD/2;
    }
    PointF position(Location fix) {
        double dx = Math.IEEEremainder(worldX(fix) - x, WORLD);
        return new PointF((float)(image.getWidth()/2.0 + dx), (float)(image.getHeight()/2.0 + worldY(fix)-y));
    }
    static CarCruiseMap load(RideNavigation nav, Location fix, int width, int height) throws IOException {
        if (HttpResponseCache.getInstalled() == null) {
            HttpResponseCache.install(new File(nav.context.getCacheDir(), "street-tiles"), 32L * 1024 * 1024);
        }
        Bitmap image = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);
        Canvas out = new Canvas(image);
        double left = worldX(fix)-width/2.0, top = worldY(fix)-height/2.0;
        for (int ty = (int)Math.floor(top/256); ty*256 < top+height; ty++) {
            if (ty < 0 || ty >= TILES) continue;
            for (int tx = (int)Math.floor(left/256); tx*256 < left+width; tx++) {
                URL url = new URL("https://tile.openstreetmap.org/"+ZOOM+"/"+Math.floorMod(tx,TILES)+"/"+ty+".png");
                HttpURLConnection connection = nav.openNetwork(url);
                connection.setRequestProperty("User-Agent", "NinebotDashX/0.4 (+https://github.com/huajiaoshu520/NinebotDashX)");
                connection.setUseCaches(true);
                try {
                    if (connection.getResponseCode() != 200) throw new IOException("地图暂不可用");
                    try (InputStream input = connection.getInputStream()) {
                        Bitmap tile = BitmapFactory.decodeStream(input);
                        if (tile == null) throw new IOException("地图图像不可用");
                        float x = (float)(tx*256-left), y = (float)(ty*256-top);
                        out.drawBitmap(tile, null, new RectF(x,y,x+256,y+256), null);
                    }
                } finally { connection.disconnect(); }
            }
        }
        return new CarCruiseMap(fix,image);
    }
}
