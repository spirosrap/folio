package com.spiros.folio

import android.content.Context
import androidx.core.content.edit

/** What the app keeps: where Folio is, this phone's secret, and the last figures seen. Private to the app. */
class Store(context: Context) {
    private val p = context.applicationContext.getSharedPreferences("folio", Context.MODE_PRIVATE)

    val base: String? get() = p.getString("base", null)
    val token: String? get() = p.getString("token", null)
    val cookie: String get() = p.getString("cookie", null) ?: "folio_${Links.PORT}"
    val paired: Boolean get() = !base.isNullOrEmpty() && !token.isNullOrEmpty()

    /** Set when Folio said this phone is no longer paired, until it is paired again. */
    var unpaired: Boolean
        get() = p.getBoolean("unpaired", false)
        set(v) = p.edit { putBoolean("unpaired", v) }

    fun pairedWith(base: String, pairing: Api.Pairing) = p.edit {
        putString("base", base); putString("token", pairing.token); putString("cookie", pairing.cookie); putBoolean("unpaired", false)
        if (base != this@Store.base) { remove("glance"); remove("glanceAt"); remove("since"); remove("shown") }
    }

    fun forget() = p.edit { remove("token"); putBoolean("unpaired", true) }

    var glance: Glance?
        get() = p.getString("glance", null)?.let { runCatching { Glance.parse(it) }.getOrNull() }
        set(g) = p.edit { putString("glance", g?.toJson()); putLong("glanceAt", System.currentTimeMillis() / 1000) }

    /** When the last figures were fetched, in seconds. */
    val glanceAt: Long get() = p.getLong("glanceAt", 0)

    /** Where to ask for notes from next: the newest one seen. Unset until the first look. */
    var since: Long?
        get() = p.getLong("since", -1).takeIf { it >= 0 }
        set(v) = p.edit { if (v == null) remove("since") else putLong("since", v) }

    /** The notes already shown, newest last, so that none shows twice. */
    var shown: List<String>
        get() = (p.getString("shown", "") ?: "").split(',').filter { it.isNotEmpty() }
        set(v) = p.edit { putString("shown", v.takeLast(60).joinToString(",")) }

    /** Whether the app has asked to show notifications (asked once; after that it's the phone's setting). */
    var askedToNotify: Boolean
        get() = p.getBoolean("askedToNotify", false)
        set(v) = p.edit { putBoolean("askedToNotify", v) }

    /** Why the last fetch failed, for the widget; empty when it worked. */
    var trouble: String
        get() = p.getString("trouble", "") ?: ""
        set(v) = p.edit { putString("trouble", v) }
}
