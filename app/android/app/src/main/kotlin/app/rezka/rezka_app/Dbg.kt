package app.rezka.rezka_app

import android.util.Log

/** Debug lines; they show up in macapk's app log as "[I] RezkaDbg: …". */
object Dbg {
    const val BUILD = "dbg-6"
    fun log(msg: String) { Log.i("RezkaDbg", msg) }
}
