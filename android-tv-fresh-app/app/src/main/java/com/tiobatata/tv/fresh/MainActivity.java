package com.tiobatata.tv.fresh;

import android.app.Activity;
import android.app.AlertDialog;
import android.os.Bundle;
import android.view.KeyEvent;
import android.view.View;
import android.view.WindowManager;
import android.webkit.SslErrorHandler;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.net.http.SslError;
import android.graphics.Color;
import android.widget.CheckBox;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;


import java.net.URI;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;
import java.util.UUID;

/** New installable shell for the existing pairing page and legacy WebView player. */
public final class MainActivity extends Activity {
    static final String PREFS = "tv_shell_preferences";
    static final String PREF_AUTO_START = "auto_start_on_boot";
    private static final String PREF_PLAYER_URL = "paired_player_url";
    private static final String HOST = "tio-batata-cardapio.netlify.app";
    private static final String ORIGIN = "https://" + HOST;
    private static final String PAIR_URL = ORIGIN + "/tv-pair.html";
    private static final String MEDIA_HOSTS[] = {
            "youtube-nocookie.com", "www.youtube-nocookie.com", "www.tiktok.com", "www.canva.com"
    };

    private WebView webView;
    private TextView status;
    private String playerUrl;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        setRequestedOrientation(android.content.pm.ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        enterImmersive();

        String saved = getPreferences(MODE_PRIVATE).getString(PREF_PLAYER_URL, null);
        playerUrl = isTrustedPlayerUrl(saved) ? saved : null;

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
        settings.setJavaScriptEnabled(true); // The existing player and pair page require JavaScript.
        settings.setDomStorageEnabled(true);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);
        settings.setJavaScriptCanOpenWindowsAutomatically(false);
        settings.setSupportMultipleWindows(false);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        settings.setMediaPlaybackRequiresUserGesture(false);
        webView.setFocusable(true);
        webView.setFocusableInTouchMode(true);
        webView.setWebChromeClient(new WebChromeClient() {
            @Override public void onPermissionRequest(android.webkit.PermissionRequest request) { request.deny(); }
            @Override public boolean onCreateWindow(WebView view, boolean dialog, boolean userGesture, android.os.Message resultMsg) { return false; }
        });
        webView.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                String url = request.getUrl().toString();
                return !isTrustedUrl(url) && (request.isForMainFrame() || !isAllowedEmbeddedMedia(url));
            }
            @Override public void onPageStarted(WebView view, String url, android.graphics.Bitmap icon) {
                if (!isTrustedUrl(url)) { view.stopLoading(); showStatus("Navegação não confiável bloqueada."); return; }
                status.setVisibility(View.VISIBLE);
                status.setText("Conectando à TV…");
            }
            @Override public void onPageFinished(WebView view, String url) {
                if (!isTrustedUrl(url)) { view.stopLoading(); showStatus("Navegação não confiável bloqueada."); return; }
                if (isTrustedPlayerUrl(url)) {
                    playerUrl = url;
                    getPreferences(MODE_PRIVATE).edit().putString(PREF_PLAYER_URL, url).apply();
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
        webView.loadUrl(playerUrl == null ? PAIR_URL : playerUrl);
        webView.requestFocus();
    }

    /** Same-origin HTTPS navigation gate as the earlier app; no arbitrary host or cleartext URL. */
    private boolean isTrustedUrl(String raw) {
        try {
            URI uri = new URI(raw);
            return "https".equalsIgnoreCase(uri.getScheme()) && HOST.equalsIgnoreCase(uri.getHost())
                    && (uri.getPort() == -1 || uri.getPort() == 443)
                    && uri.getRawUserInfo() == null && uri.getRawFragment() == null;
        } catch (Exception ignored) { return false; }
    }

    private boolean isAllowedEmbeddedMedia(String raw) {
        try {
            URI uri = new URI(raw);
            if (!"https".equalsIgnoreCase(uri.getScheme()) || (uri.getPort() != -1 && uri.getPort() != 443)
                    || uri.getRawUserInfo() != null) return false;
            String host = uri.getHost();
            if (host == null) return false;
            for (String allowed : MEDIA_HOSTS) if (allowed.equalsIgnoreCase(host)) return true;
            return false;
        } catch (Exception ignored) { return false; }
    }

    /** Only persist the exact old player route with a valid terminal UUID and store slug. */
    private boolean isTrustedPlayerUrl(String raw) {
        if (!isTrustedUrl(raw)) return false;
        try {
            URI uri = new URI(raw);
            if (!"/tv-screen.html".equals(uri.getRawPath()) || uri.getRawQuery() == null) return false;
            Map<String, String> values = new HashMap<>();
            for (String part : uri.getRawQuery().split("&", -1)) {
                String[] pair = part.split("=", 2);
                if (pair.length != 2) return false;
                String key = URLDecoder.decode(pair[0], StandardCharsets.UTF_8.name());
                String value = URLDecoder.decode(pair[1], StandardCharsets.UTF_8.name());
                if (values.put(key, value) != null) return false;
            }
            if (values.size() != 2 || !values.containsKey("terminal") || !values.containsKey("loja")) return false;
            String terminal = values.get("terminal");
            if (!UUID.fromString(terminal).toString().equals(terminal.toLowerCase(java.util.Locale.ROOT))
                    || !terminal.matches("(?i)^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$")) return false;
            String store = values.get("loja");
            return store != null && store.matches("(?i)^[a-z0-9][a-z0-9-]{0,62}$");
        } catch (Exception ignored) { return false; }
    }

    private void showStatus(String text) { status.setText(text); status.setVisibility(View.VISIBLE); }

    private void enterImmersive() {
        getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_LAYOUT_STABLE);
    }
    @Override public void onWindowFocusChanged(boolean focused) {
        super.onWindowFocusChanged(focused);
        if (focused) enterImmersive();
    }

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
                .setMessage("Usa o pareamento e o player Web existentes. Parear de novo pode exigir uma licença disponível.")
                .setView(content).setNegativeButton("Fechar", null)
                .setNeutralButton("Abrir pareamento", (dialog, which) -> {
                    webView.loadUrl(PAIR_URL);
                })
                .setPositiveButton("Salvar e atualizar", (dialog, which) -> {
                    boolean enabled = auto.isChecked();
                    getSharedPreferences(PREFS, MODE_PRIVATE).edit().putBoolean(PREF_AUTO_START, enabled).apply();
                    Toast.makeText(this, enabled ? "Início automático ativado." : "Início automático desativado.", Toast.LENGTH_SHORT).show();
                    webView.loadUrl(playerUrl != null ? playerUrl : PAIR_URL);
                }).show();
    }

    private void confirmExit() {
        new AlertDialog.Builder(this).setTitle("Sair da TV?")
                .setMessage("O player será fechado. A loja, o terminal e a licença não serão alterados.")
                .setNegativeButton("Continuar", null).setPositiveButton("Sair", (dialog, which) -> finish()).show();
    }
    @Override public boolean onKeyDown(int keyCode, KeyEvent event) {
        if (keyCode == KeyEvent.KEYCODE_MENU || keyCode == KeyEvent.KEYCODE_INFO) { showOptions(); return true; }
        if (keyCode == KeyEvent.KEYCODE_BACK) { confirmExit(); return true; }
        return super.onKeyDown(keyCode, event);
    }
    @Override public void onBackPressed() { confirmExit(); }
    @Override protected void onDestroy() {
        if (webView != null) { webView.stopLoading(); webView.destroy(); webView = null; }
        super.onDestroy();
    }
}
