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
    private final LinearLayout page, current, items, keyBox, searchBox, ridingPrefs, carPrefs;
    private final Button openCar, phoneOnly;
    private final LinearLayout cruiseSource;
    private final TextView basemapInfo;
    private final EditText carDestination;
    private final Spinner modes, style, orientation;
    private final AlertDialog dialog;
    private final TextView currentLabel, status, keyStatus, keySummary;
    private final EditText query, city, key;
    private final TextView keyHelp;
    private final RadioButton amap, baidu;
    private final Button search, verify, remove;
    private final Runnable refresh=this::update;
    private boolean submitted;
    NavigationDialog(MainActivity activity) {
        this.activity=activity; nav=RideNavigation.get(activity);
        ScrollView scroll=new ScrollView(activity);
        page=column(); int pad=activity.dp(16);page.setPadding(pad,pad,pad,pad);scroll.addView(page);
        current=column();page.addView(current);heading(current,"当前骑行导航");
        currentLabel=label(current,"");button(current,"结束导航",nav::stop);
        carPrefs=column();page.addView(carPrefs);
        heading(carPrefs,"驾车目的地");
        carDestination=new EditText(activity);carDestination.setSingleLine(true);
        carDestination.setHint("输入地点名称或地址");carDestination.setText(activity.carMap.draft);
        carPrefs.addView(carDestination);carDestination.setImeOptions(EditorInfo.IME_ACTION_GO);
        openCar=button(carPrefs,"打开地图",this::share);
        phoneOnly=button(carPrefs,"仅在手机查看路线",()->activity.carMap.choose(carDestination.getText().toString(),true));
        carDestination.setOnEditorActionListener((v,action,event)->{
            if(action!=EditorInfo.IME_ACTION_GO)return false;
            if(!carDestination.getText().toString().trim().isEmpty())share();
            return true;
        });
        watch(carDestination,()->{activity.carMap.draft=carDestination.getText().toString();updateCarActions();});
        label(carPrefs,"留空可自由巡航。共享时左上角显示地图 App 的原始视角，可能包含通知。");
        button(carPrefs,"© OpenStreetMap contributors",()->activity.startActivity(new Intent(Intent.ACTION_VIEW,
            Uri.parse("https://www.openstreetmap.org/copyright"))));
        searchBox=column();page.addView(searchBox);
        heading(searchBox,"搜索目的地");
        query=new EditText(activity);query.setSingleLine(true);query.setHint("输入目的地名称，如 望京 SOHO");
        query.setImeOptions(EditorInfo.IME_ACTION_SEARCH);searchBox.addView(query);
        city=new EditText(activity);city.setSingleLine(true);city.setHint("搜索城市（留空搜附近）");searchBox.addView(city);
        search=button(searchBox,"搜索地点",this::search);
        query.setOnEditorActionListener((v,action,event)->{if(action!=EditorInfo.IME_ACTION_SEARCH)return false;search();return true;});
        status=label(searchBox,"");items=column();searchBox.addView(items);
        heading(page,"路线与显示偏好");
        label(page,"路线类型");modes=new Spinner(activity);
        modes.setAdapter(new ArrayAdapter<>(activity,android.R.layout.simple_spinner_dropdown_item,
            new String[]{"电动车骑行（推荐）","自行车骑行","汽车导航（免 Key）"}));
        page.addView(modes);modes.setSelection(nav.mode());
        label(page,"地图模式");
        style=new Spinner(activity);
        style.setAdapter(new ArrayAdapter<>(activity,android.R.layout.simple_spinner_dropdown_item,
                new String[]{"2D","3D","简易"}));
        page.addView(style);style.setSelection(nav.mapMode());
        style.setOnItemSelectedListener(selection(nav::setMapMode));
        label(page,"地图朝向");
        orientation=new Spinner(activity);
        orientation.setAdapter(new ArrayAdapter<>(activity,android.R.layout.simple_spinner_dropdown_item,
                new String[]{"北向上","行进方向朝上"}));
        page.addView(orientation);orientation.setSelection(nav.headingUp()?1:0);
        orientation.setOnItemSelectedListener(selection(i->nav.prefs.edit().putBoolean("nav.headingUp",i==1).apply()));
        ridingPrefs=column();page.addView(ridingPrefs);
        Switch streets=new Switch(activity);streets.setText("显示暗黑街道底图");streets.setChecked(nav.streets());ridingPrefs.addView(streets);
        streets.setOnCheckedChangeListener((v,on)->nav.streets(on));
        heading(page,"地图服务");
        RadioGroup providers=new RadioGroup(activity);providers.setOrientation(RadioGroup.HORIZONTAL);
        amap=new RadioButton(activity);baidu=new RadioButton(activity);
        amap.setText("高德地图");baidu.setText("百度地图");
        amap.setId(View.generateViewId());baidu.setId(View.generateViewId());
        providers.addView(amap);providers.addView(baidu);page.addView(providers);
        providers.check(nav.provider==NavigationProvider.BAIDU?baidu.getId():amap.getId());
        cruiseSource=column();page.addView(cruiseSource);label(cruiseSource,"巡航底图");
        Spinner basemap=new Spinner(activity);
        basemap.setAdapter(new ArrayAdapter<>(activity,android.R.layout.simple_spinner_dropdown_item,
                new String[]{"跟随所选地图","OpenStreetMap"}));
        cruiseSource.addView(basemap);basemap.setSelection(nav.followProvider()?0:1);
        basemapInfo=label(cruiseSource,"");
        basemap.setOnItemSelectedListener(selection(i->nav.followProvider(i==0)));
        keySummary=label(page,"");keySummary.setMinHeight(activity.dp(44));keySummary.setGravity(Gravity.CENTER_VERTICAL);
        keyBox=column();page.addView(keyBox);
        keySummary.setOnClickListener(v->keyBox.setVisibility(keyBox.getVisibility()==View.VISIBLE?View.GONE:View.VISIBLE));
        keyBox.setVisibility(nav.hasKey()?View.GONE:View.VISIBLE);
        key=new EditText(activity);key.setSingleLine(true);
        key.setInputType(InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_VARIATION_PASSWORD);keyBox.addView(key);
        CheckBox reveal=new CheckBox(activity);reveal.setText("显示 Key");keyBox.addView(reveal);
        reveal.setOnCheckedChangeListener((v,on)->{key.setTransformationMethod(on?null:android.text.method.PasswordTransformationMethod.getInstance());key.setSelection(key.length());});
        verify=button(keyBox,"保存并验证 Key",()->nav.verify(key.getText().toString(),()->{
            key.setText("");reveal.setChecked(false);
        }));
        keyStatus=label(keyBox,"");
        keyHelp=label(keyBox,"");
        button(keyBox,"打开地图开放平台控制台",()->activity.startActivity(new Intent(Intent.ACTION_VIEW,Uri.parse(nav.provider.console))));
        remove=button(keyBox,"移除已保存的 Key",()->new AlertDialog.Builder(activity).setMessage("移除已保存的 Key 并结束当前导航？")
                .setPositiveButton("移除",(d,i)->nav.removeKey()).setNegativeButton("取消",null).show());
        providers.setOnCheckedChangeListener((group,id)->{
            nav.select(id==baidu.getId()?NavigationProvider.BAIDU:NavigationProvider.AMAP);
            key.setText("");query.setText("");city.setText("");reveal.setChecked(false);
            keyBox.setVisibility(nav.hasKey()?View.GONE:View.VISIBLE);
            if(nav.hasKey())activity.startNavigationLocation();
            update();
        });
        watch(city,()->{submitted=false;nav.search("");});
        watch(query,()->{submitted=false;nav.search("");});
        watch(key,()->verify.setEnabled(!nav.verifying&&!key.getText().toString().trim().isEmpty()));
        dialog=new AlertDialog.Builder(activity).setTitle("导航").setView(scroll).setPositiveButton("完成",null).create();
        modes.setOnItemSelectedListener(selection(i->{
            if(nav.mode()==i)return;
            if(activity.carMap.busy())activity.carMap.choose();
            nav.setMode(i);
            if(nav.car()||nav.hasKey())activity.startNavigationLocation();
            keyBox.setVisibility(!nav.car()&&!nav.hasKey()?View.VISIBLE:View.GONE);update();
        }));
        nav.changed=refresh; update();
        dialog.setOnDismissListener(d->{if(nav.changed==refresh)nav.changed=null;activity.syncNavigationTheme();});
        dialog.show();dialog.getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN);

    }
    private void share(){ activity.carMap.choose(carDestination.getText().toString(),false); dialog.dismiss(); }
    private void updateCarActions(){
        boolean busy=activity.carMap.busy(), empty=carDestination.getText().toString().trim().isEmpty();
        carDestination.setEnabled(!busy);
        openCar.setText(busy?"取消地图共享":empty?"共享"+nav.provider.label+"地图到仪表":"规划驾车路线并投屏");
        phoneOnly.setText(empty?"仅在手机打开地图":"仅在手机查看路线");
        phoneOnly.setVisibility(busy?View.GONE:View.VISIBLE);
    }
    private interface Selection {void pick(int index);}
    private AdapterView.OnItemSelectedListener selection(Selection changed){
        return new AdapterView.OnItemSelectedListener(){
            public void onNothingSelected(AdapterView<?> parent){}
            public void onItemSelected(AdapterView<?> parent,View view,int index,long id){changed.pick(index);}
        };
    }
    private void search(){
        if(!search.isEnabled())return;
        submitted=true;nav.search(query.getText().toString().trim(),city.getText().toString().trim());update();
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
        boolean car=nav.car();
        dialog.setTitle(nav.provider.label+(car?"汽车导航":"骑行导航"));
        modes.setEnabled(!nav.verifying);
        carPrefs.setVisibility(car?View.VISIBLE:View.GONE);ridingPrefs.setVisibility(car?View.GONE:View.VISIBLE);
        cruiseSource.setVisibility(car?View.VISIBLE:View.GONE);
        basemapInfo.setText("当前巡航底图 · "+nav.basemapDescription() + (nav.followProvider() ? "。网页使用自身视角，共享时可在手机地图 App 设置 2D / 3D 和朝向。" : ""));
        searchBox.setVisibility(car?View.GONE:View.VISIBLE);
        keySummary.setVisibility(car?View.GONE:View.VISIBLE);
        if(car)keyBox.setVisibility(View.GONE);
        boolean appView = car && nav.followProvider();
        style.setEnabled(!appView);
        orientation.setEnabled(!appView);
        updateCarActions();
        current.setVisibility(nav.destination==null?View.GONE:View.VISIBLE);
        if(nav.destination!=null)currentLabel.setText(nav.destination.optString("name")+"\n"+nav.summary());
        NavigationProvider source=nav.provider;
        boolean isBaidu=source==NavigationProvider.BAIDU;
        city.setVisibility(isBaidu?View.VISIBLE:View.GONE);
        amap.setEnabled(!nav.verifying&&!activity.carMap.busy());baidu.setEnabled(amap.isEnabled());
        key.setHint("粘贴您的"+source.label+"地图 "+source.credential);
        verify.setText("保存并验证 "+source.credential);
        keyHelp.setText(isBaidu ? "在百度地图开放平台创建「服务端」应用，启用地点检索、骑行路线规划和静态图。填写可从手机直接请求的 AK。"
                : "在高德开放平台创建应用，选择「Web 服务」类型的 Key，再粘贴到上方验证。");
        keySummary.setText(source.label+"地图 "+source.credential+"　"+(nav.hasKey()?"已配置（"+nav.maskedKey()+"）":"未配置"));
        keySummary.setTextColor(nav.hasKey()?0xff42c96f:0xffffa12e);keyStatus.setText(nav.keyStatus);
        verify.setEnabled(!nav.verifying&&!key.getText().toString().trim().isEmpty());key.setEnabled(!nav.verifying);
        remove.setEnabled(!nav.verifying);remove.setVisibility(nav.hasKey()?View.VISIBLE:View.GONE);
        search.setEnabled(nav.hasKey()&&!query.getText().toString().trim().isEmpty());
        status.setText(nav.message);status.setVisibility(nav.message.isEmpty()?View.GONE:View.VISIBLE);
        items.removeAllViews();
        boolean history=query.length()==0;
        JSONArray entries=history?nav.recent:submitted?nav.results:new JSONArray();
        if(entries.length()>0){
            heading(items,history?"最近目的地":"搜索结果（点击开始导航）");
            if(history)button(items,"清空",nav::clearRecent);
            for(int i=0;i<entries.length();i++){
                JSONObject p=entries.optJSONObject(i);if(p==null)continue;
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
