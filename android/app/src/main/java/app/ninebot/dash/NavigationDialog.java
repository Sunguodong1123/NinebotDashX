package app.ninebot.dash;

import android.app.*;
import android.content.*;
import android.graphics.Color;
import android.net.Uri;
import android.text.*;
import android.view.*;
import android.view.inputmethod.EditorInfo;
import android.widget.*;
import org.json.*;

final class NavigationDialog {
    private final MainActivity activity;
    private final RideNavigation nav;
    private final LinearLayout page, current, items, keyBox;
    private final TextView currentLabel, status, keyStatus, keySummary;
    private final EditText query, key;
    private final Button search, verify, remove;
    private final Runnable refresh=this::update;
    private boolean submitted;
    NavigationDialog(MainActivity activity) {
        this.activity=activity; nav=RideNavigation.get(activity);
        ScrollView scroll=new ScrollView(activity);
        page=column(); int pad=activity.dp(16);page.setPadding(pad,pad,pad,pad);scroll.addView(page);
        current=column();page.addView(current);heading(current,"当前骑行导航");
        currentLabel=label(current,"");button(current,"结束导航",nav::stop);
        heading(page,"搜索目的地");
        query=new EditText(activity);query.setSingleLine(true);query.setHint("输入目的地名称，如 望京 SOHO");
        query.setImeOptions(EditorInfo.IME_ACTION_SEARCH);page.addView(query);
        search=button(page,"搜索地点",this::search);
        query.setOnEditorActionListener((v,action,event)->{if(action!=EditorInfo.IME_ACTION_SEARCH)return false;search();return true;});
        status=label(page,"");items=column();page.addView(items);
        heading(page,"路线与显示偏好");
        RadioGroup mode=new RadioGroup(activity);mode.setOrientation(RadioGroup.HORIZONTAL);
        RadioButton electric=new RadioButton(activity),bike=new RadioButton(activity);electric.setText("电动车骑行");bike.setText("自行车骑行");
        electric.setId(View.generateViewId());bike.setId(View.generateViewId());mode.addView(electric);mode.addView(bike);page.addView(mode);
        mode.check(nav.prefs.getBoolean("nav.bike",false)?bike.getId():electric.getId());
        mode.setOnCheckedChangeListener((g,id)->nav.prefs.edit().putBoolean("nav.bike",id==bike.getId()).apply());
        Switch simple=new Switch(activity);simple.setText("简易导航模式");simple.setChecked(nav.simple());page.addView(simple);
        simple.setOnCheckedChangeListener((v,on)->nav.simple(on));
        Switch streets=new Switch(activity);streets.setText("显示暗黑街道底图");streets.setChecked(nav.streets());page.addView(streets);
        streets.setOnCheckedChangeListener((v,on)->nav.streets(on));
        heading(page,"高德地图配置");
        keySummary=label(page,"");keySummary.setMinHeight(activity.dp(44));keySummary.setGravity(Gravity.CENTER_VERTICAL);
        keyBox=column();page.addView(keyBox);
        keySummary.setOnClickListener(v->keyBox.setVisibility(keyBox.getVisibility()==View.VISIBLE?View.GONE:View.VISIBLE));
        keyBox.setVisibility(nav.hasKey()?View.GONE:View.VISIBLE);
        key=new EditText(activity);key.setSingleLine(true);key.setHint("粘贴您的高德地图 Key");
        key.setInputType(InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_VARIATION_PASSWORD);keyBox.addView(key);
        CheckBox reveal=new CheckBox(activity);reveal.setText("显示 Key");keyBox.addView(reveal);
        reveal.setOnCheckedChangeListener((v,on)->{key.setTransformationMethod(on?null:android.text.method.PasswordTransformationMethod.getInstance());key.setSelection(key.length());});
        verify=button(keyBox,"保存并验证 Key",()->nav.verify(key.getText().toString(),()->{
            key.setText("");reveal.setChecked(false);keyBox.setVisibility(View.GONE);scroll.smoothScrollTo(0,0);activity.startNavigationLocation();
        }));
        keyStatus=label(keyBox,"");
        label(keyBox,"在高德开放平台创建应用，选择「Web 服务」类型的 Key，再粘贴到上方验证。");
        button(keyBox,"打开高德开放平台控制台",()->activity.startActivity(new Intent(Intent.ACTION_VIEW,Uri.parse("https://console.amap.com/dev/key/app"))));
        remove=button(keyBox,"移除已保存的 Key",()->new AlertDialog.Builder(activity).setMessage("移除已保存的 Key 并结束当前导航？")
                .setPositiveButton("移除",(d,i)->nav.removeKey()).setNegativeButton("取消",null).show());
        watch(query,()->{submitted=false;nav.search("");});
        watch(key,()->verify.setEnabled(!nav.verifying&&!key.getText().toString().trim().isEmpty()));
        AlertDialog dialog=new AlertDialog.Builder(activity).setTitle("高德骑行导航").setView(scroll).setPositiveButton("完成",null).create();
        nav.changed=refresh; update();
        dialog.setOnDismissListener(d->{if(nav.changed==refresh)nav.changed=null;activity.syncNavigationTheme();});
        dialog.show();dialog.getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN);
        if(!nav.hasKey())scroll.post(()->scroll.smoothScrollTo(0,keySummary.getTop()));
    }
    private void search(){
        if(!search.isEnabled())return;
        submitted=true;nav.search(query.getText().toString().trim());update();
    }
    private LinearLayout column(){LinearLayout v=new LinearLayout(activity);v.setOrientation(LinearLayout.VERTICAL);return v;}
    private TextView label(LinearLayout group,String text){TextView v=new TextView(activity);v.setText(text);group.addView(v);return v;}
    private void heading(LinearLayout group,String text){TextView v=label(group,text);v.setTextSize(16);v.setPadding(0,activity.dp(16),0,activity.dp(6));}
    private Button button(LinearLayout group,String text,Runnable run){Button b=new Button(activity);b.setText(text);b.setOnClickListener(v->run.run());group.addView(b);return b;}
    private void watch(EditText field,Runnable changed){
        field.addTextChangedListener(new TextWatcher(){
            public void beforeTextChanged(CharSequence s,int start,int count,int after){}
            public void onTextChanged(CharSequence s,int start,int before,int count){changed.run();}
            public void afterTextChanged(Editable e){}
        });
    }
    private void update(){
        if(activity.isDestroyed())return;
        current.setVisibility(nav.destination==null?View.GONE:View.VISIBLE);
        if(nav.destination!=null)currentLabel.setText(nav.destination.optString("name")+"\n"+nav.summary());
        keySummary.setText("高德地图 Key　"+(nav.hasKey()?"已配置（"+nav.maskedKey()+"）":"未配置"));
        keySummary.setTextColor(nav.hasKey()?0xff42c96f:0xffffa12e);keyStatus.setText(nav.keyStatus);
        verify.setEnabled(!nav.verifying&&!key.getText().toString().trim().isEmpty());key.setEnabled(!nav.verifying);
        remove.setEnabled(!nav.verifying);remove.setVisibility(nav.hasKey()?View.VISIBLE:View.GONE);
        search.setEnabled(nav.hasKey()&&!query.getText().toString().trim().isEmpty());
        status.setText(nav.message);status.setVisibility(nav.message.isEmpty()?View.GONE:View.VISIBLE);
        items.removeAllViews();
        boolean history=query.length()==0;
        JSONArray source=history?nav.recent:submitted?nav.results:new JSONArray();
        if(source.length()>0){
            heading(items,history?"最近目的地":"搜索结果（点击开始导航）");
            if(history)button(items,"清空",nav::clearRecent);
            for(int i=0;i<source.length();i++){
                JSONObject p=source.optJSONObject(i);if(p==null)continue;
                String address=p.optString("district"),street=p.optString("address");
                String name=p.optString("name")+(history?"":"　"+nav.distance(p));
                TextView row=label(items,name+"\n"+address+(street.isEmpty()?"":" · "+street));
                row.setTextColor(0xff39cfff);row.setPadding(0,activity.dp(9),0,activity.dp(9));
                row.setOnClickListener(v->nav.start(p));
            }
        }
        activity.syncNavigationTheme();
    }
}
