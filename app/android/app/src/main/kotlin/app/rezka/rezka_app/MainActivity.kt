package app.rezka.rezka_app

import android.content.Intent
import android.net.Uri
import android.view.View
import android.view.ViewGroup
import android.webkit.CookieManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterSurfaceView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        /** Used by PlayerActivity to talk to Dart while it is in front. */
        var channel: MethodChannel? = null
    }

    private fun prefs() = getSharedPreferences("rezka_settings", MODE_PRIVATE)

    private var playerOpened = false

    override fun onResume() {
        super.onResume()
        if (playerOpened) {
            playerOpened = false
            // macapk moves its renderer to the player's video surface and does
            // not move it back when this activity returns (blank, frozen UI).
            // Re-attaching Flutter's SurfaceView makes it pick it up again.
            window.decorView.post { reattachFlutterSurface() }
        }
    }

    private fun reattachFlutterSurface() {
        val sv = findView(window.decorView) { it is FlutterSurfaceView } ?: return
        val parent = sv.parent as? ViewGroup ?: return
        val index = parent.indexOfChild(sv)
        val lp = sv.layoutParams
        parent.removeViewAt(index)
        parent.addView(sv, index, lp)
    }

    private fun findView(v: View, match: (View) -> Boolean): View? {
        if (match(v)) return v
        if (v is ViewGroup) {
            for (i in 0 until v.childCount) {
                findView(v.getChildAt(i), match)?.let { return it }
            }
        }
        return null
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
                    // Native full-screen player (see PlayerActivity).
                    "openPlayer" -> {
                        @Suppress("UNCHECKED_CAST")
                        val args = call.arguments as? Map<String, Any?>
                        if (args == null) {
                            result.error("BAD_ARGS", "payload missing", null)
                        } else {
                            playerOpened = true
                            startActivity(Intent(this, PlayerActivity::class.java)
                                .putExtra("payload", HashMap(args)))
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
