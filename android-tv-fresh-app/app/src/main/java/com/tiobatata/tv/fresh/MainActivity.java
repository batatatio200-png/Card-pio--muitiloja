package com.tiobatata.tv.fresh;

import android.app.Activity;
import android.graphics.Color;
import android.os.Bundle;
import android.view.Gravity;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.TextView;

/** Fresh-install shell; playback stays blocked until a reviewed secure API exists. */
public final class MainActivity extends Activity {
    @Override
    public void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().getDecorView().setBackgroundColor(Color.rgb(17, 18, 20));
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setGravity(Gravity.CENTER);
        root.setPadding(64, 32, 64, 32);
        TextView title = new TextView(this);
        title.setText("Tio Batata TV — app nova");
        title.setTextColor(Color.WHITE);
        title.setTextSize(30);
        title.setGravity(Gravity.CENTER);
        root.addView(title, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        TextView status = new TextView(this);
        status.setTextColor(Color.rgb(224, 226, 230));
        status.setTextSize(20);
        status.setGravity(Gravity.CENTER);
        status.setPadding(0, 28, 0, 0);
        root.addView(status, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        setContentView(root);

        // The adapter boundary and presentation model are ready, but the only safe
        // default is explicitly unconfigured: do not try the legacy UUID-only RPC.
        new UnconfiguredStoreProgrammingSource().load(new StoreProgrammingSource.Callback() {
            @Override
            public void onLoaded(StoreProgramming programming) {
                status.setText("Programação carregada para " + programming.storeName + " / " +
                        programming.screenName + " — " + programming.programName + " (" +
                        programming.slides.size() + " itens). O player ainda não está integrado.");
            }

            @Override
            public void onUnavailable(StoreProgrammingSource.Failure failure) {
                status.setText("Instalação limpa. Programação indisponível: falta uma API de leitura segura " +
                        "que autentique este aparelho e valide a licença/tela vinculada. Nenhum terminal " +
                        "ou dado do app antigo é lido ou alterado.");
            }
        });
    }
}
