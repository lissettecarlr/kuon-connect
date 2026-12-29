package com.kuon.connect;

import android.app.Activity;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Typeface;
import android.net.VpnService;
import android.os.Bundle;
import android.text.InputType;
import android.view.ViewGroup;
import android.widget.*;
import java.net.URI;

public final class MainActivity extends Activity {
    private LinearLayout form;
    private EditText address, user, password;
    private TextView status;
    private Button connect;
    private SharedPreferences profiles;
    private final Runnable refresh = new Runnable() {
        public void run() {
            boolean active = Tunnel.active;
            connect.setText(active ? "断开" : "连接");
            address.setEnabled(!active);
            user.setEnabled(!active);
            password.setEnabled(!active);
            status.setText(Tunnel.message);
            status.postDelayed(this, 350);
        }
    };

    private int dp(int n) { return Math.round(n * getResources().getDisplayMetrics().density); }

    private EditText field(String hint, int type, String value) {
        EditText input = new EditText(this);
        input.setSingleLine(true);
        input.setHint(hint);
        input.setInputType(InputType.TYPE_CLASS_TEXT | type);
        input.setText(value);
        input.setMinHeight(dp(56));
        form.addView(input);
        return input;
    }

    @Override public void onCreate(Bundle saved) {
        super.onCreate(saved);
        profiles = getSharedPreferences("profile", MODE_PRIVATE);
        ScrollView scroll = new ScrollView(this);
        form = new LinearLayout(this);
        form.setOrientation(LinearLayout.VERTICAL);
        form.setPadding(dp(26), dp(76), dp(26), dp(48));
        scroll.addView(form, ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        setContentView(scroll);
        TextView title = new TextView(this);
        title.setText("Kuon Connect");
        title.setTextColor(0xff135eec);
        title.setTextSize(28);
        title.setTypeface(Typeface.DEFAULT_BOLD);
        title.setPadding(0, 0, 0, dp(24));
        form.addView(title);
        address = field("HTTPS 服务器地址", InputType.TYPE_TEXT_VARIATION_URI, profiles.getString("server", ""));
        user = field("用户名", InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS, profiles.getString("user", ""));
        password = field("密码", InputType.TYPE_TEXT_VARIATION_PASSWORD, "");
        password.setSaveEnabled(false);
        password.setImportantForAutofill(EditText.IMPORTANT_FOR_AUTOFILL_NO);
        status = new TextView(this);
        status.setPadding(0, dp(16), 0, dp(16));
        form.addView(status);
        connect = new Button(this);
        connect.setBackgroundColor(0xff135eec);
        connect.setTextColor(0xffffffff);
        connect.setOnClickListener(v -> {
            if (Tunnel.active) {
                Tunnel.disconnect();
                return;
            }
            Intent permission = VpnService.prepare(this);
            if (permission == null) startTunnel();
            else startActivityForResult(permission, 1);
        });
        form.addView(connect);
    }

    @Override protected void onResume() { super.onResume(); refresh.run(); }
    @Override protected void onPause() { status.removeCallbacks(refresh); super.onPause(); }
    @Override protected void onActivityResult(int request, int result, Intent data) {
        super.onActivityResult(request, result, data);
        if (request == 1 && result == RESULT_OK) startTunnel();
        else Tunnel.message = "未获得 VPN 权限";
    }

    private void startTunnel() {
        String server = address.getText().toString().trim();
        if (!server.contains("://")) server = "https://" + server;
        String name = user.getText().toString().trim();
        String secret = password.getText().toString();
        try {
            URI url = URI.create(server);
            if (!"https".equals(url.getScheme()) || url.getHost() == null || url.getUserInfo() != null ||
                url.getQuery() != null || url.getFragment() != null || url.getPort() == 0 ||
                url.getPort() > 65535 || name.isEmpty() || secret.isEmpty()) throw new IllegalArgumentException();
            profiles.edit().putString("server", server).putString("user", name).apply();
            password.setText("");
            Tunnel.start(this, url, name, secret);
        } catch (IllegalArgumentException e) {
            Tunnel.message = "请检查 HTTPS 地址、用户名和密码。";
        }
    }
}
