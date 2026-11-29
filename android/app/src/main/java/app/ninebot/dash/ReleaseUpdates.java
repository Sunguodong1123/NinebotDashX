package app.ninebot.dash;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.content.pm.PackageInfo;
import android.net.Uri;
import android.os.Build;
import android.widget.Button;
import org.json.JSONObject;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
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
                    message = "当前 " + installed.versionName + "，可更新到 " + version + "。下载后请打开 APK 完成安装。";
                    download = Uri.parse(RELEASES + "/download/" + tag + "/NinebotDashX-android-" + version + ".apk");
                } else {
                    message = "当前已是最新版本（" + installed.versionName + "）";
                }
            } catch (Exception e) {
                message = "检查失败，请确认手机能访问 GitHub 后重试。";
            }
            String result = message;
            Uri target = download;
            activity.runOnUiThread(() -> {
                if (activity.isFinishing() || activity.isDestroyed()) return;
                button.setEnabled(true);
                button.setText("检查更新");
                AlertDialog.Builder dialog = new AlertDialog.Builder(activity).setTitle("应用更新").setMessage(result);
                if (target != null) {
                    dialog.setPositiveButton("下载 APK",(d,w)-> {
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
        HttpURLConnection connection = (HttpURLConnection)new URL(SOURCE).openConnection();
        try {
            connection.setConnectTimeout(12000);
            connection.setReadTimeout(12000);
            connection.setUseCaches(false);
            if (connection.getResponseCode() != 200) throw new java.io.IOException("Release unavailable");
            try (InputStream input = connection.getInputStream(); ByteArrayOutputStream bytes = new ByteArrayOutputStream()) {
                byte[] buffer = new byte[4096];
                int count;
                while ((count=input.read(buffer)) != -1) {
                    if (bytes.size()+count > 262144) throw new java.io.IOException("Source too large");
                    bytes.write(buffer,0,count);
                }
                return new JSONObject(bytes.toString(StandardCharsets.UTF_8.name())).getJSONObject("dashRelease");
            }
        } finally { connection.disconnect(); }
    }
}
