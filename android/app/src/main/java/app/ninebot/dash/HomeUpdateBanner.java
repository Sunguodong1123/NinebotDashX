package app.ninebot.dash;

import android.content.*;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.SystemClock;
import android.view.*;
import android.widget.*;
import org.json.JSONObject;

final class HomeUpdateBanner extends LinearLayout {
    private final MainActivity activity;
    private final SharedPreferences prefs;
    private final TextView title,subtitle;
    private ReleaseUpdates.Version shown;
    private boolean checking;
    private long attempted=-1;

    HomeUpdateBanner(MainActivity activity) {
        super(activity);this.activity=activity;prefs=activity.getSharedPreferences("dash",0);
        setOrientation(HORIZONTAL);setGravity(Gravity.CENTER_VERTICAL);int pad=dp(10);setPadding(pad,pad,pad,pad);
        GradientDrawable bg=new GradientDrawable();bg.setColor(0xff112b39);bg.setCornerRadius(dp(16));bg.setStroke(dp(1),0xff23647a);setBackground(bg);
        TextView icon=text("↓",19,0xff33d5f6,true);icon.setGravity(Gravity.CENTER);addView(icon,new LayoutParams(dp(26),dp(40)));
        LinearLayout copy=new LinearLayout(activity);copy.setOrientation(VERTICAL);copy.setPadding(dp(4),0,dp(4),0);addView(copy,new LayoutParams(0,-2,1));
        title=text("",16,0xfff1f7fb,true);subtitle=text("",13,0xffb7c5cf,false);copy.addView(title);copy.addView(subtitle);
        TextView download=text("前往下载",14,0xff06141c,true);download.setGravity(Gravity.CENTER);download.setPadding(dp(11),dp(7),dp(11),dp(7));
        GradientDrawable pill=new GradientDrawable();pill.setColor(0xff39d3f7);pill.setCornerRadius(dp(28));download.setBackground(pill);
        download.setOnClickListener(v->{if(shown!=null)ReleaseUpdates.open(activity,shown);});addView(download);
        TextView close=text("×",22,0xffa6b8c1,false);close.setContentDescription("忽略此版本");close.setGravity(Gravity.CENTER);
        close.setOnClickListener(v->{if(shown!=null)prefs.edit().putString("release.dismissed",shown.tag).apply();setVisibility(GONE);});addView(close,new LayoutParams(dp(38),dp(44)));
        setVisibility(GONE);restore();
    }
    private int dp(int v){return activity.dp(v);}
    private TextView text(String label,int size,int color,boolean bold){TextView t=new TextView(activity);t.setText(label);t.setTextSize(size);t.setTextColor(color);if(bold)t.setTypeface(Typeface.DEFAULT_BOLD);return t;}
    private void restore(){
        try{display(ReleaseUpdates.parse(activity,new JSONObject(prefs.getString("release.cached","{}"))));}
        catch(Exception e){setVisibility(GONE);}
    }
    void display(ReleaseUpdates.Version v){
        shown=v;
        if(!v.newer()||v.tag.equals(prefs.getString("release.dismissed",""))){setVisibility(GONE);return;}
        boolean same=v.current.equals(v.version);
        title.setText("发现新版本 v"+v.version+(same?" ("+v.code+")":""));
        subtitle.setText("当前 v"+v.current+(same?" ("+v.installedCode+")":"")+" · 前往 GitHub 页面下载更新");
        setVisibility(VISIBLE);
    }
    void check(){
        long age=System.currentTimeMillis()-prefs.getLong("release.checked",0),now=SystemClock.elapsedRealtime();
        if(checking||(age>=0&&age<21600000)||(attempted>=0&&now-attempted<300000))return;
        checking=true;attempted=now;
        new Thread(()->{
            ReleaseUpdates.Version version=null;
            try{version=ReleaseUpdates.fetch(activity);}catch(Exception ignored){}
            final ReleaseUpdates.Version result=version;
            activity.runOnUiThread(()->{checking=false;if(!activity.isDestroyed()&&result!=null)display(result);});
        },"dash-home-update").start();
    }
}
