package app.rezka.rezka_app

import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.GestureDetector
import android.view.KeyEvent
import android.view.LayoutInflater
import android.view.MotionEvent
import android.view.SurfaceView
import android.view.View
import android.view.ViewGroup
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.widget.FrameLayout
import android.widget.ImageButton
import android.widget.PopupMenu
import android.widget.ProgressBar
import android.widget.SeekBar
import android.widget.TextView
import android.widget.Toast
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
 * Native full-screen player (Media3 ExoPlayer), shown as a layer on top of the
 * Flutter view inside MainActivity. A separate activity would stop
 * MainActivity, and macapk does not restore Flutter's surface after that
 * (blank, frozen app on back).
 *
 * Started from Flutter with a "payload" map (title, qualities + urls,
 * subtitles, start position, …); reports progress back and asks Flutter for
 * the next / previous episode.
 */
@OptIn(UnstableApi::class)
class PlayerOverlay(
    private val activity: Activity,
    payload: Map<*, *>,
    private val onClosed: () -> Unit,
) {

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

    private val root: FrameLayout
    private val player: ExoPlayer
    private val playerView: PlayerView
    private val controls: View
    private val loading: ProgressBar
    private val errorView: TextView
    private val title: TextView
    private val btnPlay: ImageButton
    private val btnPrev: ImageButton
    private val btnNext: ImageButton
    private val seek: SeekBar
    private val txtPos: TextView
    private val txtDur: TextView
    private val txtSpeed: TextView
    private val txtQuality: TextView
    private val txtSubs: TextView
    private val txtTimer: TextView
    private val btnSubs: View

    private var src: Source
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
        if (!closed && player.isPlaying && !popupOpen && !seeking) setControls(false)
    }
    private var lastProgressSent = 0L
    private val tick = object : Runnable {
        override fun run() {
            if (closed) return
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

    init {
        val content = LayoutInflater.from(activity).inflate(R.layout.activity_player, null)
        root = object : FrameLayout(activity) {
            override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
                onTouch(ev) { super.dispatchTouchEvent(it) }
                return true // never let touches through to Flutter underneath
            }

            override fun dispatchGenericMotionEvent(ev: MotionEvent): Boolean {
                onGenericMotion(ev)
                super.dispatchGenericMotionEvent(ev)
                return true
            }
        }
        root.isClickable = true
        root.isFocusable = true
        root.isFocusableInTouchMode = true
        root.setBackgroundColor(Color.BLACK)
        root.addView(content, FrameLayout.LayoutParams(MATCH_PARENT, MATCH_PARENT))

        playerView = root.findViewById(R.id.player_view)
        controls = root.findViewById(R.id.controls)
        loading = root.findViewById(R.id.loading)
        errorView = root.findViewById(R.id.error)
        title = root.findViewById(R.id.title)
        btnPlay = root.findViewById(R.id.btn_play)
        btnPrev = root.findViewById(R.id.btn_prev)
        btnNext = root.findViewById(R.id.btn_next)
        seek = root.findViewById(R.id.seek)
        txtPos = root.findViewById(R.id.txt_pos)
        txtDur = root.findViewById(R.id.txt_dur)
        txtSpeed = root.findViewById(R.id.txt_speed)
        txtQuality = root.findViewById(R.id.txt_quality)
        txtSubs = root.findViewById(R.id.txt_subs)
        txtTimer = root.findViewById(R.id.txt_timer)
        btnSubs = root.findViewById(R.id.btn_subs)

        src = parse(payload)

        val dataSource = DefaultHttpDataSource.Factory()
            .setUserAgent(src.userAgent.ifEmpty { null })
            .setAllowCrossProtocolRedirects(true)
        player = ExoPlayer.Builder(activity)
            .setMediaSourceFactory(DefaultMediaSourceFactory(dataSource))
            .setSeekBackIncrementMs(10_000)
            .setSeekForwardIncrementMs(10_000)
            .build()
        playerView.player = player
        // Keep the video surface above Flutter's own SurfaceView.
        (playerView.videoSurfaceView as? SurfaceView)?.setZOrderMediaOverlay(true)
    }

    fun show() {
        // (registered here: these members are initialized after the init block)
        player.addListener(playerListener)
        bindControls()
        activity.addContentView(root, ViewGroup.LayoutParams(MATCH_PARENT, MATCH_PARENT))
        root.requestFocus()
        hideSystemBars()
        load(src.startMs)
        handler.post(tick)
        setControls(true)
    }

    /** The activity went to the background. */
    fun onStop() {
        if (!closed) {
            player.pause()
            sendProgress()
        }
    }

    /** Closes the player; returns false if it was already closed. */
    fun close(): Boolean {
        if (closed) return false
        sendClosed() // sets closed = true
        handler.removeCallbacksAndMessages(null)
        controls.animate().cancel()
        player.release()
        (root.parent as? ViewGroup)?.removeView(root)
        showSystemBars()
        onClosed()
        return true
    }

    private fun hideSystemBars() {
        if (Build.VERSION.SDK_INT >= 30) {
            activity.window.insetsController?.let {
                it.hide(WindowInsets.Type.systemBars())
                it.systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            }
        } else {
            @Suppress("DEPRECATION")
            activity.window.decorView.systemUiVisibility = (View.SYSTEM_UI_FLAG_FULLSCREEN
                or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                or View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY)
        }
    }

    private fun showSystemBars() {
        if (Build.VERSION.SDK_INT >= 30) {
            activity.window.insetsController?.show(WindowInsets.Type.systemBars())
        } else {
            @Suppress("DEPRECATION")
            activity.window.decorView.systemUiVisibility = View.SYSTEM_UI_FLAG_VISIBLE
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

    private fun view(id: Int): View = root.findViewById(id)

    private fun bindControls() {
        view(R.id.btn_back).setOnClickListener { close() }
        btnPlay.setOnClickListener { togglePlay() }
        view(R.id.btn_rew).setOnClickListener { seekBy(-10_000) }
        view(R.id.btn_ffwd).setOnClickListener { seekBy(10_000) }
        btnPrev.setOnClickListener { requestEpisode(-1) }
        btnNext.setOnClickListener { requestEpisode(1) }
        view(R.id.btn_aspect).setOnClickListener {
            zoom = !zoom
            playerView.resizeMode = if (zoom) AspectRatioFrameLayout.RESIZE_MODE_ZOOM
            else AspectRatioFrameLayout.RESIZE_MODE_FIT
        }

        view(R.id.btn_speed).setOnClickListener { v ->
            val speeds = listOf(0.5f, 0.75f, 1.0f, 1.25f, 1.5f, 2.0f)
            menu(v, speeds.map { "${it}x" }, speeds.indexOf(speed)) { i ->
                speed = speeds[i]
                player.setPlaybackSpeed(speed)
                updateLabels()
            }
        }

        view(R.id.btn_quality).setOnClickListener { v ->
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

        view(R.id.btn_timer).setOnClickListener { v ->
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

        view(R.id.btn_external).setOnClickListener { v ->
            menu(v, listOf("Open in external player", "Copy video link"), -1) { i ->
                val url = src.urls.getOrNull(src.selected) ?: return@menu
                if (i == 0) {
                    player.pause()
                    try {
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(Uri.parse(url), "video/*")
                            putExtra("title", src.title)
                        }
                        activity.startActivity(Intent.createChooser(intent, "Open with"))
                    } catch (e: Exception) {
                        toast("No video player app found")
                    }
                } else {
                    val cm = activity.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                    cm.setPrimaryClip(ClipData.newPlainText("video", url))
                    toast("Video link copied")
                }
            }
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
        val pm = PopupMenu(activity, anchor)
        items.forEachIndexed { i, t -> pm.menu.add(0, i, i, t) }
        if (checked >= 0) {
            pm.menu.setGroupCheckable(0, true, true)
            pm.menu.getItem(checked).isChecked = true
        }
        pm.setOnMenuItemClickListener { if (!closed) onPick(it.itemId); true }
        pm.setOnDismissListener {
            popupOpen = false
            if (!closed) scheduleHide()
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
        if (closed) return
        if (visible) {
            controls.animate().cancel()
            controls.visibility = View.VISIBLE
            controls.animate().alpha(1f).setDuration(150).start()
            updateTime()
            scheduleHide()
        } else {
            controls.animate().alpha(0f).setDuration(200)
                .withEndAction { controls.visibility = View.GONE }.start()
        }
    }

    private fun scheduleHide() {
        handler.removeCallbacks(hideRunnable)
        if (!closed) handler.postDelayed(hideRunnable, 4000)
    }

    private val controlsShown get() = controls.visibility == View.VISIBLE && controls.alpha > 0.5f

    private val gestures by lazy {
        GestureDetector(activity, object : GestureDetector.SimpleOnGestureListener() {
            override fun onDoubleTap(e: MotionEvent): Boolean {
                val w = root.width
                val h = root.height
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

    private fun onTouch(ev: MotionEvent, dispatch: (MotionEvent) -> Boolean) {
        if (closed) return
        if (ev.actionMasked == MotionEvent.ACTION_DOWN) {
            if (!controlsShown) {
                // First touch only reveals the controls.
                swallowGesture = true
                setControls(true)
                return
            }
            swallowGesture = false
        }
        if (swallowGesture) {
            if (ev.actionMasked == MotionEvent.ACTION_UP ||
                ev.actionMasked == MotionEvent.ACTION_CANCEL) swallowGesture = false
            return
        }
        scheduleHide()
        gestures.onTouchEvent(ev)
        dispatch(ev)
    }

    private fun onGenericMotion(ev: MotionEvent) {
        if (closed) return
        if (ev.actionMasked == MotionEvent.ACTION_HOVER_MOVE ||
            ev.actionMasked == MotionEvent.ACTION_SCROLL) {
            if (!controlsShown) setControls(true) else scheduleHide()
        }
    }

    /** Key events forwarded by MainActivity; true when handled. */
    fun onKey(event: KeyEvent): Boolean {
        if (closed) return false
        val code = event.keyCode
        if (code == KeyEvent.KEYCODE_ESCAPE || code == KeyEvent.KEYCODE_BACK) {
            if (event.action == KeyEvent.ACTION_UP) close()
            return true
        }
        val ours = code == KeyEvent.KEYCODE_SPACE || code == KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE ||
            code == KeyEvent.KEYCODE_DPAD_LEFT || code == KeyEvent.KEYCODE_DPAD_RIGHT ||
            code == KeyEvent.KEYCODE_MEDIA_REWIND || code == KeyEvent.KEYCODE_MEDIA_FAST_FORWARD
        if (!ours) return false
        if (event.action == KeyEvent.ACTION_DOWN) {
            when (code) {
                KeyEvent.KEYCODE_SPACE, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE -> togglePlay()
                KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_MEDIA_REWIND -> seekBy(-10_000)
                else -> seekBy(10_000)
            }
            setControls(true)
        }
        return true
    }

    // ---------------------------------------------------------------- player

    private val playerListener = object : Player.Listener {
        override fun onPlaybackStateChanged(state: Int) {
            if (closed) return
            loading.visibility =
                if (state == Player.STATE_BUFFERING || state == Player.STATE_IDLE) View.VISIBLE
                else View.GONE
            if (state == Player.STATE_ENDED) onEnded()
            updatePlayButton()
            updateTime()
        }

        override fun onIsPlayingChanged(isPlaying: Boolean) {
            if (closed) return
            updatePlayButton()
            if (isPlaying) scheduleHide() else if (!controlsShown) setControls(true)
        }

        override fun onPlayerError(error: PlaybackException) {
            if (closed) return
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
            if (closed) return@bridge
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
        btnPrev.alpha = if (src.hasPrev) 1f else 0.35f
        btnNext.alpha = if (src.hasNext) 1f else 0.35f
    }

    private fun updatePlayButton() {
        btnPlay.setImageResource(
            if (player.playWhenReady && player.playbackState != Player.STATE_ENDED)
                R.drawable.ic_pause else R.drawable.ic_play
        )
    }

    private fun updateTime() {
        if (closed) return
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

    private fun toast(s: String) = Toast.makeText(activity, s, Toast.LENGTH_SHORT).show()

    // ---------------------------------------------------------------- bridge

    private fun sendProgress() {
        if (closed) return
        bridge("playerProgress", mapOf(
            "positionMs" to player.currentPosition,
            "durationMs" to player.duration.coerceAtLeast(0),
        ))
    }

    private fun sendClosed() {
        if (closed) return
        val pos = player.currentPosition
        closed = true
        bridge("playerClosed", mapOf("positionMs" to pos))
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
