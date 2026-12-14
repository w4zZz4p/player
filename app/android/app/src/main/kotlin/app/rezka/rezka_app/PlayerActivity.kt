package app.rezka.rezka_app

import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.content.res.ColorStateList
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.GestureDetector
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.widget.ImageButton
import android.widget.PopupMenu
import android.widget.ProgressBar
import android.widget.SeekBar
import android.widget.TextView
import android.widget.Toast
import android.window.OnBackInvokedDispatcher
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import io.flutter.plugin.common.MethodChannel

/**
 * Native full-screen player (Media3 ExoPlayer). Started from Flutter with a
 * "payload" map (title, qualities + urls, subtitles, start position, …);
 * reports progress back and asks Flutter for the next / previous episode.
 */
@OptIn(UnstableApi::class)
class PlayerActivity : Activity() {

    private data class Source(
        val title: String,
        val qualities: List<String>,
        val urls: List<String>,
        val selected: Int,
        val subTitles: List<String>,
        val subCodes: List<String>,
        val subUrls: List<String>,
        val hasNext: Boolean,
        val hasPrev: Boolean,
        val startMs: Long,
        val userAgent: String,
    )

    private lateinit var player: ExoPlayer
    private lateinit var playerView: PlayerView
    private lateinit var controls: View
    private lateinit var loading: ProgressBar
    private lateinit var errorView: TextView
    private lateinit var title: TextView
    private lateinit var btnPlay: ImageButton
    private lateinit var btnPrev: ImageButton
    private lateinit var btnNext: ImageButton
    private lateinit var seek: SeekBar
    private lateinit var txtPos: TextView
    private lateinit var txtDur: TextView
    private lateinit var txtSpeed: TextView
    private lateinit var txtQuality: TextView
    private lateinit var txtSubs: TextView
    private lateinit var txtTimer: TextView
    private lateinit var btnSubs: View

    private lateinit var src: Source
    private var subCode: String? = null
    private var speed = 1.0f
    private var zoom = false
    private var requesting = false
    private var closed = false
    private var popupOpen = false
    private var seeking = false
    private var swallowGesture = false

    private var sleepAtMs: Long = 0L      // wall-clock time to pause at, 0 = off
    private var sleepAtEnd = false

    private val handler = Handler(Looper.getMainLooper())
    private val hideRunnable = Runnable {
        if (player.isPlaying && !popupOpen && !seeking) setControls(false)
    }
    private var lastProgressSent = 0L
    private val tick = object : Runnable {
        override fun run() {
            updateTime()
            val now = System.currentTimeMillis()
            if (now - lastProgressSent > 10_000) {
                lastProgressSent = now
                sendProgress()
            }
            if (sleepAtMs != 0L) {
                if (now >= sleepAtMs) {
                    player.pause()
                    cancelSleep()
                } else {
                    txtTimer.text = "${(sleepAtMs - now) / 60_000 + 1}m"
                }
            }
            handler.postDelayed(this, 500)
        }
    }

    // ------------------------------------------------------------ lifecycle

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Dbg.log("Player onCreate build=${Dbg.BUILD}")
        setContentView(R.layout.activity_player)
        hideSystemBars()

        playerView = findViewById(R.id.player_view)
        controls = findViewById(R.id.controls)
        loading = findViewById(R.id.loading)
        errorView = findViewById(R.id.error)
        title = findViewById(R.id.title)
        btnPlay = findViewById(R.id.btn_play)
        btnPrev = findViewById(R.id.btn_prev)
        btnNext = findViewById(R.id.btn_next)
        seek = findViewById(R.id.seek)
        txtPos = findViewById(R.id.txt_pos)
        txtDur = findViewById(R.id.txt_dur)
        txtSpeed = findViewById(R.id.txt_speed)
        txtQuality = findViewById(R.id.txt_quality)
        txtSubs = findViewById(R.id.txt_subs)
        txtTimer = findViewById(R.id.txt_timer)
        btnSubs = findViewById(R.id.btn_subs)
        // Only the control buttons take remote focus, never the video surface.
        playerView.isFocusable = false
        playerView.descendantFocusability = android.view.ViewGroup.FOCUS_BLOCK_DESCENDANTS

        @Suppress("DEPRECATION")
        val payload = intent.getSerializableExtra("payload") as? Map<*, *>
        if (payload == null) {
            finish()
            return
        }
        src = parse(payload)

        val dataSource = DefaultHttpDataSource.Factory()
            .setUserAgent(src.userAgent.ifEmpty { null })
            .setAllowCrossProtocolRedirects(true)
        player = ExoPlayer.Builder(this)
            .setMediaSourceFactory(DefaultMediaSourceFactory(dataSource))
            .setSeekBackIncrementMs(10_000)
            .setSeekForwardIncrementMs(10_000)
            .build()
        playerView.player = player
        Dbg.log("Player video surface: ${playerView.videoSurfaceView?.javaClass?.name}")
        player.addListener(playerListener)

        bindControls()
        if (Build.VERSION.SDK_INT >= 33) {
            onBackInvokedDispatcher.registerOnBackInvokedCallback(
                OnBackInvokedDispatcher.PRIORITY_DEFAULT
            ) { close() }
        }

        load(src.startMs)
        handler.post(tick)
        setControls(true)
    }

    override fun onStart() { super.onStart(); Dbg.log("Player onStart") }
    override fun onResume() { super.onResume(); Dbg.log("Player onResume") }
    override fun onPause() { Dbg.log("Player onPause finishing=$isFinishing"); super.onPause() }

    override fun onStop() {
        Dbg.log("Player onStop finishing=$isFinishing")
        super.onStop()
        if (::player.isInitialized && !closed) {
            player.pause()
            sendProgress()
        }
    }

    override fun onDestroy() {
        Dbg.log("Player onDestroy")
        handler.removeCallbacksAndMessages(null)
        if (::player.isInitialized) {
            if (!closed) sendClosed()
            player.release()
        }
        super.onDestroy()
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() = close()

    private fun close() {
        Dbg.log("Player close() closed=$closed")
        if (closed) return
        sendClosed()
        player.pause()
        finish()
    }

    private fun hideSystemBars() {
        if (Build.VERSION.SDK_INT >= 30) {
            window.insetsController?.let {
                it.hide(WindowInsets.Type.systemBars())
                it.systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            }
        } else {
            @Suppress("DEPRECATION")
            window.decorView.systemUiVisibility = (View.SYSTEM_UI_FLAG_FULLSCREEN
                or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                or View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY)
        }
    }

    // ---------------------------------------------------------------- source

    private fun parse(m: Map<*, *>): Source {
        fun list(key: String) = (m[key] as? List<*>)?.map { it.toString() } ?: emptyList()
        return Source(
            title = m["title"] as? String ?: "",
            qualities = list("qualities"),
            urls = list("urls"),
            selected = (m["selected"] as? Number)?.toInt() ?: 0,
            subTitles = list("subTitles"),
            subCodes = list("subCodes"),
            subUrls = list("subUrls"),
            hasNext = m["hasNext"] == true,
            hasPrev = m["hasPrev"] == true,
            startMs = (m["startMs"] as? Number)?.toLong() ?: 0L,
            userAgent = m["ua"] as? String ?: "",
        )
    }

    private fun load(startMs: Long) {
        errorView.visibility = View.GONE
        if (src.urls.isEmpty()) {
            showError("No video links")
            return
        }
        val idx = src.selected.coerceIn(0, src.urls.size - 1)
        if (subCode != null && subCode !in src.subCodes) subCode = null
        val subs = src.subUrls.indices.map { i ->
            MediaItem.SubtitleConfiguration.Builder(Uri.parse(src.subUrls[i]))
                .setMimeType(MimeTypes.TEXT_VTT)
                .setLanguage(src.subCodes.getOrNull(i))
                .setLabel(src.subTitles.getOrNull(i))
                .build()
        }
        val item = MediaItem.Builder()
            .setUri(src.urls[idx])
            .setSubtitleConfigurations(subs)
            .build()
        player.setMediaItem(item, startMs.coerceAtLeast(0))
        applySubtitles()
        player.setPlaybackSpeed(speed)
        player.prepare()
        player.playWhenReady = true
        updateLabels()
    }

    private fun applySubtitles() {
        player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
            .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, subCode == null)
            .setPreferredTextLanguage(subCode)
            .build()
    }

    // -------------------------------------------------------------- controls

    private fun bindControls() {
        findViewById<View>(R.id.btn_back).setOnClickListener { close() }
        btnPlay.setOnClickListener { togglePlay() }
        findViewById<View>(R.id.btn_rew).setOnClickListener { seekBy(-10_000) }
        findViewById<View>(R.id.btn_ffwd).setOnClickListener { seekBy(10_000) }
        btnPrev.setOnClickListener { requestEpisode(-1) }
        btnNext.setOnClickListener { requestEpisode(1) }
        findViewById<View>(R.id.btn_aspect).setOnClickListener {
            zoom = !zoom
            playerView.resizeMode = if (zoom) AspectRatioFrameLayout.RESIZE_MODE_ZOOM
            else AspectRatioFrameLayout.RESIZE_MODE_FIT
        }

        findViewById<View>(R.id.btn_speed).setOnClickListener { v ->
            val speeds = listOf(0.5f, 0.75f, 1.0f, 1.25f, 1.5f, 2.0f)
            menu(v, speeds.map { "${it}x" }, speeds.indexOf(speed)) { i ->
                speed = speeds[i]
                player.setPlaybackSpeed(speed)
                updateLabels()
            }
        }

        findViewById<View>(R.id.btn_quality).setOnClickListener { v ->
            val order = src.qualities.indices.sortedByDescending { rank(src.qualities[it]) }
            menu(v, order.map { src.qualities[it] }, order.indexOf(src.selected)) { i ->
                val q = order[i]
                if (q != src.selected) {
                    val pos = player.currentPosition
                    src = src.copy(selected = q)
                    load(pos)
                    bridge("playerQuality", src.qualities[q])
                }
            }
        }

        btnSubs.setOnClickListener { v ->
            val labels = listOf("Off") + src.subTitles
            val current = if (subCode == null) 0 else src.subCodes.indexOf(subCode) + 1
            menu(v, labels, current) { i ->
                subCode = if (i == 0) null else src.subCodes[i - 1]
                applySubtitles()
                updateLabels()
            }
        }

        findViewById<View>(R.id.btn_timer).setOnClickListener { v ->
            val opts = listOf(0, 15, 30, 45, 60, -1)
            val labels = listOf("Off", "15 minutes", "30 minutes", "45 minutes", "1 hour", "End of video")
            val current = when {
                sleepAtEnd -> 5
                sleepAtMs == 0L -> 0
                else -> -1
            }
            menu(v, labels, current) { i ->
                cancelSleep()
                when (val m = opts[i]) {
                    0 -> {}
                    -1 -> {
                        sleepAtEnd = true
                        txtTimer.text = "End"
                        txtTimer.visibility = View.VISIBLE
                    }
                    else -> {
                        sleepAtMs = System.currentTimeMillis() + m * 60_000L
                        txtTimer.text = "${m}m"
                        txtTimer.visibility = View.VISIBLE
                    }
                }
            }
        }

        findViewById<View>(R.id.btn_external).setOnClickListener { v ->
            menu(v, listOf("Open in external player", "Copy video link"), -1) { i ->
                val url = src.urls.getOrNull(src.selected) ?: return@menu
                if (i == 0) {
                    player.pause()
                    try {
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(Uri.parse(url), "video/*")
                            putExtra("title", src.title)
                        }
                        startActivity(Intent.createChooser(intent, "Open with"))
                    } catch (e: Exception) {
                        toast("No video player app found")
                    }
                } else {
                    val cm = getSystemService(CLIPBOARD_SERVICE) as ClipboardManager
                    cm.setPrimaryClip(ClipData.newPlainText("video", url))
                    toast("Video link copied")
                }
            }
        }

        // Seek bar focused with the remote: white, thicker thumb.
        seek.setOnFocusChangeListener { _, focused ->
            seek.thumbTintList = ColorStateList.valueOf(if (focused) Color.WHITE else 0xFFE50914.toInt())
            seek.scaleY = if (focused) 1.5f else 1f
        }

        seek.setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
            override fun onProgressChanged(sb: SeekBar, p: Int, fromUser: Boolean) {
                if (fromUser) txtPos.text = fmt(player.duration.coerceAtLeast(0) * p / 1000)
            }
            override fun onStartTrackingTouch(sb: SeekBar) {
                seeking = true
                handler.removeCallbacks(hideRunnable)
            }
            override fun onStopTrackingTouch(sb: SeekBar) {
                seeking = false
                val d = player.duration
                if (d > 0) player.seekTo(d * sb.progress / 1000)
                scheduleHide()
            }
        })
    }

    private fun menu(anchor: View, items: List<String>, checked: Int, onPick: (Int) -> Unit) {
        val pm = PopupMenu(this, anchor)
        items.forEachIndexed { i, t -> pm.menu.add(0, i, i, t) }
        if (checked >= 0) {
            pm.menu.setGroupCheckable(0, true, true)
            pm.menu.getItem(checked).isChecked = true
        }
        pm.setOnMenuItemClickListener { onPick(it.itemId); true }
        pm.setOnDismissListener {
            popupOpen = false
            scheduleHide()
        }
        popupOpen = true
        handler.removeCallbacks(hideRunnable)
        pm.show()
    }

    private fun togglePlay() {
        if (player.playbackState == Player.STATE_ENDED) player.seekTo(0)
        player.playWhenReady = !player.playWhenReady
        scheduleHide()
    }

    private fun seekBy(ms: Long) {
        val d = player.duration
        var to = player.currentPosition + ms
        if (to < 0) to = 0
        if (d > 0 && to > d) to = d
        player.seekTo(to)
        updateTime()
        scheduleHide()
    }

    private fun cancelSleep() {
        sleepAtMs = 0L
        sleepAtEnd = false
        txtTimer.visibility = View.GONE
    }

    private fun setControls(visible: Boolean) {
        if (visible) {
            controls.visibility = View.VISIBLE
            controls.animate().alpha(1f).setDuration(150).start()
            updateTime()
            // Remote: give the controls focus (no-op in touch mode).
            if (!controls.hasFocus()) btnPlay.requestFocus()
            scheduleHide()
        } else {
            controls.animate().alpha(0f).setDuration(200)
                .withEndAction { controls.visibility = View.GONE }.start()
        }
    }

    private fun scheduleHide() {
        handler.removeCallbacks(hideRunnable)
        handler.postDelayed(hideRunnable, 4000)
    }

    private val controlsShown get() = controls.visibility == View.VISIBLE && controls.alpha > 0.5f

    private val gestures by lazy {
        GestureDetector(this, object : GestureDetector.SimpleOnGestureListener() {
            override fun onDoubleTap(e: MotionEvent): Boolean {
                val w = window.decorView.width
                val h = window.decorView.height
                if (e.y < h * 0.2f || e.y > h * 0.8f) return false
                when {
                    e.x < w / 3f -> seekBy(-10_000)
                    e.x > w * 2 / 3f -> seekBy(10_000)
                    else -> return false
                }
                return true
            }
        })
    }

    override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
        if (ev.actionMasked == MotionEvent.ACTION_DOWN) {
            if (!controlsShown) {
                // First touch only reveals the controls.
                swallowGesture = true
                setControls(true)
                return true
            }
            swallowGesture = false
        }
        if (swallowGesture) {
            if (ev.actionMasked == MotionEvent.ACTION_UP ||
                ev.actionMasked == MotionEvent.ACTION_CANCEL) swallowGesture = false
            return true
        }
        scheduleHide()
        gestures.onTouchEvent(ev)
        return super.dispatchTouchEvent(ev)
    }

    override fun dispatchGenericMotionEvent(ev: MotionEvent): Boolean {
        if (ev.actionMasked == MotionEvent.ACTION_HOVER_MOVE ||
            ev.actionMasked == MotionEvent.ACTION_SCROLL) {
            if (!controlsShown) setControls(true) else scheduleHide()
        }
        return super.dispatchGenericMotionEvent(ev)
    }

    private fun isDpad(code: Int) = when (code) {
        KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_DPAD_DOWN,
        KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_DPAD_RIGHT,
        KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER,
        KeyEvent.KEYCODE_NUMPAD_ENTER -> true
        else -> false
    }

    /**
     * TV remote: while the controls are hidden, left/right seek and any other
     * D-pad key just reveals them (focus lands on play/pause). While they are
     * shown, the D-pad moves focus between all buttons; left/right on the
     * focused seek bar seek by 10 s.
     */
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val code = event.keyCode
        if (event.action == KeyEvent.ACTION_DOWN) {
            when (code) {
                KeyEvent.KEYCODE_ESCAPE, KeyEvent.KEYCODE_BACK -> {
                    close(); return true
                }
                KeyEvent.KEYCODE_SPACE, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE,
                KeyEvent.KEYCODE_HEADSETHOOK -> {
                    togglePlay(); setControls(true); return true
                }
                KeyEvent.KEYCODE_MEDIA_PLAY -> {
                    if (!player.playWhenReady) togglePlay(); setControls(true); return true
                }
                KeyEvent.KEYCODE_MEDIA_PAUSE -> {
                    if (player.playWhenReady) togglePlay(); setControls(true); return true
                }
                KeyEvent.KEYCODE_MEDIA_REWIND -> {
                    seekBy(-10_000); setControls(true); return true
                }
                KeyEvent.KEYCODE_MEDIA_FAST_FORWARD -> {
                    seekBy(10_000); setControls(true); return true
                }
                KeyEvent.KEYCODE_MEDIA_NEXT -> {
                    requestEpisode(1); return true
                }
                KeyEvent.KEYCODE_MEDIA_PREVIOUS -> {
                    requestEpisode(-1); return true
                }
            }
            if (isDpad(code)) {
                if (!controlsShown) {
                    when (code) {
                        KeyEvent.KEYCODE_DPAD_LEFT -> seekBy(-10_000)
                        KeyEvent.KEYCODE_DPAD_RIGHT -> seekBy(10_000)
                    }
                    setControls(true)
                    return true
                }
                scheduleHide()
                if (currentFocus === seek) {
                    when (code) {
                        KeyEvent.KEYCODE_DPAD_LEFT -> { seekBy(-10_000); return true }
                        KeyEvent.KEYCODE_DPAD_RIGHT -> { seekBy(10_000); return true }
                    }
                }
            }
        } else if (event.action == KeyEvent.ACTION_UP &&
            (event.keyCode == KeyEvent.KEYCODE_ESCAPE || event.keyCode == KeyEvent.KEYCODE_BACK)) {
            return true
        }
        return super.dispatchKeyEvent(event)
    }

    // ---------------------------------------------------------------- player

    private val playerListener = object : Player.Listener {
        override fun onPlaybackStateChanged(state: Int) {
            loading.visibility =
                if (state == Player.STATE_BUFFERING || state == Player.STATE_IDLE) View.VISIBLE
                else View.GONE
            if (state == Player.STATE_ENDED) onEnded()
            updatePlayButton()
            updateTime()
        }

        override fun onIsPlayingChanged(isPlaying: Boolean) {
            updatePlayButton()
            if (isPlaying) scheduleHide() else if (!controlsShown) setControls(true)
        }

        override fun onPlayerError(error: PlaybackException) {
            showError("Playback error: ${error.errorCodeName}\n${error.message ?: ""}")
        }
    }

    private fun onEnded() {
        sendProgress()
        if (sleepAtEnd) {
            cancelSleep()
            setControls(true)
        } else if (src.hasNext) {
            requestEpisode(1)
        } else {
            setControls(true)
        }
    }

    private fun requestEpisode(dir: Int) {
        if (requesting) return
        if ((dir > 0 && !src.hasNext) || (dir < 0 && !src.hasPrev)) return
        requesting = true
        sendProgress()
        player.pause()
        loading.visibility = View.VISIBLE
        bridge("playerRequest", mapOf("dir" to dir)) { r ->
            requesting = false
            val m = r as? Map<*, *>
            if (m == null || m["error"] != null) {
                loading.visibility = View.GONE
                toast((m?.get("error") as? String) ?: "Could not load the episode")
                return@bridge
            }
            src = parse(m)
            load(src.startMs)
            setControls(true)
        }
    }

    private fun showError(msg: String) {
        loading.visibility = View.GONE
        errorView.text = msg
        errorView.visibility = View.VISIBLE
        setControls(true)
    }

    // -------------------------------------------------------------------- ui

    private fun updateLabels() {
        title.text = src.title
        txtSpeed.text = "${speed}x"
        txtQuality.text = src.qualities.getOrNull(src.selected) ?: ""
        btnSubs.visibility = if (src.subCodes.isEmpty()) View.GONE else View.VISIBLE
        txtSubs.text = if (subCode == null) "Off"
        else src.subTitles.getOrNull(src.subCodes.indexOf(subCode)) ?: subCode
        val showEpisodes = src.hasNext || src.hasPrev
        btnPrev.visibility = if (showEpisodes) View.VISIBLE else View.GONE
        btnNext.visibility = if (showEpisodes) View.VISIBLE else View.GONE
        btnPrev.isEnabled = src.hasPrev
        btnNext.isEnabled = src.hasNext
        btnPrev.isFocusable = src.hasPrev
        btnNext.isFocusable = src.hasNext
        btnPrev.alpha = if (src.hasPrev) 1f else 0.35f
        btnNext.alpha = if (src.hasNext) 1f else 0.35f
    }

    private fun updatePlayButton() {
        btnPlay.setImageResource(if (player.playWhenReady &&
            player.playbackState != Player.STATE_ENDED) R.drawable.ic_pause else R.drawable.ic_play)
    }

    private fun updateTime() {
        if (!::player.isInitialized) return
        val d = player.duration.coerceAtLeast(0)
        val p = player.currentPosition.coerceAtLeast(0)
        if (!seeking) {
            txtPos.text = fmt(p)
            seek.progress = if (d > 0) (p * 1000 / d).toInt() else 0
            seek.secondaryProgress = if (d > 0) (player.bufferedPosition * 1000 / d).toInt() else 0
        }
        txtDur.text = fmt(d)
    }

    private fun rank(q: String) = Regex("\\d+").find(q)?.value?.toIntOrNull() ?: 0

    private fun fmt(ms: Long): String {
        val s = ms / 1000
        val h = s / 3600
        val m = (s % 3600) / 60
        val sec = s % 60
        return if (h > 0) "%02d:%02d:%02d".format(h, m, sec) else "%02d:%02d".format(m, sec)
    }

    private fun toast(s: String) = Toast.makeText(this, s, Toast.LENGTH_SHORT).show()

    // ---------------------------------------------------------------- bridge

    private fun sendProgress() {
        if (!::player.isInitialized) return
        bridge("playerProgress", mapOf(
            "positionMs" to player.currentPosition,
            "durationMs" to player.duration.coerceAtLeast(0),
        ))
    }

    private fun sendClosed() {
        if (closed) return
        closed = true
        bridge("playerClosed", mapOf("positionMs" to player.currentPosition))
    }

    private fun bridge(method: String, args: Any?, onResult: ((Any?) -> Unit)? = null) {
        val ch = MainActivity.channel
        if (ch == null) {
            onResult?.invoke(null)
            return
        }
        ch.invokeMethod(method, args, object : MethodChannel.Result {
            override fun success(result: Any?) { onResult?.invoke(result) }
            override fun error(code: String, message: String?, details: Any?) {
                onResult?.invoke(mapOf("error" to (message ?: code)))
            }
            override fun notImplemented() { onResult?.invoke(null) }
        })
    }
}
