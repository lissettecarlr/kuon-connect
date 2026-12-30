package com.kuon.connect;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.SharedPreferences;
import android.content.pm.PackageInfo;
import android.content.res.ColorStateList;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.VpnService;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.text.InputType;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowManager;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputMethodManager;
import android.widget.*;
import java.net.URI;
import java.text.DateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.Iterator;
import java.util.Locale;
import org.json.JSONObject;
import static com.kuon.connect.ConnectionState.Phase;
import static com.kuon.connect.ConnectionState.Reason;

public final class MainActivity extends Activity {
    private static final String PROJECT_URL="https://github.com/lissettecarlr/kuon-connect";
    private static final int BLUE=0xff1559dd, INK=0xff122745, MUTED=0xff526984,
        SURFACE=0xfff4f7fc, BORDER=0xffd8e1ef;
    private enum Step { SERVER, USER, VPN }
    private Step step=Step.SERVER;
    private boolean settings, english;
    private int section;
    private String server="", account="";
    private URI endpoint;
    private SharedPreferences profiles, preferences;
    private Credentials credentials;
    private EditText input;
    private TextView duration, error;
    private CheckBox remember;
    private LinearLayout content;
    private ConnectionState rendered;
    private long lastSecond=-1;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final Runnable refresh = new Runnable() {
        @Override public void run() {
            ConnectionState current=Tunnel.snapshot();
            if(current!=rendered) {
                if(current.active() || current.phase==Phase.ERROR) {
                    step=Step.VPN;
                    server=current.server;
                    account=current.user;
                } else if(step==Step.VPN) {
                    step=Step.SERVER;
                }
                if(!settings || section==2) render();
                else rendered=current;
            }
            if(duration!=null && current.phase==Phase.ONLINE) {
                long seconds=Math.max(0,(SystemClock.elapsedRealtime()-current.connectedAt)/1000);
                if(seconds!=lastSecond) {
                    duration.setText(String.format(Locale.ROOT,"%02d:%02d:%02d",seconds/3600,seconds/60%60,seconds%60));
                    lastSecond=seconds;
                }
            }
            handler.postDelayed(this,400);
        }
    };

    private int dp(float value) { return Math.round(value*getResources().getDisplayMetrics().density); }
    private String t(String zh,String en) { return english?en:zh; }

    @Override public void onCreate(Bundle saved) {
        super.onCreate(saved);
        profiles=getSharedPreferences("profile",MODE_PRIVATE);
        preferences=getSharedPreferences("preferences",MODE_PRIVATE);
        credentials=new Credentials(this);
        english=preferences.getBoolean("english",false);
        server=profiles.getString("server","");
        account=profiles.getString("user","");
        if(saved!=null) {
            server=saved.getString("server",server);
            account=saved.getString("account",account);
            step=Step.valueOf(saved.getString("step",Step.SERVER.name()));
            settings=saved.getBoolean("settings");
            section=saved.getInt("section");
        }
        getWindow().setStatusBarColor(SURFACE);
        getWindow().setNavigationBarColor(SURFACE);
        getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR);
        getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE |
                                     WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN);
        ConnectionState state=Tunnel.snapshot();
        if(state.active() || state.phase==Phase.ERROR) {
            step=Step.VPN;
            server=state.server;
            account=state.user;
        }
        render();
    }

    @Override protected void onResume() {
        super.onResume();
        handler.removeCallbacks(refresh);
        refresh.run();
    }

    @Override protected void onPause() {
        handler.removeCallbacks(refresh);
        super.onPause();
    }

    @Override protected void onSaveInstanceState(Bundle out) {
        stashInput();
        out.putString("server",server);
        out.putString("account",account);
        out.putString("step",step.name());
        out.putBoolean("settings",settings);
        out.putInt("section",section);
        super.onSaveInstanceState(out);
    }

    private void stashInput() {
        if(input==null || settings) return;
        if(step==Step.SERVER) server=input.getText().toString();
        else if(step==Step.USER) account=input.getText().toString();
    }

    private GradientDrawable rounded(int color,int stroke,int radius) {
        GradientDrawable bg=new GradientDrawable();
        bg.setColor(color);
        bg.setCornerRadius(dp(radius));
        if(stroke!=0) bg.setStroke(dp(1),stroke);
        return bg;
    }

    private TextView text(String value,int size,int color,boolean bold) {
        TextView v=new TextView(this);
        v.setText(value);
        v.setTextSize(size);
        v.setTextColor(color);
        if(bold) v.setTypeface(Typeface.DEFAULT,Typeface.BOLD);
        return v;
    }

    private LinearLayout column() {
        LinearLayout v=new LinearLayout(this);
        v.setOrientation(LinearLayout.VERTICAL);
        return v;
    }

    private void space(int height) { content.addView(new View(this),new LinearLayout.LayoutParams(1,dp(height))); }
    private void label(String value) { content.addView(text(value,14,INK,true)); space(8); }
    private void hint(String value) {
        TextView v=text(value,13,MUTED,false);
        v.setLineSpacing(dp(3),1f);
        content.addView(v);
    }
    private void showError(String value) {
        if(error==null) return;
        error.setText(value);
        error.setVisibility(value.isEmpty()?View.GONE:View.VISIBLE);
    }

    private TextView control(String title,boolean primary,View.OnClickListener listener) {
        TextView v=text(title,15,primary?Color.WHITE:BLUE,true);
        v.setGravity(Gravity.CENTER);
        v.setPadding(dp(12),dp(10),dp(12),dp(10));
        v.setMinHeight(dp(50));
        v.setBackground(rounded(primary?BLUE:Color.WHITE,primary?0:BORDER,12));
        v.setClickable(true);
        v.setFocusable(true);
        v.setOnClickListener(listener);
        return v;
    }

    private void action(String title,Runnable click) {
        content.addView(control(title,true,v->click.run()),
            new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT,dp(52)));
    }

    private void actions(String secondary,Runnable back,String main,Runnable click) {
        LinearLayout row=new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        LinearLayout.LayoutParams a=new LinearLayout.LayoutParams(0,dp(50),1);
        a.rightMargin=dp(10);
        row.addView(control(secondary,false,v->back.run()),a);
        row.addView(control(main,true,v->click.run()),new LinearLayout.LayoutParams(0,dp(50),2));
        content.addView(row);
    }

    private EditText field(String value,String placeholder,int type,boolean secret,Runnable submit) {
        EditText v=new EditText(this);
        v.setSingleLine(true);
        v.setTextSize(16);
        v.setTextColor(INK);
        v.setHintTextColor(MUTED);
        v.setHint(placeholder);
        v.setInputType(InputType.TYPE_CLASS_TEXT|type);
        v.setBackground(rounded(0xfff8faff,BORDER,12));
        v.setPadding(dp(15),0,dp(15),0);
        v.setImeOptions(EditorInfo.IME_ACTION_DONE);
        v.setText(value);
        if(secret) {
            v.setSaveEnabled(false);
            v.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO);
        }
        v.setOnEditorActionListener((view,actionId,event)->{
            if(actionId==EditorInfo.IME_ACTION_DONE){submit.run();return true;}
            return false;
        });
        content.addView(v,new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT,dp(54)));
        input=v;
        return v;
    }

    private void hideKeyboard() {
        View focus=getCurrentFocus();
        if(focus!=null) ((InputMethodManager)getSystemService(INPUT_METHOD_SERVICE))
            .hideSoftInputFromWindow(focus.getWindowToken(),0);
    }

    private String statusTitle(ConnectionState current) {
        if(step==Step.USER) return t("登录 VPN","VPN login");
        switch(current.phase) {
            case CONTACT: return t("正在连接","Connecting");
            case PASSWORD: return t("身份验证","Authentication");
            case AUTH: return t("正在验证","Authenticating");
            case TUNNEL: return t("正在建立隧道","Creating tunnel");
            case ONLINE: return t("已连接","Connected");
            case STOPPING: return t("正在断开","Disconnecting");
            case ERROR: return t("连接失败","Connection failed");
            default: return t("未连接","Disconnected");
        }
    }

    private View header(ConnectionState state,boolean expanded) {
        FrameLayout frame=new FrameLayout(this);
        boolean online=state.phase==Phase.ONLINE;
        GradientDrawable gradient=new GradientDrawable(GradientDrawable.Orientation.TL_BR,
            online?new int[]{0xff095562,0xff008b78}:new int[]{0xff122f70,0xff1765df});
        gradient.setCornerRadius(dp(expanded?0:18));
        frame.setBackground(gradient);
        frame.setClipToOutline(true);
        HeaderArt art=new HeaderArt(online,expanded);
        frame.addView(art,new FrameLayout.LayoutParams(-1,-1));
        TextView brand=text("Kuon Connect",expanded?23:17,Color.WHITE,true);
        FrameLayout.LayoutParams bp=new FrameLayout.LayoutParams(-2,-2,Gravity.TOP|Gravity.LEFT);
        bp.setMargins(dp(expanded?26:22),dp(expanded?26:20),dp(58),0);
        frame.addView(brand,bp);
        TextView status=text("●  "+statusTitle(state),expanded?29:26,Color.WHITE,true);
        status.setSingleLine(true);
        status.setEllipsize(TextUtils.TruncateAt.END);
        FrameLayout.LayoutParams sp=new FrameLayout.LayoutParams(-1,-2,Gravity.BOTTOM|Gravity.LEFT);
        sp.setMargins(dp(expanded?26:22),0,dp(expanded?16:94),dp(expanded?28:20));
        frame.addView(status,sp);
        TextView gear=text("⚙",27,Color.WHITE,true);
        gear.setGravity(Gravity.CENTER);
        gear.setContentDescription(t("设置","Settings"));
        gear.setBackground(rounded(0x22ffffff,0,24));
        FrameLayout.LayoutParams gp=new FrameLayout.LayoutParams(dp(42),dp(42),Gravity.TOP|Gravity.RIGHT);
        gp.setMargins(0,dp(12),dp(12),0);
        frame.addView(gear,gp);
        gear.setOnClickListener(v->{stashInput();hideKeyboard();settings=true;section=0;render();});
        return frame;
    }

    private final class HeaderArt extends View {
        private final boolean online, expanded;
        private final Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG);
        HeaderArt(boolean online,boolean expanded){super(MainActivity.this);this.online=online;this.expanded=expanded;setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);}
        @Override protected void onDraw(Canvas c) {
            float cx=expanded?getWidth()/2f:getWidth()-dp(89), cy=getHeight()/2f;
            float scale=expanded?Math.max(.8f,Math.min(1.8f,getHeight()/(float)dp(235))):1f;
            c.save();
            c.translate(cx,cy);c.scale(scale,scale);c.translate(-cx,-cy);
            paint.setStyle(Paint.Style.STROKE); paint.setStrokeWidth(dp(1)); paint.setColor(0x33ffffff);
            for(int r:new int[]{36,61,86,111}) c.drawCircle(cx,cy,dp(r),paint);
            paint.setStyle(Paint.Style.FILL); paint.setColor(0xff82d9df);
            c.drawCircle(cx-dp(43),cy-dp(43),dp(3),paint);
            c.drawCircle(cx+dp(36),cy+dp(24),dp(3),paint);
            Path shield=new Path();
            shield.moveTo(cx,cy-dp(20)); shield.lineTo(cx+dp(17),cy-dp(13));
            shield.lineTo(cx+dp(17),cy+dp(2)); shield.quadTo(cx+dp(15),cy+dp(13),cx,cy+dp(20));
            shield.quadTo(cx-dp(15),cy+dp(13),cx-dp(17),cy+dp(2));
            shield.lineTo(cx-dp(17),cy-dp(13)); shield.close();
            paint.setStyle(Paint.Style.STROKE);paint.setStrokeWidth(dp(3));paint.setColor(Color.WHITE);
            paint.setStrokeJoin(Paint.Join.ROUND);paint.setStrokeCap(Paint.Cap.ROUND);c.drawPath(shield,paint);
            if(online){
                Path check=new Path();check.moveTo(cx-dp(8),cy);check.lineTo(cx-dp(2),cy+dp(6));
                check.lineTo(cx+dp(9),cy-dp(7));c.drawPath(check,paint);
            }
            c.restore();
        }
    }

    private void render() {
        ConnectionState current=Tunnel.snapshot();
        rendered=current;
        input=null;duration=null;remember=null;error=null;lastSecond=-1;
        FrameLayout root=new FrameLayout(this);
        root.setBackgroundColor(SURFACE);
        root.setOnApplyWindowInsetsListener((v,insets)->{
            v.setPadding(insets.getSystemWindowInsetLeft(),insets.getSystemWindowInsetTop(),
                         insets.getSystemWindowInsetRight(),insets.getSystemWindowInsetBottom());
            return insets.consumeSystemWindowInsets();
        });
        int width=getResources().getConfiguration().screenWidthDp;
        int height=getResources().getConfiguration().screenHeightDp;
        // A few large tablets expose a medium-width logical viewport due to
        // manufacturer density settings, even though the physical panel is large.
        boolean tablet=getResources().getConfiguration().smallestScreenWidthDp>=520;
        boolean wide=width>=640 && width>height;
        if(wide && !settings) {
            // Landscape tablets get a fixed status panel and an independently
            // scrolling form. The soft keyboard cannot push the entire hero away.
            LinearLayout shell=new LinearLayout(this);
            shell.setOrientation(LinearLayout.HORIZONTAL);
            shell.setBackground(rounded(Color.WHITE,BORDER,22));
            shell.setClipToOutline(true);
            shell.setElevation(dp(3));
            FrameLayout.LayoutParams shellParams=new FrameLayout.LayoutParams(
                dp(Math.min(980,width-32)),-1,Gravity.CENTER);
            shellParams.setMargins(0,dp(18),0,dp(18));
            root.addView(shell,shellParams);
            shell.addView(header(current,true),new LinearLayout.LayoutParams(0,-1,42));
            ScrollView right=new ScrollView(this);
            right.setFillViewport(true);
            shell.addView(right,new LinearLayout.LayoutParams(0,-1,58));
            content=column();
            content.setGravity(Gravity.CENTER_VERTICAL);
            content.setPadding(dp(32),dp(26),dp(32),dp(26));
            right.addView(content,new ScrollView.LayoutParams(-1,-2));
            renderContent(current);
        } else if(!tablet && !settings) {
            // Portrait phones use the full screen with a responsive status
            // header and a separate, scrollable form. The header shrinks when
            // the IME reduces available height instead of hiding form controls.
            LinearLayout phone=column();
            phone.setBackgroundColor(Color.WHITE);
            root.addView(phone,new FrameLayout.LayoutParams(-1,-1));
            View hero=header(current,true);
            phone.addView(hero,new LinearLayout.LayoutParams(-1,dp(245)));
            ScrollView body=new ScrollView(this);
            body.setFillViewport(true);
            phone.addView(body,new LinearLayout.LayoutParams(-1,0,1));
            content=column();
            content.setGravity(Gravity.CENTER_VERTICAL);
            content.setPadding(dp(24),dp(22),dp(24),dp(30));
            body.addView(content,new ScrollView.LayoutParams(-1,-2));
            phone.addOnLayoutChangeListener((v,l,t,r,b,ol,ot,or,ob)->{
                int available=b-t;
                int desired=Math.max(dp(128),Math.min(dp(250),Math.round(available*.31f)));
                if(hero.getLayoutParams().height!=desired) {
                    hero.getLayoutParams().height=desired;
                    hero.requestLayout();
                }
            });
            renderContent(current);
        } else {
            ScrollView scroll=new ScrollView(this);
            scroll.setFillViewport(true);
            scroll.setClipToPadding(false);
            root.addView(scroll,new FrameLayout.LayoutParams(-1,-1));
            LinearLayout canvas=column();
            canvas.setGravity(Gravity.CENTER_HORIZONTAL|(tablet?Gravity.CENTER_VERTICAL:Gravity.TOP));
            if(!tablet) canvas.setBackgroundColor(Color.WHITE);
            int pad=tablet?24:0;
            canvas.setPadding(dp(pad),dp(tablet?18:0),dp(pad),dp(tablet?18:8));
            scroll.addView(canvas,new ScrollView.LayoutParams(-1,-2));
            LinearLayout card=column();
            card.setBackground(rounded(Color.WHITE,tablet?BORDER:0,tablet?22:0));
            if(tablet)card.setElevation(dp(2));
            int maxWidth=settings&&wide?920:640;
            int cardWidth=tablet?dp(Math.min(width-pad*2,maxWidth)):-1;
            canvas.addView(card,new LinearLayout.LayoutParams(cardWidth,-2));
            if(settings) renderSettings(card,current);
            else {
                card.addView(header(current,false),new LinearLayout.LayoutParams(-1,dp(tablet?156:166)));
                content=column();
                content.setPadding(dp(tablet?32:24),dp(24),dp(tablet?32:24),dp(25));
                card.addView(content);
                renderContent(current);
            }
        }
        root.setFocusableInTouchMode(true);
        setContentView(root);
        root.requestApplyInsets();
        root.requestFocus();
    }

    private void renderContent(ConnectionState current) {
        if(current.phase==Phase.ONLINE) renderOnline(current);
        else if(current.phase==Phase.PASSWORD) renderPassword(current);
        else if(current.phase==Phase.ERROR) renderFailure(current);
        else if(current.active()) renderWaiting(current);
        else if(step==Step.USER) renderUser();
        else renderServer();
        error=text("",13,0xffbd3636,false);
        error.setPadding(0,dp(8),0,0);
        error.setVisibility(View.GONE);
        content.addView(error);
    }

    private void renderServer() {
        step=Step.SERVER;
        label(t("VPN 服务器","VPN server"));
        field(server,t("输入域名或 HTTPS 地址","Enter a domain or HTTPS address"),
            InputType.TYPE_TEXT_VARIATION_URI,false,this::nextServer);
        if(history().length()>0) {
            TextView history=control(t("最近使用 ▾","Recent servers ▾"),false,v->showHistory());
            LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(-1,dp(44));p.topMargin=dp(9);
            content.addView(history,p);
        }
        space(12);hint(t("支持域名、IP 地址和自定义端口。","Supports domains, IP addresses and custom ports."));
        space(22);action(t("连接  →","Connect  →"),this::nextServer);
    }

    private void nextServer() {
        server=input.getText().toString();
        try { endpoint=ConnectionState.endpoint(server); }
        catch(IllegalArgumentException e) {showError(t("请输入有效的 HTTPS 地址。","Enter a valid HTTPS address."));return;}
        server=endpoint.toASCIIString();
        account=history().optString(server,server.equals(profiles.getString("server",""))?profiles.getString("user",""):"");
        hideKeyboard();step=Step.USER;render();
    }

    private JSONObject history() {
        try { return new JSONObject(profiles.getString("servers","{}")); }
        catch(Exception ignored){return new JSONObject();}
    }

    private void showHistory() {
        stashInput();
        JSONObject h=history();
        ArrayList<String> servers=new ArrayList<>();
        Iterator<String> iter=h.keys();while(iter.hasNext())servers.add(iter.next());
        String[] values=servers.toArray(new String[0]);
        new AlertDialog.Builder(this).setTitle(t("最近使用","Recent servers")).setItems(values,(d,which)->{
            server=values[which];account=h.optString(server,"");render();
        }).setNegativeButton(t("取消","Cancel"),null).show();
    }

    private void rememberProfile(String value,String name) {
        JSONObject h=history();
        try {h.remove(value);h.put(value,name);}catch(Exception ignored){}
        profiles.edit().putString("server",value).putString("user",name).putString("servers",h.toString()).apply();
    }

    private void renderUser() {
        hint(server);space(15);label(t("用户名","Username"));
        field(account,t("请输入用户名","Enter username"),InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS,false,this::nextUser);
        space(22);actions(t("返回","Back"),()->{hideKeyboard();step=Step.SERVER;render();},
            t("下一步  →","Next  →"),this::nextUser);
    }

    private void nextUser() {
        account=input.getText().toString().trim();
        if(account.isEmpty()||account.length()>512){showError(t("请输入有效的用户名。","Enter a valid username."));return;}
        try {endpoint=ConnectionState.endpoint(server);}
        catch(IllegalArgumentException e){step=Step.SERVER;render();return;}
        hideKeyboard();
        Intent permission=VpnService.prepare(this);
        if(permission==null) begin();
        else startActivityForResult(permission,1);
    }

    @Override protected void onActivityResult(int request,int result,Intent data) {
        super.onActivityResult(request,result,data);
        if(request==1){
            if(result==RESULT_OK) begin();
            else showError(t("未获得 VPN 权限。","VPN permission denied."));
        }
    }

    private void begin() {
        try {endpoint=ConnectionState.endpoint(server);}
        catch(IllegalArgumentException e){step=Step.SERVER;render();return;}
        rememberProfile(endpoint.toASCIIString(),account);
        step=Step.VPN;
        Tunnel.begin(this,endpoint,account);
        render();
    }

    private void renderPassword(ConnectionState current) {
        hint(current.user+"  ·  "+current.server);
        space(15);
        label(t("密码","Password"));
        boolean saved=credentials.contains(current.server,current.user);
        EditText pw=field("",saved?t("使用已保存的密码","Use saved password"):t("请输入密码","Enter password"),
            InputType.TYPE_TEXT_VARIATION_PASSWORD,true,this::submitPassword);
        content.removeView(pw);
        FrameLayout passwordBox=new FrameLayout(this);
        pw.setPadding(dp(15),0,dp(75),0);
        passwordBox.addView(pw,new FrameLayout.LayoutParams(-1,-1));
        TextView eye=text(t("显示","Show"),13,MUTED,true);
        eye.setGravity(Gravity.CENTER);
        eye.setContentDescription(t("显示密码","Show password"));
        eye.setOnClickListener(v->{
            boolean hidden=pw.getTransformationMethod() instanceof android.text.method.PasswordTransformationMethod;
            pw.setTransformationMethod(hidden?null:android.text.method.PasswordTransformationMethod.getInstance());
            pw.setSelection(pw.length());
            ((TextView)v).setText(hidden?t("隐藏","Hide"):t("显示","Show"));
            v.setContentDescription(hidden?t("隐藏密码","Hide password"):t("显示密码","Show password"));
        });
        FrameLayout.LayoutParams ep=new FrameLayout.LayoutParams(dp(70),-1,Gravity.RIGHT);
        passwordBox.addView(eye,ep);
        content.addView(passwordBox,new LinearLayout.LayoutParams(-1,dp(54)));
        remember=new CheckBox(this);
        remember.setText(t("记住密码","Remember password"));
        remember.setTextColor(INK);
        remember.setButtonTintList(new ColorStateList(new int[][]{
            new int[]{android.R.attr.state_checked},new int[]{}},new int[]{BLUE,MUTED}));
        remember.setChecked(saved);
        content.addView(remember);
        if(saved) {
            TextView forget=control(t("忘记密码","Forget password"),false,v->{
                if(credentials.forget(current.server,current.user)){remember.setChecked(false);pw.setHint(t("请输入密码","Enter password"));v.setVisibility(View.GONE);}
                else showError(t("无法删除凭据。","Could not delete credential."));
            });
            content.addView(forget,new LinearLayout.LayoutParams(-1,dp(40)));
        }
        space(12);actions(t("取消","Cancel"),this::cancel,t("连接","Connect"),this::submitPassword);
    }

    private void submitPassword() {
        ConnectionState current=Tunnel.snapshot();
        if(current.phase!=Phase.PASSWORD||input==null||remember==null)return;
        String password=input.getText().toString();
        boolean save=remember.isChecked();
        if(password.isEmpty()&&save)password=credentials.read(current.server,current.user);
        if(password==null||password.isEmpty()){
            showError(t("请输入密码。","Enter your password."));return;
        }
        if(!save&&!credentials.forget(current.server,current.user)){
            showError(t("无法删除已保存的密码。","Could not remove stored password."));return;
        }
        if(Tunnel.submit(password,save)){input.setText("");hideKeyboard();render();}
    }

    private void detail(String label,String value) {
        LinearLayout row=new LinearLayout(this);
        row.setGravity(Gravity.CENTER_VERTICAL);
        TextView l=text(label,13,MUTED,false);
        TextView val=text(value,14,INK,true);
        val.setEllipsize(TextUtils.TruncateAt.END);val.setMaxLines(2);
        row.addView(l,new LinearLayout.LayoutParams(0,-2,1));
        row.addView(val,new LinearLayout.LayoutParams(0,-2,2));
        content.addView(row,new LinearLayout.LayoutParams(-1,dp(38)));
    }

    private void renderOnline(ConnectionState current) {
        detail(t("服务器","Server"),current.server);
        detail(t("用户名","Username"),current.user);
        detail(t("分配 IP","Assigned IP"),current.address);
        LinearLayout row=new LinearLayout(this);row.setGravity(Gravity.CENTER_VERTICAL);
        row.addView(text(t("连接时长","Duration"),13,MUTED,false),new LinearLayout.LayoutParams(0,-2,1));
        duration=text("00:00:00",14,INK,true);
        row.addView(duration,new LinearLayout.LayoutParams(0,-2,2));content.addView(row,new LinearLayout.LayoutParams(-1,dp(38)));
        if(current.reason==Reason.STORAGE)hint(t("已连接，但密码保存失败。","Connected, but password storage failed."));
        space(17);action(t("断开连接","Disconnect"),this::cancel);
    }

    private void renderWaiting(ConnectionState current) {
        detail(t("服务器","Server"),current.server);
        detail(t("用户名","Username"),current.user);
        space(18);
        ProgressBar progress=new ProgressBar(this,null,android.R.attr.progressBarStyleHorizontal);
        progress.setIndeterminate(true);content.addView(progress,new LinearLayout.LayoutParams(-1,dp(4)));
        space(20);
        if(current.phase!=Phase.STOPPING)action(t("取消连接","Cancel"),this::cancel);
    }

    private String reason(Reason why) {
        switch(why){
            case CERTIFICATE:return t("证书验证失败或网关地址发生异常变化。","Certificate validation failed or the gateway origin changed.");
            case UNSUPPORTED:return t("服务器要求暂不支持的认证方式。","The gateway requires an unsupported authentication method.");
            case AUTH:return t("认证失败，请检查用户名和密码。","Authentication failed. Check username and password.");
            case ROUTES:return t("无法建立隧道或网关路由策略暂不支持。","Could not establish the tunnel or the gateway routes are unsupported.");
            case PERMISSION:return t("无法启动系统 VPN 服务。","Could not start the system VPN service.");
            case TIMEOUT:return t("密码输入超时。","Password entry timed out.");
            case INTERRUPTED:return t("VPN 连接已中断。","The VPN connection ended.");
            default:return t("无法连接网关，请检查地址与网络。","Could not reach the gateway. Check the address and network.");
        }
    }

    private void renderFailure(ConnectionState current) {
        detail(t("服务器","Server"),current.server);
        hint(reason(current.reason));space(20);
        action(t("返回连接页面","Back to connect"),()->{Tunnel.dismissError();step=Step.SERVER;render();});
    }

    private void cancel() {hideKeyboard();Tunnel.disconnect();render();}

    private void renderSettings(LinearLayout card,ConnectionState current) {
        LinearLayout toolbar=new LinearLayout(this);toolbar.setGravity(Gravity.CENTER_VERTICAL);toolbar.setPadding(dp(13),dp(9),dp(13),dp(9));
        TextView back=control("‹",false,v->{settings=false;render();});
        back.setContentDescription(t("返回","Back"));
        toolbar.addView(back,new LinearLayout.LayoutParams(dp(48),dp(44)));
        TextView title=text(t("设置","Settings"),20,INK,true);title.setPadding(dp(14),0,0,0);toolbar.addView(title);
        card.addView(toolbar);
        boolean tablet=getResources().getConfiguration().screenWidthDp>=600;
        LinearLayout settingsBody=new LinearLayout(this);
        settingsBody.setOrientation(tablet?LinearLayout.HORIZONTAL:LinearLayout.VERTICAL);
        card.addView(settingsBody);
        LinearLayout menu=new LinearLayout(this);
        menu.setOrientation(tablet?LinearLayout.VERTICAL:LinearLayout.HORIZONTAL);
        menu.setPadding(dp(10),dp(3),dp(10),dp(3));
        String[] titles={t("通用","General"),t("连接","Connection"),t("日志","Logs"),t("关于","About")};
        for(int i=0;i<titles.length;i++){
            final int selected=i;
            TextView item=control(titles[i],section==i,v->{section=selected;render();});
            LinearLayout.LayoutParams mp=tablet?new LinearLayout.LayoutParams(-1,dp(43)):
                new LinearLayout.LayoutParams(0,dp(43),1);
            mp.setMargins(dp(2),dp(2),dp(2),dp(2));menu.addView(item,mp);
        }
        settingsBody.addView(menu,tablet?new LinearLayout.LayoutParams(dp(148),-2):
            new LinearLayout.LayoutParams(-1,-2));
        content=column();content.setPadding(dp(22),dp(18),dp(22),dp(26));
        settingsBody.addView(content,tablet?new LinearLayout.LayoutParams(0,-2,1):
            new LinearLayout.LayoutParams(-1,-2));
        if(section==0){
            label(t("界面语言","Language"));
            content.addView(control("简体中文",!english,v->{english=false;preferences.edit().putBoolean("english",false).apply();render();}),
                new LinearLayout.LayoutParams(-1,dp(46)));
            space(8);
            content.addView(control("English",english,v->{english=true;preferences.edit().putBoolean("english",true).apply();render();}),
                new LinearLayout.LayoutParams(-1,dp(46)));
            space(18);hint(t("密码可在身份验证页面选择记住，并由 Android Keystore 加密保存。","Password storage is optional during authentication and protected by Android Keystore."));
        }else if(section==1){
            label(t("连接恢复","Connection recovery"));
            hint(t("网络短暂中断时，客户端会尝试恢复原会话。","The client tries to restore the existing session during brief network interruptions."));
            space(14);
            int timeout=preferences.getInt("reconnect_timeout",120);
            label(t("会话恢复超时时间","Session recovery timeout"));
            action(timeout+" s",()->new AlertDialog.Builder(this).setTitle(t("会话恢复超时时间","Session recovery timeout"))
                .setItems(new String[]{"30 s","60 s","120 s"},(d,i)->{preferences.edit().putInt("reconnect_timeout",new int[]{30,60,120}[i]).apply();render();}).show());
        }else if(section==2){
            label(t("本次运行连接事件","Connection events this run"));
            for(Tunnel.Event event:Tunnel.events()){
                TextView line=text(DateFormat.getTimeInstance(DateFormat.MEDIUM).format(new Date(event.at))+"  "+event.phase.name()+
                    (event.reason==Reason.NONE?"":"  ·  "+reason(event.reason)),12,MUTED,false);
                line.setPadding(0,dp(5),0,dp(5));content.addView(line);
            }
            space(12);action(t("清空事件","Clear events"),()->{Tunnel.clearEvents();render();});
        }else{
            ImageView logo=new ImageView(this);logo.setImageResource(getApplicationInfo().icon);
            LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(dp(64),dp(64));lp.gravity=Gravity.CENTER_HORIZONTAL;content.addView(logo,lp);
            space(12);TextView app=text("Kuon Connect",22,INK,true);app.setGravity(Gravity.CENTER);content.addView(app);
            String version="";
            try{PackageInfo info=getPackageManager().getPackageInfo(getPackageName(),0);version=info.versionName;}catch(Exception ignored){}
            TextView ver=text(t("版本 ","Version ")+version,14,MUTED,false);ver.setGravity(Gravity.CENTER);content.addView(ver);
            space(15);hint(t("基于 OpenConnect 的 VPN 客户端","VPN client powered by OpenConnect"));
            space(14);label(t("GitHub 项目","GitHub project"));
            TextView link=control(PROJECT_URL,false,v->{
                try {
                    startActivity(new Intent(Intent.ACTION_VIEW,Uri.parse(PROJECT_URL)));
                } catch (RuntimeException e) {
                    ClipboardManager clipboard=(ClipboardManager)getSystemService(CLIPBOARD_SERVICE);
                    clipboard.setPrimaryClip(ClipData.newPlainText("Kuon Connect GitHub",PROJECT_URL));
                    Toast.makeText(this,t("项目地址已复制","Project address copied"),Toast.LENGTH_SHORT).show();
                }
            });
            link.setTextSize(13);
            content.addView(link,new LinearLayout.LayoutParams(-1,-2));
        }
    }

    @Override public void onBackPressed() {
        if(settings){settings=false;render();}
        else if(step==Step.USER){hideKeyboard();step=Step.SERVER;render();}
        else if(Tunnel.snapshot().phase==Phase.ERROR){Tunnel.dismissError();step=Step.SERVER;render();}
        else super.onBackPressed();
    }
}
