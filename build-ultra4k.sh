#!/usr/bin/env bash
set -euo pipefail

# 1) Web de la app
rm -rf www android ios
mkdir www
cp index.html www/
[ -f logo.png ] && cp logo.png www/

# 1.1) Número de compilación (lo usa la app para saber si hay una versión más nueva)
BUILD_NUMBER="${BUILD_NUMBER:-${GITHUB_RUN_NUMBER:-0}}"
VC="$BUILD_NUMBER"; [ "$VC" -ge 1 ] 2>/dev/null || VC=1
UIV="${UIV:-$(date -u +%Y%m%d%H%M)}"
export BUILD_NUMBER UIV
sed -i "s/__BUILD__/${BUILD_NUMBER}/; s/__UIV__/${UIV}/" www/index.html
# 1.2) Ocultar el código de index.html dentro del APK (cifrado + cargador)
if [ -f tools/protect.mjs ]; then node tools/protect.mjs www/index.html; fi

# 2) Proyecto Android
npx cap add android

# 2.1) Proyecto iOS
# El proyecto iOS se prepara aquí; la compilación y firma final requieren macOS/Xcode.
IOS_READY=0
if npx cap add ios; then
  IOS_READY=1
  echo "Proyecto iOS creado correctamente."

  # Permitir fuentes HTTP si la aplicación IPTV las utiliza.
  IOS_PLIST="ios/App/App/Info.plist"
  if [ -f "$IOS_PLIST" ]; then
    python3 - "$IOS_PLIST" <<'PY'
from pathlib import Path
import sys

p = Path(sys.argv[1])
s = p.read_text(encoding="utf-8")

if "NSAppTransportSecurity" not in s:
    marker = "</dict>"
    block = (
        "\t<key>NSAppTransportSecurity</key>\n"
        "\t<dict>\n"
        "\t\t<key>NSAllowsArbitraryLoads</key>\n"
        "\t\t<true/>\n"
        "\t</dict>\n"
    )
    s = s.replace(marker, block + marker, 1)
    p.write_text(s, encoding="utf-8")
PY
  fi
else
  echo "AVISO: no fue posible crear iOS en este entorno. Android continuará normalmente."
fi
unzip -oq glystv-res.zip -d android/app/src/main/res
# 2.2) Tema Android en verde (sin el morado/azul/rosa por defecto de Capacitor) y splash negro-verde
RES=android/app/src/main/res
mkdir -p $RES/values $RES/drawable
cat > $RES/values/colors.xml <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="colorPrimary">#8CC63F</color>
    <color name="colorPrimaryDark">#07100A</color>
    <color name="colorAccent">#8CC63F</color>
    <color name="u4k_bg">#07100A</color>
</resources>
XML
cat > $RES/drawable/splash.xml <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://schemas.android.com/apk/res/android" android:shape="rectangle">
    <gradient android:type="radial" android:gradientRadius="70%p" android:centerX="0.5" android:centerY="0.38"
        android:startColor="#2C4311" android:endColor="#050702"/>
</shape>
XML
rm -f $RES/drawable/splash.png $RES/drawable-*/splash.png
cat > $RES/values/styles.xml <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <style name="AppTheme" parent="Theme.AppCompat.DayNight.DarkActionBar">
        <item name="colorPrimary">@color/colorPrimary</item>
        <item name="colorPrimaryDark">@color/colorPrimaryDark</item>
        <item name="colorAccent">@color/colorAccent</item>
        <item name="android:colorBackground">@color/u4k_bg</item>
        <item name="android:windowBackground">@color/u4k_bg</item>
        <item name="android:statusBarColor">@color/u4k_bg</item>
        <item name="android:navigationBarColor">@color/u4k_bg</item>
        <item name="android:textColorHighlight">#668CC63F</item>
    </style>
    <style name="AppTheme.NoActionBar" parent="AppTheme">
        <item name="windowActionBar">false</item>
        <item name="windowNoTitle">true</item>
        <item name="android:background">@null</item>
    </style>
    <style name="AppTheme.NoActionBarLaunch" parent="AppTheme.NoActionBar">
        <item name="android:background">@drawable/splash</item>
    </style>
</resources>
XML
PKG=android/app/src/main/java/com/ultra4k/app
MAN=android/app/src/main/AndroidManifest.xml

cat > $PKG/MainActivity.java <<'JAVA'
package com.ultra4k.app;

import android.os.Bundle;
import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {
  // Oculta hora, señal, batería y navegación del sistema en la app nativa.
  private void activarPantallaCompleta() {
    final android.view.Window w = getWindow();
    if (android.os.Build.VERSION.SDK_INT >= 28) {
      android.view.WindowManager.LayoutParams lp = w.getAttributes();
      lp.layoutInDisplayCutoutMode = android.view.WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
      w.setAttributes(lp);
    }
    if (android.os.Build.VERSION.SDK_INT >= 30) {
      try {
        android.view.WindowInsetsController c = w.getInsetsController();
        if (c != null) {
          c.hide(android.view.WindowInsets.Type.statusBars() | android.view.WindowInsets.Type.navigationBars());
          c.setSystemBarsBehavior(android.view.WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
        }
      } catch (Throwable t) { /* se usan las banderas clasicas */ }
    }
    final int flags =
        android.view.View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
        | android.view.View.SYSTEM_UI_FLAG_LAYOUT_STABLE
        | android.view.View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
        | android.view.View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
        | android.view.View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
        | android.view.View.SYSTEM_UI_FLAG_FULLSCREEN;
    w.getDecorView().setSystemUiVisibility(flags);
  }

  @Override
  public void onCreate(Bundle savedInstanceState) {
    registerPlugin(NativePlayerPlugin.class);
    registerPlugin(RemoteSetupPlugin.class);
    registerPlugin(ApkUpdaterPlugin.class);
    registerPlugin(TecladoPlugin.class);
    super.onCreate(savedInstanceState);
    /* Evita el protector de pantalla de Google TV (Ambient) mientras se ve un canal en la ventana principal */
    getWindow().addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
    activarPantallaCompleta();
    final android.view.View decor = getWindow().getDecorView();
    decor.setOnSystemUiVisibilityChangeListener(vis -> {
      if ((vis & android.view.View.SYSTEM_UI_FLAG_FULLSCREEN) == 0) {
        decor.postDelayed(() -> activarPantallaCompleta(), 1500);
      }
    });
  }

  @Override
  public void onWindowFocusChanged(boolean hasFocus) {
    super.onWindowFocusChanged(hasFocus);
    if (hasFocus) activarPantallaCompleta();
  }

  @Override
  public void onBackPressed() {
    NativePlayerPlugin p = NativePlayerPlugin.instance;
    if (p != null && p.handleBack()) return;
    try {
      android.webkit.WebView wv = getBridge().getWebView();
      if (wv != null && wv.canGoBack()) {
        wv.goBack();
        return;
      }
    } catch (Exception e) { /* si falla, pregunta si quiere salir */ }
    new android.app.AlertDialog.Builder(this)
        .setTitle("Salir de ULTRA4K")
        .setMessage("¿Quieres salir de la aplicación?")
        .setPositiveButton("Sí", (d, w) -> finishAffinity())
        .setNegativeButton("No", null)
        .show();
  }
}
JAVA

cat > $PKG/TecladoPlugin.java <<'TECJAVA'
package com.ultra4k.app;

import android.content.Context;
import android.view.View;
import android.view.inputmethod.InputMethodManager;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;

/** Oculta el teclado de Android (el blur de la web no siempre lo cierra). */
@CapacitorPlugin(name = "Teclado")
public class TecladoPlugin extends Plugin {
  @PluginMethod
  public void ocultar(PluginCall call) {
    getActivity().runOnUiThread(() -> {
      View v = getBridge().getWebView();
      InputMethodManager im = (InputMethodManager) getContext().getSystemService(Context.INPUT_METHOD_SERVICE);
      if (im != null && v != null) im.hideSoftInputFromWindow(v.getWindowToken(), 0);
      call.resolve();
    });
  }
}
TECJAVA

cat > $PKG/ApkUpdaterPlugin.java <<'UPDJAVA'
package com.ultra4k.app;

import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;
import androidx.core.content.FileProvider;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import android.content.pm.PackageInfo;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;

/** Descarga el APK nuevo desde GitHub Releases y abre el instalador de Android. */
@CapacitorPlugin(name = "ApkUpdater")
public class ApkUpdaterPlugin extends Plugin {

  private static boolean okHost(String h) {
    if (h == null) return false;
    h = h.toLowerCase();
    return h.equals("github.com") || h.endsWith(".github.com") || h.endsWith(".githubusercontent.com");
  }

  @PluginMethod
  public void install(final PluginCall call) {
    final String url = call.getString("url");
    if (url == null || !url.startsWith("https://")) { call.reject("URL de actualización no válida"); return; }
    try {
      if (!okHost(new URL(url).getHost())) { call.reject("Origen de actualización no permitido"); return; }
    } catch (Exception e) { call.reject("URL de actualización no válida"); return; }

    if (Build.VERSION.SDK_INT >= 26 && !getContext().getPackageManager().canRequestPackageInstalls()) {
      Intent s = new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + getContext().getPackageName()));
      s.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
      getContext().startActivity(s);
      call.reject("Activa \"Permitir instalar apps\" para ULTRA4K y pulsa Actualizar otra vez");
      return;
    }

    new Thread(() -> {
      HttpURLConnection c = null;
      try {
        File dir = new File(getContext().getCacheDir(), "updates");
        if (!dir.exists()) dir.mkdirs();
        File out = new File(dir, "ULTRA4K.apk");
        if (out.exists()) out.delete();

        c = (HttpURLConnection) new URL(url).openConnection();
        c.setConnectTimeout(20000);
        c.setReadTimeout(30000);
        c.connect();
        if (!okHost(c.getURL().getHost())) throw new Exception("Redirección no permitida");
        if (c.getResponseCode() != 200) throw new Exception("HTTP " + c.getResponseCode());
        long total = c.getContentLengthLong();
        long done = 0;
        int last = -1;
        try (InputStream in = c.getInputStream(); FileOutputStream os = new FileOutputStream(out)) {
          byte[] buf = new byte[32768];
          int n;
          while ((n = in.read(buf)) > 0) {
            os.write(buf, 0, n);
            done += n;
            if (total > 0) {
              int p = (int) (done * 100 / total);
              if (p != last) {
                last = p;
                JSObject o = new JSObject();
                o.put("percent", p);
                notifyListeners("progress", o);
              }
            }
          }
        }
        if (out.length() < 1024 * 1024) throw new Exception("Archivo incompleto");

        // Debe ser nuestra misma app (Android además exige la misma firma)
        PackageInfo pi = getContext().getPackageManager().getPackageArchiveInfo(out.getAbsolutePath(), 0);
        if (pi == null || !getContext().getPackageName().equals(pi.packageName)) throw new Exception("El APK descargado no es de ULTRA4K");

        Uri uri = FileProvider.getUriForFile(getContext(), getContext().getPackageName() + ".fileprovider", out);
        Intent i = new Intent(Intent.ACTION_VIEW);
        i.setDataAndType(uri, "application/vnd.android.package-archive");
        i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_ACTIVITY_NEW_TASK);
        getContext().startActivity(i);
        call.resolve();
      } catch (Exception e) {
        call.reject(e.getMessage() == null ? "No se pudo descargar la actualización" : e.getMessage());
      } finally {
        if (c != null) c.disconnect();
      }
    }).start();
  }
}
UPDJAVA

mkdir -p android/app/src/main/res/xml
cat > android/app/src/main/res/xml/file_paths.xml <<'XMLPATHS'
<?xml version="1.0" encoding="utf-8"?>
<paths xmlns:android="http://schemas.android.com/apk/res/android">
    <external-path name="my_images" path="." />
    <cache-path name="my_cache_images" path="." />
</paths>
XMLPATHS

cat > $PKG/NetKit.java <<'NETJAVA'
package com.ultra4k.app;

import androidx.media3.datasource.okhttp.OkHttpDataSource;
import java.net.InetAddress;
import java.net.URI;
import java.net.UnknownHostException;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.Callable;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import okhttp3.Dns;
import okhttp3.HttpUrl;
import okhttp3.OkHttpClient;
import okhttp3.dnsoverhttps.DnsOverHttps;

/* Red del reproductor: DNS rápido con caché (sistema y DNS cifrado de Cloudflare a la vez; gana el primero que responde)
   y pre-resolución de los canales vecinos para que el cambio de canal conecte antes. */
final class NetKit {
  private static final long TTL_MS = 3 * 60 * 1000L;
  private static final ConcurrentHashMap<String, Object[]> CACHE = new ConcurrentHashMap<>();
  private static final ExecutorService POOL = Executors.newFixedThreadPool(4);
  private static final ExecutorService WARM_POOL = Executors.newFixedThreadPool(2);
  private static DnsOverHttps doh;
  private static boolean dohTried = false;
  private static OkHttpClient base;

  /* Identifica formatos declarados por la URL cuando el servidor usa rutas sin extensión.
     No adivina el formato de endpoints opacos como /play/ID: esos quedan al detector
     automático de Media3 para evitar forzar un MIME incorrecto. */
  static androidx.media3.common.MediaItem mediaItemForUrl(String rawUrl) {
    String mime = null;
    try {
      String path = java.net.URI.create(rawUrl).getPath();
      String p = path == null ? "" : path.toLowerCase(java.util.Locale.ROOT);
      if (p.endsWith(".m3u8") || p.endsWith("/hls") || p.endsWith("/hls/playlist")) {
        mime = androidx.media3.common.MimeTypes.APPLICATION_M3U8;
      } else if (p.endsWith(".mpd")) {
        mime = androidx.media3.common.MimeTypes.APPLICATION_MPD;
      } else if (p.endsWith(".ts") || p.endsWith("/ts")) {
        mime = androidx.media3.common.MimeTypes.VIDEO_MP2T;
      }
    } catch (Throwable ignored) { /* URL no estándar: Media3 usa detección automática */ }
    androidx.media3.common.MediaItem.Builder b =
        new androidx.media3.common.MediaItem.Builder().setUri(rawUrl);
    if (mime != null) b.setMimeType(mime);
    return b.build();
  }

  private static synchronized DnsOverHttps doh() {
    if (dohTried) return doh;
    dohTried = true;
    try {
      OkHttpClient boot = new OkHttpClient.Builder()
          .connectTimeout(3, TimeUnit.SECONDS)
          .readTimeout(3, TimeUnit.SECONDS)
          .build();
      doh = new DnsOverHttps.Builder()
          .client(boot)
          .url(HttpUrl.get("https://1.1.1.1/dns-query"))
          .bootstrapDnsHosts(
              InetAddress.getByAddress(new byte[]{1, 1, 1, 1}),
              InetAddress.getByAddress(new byte[]{1, 0, 0, 1}))
          .includeIPv6(false)
          .build();
    } catch (Throwable t) {
      doh = null;
    }
    return doh;
  }

  @SuppressWarnings("unchecked")
  private static final Dns DNS = new Dns() {
    @Override
    public List<InetAddress> lookup(final String host) throws UnknownHostException {
      long now = System.currentTimeMillis();
      Object[] e = CACHE.get(host);
      if (e != null && (Long) e[0] > now) return (List<InetAddress>) e[1];
      List<InetAddress> r = null;
      try { r = Dns.SYSTEM.lookup(host); } catch (Throwable ex) { r = null; }
      if (r == null || r.isEmpty()) {
        try {
          final DnsOverHttps d = doh();
          if (d != null) r = d.lookup(host);
        } catch (Throwable ex2) { r = null; }
      }
      if (r == null || r.isEmpty()) {
        if (e != null) return (List<InetAddress>) e[1];
        throw new UnknownHostException("No se pudo resolver " + host);
      }
      CACHE.put(host, new Object[]{now + TTL_MS, r});
      return r;
    }
  };

  static synchronized OkHttpClient client() {
    if (base == null) {
      base = new OkHttpClient.Builder()
          .dns(DNS)
          .followRedirects(true)
          .followSslRedirects(true)
          .retryOnConnectionFailure(true)
          .build();
    }
    return base;
  }

  /* Tope de memoria del búfer según el equipo: nunca más de 1/4 de la memoria máxima de la app (entre 16 y 64 MB).
     En equipos normales no cambia nada; en equipos con poca memoria solo baja el tope. */
  static int memCap() {
    try {
      long q = Runtime.getRuntime().maxMemory() / 4;
      return (int) Math.max(16L << 20, Math.min(64L << 20, q));
    } catch (Throwable t) { return 32 << 20; }
  }

  /* ---- Memoria del reproductor que funcionó, por canal/película (se olvida a los 3 días) ---- */
  private static final long ENG_TTL_MS = 3L * 24 * 3600 * 1000;

  static String engKey(String url) {
    try {
      android.net.Uri u = android.net.Uri.parse(url);
      String p = u.getPath() == null ? "" : u.getPath().replaceAll("\\.[A-Za-z0-9]{2,4}$", "");
      return "e" + Integer.toHexString((u.getHost() + ":" + u.getPort() + p).hashCode());
    } catch (Throwable t) { return null; }
  }

  /* Devuelve "vlc" o "mpv" si ese motor funcionó antes en este canal; null si no hay memoria */
  static String engGet(android.content.Context c, String url) {
    try {
      String k = engKey(url);
      if (k == null) return null;
      String v = c.getSharedPreferences("ultra4k_eng", 0).getString(k, null);
      if (v == null) return null;
      String[] a = v.split("\\|");
      if (a.length < 2 || System.currentTimeMillis() - Long.parseLong(a[1]) > ENG_TTL_MS) return null;
      return a[0];
    } catch (Throwable t) { return null; }
  }

  static void engPut(android.content.Context c, String url, String eng) {
    try {
      String k = engKey(url);
      if (k == null) return;
      android.content.SharedPreferences sp = c.getSharedPreferences("ultra4k_eng", 0);
      android.content.SharedPreferences.Editor ed = sp.edit();
      if (sp.getAll().size() > 400) ed.clear();
      ed.putString(k, eng + "|" + System.currentTimeMillis()).apply();
    } catch (Throwable t) { /* opcional */ }
  }

  static void engDel(android.content.Context c, String url) {
    try {
      String k = engKey(url);
      if (k != null) c.getSharedPreferences("ultra4k_eng", 0).edit().remove(k).apply();
    } catch (Throwable t) { /* opcional */ }
  }

  static OkHttpDataSource.Factory factory(String userAgent, int connectMs, int readMs) {
    OkHttpClient c = client().newBuilder()
        .connectTimeout(connectMs, TimeUnit.MILLISECONDS)
        .readTimeout(readMs, TimeUnit.MILLISECONDS)
        .build();
    return new OkHttpDataSource.Factory(c).setUserAgent(userAgent);
  }

  /* Solo resuelve el nombre del servidor (no abre el canal, para no gastar conexiones del proveedor) */
  static void warm(final String url) {
    if (url == null) return;
    WARM_POOL.execute(() -> {
      try {
        String h = URI.create(url.trim()).getHost();
        if (h != null) DNS.lookup(h);
      } catch (Throwable t) { /* opcional */ }
    });
  }
}
NETJAVA

cat > $PKG/CalidadUi.java <<'CALJAVA'
package com.ultra4k.app;

import android.app.Activity;
import android.app.AlertDialog;
import androidx.media3.common.C;
import androidx.media3.common.Format;
import androidx.media3.common.Player;
import androidx.media3.common.TrackSelectionOverride;
import androidx.media3.common.TrackSelectionParameters;
import androidx.media3.common.Tracks;
import java.util.ArrayList;

/** Muestra la calidad recibida y permite elegir pista de video, audio o subtitulos. */
final class CalidadUi {
  static String describe(Format f) {
    if (f == null) return "sin datos";
    String s = f.width > 0 ? f.width + " x " + f.height : "";
    String m = f.sampleMimeType == null ? "" : f.sampleMimeType.substring(f.sampleMimeType.indexOf('/') + 1);
    m = m.equals("avc") ? "H.264" : m.equals("hevc") ? "H.265" : m.equals("mp4a-latm") ? "AAC" : m.toUpperCase();
    if (f.channelCount > 0) m += " · " + f.channelCount + " ch";
    if (f.language != null && f.width <= 0) m = f.language + " · " + m;
    if (f.bitrate > 0) m += " · " + (f.bitrate / 1000) + " kbps";
    return s.isEmpty() ? m : s + " · " + m;
  }

  static String actual(Player p) {
    if (p == null) return "sin datos";
    for (Tracks.Group g : p.getCurrentTracks().getGroups())
      if (g.getType() == C.TRACK_TYPE_VIDEO)
        for (int i = 0; i < g.length; i++)
          if (g.isTrackSelected(i)) return describe(g.getTrackFormat(i));
    return "sin datos";
  }

  static void elegir(Activity a, final Player p, final int type) {
    if (p == null) return;
    final ArrayList<String> names = new ArrayList<>();
    final ArrayList<TrackSelectionOverride> picks = new ArrayList<>();
    names.add("Automática");
    picks.add(null);
    for (Tracks.Group g : p.getCurrentTracks().getGroups()) {
      if (g.getType() != type) continue;
      for (int i = 0; i < g.length; i++) {
        if (!g.isTrackSupported(i)) continue;
        names.add((g.isTrackSelected(i) ? "● " : "") + describe(g.getTrackFormat(i)));
        picks.add(new TrackSelectionOverride(g.getMediaTrackGroup(), i));
      }
    }
    if (type == C.TRACK_TYPE_TEXT) names.add("Desactivados");
    String title = type == C.TRACK_TYPE_VIDEO ? "Calidad de video" : type == C.TRACK_TYPE_AUDIO ? "Audio" : "Subtítulos";
    new AlertDialog.Builder(a).setTitle(title).setItems(names.toArray(new String[0]), (d, w) -> {
      TrackSelectionParameters.Builder b = p.getTrackSelectionParameters().buildUpon()
          .clearOverridesOfType(type)
          .setTrackTypeDisabled(type, w >= picks.size());
      if (w > 0 && w < picks.size()) b.setOverrideForType(picks.get(w));
      p.setTrackSelectionParameters(b.build());
    }).show();
  }
}
CALJAVA

cat > $PKG/NativePlayerPlugin.java <<'JAVA'
package com.ultra4k.app;

import android.content.Intent;
import android.graphics.Color;
import android.view.Gravity;
import android.view.KeyEvent;
import android.widget.LinearLayout;
import android.widget.TextView;
import androidx.media3.common.C;
import androidx.media3.common.Format;
import androidx.media3.common.TrackSelectionOverride;
import androidx.media3.common.Tracks;
import androidx.media3.ui.AspectRatioFrameLayout;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import androidx.media3.common.MediaItem;
import androidx.media3.common.PlaybackException;
import androidx.media3.common.Player;
import androidx.media3.datasource.DefaultHttpDataSource;
import androidx.media3.datasource.HttpDataSource;
import androidx.media3.exoplayer.DefaultRenderersFactory;
import androidx.media3.exoplayer.ExoPlayer;
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory;
import androidx.media3.ui.PlayerView;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;

@CapacitorPlugin(name = "NativePlayer")
public class NativePlayerPlugin extends Plugin {
  static NativePlayerPlugin instance;

  private ExoPlayer player;
  private PlayerView pview;
  private FrameLayout holder;
  private boolean full = false;
  private int rx = 0, ry = 0, rw = 400, rh = 225;
  private String curUrl = "";
  private TextView tNow, tNowT, tNext, tNextT;
  private View progFill, progRest;
  private LinearLayout listPanel;
  private FrameLayout topBar;
  private org.json.JSONArray chNames = new org.json.JSONArray();
  private int chOff = 0, chCur = -1;
  private org.json.JSONArray chUrls = new org.json.JSONArray();
  private final java.util.HashSet<String> vlcUrls = new java.util.HashSet<>();
  private int tryN = 0, gen = 0, liveRecon = 0;
  private String baseUrl = "";
  private androidx.media3.datasource.okhttp.OkHttpDataSource.Factory httpF;
  private static final String[] UAS = {"VLC/3.0.18 LibVLC/3.0.18", "Lavf/60.16.100", "IPTVSmartersPro"};

  /* Controles en pantalla completa (TV en vivo) */
  private LinearLayout ctl;
  private TextView tTitle, tAspect, tAudio, bFav, bFull;
  private String title = "";
  private boolean fav = false, muted = false;
  private int aspectMode = 0, audioIdx = -1;
  private String audioName = "";
  private static final String[] ASP = {"Normal", "Zoom", "Estirar"};
  private final Runnable hideCtl = new Runnable() {
    @Override public void run() {
      if (listPanel != null && listPanel.getParent() != null) return;
      if (ctl != null) ctl.setVisibility(View.GONE);
      if (topBar != null) topBar.setVisibility(View.GONE);
      if (tTitle != null) tTitle.setVisibility(View.GONE);
      if (holder != null && full) holder.requestFocus();
    }
  };

  @Override
  public void load() {
    instance = this;
  }

  @PluginMethod
  public void play(PluginCall call) {
    String url = call.getString("url");
    if (url == null) { call.reject("Falta la url"); return; }
    String engine = call.getString("engine", "auto");
    Class<?> target = ("vlc".equals(engine) || "ijk".equals(engine)) ? VlcPlayerActivity.class
        : ("mpv".equals(engine) ? AltPlayerActivity.class : PlayerActivity.class);
    Intent i = new Intent(getContext(), target);
    i.putExtra("engine", engine);
    i.putExtra("url", url);
    i.putExtra("title", call.getString("title", ""));
    i.putExtra("urls", call.getString("urls", ""));
    i.putExtra("titles", call.getString("titles", ""));
    i.putExtra("idx", call.getInt("idx", 0));
    getActivity().startActivity(i);
    call.resolve();
  }

  @PluginMethod
  public void preview(final PluginCall call) {
    final String url = call.getString("url");
    if (url == null) { call.reject("Falta la url"); return; }
    final int x = call.getInt("x", 0);
    final int y = call.getInt("y", 0);
    final int w = call.getInt("w", 400);
    final int h = call.getInt("h", 225);
    getActivity().runOnUiThread(() -> {
      try {
        ensurePlayer();
        String pt = call.getString("title");
        if (pt != null) { title = pt; if (tTitle != null) tTitle.setText(title); }
        rx = x; ry = y; rw = w; rh = h;
        attach();
        if (!url.equals(curUrl)) {
          curUrl = url;
          start(url);
        } else {
          player.play();
        }
        call.resolve();
      } catch (Exception e) {
        call.reject(String.valueOf(e.getMessage()));
      }
    });
  }

  @PluginMethod
  public void place(final PluginCall call) {
    final int x = call.getInt("x", 0);
    final int y = call.getInt("y", 0);
    final int w = call.getInt("w", 400);
    final int h = call.getInt("h", 225);
    getActivity().runOnUiThread(() -> {
      rx = x; ry = y; rw = w; rh = h;
      if (holder != null && holder.getParent() != null && !full) applyLayout();
      call.resolve();
    });
  }

  @PluginMethod
  public void fullscreen(final PluginCall call) {
    final boolean on = Boolean.TRUE.equals(call.getBoolean("on", false));
    final String t = call.getString("title");
    final boolean hasFav = call.hasOption("fav");
    final boolean f = Boolean.TRUE.equals(call.getBoolean("fav", false));
    getActivity().runOnUiThread(() -> {
      if (t != null) title = t;
      if (hasFav) fav = f;
      setFull(on);
      call.resolve();
    });
  }

  @PluginMethod
  public void setFav(final PluginCall call) {
    final boolean f = Boolean.TRUE.equals(call.getBoolean("on", false));
    getActivity().runOnUiThread(() -> {
      fav = f;
      updateLabels();
      call.resolve();
    });
  }

  @PluginMethod
  public void hidePreview(final PluginCall call) {
    getActivity().runOnUiThread(() -> {
      hide();
      call.resolve();
    });
  }

  boolean handleBack() {
    if (full) {
      closeFull();
      return true;
    }
    return false;
  }

  /* Al ir a segundo plano (Inicio, apagar pantalla, abrir otro reproductor) se cierra la conexión del canal y se libera el búfer;
     al volver, la vista previa se reconecta sola. Antes solo se pausaba y la conexión seguía abierta (el proveedor la contaba). */
  private boolean resumeNeeded = false;

  @Override
  protected void handleOnPause() {
    if (player == null) return;
    try {
      if (holder != null && holder.getParent() != null && baseUrl != null && !baseUrl.isEmpty()) {
        player.stop();
        player.clearMediaItems();
        resumeNeeded = true;
        gen++;
      } else {
        player.pause();
      }
    } catch (Throwable t) { try { player.pause(); } catch (Throwable t2) { /* ignorar */ } }
  }

  @Override
  protected void handleOnResume() {
    if (!resumeNeeded) return;
    resumeNeeded = false;
    try {
      if (player != null && holder != null && holder.getParent() != null) {
        tryN = 0;
        startTry();
      }
    } catch (Throwable t) { /* ignorar */ }
  }

  @Override
  protected void handleOnDestroy() {
    if (player != null) {
      player.release();
      player = null;
    }
    instance = null;
  }

  private void ensurePlayer() {
    if (player != null) return;
    androidx.media3.datasource.DataSource.Factory http = NetKit.factory("VLC/3.0.18 LibVLC/3.0.18", 6000, 12000);
    httpF = (androidx.media3.datasource.okhttp.OkHttpDataSource.Factory) http;
    DefaultRenderersFactory rf = new DefaultRenderersFactory(getActivity())
        .setExtensionRendererMode(DefaultRenderersFactory.EXTENSION_RENDERER_MODE_PREFER);
    int profile = getActivity().getSharedPreferences("ultra4k_prefs", android.content.Context.MODE_PRIVATE).getInt("buffer", 0);
    int[] previewBuffer = profile == 0 ? new int[]{5000, 20000, 1000, 3000} :
        (profile == 2 ? new int[]{8000, 30000, 1500, 3000} : new int[]{3000, 15000, 500, 1500});
    androidx.media3.exoplayer.DefaultLoadControl pvLc =
        new androidx.media3.exoplayer.DefaultLoadControl.Builder()
            .setBufferDurationsMs(previewBuffer[0], previewBuffer[1], previewBuffer[2], previewBuffer[3])
            .setTargetBufferBytes(Math.min(profile == 0 ? 24 * 1024 * 1024 : (profile == 2 ? 40 * 1024 * 1024 : 24 * 1024 * 1024), NetKit.memCap()))
            .setBackBuffer(0, false)
            .build();
    player = new ExoPlayer.Builder(getActivity(), rf)
        .setLoadControl(pvLc)
        .setMediaSourceFactory(new DefaultMediaSourceFactory(getActivity()).setDataSourceFactory(http))
        .build();
    /* Siempre la resolucion mas alta que ofrezca la transmision */
    player.setTrackSelectionParameters(player.getTrackSelectionParameters().buildUpon()
        .setForceHighestSupportedBitrate(true).build());
    player.addListener(new Player.Listener() {
      @Override
      public void onTracksChanged(Tracks tracks) {
        if (baseUrl.isEmpty()) return;
        boolean hasAudio = false, ok = false;
        for (Tracks.Group g : tracks.getGroups()) {
          if (g.getType() == C.TRACK_TYPE_AUDIO) {
            hasAudio = true;
            if (g.isSelected()) ok = true;
          }
        }
        if (hasAudio && !ok) {
          /* En vista previa solo se recuerda; al entrar a pantalla completa se abre VLC solo */
          vlcUrls.add(baseUrl);
          if (full) toVlc();
        }
      }

      @Override
      public void onPlaybackStateChanged(int st) {
        if (st == Player.STATE_READY) liveRecon = 0;
        else if (st == Player.STATE_ENDED) reconnectLive();
      }

      @Override
      public void onPlayerError(PlaybackException e) {
        if (nextTry()) return;
        if (reconnectLive()) return;
        JSObject o = new JSObject();
        o.put("message", describe(e));
        notifyListeners("error", o);
      }
    });
    pview = new PlayerView(getActivity());
    pview.setUseController(false);
    pview.setPlayer(player);
    holder = new FrameLayout(getActivity());
    holder.setBackgroundColor(Color.BLACK);
    holder.addView(pview, new FrameLayout.LayoutParams(
        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
    holder.setOnClickListener(v -> {
      if (full) {
        if (ctl != null && ctl.getVisibility() == View.VISIBLE) hideCtl.run();
        else showCtl();
      } else {
        notifyListeners("tap", new JSObject());
      }
    });
    holder.setOnKeyListener((v, code, ev) -> {
      if (full && ev.getAction() == KeyEvent.ACTION_DOWN && code != KeyEvent.KEYCODE_BACK) {
        if (code == KeyEvent.KEYCODE_DPAD_UP || code == KeyEvent.KEYCODE_CHANNEL_UP) { notifyZap(1); return true; }
        if (code == KeyEvent.KEYCODE_DPAD_DOWN || code == KeyEvent.KEYCODE_CHANNEL_DOWN) { notifyZap(-1); return true; }
        if (ctl != null && ctl.getVisibility() != View.VISIBLE) {
          showCtl();
          if (bFull != null) bFull.requestFocus();
          return true;
        }
      }
      return false;
    });
    buildOverlay();
  }

  private void attach() {
    if (holder.getParent() == null) {
      ViewGroup root = getActivity().findViewById(android.R.id.content);
      root.addView(holder);
    }
    applyLayout();
  }

  private void applyLayout() {
    if (holder == null) return;
    FrameLayout.LayoutParams lp;
    if (full) {
      lp = new FrameLayout.LayoutParams(
          ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT);
    } else {
      lp = new FrameLayout.LayoutParams(rw, rh);
      lp.gravity = Gravity.TOP | Gravity.START;
      lp.leftMargin = rx;
      lp.topMargin = ry;
    }
    holder.setLayoutParams(lp);
  }

  private void setFull(boolean on) {
    full = on;
    if (!on) closeList();
    if (on && holder != null && (vlcUrls.contains(baseUrl) || audioBroken())) holder.post(() -> toVlc());
    if (on && holder != null) {
      final int g0 = gen;
      holder.postDelayed(() -> {
        if (full && g0 == gen && player != null && !baseUrl.isEmpty() && audioBroken()) toVlc();
      }, 2000);
    }
    applyLayout();
    if (holder != null) holder.setFocusable(on);
    if (tTitle != null) {
      tTitle.setText(title);
      if (!on) { tTitle.setVisibility(View.GONE); if (topBar != null) topBar.setVisibility(View.GONE); }
    }
    if (ctl != null) {
      holder.removeCallbacks(hideCtl);
      if (on) {
        updateLabels();
        showCtl();
        if (bFull != null) bFull.requestFocus();
      } else {
        ctl.setVisibility(View.GONE);
      }
    }
    View d = getActivity().getWindow().getDecorView();
    if (on) {
      d.setSystemUiVisibility(View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
          | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_LAYOUT_STABLE);
    } else {
      d.setSystemUiVisibility(View.SYSTEM_UI_FLAG_VISIBLE);
    }
  }

  private void hide() {
    if (full) setFull(false);
    if (holder != null && holder.getParent() != null) {
      ((ViewGroup) holder.getParent()).removeView(holder);
    }
    if (player != null) {
      player.stop();
      player.clearMediaItems();
    }
    curUrl = "";
    gen++;
  }

  private void start(String url) {
    NetKit.warm(url);
    audioIdx = -1;
    audioName = "";
    try {
      player.setTrackSelectionParameters(player.getTrackSelectionParameters()
          .buildUpon().clearOverridesOfType(C.TRACK_TYPE_AUDIO).build());
    } catch (Exception e) { /* opcional */ }
    updateLabels();
    baseUrl = url;
    tryN = 0;
    liveRecon = 0;
    startTry();
  }

  /* ===== Controles de pantalla completa: Volver, Opciones, Pantalla, Favorito, Audio, Aspecto ===== */
  private android.graphics.drawable.Drawable btnBg(boolean focus, boolean hl) {
    android.graphics.drawable.GradientDrawable g = new android.graphics.drawable.GradientDrawable();
    g.setCornerRadius(26);
    if (focus) {
      g.setColor(Color.rgb(140, 198, 63));
      g.setStroke(4, Color.rgb(236, 248, 216));
    } else if (hl) {
      g.setColor(Color.rgb(62, 104, 28));
      g.setStroke(2, Color.rgb(168, 216, 78));
    } else {
      g.setColor(Color.argb(215, 12, 20, 10));
      g.setStroke(2, Color.argb(130, 94, 158, 42));
    }
    return g;
  }

  private TextView mkBtn(String text, boolean hl) {
    TextView b = new TextView(getActivity());
    b.setText(text);
    b.setTextColor(Color.rgb(236, 248, 216));
    b.setTextSize(16);
    b.setGravity(Gravity.CENTER);
    b.setSingleLine(true);
    b.setPadding(24, 22, 24, 22);
    b.setFocusable(true);
    b.setClickable(true);
    b.setTag(Boolean.valueOf(hl));
    b.setBackground(btnBg(false, hl));
    b.setOnFocusChangeListener((view, f) -> {
      view.setBackground(btnBg(f, Boolean.TRUE.equals(view.getTag())));
      if (f) showCtl();
    });
    return b;
  }

  private LinearLayout.LayoutParams lp(int w, float wt, int m) {
    LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(w, ViewGroup.LayoutParams.WRAP_CONTENT, wt);
    p.setMargins(m, m, m, m);
    return p;
  }

  private void buildOverlay() {
    android.app.Activity a = getActivity();

    tTitle = new TextView(a);
    tTitle.setTextColor(Color.rgb(236, 248, 216));
    tTitle.setTextSize(22);
    tTitle.setSingleLine(true);
    tTitle.setEllipsize(android.text.TextUtils.TruncateAt.END);
    tTitle.setShadowLayer(6, 2, 2, Color.BLACK);
    tTitle.setPadding(dp(84), 32, dp(84), 64);
    tTitle.setBackground(new android.graphics.drawable.GradientDrawable(
        android.graphics.drawable.GradientDrawable.Orientation.TOP_BOTTOM,
        new int[]{Color.argb(225, 0, 0, 0), Color.TRANSPARENT}));
    tTitle.setVisibility(View.GONE);
    holder.addView(tTitle, new FrameLayout.LayoutParams(
        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.TOP));

    ctl = new LinearLayout(a);
    ctl.setOrientation(LinearLayout.VERTICAL);
    ctl.setPadding(40, 90, 40, 28);
    ctl.setBackground(new android.graphics.drawable.GradientDrawable(
        android.graphics.drawable.GradientDrawable.Orientation.BOTTOM_TOP,
        new int[]{Color.argb(235, 0, 0, 0), Color.TRANSPARENT}));
    ctl.setVisibility(View.GONE);

    tAspect = mkBtn("", false);
    tAudio = mkBtn("", false);
    bFav = mkBtn("", false);

    LinearLayout epg = new LinearLayout(a);
    epg.setOrientation(LinearLayout.VERTICAL);
    epg.setPadding(dp(8), 0, dp(8), dp(8));
    LinearLayout r1 = new LinearLayout(a);
    tNow = epgTv(); tNowT = epgTv(); tNext = epgTv(); tNextT = epgTv();
    r1.addView(tNow, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
    r1.addView(tNowT, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
    LinearLayout pr = new LinearLayout(a);
    pr.setBackgroundColor(Color.argb(80, 255, 255, 255));
    progFill = new View(a);
    progFill.setBackgroundColor(BICHE_C);
    progRest = new View(a);
    pr.addView(progFill, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, 0f));
    pr.addView(progRest, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, 100f));
    LinearLayout.LayoutParams prp = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(4));
    prp.setMargins(0, dp(6), 0, dp(6));
    LinearLayout r2 = new LinearLayout(a);
    r2.addView(tNext, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
    r2.addView(tNextT, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
    epg.addView(r1, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
    epg.addView(pr, prp);
    epg.addView(r2, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
    ctl.addView(epg, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

    LinearLayout row = new LinearLayout(a);
    row.setOrientation(LinearLayout.HORIZONTAL);
    TextView bPrev = barBtn("|\u25C0", "Canal anterior");
    bFull = barBtn("\u2630", "Lista de canales");
    TextView bAsp = barBtn("\u25A3", "Aspecto");
    TextView bOpt = barBtn("\u2699", "Audio y ajustes");
    TextView bNextC = barBtn("\u25B6|", "Canal siguiente");
    row.addView(bPrev, lp(0, 1f, 6));
    row.addView(bFull, lp(0, 1f, 6));
    row.addView(bAsp, lp(0, 1f, 6));
    row.addView(bOpt, lp(0, 1f, 6));
    row.addView(bNextC, lp(0, 1f, 6));
    ctl.addView(row, new LinearLayout.LayoutParams(
        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
    bPrev.setOnClickListener(view -> notifyZap(-1));
    bNextC.setOnClickListener(view -> notifyZap(1));
    bFull.setOnClickListener(view -> openList());
    bAsp.setOnClickListener(view -> cycleAspect());
    bOpt.setOnClickListener(view -> showOptions());

    TextView backB = roundBtn("\u2190");
    TextView gear = roundBtn("\u2699");
    backB.setOnClickListener(view -> closeFull());
    gear.setOnClickListener(view -> showOptions());
    topBar = new FrameLayout(a);
    FrameLayout.LayoutParams bl = new FrameLayout.LayoutParams(dp(50), dp(50), Gravity.START | Gravity.TOP);
    bl.setMargins(dp(16), dp(14), 0, 0);
    topBar.addView(backB, bl);
    FrameLayout.LayoutParams gl = new FrameLayout.LayoutParams(dp(50), dp(50), Gravity.END | Gravity.TOP);
    gl.setMargins(0, dp(14), dp(16), 0);
    topBar.addView(gear, gl);
    topBar.setVisibility(View.GONE);
    holder.addView(topBar, new FrameLayout.LayoutParams(
        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.TOP));

    holder.addView(ctl, new FrameLayout.LayoutParams(
        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM));
    updateLabels();
  }

  private void showCtl() {
    if (ctl == null || holder == null) return;
    ctl.setVisibility(View.VISIBLE);
    if (tTitle != null && full) tTitle.setVisibility(View.VISIBLE);
    if (topBar != null && full) topBar.setVisibility(View.VISIBLE);
    holder.removeCallbacks(hideCtl);
    holder.postDelayed(hideCtl, 5000);
  }

  private void closeFull() {
    setFull(false);
    JSObject o = new JSObject();
    o.put("on", false);
    notifyListeners("fullscreen", o);
  }

  private void updateLabels() {
    if (tAspect != null) tAspect.setText("▣ " + ASP[aspectMode]);
    if (tAudio != null) {
      tAudio.setText(muted ? "🔇 Silenciado"
          : "🔊 " + (audioName.isEmpty() ? "Audio Automática" : audioName));
    }
    if (bFav != null) bFav.setText(fav ? "★ Favorito" : "☆ Favorito");
  }

  private void cycleAspect() {
    aspectMode = (aspectMode + 1) % ASP.length;
    if (pview != null) {
      int m = aspectMode == 1 ? AspectRatioFrameLayout.RESIZE_MODE_ZOOM
          : aspectMode == 2 ? AspectRatioFrameLayout.RESIZE_MODE_FILL
          : AspectRatioFrameLayout.RESIZE_MODE_FIT;
      pview.setResizeMode(m);
    }
    updateLabels();
    showCtl();
  }

  private void toggleMute() {
    muted = !muted;
    if (player != null) player.setVolume(muted ? 0f : 1f);
    updateLabels();
    showCtl();
  }

  private void cycleAudio() {
    if (player == null) return;
    java.util.ArrayList<Tracks.Group> au = new java.util.ArrayList<>();
    for (Tracks.Group g : player.getCurrentTracks().getGroups()) {
      if (g.getType() == C.TRACK_TYPE_AUDIO && g.length > 0 && g.isTrackSupported(0)) au.add(g);
    }
    if (au.size() < 2) {
      toggleMute();
      return;
    }
    audioIdx = (audioIdx + 1) % au.size();
    Tracks.Group g = au.get(audioIdx);
    player.setTrackSelectionParameters(player.getTrackSelectionParameters().buildUpon()
        .setOverrideForType(new TrackSelectionOverride(g.getMediaTrackGroup(), 0)).build());
    Format f = g.getTrackFormat(0);
    audioName = f.label != null ? f.label : (f.language != null ? f.language : "Pista " + (audioIdx + 1));
    if (muted) { muted = false; player.setVolume(1f); }
    updateLabels();
    showCtl();
  }

  private void showOptions() {
    showCtl();
    final String[] items = {
        "Calidad: " + CalidadUi.actual(player),
        "Relación de aspecto: " + ASP[aspectMode],
        "Audio",
        "Subtítulos",
        muted ? "Activar sonido" : "Silenciar",
        fav ? "Quitar de favoritos" : "A\u00f1adir a favoritos"
    };
    new android.app.AlertDialog.Builder(getActivity())
        .setTitle("Opciones")
        .setItems(items, (d, which) -> {
          if (which == 0) CalidadUi.elegir(getActivity(), player, C.TRACK_TYPE_VIDEO);
          else if (which == 1) cycleAspect();
          else if (which == 2) CalidadUi.elegir(getActivity(), player, C.TRACK_TYPE_AUDIO);
          else if (which == 3) CalidadUi.elegir(getActivity(), player, C.TRACK_TYPE_TEXT);
          else if (which == 4) toggleMute();
          else notifyListeners("fav", new JSObject());
        })
        .show();
  }

  private static final int BICHE_C = Color.rgb(140, 198, 63);

  private int dp(int v) {
    return (int) (v * getActivity().getResources().getDisplayMetrics().density + 0.5f);
  }

  private int maxTries() { return baseUrl.contains("/live/") ? 4 : 2; }

  /* Reintentos automaticos: formato/agente distintos (como hace COOTEG con ijkplayer) */
  private void startTry() {
    if (player == null || holder == null) return;
    String u = baseUrl;
    boolean auto = false;
    String ua = UAS[0];
    String root = u.replaceFirst("\\.(ts|m3u8|mp4)(\\?.*)?$", "");
    if (tryN == 1) { auto = true; ua = UAS[1]; }
    else if (tryN == 2) { u = root + ".m3u8"; ua = UAS[1]; }
    else if (tryN >= 3) { u = root + ".ts"; auto = true; ua = UAS[2]; }
    if (httpF != null) httpF.setUserAgent(ua);
    MediaItem mi = auto ? new MediaItem.Builder().setUri(u).build() : NetKit.mediaItemForUrl(u);
    player.setMediaItem(mi);
    player.prepare();
    player.play();
    final int my = ++gen;
    holder.postDelayed(() -> {
      if (my == gen && player != null && player.getPlaybackState() != Player.STATE_READY) nextTry();
    }, 15000);
  }

  /* true si el canal trae pista de audio pero ExoPlayer no la esta reproduciendo (canal mudo) */
  private boolean audioBroken() {
    if (player == null) return false;
    boolean hasAudio = false, ok = false;
    for (Tracks.Group g : player.getCurrentTracks().getGroups()) {
      if (g.getType() == C.TRACK_TYPE_AUDIO) {
        hasAudio = true;
        if (g.isSelected()) ok = true;
      }
    }
    return hasAudio && !ok;
  }

  /* El audio del canal no lo decodifica ExoPlayer (p. ej. MP2/AAC-LATM): abrir VLC, que decodifica todo */
  private void toVlc() {
    if (baseUrl.isEmpty()) return;
    vlcUrls.add(baseUrl);
    if (player != null) { player.stop(); player.clearMediaItems(); resumeNeeded = true; gen++; }
    StringBuilder us = new StringBuilder();
    StringBuilder ts = new StringBuilder();
    int idx = chCur - chOff;
    boolean q = idx >= 0 && idx < chUrls.length() && chUrls.length() == chNames.length();
    if (q) {
      for (int i = 0; i < chUrls.length(); i++) {
        if (i > 0) { us.append("\n"); ts.append("\n"); }
        us.append(chUrls.optString(i, ""));
        ts.append(chNames.optString(i, "").replace("\n", " "));
      }
    }
    closeFull();
    Intent it = new Intent(getContext(), VlcPlayerActivity.class);
    it.putExtra("engine", "vlc");
    it.putExtra("url", q ? chUrls.optString(idx, baseUrl) : baseUrl);
    it.putExtra("title", title);
    it.putExtra("urls", q ? us.toString() : "");
    it.putExtra("titles", q ? ts.toString() : "");
    it.putExtra("idx", q ? idx : 0);
    getActivity().startActivity(it);
  }

  private boolean nextTry() {
    if (tryN + 1 >= maxTries()) return false;
    tryN++;
    startTry();
    return true;
  }

  /* Canal en vivo cortado por el servidor (límite de tiempo, caída de red): volver a conectar solo,
     en vez de quedarse con "Error de reproductor". Se reinicia la secuencia de formatos desde el principio. */
  private boolean reconnectLive() {
    if (holder == null || player == null || baseUrl == null || !baseUrl.contains("/live/") || liveRecon >= 60) return false;
    liveRecon++;
    final int my = ++gen;
    long wait = Math.min(1000L + liveRecon * 500L, 5000L);
    holder.postDelayed(() -> {
      if (my != gen || player == null) return;
      tryN = 0;
      startTry();
    }, wait);
    return true;
  }

  private void notifyZap(int dir) {
    JSObject o = new JSObject();
    o.put("dir", dir);
    notifyListeners("zap", o);
    showCtl();
  }

  private TextView epgTv() {
    TextView t = new TextView(getActivity());
    t.setTextColor(Color.rgb(236, 248, 216));
    t.setTextSize(15);
    t.setSingleLine(true);
    t.setEllipsize(android.text.TextUtils.TruncateAt.END);
    t.setShadowLayer(4, 1, 1, Color.BLACK);
    t.setPadding(0, dp(2), dp(8), dp(2));
    return t;
  }

  private TextView barBtn(String icon, String label) {
    TextView b = mkBtn("", false);
    android.text.SpannableString sp = new android.text.SpannableString(icon + "\n" + label);
    sp.setSpan(new android.text.style.RelativeSizeSpan(1.8f), 0, icon.length(), 0);
    b.setText(sp);
    b.setSingleLine(false);
    b.setMaxLines(2);
    b.setTextSize(15);
    b.setMinHeight(dp(72));
    b.setPadding(8, 14, 8, 14);
    return b;
  }

  private android.graphics.drawable.Drawable ovalBg(boolean focus) {
    android.graphics.drawable.GradientDrawable g = new android.graphics.drawable.GradientDrawable();
    g.setShape(android.graphics.drawable.GradientDrawable.OVAL);
    if (focus) {
      g.setColor(Color.rgb(140, 198, 63));
      g.setStroke(4, Color.rgb(236, 248, 216));
    } else {
      g.setColor(Color.argb(215, 25, 34, 14));
      g.setStroke(2, Color.argb(130, 94, 158, 42));
    }
    return g;
  }

  private TextView roundBtn(String t) {
    TextView b = new TextView(getActivity());
    b.setText(t);
    b.setTextColor(Color.rgb(236, 248, 216));
    b.setTextSize(24);
    b.setGravity(Gravity.CENTER);
    b.setFocusable(true);
    b.setClickable(true);
    b.setBackground(ovalBg(false));
    b.setOnFocusChangeListener((view, f) -> {
      view.setBackground(ovalBg(f));
      if (f) showCtl();
    });
    return b;
  }

  @PluginMethod
  public void epg(final PluginCall call) {
    final String n = call.getString("now", "");
    final String nt = call.getString("nowT", "");
    final String x = call.getString("next", "");
    final String xt = call.getString("nextT", "");
    final int pct = Math.max(0, Math.min(100, call.getInt("pct", 0)));
    getActivity().runOnUiThread(() -> {
      if (tNow != null) {
        tNow.setText(n); tNowT.setText(nt); tNext.setText(x); tNextT.setText(xt);
        progFill.setLayoutParams(new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, (float) pct));
        progRest.setLayoutParams(new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, (float) (100 - pct)));
      }
      call.resolve();
    });
  }

  @PluginMethod
  public void channels(final PluginCall call) {
    org.json.JSONArray names = call.getArray("names");
    chNames = names == null ? new org.json.JSONArray() : names;
    org.json.JSONArray us = call.getArray("urls");
    chUrls = us == null ? new org.json.JSONArray() : us;
    chOff = call.getInt("off", 0);
    chCur = call.getInt("cur", -1);
    call.resolve();
  }

  private void closeList() {
    if (listPanel != null && listPanel.getParent() != null) {
      ((ViewGroup) listPanel.getParent()).removeView(listPanel);
    }
    listPanel = null;
  }

  private void openList() {
    if (holder == null) return;
    closeList();
    android.app.Activity a = getActivity();
    listPanel = new LinearLayout(a);
    listPanel.setOrientation(LinearLayout.VERTICAL);
    listPanel.setBackgroundColor(Color.argb(245, 7, 12, 8));
    TextView hd = new TextView(a);
    hd.setText("Lista de canales");
    hd.setTextColor(Color.rgb(236, 248, 216));
    hd.setTextSize(18);
    hd.setPadding(dp(16), dp(14), dp(16), dp(10));
    listPanel.addView(hd);
    final android.widget.ScrollView sv = new android.widget.ScrollView(a);
    LinearLayout box = new LinearLayout(a);
    box.setOrientation(LinearLayout.VERTICAL);
    View focusItem = null;
    for (int i = 0; i < chNames.length(); i++) {
      final int idx = chOff + i;
      TextView t = mkBtn(chNames.optString(i, ""), idx == chCur);
      t.setGravity(Gravity.START | Gravity.CENTER_VERTICAL);
      t.setEllipsize(android.text.TextUtils.TruncateAt.END);
      t.setMinHeight(dp(52));
      t.setOnClickListener(view -> {
        closeList();
        JSObject o = new JSObject();
        o.put("idx", idx);
        notifyListeners("zap", o);
        showCtl();
        if (bFull != null) bFull.requestFocus();
      });
      box.addView(t, lp(ViewGroup.LayoutParams.MATCH_PARENT, 0f, 3));
      if (idx == chCur) focusItem = t;
    }
    sv.addView(box);
    listPanel.addView(sv, new LinearLayout.LayoutParams(
        ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));
    int w = Math.max(dp(280), holder.getWidth() * 38 / 100);
    holder.addView(listPanel, new FrameLayout.LayoutParams(w, ViewGroup.LayoutParams.MATCH_PARENT, Gravity.END));
    final View fi = focusItem != null ? focusItem : (box.getChildCount() > 0 ? box.getChildAt(0) : null);
    if (fi != null) {
      fi.requestFocus();
      sv.post(() -> sv.scrollTo(0, Math.max(0, fi.getTop() - dp(120))));
    }
  }

  private static String describe(PlaybackException e) {
    Throwable c = e.getCause();
    if (c instanceof HttpDataSource.InvalidResponseCodeException) {
      return "HTTP " + ((HttpDataSource.InvalidResponseCodeException) c).responseCode;
    }
    return e.getErrorCodeName();
  }
}
JAVA


cat > $PKG/VlcPlayerActivity.java <<'JAVA'
package com.ultra4k.app;

import android.app.Activity;
import android.app.AlertDialog;
import android.graphics.Color;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.view.WindowManager;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.SeekBar;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.Locale;
import org.videolan.libvlc.LibVLC;
import org.videolan.libvlc.Media;
import org.videolan.libvlc.MediaPlayer;
import org.videolan.libvlc.util.VLCVideoLayout;

/* Reproductor VLC (libVLC) de ULTRA4K: todos los códecs y protocolos de VLC */
public class VlcPlayerActivity extends Activity {
  private static final int BICHE = Color.rgb(140, 198, 63);
  private static final String PREFS = "ultra4k_resume";

  private LibVLC libVLC;
  private MediaPlayer mp;
  private VLCVideoLayout vlcLayout;
  private TextView status, ttl, tTime, bNext;
  private SeekBar seek;
  private LinearLayout bar;
  private final Handler h = new Handler(Looper.getMainLooper());
  private String url = "";
  private String[] qUrls = new String[0];
  private String[] qTitles = new String[0];
  private int qIdx = 0;
  private int skipMs = 10000;
  private boolean barOn = false, retried = false, resumed = false, userSeek = false;
  /* Vigilante de progreso */
  private long lastPos = -1, lastMoveAt = 0, healthySince = 0;
  private int posMoves = 0, stallRetries = 0;
  private long length = 0;
  private int liveRetries = 0;
  private int aspect = 0, rateIdx = 1;

  private static final MediaPlayer.ScaleType[] SC = {
    MediaPlayer.ScaleType.SURFACE_BEST_FIT, MediaPlayer.ScaleType.SURFACE_FIT_SCREEN,
    MediaPlayer.ScaleType.SURFACE_FILL, MediaPlayer.ScaleType.SURFACE_16_9,
    MediaPlayer.ScaleType.SURFACE_4_3 };
  private static final String[] SCN = { "Ajustar", "Llenar pantalla", "Estirar", "16:9", "4:3" };
  private static final float[] RATES = { 0.75f, 1f, 1.25f, 1.5f, 2f };

  private final Runnable hideBar = () -> showBar(false);
  private final Runnable tick = new Runnable() {
    @Override public void run() {
      updateProgress();
      try { checkStall(); } catch (Throwable t) { /* ignorar */ }
      h.postDelayed(this, 1000);
    }
  };

  /* Vigilante: si ya estaba reproduciendo y la imagen deja de avanzar (aunque VLC no dé error),
     reconecta VLC (2 veces, retomando donde iba) y después pasa a MPV. Solo actúa tras ver avanzar
     la posición al menos 3 veces, para no dar falsas alarmas. */
  private void checkStall() {
    if (mp == null || !resumed || userSeek) { lastMoveAt = android.os.SystemClock.elapsedRealtime(); return; }
    long now = android.os.SystemClock.elapsedRealtime();
    int st = mp.getPlayerState();
    if (st == 4) { lastMoveAt = now; return; }  /* en pausa */
    long pos = mp.getTime();
    if (pos >= 0 && pos != lastPos) {
      if (lastPos >= 0) posMoves++;
      lastPos = pos;
      lastMoveAt = now;
      if (healthySince == 0) healthySince = now;
      if (now - healthySince > 60000) stallRetries = 0;
    }
    boolean armed = posMoves >= 3 || st == 1 || st == 2;
    if (!armed || now - lastMoveAt < (length <= 0 ? 12000L : 18000L)) return;
    lastMoveAt = now;
    posMoves = 0;
    healthySince = 0;
    if (stallRetries < 2) {
      stallRetries++;
      status.setText("Reconectando…");
      if (length > 0 && lastPos > 10000) getSharedPreferences(PREFS, MODE_PRIVATE).edit().putLong(key(), lastPos).apply();
      resumed = false;
      lastPos = -1;
      try { mp.stop(); } catch (Throwable t) { /* ignorar */ }
      try { start(); } catch (Throwable t) { finish(); }
    } else {
      stallRetries = 0;
      if (getIntent().getBooleanExtra("fromExo", false) && launchMpv()) return;
      status.setText("VLC se quedó cargando. Prueba otro canal o reproductor.");
    }
  }

  @Override
  protected void onCreate(Bundle b) {
    super.onCreate(b);
    getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
    getWindow().getDecorView().setSystemUiVisibility(
        View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION |
        View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_LAYOUT_STABLE);

    url = getIntent().getStringExtra("url");
    if (url == null) { finish(); return; }
    String u = getIntent().getStringExtra("urls");
    String t = getIntent().getStringExtra("titles");
    if (u != null && !u.isEmpty()) {
      qUrls = u.split("\n");
      qTitles = t == null ? new String[0] : t.split("\n");
      qIdx = getIntent().getIntExtra("idx", 0);
    }
    skipMs = getSharedPreferences("ultra4k_prefs", MODE_PRIVATE).getInt("skip", 10000);

    FrameLayout root = new FrameLayout(this);
    root.setBackgroundColor(Color.BLACK);
    vlcLayout = new VLCVideoLayout(this);
    root.addView(vlcLayout, new FrameLayout.LayoutParams(-1, -1));

    ttl = new TextView(this);
    ttl.setTextColor(Color.rgb(236, 248, 216));
    ttl.setTextSize(20);
    ttl.setSingleLine(true);
    ttl.setEllipsize(android.text.TextUtils.TruncateAt.END);
    ttl.setShadowLayer(6, 2, 2, Color.BLACK);
    ttl.setPadding(32, 24, 32, 12);
    ttl.setText(getIntent().getStringExtra("title") == null ? "" : getIntent().getStringExtra("title"));
    ttl.setVisibility(View.GONE);
    root.addView(ttl, new FrameLayout.LayoutParams(-1, -2, Gravity.TOP | Gravity.START));

    status = new TextView(this);
    status.setTextColor(Color.rgb(236, 248, 216));
    status.setTextSize(14);
    status.setShadowLayer(5, 2, 2, Color.BLACK);
    status.setPadding(32, 24, 32, 24);
    FrameLayout.LayoutParams stLp = new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.START);
    stLp.topMargin = 90;
    root.addView(status, stLp);

    /* Barra inferior: progreso + botones */
    bar = new LinearLayout(this);
    bar.setOrientation(LinearLayout.VERTICAL);
    bar.setBackgroundColor(Color.argb(200, 8, 12, 6));
    bar.setPadding(32, 16, 32, 20);
    LinearLayout line = new LinearLayout(this);
    line.setOrientation(LinearLayout.HORIZONTAL);
    line.setGravity(Gravity.CENTER_VERTICAL);
    seek = new SeekBar(this);
    seek.setKeyProgressIncrement(skipMs);
    /* Solo lo reproducido en verde; el resto gris (antes el filtro teñía todo el fondo) */
    seek.setProgressTintList(android.content.res.ColorStateList.valueOf(BICHE));
    seek.setProgressBackgroundTintList(android.content.res.ColorStateList.valueOf(Color.argb(90, 140, 198, 63)));
    seek.setSecondaryProgressTintList(android.content.res.ColorStateList.valueOf(Color.argb(140, 168, 216, 78)));
    seek.setThumbTintList(android.content.res.ColorStateList.valueOf(Color.rgb(236, 248, 216)));
    seek.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
      @Override public void onProgressChanged(SeekBar s, int p, boolean fromUser) {
        if (fromUser && mp != null) { mp.setTime(p); armHide(); }
      }
      @Override public void onStartTrackingTouch(SeekBar s) { userSeek = true; }
      @Override public void onStopTrackingTouch(SeekBar s) { userSeek = false; }
    });
    line.addView(seek, new LinearLayout.LayoutParams(0, -2, 1f));
    tTime = new TextView(this);
    tTime.setTextColor(Color.rgb(236, 248, 216));
    tTime.setTextSize(14);
    tTime.setPadding(24, 0, 0, 0);
    line.addView(tTime, new LinearLayout.LayoutParams(-2, -2));
    bar.addView(line, new LinearLayout.LayoutParams(-1, -2));

    LinearLayout btns = new LinearLayout(this);
    btns.setOrientation(LinearLayout.HORIZONTAL);
    btns.setGravity(Gravity.CENTER);
    btns.addView(btn("⏪ 10s", x -> seekBy(-skipMs)));
    btns.addView(btn("⏯ Pausa", x -> togglePause()));
    btns.addView(btn("10s ⏩", x -> seekBy(skipMs)));
    btns.addView(btn("Audio", x -> pickAudio()));
    btns.addView(btn("Subtítulos", x -> pickSubs()));
    btns.addView(btn("Aspecto", x -> pickAspect()));
    btns.addView(btn("Velocidad", x -> pickRate()));
    bNext = btn("Siguiente ›", x -> playNext());
    bNext.setVisibility(qIdx + 1 < qUrls.length ? View.VISIBLE : View.GONE);
    btns.addView(bNext);
    bar.addView(btns, new LinearLayout.LayoutParams(-1, -2));
    bar.setVisibility(View.GONE);
    root.addView(bar, new FrameLayout.LayoutParams(-1, -2, Gravity.BOTTOM));

    root.setOnClickListener(x -> showBar(!barOn));
    setContentView(root);

    ArrayList<String> o = new ArrayList<>();
    o.add("--network-caching=500");
    o.add("--live-caching=500");
    o.add("--http-reconnect");
    o.add("--avcodec-hw=any");
    o.add("--audio-time-stretch");
    libVLC = new LibVLC(this, o);
    mp = new MediaPlayer(libVLC);
    mp.attachViews(vlcLayout, null, true, false);
    mp.setEventListener(this::onVlcEvent);
    start();
    h.postDelayed(tick, 1000);
  }

  private TextView btn(String txt, View.OnClickListener l) {
    final TextView b = new TextView(this);
    b.setText(txt);
    b.setTextColor(Color.rgb(236, 248, 216));
    b.setTextSize(14);
    b.setGravity(Gravity.CENTER);
    b.setPadding(22, 12, 22, 12);
    b.setFocusable(true);
    b.setClickable(true);
    b.setOnFocusChangeListener((v, f) -> b.setBackgroundColor(f ? Color.argb(190, 94, 158, 42) : Color.TRANSPARENT));
    b.setOnClickListener(x -> { armHide(); l.onClick(x); });
    return b;
  }

  private void start() {
    status.setText("Cargando con VLC…");
    NetKit.warm(url);
    Media m = new Media(libVLC, Uri.parse(url));
    m.setHWDecoderEnabled(true, false);
    m.addOption(":http-user-agent=VLC/3.0.18 LibVLC/3.0.18");
    int profile = getSharedPreferences("ultra4k_prefs", MODE_PRIVATE).getInt("buffer", 0);
    int networkCache = profile == 0 ? 300 : (profile == 2 ? 2000 : 800);
    m.addOption(":network-caching=" + networkCache);
    m.addOption(":live-caching=" + networkCache);
    mp.setMedia(m);
    m.release();
    mp.play();
  }

  private void onVlcEvent(MediaPlayer.Event e) {
    switch (e.type) {
      case MediaPlayer.Event.Playing:
        status.setText("");
        liveRetries = 0;
        if (!resumed) {
          resumed = true;
          /* Si llegó aquí porque ExoPlayer falló, recordar que VLC sí funciona en este canal */
          if (getIntent().getBooleanExtra("fromExo", false)) NetKit.engPut(this, url, "vlc");
          long saved = getSharedPreferences(PREFS, MODE_PRIVATE).getLong(key(), 0);
          if (saved > 5000) mp.setTime(saved);
        }
        break;
      case MediaPlayer.Event.Buffering:
        if (e.getBuffering() < 100f) status.setText("Cargando " + (int) e.getBuffering() + "%");
        else status.setText("");
        break;
      case MediaPlayer.Event.LengthChanged:
        length = e.getLengthChanged();
        break;
      case MediaPlayer.Event.EncounteredError:
        // No alterar la URL: el servidor puede ofrecer HLS sin ofrecer un endpoint .ts equivalente.
        if (getIntent().getBooleanExtra("fromExo", false) && launchMpv()) break;
        status.setText("VLC no pudo reproducir este contenido.");
        showBar(true);
        break;
      case MediaPlayer.Event.EndReached:
        getSharedPreferences(PREFS, MODE_PRIVATE).edit().remove(key()).apply();
        if (qIdx + 1 < qUrls.length) { playNext(); }
        else if (length <= 0 && liveRetries < 200) {
          /* Canal en vivo: el servidor cortó la conexión (límite de tiempo). Reconectar en vez de salir. */
          liveRetries++;
          status.setText("Reconectando…");
          h.postDelayed(() -> { try { start(); } catch (Throwable t) { finish(); } }, 1500);
        } else finish();
        break;
      default: break;
    }
  }

  /* Último respaldo: abre el mismo contenido con MPV (libmpv) */
  private boolean launchMpv() {
    try {
      android.content.Intent i = new android.content.Intent(this, AltPlayerActivity.class);
      i.putExtra("url", url);
      String t = getIntent().getStringExtra("title");
      i.putExtra("title", t == null ? "" : t);
      i.putExtra("engine", "mpv");
      i.putExtra("fromVlc", true);
      // Conservar la cola de episodios/canales si el reproductor automático llega al último respaldo.
      if (qUrls != null && qUrls.length > 0) {
        i.putExtra("urls", android.text.TextUtils.join("\n", qUrls));
        i.putExtra("titles", android.text.TextUtils.join("\n", qTitles));
        i.putExtra("idx", qIdx);
      }
      startActivity(i);
      finish();
      return true;
    } catch (Throwable t) {
      return false;
    }
  }

  private String key() { return "v" + url.hashCode(); }

  private void saveResume() {
    try {
      if (mp == null || length <= 0) return;
      long t = mp.getTime();
      getSharedPreferences(PREFS, MODE_PRIVATE).edit()
          .putLong(key(), t > length - 15000 ? 0 : t).apply();
    } catch (Exception ex) { /* ignorar */ }
  }

  private void playNext() {
    if (qIdx + 1 >= qUrls.length) return;
    saveResume();
    qIdx++;
    url = qUrls[qIdx];
    retried = false; resumed = false; length = 0;
    if (qIdx < qTitles.length) ttl.setText(qTitles[qIdx]);
    bNext.setVisibility(qIdx + 1 < qUrls.length ? View.VISIBLE : View.GONE);
    start();
  }

  private void playPrev() {
    if (qIdx <= 0) return;
    saveResume();
    qIdx--;
    url = qUrls[qIdx];
    retried = false; resumed = false; length = 0;
    if (qIdx < qTitles.length) ttl.setText(qTitles[qIdx]);
    bNext.setVisibility(View.VISIBLE);
    start();
  }

  private boolean isLiveNow() {
    return (url != null && url.contains("/live/")) || (length <= 0 && mp != null && mp.isPlaying());
  }

  private void seekBy(long d) {
    if (mp == null || length <= 0) return;
    long p = Math.max(0, Math.min(length, mp.getTime() + d));
    mp.setTime(p);
    updateProgress();
  }

  private void togglePause() {
    if (mp == null) return;
    if (mp.isPlaying()) mp.pause(); else mp.play();
  }

  private static String fmt(long ms) {
    long s = Math.max(0, ms / 1000);
    return s >= 3600 ? String.format(Locale.US, "%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
                     : String.format(Locale.US, "%d:%02d", s / 60, s % 60);
  }

  private void updateProgress() {
    if (mp == null || !barOn) return;
    if (length > 0) {
      seek.setVisibility(View.VISIBLE);
      seek.setMax((int) Math.min(Integer.MAX_VALUE, length));
      if (!userSeek) seek.setProgress((int) Math.min(Integer.MAX_VALUE, mp.getTime()));
      tTime.setText(fmt(mp.getTime()) + " / " + fmt(length));
    } else {
      seek.setVisibility(View.INVISIBLE);
      tTime.setText("EN VIVO");
    }
  }

  private void showBar(boolean on) {
    barOn = on;
    bar.setVisibility(on ? View.VISIBLE : View.GONE);
    ttl.setVisibility(on ? View.VISIBLE : View.GONE);
    h.removeCallbacks(hideBar);
    if (on) { updateProgress(); armHide(); }
  }

  private void armHide() {
    h.removeCallbacks(hideBar);
    h.postDelayed(hideBar, 5000);
  }

  private void menu(String title, String[] items, android.content.DialogInterface.OnClickListener l) {
    h.removeCallbacks(hideBar);
    new AlertDialog.Builder(this, android.R.style.Theme_DeviceDefault_Dialog_Alert)
        .setTitle(title).setItems(items, l).show();
  }

  private void pickAudio() {
    final MediaPlayer.TrackDescription[] a = mp.getAudioTracks();
    if (a == null || a.length == 0) { status.setText("Sin pistas de audio"); return; }
    String[] n = new String[a.length];
    for (int i = 0; i < a.length; i++) n[i] = a[i].name;
    menu("Audio", n, (d, w) -> mp.setAudioTrack(a[w].id));
  }

  private void pickSubs() {
    final MediaPlayer.TrackDescription[] s = mp.getSpuTracks();
    if (s == null || s.length == 0) { status.setText("Sin subtítulos"); return; }
    String[] n = new String[s.length];
    for (int i = 0; i < s.length; i++) n[i] = s[i].name;
    menu("Subtítulos", n, (d, w) -> mp.setSpuTrack(s[w].id));
  }

  private void pickAspect() {
    menu("Aspecto", SCN, (d, w) -> { aspect = w; mp.setVideoScale(SC[w]); });
  }

  private void pickRate() {
    String[] n = new String[RATES.length];
    for (int i = 0; i < RATES.length; i++) n[i] = RATES[i] + "x";
    menu("Velocidad", n, (d, w) -> { rateIdx = w; mp.setRate(RATES[w]); });
  }

  @Override
  public boolean dispatchKeyEvent(KeyEvent e) {
    if (e.getAction() == KeyEvent.ACTION_DOWN) {
      int k = e.getKeyCode();
      if (k == KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE || k == KeyEvent.KEYCODE_MEDIA_PLAY || k == KeyEvent.KEYCODE_MEDIA_PAUSE) { togglePause(); showBar(true); return true; }
      if (k == KeyEvent.KEYCODE_MEDIA_FAST_FORWARD) { seekBy(skipMs * 3L); return true; }
      if (k == KeyEvent.KEYCODE_MEDIA_REWIND) { seekBy(-skipMs * 3L); return true; }
      if (k == KeyEvent.KEYCODE_MEDIA_NEXT || k == KeyEvent.KEYCODE_CHANNEL_UP) { playNext(); return true; }
      if (k == KeyEvent.KEYCODE_MEDIA_PREVIOUS || k == KeyEvent.KEYCODE_CHANNEL_DOWN) { playPrev(); return true; }
      if (isLiveNow()) {
        /* TV en vivo: ▲ canal siguiente, ▼ canal anterior, ◀ ▶ abren las opciones */
        if (k == KeyEvent.KEYCODE_DPAD_UP) { playNext(); showBar(true); return true; }
        if (k == KeyEvent.KEYCODE_DPAD_DOWN) { playPrev(); showBar(true); return true; }
        if (!barOn && (k == KeyEvent.KEYCODE_DPAD_LEFT || k == KeyEvent.KEYCODE_DPAD_RIGHT)) {
          showBar(true);
          if (bar.getChildCount() > 1) bar.getChildAt(1).requestFocus();
          return true;
        }
      }
      if (!barOn) {
        if (k == KeyEvent.KEYCODE_DPAD_LEFT) { seekBy(-skipMs); return true; }
        if (k == KeyEvent.KEYCODE_DPAD_RIGHT) { seekBy(skipMs); return true; }
        if (k == KeyEvent.KEYCODE_DPAD_CENTER || k == KeyEvent.KEYCODE_ENTER) { togglePause(); showBar(true); return true; }
        if (k == KeyEvent.KEYCODE_DPAD_UP || k == KeyEvent.KEYCODE_DPAD_DOWN) {
          showBar(true);
          if (bar.getChildCount() > 1) bar.getChildAt(1).requestFocus();
          return true;
        }
      } else {
        armHide();
        if (k == KeyEvent.KEYCODE_BACK) { showBar(false); return true; }
      }
    }
    return super.dispatchKeyEvent(e);
  }

  @Override
  protected void onStop() {
    super.onStop();
    saveResume();
    if (mp != null) mp.pause();
  }

  @Override
  protected void onDestroy() {
    h.removeCallbacksAndMessages(null);
    saveResume();
    try {
      if (mp != null) { mp.setEventListener(null); mp.stop(); mp.detachViews(); mp.release(); }
      if (libVLC != null) libVLC.release();
    } catch (Exception ex) { /* ignorar */ }
    super.onDestroy();
  }
}
JAVA

cat > $PKG/PlayerActivity.java <<'JAVA'
package com.ultra4k.app;

import android.app.Activity;
import android.graphics.Color;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.view.WindowManager;
import android.widget.FrameLayout;
import android.widget.TextView;
import androidx.media3.common.C;
import androidx.media3.common.MediaItem;
import androidx.media3.common.PlaybackException;
import androidx.media3.common.Player;
import androidx.media3.common.Tracks;
import androidx.media3.exoplayer.DefaultRenderersFactory;
import androidx.media3.datasource.DefaultHttpDataSource;
import androidx.media3.datasource.HttpDataSource;
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory;
import androidx.media3.exoplayer.ExoPlayer;
import androidx.media3.ui.AspectRatioFrameLayout;
import androidx.media3.ui.PlayerView;

public class PlayerActivity extends Activity {
  private ExoPlayer player;
  private TextView status;
  private String url;
  private boolean retried = false;
  private String firstInfo = "";
  private final Runnable clear = () -> status.setText("");

  private static final int GOLD = Color.rgb(140, 198, 63);
  private long t0 = 0;
  private String retryInfo = "";
  private int nRetries = 0;
  private static final String PREFS = "ultra4k_resume";
  private String resumeKey = "";
  private String resumeNote = "";
  private TextView ttlView;
  private PlayerView pvRef;
  private TextView nextBtn;
  private String[] qUrls = new String[0];
  private String[] qTitles = new String[0];
  private int qIdx = 0;
  private int skipMs = 10000;
  private final android.os.Handler uiH = new android.os.Handler(android.os.Looper.getMainLooper());
  private Runnable sleepR;

  @Override
  protected void onCreate(Bundle b) {
    super.onCreate(b);

    getWindow().addFlags(
        WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);

    getWindow().getDecorView().setSystemUiVisibility(
        View.SYSTEM_UI_FLAG_FULLSCREEN |
        View.SYSTEM_UI_FLAG_HIDE_NAVIGATION |
        View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY |
        View.SYSTEM_UI_FLAG_LAYOUT_STABLE);

    url = getIntent().getStringExtra("url");
    resumeKey = "p" + (url == null ? 0 : url.hashCode());
    String title = getIntent().getStringExtra("title");

    FrameLayout root = new FrameLayout(this);
    root.setBackgroundColor(Color.BLACK);

    PlayerView pv = new PlayerView(this);
    pv.setUseController(true);
    pv.setControllerShowTimeoutMs(3500);
    pv.setControllerHideOnTouch(true);
    pv.setControllerAutoShow(true);
    pv.setShowBuffering(PlayerView.SHOW_BUFFERING_WHEN_PLAYING);
    /* Centro limpio: solo play/pausa (se quitan anterior, atrás, adelante y siguiente) */
    pv.setShowPreviousButton(false);
    pv.setShowNextButton(false);
    pv.setShowRewindButton(false);
    pv.setShowFastForwardButton(false);

    root.addView(pv,
        new FrameLayout.LayoutParams(-1, -1));

    status = new TextView(this);
    status.setTextColor(Color.rgb(236, 248, 216));
    status.setTextSize(14);
    try {
      status.setTypeface(android.graphics.Typeface.createFromAsset(
          getAssets(), "fonts/open_sans.ttf"));
    } catch (Exception e) { /* si falta la fuente, usa la del sistema */ }
    status.setPadding(32, 24, 32, 24);
    status.setShadowLayer(5, 2, 2, Color.BLACK);
    status.setText("");

    final TextView ttl = new TextView(this);
    ttlView = ttl;
    parseQueue();
    ttl.setTextColor(Color.rgb(236, 248, 216));
    ttl.setTextSize(20);
    ttl.setSingleLine(true);
    ttl.setEllipsize(android.text.TextUtils.TruncateAt.END);
    try {
      ttl.setTypeface(android.graphics.Typeface.createFromAsset(
          getAssets(), "fonts/open_sans.ttf"));
    } catch (Exception e) { /* si falta la fuente, usa la del sistema */ }
    ttl.setShadowLayer(6, 2, 2, Color.BLACK);
    ttl.setPadding(32, 24, 32, 12);
    ttl.setText(title == null ? "" : title);
    root.addView(ttl,
        new FrameLayout.LayoutParams(
            -1, -2, Gravity.TOP | Gravity.START));
    pv.setControllerVisibilityListener((PlayerView.ControllerVisibilityListener) vis ->
        ttl.setVisibility(vis == View.VISIBLE ? View.VISIBLE : View.GONE));

    FrameLayout.LayoutParams stLp =
        new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.START);
    stLp.topMargin = 90;
    root.addView(status, stLp);

    setContentView(root);

    pv.post(() -> {
      applyCinemaStyle(pv);
      addZoomButton(pv, root);
      pvRef = pv;
      addExtraButtons(pv, root);
    });

    androidx.media3.datasource.DataSource.Factory http = NetKit.factory("VLC/3.0.18 LibVLC/3.0.18", 6000, 12000);

    DefaultRenderersFactory rf =
        new DefaultRenderersFactory(this)
            .setEnableDecoderFallback(true)   /* si el decodificador por hardware falla, prueba otro (HEVC/VP9/AV1…) */
            .setExtensionRendererMode(
                DefaultRenderersFactory.EXTENSION_RENDERER_MODE_PREFER);

    /* Búfer según Opciones → Buffer (Rápido / Normal / Estable).
       Normal = comportamiento anterior (arranque con 0,5 s de vídeo). Estable limita a 64 MB para no agotar la memoria de la TV box. */
    int bufProfile = bufferProfile();
    int[] bd;
    int targetBytes;
    switch (bufProfile) {
      case 0:  bd = new int[]{10000, 40000, 1000, 4000}; targetBytes = 48 * 1024 * 1024; break; /* Rápido sin cortes: empieza con 1 s y siempre mantiene 10 s+ de reserva */
      case 2:  bd = new int[]{30000, 90000, 3000, 8000}; targetBytes = 64 * 1024 * 1024; break; /* Estable: internet lenta o 4K/8K */
      default: bd = new int[]{15000, 50000, 1500, 5000}; targetBytes = 48 * 1024 * 1024; break; /* Normal */
    }
    androidx.media3.exoplayer.DefaultLoadControl.Builder lcb =
        new androidx.media3.exoplayer.DefaultLoadControl.Builder()
            .setBufferDurationsMs(bd[0], bd[1], bd[2], bd[3])
            .setTargetBufferBytes(Math.min(targetBytes, NetKit.memCap()))
            .setBackBuffer(0, false)
            .setPrioritizeTimeOverSizeThresholds(bufProfile != 2 && NetKit.memCap() >= 48 * 1024 * 1024); /* Estable o equipo con poca memoria: respeta el tope de MB */
    androidx.media3.exoplayer.DefaultLoadControl lc = lcb.build();

    player = new ExoPlayer.Builder(this, rf)
        .setLoadControl(lc)
        .setMediaSourceFactory(
            new DefaultMediaSourceFactory(this)
                .setDataSourceFactory(http))
        .build();
    /* Siempre la resolucion mas alta que ofrezca la transmision */
    player.setTrackSelectionParameters(player.getTrackSelectionParameters().buildUpon()
        .setForceHighestSupportedBitrate(true).build());

    pv.setPlayer(player);

    player.addListener(new Player.Listener() {

      @Override
      public void onPlayerError(PlaybackException e) {
        if (e.errorCode == PlaybackException.ERROR_CODE_BEHIND_LIVE_WINDOW && liveReconnects < 20) {
          liveReconnects++;
          player.seekToDefaultPosition();
          player.prepare();
          return;
        }
        /* Corte de red / servidor en un canal en vivo: reconectar con el mismo motor antes de cambiar a VLC */
        boolean ioErr = e.errorCode >= 2000 && e.errorCode < 3000;
        if (ioErr && liveReconnects < 20 && url != null && url.contains("/live/")) {
          liveReconnects++;
          status.setText("Reconectando…");
          status.postDelayed(() -> { try { if (player != null && !bgPaused) { player.prepare(); player.play(); } } catch (Throwable t) { /* ignorar */ } }, 1500);
          return;
        }
        /* Escalera de fallos antes de cambiar de reproductor */
        String info = errInfo(e);
        if (!audioOff && isAudioDecodeError(e, info)) {
          /* Audio que este equipo no puede decodificar: sigue con vídeo, sin sonido */
          audioOff = true;
          player.setTrackSelectionParameters(player.getTrackSelectionParameters().buildUpon()
              .setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, true).build());
          player.prepare();
          player.play();
          status.setText("El vídeo se está reproduciendo sin sonido en este equipo.");
          return;
        }
        boolean dead = info.startsWith("HTTP 404") || info.startsWith("HTTP 401") || info.startsWith("HTTP 403");
        if (!dead && !slowRetried) {
          /* Primer fallo: reintentar una vez a los 2 s (cortes pasajeros del servidor) */
          slowRetried = true;
          status.setText("El canal no respondió. Reintentando en 2 segundos…");
          status.postDelayed(() -> {
            try { if (player != null && !bgPaused && !isFinishing()) { player.setMediaItem(NetKit.mediaItemForUrl(url)); player.prepare(); player.play(); } }
            catch (Throwable t) { /* ignorar */ }
          }, 2000);
          return;
        }
        if (!dead && !altTried) {
          /* Probar la otra variante del mismo canal en vivo (.ts <-> .m3u8) */
          String alt = altUrl(url);
          if (alt != null) {
            altTried = true;
            url = alt;
            status.setText("Intentando otra opción de reproducción…");
            player.setMediaItem(NetKit.mediaItemForUrl(alt));
            player.prepare();
            player.play();
            return;
          }
        }
        String selectedEngine = getIntent().getStringExtra("engine");
        // En modo Automático, VLC recibe exactamente la misma URL HLS/TS/MP4.
        // Si el usuario fijó ExoPlayer, respetamos su selección y mostramos el error.
        if (selectedEngine == null || "auto".equals(selectedEngine)) {
          status.setText("Probando otro reproductor…");
          launchVlc();
        } else {
          status.setText("ExoPlayer no pudo cargar este contenido.");
        }
      }

      @Override
      public void onPlaybackStateChanged(int st) {
        if (st == Player.STATE_ENDED && qIdx + 1 < qUrls.length) playNext();
        else if (st == Player.STATE_ENDED && player.isCurrentMediaItemLive() && liveReconnects < 20) {
          liveReconnects++;
          player.seekToDefaultPosition();
          player.prepare();
          player.play();
        } else if (st == Player.STATE_READY) { liveReconnects = 0; stallSince = 0; stallHits = 0; }
        if (st == Player.STATE_BUFFERING) armWatch();
      }

      @Override
      public void onRenderedFirstFrame() {
        playStarted = true;
        NetKit.engDel(PlayerActivity.this, url);
        stallSince = 0;
        stallHits = 0;
        long sec10 = (android.os.SystemClock.elapsedRealtime() - t0) / 100;
        status.setText("");
        status.removeCallbacks(clear);
      }

      @Override
      public void onTracksChanged(Tracks tracks) {
        if (tracks.getGroups().isEmpty()) return;

        StringBuilder sb = new StringBuilder();

        for (Tracks.Group g : tracks.getGroups()) {
          if (g.getType() == C.TRACK_TYPE_AUDIO) {
            for (int i = 0; i < g.length; i++) {
              sb.append(g.getTrackFormat(i).sampleMimeType)
                .append(g.isTrackSupported(i)
                    ? " ok " : " SIN-SOPORTE ");
            }
          }
        }

        /* Canal sin voz: hay pista de audio pero ningún decodificador de ExoPlayer/FFmpeg la soporta.
           ExoPlayer no lanza error (reproduce el vídeo mudo), así que se pasa a VLC, que sí la decodifica. */
        try {
          String eng = getIntent().getStringExtra("engine");
          boolean auto = eng == null || "auto".equals(eng);
          if (auto && !silentSwitched && tracks.containsType(C.TRACK_TYPE_AUDIO)
              && !tracks.isTypeSupported(C.TRACK_TYPE_AUDIO)) {
            silentSwitched = true;
            status.setText("Audio no compatible. Probando otro reproductor…");
            launchVlc();
          }
        } catch (Throwable ignored) { /* opcional */ }
      }
    });

    player.addAnalyticsListener(new androidx.media3.exoplayer.analytics.AnalyticsListener() {
      @Override
      public void onLoadError(
          androidx.media3.exoplayer.analytics.AnalyticsListener.EventTime eventTime,
          androidx.media3.exoplayer.source.LoadEventInfo loadEventInfo,
          androidx.media3.exoplayer.source.MediaLoadData mediaLoadData,
          java.io.IOException error,
          boolean wasCanceled) {
        long sec = (android.os.SystemClock.elapsedRealtime() - t0) / 1000;
        Throwable why = error.getCause() != null ? error.getCause() : error;
        String msg = why.getClass().getSimpleName() + ": " + String.valueOf(why.getMessage());
        if (msg.length() > 90) msg = msg.substring(0, 90);
        nRetries++;
        /* reintenta en silencio: no se muestra el error técnico sobre el vídeo */
      }
    });

    start();
  }

  private int aspectMode = 0;
  private static final String[] ASP = {"Normal", "Zoom", "Estirar"};

  /* Botón Zoom junto al engranaje de ajustes: Normal / Zoom / Estirar */
  private void addZoomButton(PlayerView pv, FrameLayout root) {
    final TextView z = new TextView(this);
    z.setText("▣ Normal");
    z.setTextColor(GOLD);
    z.setTextSize(14);
    z.setGravity(Gravity.CENTER);
    z.setPadding(24, 12, 24, 12);
    z.setFocusable(true);
    z.setClickable(true);
    z.setOnFocusChangeListener((view, f) ->
        z.setBackgroundColor(f ? Color.argb(120, 140, 198, 63) : Color.TRANSPARENT));
    z.setOnClickListener(view -> {
      aspectMode = (aspectMode + 1) % ASP.length;
      pv.setResizeMode(aspectMode == 1 ? AspectRatioFrameLayout.RESIZE_MODE_ZOOM
          : aspectMode == 2 ? AspectRatioFrameLayout.RESIZE_MODE_FILL
          : AspectRatioFrameLayout.RESIZE_MODE_FIT);
      z.setText("▣ " + ASP[aspectMode]);
    });
    int sid = getResources().getIdentifier("exo_settings", "id", getPackageName());
    View st = sid == 0 ? null : pv.findViewById(sid);
    if (st != null && st.getParent() instanceof android.widget.LinearLayout) {
      android.widget.LinearLayout p = (android.widget.LinearLayout) st.getParent();
      p.addView(z, p.indexOfChild(st));
    } else {
      root.addView(z, new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.END));
    }
  }

  private void applyCinemaStyle(PlayerView pv) {
    String[] buttons = {
        "exo_play_pause",
        "exo_play",
        "exo_pause",
        "exo_prev",
        "exo_next",
        "exo_rew",
        "exo_ffwd",
        "exo_repeat_toggle",
        "exo_shuffle",
        "exo_settings",
        "exo_subtitle",
        "exo_audio_track"
    };

    for (String name : buttons) {
      int id = getResources().getIdentifier(
          name, "id", getPackageName());

      if (id != 0) {
        View button = pv.findViewById(id);

        if (button instanceof android.widget.ImageView) {
          ((android.widget.ImageView) button).setColorFilter(
              GOLD,
              android.graphics.PorterDuff.Mode.SRC_IN);
        }
      }
    }

    /* Play/pausa del centro: sin cuadro (verde/amarillo) de enfoque alrededor */
    for (String name : new String[]{"exo_play_pause", "exo_play", "exo_pause"}) {
      int pid = getResources().getIdentifier(name, "id", getPackageName());
      View pb = pid == 0 ? null : pv.findViewById(pid);
      if (pb != null) noFocusBox(pb);
    }

    try {
      android.graphics.Typeface tf = android.graphics.Typeface.createFromAsset(
          getAssets(), "fonts/open_sans.ttf");
      for (String name : new String[]{"exo_position", "exo_duration"}) {
        int tid = getResources().getIdentifier(name, "id", getPackageName());
        View tv = tid == 0 ? null : pv.findViewById(tid);
        if (tv instanceof TextView) ((TextView) tv).setTypeface(tf);
      }
    } catch (Exception e) { /* opcional */ }

    int progressId = getResources().getIdentifier(
        "exo_progress", "id", getPackageName());

    if (progressId != 0) {
      View progress = pv.findViewById(progressId);

      if (progress instanceof androidx.media3.ui.DefaultTimeBar) {
        androidx.media3.ui.DefaultTimeBar bar =
            (androidx.media3.ui.DefaultTimeBar) progress;

        bar.setPlayedColor(GOLD);
        bar.setScrubberColor(GOLD);
        bar.setBufferedColor(Color.rgb(96, 130, 64));
        bar.setUnplayedColor(Color.rgb(34, 52, 24));
      }
    }
  }

  private void noFocusBox(View v) {
    try {
      if (android.os.Build.VERSION.SDK_INT >= 26) v.setDefaultFocusHighlightEnabled(false);
      if (android.os.Build.VERSION.SDK_INT >= 23) v.setForeground(null);
      v.setBackground(null);
    } catch (Throwable t) { /* opcional */ }
  }

  /* Atrasar/adelantar con las flechas del control (skipMs) */
  private void seekRel(int dir) {
    if (player == null) return;
    long d = player.getDuration();
    long p = player.getCurrentPosition() + dir * (long) skipMs;
    if (p < 0) p = 0;
    if (d != C.TIME_UNSET && p > d) p = d;
    player.seekTo(p);
  }

  private boolean focusOnPlayPauseOrNone() {
    View f = getCurrentFocus();
    if (f == null) return true;
    int id = getResources().getIdentifier("exo_play_pause", "id", getPackageName());
    return id != 0 && f.getId() == id;
  }

  /* Opciones → Reproducir con MPV: abre el mismo contenido con MPV (libmpv) */
  private void launchMpv() {
    try {
      String u = (qUrls.length > 0 && qIdx < qUrls.length) ? qUrls[qIdx] : getIntent().getStringExtra("url");
      if (u == null || u.isEmpty()) u = url;
      if (u == null || u.isEmpty()) return;
      long pos = 0;
      try { if (player != null && !player.isCurrentMediaItemLive() && player.getDuration() > 0) pos = player.getCurrentPosition(); } catch (Throwable t) { pos = 0; }
      android.content.Intent i = new android.content.Intent(this, AltPlayerActivity.class);
      i.putExtra("url", u);
      String t = getIntent().getStringExtra("title");
      i.putExtra("title", t == null ? "" : t);
      i.putExtra("engine", "mpv");
      i.putExtra("pos", pos);
      try { if (player != null) player.stop(); } catch (Throwable t2) { /* ignorar */ }
      startActivity(i);
      finish();
    } catch (Throwable t) {
      say("No se pudo abrir MPV");
    }
  }

  private boolean audioOff = false, slowRetried = false, altTried = false, memChecked = false;

  private String errInfo(PlaybackException e) {
    try {
      Throwable c = e.getCause();
      if (c instanceof androidx.media3.datasource.HttpDataSource.InvalidResponseCodeException)
        return "HTTP " + ((androidx.media3.datasource.HttpDataSource.InvalidResponseCodeException) c).responseCode;
      String m = c == null ? "" : String.valueOf(c.getMessage());
      return e.getErrorCodeName() + (m.length() > 0 ? " (" + (m.length() > 80 ? m.substring(0, 80) : m) + ")" : "");
    } catch (Throwable t) { return "ERROR"; }
  }

  private String altUrl(String u) {
    try {
      if (u == null) return null;
      int q = u.indexOf('?');
      String base = q >= 0 ? u.substring(0, q) : u;
      String rest = q >= 0 ? u.substring(q) : "";
      String low = base.toLowerCase(java.util.Locale.ROOT);
      if (!base.contains("/live/")) return null;  /* solo canales en vivo: películas y series no tienen variante */
      if (low.endsWith(".m3u8")) return base.substring(0, base.length() - 5) + ".ts" + rest;
      if (low.endsWith(".ts")) return base.substring(0, base.length() - 3) + ".m3u8" + rest;
    } catch (Exception ex) { /* opcional */ }
    return null;
  }

  private boolean isAudioDecodeError(PlaybackException e, String info) {
    int c = e.errorCode;
    boolean dec = c == PlaybackException.ERROR_CODE_DECODING_FAILED
        || c == PlaybackException.ERROR_CODE_DECODER_INIT_FAILED
        || c == PlaybackException.ERROR_CODE_DECODING_FORMAT_EXCEEDS_CAPABILITIES
        || c == PlaybackException.ERROR_CODE_DECODING_FORMAT_UNSUPPORTED
        || c == PlaybackException.ERROR_CODE_AUDIO_TRACK_INIT_FAILED
        || c == PlaybackException.ERROR_CODE_AUDIO_TRACK_WRITE_FAILED;
    if (!dec) return false;
    try {
      if (e instanceof androidx.media3.exoplayer.ExoPlaybackException) {
        androidx.media3.common.Format f = ((androidx.media3.exoplayer.ExoPlaybackException) e).rendererFormat;
        if (f != null && f.sampleMimeType != null) return f.sampleMimeType.startsWith("audio/");
      }
    } catch (Throwable t) { /* usa el texto del error */ }
    String m = info.toLowerCase(java.util.Locale.ROOT);
    return m.contains("audio") || m.contains("mp3") || m.contains("aac") || m.contains("ac3");
  }

  /* Vigilante de carga: si el reproductor se queda "cargando" sin avanzar (aunque no dé error),
     reconecta y, si sigue igual, cambia a VLC (y de ahí a MPV) sin esperar a que haya un error. */
  private long stallSince = 0;
  private int stallHits = 0;
  private boolean watchOn = false;
  private boolean playStarted = false;
  private final Runnable stallWatch = new Runnable() {
    @Override public void run() {
      watchOn = false;
      if (player == null || isFinishing()) return;
      try { checkStall(); } catch (Throwable t) { /* ignorar */ }
      armWatch();
    }
  };

  private void armWatch() {
    if (watchOn || player == null || status == null) return;
    watchOn = true;
    status.postDelayed(stallWatch, 1000);
  }

  private void checkStall() {
    if (bgPaused || stallHits >= 6 || player.getPlaybackState() != Player.STATE_BUFFERING) { stallSince = 0; return; }
    long now = android.os.SystemClock.elapsedRealtime();
    if (stallSince == 0) { stallSince = now; return; }
    boolean live = url != null && url.contains("/live/");
    try { live = live || player.isCurrentMediaItemLive(); } catch (Throwable t) { /* opcional */ }
    /* Tiempo máximo cargando: en vivo es menor; películas y series esperan más (archivos pesados) */
    long limit = playStarted ? (live ? 10000L : 15000L) : (live ? 12000L : 20000L);
    if (now - stallSince < limit) return;
    stallSince = now;
    stallHits++;
    if (stallHits <= 2) {
      try {
        long pos = (playStarted && !live) ? player.getCurrentPosition() : 0;
        MediaItem mi = player.getCurrentMediaItem();
        if (mi != null) {
          status.setText("Reconectando…");
          if (pos > 0) player.setMediaItem(mi, pos); else player.setMediaItem(mi);
          player.prepare();
          player.play();
          return;
        }
      } catch (Throwable t) { /* seguir al siguiente escalón */ }
    }
    String selectedEngine = getIntent().getStringExtra("engine");
    if (selectedEngine == null || "auto".equals(selectedEngine)) {
      status.setText("Cambiando de reproductor…");
      launchVlc();
    } else {
      status.setText("ExoPlayer no pudo cargar este contenido.");
    }
  }

  /* Si ExoPlayer no puede, se abre el mismo contenido con VLC */
  private boolean silentSwitched = false;
  private int liveReconnects = 0;


  private void launchVlc() {
    android.content.Intent i = new android.content.Intent(this, VlcPlayerActivity.class);
    i.putExtras(getIntent());
    i.putExtra("engine", "vlc");
    i.putExtra("fromExo", true);
    if (qUrls.length > 0 && qIdx < qUrls.length) {
      i.putExtra("url", qUrls[qIdx]);
      i.putExtra("idx", qIdx);
    } else {
      i.putExtra("url", getIntent().getStringExtra("url"));
    }
    startActivity(i);
    finish();
  }

  private void parseQueue() {
    String u = getIntent().getStringExtra("urls");
    String t = getIntent().getStringExtra("titles");
    if (u != null && !u.isEmpty()) {
      qUrls = u.split("\n");
      qTitles = t == null ? new String[0] : t.split("\n");
      qIdx = getIntent().getIntExtra("idx", 0);
    }
    skipMs = getSharedPreferences("ultra4k_prefs", MODE_PRIVATE).getInt("skip", 10000);
  }

  private TextView mkBtn(String txt) {
    final TextView b = new TextView(this);
    b.setText(txt);
    b.setTextColor(GOLD);
    b.setTextSize(14);
    b.setGravity(Gravity.CENTER);
    b.setPadding(24, 12, 24, 12);
    b.setFocusable(true);
    b.setClickable(true);
    b.setOnFocusChangeListener((view, f) ->
        b.setBackgroundColor(f ? Color.argb(120, 140, 198, 63) : Color.TRANSPARENT));
    return b;
  }

  private void addExtraButtons(PlayerView pv, FrameLayout root) {
    TextView more = mkBtn("Más");
    more.setOnClickListener(x -> showMenu());
    nextBtn = mkBtn("Siguiente ›");
    nextBtn.setOnClickListener(x -> playNext());
    nextBtn.setVisibility(qIdx + 1 < qUrls.length ? View.VISIBLE : View.GONE);
    int sid = getResources().getIdentifier("exo_settings", "id", getPackageName());
    View st = sid == 0 ? null : pv.findViewById(sid);
    if (st != null && st.getParent() instanceof android.widget.LinearLayout) {
      android.widget.LinearLayout p = (android.widget.LinearLayout) st.getParent();
      int at = p.indexOfChild(st);
      p.addView(nextBtn, at);
      p.addView(more, at);
    } else {
      root.addView(more, new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.END));
    }
    bindSkip("exo_rew", -1);
    bindSkip("exo_ffwd", 1);
  }

  private void bindSkip(String name, final int dir) {
    int id = getResources().getIdentifier(name, "id", getPackageName());
    View b = id == 0 ? null : pvRef.findViewById(id);
    if (b == null) return;
    b.setOnClickListener(x -> {
      long d = player.getDuration();
      long p = player.getCurrentPosition() + dir * (long) skipMs;
      if (p < 0) p = 0;
      if (d != C.TIME_UNSET && p > d) p = d;
      player.seekTo(p);
    });
  }

  private void playNext() {
    if (qIdx + 1 >= qUrls.length) return;
    saveResume();
    qIdx++;
    url = qUrls[qIdx];
    resumeKey = "p" + url.hashCode();
    retried = false; firstInfo = ""; resumeNote = ""; retryInfo = ""; nRetries = 0;
    if (ttlView != null && qIdx < qTitles.length) ttlView.setText(qTitles[qIdx]);
    if (nextBtn != null) nextBtn.setVisibility(qIdx + 1 < qUrls.length ? View.VISIBLE : View.GONE);
    start();
  }

  private void playPrev() {
    if (qIdx <= 0) return;
    saveResume();
    qIdx--;
    url = qUrls[qIdx];
    resumeKey = "p" + url.hashCode();
    retried = false; firstInfo = ""; resumeNote = ""; retryInfo = ""; nRetries = 0;
    if (ttlView != null && qIdx < qTitles.length) ttlView.setText(qTitles[qIdx]);
    if (nextBtn != null) nextBtn.setVisibility(View.VISIBLE);
    start();
  }

  /* TV en vivo: ▲ canal siguiente, ▼ canal anterior, ◀ ▶ muestran los controles */
  @Override
  public boolean dispatchKeyEvent(android.view.KeyEvent e) {
    if (e.getAction() == android.view.KeyEvent.ACTION_DOWN && url != null && url.contains("/live/")) {
      int k = e.getKeyCode();
      if (k == android.view.KeyEvent.KEYCODE_DPAD_UP) { playNext(); if (pvRef != null) pvRef.showController(); return true; }
      if (k == android.view.KeyEvent.KEYCODE_DPAD_DOWN) { playPrev(); if (pvRef != null) pvRef.showController(); return true; }
      if ((k == android.view.KeyEvent.KEYCODE_DPAD_LEFT || k == android.view.KeyEvent.KEYCODE_DPAD_RIGHT)
          && pvRef != null && !pvRef.isControllerFullyVisible()) { pvRef.showController(); return true; }
    }
    if (e.getAction() == android.view.KeyEvent.ACTION_DOWN && url != null && !url.contains("/live/")
        && pvRef != null && player != null) {
      int k2 = e.getKeyCode();
      if (k2 == android.view.KeyEvent.KEYCODE_DPAD_LEFT || k2 == android.view.KeyEvent.KEYCODE_DPAD_RIGHT) {
        if (!pvRef.isControllerFullyVisible() || focusOnPlayPauseOrNone()) {
          seekRel(k2 == android.view.KeyEvent.KEYCODE_DPAD_RIGHT ? 1 : -1);
          pvRef.showController();
          return true;
        }
      }
    }
    return super.dispatchKeyEvent(e);
  }

  /* Menú lateral oscuro/azul (reemplaza el cuadro blanco centrado) */
  private class SideMenu {
    private final android.content.Context c;
    private String title = "";
    private String[] items = new String[0];
    private android.content.DialogInterface.OnClickListener l;
    SideMenu(android.content.Context c) { this.c = c; }
    SideMenu setTitle(String t) { title = t; return this; }
    SideMenu setItems(String[] it, android.content.DialogInterface.OnClickListener l) { items = it; this.l = l; return this; }
    void show() {
      final android.app.Dialog dlg = new android.app.Dialog(c);
      dlg.requestWindowFeature(android.view.Window.FEATURE_NO_TITLE);
      float dn = getResources().getDisplayMetrics().density;
      android.widget.LinearLayout col = new android.widget.LinearLayout(c);
      col.setOrientation(android.widget.LinearLayout.VERTICAL);
      col.setBackgroundColor(Color.rgb(10, 18, 8));
      TextView h = new TextView(c);
      h.setText(title.toUpperCase());
      h.setTextColor(GOLD);
      h.setTextSize(15);
      h.setPadding((int) (20 * dn), (int) (18 * dn), (int) (20 * dn), (int) (12 * dn));
      col.addView(h);
      View line = new View(c);
      line.setBackgroundColor(Color.rgb(140, 198, 63));
      col.addView(line, new android.widget.LinearLayout.LayoutParams(-1, (int) (2 * dn)));
      android.widget.LinearLayout box = new android.widget.LinearLayout(c);
      box.setOrientation(android.widget.LinearLayout.VERTICAL);
      android.widget.ScrollView sv = new android.widget.ScrollView(c);
      sv.addView(box);
      col.addView(sv, new android.widget.LinearLayout.LayoutParams(-1, -1));
      TextView first = null;
      for (int i = 0; i < items.length; i++) {
        final int w = i;
        final TextView t = new TextView(c);
        t.setText(items[i]);
        t.setTextColor(Color.rgb(236, 248, 216));
        t.setTextSize(17);
        t.setPadding((int) (20 * dn), (int) (15 * dn), (int) (20 * dn), (int) (15 * dn));
        t.setFocusable(true);
        t.setClickable(true);
        t.setOnFocusChangeListener((view, f) ->
            t.setBackgroundColor(f ? Color.rgb(140, 198, 63) : Color.TRANSPARENT));
        t.setOnClickListener(view -> { dlg.dismiss(); if (l != null) l.onClick(dlg, w); });
        box.addView(t);
        if (first == null) first = t;
      }
      dlg.setContentView(col);
      android.view.Window win = dlg.getWindow();
      if (win != null) {
        win.setBackgroundDrawable(new android.graphics.drawable.ColorDrawable(Color.TRANSPARENT));
        win.setGravity(Gravity.END | Gravity.TOP);
        win.setLayout((int) (320 * dn), WindowManager.LayoutParams.MATCH_PARENT);
        win.setDimAmount(0.35f);
        win.getDecorView().setSystemUiVisibility(
            View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION |
            View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_LAYOUT_STABLE);
      }
      dlg.show();
      if (first != null) first.requestFocus();
    }
  }

  private void showMenu() {
    java.util.ArrayList<String> it = new java.util.ArrayList<>();
    it.add("Calidad: " + CalidadUi.actual(player));
    it.add("Audio");
    it.add("Subtítulos");
    it.add("Velocidad");
    it.add("Temporizador para dormir");
    it.add("Salto: " + (skipMs / 1000) + " s");
    it.add("Buffer: " + BUF_NAMES[bufferProfile()]);
    it.add("Reproducir con VLC");
    it.add("Reproducir con MPV");
    if (url != null && url.contains("/live/")) it.add("Formato de respaldo");
    new SideMenu(this)
        .setTitle("Opciones")
        .setItems(it.toArray(new String[0]), (d, n) -> {
          int w = n - 1;
          if (n == 0) CalidadUi.elegir(this, player, C.TRACK_TYPE_VIDEO);
          else if (w == 0) pickTrack(C.TRACK_TYPE_AUDIO);
          else if (w == 1) pickTrack(C.TRACK_TYPE_TEXT);
          else if (w == 2) pickSpeed();
          else if (w == 3) pickSleep();
          else if (w == 4) pickSkip();
          else if (w == 5) pickBuffer();
          else if (w == 6) launchVlc();
          else if (w == 7) launchMpv();
          else pickFormat();
        }).show();
  }

  /* Perfiles de búfer (se guardan y se aplican en la siguiente reproducción) */
  private static final String[] BUF_NAMES = {"Rápido sin cortes", "Normal", "Estable"};

  private int bufferProfile() {
    int b = getSharedPreferences("ultra4k_prefs", MODE_PRIVATE).getInt("buffer", 0);
    return (b < 0 || b > 2) ? 0 : b;
  }

  private void pickBuffer() {
    new SideMenu(this).setTitle("Buffer")
        .setItems(new String[]{
            "Rápido sin cortes · empieza en ~1 s · reserva 10/40 s · recomendado",
            "Normal · 15/50 s · uso general",
            "Estable · 30/90 s · internet lenta o 4K"}, (d, w) -> {
          getSharedPreferences("ultra4k_prefs", MODE_PRIVATE).edit().putInt("buffer", w).apply();
          say("Buffer: " + BUF_NAMES[w] + " · se aplica en la próxima reproducción");
        }).show();
  }

  private void say(String m) { status.setText(m); status.removeCallbacks(clear); status.postDelayed(clear, 4000); }

  private void pickTrack(final int type) {
    final java.util.ArrayList<String> names = new java.util.ArrayList<>();
    final java.util.ArrayList<Tracks.Group> gs = new java.util.ArrayList<>();
    final java.util.ArrayList<Integer> idx = new java.util.ArrayList<>();
    if (type == C.TRACK_TYPE_TEXT) { names.add("Desactivados"); gs.add(null); idx.add(-1); }
    for (Tracks.Group g : player.getCurrentTracks().getGroups()) {
      if (g.getType() != type) continue;
      for (int i = 0; i < g.length; i++) {
        androidx.media3.common.Format f = g.getTrackFormat(i);
        String n = f.label != null ? f.label
            : (f.language != null ? new java.util.Locale(f.language).getDisplayLanguage()
            : "Pista " + (names.size() + 1));
        names.add(n); gs.add(g); idx.add(i);
      }
    }
    if (names.isEmpty() || (type == C.TRACK_TYPE_TEXT && names.size() == 1)) {
      say(type == C.TRACK_TYPE_TEXT ? "Sin subtítulos disponibles" : "Sin pistas de audio alternas");
      return;
    }
    new SideMenu(this)
        .setTitle(type == C.TRACK_TYPE_TEXT ? "Subtítulos" : "Audio")
        .setItems(names.toArray(new String[0]), (d, w) -> {
          androidx.media3.common.TrackSelectionParameters.Builder b =
              player.getTrackSelectionParameters().buildUpon();
          if (gs.get(w) == null) {
            b.setTrackTypeDisabled(type, true);
          } else {
            b.setTrackTypeDisabled(type, false);
            b.setOverrideForType(new androidx.media3.common.TrackSelectionOverride(
                gs.get(w).getMediaTrackGroup(), idx.get(w)));
          }
          player.setTrackSelectionParameters(b.build());
        }).show();
  }

  private void pickSpeed() {
    final float[] v = {0.5f, 0.75f, 1f, 1.25f, 1.5f, 2f};
    new SideMenu(this).setTitle("Velocidad")
        .setItems(new String[]{"0.5x", "0.75x", "Normal", "1.25x", "1.5x", "2x"}, (d, w) ->
            player.setPlaybackParameters(new androidx.media3.common.PlaybackParameters(v[w])))
        .show();
  }

  private void pickSleep() {
    final int[] mins = {0, 15, 30, 45, 60, 90};
    new SideMenu(this).setTitle("Temporizador para dormir")
        .setItems(new String[]{"Desactivado", "15 minutos", "30 minutos", "45 minutos", "60 minutos", "90 minutos"}, (d, w) -> {
          if (sleepR != null) uiH.removeCallbacks(sleepR);
          sleepR = null;
          if (mins[w] > 0) {
            sleepR = () -> { player.pause(); say("Temporizador: reproducción detenida"); };
            uiH.postDelayed(sleepR, mins[w] * 60000L);
            say("Se detendrá en " + mins[w] + " min");
          }
        }).show();
  }

  private void pickSkip() {
    final int[] secs = {10, 30, 60};
    new SideMenu(this).setTitle("Salto de retroceso/avance")
        .setItems(new String[]{"10 segundos", "30 segundos", "60 segundos"}, (d, w) -> {
          skipMs = secs[w] * 1000;
          getSharedPreferences("ultra4k_prefs", MODE_PRIVATE).edit().putInt("skip", skipMs).apply();
        }).show();
  }

  private void pickFormat() {
    final String[] ex = {"m3u8", "ts", "mp4"};
    new SideMenu(this).setTitle("Formato de respaldo")
        .setItems(new String[]{"M3U8 (HLS)", "TS", "MP4"}, (d, w) -> {
          url = url.replaceAll("\\.(m3u8|ts|mp4|mkv)$", "." + ex[w]);
          retried = true;
          say("Probando " + ex[w].toUpperCase() + "…");
          start();
        }).show();
  }

  @Override
  protected void onStop() {
    if (sleepR != null) uiH.removeCallbacks(sleepR);
    bgStop();
    super.onStop();
  }

  /* Al salir de la app (Inicio, apagar pantalla) el canal en vivo se detiene y suelta la conexión; al volver se reconecta.
     Antes seguía descargando en segundo plano. */
  private boolean bgPaused = false;
  private MediaItem bgItem = null;

  private void bgStop() {
    try {
      if (player == null) return;
      boolean live = url != null && url.contains("/live/");
      try { live = live || player.isCurrentMediaItemLive(); } catch (Throwable t) { /* opcional */ }
      if (live) { bgItem = player.getCurrentMediaItem(); player.stop(); } else { player.pause(); }
      bgPaused = true;
    } catch (Throwable t) { /* ignorar */ }
  }

  @Override
  protected void onStart() {
    super.onStart();
    if (!bgPaused) return;
    bgPaused = false;
    try {
      if (player == null) return;
      if (bgItem != null) { player.setMediaItem(bgItem); bgItem = null; player.prepare(); }
      player.play();
    } catch (Throwable t) { /* ignorar */ }
  }


  private String describe(PlaybackException e) {
    Throwable c = e.getCause();

    if (c instanceof HttpDataSource.InvalidResponseCodeException) {
      return "HTTP " +
          ((HttpDataSource.InvalidResponseCodeException) c).responseCode;
    }

    return e.getErrorCodeName();
  }

  private void start() {
    /* Si en este canal ya funcionó VLC o MPV (y ExoPlayer falló), abrir directo con ese; solo en modo Automático */
    if (!memChecked) {
      memChecked = true;
      String eng = getIntent().getStringExtra("engine");
      if (eng == null || "auto".equals(eng)) {
        String me = NetKit.engGet(this, url);
        if ("vlc".equals(me)) { status.setText("Abriendo con VLC (funcionó antes en este canal)…"); launchVlc(); return; }
        if ("mpv".equals(me)) { status.setText("Abriendo con MPV (funcionó antes en este canal)…"); launchMpv(); return; }
      }
    }
    NetKit.warm(url);
    t0 = android.os.SystemClock.elapsedRealtime();
    slowRetried = false;
    altTried = false;
    if (audioOff) {
      audioOff = false;
      try { player.setTrackSelectionParameters(player.getTrackSelectionParameters().buildUpon().setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, false).build()); } catch (Throwable t) { /* opcional */ }
    }
    playStarted = false;
    stallSince = 0;
    stallHits = 0;
    armWatch();
    long saved = 0;
    if (!retried) saved = getSharedPreferences(PREFS, MODE_PRIVATE).getLong(resumeKey, 0);
    MediaItem item = NetKit.mediaItemForUrl(url);
    if (saved > 0) {
      player.setMediaItem(item, saved);
      resumeNote = "\nRetomando desde " + fmt(saved);
    } else {
      player.setMediaItem(item);
    }
    player.prepare();
    player.play();
  }

  private String fmt(long ms) {
    long sec = ms / 1000;
    return String.format(java.util.Locale.US, "%d:%02d:%02d", sec / 3600, (sec % 3600) / 60, sec % 60);
  }

  /* Continuar viendo: solo películas/series (duración > 10 min, no en vivo) */
  private void saveResume() {
    try {
      if (player == null) return;
      long dur = player.getDuration();
      long pos = player.getCurrentPosition();
      if (dur == C.TIME_UNSET || dur < 600000 || player.isCurrentMediaItemLive()) return;
      android.content.SharedPreferences.Editor ed =
          getSharedPreferences(PREFS, MODE_PRIVATE).edit();
      if (pos > 30000 && pos < dur - 60000) ed.putLong(resumeKey, pos);
      else ed.remove(resumeKey);
      ed.apply();
    } catch (Exception e) { /* opcional */ }
  }

  @Override
  protected void onPause() {
    saveResume();
    super.onPause();
  }

  @Override
  protected void onDestroy() {
    saveResume();
    try { if (status != null) status.removeCallbacks(stallWatch); } catch (Throwable t) { /* ignorar */ }
    if (player != null) player.release();
    super.onDestroy();
  }
}
JAVA

mkdir -p android/app/src/main/assets
mkdir -p android/app/src/main/assets/fonts
cp fonts/*.ttf android/app/src/main/assets/fonts/ 2>/dev/null || true
cat > $PKG/AltPlayerActivity.java <<'ALTJAVA'
package com.ultra4k.app;

import android.app.Activity;
import android.graphics.Color;
import android.graphics.PorterDuff;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowManager;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.TextView;
import java.lang.reflect.Constructor;
import java.lang.reflect.Field;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Method;
import java.lang.reflect.Modifier;
import java.util.ArrayList;

/*
 * Reproductores de respaldo: VLC (LibVLC) y MPV (libmpv).
 * Se usan SOLO cuando ExoPlayer no puede abrir un contenido (o si el usuario los elige a mano).
 * Las librerías se llaman por reflexión: si alguna no está en la APK, ese reproductor se omite
 * y la app sigue funcionando con normalidad.
 */
public class AltPlayerActivity extends Activity implements SurfaceHolder.Callback {
  private static final int ACCENT = Color.rgb(124,190,48);
  private static final String UA = "VLC/3.0.18 LibVLC/3.0.18";
  private static final long TIMEOUT_MS = 22000;
  private static final Object MPV_LOCK = new Object();
  private static final String[] ASP = {"Normal", "16:9", "4:3", "Llenar"};

  private final Handler h = new Handler(Looper.getMainLooper());
  private FrameLayout root;
  private SurfaceView sv;
  private LinearLayout ovl;
  private TextView tTitle, tEngine, tStatus, tTime, tHint;
  private ProgressBar bar;

  private String[] urls = new String[0];
  private String title = "";
  private long startPos = 0;
  private final ArrayList<String[]> attempts = new ArrayList<>(); /* {motor, url} */
  private int attemptIdx = -1;
  private String engine = "";
  private String curUrl = "";

  private boolean engineStarted = false, started = false, destroyed = false, finalFail = false;
  /* Vigilante de progreso (VLC / MPV) */
  private long lastPos = -1, lastMoveAt = 0, healthySince = 0;
  private int posMoves = 0, stallRetries = 0;
  private boolean isLive = false;
  private long t0 = 0;
  private int aspect = 0;
  private final StringBuilder errLog = new StringBuilder();

  /* VLC */
  private Object libVlc, vlcMp, vlcVout;
  /* MPV */
  private boolean mpvUp = false;
  private Class<?> mpvCls;
  private Object mpvObj = null; /* libmpv 1.0.0: create() devuelve una instancia; los demás métodos son de instancia */

  /* ===================== Reflexión ===================== */
  private static Class<?> wrap(Class<?> c) {
    if (!c.isPrimitive()) return c;
    if (c == int.class) return Integer.class;
    if (c == long.class) return Long.class;
    if (c == boolean.class) return Boolean.class;
    if (c == float.class) return Float.class;
    if (c == double.class) return Double.class;
    if (c == short.class) return Short.class;
    if (c == byte.class) return Byte.class;
    if (c == char.class) return Character.class;
    return c;
  }

  private static boolean fits(Class<?>[] pt, Object[] a) {
    if (pt.length != a.length) return false;
    for (int i = 0; i < pt.length; i++) {
      if (a[i] == null) {
        if (pt[i].isPrimitive()) return false;
        continue;
      }
      if (!wrap(pt[i]).isAssignableFrom(a[i].getClass())) return false;
    }
    return true;
  }

  /* Llama a un método por nombre (estático, de instancia o de un objeto Kotlin "INSTANCE") */
  private static Object inv(Object target, Class<?> c, String name, Object... a) throws Exception {
    Object recv = target;
    for (int pass = 0; pass < 2; pass++) {
      for (Method m : c.getMethods()) {
        if (!m.getName().equals(name) || !fits(m.getParameterTypes(), a)) continue;
        boolean st = Modifier.isStatic(m.getModifiers());
        if (recv == null && !st) continue;
        m.setAccessible(true);
        try {
          return m.invoke(st ? null : recv, a);
        } catch (InvocationTargetException ite) {
          Throwable cause = ite.getCause();
          if (cause instanceof Exception) throw (Exception) cause;
          throw ite;
        }
      }
      if (pass == 0 && recv == null) {
        try {
          Field f = c.getField("INSTANCE");
          recv = f.get(null);
        } catch (Throwable t) {
          break;
        }
        if (recv == null) break;
      } else {
        break;
      }
    }
    throw new NoSuchMethodException(c.getSimpleName() + "." + name + "/" + a.length);
  }

  private static Object call(Object target, String name, Object... a) throws Exception {
    return inv(target, target.getClass(), name, a);
  }

  private static Object build(Class<?> c, Object... a) throws Exception {
    for (Constructor<?> k : c.getConstructors()) {
      if (!fits(k.getParameterTypes(), a)) continue;
      try {
        return k.newInstance(a);
      } catch (InvocationTargetException ite) {
        Throwable cause = ite.getCause();
        if (cause instanceof Exception) throw (Exception) cause;
        throw ite;
      }
    }
    throw new NoSuchMethodException(c.getSimpleName() + ".<init>/" + a.length);
  }

  private static int fieldInt(Object o, String n, int def) {
    try {
      return o.getClass().getField(n).getInt(o);
    } catch (Throwable t) {
      return def;
    }
  }

  private static String fieldStr(Object o, String n) {
    try {
      Object v = o.getClass().getField(n).get(o);
      return v == null ? "" : String.valueOf(v);
    } catch (Throwable t) {
      return "";
    }
  }

  private boolean isVlc() { return "vlc".equals(engine); }

  /* ===================== Ciclo de vida ===================== */
  @Override
  protected void onCreate(Bundle b) {
    super.onCreate(b);
    getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
    getWindow().getDecorView().setSystemUiVisibility(
        View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION |
        View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_LAYOUT_STABLE);

    String u0 = getIntent().getStringExtra("url");
    String[] us = getIntent().getStringArrayExtra("urls");
    if (us == null || us.length == 0) us = new String[]{u0 == null ? "" : u0};
    urls = us;
    String t = getIntent().getStringExtra("title");
    title = t == null ? "" : t;
    startPos = getIntent().getLongExtra("pos", 0);
    String first = getIntent().getStringExtra("engine");

    /* Orden de intentos: VLC con hasta 2 enlaces y después MPV con el enlace original */
    if (!"mpv".equals(first)) {
      for (int i = 0; i < urls.length && i < 2; i++) attempts.add(new String[]{"vlc", urls[i]});
    }
    attempts.add(new String[]{"mpv", urls[0]});

    buildUi();
    h.postDelayed(tick, 500);
    nextAttempt();
  }

  private TextView mkText(int sp, int color) {
    TextView v = new TextView(this);
    v.setTextColor(color);
    v.setTextSize(sp);
    v.setShadowLayer(4f, 0f, 0f, Color.BLACK);
    return v;
  }

  private void buildUi() {
    final float dn = getResources().getDisplayMetrics().density;
    root = new FrameLayout(this);
    root.setBackgroundColor(Color.BLACK);

    ovl = new LinearLayout(this);
    ovl.setOrientation(LinearLayout.VERTICAL);
    ovl.setPadding((int) (28 * dn), (int) (18 * dn), (int) (28 * dn), (int) (18 * dn));

    LinearLayout top = new LinearLayout(this);
    top.setOrientation(LinearLayout.HORIZONTAL);
    tTitle = mkText(20, Color.rgb(236, 248, 216));
    tTitle.setText(title);
    tTitle.setSingleLine(true);
    top.addView(tTitle, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
    tEngine = mkText(13, Color.rgb(236, 248, 216));
    tEngine.setBackgroundColor(ACCENT);
    tEngine.setPadding((int) (10 * dn), (int) (4 * dn), (int) (10 * dn), (int) (4 * dn));
    top.addView(tEngine, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
    ovl.addView(top, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

    View spacer = new View(this);
    ovl.addView(spacer, new LinearLayout.LayoutParams(1, 0, 1f));

    bar = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
    bar.setMax(1000);
    try { bar.getProgressDrawable().setColorFilter(ACCENT, PorterDuff.Mode.SRC_IN); } catch (Throwable t) { /* opcional */ }
    ovl.addView(bar, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, (int) (6 * dn)));
    tTime = mkText(15, Color.rgb(236, 248, 216));
    ovl.addView(tTime, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
    tHint = mkText(12, Color.rgb(170, 190, 145));
    tHint.setText("OK pausa · ◀ ▶ ±10 s · ▲ audio · ▼ subtítulos · MENÚ aspecto");
    ovl.addView(tHint, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

    root.addView(ovl, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

    tStatus = mkText(18, Color.rgb(236, 248, 216));
    tStatus.setGravity(Gravity.CENTER);
    tStatus.setBackgroundColor(Color.argb(190, 8, 16, 6));
    tStatus.setPadding((int) (22 * dn), (int) (14 * dn), (int) (22 * dn), (int) (14 * dn));
    FrameLayout.LayoutParams sp = new FrameLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
    sp.gravity = Gravity.CENTER;
    root.addView(tStatus, sp);
    setContentView(root);
  }

  private final Runnable hideOvl = new Runnable() {
    @Override public void run() { if (ovl != null && started) ovl.setVisibility(View.INVISIBLE); }
  };

  private void showOvl() {
    if (ovl == null) return;
    ovl.setVisibility(View.VISIBLE);
    h.removeCallbacks(hideOvl);
    h.postDelayed(hideOvl, 4500);
  }

  private void say(String m) {
    tStatus.setText(m);
    tStatus.setVisibility(View.VISIBLE);
    h.removeCallbacks(clearSay);
    h.postDelayed(clearSay, 1800);
  }

  private final Runnable clearSay = new Runnable() {
    @Override public void run() { if (started && !finalFail) { tStatus.setText(""); tStatus.setVisibility(View.GONE); } }
  };

  /* ===================== Intentos ===================== */
  private void nextAttempt() {
    if (destroyed) return;
    releaseEngines();
    attemptIdx++;
    if (attemptIdx >= attempts.size()) { showFinalError(); return; }
    String[] a = attempts.get(attemptIdx);
    engine = a[0];
    curUrl = a[1];
    started = false;
    engineStarted = false;
    isLive = !(curUrl.contains("/movie/") || curUrl.contains("/series/"));
    t0 = SystemClock.elapsedRealtime();
    lastPos = -1; lastMoveAt = t0; posMoves = 0;
    tEngine.setText(isVlc() ? "VLC" : "MPV");
    tStatus.setVisibility(View.VISIBLE);
    tStatus.setText("Probando con " + (isVlc() ? "VLC" : "MPV") + "…");
    ovl.setVisibility(View.VISIBLE);
    bar.setProgress(0);
    tTime.setText("");

    if (sv != null) {
      try { sv.getHolder().removeCallback(this); root.removeView(sv); } catch (Throwable t) { /* ignorar */ }
    }
    sv = new SurfaceView(this);
    sv.getHolder().addCallback(this);
    root.addView(sv, 0, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
  }

  private void failAttempt(String why) {
    if (destroyed) return;
    errLog.append(isVlc() ? "VLC: " : "MPV: ").append(why).append("\n");
    nextAttempt();
  }

  private void showFinalError() {
    finalFail = true;
    try { NetKit.engDel(this, urls[0]); } catch (Throwable t) { /* opcional */ }  /* ningún motor sirvió: la próxima vez probar ExoPlayer otra vez */
    started = false;
    releaseEngines();
    try { if (sv != null) root.removeView(sv); } catch (Throwable t) { /* ignorar */ }
    sv = null;
    ovl.setVisibility(View.VISIBLE);
    tTime.setText("");
    tEngine.setText("ExoPlayer · VLC · MPV");
    tStatus.setVisibility(View.VISIBLE);
    String d = errLog.toString().trim();
    if (d.length() > 220) d = d.substring(0, 220);
    tStatus.setText("Ningún reproductor pudo abrir este contenido.\nPuede estar caído en el servidor.\n" + d + "\n\nPulsa Atrás para salir.");
  }

  /* ===================== Superficie ===================== */
  @Override
  public void surfaceCreated(SurfaceHolder holder) {
    if (destroyed || finalFail || engineStarted) return;
    engineStarted = true;
    try {
      if (isVlc()) startVlc(); else startMpv();
    } catch (Throwable t) {
      String m = t.getClass().getSimpleName() + (t.getMessage() == null ? "" : ": " + t.getMessage());
      if (m.length() > 90) m = m.substring(0, 90);
      engineStarted = false;
      failAttempt(m);
    }
  }

  @Override
  public void surfaceChanged(SurfaceHolder holder, int format, int w, int hh) {
    try {
      if (isVlc() && vlcVout != null) call(vlcVout, "setWindowSize", Integer.valueOf(w), Integer.valueOf(hh));
      else if (!isVlc() && mpvUp) inv(mpvObj, mpvCls, "setPropertyString", "android-surface-size", w + "x" + hh);
    } catch (Throwable t) { /* opcional */ }
  }

  @Override
  public void surfaceDestroyed(SurfaceHolder holder) { /* la liberación se hace en releaseEngines() */ }

  /* ===================== VLC ===================== */
  private void startVlc() throws Exception {
    Class<?> cLib = Class.forName("org.videolan.libvlc.LibVLC");
    ArrayList<String> o = new ArrayList<>();
    o.add("--network-caching=800");
    o.add("--live-caching=800");
    o.add("--file-caching=800");
    o.add("--http-reconnect");
    o.add("--http-user-agent=" + UA);
    libVlc = build(cLib, getApplicationContext(), o);
    Class<?> cMp = Class.forName("org.videolan.libvlc.MediaPlayer");
    vlcMp = build(cMp, libVlc);
    vlcVout = call(vlcMp, "getVLCVout");
    call(vlcVout, "setVideoView", sv);
    call(vlcVout, "attachViews");
    try { call(vlcVout, "setWindowSize", Integer.valueOf(sv.getWidth()), Integer.valueOf(sv.getHeight())); } catch (Throwable t) { /* opcional */ }

    Class<?> cMedia = Class.forName("org.videolan.libvlc.Media");
    Object media = build(cMedia, libVlc, android.net.Uri.parse(curUrl));
    try { call(media, "addOption", ":network-caching=800"); } catch (Throwable t) { /* opcional */ }
    try { call(media, "addOption", ":http-reconnect"); } catch (Throwable t) { /* opcional */ }
    try { call(media, "setHWDecoderEnabled", Boolean.TRUE, Boolean.FALSE); } catch (Throwable t) { /* opcional */ }
    call(vlcMp, "setMedia", media);
    try { call(media, "release"); } catch (Throwable t) { /* opcional */ }
    call(vlcMp, "play");
  }

  /* 0 cargando, 1 reproduciendo, 2 pausa, 3 terminó, 4 error */
  private int vlcState() {
    if (vlcMp == null) return 0;
    try {
      int s = ((Number) call(vlcMp, "getPlayerState")).intValue();
      if (s == 3) return 1;
      if (s == 4) return 2;
      if (s == 6) return 3;
      if (s == 7) return 4;
      if (s == 5) return started ? 3 : 0;
      return 0;
    } catch (Throwable t) {
      try {
        return Boolean.TRUE.equals(call(vlcMp, "isPlaying")) ? 1 : 0;
      } catch (Throwable t2) {
        return 0;
      }
    }
  }

  private void releaseVlc() {
    final Object mp = vlcMp, lib = libVlc, vo = vlcVout;
    vlcMp = null;
    libVlc = null;
    vlcVout = null;
    if (mp == null) return;
    try { if (vo != null) call(vo, "detachViews"); } catch (Throwable t) { /* ignorar */ }
    new Thread(new Runnable() {
      @Override public void run() {
        try { call(mp, "stop"); } catch (Throwable t) { /* ignorar */ }
        try { call(mp, "release"); } catch (Throwable t) { /* ignorar */ }
        try { if (lib != null) call(lib, "release"); } catch (Throwable t) { /* ignorar */ }
      }
    }).start();
  }

  private void vlcCycleTrack(boolean audio) {
    try {
      Object[] arr = (Object[]) call(vlcMp, audio ? "getAudioTracks" : "getSpuTracks");
      if (arr == null || arr.length == 0) { say(audio ? "Sin pistas de audio" : "Sin subtítulos"); return; }
      int cur = ((Number) call(vlcMp, audio ? "getAudioTrack" : "getSpuTrack")).intValue();
      int idx = -1;
      for (int i = 0; i < arr.length; i++) if (fieldInt(arr[i], "id", -2) == cur) idx = i;
      idx = (idx + 1) % arr.length;
      call(vlcMp, audio ? "setAudioTrack" : "setSpuTrack", Integer.valueOf(fieldInt(arr[idx], "id", -1)));
      String n = fieldStr(arr[idx], "name");
      say((audio ? "Audio: " : "Subtítulos: ") + (n.isEmpty() ? "pista " + (idx + 1) : n));
    } catch (Throwable t) {
      say(audio ? "No se pudo cambiar el audio" : "No se pudieron cambiar los subtítulos");
    }
  }

  /* ===================== MPV ===================== */
  private void mpvOpt(String n, String v) {
    try { inv(mpvObj, mpvCls, "setOptionString", n, v); } catch (Throwable t) { /* opción no soportada */ }
  }

  private void mpvCmd(String... c) throws Exception {
    inv(mpvObj, mpvCls, "command", (Object) c);
  }

  private void startMpv() throws Exception {
    NetKit.warm(curUrl);
    synchronized (MPV_LOCK) {
      mpvCls = Class.forName("dev.jdtech.mpv.MPVLib");
      mpvObj = null;
      Object created;
      try {
        created = inv(null, mpvCls, "create", getApplicationContext());
      } catch (NoSuchMethodException nsm) {
        created = inv(null, mpvCls, "create", getApplicationContext(), "v");
      }
      /* libmpv 1.0.0: create() devuelve la instancia (MPVLib). En versiones viejas devuelve nada y todo es estático. */
      if (created != null && mpvCls.isInstance(created)) mpvObj = created;
      mpvUp = true;
      mpvOpt("vo", "gpu");
      mpvOpt("gpu-context", "android");
      mpvOpt("opengl-es", "yes");
      mpvOpt("hwdec", "mediacodec,mediacodec-copy");
      mpvOpt("hwdec-codecs", "h264,hevc,mpeg4,mpeg2video,vp8,vp9,av1");
      mpvOpt("ao", "audiotrack,opensles");
      mpvOpt("user-agent", UA);
      mpvOpt("cache", "yes");
      int profile = getSharedPreferences("ultra4k_prefs", MODE_PRIVATE).getInt("buffer", 0);
      int cacheSecs = profile == 0 ? 8 : (profile == 2 ? 20 : 12);
      String cacheBytes = profile == 0 ? "25165824" : (profile == 2 ? "33554432" : "25165824");
      mpvOpt("cache-secs", String.valueOf(cacheSecs));
      mpvOpt("demuxer-max-bytes", cacheBytes);
      mpvOpt("network-timeout", "15");
      mpvOpt("cache-pause-initial", "no");
      mpvOpt("cache-pause-wait", "0.5");
      mpvOpt("demuxer-readahead-secs", "6");
      mpvOpt("vd-lavc-fast", "yes");
      mpvOpt("vd-lavc-threads", "4");
      mpvOpt("audio-buffer", "0.2");
      mpvOpt("stream-lavf-o", "reconnect=1,reconnect_streamed=1,reconnect_delay_max=3");
      mpvOpt("tls-verify", "yes");
      mpvOpt("keep-open", "no");
      mpvOpt("idle", "yes");
      mpvOpt("save-position-on-quit", "no");
      /* La superficie se conecta ANTES de init() (libmpv 1.0.0 lo exige) */
      inv(mpvObj, mpvCls, "attachSurface", sv.getHolder().getSurface());
      mpvOpt("force-window", "yes");
      inv(mpvObj, mpvCls, "init");
      try { inv(mpvObj, mpvCls, "setPropertyString", "vo", "gpu"); } catch (Throwable t) { /* opcional */ }
      long sec = startPos / 1000;
      if (!isLive && sec > 10) mpvCmd("loadfile", curUrl, "replace", "-1", "start=" + sec);
      else mpvCmd("loadfile", curUrl);
    }
  }

  private Double mpvD(String n) {
    try {
      Object o = inv(mpvObj, mpvCls, "getPropertyDouble", n);
      return o instanceof Number ? Double.valueOf(((Number) o).doubleValue()) : null;
    } catch (Throwable t) {
      return null;
    }
  }

  private Boolean mpvB(String n) {
    try {
      Object o = inv(mpvObj, mpvCls, "getPropertyBoolean", n);
      return o instanceof Boolean ? (Boolean) o : null;
    } catch (Throwable t) {
      return null;
    }
  }

  private int mpvState() {
    if (!mpvUp) return 0;
    Double tp = mpvD("time-pos");
    Boolean idle = mpvB("idle-active");
    long el = SystemClock.elapsedRealtime() - t0;
    if (tp != null) return Boolean.TRUE.equals(mpvB("pause")) ? 2 : 1;
    if (Boolean.TRUE.equals(idle) && el > 4000) return started ? 3 : 4;
    return 0;
  }

  private void releaseMpv() {
    if (!mpvUp) return;
    mpvUp = false;
    final Class<?> c = mpvCls;
    final Object inst = mpvObj;
    try { mpvCmd("stop"); } catch (Throwable t) { /* ignorar */ }
    try { inv(inst, c, "detachSurface"); } catch (Throwable t) { /* ignorar */ }
    new Thread(new Runnable() {
      @Override public void run() {
        synchronized (MPV_LOCK) {
          try { inv(inst, c, "destroy"); } catch (Throwable t) { /* ignorar */ }
        }
      }
    }).start();
  }

  /* ===================== Sondeo de estado ===================== */
  private final Runnable tick = new Runnable() {
    @Override public void run() {
      if (destroyed) return;
      try { poll(); } catch (Throwable t) { /* ignorar */ }
      h.postDelayed(this, 500);
    }
  };

  private long curPos() {
    try {
      if (isVlc()) return ((Number) call(vlcMp, "getTime")).longValue();
      Double p = mpvD("time-pos");
      return p == null ? -1 : (long) (p * 1000);
    } catch (Throwable t) { return -1; }
  }

  /* Vigilante: si ya estaba reproduciendo y la imagen deja de avanzar (aunque el motor no dé error),
     reconecta el mismo motor (2 veces, retomando donde iba) y después pasa al siguiente.
     Solo se activa tras ver avanzar la posición, para no dar falsas alarmas. */
  private void checkAltStall(int st, long now) {
    if (!started || finalFail) return;
    if (st == 2) { lastMoveAt = now; return; }  /* en pausa */
    long pos = curPos();
    if (pos >= 0 && pos != lastPos) {
      if (lastPos >= 0) posMoves++;
      lastPos = pos;
      lastMoveAt = now;
      if (healthySince == 0) healthySince = now;
      if (now - healthySince > 60000) stallRetries = 0;
    }
    boolean armed = posMoves >= 3 || (isVlc() && st == 0);
    if (!armed || now - lastMoveAt < (isLive ? 12000L : 18000L)) return;
    lastMoveAt = now;
    posMoves = 0;
    healthySince = 0;
    if (!isLive && lastPos > 10000) startPos = lastPos;
    if (stallRetries < 2) {
      stallRetries++;
      attemptIdx--;  /* repite el mismo motor */
      nextAttempt();
      tStatus.setText("Reconectando…");
    } else {
      stallRetries = 0;
      failAttempt("se quedó cargando");
    }
  }

  private void poll() {
    if (finalFail || attemptIdx < 0 || attemptIdx >= attempts.size()) return;
    long now = SystemClock.elapsedRealtime();
    if (!engineStarted) {
      if (now - t0 > TIMEOUT_MS) failAttempt("no se pudo iniciar");
      return;
    }
    int st = isVlc() ? vlcState() : mpvState();
    checkAltStall(st, now);
    if (finalFail || !engineStarted) return;  /* el vigilante pudo reiniciar el intento */
    if (st == 1 || st == 2) {
      if (!started) {
        started = true;
        /* Si llegó aquí porque VLC falló en modo automático, recordar que este motor sí funciona en este canal */
        if (getIntent().getBooleanExtra("fromVlc", false)) NetKit.engPut(this, curUrl, engine);
        tStatus.setText("");
        tStatus.setVisibility(View.GONE);
        if (isVlc() && !isLive && startPos > 10000) {
          try { call(vlcMp, "setTime", Long.valueOf(startPos)); } catch (Throwable t) { /* opcional */ }
        }
        showOvl();
      }
      updateBar();
    } else if (st == 4) {
      failAttempt(started ? "error durante la reproducción" : "no pudo abrir el contenido");
    } else if (st == 3) {
      if (started) finish(); else failAttempt("terminó sin reproducir");
    } else if (!started && now - t0 > TIMEOUT_MS) {
      failAttempt("sin respuesta en " + (TIMEOUT_MS / 1000) + " s");
    }
  }

  private static String fmt(long ms) {
    long s = Math.max(0, ms / 1000);
    long hh = s / 3600, mm = (s % 3600) / 60, ss = s % 60;
    return hh > 0 ? String.format(java.util.Locale.US, "%d:%02d:%02d", hh, mm, ss)
                  : String.format(java.util.Locale.US, "%02d:%02d", mm, ss);
  }

  private void updateBar() {
    long pos = 0, len = 0;
    try {
      if (isVlc()) {
        pos = ((Number) call(vlcMp, "getTime")).longValue();
        len = ((Number) call(vlcMp, "getLength")).longValue();
      } else {
        Double p = mpvD("time-pos"), d = mpvD("duration");
        pos = p == null ? 0 : (long) (p * 1000);
        len = d == null ? 0 : (long) (d * 1000);
      }
    } catch (Throwable t) { /* ignorar */ }
    if (len > 0) {
      bar.setVisibility(View.VISIBLE);
      bar.setProgress((int) Math.min(1000, pos * 1000 / len));
      tTime.setText(fmt(pos) + " / " + fmt(len));
    } else {
      bar.setVisibility(View.INVISIBLE);
      tTime.setText("EN VIVO");
    }
  }

  /* ===================== Control remoto ===================== */
  private boolean paused() {
    try {
      if (isVlc()) return !Boolean.TRUE.equals(call(vlcMp, "isPlaying"));
      return Boolean.TRUE.equals(mpvB("pause"));
    } catch (Throwable t) { return false; }
  }

  private void togglePause() {
    try {
      if (isVlc()) {
        if (paused()) call(vlcMp, "play"); else call(vlcMp, "pause");
      } else {
        mpvCmd("cycle", "pause");
      }
    } catch (Throwable t) { /* ignorar */ }
  }

  private void seekBy(int sec) {
    if (isLive) return;
    try {
      if (isVlc()) {
        long cur = ((Number) call(vlcMp, "getTime")).longValue();
        call(vlcMp, "setTime", Long.valueOf(Math.max(0, cur + sec * 1000L)));
      } else {
        mpvCmd("seek", String.valueOf(sec), "relative");
      }
      say((sec > 0 ? "▶▶ +" : "◀◀ ") + sec + " s");
    } catch (Throwable t) { /* ignorar */ }
  }

  private void cycleAspect() {
    aspect = (aspect + 1) % ASP.length;
    try {
      if (isVlc()) {
        String v = null;
        if (aspect == 1) v = "16:9";
        else if (aspect == 2) v = "4:3";
        else if (aspect == 3) v = getResources().getDisplayMetrics().widthPixels + ":" + getResources().getDisplayMetrics().heightPixels;
        call(vlcMp, "setAspectRatio", v);
      } else {
        inv(mpvObj, mpvCls, "setPropertyString", "keepaspect", aspect == 3 ? "no" : "yes");
        inv(mpvObj, mpvCls, "setPropertyString", "video-aspect-override",
            aspect == 1 ? "1.7778" : aspect == 2 ? "1.3333" : "-1");
      }
      say("Aspecto: " + ASP[aspect]);
    } catch (Throwable t) { say("No se pudo cambiar el aspecto"); }
  }

  private void cycleTrack(boolean audio) {
    if (!started) return;
    if (isVlc()) { vlcCycleTrack(audio); return; }
    try {
      mpvCmd("cycle", audio ? "audio" : "sub");
      say(audio ? "Audio: siguiente pista" : "Subtítulos: siguiente opción");
    } catch (Throwable t) { say("No se pudo cambiar"); }
  }

  @Override
  public boolean dispatchKeyEvent(KeyEvent e) {
    if (e.getAction() == KeyEvent.ACTION_DOWN && !finalFail) {
      int k = e.getKeyCode();
      if (k != KeyEvent.KEYCODE_BACK) showOvl();
      if (started) {
        switch (k) {
          case KeyEvent.KEYCODE_DPAD_CENTER:
          case KeyEvent.KEYCODE_ENTER:
          case KeyEvent.KEYCODE_NUMPAD_ENTER:
          case KeyEvent.KEYCODE_SPACE:
          case KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE:
            if (e.getRepeatCount() == 0) togglePause();
            return true;
          case KeyEvent.KEYCODE_MEDIA_PLAY:
            if (paused()) togglePause();
            return true;
          case KeyEvent.KEYCODE_MEDIA_PAUSE:
            if (!paused()) togglePause();
            return true;
          case KeyEvent.KEYCODE_DPAD_LEFT:
          case KeyEvent.KEYCODE_MEDIA_REWIND:
            seekBy(-10);
            return true;
          case KeyEvent.KEYCODE_DPAD_RIGHT:
          case KeyEvent.KEYCODE_MEDIA_FAST_FORWARD:
            seekBy(10);
            return true;
          case KeyEvent.KEYCODE_DPAD_UP:
            if (e.getRepeatCount() == 0) cycleTrack(true);
            return true;
          case KeyEvent.KEYCODE_DPAD_DOWN:
            if (e.getRepeatCount() == 0) cycleTrack(false);
            return true;
          case KeyEvent.KEYCODE_MENU:
          case KeyEvent.KEYCODE_INFO:
            if (e.getRepeatCount() == 0) cycleAspect();
            return true;
          default:
            break;
        }
      }
    }
    return super.dispatchKeyEvent(e);
  }

  /* ===================== Cierre ===================== */
  private void releaseEngines() {
    try { releaseVlc(); } catch (Throwable t) { /* ignorar */ }
    try { releaseMpv(); } catch (Throwable t) { /* ignorar */ }
  }

  @Override
  protected void onPause() {
    try {
      if (started) {
        if (isVlc()) { if (!paused()) call(vlcMp, "pause"); }
        else if (!paused()) mpvCmd("cycle", "pause");
      }
    } catch (Throwable t) { /* ignorar */ }
    super.onPause();
  }

  @Override
  protected void onDestroy() {
    destroyed = true;
    h.removeCallbacksAndMessages(null);
    releaseEngines();
    super.onDestroy();
  }
}
ALTJAVA

cat > $PKG/RemoteSetupPlugin.java <<'RSJAVA'
package com.ultra4k.app;

import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.NetworkInterface;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.Collections;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;

@CapacitorPlugin(name = "RemoteSetup")
public class RemoteSetupPlugin extends Plugin {
  private ServerSocket server;
  private String token = "";
  private String prefill = "";
  private int port = 0;

  @PluginMethod
  public synchronized void start(PluginCall call) {
    String s = call.getString("s", "");
    prefill = s == null ? "" : s;
    try {
      if (server == null || server.isClosed()) {
        token = String.valueOf(100000 + new SecureRandom().nextInt(900000));
        server = null;
        for (int p = 8765; p < 8785 && server == null; p++) {
          try { server = new ServerSocket(p); port = p; } catch (Exception e) { }
        }
        if (server == null) { call.reject("Sin puerto libre"); return; }
        final ServerSocket ss = server;
        Thread t = new Thread(() -> loop(ss));
        t.setDaemon(true);
        t.start();
      }
      String ip = localIp();
      if (ip == null) { call.reject("Sin red local Wi-Fi o Ethernet"); return; }
      JSObject o = new JSObject();
      o.put("url", "http://" + ip + ":" + port + "/?k=" + token);
      call.resolve(o);
    } catch (Exception e) {
      call.reject(String.valueOf(e.getMessage()));
    }
  }

  @PluginMethod
  public void stop(PluginCall call) {
    closeServer();
    call.resolve();
  }

  @Override
  protected void handleOnDestroy() {
    closeServer();
  }

  private synchronized void closeServer() {
    try { if (server != null) server.close(); } catch (Exception e) { }
    server = null;
  }

  private void loop(ServerSocket ss) {
    while (!ss.isClosed()) {
      try {
        Socket c = ss.accept();
        c.setSoTimeout(5000);
        handle(c);
      } catch (Exception e) {
        if (ss.isClosed()) break;
      }
    }
  }

  private void handle(Socket c) {
    try {
      InputStream in = c.getInputStream();
      OutputStream out = c.getOutputStream();
      String req = readLine(in);
      if (req == null) return;
      int len = 0;
      String line;
      while ((line = readLine(in)) != null && line.length() > 0) {
        if (line.toLowerCase(Locale.ROOT).startsWith("content-length:")) {
          len = Integer.parseInt(line.substring(15).trim());
        }
      }
      String[] parts = req.split(" ");
      String method = parts[0];
      String target = parts.length > 1 ? parts[1] : "/";
      String path = target, query = "";
      int q = target.indexOf('?');
      if (q >= 0) { path = target.substring(0, q); query = target.substring(q + 1); }
      Map<String, String> qs = form(query);
      if (!token.equals(qs.get("k"))) {
        reply(out, 403, "text/plain; charset=utf-8", "Codigo invalido. Escanea de nuevo el QR de la TV.");
        return;
      }
      if (method.equals("POST") && path.equals("/send")) {
        if (len > 4096) { reply(out, 413, "text/plain; charset=utf-8", "Muy grande"); return; }
        byte[] body = new byte[len];
        int got = 0;
        while (got < len) {
          int r = in.read(body, got, len - got);
          if (r < 0) break;
          got += r;
        }
        Map<String, String> f = form(new String(body, 0, got, StandardCharsets.UTF_8));
        JSObject o = new JSObject();
        o.put("s", f.containsKey("s") ? f.get("s") : "");
        o.put("u", f.containsKey("u") ? f.get("u") : "");
        o.put("p", f.containsKey("p") ? f.get("p") : "");
        notifyListeners("remote", o);
        reply(out, 200, "text/plain; charset=utf-8", "OK");
      } else {
        reply(out, 200, "text/html; charset=utf-8", page());
      }
    } catch (Exception e) {
    } finally {
      try { c.close(); } catch (Exception e) { }
    }
  }

  private String page() throws Exception {
    InputStream is = getContext().getAssets().open("remote.html");
    ByteArrayOutputStream bo = new ByteArrayOutputStream();
    byte[] buf = new byte[2048];
    int n;
    while ((n = is.read(buf)) > 0) bo.write(buf, 0, n);
    is.close();
    String s = prefill.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;");
    return bo.toString("UTF-8").replace("%%S%%", s);
  }

  private static void reply(OutputStream out, int code, String type, String body) throws Exception {
    byte[] b = body.getBytes(StandardCharsets.UTF_8);
    String h = "HTTP/1.1 " + code + " X\r\nContent-Type: " + type + "\r\nContent-Length: " + b.length
        + "\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n";
    out.write(h.getBytes(StandardCharsets.UTF_8));
    out.write(b);
    out.flush();
  }

  private static String readLine(InputStream in) throws Exception {
    StringBuilder sb = new StringBuilder();
    int c;
    while ((c = in.read()) >= 0) {
      if (c == '\n') break;
      if (c != '\r') sb.append((char) c);
      if (sb.length() > 4096) break;
    }
    return (c < 0 && sb.length() == 0) ? null : sb.toString();
  }

  private static Map<String, String> form(String s) {
    Map<String, String> m = new HashMap<>();
    for (String kv : s.split("&")) {
      int i = kv.indexOf('=');
      if (i < 0) continue;
      try {
        m.put(URLDecoder.decode(kv.substring(0, i), "UTF-8"), URLDecoder.decode(kv.substring(i + 1), "UTF-8"));
      } catch (Exception e) { }
    }
    return m;
  }

  private static String localIp() {
    try {
      String fallback = null;
      for (NetworkInterface ni : Collections.list(NetworkInterface.getNetworkInterfaces())) {
        if (!ni.isUp() || ni.isLoopback()) continue;
        for (InetAddress a : Collections.list(ni.getInetAddresses())) {
          if (a instanceof Inet4Address && a.isSiteLocalAddress()) {
            String nm = ni.getName();
            if (nm.startsWith("wlan") || nm.startsWith("eth") || nm.startsWith("en") || nm.startsWith("rmnet")) return a.getHostAddress();
            if (fallback == null) fallback = a.getHostAddress();
          }
        }
      }
      return fallback;
    } catch (Exception e) {
      return null;
    }
  }
}
RSJAVA

cat > android/app/src/main/assets/remote.html <<'RSHTML'
<!doctype html><html lang="es"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>ULTRA4K</title>
<style>
*{box-sizing:border-box}body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;background:linear-gradient(160deg,#0a1208,#1d3a0f);font-family:system-ui,sans-serif;color:#fff;padding:16px}
form{width:100%;max-width:420px;background:#0d130b;border:1px solid #2f4120;border-radius:18px;padding:26px 22px}
h1{margin:0 0 4px;text-align:center;font-size:28px}h1 b{color:#8cc63f}p{margin:0 0 18px;text-align:center;color:#a8bd94;font-size:15px}
input[type=text],input[type=url],input[type=password]{width:100%;height:52px;margin-bottom:14px;border:1px solid #2f4120;border-radius:10px;padding:0 14px;font-size:17px;color:#fff;background:#090a0d}
label{display:block;margin:0 0 16px;font-size:15px;color:#ddd}
button{width:100%;height:52px;border:0;border-radius:10px;background:linear-gradient(110deg,#5e9e2a,#8cc63f);color:#fff;font-size:17px;font-weight:700}
#m{margin-top:14px;text-align:center;font-size:15px;min-height:20px}
</style></head><body>
<form id="f" autocomplete="off"><h1>ULTRA<b>4K</b></h1><p>Escribe tus datos y se enviarán a la TV</p>
<input name="s" type="url" placeholder="URL del servidor (http://...)" value="%%S%%" autocapitalize="off" autocorrect="off" required>
<input name="u" type="text" placeholder="Usuario" autocapitalize="off" autocorrect="off" required>
<input name="p" id="p" type="password" placeholder="Contraseña" autocapitalize="off" required>
<label><input type="checkbox" id="sh"> Mostrar contraseña</label>
<button id="b">ENVIAR A LA TV</button><div id="m"></div></form>
<script>
var f=document.getElementById('f'),m=document.getElementById('m'),b=document.getElementById('b');
document.getElementById('sh').onchange=function(){document.getElementById('p').type=this.checked?'text':'password'};
f.onsubmit=function(e){e.preventDefault();b.disabled=true;m.textContent='Enviando…';
fetch('send'+location.search,{method:'POST',headers:{'Content-Type':'application/x-www-form-urlencoded'},body:new URLSearchParams(new FormData(f)).toString()})
.then(function(r){if(!r.ok)throw 0;m.textContent='✔ Enviado. Mira la TV.';m.style.color='#8cc63f'})
.catch(function(){m.textContent='No se pudo enviar. Escanea el QR otra vez.';m.style.color='#ff8a8a';b.disabled=false})};
</script></body></html>
RSHTML

if [ -f logo.png ]; then
  python3 -c "import PIL" 2>/dev/null || python3 -m pip install --quiet pillow 2>/dev/null || python3 -m pip install --quiet --break-system-packages pillow 2>/dev/null || true
  python3 - <<'ICONS' || echo "Iconos por defecto"
from PIL import Image, ImageDraw
import glob
src = Image.open('logo.png').convert('RGB')
w, h = src.size
g = src.convert('L')
px = g.load()
def bright(y): return max(px[x, y] for x in range(w)) > 60
runs, st = [], None
for y in range(h):
    b = bright(y)
    if b and st is None: st = y
    if not b and st is not None: runs.append([st, y]); st = None
if st is not None: runs.append([st, h])
merged = []
for r in runs:
    if merged and r[0] - merged[-1][1] < h * 0.03: merged[-1][1] = r[1]
    else: merged.append(r)
y0, y1 = (merged[0] if len(merged)>=2 else (0, h))
band = src.crop((0, y0, w, y1))
bb = band.convert('L').point(lambda p: 255 if p > 60 else 0).getbbox()
emb = band.crop(bb) if bb else band
def icon(size, frac, circle=False):
    im = Image.new('RGB', (size, size), (0, 0, 0))
    e = emb.copy()
    k = size * frac / max(e.size)
    e = e.resize((max(1, int(e.width * k)), max(1, int(e.height * k))), Image.LANCZOS)
    im.paste(e, ((size - e.width) // 2, (size - e.height) // 2))
    if circle:
        m = Image.new('L', (size, size), 0)
        ImageDraw.Draw(m).ellipse((0, 0, size - 1, size - 1), fill=255)
        out = Image.new('RGBA', (size, size), (0, 0, 0, 0))
        out.paste(im, (0, 0), m)
        return out
    return im
legacy = {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}
fore = {'mdpi': 108, 'hdpi': 162, 'xhdpi': 216, 'xxhdpi': 324, 'xxxhdpi': 432}
res = 'android/app/src/main/res/'
for d in legacy:
    base = res + 'mipmap-' + d + '/'
    if glob.glob(base):
        icon(legacy[d], 0.78).save(base + 'ic_launcher.png')
        icon(legacy[d], 0.70, True).save(base + 'ic_launcher_round.png')
        icon(fore[d], 0.50).save(base + 'ic_launcher_foreground.png')
print('iconos ok')
ICONS
fi

sed -i 's#<application#<application android:usesCleartextTraffic="true" android:largeHeap="true"#' $MAN
sed -i 's#</application>#    <activity android:name=".PlayerActivity" android:exported="false" android:screenOrientation="sensorLandscape" android:configChanges="orientation|screenSize|keyboardHidden|screenLayout|smallestScreenSize" android:theme="@android:style/Theme.Black.NoTitleBar.Fullscreen" />\n    </application>#' $MAN
sed -i 's#</application>#    <activity android:name=".VlcPlayerActivity" android:exported="false" android:screenOrientation="sensorLandscape" android:configChanges="orientation|screenSize|keyboardHidden|screenLayout|smallestScreenSize" android:theme="@android:style/Theme.Black.NoTitleBar.Fullscreen" />\n    </application>#' $MAN
sed -i 's#</application>#    <activity android:name=".AltPlayerActivity" android:exported="false" android:screenOrientation="sensorLandscape" android:configChanges="orientation|screenSize|keyboardHidden|screenLayout|smallestScreenSize" android:theme="@android:style/Theme.Black.NoTitleBar.Fullscreen" />\n    </application>#' $MAN
cat > "$RUNNER_TEMP/deps.txt" <<'DEPS'
    implementation "androidx.media3:media3-exoplayer:1.9.0"
    implementation "androidx.media3:media3-exoplayer-hls:1.9.0"
    implementation "androidx.media3:media3-exoplayer-dash:1.9.0"
    implementation "androidx.media3:media3-exoplayer-smoothstreaming:1.9.0"
    implementation "androidx.media3:media3-exoplayer-rtsp:1.9.0"
    implementation "androidx.media3:media3-ui:1.9.0"
    implementation "org.jellyfin.media3:media3-ffmpeg-decoder:1.9.0+1"
    implementation "org.videolan.android:libvlc-all:3.7.6"
DEPS
sed -i "/^dependencies {/r $RUNNER_TEMP/deps.txt" android/app/build.gradle
sed -i '/defaultConfig {/a\        ndk { abiFilters "armeabi-v7a", "arm64-v8a" }' android/app/build.gradle

# versionCode debe subir en cada compilación para que Android acepte la actualización
sed -i "s/versionCode [0-9]\+/versionCode ${VC}/; s/versionName \"[^\"]*\"/versionName \"3.0.${VC}\"/" android/app/build.gradle

# ---- MPV (libmpv): tercer reproductor de respaldo (ExoPlayer -> VLC -> MPV) ----
# Necesita minSdk 26 (Android 8.0+) y herramientas Android más nuevas. Se guarda copia de los archivos de
# Gradle ANTES de tocarlos: si la compilación con MPV falla, se restauran y se compila sin MPV (ExoPlayer + VLC).
rm -rf .mpvbak && mkdir .mpvbak
cp android/build.gradle .mpvbak/root.build.gradle
cp android/app/build.gradle .mpvbak/app.build.gradle
cp android/gradle/wrapper/gradle-wrapper.properties .mpvbak/wrapper.properties
[ -f android/variables.gradle ] && cp android/variables.gradle .mpvbak/variables.gradle || true
[ -f android/gradle.properties ] && cp android/gradle.properties .mpvbak/gradle.properties || true
MPV_ON=1
sed -i '/^dependencies {/a\    implementation "dev.jdtech.mpv:libmpv:1.0.0"\n    implementation "androidx.media3:media3-datasource-okhttp:1.9.0"\n    implementation "com.squareup.okhttp3:okhttp:4.12.0"\n    implementation "com.squareup.okhttp3:okhttp-dnsoverhttps:4.12.0"' android/app/build.gradle
python3 - android/app/build.gradle <<'DESUGAR'
import sys,re
p=sys.argv[1]
s=open(p,encoding='utf-8').read()
if 'coreLibraryDesugaringEnabled' not in s:
    if re.search(r'compileOptions\s*\{',s):
        s=re.sub(r'(compileOptions\s*\{)',r'\1\n        coreLibraryDesugaringEnabled true',s,1)
    else:
        s=re.sub(r'(\nandroid\s*\{)',r'\1\n    compileOptions {\n        coreLibraryDesugaringEnabled true\n    }',s,1)
if 'desugar_jdk_libs' not in s:
    s=re.sub(r'(\ndependencies\s*\{)',r'\1\n    coreLibraryDesugaring "com.android.tools:desugar_jdk_libs:2.0.4"',s,1)
if 'media3-align' not in s:
    s+="""

// media3-align: todas las librerías media3 deben usar EXACTAMENTE la misma versión
configurations.all {
    resolutionStrategy.eachDependency { details ->
        if (details.requested.group == 'androidx.media3') {
            details.useVersion '1.9.0'
        }
    }
}
"""
open(p,'w',encoding='utf-8').write(s)
print('desugaring + media3-align OK')
DESUGAR
cat >> android/app/build.gradle <<'MPVGRADLE'

// ultra-mpv: VLC y MPV traen librerías nativas repetidas
android {
    packaging {
        jniLibs {
            pickFirsts.add('**/libc++_shared.so')
            useLegacyPackaging = true
        }
    }
}
MPVGRADLE
sed -i -E "s#(com\.android\.tools\.build:gradle:)[0-9][0-9.]*#\18.10.1#" android/build.gradle
sed -i -E "s#gradle-[0-9][0-9.]*-(all|bin)\.zip#gradle-8.11.1-all.zip#" android/gradle/wrapper/gradle-wrapper.properties
python3 - <<'MPVSDK'
import re,os
p='android/variables.gradle'
if os.path.exists(p):
    s=open(p,encoding='utf-8').read()
    def bump(name,val,s):
        m=re.search(r'(%s\s*=\s*)(\d+)'%name,s)
        if m and int(m.group(2))<val:
            s=s[:m.start(2)]+str(val)+s[m.end(2):]
        return s
    s=bump('minSdkVersion',26,s)
    s=bump('compileSdkVersion',36,s)
    open(p,'w',encoding='utf-8').write(s)
    print(s)
g='android/gradle.properties'
t=open(g,encoding='utf-8').read() if os.path.exists(g) else ''
if 'suppressUnsupportedCompileSdk' not in t:
    open(g,'a',encoding='utf-8').write('\nandroid.suppressUnsupportedCompileSdk=36\n')
MPVSDK

python3 patch_tv.py .

npx cap sync android

# Sincronizar iOS solamente si el proyecto pudo crearse.
if [ "$IOS_READY" -eq 1 ] && [ -d ios ]; then
  npx cap sync ios
  echo "iOS sincronizado correctamente. La compilación/firma final requiere macOS + Xcode."
fi

cd android
chmod +x gradlew
TASK=assembleDebug
if [ -n "${KEYSTORE_FILE:-}" ] && [ -f "${KEYSTORE_FILE:-}" ]; then TASK=assembleRelease; fi
build_apk() {
  if ! ./gradlew $TASK --no-daemon 2>&1 | tee gradle.log; then
    # Resumen del error: aparece arriba, en la página de la ejecución (Annotations)
    MSG="$( { grep -E '\.java:[0-9]+: error|^e: ' gradle.log | head -15; sed -n '/What went wrong/,/\* Try:/p' gradle.log | head -30; } || true )"
    MSG="${MSG//'%'/%25}"; MSG="${MSG//$'\r'/}"; MSG="${MSG//$'\n'/%0A}"
    echo "::error title=Error de Gradle::${MSG:-No se encontró el detalle; revisa el log}"
    echo "ERROR: la compilación falló. No se genera APK sin FFmpeg/VLC/MPV."
    exit 1
  fi
}
build_apk
cd ..

# Salida final: dist/ULTRA4K.apk
mkdir -p dist
if [ "$TASK" = "assembleRelease" ]; then
  SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
  BT="$(ls -d "$SDK"/build-tools/* | sort -V | tail -1)"
  "$BT/zipalign" -f -p 4 android/app/build/outputs/apk/release/app-release-unsigned.apk dist/aligned.apk
  "$BT/apksigner" sign --ks "$KEYSTORE_FILE" --ks-pass env:KEYSTORE_PASSWORD --key-pass env:KEY_PASSWORD \
      --ks-key-alias "$KEY_ALIAS" --out dist/ULTRA4K.apk dist/aligned.apk
  rm -f dist/aligned.apk
  echo "APK firmado: dist/ULTRA4K.apk"
else
  cp android/app/build/outputs/apk/debug/app-debug.apk dist/ULTRA4K.apk
  echo "AVISO: sin llave de firma (KEYSTORE_FILE). Se generó APK debug; la firma cambia en cada equipo, por lo que"
  echo "       las actualizaciones automáticas solo funcionan entre APK firmados con la MISMA llave."
fi

# Verificación: el APK DEBE llevar FFmpeg (audio AC3/EAC3/MP2/DTS...), VLC y MPV
unzip -l dist/ULTRA4K.apk > /tmp/apk_lista.txt
MISSING=0
grep -q -E "libvlc\.so" /tmp/apk_lista.txt || { echo "ERROR: VLC (libvlc.so) NO está en la APK"; MISSING=1; }
grep -q -E "libmpv\.so" /tmp/apk_lista.txt || { echo "ERROR: MPV (libmpv.so) NO está en la APK"; MISSING=1; }
grep -q -E "libffmpegJNI\.so|libffmpeg" /tmp/apk_lista.txt || { echo "ERROR: decodificador FFmpeg de ExoPlayer NO está en la APK"; MISSING=1; }
[ "$MISSING" = 0 ] || exit 1
echo "VERIFICADO: ExoPlayer + FFmpeg + VLC + MPV incluidos en la APK ($(du -h dist/ULTRA4K.apk | cut -f1))"
