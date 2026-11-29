package app.ninebot.dash;

import android.app.*;
import android.content.Context;
import android.text.*;
import android.view.*;
import android.widget.*;
import org.json.*;

final class NavigationDialog {
    private final MainActivity activity;
    private final RideNavigation nav;
    private final LinearLayout body,items;
    private final TextView status;
    private final EditText query;
    private final Button stop;
    private final Runnable refresh=this::update;
    NavigationDialog(MainActivity activity) {
        this.activity=activity;nav=RideNavigation.get(activity);
        ScrollView scroll=new ScrollView(activity);body=new LinearLayout(activity);body.setOrientation(LinearLayout.VERTICAL);
        int inset=activity.dp(16);body.setPadding(inset,inset,inset,inset);scroll.addView(body);
        EditText key=new EditText(activity);key.setSingleLine();key.setInputType(InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_VARIATION_PASSWORD);
        key.setHint(nav.hasKey()?"已保存 · 输入新 Key 可替换":"高德 Web 服务 Key");body.addView(key);
        addButton(body,"保存 Key",()->{nav.save(key.getText().toString());key.setText("");if(nav.hasKey())key.setHint("已保存 · 输入新 Key 可替换");});
        RadioGroup mode=new RadioGroup(activity);mode.setOrientation(RadioGroup.HORIZONTAL);
        RadioButton electric=new RadioButton(activity),bike=new RadioButton(activity);electric.setText("电动车");bike.setText("自行车");
        electric.setId(View.generateViewId());bike.setId(View.generateViewId());mode.addView(electric);mode.addView(bike);body.addView(mode);
        mode.check(nav.prefs.getBoolean("nav.bike",false)?bike.getId():electric.getId());
        mode.setOnCheckedChangeListener((g,id)->nav.prefs.edit().putBoolean("nav.bike",id==bike.getId()).apply());
        Switch simple=new Switch(activity);simple.setText("简易导航 · 大箭头");simple.setChecked(nav.simple());simple.setOnCheckedChangeListener((v,on)->nav.simple(on));body.addView(simple);
        query=new EditText(activity);query.setSingleLine();query.setHint("搜索地点或街道");body.addView(query);
        status=new TextView(activity);body.addView(status);items=new LinearLayout(activity);items.setOrientation(LinearLayout.VERTICAL);body.addView(items);
        stop=addButton(body,"结束导航",nav::stop);
        query.addTextChangedListener(new TextWatcher(){
            public void beforeTextChanged(CharSequence s,int start,int count,int after){}
            public void onTextChanged(CharSequence s,int start,int before,int count){nav.search(s.toString());update();}
            public void afterTextChanged(Editable e){}
        });
        AlertDialog dialog=new AlertDialog.Builder(activity).setTitle("高德骑行导航").setView(scroll).setPositiveButton("完成",null).create();
        nav.changed=refresh;update();
        dialog.setOnDismissListener(d->{if(nav.changed==refresh)nav.changed=null;activity.syncNavigationTheme();});
        dialog.show();dialog.getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN);
    }
    private Button addButton(LinearLayout parent,String label,Runnable action){
        Button b=new Button(activity);b.setText(label);b.setOnClickListener(v->action.run());parent.addView(b);return b;
    }
    private void update(){
        if(activity.isDestroyed())return;
        String current=nav.destination==null?"":"导航至 "+nav.destination.optString("name");
        status.setText(nav.message.isEmpty()?current:nav.message);
        stop.setVisibility(nav.destination==null?View.GONE:View.VISIBLE);
        items.removeAllViews();JSONArray source=query.length()==0?nav.recent:nav.results;
        for(int i=0;i<source.length();i++){JSONObject p=source.optJSONObject(i);if(p!=null)
            addButton(items,p.optString("name")+"  "+p.optString("district"),()->nav.start(p));}
        activity.syncNavigationTheme();
    }
}
