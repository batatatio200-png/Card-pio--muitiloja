package com.tiobatata.tv.fresh;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.app.AlertDialog;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.view.WindowManager;
import android.webkit.SslErrorHandler;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.net.http.SslError;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.util.TypedValue;
import android.content.DialogInterface;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;

/** Isolated TEST-only WebView player. It never opens the legacy production player. */
public final class MainActivity extends Activity {
    private static final String TEST_ORIGIN = "https://ejsiymcevzdxeefptvmq.supabase.co/";
    static final String PREFS = "test_player_options";
    static final String PREF_AUTO_START = "auto_start_after_boot";
    private WebView webView;

    @SuppressLint("SetJavaScriptEnabled")
    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        applyImmersiveMode();

        FrameLayout root = new FrameLayout(this);
        root.setBackgroundColor(Color.rgb(17, 18, 20));
        webView = new WebView(this);
        webView.setBackgroundColor(Color.rgb(17, 18, 20));
        WebSettings settings = webView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(false);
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
                // Only the bundled player may run. Block external/top-level navigation.
                return request.isForMainFrame();
            }
            @Override public void onReceivedSslError(WebView view, SslErrorHandler handler, SslError error) {
                handler.cancel();
                showError("Conexão segura do projeto TEST não pôde ser validada.");
            }
        });
        root.addView(webView, new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
        root.addView(buildControlBar(), controlBarParams());
        setContentView(root);
        webView.requestFocus();
        try {
            String html = readAsset("test-player.html");
            // The local player uses the isolated TEST project's origin for read-only REST.
            webView.loadDataWithBaseURL(TEST_ORIGIN, html, "text/html", "UTF-8", null);
        } catch (Exception e) {
            showError("Não foi possível abrir a tela local de teste.");
        }
    }

    private void applyImmersiveMode() {
        getWindow().getDecorView().setSystemUiVisibility(
                View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION |
                View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN |
                View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_LAYOUT_STABLE);
    }

    private LinearLayout buildControlBar() {
        LinearLayout bar = new LinearLayout(this);
        bar.setOrientation(LinearLayout.HORIZONTAL);
        bar.setGravity(Gravity.CENTER_VERTICAL);
        bar.setPadding(dp(8), dp(6), dp(8), dp(6));
        GradientDrawable background = new GradientDrawable();
        background.setColor(0xDD16191E);
        background.setCornerRadius(dp(16));
        background.setStroke(dp(1), 0xFFB99036);
        bar.setBackground(background);
        Button options = actionButton("Opções");
        options.setOnClickListener(v -> showOptions());
        Button exit = actionButton("Sair");
        exit.setOnClickListener(v -> confirmExit());
        bar.addView(options, buttonParams());
        bar.addView(exit, buttonParams());
        bar.setContentDescription("Menu do aplicativo de teste. A tecla Menu abre opções; Voltar sai.");
        return bar;
    }

    private Button actionButton(String label) {
        Button button = new Button(this);
        button.setText(label);
        button.setTextColor(Color.WHITE);
        button.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        button.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
        button.setAllCaps(false);
        button.setFocusable(true);
        button.setFocusableInTouchMode(true);
        button.setMinHeight(dp(42));
        button.setBackgroundTintList(android.content.res.ColorStateList.valueOf(0xFF493B20));
        button.setOnFocusChangeListener((v, focused) -> v.setAlpha(focused ? 1f : .88f));
        return button;
    }

    private LinearLayout.LayoutParams buttonParams() {
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        params.setMargins(dp(4), 0, dp(4), 0);
        return params;
    }

    private FrameLayout.LayoutParams controlBarParams() {
        FrameLayout.LayoutParams params = new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.TOP | Gravity.END);
        params.setMargins(0, dp(14), dp(18), 0);
        return params;
    }

    private int dp(int value) {
        return (int) (value * getResources().getDisplayMetrics().density + .5f);
    }

    private void showOptions() {
        CheckBox autoStart = new CheckBox(this);
        autoStart.setText("Abrir este app automaticamente ao ligar a TV");
        autoStart.setTextColor(Color.WHITE);
        autoStart.setButtonTintList(android.content.res.ColorStateList.valueOf(0xFFFFD66B));
        autoStart.setChecked(getSharedPreferences(PREFS, MODE_PRIVATE).getBoolean(PREF_AUTO_START, false));
        TextView note = new TextView(this);
        note.setText("Somente esta demonstração TEST. Alguns Android TVs bloqueiam inicialização automática em segundo plano; nesse caso, abra o app pelo menu da TV.");
        note.setTextColor(0xFFDDDDDD);
        note.setTextSize(14);
        note.setPadding(0, dp(10), 0, 0);
        LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(dp(22), dp(8), dp(22), 0);
        content.addView(autoStart);
        content.addView(note);
        AlertDialog dialog = new AlertDialog.Builder(this)
                .setTitle("Opções do teste")
                .setView(content)
                .setNegativeButton("Cancelar", null)
                .setPositiveButton("Salvar", (d, which) -> {
                    boolean enabled = autoStart.isChecked();
                    getSharedPreferences(PREFS, MODE_PRIVATE).edit().putBoolean(PREF_AUTO_START, enabled).apply();
                    android.widget.Toast.makeText(this, enabled ? "Inicialização automática ativada para o TEST." : "Inicialização automática desativada.", android.widget.Toast.LENGTH_LONG).show();
                })
                .create();
        dialog.setOnShowListener(d -> {
            dialog.getWindow().setBackgroundDrawableResource(android.R.color.background_dark);
            dialog.getButton(DialogInterface.BUTTON_POSITIVE).setTextColor(0xFFFFD66B);
            dialog.getButton(DialogInterface.BUTTON_NEGATIVE).setTextColor(Color.WHITE);
            autoStart.requestFocus();
        });
        dialog.show();
        dialog.getWindow().setBackgroundDrawableResource(android.R.color.background_dark);
        dialog.getButton(DialogInterface.BUTTON_POSITIVE).setTextColor(0xFFFFD66B);
        dialog.getButton(DialogInterface.BUTTON_NEGATIVE).setTextColor(Color.WHITE);
    }

    private void confirmExit() {
        new AlertDialog.Builder(this)
                .setTitle("Sair do teste?")
                .setMessage("O app será fechado e você voltará à tela inicial do Android TV. Nenhuma TV, loja ou programação real será alterada.")
                .setNegativeButton("Continuar", null)
                .setPositiveButton("Sair", (dialog, which) -> finish())
                .show();
    }

    @Override public boolean onKeyDown(int keyCode, KeyEvent event) {
        if (keyCode == KeyEvent.KEYCODE_MENU || keyCode == KeyEvent.KEYCODE_INFO) {
            showOptions();
            return true;
        }
        return super.onKeyDown(keyCode, event);
    }

    @Override public void onBackPressed() {
        confirmExit();
    }

    private String readAsset(String name) throws Exception {
        try (InputStream input = getAssets().open(name); ByteArrayOutputStream output = new ByteArrayOutputStream()) {
            byte[] buffer = new byte[4096];
            int count;
            while ((count = input.read(buffer)) != -1) output.write(buffer, 0, count);
            return output.toString(StandardCharsets.UTF_8.name());
        }
    }

    private void showError(String message) {
        TextView error = new TextView(this);
        error.setText(message);
        error.setTextColor(Color.WHITE);
        error.setTextSize(24);
        error.setGravity(Gravity.CENTER);
        setContentView(error);
    }

    @Override protected void onDestroy() {
        if (webView != null) {
            webView.stopLoading();
            webView.destroy();
            webView = null;
        }
        super.onDestroy();
    }
}
