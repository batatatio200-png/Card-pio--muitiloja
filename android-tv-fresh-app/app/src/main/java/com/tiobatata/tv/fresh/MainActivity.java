package com.tiobatata.tv.fresh;

import android.app.Activity;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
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
        new DemoItem("BATATA SUPREMA", "Queijo derretido, bacon crocante e molho da casa.", "R$ 32,90", "🍟", 0xff6c3c1e, 0xffd37a27, 0),
        new DemoItem("COMBO TIO", "Batata recheada + bebida gelada para compartilhar.", "R$ 39,90", "🥤", 0xff173d52, 0xff178b9d, 1),
        new DemoItem("FRANGO CREMOSO", "Frango temperado, requeijão e cheiro-verde.", "R$ 29,90", "🍗", 0xff4a2f54, 0xff9a5bb5, 2),
        new DemoItem("MILKSHAKE CHOCOLATE", "Cremoso, feito na hora e com cobertura.", "R$ 14,90", "🍫", 0xff543327, 0xffa9583f, 3)
    };
    private ProductIllustrationView heroIllustration;
    private TextView heroTitle;
    private TextView heroDescription;
    private TextView slideCount;
    private Button playButton;
    private Button[] itemButtons;
    private int selected = 0;
    private boolean playing = true;
    private boolean wide;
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
        wide = widthDp >= 700 || widthDp > heightDp;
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
            main.addView(hero, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1.25f));
            View spacer = new View(this);
            main.addView(spacer, new LinearLayout.LayoutParams(1, dp(12)));
            main.addView(buildPlaylist(), new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 0.75f));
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
        hero.setPadding(dp(20), dp(14), dp(20), dp(14));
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
        posterLp.bottomMargin = dp(10);
        hero.addView(poster, posterLp);

        heroIllustration = new ProductIllustrationView();
        heroIllustration.setContentDescription("Ilustração demonstrativa do produto selecionado");
        heroIllustration.setMinimumHeight(dp(wide ? 112 : 132));
        LinearLayout.LayoutParams illustrationLp = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(wide ? 150 : 180));
        illustrationLp.setMargins(dp(10), dp(4), dp(10), dp(2));
        poster.addView(heroIllustration, illustrationLp);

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
        Button previous = button("◀ Anterior", false);
        previous.setOnClickListener(v -> showItem((selected + items.length - 1) % items.length));
        playButton = button("❚❚ Pausar", true);
        playButton.setOnClickListener(v -> togglePlayback());
        Button next = button("Próximo ▶", false);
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
            Button card = button(item.emoji + " " + item.title + "\n" + item.price, false);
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
        if (heroIllustration != null) {
            heroIllustration.setProduct(item.visual);
            heroTitle.setText(item.title + " • " + item.price);
            heroDescription.setText(item.description);
            View poster = (View) heroIllustration.getParent();
            poster.setBackground(gradient(item.start, item.end));
            slideCount.setText("ITEM " + (selected + 1) + " DE " + items.length + (playing ? " • DEMO EM EXECUÇÃO" : " • PAUSADO"));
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
        playButton.setText(playing ? "❚❚ Pausar" : "▶ Reproduzir");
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

    private final class ProductIllustrationView extends View {
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private int product;
        ProductIllustrationView() { super(MainActivity.this); }
        void setProduct(int value) { product = value; invalidate(); }
        @Override protected void onDraw(Canvas canvas) {
            super.onDraw(canvas);
            float scale = Math.min((getWidth() - dp(16)) / 400f, (getHeight() - dp(12)) / 280f);
            if (scale <= 0) return;
            canvas.save();
            canvas.translate((getWidth() - 400f * scale) / 2f, (getHeight() - 280f * scale) / 2f);
            canvas.scale(scale, scale);
            if (product == 0) drawFries(canvas);
            else if (product == 1) drawCombo(canvas);
            else if (product == 2) drawChicken(canvas);
            else drawMilkshake(canvas);
            canvas.restore();
        }
        private void fill(Canvas c, int color) { paint.setColor(color); paint.setStyle(Paint.Style.FILL); }
        private void rounded(Canvas c, float l, float t, float r, float b, float radius, int color) {
            fill(c, color); c.drawRoundRect(new RectF(l, t, r, b), radius, radius, paint);
        }
        private void drawFries(Canvas c) {
            c.drawOval(new RectF(66, 220, 334, 264), color(0x55201008));
            rounded(c, 124, 108, 276, 246, 24, 0xffc94b22);
            Path carton = new Path(); carton.moveTo(124, 112); carton.lineTo(276, 112); carton.lineTo(250, 245); carton.lineTo(150, 245); carton.close();
            fill(c, 0xffe65b22); c.drawPath(carton, paint);
            int[] fryColors = {0xffffd25c, 0xffffe18b, 0xfff7ad38};
            float[] xs = {143, 164, 185, 207, 229, 250};
            for (int i = 0; i < xs.length; i++) {
                c.save(); c.rotate((i - 2.5f) * 5f, xs[i], 125);
                rounded(c, xs[i], 40 + (i % 2) * 9, xs[i] + 18, 146, 9, fryColors[i % fryColors.length]); c.restore();
            }
            rounded(c, 160, 164, 240, 205, 13, 0xfff4bd50);
            rounded(c, 176, 176, 224, 194, 8, 0xff8b341b);
            c.drawOval(new RectF(177, 175, 223, 190), color(0xffefb14b));
        }
        private void drawCombo(Canvas c) {
            c.drawOval(new RectF(50, 222, 350, 262), color(0x55201008));
            rounded(c, 72, 126, 180, 239, 15, 0xffe55726);
            for (int i = 0; i < 4; i++) rounded(c, 83 + i * 20, 72 + (i % 2) * 10, 98 + i * 20, 147, 8, 0xffffd25c);
            Path cup = new Path(); cup.moveTo(218, 104); cup.lineTo(320, 104); cup.lineTo(302, 235); cup.lineTo(236, 235); cup.close();
            fill(c, 0xffe9f4f3); c.drawPath(cup, paint);
            rounded(c, 219, 98, 320, 119, 10, 0xfff9ffff);
            rounded(c, 236, 146, 303, 232, 10, 0xff33a9b6);
            c.drawRect(236, 145, 303, 164, paint);
            paint.setStrokeWidth(10); paint.setStrokeCap(Paint.Cap.ROUND); paint.setColor(0xffffcc4e); c.drawLine(269, 105, 288, 48, paint); paint.setStrokeCap(Paint.Cap.BUTT);
            rounded(c, 244, 174, 294, 189, 8, 0xfff4fbf8);
        }
        private void drawChicken(Canvas c) {
            fill(c, 0x66ffffff); c.drawOval(new RectF(44, 190, 356, 260), paint);
            fill(c, 0xfff5f2e9); c.drawOval(new RectF(58, 180, 342, 248), paint);
            fill(c, 0xffd8e5b6); c.drawOval(new RectF(84, 194, 316, 238), paint);
            drawDrumstick(c, 111, 136, -20); drawDrumstick(c, 208, 134, 24);
            rounded(c, 152, 174, 250, 218, 20, 0xffffcf71);
            fill(c, 0xffe8943e); c.drawOval(new RectF(157, 166, 247, 207), paint);
            fill(c, 0xfff3d398); c.drawOval(new RectF(168, 173, 236, 195), paint);
            for (int i = 0; i < 7; i++) { fill(c, i % 2 == 0 ? 0xff498348 : 0xff77a655); c.drawCircle(120 + i * 24, 210 - (i % 3) * 10, 7, paint); }
        }
        private void drawDrumstick(Canvas c, float x, float y, float angle) {
            c.save(); c.rotate(angle, x + 35, y + 35);
            fill(c, 0xffb9682e); c.drawOval(new RectF(x, y, x + 70, y + 86), paint);
            fill(c, 0xffffc16b); c.drawOval(new RectF(x + 10, y + 8, x + 58, y + 61), paint);
            rounded(c, x + 29, y + 66, x + 47, y + 91, 8, 0xfff4e6ca);
            fill(c, 0xfff4e6ca); c.drawCircle(x + 29, y + 89, 9, paint); c.drawCircle(x + 47, y + 89, 9, paint);
            c.restore();
        }
        private void drawMilkshake(Canvas c) {
            c.drawOval(new RectF(84, 224, 316, 260), color(0x55201008));
            paint.setStrokeWidth(15); paint.setStrokeCap(Paint.Cap.ROUND); paint.setColor(0xffffcc59); c.drawLine(226, 105, 271, 42, paint); paint.setStrokeCap(Paint.Cap.BUTT);
            Path glass = new Path(); glass.moveTo(112, 110); glass.lineTo(288, 110); glass.lineTo(260, 239); glass.quadTo(200, 260, 140, 239); glass.close();
            fill(c, 0xfff2e3d1); c.drawPath(glass, paint);
            Path shake = new Path(); shake.moveTo(123, 144); shake.lineTo(277, 144); shake.lineTo(256, 234); shake.quadTo(200, 250, 145, 234); shake.close();
            fill(c, 0xff7b3c27); c.drawPath(shake, paint);
            rounded(c, 108, 99, 292, 120, 10, 0xfffff4df);
            fill(c, 0xfff3d7b9); c.drawOval(new RectF(122, 92, 278, 121), paint);
            fill(c, 0xff71361f); c.drawOval(new RectF(145, 83, 252, 122), paint);
            fill(c, 0xfffff3e0); c.drawCircle(173, 97, 9, paint); c.drawCircle(207, 91, 10, paint); c.drawCircle(232, 101, 8, paint);
            rounded(c, 166, 164, 234, 178, 7, 0xffc77d51);
        }
        private Paint color(int value) { paint.setColor(value); paint.setStyle(Paint.Style.FILL); return paint; }
    }

    private static final class DemoItem {
        final String title, description, price, emoji;
        final int start, end, visual;
        DemoItem(String title, String description, String price, String emoji, int start, int end, int visual) {
            this.title = title; this.description = description; this.price = price; this.emoji = emoji;
            this.start = start; this.end = end; this.visual = visual;
        }
    }
}
