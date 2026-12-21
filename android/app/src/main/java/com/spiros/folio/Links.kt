package com.spiros.folio

import java.net.URI
import java.net.URLDecoder

/** Where a Folio is (scheme://computer:port) and the pairing code to give it. */
data class PairLink(val base: String, val code: String)

object Links {
    const val PORT = 8791

    /**
     * What Folio's pairing QR code holds, http://computer:port/pair?c=123456, or the app's own
     * folio://pair?base=<address>&c=<code>. Null when it is neither.
     */
    fun parse(text: String): PairLink? {
        val t = text.trim()
        val uri = try { URI(t) } catch (e: Exception) { return null }
        val q = query(uri.rawQuery)
        return when (uri.scheme?.lowercase()) {
            "folio" -> q["base"]?.let(::base)?.let { PairLink(it, digits(q["c"].orEmpty())) }
            "http", "https" -> if (uri.host.isNullOrEmpty()) null else base(t)?.let { PairLink(it, digits(q["c"].orEmpty())) }
            else -> null
        }
    }

    /** scheme://computer[:port] from an address as typed. A bare name gets http:// and Folio's port. */
    fun base(typed: String): String? {
        val t = typed.trim()
        if (t.isEmpty()) return null
        val bare = !t.contains("://")
        val uri = try { URI(if (bare) "http://$t" else t) } catch (e: Exception) { return null }
        val scheme = uri.scheme?.lowercase()
        val host = uri.host
        if ((scheme != "http" && scheme != "https") || host.isNullOrEmpty()) return null
        val port = when {
            uri.port > 0 -> uri.port
            bare -> PORT
            else -> -1
        }
        return "$scheme://$host" + if (port > 0) ":$port" else ""
    }

    /** The computer's name in an address, for messages. */
    fun host(base: String): String = try { URI(base).host ?: base } catch (e: Exception) { base }

    fun digits(s: String) = s.filter { it.isDigit() }.take(6)

    private fun query(raw: String?): Map<String, String> = raw.orEmpty().split('&').mapNotNull {
        val i = it.indexOf('=')
        if (i <= 0) null else decode(it.substring(0, i)) to decode(it.substring(i + 1))
    }.toMap()

    private fun decode(s: String) = URLDecoder.decode(s, "UTF-8")
}
