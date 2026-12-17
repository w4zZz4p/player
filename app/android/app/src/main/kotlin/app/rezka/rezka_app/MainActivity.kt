package app.rezka.rezka_app

import android.app.AlertDialog
import android.app.UiModeManager
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.text.InputType
import android.view.KeyEvent
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.widget.EditText
import android.widget.FrameLayout
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import android.view.ViewGroup
import android.webkit.CookieManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterSurfaceView
import io.flutter.embedding.android.RenderMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.renderer.FlutterUiDisplayListener
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        /** Used by PlayerActivity to talk to Dart while it is in front. */
        var channel: MethodChannel? = null
    }

    private fun prefs() = getSharedPreferences("rezka_settings", MODE_PRIVATE)

    private var playerOpened = false

    private val inlineEdit = InlineEdit(
        this,
        { channel },
        { findViewById<View>(FlutterActivity.FLUTTER_VIEW_ID) },
    )

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Dbg.log("Main onCreate build=${Dbg.BUILD}")
        window.decorView.postDelayed({ watchFlutterSurface() }, 1500)
    }

    override fun getRenderMode(): RenderMode {
        val texture = prefs().getString("renderMode", null) == "texture"
        Dbg.log("renderMode=${if (texture) "texture" else "surface"}")
        return if (texture) RenderMode.texture else RenderMode.surface
    }

    override fun onStart() { super.onStart(); Dbg.log("Main onStart") }
    override fun onRestart() { super.onRestart(); Dbg.log("Main onRestart") }
    override fun onPause() { Dbg.log("Main onPause"); super.onPause() }
    override fun onStop() { Dbg.log("Main onStop"); super.onStop() }
    override fun onDestroy() { Dbg.log("Main onDestroy"); super.onDestroy() }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        Dbg.log("Main focus=$hasFocus ${surfaceState()}")
    }

    override fun onResume() {
        super.onResume()
        Dbg.log("Main onResume playerOpened=$playerOpened ${surfaceState()}")
        if (playerOpened) {
            playerOpened = false
            // macapk moves its renderer to the player's video surface and does
            // not move it back when this activity returns (blank, frozen UI).
            // Re-attaching Flutter's SurfaceView should make it pick it up again.
            window.decorView.post { reattachFlutterSurface() }
        }
    }

    private fun isFlutterSurface(v: View) =
        v is FlutterSurfaceView || v.javaClass.name.endsWith("FlutterSurfaceView")

    private fun flutterSurface(): SurfaceView? {
        val roots = listOfNotNull(
            findViewById<View>(FlutterActivity.FLUTTER_VIEW_ID),
            findViewById<View>(android.R.id.content),
            window.decorView,
            window.decorView.rootView,
        )
        for (r in roots) {
            (findView(r, ::isFlutterSurface) as? SurfaceView)?.let { return it }
        }
        return null
    }

    private fun dumpTree(v: View, depth: Int = 0) {
        if (depth > 6) return
        Dbg.log("tree ${"  ".repeat(depth)}${v.javaClass.name} id=${v.id} " +
            "attached=${v.isAttachedToWindow} vis=${v.visibility} ${v.width}x${v.height}")
        if (v is ViewGroup) for (i in 0 until v.childCount) dumpTree(v.getChildAt(i), depth + 1)
    }

    private fun surfaceState(): String {
        val sv = flutterSurface() ?: return "flutterSurface=none"
        val surf = sv.holder.surface
        return "flutterSurface attached=${sv.isAttachedToWindow} vis=${sv.visibility} " +
            "size=${sv.width}x${sv.height} valid=${surf?.isValid}"
    }

    /** Logs Flutter surface callbacks and whether Flutter is drawing frames. */
    private fun watchFlutterSurface() {
        val sv = flutterSurface()
        Dbg.log("watch: ${surfaceState()} flutterViewById=${findViewById<View>(FlutterActivity.FLUTTER_VIEW_ID)?.javaClass?.name}")
        dumpTree(window.decorView)
        sv?.holder?.addCallback(object : SurfaceHolder.Callback {
            override fun surfaceCreated(h: SurfaceHolder) = Dbg.log("flutter surfaceCreated")
            override fun surfaceChanged(h: SurfaceHolder, f: Int, w: Int, hh: Int) =
                Dbg.log("flutter surfaceChanged ${w}x$hh")
            override fun surfaceDestroyed(h: SurfaceHolder) = Dbg.log("flutter surfaceDestroyed")
        })
        flutterEngine?.renderer?.addIsDisplayingFlutterUiListener(object : FlutterUiDisplayListener {
            override fun onFlutterUiDisplayed() = Dbg.log("flutter UI displayed")
            override fun onFlutterUiNoLongerDisplayed() = Dbg.log("flutter UI no longer displayed")
        })
    }

    private fun reattachFlutterSurface() {
        val sv = flutterSurface()
        if (sv == null) {
            Dbg.log("reattach: no FlutterSurfaceView")
            dumpTree(window.decorView)
            return
        }
        val parent = sv.parent as? ViewGroup
        if (parent == null) { Dbg.log("reattach: no parent"); return }
        val index = parent.indexOfChild(sv)
        Dbg.log("reattach: before ${surfaceState()} parent=${parent.javaClass.simpleName} index=$index")
        val lp = sv.layoutParams
        parent.removeViewAt(index)
        parent.addView(sv, index, lp)
        Dbg.log("reattach: re-added ${surfaceState()}")
        window.decorView.postDelayed({
            Dbg.log("reattach: +700ms ${surfaceState()}")
            if (sv.holder.surface?.isValid != true) {
                Dbg.log("reattach: surface still invalid, toggling visibility")
                sv.visibility = View.GONE
                sv.visibility = View.VISIBLE
                window.decorView.postDelayed({ Dbg.log("reattach: after toggle ${surfaceState()}") }, 700)
            }
        }, 700)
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

    private fun isTv(): Boolean {
        val ui = getSystemService(UI_MODE_SERVICE) as? UiModeManager
        return ui?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
            packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
    }

    /**
     * Asks for text in a native dialog with a plain EditText. Flutter's own
     * TextField can't be typed into with the remote on some TVs (TCL …): the
     * on-screen keyboard shows but never gets the D-pad (flutter#154924).
     * Replies with the text, or null when cancelled.
     */
    private fun textInput(
        title: String, text: String, obscure: Boolean, keyboard: String,
        result: MethodChannel.Result,
    ) {
        var replied = false
        fun reply(v: String?) { if (!replied) { replied = true; result.success(v) } }

        val edit = EditText(this).apply {
            setSingleLine(true)
            setText(text)
            setSelection(text.length)
            inputType = InputType.TYPE_CLASS_TEXT or when {
                obscure -> InputType.TYPE_TEXT_VARIATION_PASSWORD
                keyboard == "url" -> InputType.TYPE_TEXT_VARIATION_URI
                else -> 0
            }
            imeOptions = EditorInfo.IME_ACTION_DONE or EditorInfo.IME_FLAG_NO_FULLSCREEN
        }
        val pad = (24 * resources.displayMetrics.density).toInt()
        val box = FrameLayout(this).apply {
            setPadding(pad, pad / 2, pad, 0)
            addView(edit)
        }
        val dialog = AlertDialog.Builder(this, android.R.style.Theme_DeviceDefault_Dialog_Alert)
            .setTitle(title)
            .setView(box)
            .setPositiveButton(android.R.string.ok) { _, _ -> reply(edit.text.toString()) }
            .setNegativeButton(android.R.string.cancel) { _, _ -> reply(null) }
            .setOnDismissListener { reply(null) }
            .create()
        edit.setOnEditorActionListener { _, actionId, ev ->
            val enter = ev != null && ev.keyCode == KeyEvent.KEYCODE_ENTER && ev.action == KeyEvent.ACTION_DOWN
            if (actionId != EditorInfo.IME_NULL || enter) {
                reply(edit.text.toString())
                dialog.dismiss()
                true
            } else false
        }
        dialog.window?.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE)
        dialog.show()
        edit.requestFocus()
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
                            Dbg.log("openPlayer ${surfaceState()}")
                            dumpTree(window.decorView)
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
                    // In-app updates (lib/updater.dart): APK location and installer.
                    "updateApkPath" -> {
                        result.success(File(File(cacheDir, "updates"), "rezka.apk").absolutePath)
                    }
                    "installApk" -> {
                        try {
                            result.success(installApk(File(call.argument<String>("path") ?: "")))
                        } catch (e: Exception) {
                            result.error("INSTALL_FAILED", e.message, null)
                        }
                    }
                    "isTv" -> result.success(isTv())
                    // TV: native EditText over a Flutter text field (InlineEdit.kt).
                    "editStart" -> {
                        @Suppress("UNCHECKED_CAST")
                        inlineEdit.start(call.arguments as? Map<String, Any?> ?: emptyMap())
                        result.success(null)
                    }
                    "editMove" -> { inlineEdit.move(call.argument<Any>("rect")); result.success(null) }
                    "editSetText" -> {
                        inlineEdit.setText(call.argument<String>("text") ?: "")
                        result.success(null)
                    }
                    "editStop" -> { inlineEdit.finish(submitted = false, notify = false); result.success(null) }
                    // TV: native text input dialog (see lib/widgets/tv_text_field.dart).
                    "textInput" -> textInput(
                        call.argument<String>("title") ?: "",
                        call.argument<String>("text") ?: "",
                        call.argument<Boolean>("obscure") == true,
                        call.argument<String>("keyboard") ?: "text",
                        result,
                    )
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Opens the system installer for [apk]. Returns false if Android first needs
     * the user to allow installs from this app; that settings page is opened.
     */
    private fun installApk(apk: File): Boolean {
        require(apk.isFile) { "APK not found: $apk" }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()) {
            try {
                startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName")))
                return false
            } catch (e: Exception) {
                // Some TV builds lack that settings page; try the installer anyway.
            }
        }
        val uri = FileProvider.getUriForFile(this, "$packageName.updates", apk)
        startActivity(Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        })
        return true
    }
}
