package io.github.erryo.cubescape;

import android.app.Activity;
import android.os.Build;
import android.os.Bundle;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.view.WindowManager;
import android.webkit.JavascriptInterface;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.widget.FrameLayout;

/** Zeigt das Spiel (Web-Build aus assets/) bildschirmfuellend. Laeuft komplett offline. */
public class MainActivity extends Activity {
    private WebView web;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);

        web = new WebView(this);
        WebSettings settings = web.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true); // Spielstand liegt im localStorage
        settings.setUseWideViewPort(true);
        settings.setTextZoom(100);
        settings.setMediaPlaybackRequiresUserGesture(false);
        web.setOverScrollMode(View.OVER_SCROLL_NEVER);
        web.addJavascriptInterface(new App(), "AndroidApp");

        FrameLayout root = new FrameLayout(this);
        root.addView(web, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        keepClearOfCamera(root);
        setContentView(root);
        hideSystemBars();

        web.loadUrl("file:///android_asset/index.html");
        web.requestFocus();
    }

    /** Aufrufbar aus dem Spiel, siehe cs_leave in web/library.js. */
    private final class App {
        @JavascriptInterface
        public void leave() {
            runOnUiThread(new Runnable() {
                @Override
                public void run() {
                    moveTaskToBack(true);
                }
            });
        }
    }

    /** Das Spiel fuellt den Bildschirm bis auf den Streifen mit der Frontkamera. */
    private void keepClearOfCamera(View root) {
        if (Build.VERSION.SDK_INT < 28) return;
        // Per Reflection, weil gegen die android.jar von API 23 gebaut wird
        try {
            WindowManager.LayoutParams params = getWindow().getAttributes();
            params.getClass().getField("layoutInDisplayCutoutMode").setInt(params, 1); // SHORT_EDGES
            getWindow().setAttributes(params);
        } catch (ReflectiveOperationException e) {
            return;
        }
        root.setOnApplyWindowInsetsListener(new View.OnApplyWindowInsetsListener() {
            @Override
            public WindowInsets onApplyWindowInsets(View view, WindowInsets insets) {
                try {
                    Object cutout = WindowInsets.class.getMethod("getDisplayCutout").invoke(insets);
                    view.setPadding(
                            inset(cutout, "getSafeInsetLeft"), inset(cutout, "getSafeInsetTop"),
                            inset(cutout, "getSafeInsetRight"), inset(cutout, "getSafeInsetBottom"));
                } catch (ReflectiveOperationException e) {
                    view.setPadding(0, 0, 0, 0);
                }
                return insets.consumeSystemWindowInsets();
            }
        });
    }

    private static int inset(Object cutout, String getter) throws ReflectiveOperationException {
        return cutout == null ? 0 : (Integer) cutout.getClass().getMethod(getter).invoke(cutout);
    }

    private void hideSystemBars() {
        getWindow().getDecorView().setSystemUiVisibility(
                View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
                        | View.SYSTEM_UI_FLAG_FULLSCREEN
                        | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                        | View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                        | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                        | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION);
    }

    @Override
    public void onWindowFocusChanged(boolean focused) {
        super.onWindowFocusChanged(focused);
        if (focused) hideSystemBars();
    }

    @Override
    public void onBackPressed() {
        web.evaluateJavascript("back()", null);
    }

    @Override
    protected void onPause() {
        super.onPause();
        web.onPause();
    }

    @Override
    protected void onResume() {
        super.onResume();
        web.onResume();
    }

    @Override
    protected void onDestroy() {
        web.destroy();
        super.onDestroy();
    }
}
