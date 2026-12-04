package app.ninebot.dash;

import android.graphics.Canvas;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.Shader;
import android.graphics.Typeface;

// Radial motion and edge sweeps adapted from NinebotDash v1.6.4 NitroWarpOverlay (GPL-3.0-only).
final class NitroWarpEffect {
    private static final int RAIL = 0xad38ff, HOT = 0xf8e4ff;
    private static final int[] STREAK_COLORS = {0xdc44f4, 0xb05cff, 0x8a2bff};
    private static final Typeface HEAVY = Typeface.create("sans-serif-black", Typeface.NORMAL);
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final LinearGradient leftAura = new LinearGradient(0, 0, 48, 0, 0xffad38ff, RAIL, Shader.TileMode.CLAMP);
    private final LinearGradient rightAura = new LinearGradient(848, 0, 800, 0, 0xffad38ff, RAIL, Shader.TileMode.CLAMP);
    private long onset = -1, endedAt = -1;

    void reset() {
        onset = endedAt = -1;
    }

    void draw(Canvas canvas, Ride ride, LivePowerDisplay power, long now, long releaseStart, double strength) {
        if (releaseStart >= 0) {
            onset = releaseStart;
            endedAt = -1;
        } else if (onset < 0) {
            return;
        } else if (endedAt < 0) {
            endedAt = now;
        }
        double fade = endedAt < 0 ? 1 : Math.max(0, 1 - (now - endedAt) / 500.0);
        if (fade <= 0) {
            reset();
            return;
        }
        double elapsed = Math.max(0, ((endedAt < 0 ? now : endedAt) - onset) / 1000.0);
        double takeover = smooth((elapsed - .42) / .72) * fade;
        rect(canvas, 0, 0, 848, 480, 0x10051c, takeover);
        drawShuttle(canvas, elapsed, strength * fade);
        if (takeover <= 0) return;
        text(canvas, "NOS", 77, 25, 0xe7b7ff, takeover);
        text(canvas, Ride.fmt("%.0f", Math.max(0, ride.speed)), 110, 148, 0xffffff, takeover);
        text(canvas, "km/h", 288, 20, 0xe7b7ff, takeover);
        String value = Double.isFinite(ride.power) ? power.integerValue(ride.power) + " " + power.getUnit()
            : Ride.fmt("%+.2f G", ride.g);
        text(canvas, value, 326, 35, 0xffffff, takeover);
        Integer remaining = ride.nosPercent(now);
        if (remaining != null) text(canvas, remaining + "%", 389, 22, 0xe7b7ff, takeover);
    }

    private void drawShuttle(Canvas canvas, double elapsed, double strength) {
        double mix = Math.min(1, strength * Math.max(.38, smooth(elapsed / .18)));
        double strobe = .5 + .5 * Math.sin(elapsed * 7.8 * 2 * Math.PI);
        drawRail(canvas, 0, leftAura, elapsed, mix, strobe, 0);
        drawRail(canvas, 841, rightAura, elapsed, mix, strobe, .5);
        double travel = elapsed * 3.4 + .22 * (1 - Math.exp(-elapsed / .22));
        double stretch = 848.0 / 480 * .84;
        paint.setStrokeCap(Paint.Cap.ROUND);
        for (int index = 0; index < 96; index++) {
            double angle = (index + (hash(index, 19) - .5) * .72) / 96 * 2 * Math.PI;
            double phase = (hash(index, 47) + travel * (.66 + .68 * hash(index, 31))) % 1;
            double radius = 480 * .27 * Math.exp(phase * 1.42);
            double length = (20 + 136 * phase * phase) * (.45 + .55 * mix);
            double dx = Math.cos(angle) * stretch, dy = Math.sin(angle) * .96;
            double opacity = Math.min(1, Math.min(phase / .15, (1 - phase) / .10)) * (.38 + .62 * phase) * mix;
            if (opacity <= .02) continue;
            float x1 = (float) (424 + dx * radius), y1 = (float) (220.8 + dy * radius);
            float x2 = (float) (424 + dx * (radius + length)), y2 = (float) (220.8 + dy * (radius + length));
            int color = STREAK_COLORS[index % 3];
            if (index % 3 == 0) {
                paint.setStrokeWidth((float) (2.8 + 2.6 * phase));
                paint.setColor(color(color, opacity * .66));
                canvas.drawLine(x1, y1, x2, y2, paint);
            }
            paint.setStrokeWidth((float) (1.5 + 1.4 * phase));
            paint.setColor(color(index % 3 == 0 ? HOT : color, opacity * .9));
            canvas.drawLine(x1, y1, x2, y2, paint);
        }
    }

    private void drawRail(Canvas canvas, int x, LinearGradient aura, double elapsed,
                          double mix, double strobe, double offset) {
        paint.setShader(aura);
        paint.setAlpha((int) Math.round(168 * mix));
        canvas.drawRect(x == 0 ? 0 : 800, 0, x == 0 ? 48 : 848, 480, paint);
        paint.setShader(null);
        rect(canvas, x, 0, x + 7, 480, RAIL, (.35 + .5 * strobe) * mix);
        for (int bolt = 0; bolt < 4; bolt++) {
            double phase = (elapsed * 2.8 + bolt / 4.0 + offset) % 1;
            float y = (float) (480 - phase * 604.8);
            double opacity = Math.min(1, Math.min(phase / .12, (1 - phase) / .12)) * mix;
            rect(canvas, x + 1.75f, y, x + 5.25f, y + 124.8f, HOT, opacity);
        }
    }

    private void text(Canvas canvas, String value, float top, float size, int rgb, double opacity) {
        paint.setColor(color(rgb, opacity));
        paint.setTypeface(HEAVY);
        paint.setTextSize(size);
        paint.setTextAlign(Paint.Align.CENTER);
        canvas.drawText(value, 424, top - paint.ascent(), paint);
    }

    private void rect(Canvas canvas, float left, float top, float right, float bottom, int rgb, double opacity) {
        paint.setColor(color(rgb, opacity));
        canvas.drawRect(left, top, right, bottom, paint);
    }

    private static int color(int rgb, double opacity) {
        return ((int) Math.round(255 * Math.min(1, Math.max(0, opacity))) << 24) | rgb;
    }

    private static double smooth(double value) {
        double x = Math.min(1, Math.max(0, value));
        return x * x * (3 - 2 * x);
    }

    private static double hash(int index, int salt) {
        int x = index * 374761393 + salt * 668265263;
        x = (x ^ (x >>> 13)) * 1274126177;
        return ((x ^ (x >>> 16)) & 0xffff) / 65536.0;
    }
}
