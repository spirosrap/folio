package com.spiros.folio

import org.json.JSONArray
import org.json.JSONObject
import java.text.NumberFormat
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.abs

data class Holding(val symbol: String, val value: Double, val dayPct: Double)

/** A line from Folio's inbox, for a notification. `link` opens it in Folio: "#/inbox/<id>". */
data class Note(val id: String, val t: Long, val kind: String, val title: String, val body: String, val link: String)

/**
 * The few figures Folio's /api/glance gives for the widget and the offline screen, and the inbox's notes for this
 * phone since it last asked (from Folio 19.0). `now` is Folio's clock; `seen` is when its inbox was last opened.
 */
data class Glance(
    val total: Double,
    val dayChange: Double,
    val dayPct: Double,
    val pl: Double,
    val market: String,
    val asOf: Long,
    val holdings: List<Holding>,
    val now: Long = 0,
    val seen: Long = 0,
    val notify: String = "alerts",
    val notes: List<Note> = emptyList(),
) {
    fun toJson(): String = JSONObject()
        .put("total", total).put("dayChange", dayChange).put("dayPct", dayPct).put("pl", pl)
        .put("market", market).put("asOf", asOf)
        .put("holdings", JSONArray(holdings.map { JSONObject().put("symbol", it.symbol).put("value", it.value).put("dayPct", it.dayPct) }))
        .toString()

    companion object {
        fun parse(json: String): Glance {
            val o = JSONObject(json)
            val hs = o.optJSONArray("holdings") ?: JSONArray()
            val ns = o.optJSONArray("notes") ?: JSONArray()
            return Glance(
                total = o.getDouble("total"),
                dayChange = o.optDouble("dayChange", 0.0),
                dayPct = o.optDouble("dayPct", 0.0),
                pl = o.optDouble("pl", 0.0),
                market = o.optString("market", ""),
                asOf = o.optLong("asOf", 0),
                holdings = (0 until hs.length()).map { i ->
                    hs.getJSONObject(i).let { Holding(it.getString("symbol"), it.optDouble("value", 0.0), it.optDouble("dayPct", 0.0)) }
                },
                now = o.optLong("now", 0),
                seen = o.optLong("seen", 0),
                notify = o.optString("notify", "alerts"),
                notes = (0 until ns.length()).mapNotNull { i ->
                    val n = ns.getJSONObject(i)
                    val id = n.optString("id")
                    if (!Inbox.ID.matches(id)) null  // it ends up in a link the page opens: nothing but Folio's own ids
                    else Note(id, n.optLong("t"), n.optString("kind"), n.optString("title"), if (n.isNull("body")) "" else n.optString("body"), "#/inbox/$id")
                },
            )
        }
    }
}

/** Amounts as Folio writes them: dollars, a minus sign, no cents from a thousand up. */
object Words {
    private fun sign(v: Double) = if (v > 0.004) "+" else if (v < -0.004) "−" else ""

    fun money(v: Double, cents: Boolean = abs(v) < 1000): String {
        val f = NumberFormat.getCurrencyInstance(Locale.US)
        f.maximumFractionDigits = if (cents) 2 else 0
        f.minimumFractionDigits = if (cents) 2 else 0
        return (if (v < 0) "−" else "") + f.format(abs(v))
    }

    fun signed(v: Double) = sign(v) + money(abs(v), true)

    fun pct(v: Double) = sign(v) + String.format(Locale.US, "%.2f%%", abs(v))

    /** "today" with the change, as the widget's second line. */
    fun today(g: Glance) = "${signed(g.dayChange)} (${pct(g.dayPct)}) today"

    fun time(epochSeconds: Long, locale: Locale = Locale.getDefault()): String =
        SimpleDateFormat("HH:mm", locale).format(Date(epochSeconds * 1000))

    fun up(v: Double) = v > 0.004
    fun down(v: Double) = v < -0.004
}
