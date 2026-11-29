package app.ninebot.dash;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.content.pm.PackageInfo;
import android.net.Uri;
import android.os.Build;
import android.widget.Button;
import org.json.JSONObject;
import java.nio.charset.StandardCharsets;

final class ReleaseUpdates {
    private static final String RELEASES = "https://github.com/huajiaoshu520/NinebotDashX/releases";
    private static final String SOURCE = RELEASES + "/latest/download/NinebotDashX-source.json";

    static void check(Activity activity, Button button) {
        button.setEnabled(false);
        button.setText("正在检查…");
        new Thread(() -> {
            String message;
            Uri download = null;
            try {
                JSONObject release = readRelease();
                PackageInfo installed = activity.getPackageManager().getPackageInfo(activity.getPackageName(),0);
                long code = Build.VERSION.SDK_INT >= 28 ? installed.getLongVersionCode() : installed.versionCode;
                String version = release.getString("androidVersion");
                String tag = release.getString("tag");
                int latestCode = release.getInt("androidCode");
                if (!version.matches("[0-9]+(\\.[0-9]+){1,2}") || latestCode < 1 ||
                        !tag.matches("v[0-9]+(\\.[0-9]+){1,2}-build[0-9]+")) {
                    throw new IllegalArgumentException("Invalid release");
                }
                if (latestCode > code) {
                    message = "当前 " + installed.versionName + "，可更新到 " + version + "。";
                    download = Uri.parse(RELEASES + "/tag/" + tag);
                } else {
                    message = "当前已是最新版本（" + installed.versionName + "）";
                }
            } catch (Exception e) {
                message = "检查失败，请确认手机能访问 GitHub 后重试。";
            }
            try {
                boolean changed = ThemeResources.update(activity.getApplicationContext());
                message += changed ? "\n已应用新版表盘资源" : "\n表盘资源已是最新";
            } catch(Exception e) {
                message += "\n表盘资源检查失败，继续使用当前表盘。";
            }
            String result = message;
            Uri target = download;
            activity.runOnUiThread(() -> {
                if (activity.isFinishing() || activity.isDestroyed()) return;
                button.setEnabled(true);
                button.setText("检查更新");
                AlertDialog.Builder dialog = new AlertDialog.Builder(activity).setTitle("应用更新").setMessage(result);
                if (target != null) {
                    dialog.setPositiveButton("查看最新发布",(d,w)-> {
                        try { activity.startActivity(new Intent(Intent.ACTION_VIEW,target)); }
                        catch (android.content.ActivityNotFoundException e) {
                            android.widget.Toast.makeText(activity,"请使用浏览器打开项目发布页",android.widget.Toast.LENGTH_LONG).show();
                        }
                    }).setNegativeButton("稍后",null);
                } else dialog.setPositiveButton("好",null);
                dialog.show();
            });
        },"dashboard-update").start();
    }

    private static JSONObject readRelease() throws Exception {
        byte[] bytes=ThemeResources.download(SOURCE,262144);
        return new JSONObject(new String(bytes,StandardCharsets.UTF_8)).getJSONObject("dashRelease");
    }
}
