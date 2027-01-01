package com.spiros.folio

import org.json.JSONObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL

/** Folio's own calls, made with plain HTTP. Run them off the main thread. */
object Api {
    class Unpaired : IOException("This phone is no longer paired with Folio.")
    class Refused(message: String) : IOException(message)

    data class Pairing(val token: String, val cookie: String)

    fun pair(base: String, code: String, name: String): Pairing {
        val body = JSONObject().put("code", code).put("name", name).toString()
        val (status, text) = call("POST", "$base/api/pair", null, body)
        val o = try { JSONObject(text) } catch (e: Exception) { throw IOException("That address answered, but not as Folio does.") }
        if (status != 200) throw Refused(o.optString("error", "Pairing did not work."))
        val token = o.optString("token")
        if (token.isEmpty()) throw IOException("This Folio is too old to pair with the app. Update it to 18.1 or newer.")
        return Pairing(token, o.optString("cookie", "folio_${Links.PORT}"))
    }

    /** The figures, and the notes from `since` on (none on a first look, which has no `since`). */
    fun glance(base: String, token: String, since: Long? = null): Glance {
        val (status, text) = call("GET", "$base/api/glance" + (since?.let { "?since=$it" } ?: ""), token, null)
        if (status == 401) throw Unpaired()
        if (status != 200) throw IOException("Folio answered $status.")
        return Glance.parse(text)
    }

    private fun call(method: String, url: String, token: String?, body: String?): Pair<Int, String> {
        val c = URL(url).openConnection() as HttpURLConnection
        try {
            c.requestMethod = method
            c.connectTimeout = 10_000
            c.readTimeout = 60_000 // the first figures after Folio starts can take a while
            c.setRequestProperty("Accept", "application/json")
            if (token != null) c.setRequestProperty("Authorization", "Bearer $token")
            if (body != null) {
                c.doOutput = true
                c.setRequestProperty("Content-Type", "application/json")
                c.outputStream.use { it.write(body.toByteArray()) }
            }
            val status = c.responseCode
            val stream = if (status >= 400) c.errorStream else c.inputStream
            return status to (stream?.bufferedReader()?.use { it.readText() } ?: "")
        } finally {
            c.disconnect()
        }
    }
}
