package com.tiobatata.tv.fresh;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.app.AlertDialog;
import android.content.DialogInterface;
import android.graphics.Color;
import android.net.http.SslError;
import android.os.Bundle;
import android.view.KeyEvent;
import android.view.View;
import android.view.WindowManager;
import android.webkit.SslErrorHandler;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.CheckBox;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;
import java.net.URI;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;

/** Replacement Android TV host for the existing Tio Batata pairing page and web player. */
public final class MainActivity extends Activity {
    static final String PREFS = "tio_tv_fresh_options";
    static final String PREF_AUTO_START = "auto_start_after_boot";
    private static final String PLAYER_URL = "https://tio-batata-cardapio.netlify.app/tv-screen.html?terminal=d73d2010-5280-4967-8862-de74f028acc3&loja=tio-batata";
    private static final String PAIR_URL = "https://tio-batata-cardapio.netlify.app/tv-pair.html";
    private static final String HOST = "tio-batata-cardapio.netlify.app";
    private static final String STORE_SLUG = "tio-batata";
    private WebView webView;
    private TextView status;
    private String trustedUrl = PLAYER_URL;
    private boolean pairFlow = false;

    @SuppressLint("SetJavaScriptEnabled")
    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        enterImmersive();
        trustedUrl = getPreferences(MODE_PRIVATE).getString("trusted_player_url", PLAYER_URL);
        if (!isTrustedPlayerUrl(trustedUrl)) trustedUrl = PLAYER_URL;

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(Color.BLACK);
        status = new TextView(this);
        status.setTextColor(Color.WHITE);
        status.setTextSize(18);
        status.setPadding(24, 12, 24, 12);
        status.setVisibility(View.GONE);
        webView = new WebView(this);
        webView.setBackgroundColor(Color.BLACK);
        WebSettings settings = webView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);
        settings.setJavaScriptCanOpenWindowsAutomatically(false);
        settings.setSupportMultipleWindows(false);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        settings.setMediaPlaybackRequiresUserGesture(false);
        webView.setFocusable(true);
        webView.setFocusableInTouchMode(true);
        webView.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                String url = request.getUrl().toString();
                if (request.isForMainFrame()) return !isAllowedMainFrame(url);
                return !isAllowedMedia(url);
            }
            @Override public void onPageStarted(WebView view, String url, android.graphics.Bitmap icon) {
                status.setVisibility(View.VISIBLE);
                status.setText("Conectando à TV…");
            }
            @Override public void onPageFinished(WebView view, String url) {
                if (isTrustedPlayerUrl(url)) {
                    trustedUrl = url;
                    pairFlow = false;
                    getPreferences(MODE_PRIVATE).edit().putString("trusted_player_url", url).apply();
                }
                status.setVisibility(View.GONE);
                view.requestFocus();
            }
            @Override public void onReceivedSslError(WebView view, SslErrorHandler handler, SslError error) {
                handler.cancel();
                showStatus("Não foi possível validar a conexão segura. Verifique a internet e tente novamente.");
            }
            @Override public void onReceivedError(WebView view, WebResourceRequest request, android.webkit.WebResourceError error) {
                if (request.isForMainFrame()) showStatus("Player indisponível. Pressione MENU para opções e tente novamente.");
            }
            @Override public void onReceivedHttpError(WebView view, WebResourceRequest request, android.webkit.WebResourceResponse response) {
                if (request.isForMainFrame() && response.getStatusCode() >= 400)
                    showStatus("O player respondeu HTTP " + response.getStatusCode() + ". Pressione MENU para tentar novamente.");
            }
        });
        root.addView(status, new LinearLayout.LayoutParams(-1, -2));
        root.addView(webView, new LinearLayout.LayoutParams(-1, 0, 1));
        setContentView(root);
        webView.loadUrl(trustedUrl);
        webView.requestFocus();
    }

    private boolean isAllowedMainFrame(String raw) {
        try {
            URI u = new URI(raw);
            if (!"https".equalsIgnoreCase(u.getScheme()) || !HOST.equalsIgnoreCase(u.getHost()) || (u.getPort() != -1 && u.getPort() != 443) || u.getRawUserInfo() != null || u.getRawFragment() != null) return false;
            String path = u.getRawPath();
            if ("/tv-pair.html".equals(path) || "/tv-screen.html".equals(path)) return true;
            return false;
        } catch (Exception ignored) { return false; }
    }

    private boolean isAllowedMedia(String raw) {
        try {
            URI u = new URI(raw);
            String host = u.getHost();
            return "https".equalsIgnoreCase(u.getScheme()) && (u.getPort() == -1 || u.getPort() == 443) && u.getRawUserInfo() == null &&
                    (HOST.equalsIgnoreCase(host) || "youtube-nocookie.com".equalsIgnoreCase(host) || "www.youtube-nocookie.com".equalsIgnoreCase(host) || "www.tiktok.com".equalsIgnoreCase(host) || "www.canva.com".equalsIgnoreCase(host));
        } catch (Exception ignored) { return false; }
    }

    private boolean isTrustedPlayerUrl(String raw) {
        if (raw == null || !raw.startsWith("https://" + HOST + "/tv-screen.html?")) return false;
        try {
            URI u = new URI(raw);
            if (!"https".equalsIgnoreCase(u.getScheme()) || !HOST.equalsIgnoreCase(u.getHost()) || !"/tv-screen.html".equals(u.getRawPath()) || u.getRawFragment() != null) return false;
            String terminal = null, store = null;
            for (String part : u.getRawQuery().split("&")) {
                String[] kv = part.split("=", 2);
                String key = URLDecoder.decode(kv[0], StandardCharsets.UTF_8.name());
                String value = kv.length > 1 ? URLDecoder.decode(kv[1], StandardCharsets.UTF_8.name()) : "";
                if ("terminal".equals(key) && terminal == null) terminal = value;
                else if ("loja".equals(key) && store == null) store = value;
                else return false;
            }
            return terminal != null && terminal.matches("(?i)^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$") && STORE_SLUG.equals(store);
        } catch (Exception ignored) { return false; }
    }

    private void showStatus(String text) {
        status.setText(text);
        status.setVisibility(View.VISIBLE);
    }

    private void enterImmersive() {
        getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION |
                View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_LAYOUT_STABLE);
    }
    @Override public void onWindowFocusChanged(boolean hasFocus) { super.onWindowFocusChanged(hasFocus); if (hasFocus) enterImmersive(); }

    private void showOptions() {
        CheckBox auto = new CheckBox(this);
        auto.setText("Iniciar automaticamente quando a TV ligar (opcional)");
        auto.setTextColor(Color.WHITE);
        auto.setChecked(getSharedPreferences(PREFS, MODE_PRIVATE).getBoolean(PREF_AUTO_START, false));
        LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(28, 14, 28, 0);
        content.addView(auto);
        new AlertDialog.Builder(this).setTitle("Tio Batata TV")
                .setMessage("Player Web existente. A opção de pareamento abre a página QR/código já usada pela loja.")
                .setView(content)
                .setNegativeButton("Fechar", null)
                .setNeutralButton("Parear novamente", (d, w) -> { pairFlow = true; webView.loadUrl(PAIR_URL); })
                .setPositiveButton("Salvar e atualizar", (d, w) -> {
                    boolean enabled = auto.isChecked();
                    getSharedPreferences(PREFS, MODE_PRIVATE).edit().putBoolean(PREF_AUTO_START, enabled).apply();
                    Toast.makeText(this, enabled ? "Início automático ativado." : "Início automático desativado.", Toast.LENGTH_SHORT).show();
                    pairFlow = false;
                    webView.loadUrl(trustedUrl);
                }).show();
    }

    private void confirmExit() {
        new AlertDialog.Builder(this).setTitle("Sair da TV?")
                .setMessage("O player será fechado. A TV, a loja, a programação e a licença não serão alteradas.")
                .setNegativeButton("Continuar", null).setPositiveButton("Sair", (d, w) -> finish()).show();
    }
    @Override public boolean onKeyDown(int keyCode, KeyEvent event) {
        if (keyCode == KeyEvent.KEYCODE_MENU || keyCode == KeyEvent.KEYCODE_INFO) { showOptions(); return true; }
        if (keyCode == KeyEvent.KEYCODE_BACK) { confirmExit(); return true; }
        return super.onKeyDown(keyCode, event);
    }
    @Override public void onBackPressed() { confirmExit(); }
    @Override protected void onDestroy() { if (webView != null) { webView.stopLoading(); webView.destroy(); webView = null; } super.onDestroy(); }
}
