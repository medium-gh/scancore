package com.mediumdev.scancore;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.graphics.Color;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.ViewGroup;
import android.view.WindowManager;
import android.webkit.CookieManager;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;

// Google's sign-in for YouTube Music on a phone (src/app/YtmSignIn.cpp). The
// session goes to SCANCORE alone, never to extensions (BrowserCheck shares
// what it gets), and leaves nothing in the web view's cookies: a session used
// in two places is soon signed out in one.
public final class SignIn extends Activity {
    private final Handler main = new Handler(Looper.getMainLooper());
    private WebView web;
    private boolean told;

    // What the page says of itself and its cookies; both empty when closed.
    static native void nativeDone(String page, String cookies);

    public static void start(Context context, String url, String home, String script, String title, String close) {
        Intent intent = new Intent(context, SignIn.class)
            .putExtra("url", url)
            .putExtra("home", home)
            .putExtra("script", script)
            .putExtra("title", title)
            .putExtra("close", close);
        if (!(context instanceof Activity)) intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        context.startActivity(intent);
    }

    private int dp(float value) {
        return Math.round(TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, value, getResources().getDisplayMetrics()));
    }

    @SuppressLint("SetJavaScriptEnabled")
    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        // A password is typed here: not in screenshots or the recent apps.
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        Intent intent = getIntent();

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(Color.rgb(10, 10, 10));
        root.setFitsSystemWindows(true);
        LinearLayout bar = new LinearLayout(this);
        bar.setGravity(Gravity.CENTER_VERTICAL);
        bar.setPadding(dp(16), dp(8), dp(8), dp(8));
        bar.setBackgroundColor(Color.rgb(20, 20, 20));
        TextView title = new TextView(this);
        title.setText(intent.getStringExtra("title"));
        title.setTextColor(Color.rgb(230, 230, 230));
        title.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16);
        bar.addView(title, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        Button close = new Button(this);
        close.setText(intent.getStringExtra("close"));
        close.setAllCaps(false);
        close.setOnClickListener(v -> finish());
        bar.addView(close, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        root.addView(bar, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        web = new WebView(this);
        WebSettings settings = web.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        CookieManager.getInstance().setAcceptCookie(true);
        CookieManager.getInstance().setAcceptThirdPartyCookies(web, true);
        web.setWebViewClient(new WebViewClient() {
            @Override
            public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                return request.isForMainFrame() && !"https".equals(request.getUrl().getScheme());
            }
        });
        root.addView(web, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));
        setContentView(root);
        if (state == null) web.loadUrl(intent.getStringExtra("url"));
        else web.restoreState(state);
        main.postDelayed(this::look, 400);
    }

    // Back on the site it is for and signed in: its ids come a moment after
    // the page.
    private void look() {
        if (told || web == null || isFinishing()) return;
        String home = getIntent().getStringExtra("home"), at = web.getUrl();
        String host = at == null ? null : Uri.parse(at).getHost();
        if (host == null || !at.startsWith("https://") || !host.equals(Uri.parse(home).getHost())) {
            main.postDelayed(this::look, 400);
            return;
        }
        web.evaluateJavascript(getIntent().getStringExtra("script"), page -> {
            if (told || web == null) return;
            String cookies = CookieManager.getInstance().getCookie(home);
            boolean in = page != null && page.contains("\\\"in\\\":true") && !page.contains("\\\"id\\\":\\\"\\\"");
            if (in && cookies != null && cookies.contains("SAPISID=")) {
                tell(page, cookies);
                finish();
            } else {
                main.postDelayed(this::look, 400);
            }
        });
    }

    private void tell(String page, String cookies) {
        if (told) return;
        told = true;
        forget();
        nativeDone(page, cookies);
    }

    // The web view's own copy of the session goes.
    private static void forget() {
        CookieManager all = CookieManager.getInstance();
        for (String site : new String[] {"youtube.com", "google.com"})
            for (String host : new String[] {"music.", "www.", "accounts.", ""}) {
                String url = "https://" + host + site + "/", header = all.getCookie(url);
                if (header == null) continue;
                for (String part : header.split(";")) {
                    String name = part.trim().split("=", 2)[0];
                    if (name.isEmpty()) continue;
                    all.setCookie(url, name + "=; Max-Age=0; Path=/; Secure");
                    all.setCookie(url, name + "=; Max-Age=0; Path=/; Secure; Domain=." + site);
                }
            }
        all.flush();
    }

    @Override
    protected void onSaveInstanceState(Bundle state) {
        super.onSaveInstanceState(state);
        if (web != null) web.saveState(state);
    }

    @Override
    @SuppressWarnings("deprecation")
    public void onBackPressed() {
        if (web != null && web.canGoBack()) web.goBack();
        else finish();
    }

    @Override
    public void finish() {
        tell("", "");
        super.finish();
    }

    @Override
    protected void onDestroy() {
        main.removeCallbacksAndMessages(null);
        if (isFinishing()) tell("", "");
        if (web != null) {
            web.stopLoading();
            web.destroy();
            web = null;
        }
        super.onDestroy();
    }
}
