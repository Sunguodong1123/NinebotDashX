package app.ninebot.dash;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.ComponentName;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.RectF;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.widget.AdapterView;
import android.widget.ArrayAdapter;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.Spinner;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.List;

final class LocalCarLifeDialog {
    private static final String CAR_PLUS = "com.oplus.ocar";
    private static final String CAR_PLUS_ACTIVITY = CAR_PLUS + ".CarlifeActivity";
    private static final String CAR_WITH = "com.miui.carlink";
    private static final String CAR_WITH_CARLIFE = "com.baidu.carlife.xiaomi";
    private static final String CAR_WITH_ENTRY = CAR_WITH + ".castfwk.usb.CarlifeAdbActivity";
    private static final String CAR_WITH_SETTINGS = "miui.intent.action.UCAR_CONNECT_SETTINGS";

    private LocalCarLifeDialog() { }

    static void show(Activity activity) {
        PackageManager packages = activity.getPackageManager();
        List<LocalCarLifeService.Source> sources = new ArrayList<>();
        if (available(packages, CAR_PLUS)) sources.add(LocalCarLifeService.Source.OPPO);
        if (available(packages, CAR_WITH) && available(packages, CAR_WITH_CARLIFE)) {
            sources.add(LocalCarLifeService.Source.XIAOMI);
        }
        sources.add(LocalCarLifeService.Source.OTHER);

        LinearLayout panel = new LinearLayout(activity);
        panel.setOrientation(LinearLayout.VERTICAL);
        panel.setPadding(dp(activity, 20), dp(activity, 10), dp(activity, 20), 0);

        Spinner sourcePicker = new Spinner(activity);
        ArrayAdapter<LocalCarLifeService.Source> sourceAdapter = new ArrayAdapter<>(activity,
            android.R.layout.simple_spinner_dropdown_item, sources);
        sourcePicker.setAdapter(sourceAdapter);
        int activeSourceIndex = sources.indexOf(LocalCarLifeService.activeSource());
        if (activeSourceIndex >= 0) sourcePicker.setSelection(activeSourceIndex);
        sourcePicker.setContentDescription("CarLife 来源");
        panel.addView(sourcePicker);

        TextView instructions = new TextView(activity);
        instructions.setText(instructionsFor(sources.get(Math.max(0, activeSourceIndex))));
        sourcePicker.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener() {
            @Override public void onItemSelected(AdapterView<?> parent, View view, int index, long id) {
                instructions.setText(instructionsFor(sources.get(index)));
            }

            @Override public void onNothingSelected(AdapterView<?> parent) { }
        });
        panel.addView(instructions);

        Preview preview = new Preview(activity);
        LinearLayout.LayoutParams previewSize = new LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        previewSize.gravity = Gravity.CENTER_HORIZONTAL;
        previewSize.topMargin = dp(activity, 12);
        panel.addView(preview, previewSize);

        TextView status = new TextView(activity);
        status.setPadding(0, dp(activity, 8), 0, 0);
        status.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        panel.addView(status);

        Button toggle = new Button(activity);
        toggle.setAllCaps(false);
        panel.addView(toggle);
        Runnable update = new Runnable() {
            private boolean previousRunning;

            @Override public void run() {
                boolean running = LocalCarLifeService.running();
                String message = LocalCarLifeService.status();
                if (!message.contentEquals(status.getText())) status.setText(message);
                String title = running ? "停止 CarLife" : "启动本机 CarLife";
                if (!title.contentEquals(toggle.getText())) toggle.setText(title);
                sourcePicker.setEnabled(!running);
                if (running || previousRunning) preview.invalidate();
                previousRunning = running;
                panel.postDelayed(this, running ? 55 : 180);
            }
        };

        toggle.setOnClickListener(view -> {
            if (LocalCarLifeService.running()) {
                LocalCarLifeService.end(activity);
                return;
            }
            LocalCarLifeService.Source source = (LocalCarLifeService.Source) sourcePicker.getSelectedItem();
            if (source == null) return;
            try {
                LocalCarLifeService.begin(activity, source);
            } catch (RuntimeException denied) {
                new AlertDialog.Builder(activity).setMessage("系统未能启动本机 CarLife，请从 DashX 前台重试。")
                    .setPositiveButton("好", null).show();
                return;
            }
            if (source == LocalCarLifeService.Source.OPPO) openCarPlus(activity);
            if (source == LocalCarLifeService.Source.XIAOMI) openCarWith(activity);
        });

        AlertDialog dialog = new AlertDialog.Builder(activity)
            .setTitle("本机 CarLife")
            .setView(panel)
            .setPositiveButton("完成", null)
            .create();
        dialog.setOnDismissListener(ignored -> {
            panel.removeCallbacks(update);
            preview.releaseTouch();
        });
        dialog.show();
        panel.post(update);
    }

    private static String instructionsFor(LocalCarLifeService.Source source) {
        switch (source) {
            case OPPO:
                return "启动后在 OPPO Car+ 进入 CarLife 连接，再返回 DashX。可在此触控，画面显示在战机仪表左侧。";
            case XIAOMI:
                return "在 CarWith 的其他连接方式中打开百度 CarLife 无线连接，然后返回 DashX。小米机型待实测。";
            default:
                return "启动后在手机系统车联设置开启百度 CarLife 无线连接，并返回 DashX。需要系统支持同机 CarLife，其他品牌待实测。";
        }
    }

    private static boolean available(PackageManager packages, String appPackage) {
        try {
            return packages.getApplicationInfo(appPackage, 0).enabled;
        } catch (PackageManager.NameNotFoundException missing) {
            return false;
        }
    }

    private static void openCarPlus(Activity activity) {
        Intent direct = new Intent().setComponent(new ComponentName(CAR_PLUS, CAR_PLUS_ACTIVITY));
        if (tryOpen(activity, direct)) return;
        if (tryOpen(activity, activity.getPackageManager().getLaunchIntentForPackage(CAR_PLUS))) return;
        new AlertDialog.Builder(activity)
            .setMessage("请从手机系统设置打开 OPPO Car+ 的 CarLife 连接界面。")
            .setPositiveButton("好", null).show();
    }

    private static void openCarWith(Activity activity) {
        ComponentName entry = new ComponentName(CAR_WITH, CAR_WITH_ENTRY);
        try {
            android.content.pm.ActivityInfo info = activity.getPackageManager().getActivityInfo(entry, 0);
            if (info.exported && info.enabled && tryOpen(activity, new Intent().setComponent(entry))) return;
        } catch (PackageManager.NameNotFoundException missing) {
            // Older CarWith builds can still expose the user-operated settings page.
        }
        if (tryOpen(activity, new Intent(CAR_WITH_SETTINGS).setPackage(CAR_WITH))) return;
        new AlertDialog.Builder(activity)
            .setMessage("请手动打开手机设置，进入 CarWith 的百度 CarLife 无线连接。")
            .setPositiveButton("好", null).show();
    }

    private static boolean tryOpen(Activity activity, Intent intent) {
        if (intent == null) return false;
        try {
            activity.startActivity(intent);
            return true;
        } catch (ActivityNotFoundException | SecurityException unavailable) {
            return false;
        }
    }

    private static int dp(Activity activity, int value) {
        return Math.round(value * activity.getResources().getDisplayMetrics().density);
    }

    private static final class Preview extends View {
        private final int maximumWidth;
        private final RectF bounds = new RectF();
        private final RectF displayed = new RectF();
        private boolean dragging;
        private float lastX;
        private float lastY;

        Preview(Activity activity) {
            super(activity);
            maximumWidth = dp(activity, 270);
            setBackgroundColor(Color.BLACK);
            setLayerType(View.LAYER_TYPE_SOFTWARE, null);
            setContentDescription("CarLife 触控预览");
        }

        @Override protected void onMeasure(int widthSpec, int heightSpec) {
            int width = Math.min(maximumWidth, MeasureSpec.getSize(widthSpec));
            setMeasuredDimension(width, Math.round(width * 480f / 848f));
        }

        @Override protected void onDraw(Canvas canvas) {
            super.onDraw(canvas);
            bounds.set(0, 0, getWidth(), getHeight());
            if (!LocalCarLifeService.drawPreview(canvas, bounds, displayed)) displayed.setEmpty();
        }

        @Override public boolean onTouchEvent(MotionEvent event) {
            float x = event.getX();
            float y = event.getY();
            switch (event.getActionMasked()) {
                case MotionEvent.ACTION_DOWN:
                    if (!displayed.contains(x, y)) return false;
                    position(x, y);
                    dragging = LocalCarLifeService.touch(MotionEvent.ACTION_DOWN, lastX, lastY);
                    return dragging;
                case MotionEvent.ACTION_MOVE:
                    if (!dragging) return false;
                    if (!displayed.isEmpty()) {
                        position(x, y);
                        LocalCarLifeService.touch(MotionEvent.ACTION_MOVE, lastX, lastY);
                    }
                    return true;
                case MotionEvent.ACTION_UP:
                    if (!dragging) return false;
                    if (!displayed.isEmpty()) position(x, y);
                    releaseTouch();
                    performClick();
                    return true;
                case MotionEvent.ACTION_CANCEL:
                    if (!dragging) return false;
                    releaseTouch();
                    return true;
                default:
                    return dragging;
            }
        }

        void releaseTouch() {
            if (!dragging) return;
            dragging = false;
            LocalCarLifeService.touch(MotionEvent.ACTION_UP, lastX, lastY);
        }

        private void position(float x, float y) {
            lastX = clamp((x - displayed.left) / displayed.width());
            lastY = clamp((y - displayed.top) / displayed.height());
        }

        private static float clamp(float value) {
            return Math.max(0f, Math.min(1f, value));
        }

        @Override public boolean performClick() {
            return super.performClick();
        }
    }
}
