package app.ninebot.dash;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.*;
import android.content.pm.PackageInfo;
import android.net.Uri;
import android.os.Build;
import android.widget.*;
import org.json.JSONObject;
import java.nio.charset.StandardCharsets;

final class ReleaseUpdates {
    private static final String RELEASES="https://github.com/huajiaoshu520/NinebotDashX/releases";
    private static final String SOURCE=RELEASES+"/latest/download/NinebotDashX-source.json";

    static final class Version {
        final String version,current,tag;
        final long code,installedCode;
        Version(String version,long code,String current,long installedCode,String tag){
            this.version=version;this.code=code;this.current=current;this.installedCode=installedCode;this.tag=tag;
        }
        boolean newer(){return code>installedCode;}
    }
    static Version parse(Context context,JSONObject release)throws Exception {
        PackageInfo info=context.getPackageManager().getPackageInfo(context.getPackageName(),0);
        long installed=Build.VERSION.SDK_INT>=28?info.getLongVersionCode():info.versionCode;
        String version=release.getString("androidVersion"),tag=release.getString("tag");
        int code=release.getInt("androidCode");
        if(!version.matches("[0-9]+(\\.[0-9]+){1,2}")||code<1||!tag.matches("v[0-9]+(\\.[0-9]+){1,2}-build[0-9]+"))throw new IllegalArgumentException("Invalid release");
        return new Version(version,code,info.versionName,installed,tag);
    }
    static Version fetch(Context context)throws Exception {
        byte[] bytes=ThemeResources.download(SOURCE,262144);
        JSONObject release=new JSONObject(new String(bytes,StandardCharsets.UTF_8)).getJSONObject("dashRelease");
        Version version=parse(context,release);
        context.getSharedPreferences("dash",0).edit().putString("release.cached",release.toString()).putLong("release.checked",System.currentTimeMillis()).apply();
        return version;
    }
    static void open(Activity activity,Version v) {
        try{activity.startActivity(new Intent(Intent.ACTION_VIEW,Uri.parse(RELEASES+"/tag/"+v.tag)));}
        catch(ActivityNotFoundException e){Toast.makeText(activity,"请使用浏览器打开项目发布页",Toast.LENGTH_LONG).show();}
    }
    static void check(MainActivity activity,Button button) {
        button.setEnabled(false);button.setText("正在检查…");
        new Thread(()->{
            String message;
            Version version=null;
            try {
                version=fetch(activity);
                message=version.newer()?"当前 "+version.current+"，可更新到 "+version.version+"。":"当前已是最新版本（"+version.current+"）";
            }catch(Exception e){message="检查失败，请确认手机能访问 GitHub 后重试。";}
            try {message+=ThemeResources.update(activity.getApplicationContext())?"\n已应用新版表盘资源":"\n表盘资源已是最新";}
            catch(Exception e){message+="\n表盘资源检查失败，继续使用当前表盘。";}
            String result=message;Version latest=version;
            activity.runOnUiThread(()->{
                if(activity.isFinishing()||activity.isDestroyed())return;
                button.setEnabled(true);button.setText("检查更新");
                if(latest!=null)activity.updateBanner.display(latest);
                AlertDialog.Builder dialog=new AlertDialog.Builder(activity).setTitle("应用更新").setMessage(result);
                if(latest!=null&&latest.newer())dialog.setPositiveButton("前往下载",(d,w)->open(activity,latest)).setNegativeButton("稍后",null);
                else dialog.setPositiveButton("好",null);
                dialog.show();
            });
        },"dashboard-update").start();
    }
}
