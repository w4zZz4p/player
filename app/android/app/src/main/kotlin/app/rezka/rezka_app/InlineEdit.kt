package app.rezka.rezka_app

import android.app.Activity
import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.text.Editable
import android.text.InputType
import android.text.TextWatcher
import android.util.TypedValue
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.FrameLayout
import io.flutter.plugin.common.MethodChannel

/**
 * TV: a native EditText laid exactly over a Flutter text field while it is
 * being edited (see lib/widgets/tv_text_field.dart).
 *
 * On some TVs (TCL …) the on-screen keyboard opened for Flutter's own text
 * field never gets the remote's D-pad, so nothing can be typed
 * (flutter/flutter#154924). A plain EditText works with every TV keyboard.
 * Every change is sent to Dart ("editChanged"), so results update while
 * typing; "editDone" ends the session (keyboard action, Back, Up / Down).
 */
class InlineEdit(
    private val activity: Activity,
    private val channel: () -> MethodChannel?,
    private val flutterView: () -> View?,
) {
    private var edit: EditText? = null
    private var settingText = false

    private val imm get() =
        activity.getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager

    private val font: Typeface? by lazy {
        try {
            Typeface.createFromAsset(activity.assets, "flutter_assets/assets/fonts/Manrope-Medium.ttf")
        } catch (e: Exception) {
            null
        }
    }

    fun start(args: Map<String, Any?>) {
        finish(submitted = false, notify = false)
        val content = activity.findViewById<FrameLayout>(android.R.id.content) ?: return
        val text = args["text"] as? String ?: ""
        val e = EditText(activity).apply {
            setSingleLine(true)
            background = null
            setPadding(0, 0, 0, 0)
            includeFontPadding = false
            gravity = Gravity.CENTER_VERTICAL or Gravity.START
            setTextColor((args["color"] as? Number)?.toInt() ?: Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_PX, (args["fontSize"] as? Number)?.toFloat() ?: 40f)
            font?.let { typeface = it }
            inputType = InputType.TYPE_CLASS_TEXT or when {
                args["obscure"] == true -> InputType.TYPE_TEXT_VARIATION_PASSWORD
                args["keyboard"] == "url" -> InputType.TYPE_TEXT_VARIATION_URI
                else -> 0
            }
            imeOptions = (if (args["action"] == "search") EditorInfo.IME_ACTION_SEARCH
                else EditorInfo.IME_ACTION_DONE) or
                EditorInfo.IME_FLAG_NO_FULLSCREEN or EditorInfo.IME_FLAG_NO_EXTRACT_UI
            setText(text)
            setSelection(text.length)
        }
        e.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
            override fun onTextChanged(s: CharSequence?, a: Int, b: Int, c: Int) {}
            override fun afterTextChanged(s: Editable?) {
                if (!settingText) channel()?.invokeMethod("editChanged", mapOf("text" to s.toString()))
            }
        })
        e.setOnEditorActionListener { _, actionId, ev ->
            val enter = ev != null && ev.keyCode == KeyEvent.KEYCODE_ENTER
            if (actionId != EditorInfo.IME_NULL || (enter && ev?.action == KeyEvent.ACTION_DOWN)) {
                finish(submitted = true)
                true
            } else enter
        }
        // Only reaches the field while the keyboard is hidden (the keyboard
        // gets the D-pad and Back first): Back or Up / Down leave the field.
        e.setOnKeyListener { _, code, ev ->
            when (code) {
                KeyEvent.KEYCODE_BACK, KeyEvent.KEYCODE_ESCAPE -> {
                    if (ev.action == KeyEvent.ACTION_UP) finish(submitted = false)
                    true
                }
                KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_DPAD_DOWN -> {
                    if (ev.action == KeyEvent.ACTION_DOWN) finish(submitted = false)
                    true
                }
                else -> false
            }
        }
        place(e, args["rect"])
        content.addView(e)
        edit = e
        e.requestFocus()
        e.post { imm.showSoftInput(e, 0) }
    }

    /** The Flutter field moved or changed size (physical pixels). */
    fun move(rect: Any?) {
        val e = edit ?: return
        place(e, rect)
        e.requestLayout()
    }

    /** Dart changed the text (e.g. the field's clear button). */
    fun setText(text: String) {
        val e = edit ?: return
        if (e.text.toString() == text) return
        settingText = true
        e.setText(text)
        e.setSelection(text.length)
        settingText = false
    }

    /** Ends editing; tells Dart unless [notify] is false. */
    fun finish(submitted: Boolean, notify: Boolean = true) {
        val e = edit ?: return
        edit = null
        val text = e.text.toString()
        imm.hideSoftInputFromWindow(e.windowToken, 0)
        (e.parent as? FrameLayout)?.removeView(e)
        flutterView()?.requestFocus()
        if (notify) {
            channel()?.invokeMethod("editDone", mapOf("text" to text, "submitted" to submitted))
        }
    }

    private fun place(e: EditText, rect: Any?) {
        val r = (rect as? List<*>)?.map { (it as? Number)?.toInt() ?: 0 } ?: return
        if (r.size < 4) return
        // Dart sends coordinates within the FlutterView; the EditText lives in
        // the content frame around it (normally the same origin).
        val dx = IntArray(2)
        val dy = IntArray(2)
        flutterView()?.getLocationInWindow(dx)
        activity.findViewById<View>(android.R.id.content)?.getLocationInWindow(dy)
        e.layoutParams = FrameLayout.LayoutParams(r[2].coerceAtLeast(1), r[3].coerceAtLeast(1)).apply {
            leftMargin = r[0] + dx[0] - dy[0]
            topMargin = r[1] + dx[1] - dy[1]
        }
    }
}
