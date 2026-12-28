package hu.biblia.offline;

import android.Manifest;
import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.net.Uri;
import android.os.Bundle;
import android.os.Build;
import android.webkit.*;
import android.view.WindowManager;
import android.widget.Toast;

import org.json.JSONObject;

import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public final class Reader extends Activity {
    private static final String HOST = "appassets.androidplatform.net";
    private static final int OPEN = 1, SAVE = 2;
    private WebView web;
    private ValueCallback<Uri[]> picker;
    private final ExecutorService io = Executors.newFixedThreadPool(2);
    private File exportFile;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().setStatusBarColor(Color.rgb(24,54,85));
        web = new WebView(this);
        web.getSettings().setJavaScriptEnabled(true);
        web.getSettings().setDomStorageEnabled(true);
        web.getSettings().setAllowFileAccess(false);
        web.getSettings().setAllowContentAccess(false);
        web.getSettings().setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        web.addJavascriptInterface(new Bridge(), "BibliaAndroid");
        web.setWebChromeClient(new WebChromeClient() {
            @Override public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> callback, FileChooserParams params) {
                if (picker != null) picker.onReceiveValue(null);
                picker = callback;
                Intent open = new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*");
                try { startActivityForResult(open, OPEN); }
                catch (ActivityNotFoundException e) { picker.onReceiveValue(null); picker = null; }
                return true;
            }
        });
        web.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest req) {
                Uri uri = req.getUrl();
                if (isLocal(uri)) return false;
                if (req.isForMainFrame() && req.hasGesture() && "https".equals(uri.getScheme())) {
                    try { startActivity(new Intent(Intent.ACTION_VIEW, uri)); }
                    catch (ActivityNotFoundException ignored) {}
                }
                return true;
            }
            @Override public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest req) {
                Uri uri = req.getUrl();
                if (!isLocal(uri)) {
                    boolean module = "https".equals(uri.getScheme()) && "api.getbible.net".equals(uri.getAuthority()) &&
                        ("/v2/kjv.json".equals(uri.getPath()) || "/v2/asv.json".equals(uri.getPath()));
                    return module && !req.isForMainFrame() ? null : error(403, "Forbidden");
                }
                String path = uri.getPath();
                if (path == null || path.equals("/")) path = "/index.html";
                for (String segment : path.split("/")) {
                    if (segment.equals("..") || segment.equals(".")) return error(404, "Not Found");
                }
                try {
                    InputStream input = getAssets().open(path.substring(1));
                    String mime = mimeType(path);
                    Map<String,String> headers = new HashMap<>();
                    headers.put("Content-Security-Policy", "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; connect-src 'self' https://api.getbible.net; img-src 'self' data: blob:; worker-src 'self' blob:; object-src 'none'; frame-src 'none'; base-uri 'none'; form-action 'none'");
                    return new WebResourceResponse(mime, mime.startsWith("text/") || mime.equals("application/json") ? "UTF-8" : null, 200, "OK", headers, input);
                } catch (IOException e) { return error(404, "Not Found"); }
            }
        });
        setContentView(web);
        if (state != null && state.getString("export") != null) exportFile = new File(getCacheDir(), state.getString("export"));
        if (state == null || web.restoreState(state) == null) web.loadUrl("https://" + HOST + "/index.html");
    }

    private static boolean isLocal(Uri uri) {
        return "https".equals(uri.getScheme()) && HOST.equals(uri.getHost()) && uri.getUserInfo() == null && uri.getPort() == -1;
    }

    private static String mimeType(String path) {
        String ext = path.substring(path.lastIndexOf('.') + 1).toLowerCase(Locale.ROOT);
        switch (ext) {
            case "js": case "mjs": return "text/javascript";
            case "json": return "application/json";
            case "webmanifest": return "application/manifest+json";
            case "wasm": return "application/wasm";
            case "svg": return "image/svg+xml";
            case "woff2": return "font/woff2";
            default:
                String mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext);
                return mime != null ? mime : "application/octet-stream";
        }
    }

    private static WebResourceResponse error(int status, String reason) {
        return new WebResourceResponse("text/plain", "UTF-8", status, reason, Collections.emptyMap(), new ByteArrayInputStream(new byte[0]));
    }

    public final class Bridge {
        @JavascriptInterface public void setKeepAwake(boolean enabled) {
            runOnUiThread(() -> {
                if (enabled) getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                else getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
            });
        }

        @JavascriptInterface public void shareText(String text) {
            runOnUiThread(() -> {
                Intent send = new Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text);
                startActivity(Intent.createChooser(send, "Share"));
            });
        }

        @JavascriptInterface public void saveFile(String name, String content, String type) {
            runOnUiThread(() -> {
                if (exportFile != null) { message("Another rescue is underway."); return; }
                try {
                    exportFile = File.createTempFile("biblia-mentes-", ".tmp", getCacheDir());
                    try (Writer writer = new OutputStreamWriter(new FileOutputStream(exportFile), StandardCharsets.UTF_8)) { writer.write(content); }
                    Intent save = new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                        .setType(type.isEmpty() ? "application/json" : type).putExtra(Intent.EXTRA_TITLE, new File(name).getName());
                    startActivityForResult(save, SAVE);
                } catch (Exception e) { clearExport(); message("Save file cannot be started."); }
            });
        }

        @JavascriptInterface public void setReminder(int minute, String title, String body) {
            runOnUiThread(() -> {
                if (minute >= 0 && Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                    requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, 3);
                }
                Reminder.configure(Reader.this, minute, title, body);
            });
        }

        @JavascriptInterface public void request(String id, String url, String method, String token, String body) {
            io.execute(() -> {
                JSONObject detail = CommunityRequest.execute(Reader.this, id, url, method, token, body);
                runOnUiThread(() -> {
                    if (!isDestroyed()) web.evaluateJavascript("window.dispatchEvent(new CustomEvent('biblia-response',{detail:" + detail + "}))", null);
                });
            });
        }
    }

    private void message(String text) { Toast.makeText(this, text, Toast.LENGTH_LONG).show(); }
    private void clearExport() { if (exportFile != null) exportFile.delete(); exportFile = null; }

    @Override protected void onActivityResult(int code, int result, Intent data) {
        super.onActivityResult(code, result, data);
        Uri uri = result == RESULT_OK && data != null ? data.getData() : null;
        if (code == OPEN && picker != null) {
            picker.onReceiveValue(uri == null ? null : new Uri[]{uri});
            picker = null;
        }
        if (code == SAVE && exportFile != null) {
            if (uri != null) {
                try (InputStream in = new FileInputStream(exportFile); OutputStream out = getContentResolver().openOutputStream(uri, "wt")) {
                    if (out == null) throw new IOException();
                    byte[] buffer = new byte[16384];
                    for (int n; (n = in.read(buffer)) != -1;) out.write(buffer, 0, n);
                    message("Rescue complete.");
                } catch (IOException | SecurityException e) { message("File failed."); }
            }
            clearExport();
        }
    }
    @Override protected void onSaveInstanceState(Bundle state) {
        super.onSaveInstanceState(state);
        web.saveState(state);
        if (exportFile != null) state.putString("export", exportFile.getName());
    }
    @Override public void onBackPressed() {
        web.evaluateJavascript("window.dispatchEvent(new Event('biblia-back',{cancelable:true}))", result -> {
            if ("false".equals(result)) return;
            if (web.canGoBack()) web.goBack(); else super.onBackPressed();
        });
    }
    @Override protected void onDestroy() {
        io.shutdownNow();
        web.destroy();
        super.onDestroy();
    }
}
