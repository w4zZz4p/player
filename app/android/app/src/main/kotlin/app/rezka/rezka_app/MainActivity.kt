package app.rezka.rezka_app

import android.content.Intent
import android.os.Build
import android.view.KeyEvent
import android.window.OnBackInvokedCallback
import android.window.OnBackInvokedDispatcher
import android.net.Uri
import android.webkit.CookieManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        /** Used by PlayerOverlay to talk to Dart. */
        var channel: MethodChannel? = null
    }

    private fun prefs() = getSharedPreferences("rezka_settings", MODE_PRIVATE)

    // ------------------------------------------------------ native player

    private var player: PlayerOverlay? = null
    private var backCallback: Any? = null // OnBackInvokedCallback on API 33+

    private fun openPlayer(payload: Map<*, *>) {
        player?.close()
        val overlay = PlayerOverlay(this, payload) {
            player = null
            unregisterBack()
        }
        player = overlay
        overlay.show()
        registerBack()
    }

    /** On API 33+ Flutter takes back via OnBackInvokedCallback; get in front of it. */
    private fun registerBack() {
        if (Build.VERSION.SDK_INT >= 33 && backCallback == null) {
            val cb = OnBackInvokedCallback { player?.close() }
            onBackInvokedDispatcher.registerOnBackInvokedCallback(
                OnBackInvokedDispatcher.PRIORITY_OVERLAY, cb)
            backCallback = cb
        }
    }

    private fun unregisterBack() {
        if (Build.VERSION.SDK_INT >= 33) {
            (backCallback as? OnBackInvokedCallback)?.let {
                onBackInvokedDispatcher.unregisterOnBackInvokedCallback(it)
            }
        }
        backCallback = null
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        if (player?.close() == true) return
        @Suppress("DEPRECATION")
        super.onBackPressed()
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (player?.onKey(event) == true) return true
        return super.dispatchKeyEvent(event)
    }

    override fun onStop() {
        player?.onStop()
        super.onStop()
    }

    override fun onDestroy() {
        player?.close()
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rezka/native")
        channel = ch
        ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    // All cookies (incl. HttpOnly) the WebView holds for a url.
                    "getCookies" -> {
                        val url = call.argument<String>("url") ?: ""
                        result.success(CookieManager.getInstance().getCookie(url) ?: "")
                    }
                    "clearCookies" -> {
                        CookieManager.getInstance().removeAllCookies(null)
                        CookieManager.getInstance().flush()
                        result.success(null)
                    }
                    "keepScreenOn" -> {
                        val flag = android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                        if (call.argument<Boolean>("on") == true) window.addFlags(flag)
                        else window.clearFlags(flag)
                        result.success(null)
                    }
                    // Settings storage (replaces the shared_preferences plugin).
                    "prefsGetAll" -> {
                        val all = prefs().all
                            .filterValues { it is String }
                            .mapValues { it.value as String }
                        result.success(all)
                    }
                    "prefsSet" -> {
                        prefs().edit()
                            .putString(call.argument<String>("key"), call.argument<String>("value"))
                            .apply()
                        result.success(null)
                    }
                    "prefsRemove" -> {
                        prefs().edit().remove(call.argument<String>("key")).apply()
                        result.success(null)
                    }
                    // Native full-screen player layer (see PlayerOverlay).
                    "openPlayer" -> {
                        val args = call.arguments as? Map<*, *>
                        if (args == null) {
                            result.error("BAD_ARGS", "payload missing", null)
                        } else {
                            openPlayer(args)
                            result.success(null)
                        }
                    }
                    // Hand a video url to an external player app.
                    "openVideo" -> {
                        val url = call.argument<String>("url") ?: ""
                        val title = call.argument<String>("title")
                        try {
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(Uri.parse(url), "video/*")
                                if (title != null) putExtra("title", title)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(Intent.createChooser(intent, "Open with"))
                            result.success(null)
                        } catch (e: Exception) {
                            result.error("NO_PLAYER", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
