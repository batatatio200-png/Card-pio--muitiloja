package com.tiobatata.tv.fresh;

import android.app.Activity;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

/** Fully offline interaction demo. It never connects to a store or backend. */
public final class MainActivity extends Activity {
    private static final int BG = Color.rgb(12, 16, 25);
    private static final int PANEL = Color.rgb(22, 29, 43);
    private static final int MUTED = Color.rgb(174, 185, 202);
    private static final int ACCENT = Color.rgb(255, 177, 46);
    private static final long SLIDE_MS = 7000L;

    private final Handler handler = new Handler(Looper.getMainLooper());
    private final DemoItem[] items = new DemoItem[] {
        new DemoItem("BATATA SUPREMA", "Queijo derretido, bacon crocante e molho da casa.", "R$ 32,90", "🍟", 0xff6c3c1e, 0xffd37a27),
        new DemoItem("COMBO TIO", "Batata recheada + bebida gelada para compartilhar.", "R$ 39,90", "🥤", 0xff173d52, 0xff178b9d),
        new DemoItem("FRANGO CREMOSO", "Frango temperado, requeijão e cheiro-verde.", "R$ 29,90", "🍗", 0xff4a2f54, 0xff9a5bb5),
        new DemoItem("MILKSHAKE CHOCOLATE", "Cremoso, feito na hora e com cobertura.", "R$ 14,90", "🍫", 0xff543327, 0xffa9583f)
    };

    private TextView heroEmoji;
    private TextView heroTitle;
    private TextView heroDescription;
    private TextView slideCount;
    private Button playButton;
    private Button[] itemButtons;
    private int selected = 0;
    private boolean playing = true;

    private final Runnable advance = new Runnable() {
        @Override public void run() {
            if (playing) {
                showItem((selected + 1) % items.length);
                handler.postDelayed(this, SLIDE_MS);
            }
        }
    };

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().setStatusBarColor(BG);
        getWindow().setNavigationBarColor(BG);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        buildUi();
        showItem(0);
    }

    @Override protected void onPause() {
        handler.removeCallbacks(advance);
        super.onPause();
    }

    @Override protected void onResume() {
        super.onResume();
        if (playing) handler.postDelayed(advance, SLIDE_MS);
    }

    private void buildUi() {
        int widthDp = (int) (getResources().getDisplayMetrics().widthPixels / getResources().getDisplayMetrics().density);
        int heightDp = (int) (getResources().getDisplayMetrics().heightPixels / getResources().getDisplayMetrics().density);
        boolean wide = widthDp >= 700 || widthDp > heightDp;

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(BG);
        root.setPadding(dp(18), dp(10), dp(18), dp(14));
        setContentView(root);

        LinearLayout header = new LinearLayout(this);
        header.setGravity(Gravity.CENTER_VERTICAL);
        TextView brand = text("Tio Batata TV", 21, Color.WHITE, true);
        header.addView(brand, new LinearLayout.LayoutParams(0, dp(42), 1));
        TextView mode = text("DEMO LOCAL", 12, BG, true);
        mode.setGravity(Gravity.CENTER);
        mode.setPadding(dp(12), dp(7), dp(12), dp(7));
        mode.setBackground(round(ACCENT, 18));
        header.addView(mode, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        root.addView(header, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(48)));

        TextView disclaimer = text("Conteúdo fictício • sem conexão com loja ou servidor", 12, MUTED, false);
        disclaimer.setGravity(Gravity.CENTER_VERTICAL);
        root.addView(disclaimer, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(28)));

        LinearLayout main = new LinearLayout(this);
        main.setOrientation(wide ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);
        LinearLayout.LayoutParams mainLp = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1);
        mainLp.topMargin = dp(8);
        root.addView(main, mainLp);

        LinearLayout hero = buildHero();
        if (wide) {
            main.addView(hero, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, 1.65f));
            View spacer = new View(this);
            main.addView(spacer, new LinearLayout.LayoutParams(dp(14), 1));
            main.addView(buildPlaylist(), new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, 0.72f));
        } else {
            main.addView(hero, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1.2f));
            View spacer = new View(this);
            main.addView(spacer, new LinearLayout.LayoutParams(1, dp(12)));
            main.addView(buildPlaylist(), new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 0.8f));
        }

        TextView footer = text("Use toque ou setas/OK do controle remoto para navegar", 12, MUTED, false);
        footer.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams footerLp = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(30));
        footerLp.topMargin = dp(5);
        root.addView(footer, footerLp);
    }

    private LinearLayout buildHero() {
        LinearLayout hero = new LinearLayout(this);
        hero.setOrientation(LinearLayout.VERTICAL);
        hero.setGravity(Gravity.CENTER);
        hero.setPadding(dp(20), dp(18), dp(20), dp(18));
        hero.setBackground(round(PANEL, 24));

        TextView overline = text("PROGRAMAÇÃO DE DEMONSTRAÇÃO", 11, ACCENT, true);
        overline.setGravity(Gravity.CENTER);
        hero.addView(overline, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(28)));

        LinearLayout poster = new LinearLayout(this);
        poster.setGravity(Gravity.CENTER);
        poster.setOrientation(LinearLayout.VERTICAL);
        poster.setBackground(gradient(items[0].start, items[0].end));
        LinearLayout.LayoutParams posterLp = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1);
        posterLp.topMargin = dp(8);
        posterLp.bottomMargin = dp(14);
        hero.addView(poster, posterLp);

        heroEmoji = text("", 76, Color.WHITE, false);
        heroEmoji.setGravity(Gravity.CENTER);
        poster.addView(heroEmoji, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1));
        heroTitle = text("", 25, Color.WHITE, true);
        heroTitle.setGravity(Gravity.CENTER);
        heroTitle.setMaxLines(2);
        heroTitle.setPadding(dp(12), 0, dp(12), 0);
        poster.addView(heroTitle, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        heroDescription = text("", 14, Color.WHITE, false);
        heroDescription.setGravity(Gravity.CENTER);
        heroDescription.setPadding(dp(14), dp(6), dp(14), dp(8));
        poster.addView(heroDescription, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        LinearLayout controls = new LinearLayout(this);
        controls.setGravity(Gravity.CENTER);
        Button previous = button("◀  Anterior", false);
        previous.setOnClickListener(v -> showItem((selected + items.length - 1) % items.length));
        playButton = button("❚❚  Pausar", true);
        playButton.setOnClickListener(v -> togglePlayback());
        Button next = button("Próximo  ▶", false);
        next.setOnClickListener(v -> showItem((selected + 1) % items.length));
        controls.addView(previous, new LinearLayout.LayoutParams(0, dp(48), 1));
        LinearLayout.LayoutParams playLp = new LinearLayout.LayoutParams(0, dp(48), 1.15f);
        playLp.setMargins(dp(7), 0, dp(7), 0);
        controls.addView(playButton, playLp);
        controls.addView(next, new LinearLayout.LayoutParams(0, dp(48), 1));
        hero.addView(controls, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(48)));

        slideCount = text("", 12, MUTED, false);
        slideCount.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams countLp = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(24));
        countLp.topMargin = dp(5);
        hero.addView(slideCount, countLp);
        return hero;
    }

    private LinearLayout buildPlaylist() {
        LinearLayout panel = new LinearLayout(this);
        panel.setOrientation(LinearLayout.VERTICAL);
        panel.setPadding(dp(12), dp(12), dp(12), dp(12));
        panel.setBackground(round(PANEL, 22));
        TextView heading = text("NA TELA", 14, Color.WHITE, true);
        heading.setGravity(Gravity.CENTER_VERTICAL);
        panel.addView(heading, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(30)));
        TextView sub = text("Toque ou selecione um item", 11, MUTED, false);
        panel.addView(sub, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(22)));

        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(false);
        LinearLayout list = new LinearLayout(this);
        list.setOrientation(LinearLayout.VERTICAL);
        itemButtons = new Button[items.length];
        for (int i = 0; i < items.length; i++) {
            final int index = i;
            DemoItem item = items[i];
            Button card = button(item.emoji + "   " + item.title + "\n" + item.price, false);
            card.setGravity(Gravity.CENTER_VERTICAL | Gravity.LEFT);
            card.setTextSize(13);
            card.setMinHeight(dp(58));
            card.setMaxLines(2);
            card.setOnClickListener(v -> showItem(index));
            LinearLayout.LayoutParams cardLp = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            cardLp.topMargin = dp(6);
            list.addView(card, cardLp);
            itemButtons[i] = card;
        }
        scroll.addView(list);
        panel.addView(scroll, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1));
        return panel;
    }

    private void showItem(int index) {
        selected = (index + items.length) % items.length;
        DemoItem item = items[selected];
        if (heroEmoji != null) {
            heroEmoji.setText(item.emoji);
            heroTitle.setText(item.title + "  •  " + item.price);
            heroDescription.setText(item.description);
            View poster = (View) heroEmoji.getParent();
            poster.setBackground(gradient(item.start, item.end));
            slideCount.setText("ITEM " + (selected + 1) + " DE " + items.length + (playing ? "  •  DEMO EM EXECUÇÃO" : "  •  PAUSADO"));
        }
        if (itemButtons != null) {
            for (int i = 0; i < itemButtons.length; i++) {
                itemButtons[i].setBackground(round(i == selected ? 0xff384255 : 0xff202a3d, 14));
                itemButtons[i].setTextColor(i == selected ? ACCENT : Color.WHITE);
            }
        }
    }

    private void togglePlayback() {
        playing = !playing;
        playButton.setText(playing ? "❚❚  Pausar" : "▶  Reproduzir");
        handler.removeCallbacks(advance);
        showItem(selected);
        if (playing) handler.postDelayed(advance, SLIDE_MS);
    }

    private Button button(String label, boolean primary) {
        Button b = new Button(this);
        b.setText(label);
        b.setAllCaps(false);
        b.setTextSize(primary ? 14 : 12);
        b.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
        b.setTextColor(primary ? BG : Color.WHITE);
        b.setMinHeight(dp(44));
        b.setPadding(dp(5), dp(5), dp(5), dp(5));
        b.setBackground(round(primary ? ACCENT : 0xff303b50, 14));
        b.setFocusable(true);
        b.setFocusableInTouchMode(true);
        return b;
    }

    private TextView text(String value, float size, int color, boolean bold) {
        TextView view = new TextView(this);
        view.setText(value);
        view.setTextSize(size);
        view.setTextColor(color);
        if (bold) view.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
        return view;
    }

    private GradientDrawable round(int color, int radius) {
        GradientDrawable d = new GradientDrawable();
        d.setColor(color);
        d.setCornerRadius(dp(radius));
        return d;
    }

    private GradientDrawable gradient(int start, int end) {
        GradientDrawable d = new GradientDrawable(GradientDrawable.Orientation.TL_BR, new int[] {start, end});
        d.setCornerRadius(dp(20));
        return d;
    }

    private int dp(int value) {
        return (int) (value * getResources().getDisplayMetrics().density + 0.5f);
    }

    private static final class DemoItem {
        final String title;
        final String description;
        final String price;
        final String emoji;
        final int start;
        final int end;

        DemoItem(String title, String description, String price, String emoji, int start, int end) {
            this.title = title;
            this.description = description;
            this.price = price;
            this.emoji = emoji;
            this.start = start;
            this.end = end;
        }
    }
}
