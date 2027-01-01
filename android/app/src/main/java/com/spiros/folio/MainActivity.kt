package com.spiros.folio

import android.Manifest
import android.app.DownloadManager
import android.content.Intent
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.text.InputType
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.webkit.CookieManager
import android.webkit.URLUtil
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning
import java.net.ConnectException
import java.net.SocketTimeoutException
import java.net.UnknownHostException
import java.util.concurrent.Executors

/**
 * Folio in a window of its own: the page from the computer Folio runs on, opened with this phone's secret,
 * a native screen to pair the phone, and one with the last figures when that computer can't be reached.
 */
class MainActivity : ComponentActivity() {
    private lateinit var store: Store
    private lateinit var root: FrameLayout
    private var web: WebView? = null
    private lateinit var pairView: View
    private lateinit var offView: View

    private lateinit var pairNote: TextView
    private lateinit var baseIn: EditText
    private lateinit var codeIn: EditText
    private lateinit var nameIn: EditText
    private lateinit var pairBtn: Button
    private lateinit var scanBtn: Button
    private lateinit var pairErr: TextView

    private lateinit var offText: TextView
    private lateinit var offTotal: TextView
    private lateinit var offChange: TextView
    private lateinit var offWhen: TextView

    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var files: ValueCallback<Array<Uri>>? = null
    private val pick = registerForActivityResult(ActivityResultContracts.GetMultipleContents()) { uris ->
        files?.onReceiveValue(uris.toTypedArray()); files = null
    }
    private val askToNotify = registerForActivityResult(ActivityResultContracts.RequestPermission()) { allowed ->
        if (allowed) RefreshWorker.now(this)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        store = Store(this)
        root = FrameLayout(this).apply { setBackgroundColor(color(R.color.bg)) }
        setContentView(root)
        ViewCompat.setOnApplyWindowInsetsListener(root) { v, insets ->
            val b = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout() or WindowInsetsCompat.Type.ime())
            v.setPadding(b.left, b.top, b.right, b.bottom)
            WindowInsetsCompat.CONSUMED
        }
        pairView = buildPair().also { root.addView(it, FrameLayout.LayoutParams(MATCH_PARENT, MATCH_PARENT)) }
        offView = buildOffline().also { root.addView(it, FrameLayout.LayoutParams(MATCH_PARENT, MATCH_PARENT)) }
        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                val w = web
                if (w != null && w.visibility == View.VISIBLE && w.canGoBack()) w.goBack() else finish()
            }
        })
        RefreshWorker.schedule(this)
        val link = linkIn(intent)
        when {
            link != null -> showPair(null, link)
            store.paired -> openFolio(noteIn(intent))
            else -> showPair(if (store.unpaired) "This phone was unpaired in Folio. Pair it again to open Folio." else null)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        linkIn(intent)?.let { return showPair(null, it) }
        noteIn(intent)?.let { if (store.paired) openNote(it) }
    }

    override fun onResume() {
        super.onResume()
        if (store.paired) RefreshWorker.now(this)
    }

    private fun linkIn(intent: Intent?): PairLink? = intent?.data?.let { Links.parse(it.toString()) }

    /** The note a notification opens: "#/inbox/<id>", nothing else. */
    private fun noteIn(intent: Intent?): String? =
        intent?.getStringExtra(NOTE)?.takeIf { Regex("#/inbox/[0-9a-f]{1,32}").matches(it) }

    /** Opens a note in the page already open, or opens Folio at it. */
    private fun openNote(link: String) {
        val w = web
        val base = store.base ?: return
        if (w != null && w.visibility == View.VISIBLE && w.url?.startsWith("$base/") == true && !isPairPage(w.title)) {
            w.evaluateJavascript("location.hash = '$link'", null)
        } else {
            openFolio(link)
        }
    }

    /** Asks once whether Folio may show notifications. After that it's the phone's own setting. */
    private fun askToNotifyOnce() {
        if (Build.VERSION.SDK_INT < 33 || store.askedToNotify || Notes.allowed(this)) return
        store.askedToNotify = true
        askToNotify.launch(Manifest.permission.POST_NOTIFICATIONS)
    }

    // ---------- Folio itself ----------

    private fun openFolio(note: String? = null) {
        val base = store.base ?: return showPair(null)
        val cookies = CookieManager.getInstance()
        cookies.setAcceptCookie(true)
        cookies.setCookie(base, "${store.cookie}=${store.token}; Path=/; Max-Age=34560000")
        cookies.flush()
        val w = web ?: buildWeb().also { web = it; root.addView(it, 0, FrameLayout.LayoutParams(MATCH_PARENT, MATCH_PARENT)) }
        show(w)
        w.loadUrl("$base/" + (note ?: ""))
        RefreshWorker.now(this)
        askToNotifyOnce()
    }

    private fun buildWeb() = WebView(this).apply {
        setBackgroundColor(color(R.color.bg))
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.userAgentString = settings.userAgentString + " FolioAndroid"
        webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                val home = Uri.parse(store.base ?: return false)
                val u = request.url
                if (u.host == home.host && u.port == home.port && u.scheme == home.scheme) return false
                runCatching { startActivity(Intent(Intent.ACTION_VIEW, u)) }  // news and other sites open in the browser
                return true
            }

            override fun onPageFinished(view: WebView, url: String) {
                if (isPairPage(view.title)) unpairedByFolio()
            }

            override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                if (request.isForMainFrame) showOffline()
            }

            override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, response: WebResourceResponse) {
                if (request.isForMainFrame && response.statusCode >= 500) showOffline()
            }
        }
        webChromeClient = object : WebChromeClient() {
            override fun onReceivedTitle(view: WebView, title: String?) {
                if (isPairPage(title)) unpairedByFolio()
            }

            override fun onShowFileChooser(view: WebView, callback: ValueCallback<Array<Uri>>, params: FileChooserParams): Boolean {
                files?.onReceiveValue(null)
                files = callback
                val type = params.acceptTypes.firstOrNull { it.isNotBlank() }?.split(',')?.first()?.trim()
                    ?.let { if (it.startsWith(".")) "*/*" else it } ?: "*/*"
                return runCatching { pick.launch(type) }.isSuccess.also { if (!it) files = null }
            }
        }
        setDownloadListener { url, _, disposition, mime, _ -> download(url, disposition, mime) }
    }

    /** The page Folio gives a device it doesn't know: this phone was removed, or unpaired itself. */
    private fun isPairPage(title: String?) = title?.startsWith("Folio · Pair") == true

    private fun unpairedByFolio() {
        if (!store.paired) return
        store.forget()
        web?.loadUrl("about:blank")
        GlanceWidget.renderAll(this)
        showPair("This phone was unpaired in Folio. Pair it again to open Folio.")
    }

    private fun download(url: String, disposition: String?, mime: String?) {
        if (!url.startsWith("http")) {
            toast("This can't be saved from the app.")
            return
        }
        val name = URLUtil.guessFileName(url, disposition, mime)
        val req = DownloadManager.Request(Uri.parse(url))
            .addRequestHeader("Cookie", CookieManager.getInstance().getCookie(url) ?: "")
            .setMimeType(mime)
            .setTitle(name)
            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
            .setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, name)
        getSystemService(DownloadManager::class.java).enqueue(req)
        toast("Saving $name to Downloads")
    }

    // ---------- when the computer can't be reached ----------

    private fun showOffline() {
        val base = store.base ?: return showPair(null)
        offText.text = "Can't reach Folio on ${Links.host(base)}. Check that Tailscale is on, and that the computer Folio runs on is awake."
        val g = store.glance
        if (g == null) {
            offTotal.visibility = View.GONE; offChange.visibility = View.GONE; offWhen.visibility = View.GONE
        } else {
            offTotal.visibility = View.VISIBLE; offChange.visibility = View.VISIBLE; offWhen.visibility = View.VISIBLE
            offTotal.text = Words.money(g.total)
            offChange.text = Words.today(g)
            offChange.setTextColor(color(if (Words.up(g.dayChange)) R.color.up else if (Words.down(g.dayChange)) R.color.down else R.color.text2))
            offWhen.text = "Last figures, from ${Words.time(store.glanceAt.takeIf { it > 0 } ?: g.asOf)}"
        }
        show(offView)
    }

    private fun buildOffline(): View {
        val col = column()
        col.gravity = Gravity.CENTER_HORIZONTAL
        col.addView(text("Can't reach Folio", 24f, R.color.text, bold = true), wrap())
        offText = text("", 15f, R.color.text2).also { col.addView(it, wrap(top = 10)) }
        offTotal = text("", 34f, R.color.text, bold = true).also { col.addView(it, wrap(top = 28)) }
        offChange = text("", 15f, R.color.text2).also { col.addView(it, wrap(top = 2)) }
        offWhen = text("", 13f, R.color.text3).also { col.addView(it, wrap(top = 6)) }
        col.addView(button("Try again", primary = true) { openFolio() }, full(top = 32))
        col.addView(button("Pair again", primary = false) { showPair(null) }, full(top = 10))
        listOf(offText, offTotal, offChange, offWhen).forEach { it.gravity = Gravity.CENTER }
        return scroll(col)
    }

    // ---------- pairing ----------

    private fun showPair(note: String?, link: PairLink? = null) {
        pairNote.text = note ?: ""
        pairNote.visibility = if (note == null) View.GONE else View.VISIBLE
        pairErr.text = ""
        if (link != null) {
            baseIn.setText(link.base)
            codeIn.setText(link.code)
        } else if (baseIn.text.isEmpty()) {
            store.base?.let { baseIn.setText(it) }
        }
        setBusy(false)
        show(pairView)
    }

    private fun buildPair(): View {
        val col = column()
        col.addView(text("Pair with Folio", 26f, R.color.text, bold = true), wrap())
        pairNote = text("", 15f, R.color.accent).also { col.addView(it, wrap(top = 10)) }
        col.addView(text("On the computer Folio runs on, open Settings › Phones and other devices › Pair a device, then scan the code it shows.", 15f, R.color.text2), wrap(top = 10))
        scanBtn = button("Scan the QR code", primary = true) { scan() }.also { col.addView(it, full(top = 24)) }
        col.addView(text("Or type the address and code it shows", 13f, R.color.text3), wrap(top = 28))
        baseIn = field("Address, like http://computer:8791", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI).also { col.addView(it, full(top = 8)) }
        codeIn = field("Six-digit code", InputType.TYPE_CLASS_NUMBER).also {
            it.typeface = Typeface.MONOSPACE
            col.addView(it, full(top = 8))
        }
        nameIn = field("Name for this phone", InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_WORDS).also {
            it.setText(Build.MODEL)
            it.imeOptions = EditorInfo.IME_ACTION_DONE
            it.setOnEditorActionListener { _, action, _ -> if (action == EditorInfo.IME_ACTION_DONE) { pair(); true } else false }
            col.addView(it, full(top = 8))
        }
        pairBtn = button("Pair", primary = false) { pair() }.also { col.addView(it, full(top = 14)) }
        pairErr = text("", 14f, R.color.down).also { col.addView(it, wrap(top = 12)) }
        col.addView(text("The phone needs to reach that computer: on the same network, or with Tailscale on.", 13f, R.color.text3), wrap(top = 20))
        return scroll(col)
    }

    private fun scan() {
        val options = GmsBarcodeScannerOptions.Builder().setBarcodeFormats(Barcode.FORMAT_QR_CODE).build()
        GmsBarcodeScanning.getClient(this, options).startScan()
            .addOnSuccessListener { code ->
                val link = Links.parse(code.rawValue ?: "")
                if (link == null) {
                    pairErr.text = "That QR code isn't one of Folio's pairing codes."
                } else {
                    baseIn.setText(link.base)
                    codeIn.setText(link.code)
                    if (link.code.length == 6) pair()
                }
            }
            .addOnFailureListener { pairErr.text = "The scanner could not start: ${it.message}. Type the address and code instead." }
    }

    private fun pair() {
        val base = Links.base(baseIn.text.toString())
        val code = Links.digits(codeIn.text.toString())
        val name = nameIn.text.toString().trim().ifEmpty { Build.MODEL }
        when {
            base == null -> { pairErr.text = "Enter Folio's address, like http://computer:8791."; return }
            code.length != 6 -> { pairErr.text = "Enter the six-digit code Folio shows."; return }
        }
        hideKeyboard()
        setBusy(true)
        pairErr.text = "Pairing…"
        io.execute {
            try {
                val p = Api.pair(base!!, code, name)
                main.post {
                    store.pairedWith(base, p)
                    codeIn.setText("")
                    toast("Paired with ${Links.host(base)}")
                    openFolio()
                }
            } catch (e: Exception) {
                val why = when (e) {
                    is Api.Refused -> e.message
                    is UnknownHostException, is ConnectException, is SocketTimeoutException ->
                        "Can't reach ${Links.host(base!!)}. Check the address, that Tailscale is on, and that the computer Folio runs on is awake."
                    else -> e.message ?: "Pairing did not work."
                }
                main.post { pairErr.text = why; setBusy(false) }
            }
        }
    }

    private fun setBusy(busy: Boolean) {
        pairBtn.isEnabled = !busy
        scanBtn.isEnabled = !busy
        pairBtn.alpha = if (busy) 0.5f else 1f
    }

    // ---------- small helpers ----------

    private fun show(v: View) {
        listOfNotNull(web, pairView, offView).forEach { it.visibility = if (it === v) View.VISIBLE else View.GONE }
    }

    private fun color(id: Int) = getColor(id)
    private fun dp(v: Int) = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v.toFloat(), resources.displayMetrics).toInt()

    private fun column() = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(dp(24), dp(40), dp(24), dp(32))
    }

    private fun scroll(content: View) = ScrollView(this).apply {
        isFillViewport = true
        addView(content, FrameLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT))
        visibility = View.GONE
    }

    private fun wrap(top: Int = 0) = LinearLayout.LayoutParams(WRAP_CONTENT, WRAP_CONTENT).apply { topMargin = dp(top) }
    private fun full(top: Int = 0) = LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT).apply { topMargin = dp(top) }

    private fun text(s: String, size: Float, colorId: Int, bold: Boolean = false) = TextView(this).apply {
        text = s
        setTextSize(TypedValue.COMPLEX_UNIT_SP, size)
        setTextColor(color(colorId))
        if (bold) typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        setLineSpacing(0f, 1.15f)
    }

    private fun rounded(fill: Int, stroke: Int? = null) = GradientDrawable().apply {
        cornerRadius = dp(12).toFloat()
        setColor(fill)
        if (stroke != null) setStroke(dp(1), stroke)
    }

    private fun button(label: String, primary: Boolean, onClick: () -> Unit) = Button(this).apply {
        text = label
        isAllCaps = false
        stateListAnimator = null
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f)
        typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        setTextColor(if (primary) 0xFFFFFFFF.toInt() else color(R.color.text))
        background = if (primary) rounded(color(R.color.accent)) else rounded(color(R.color.surface), color(R.color.line))
        minHeight = dp(52)
        setOnClickListener { onClick() }
    }

    private fun field(hint: String, type: Int) = EditText(this).apply {
        this.hint = hint
        inputType = type
        isSingleLine = true
        setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f)
        setTextColor(color(R.color.text))
        setHintTextColor(color(R.color.text3))
        background = rounded(color(R.color.surface), color(R.color.line))
        setPadding(dp(14), dp(12), dp(14), dp(12))
    }

    private fun hideKeyboard() {
        getSystemService(InputMethodManager::class.java).hideSoftInputFromWindow(root.windowToken, 0)
    }

    private fun toast(s: String) = Toast.makeText(this, s, Toast.LENGTH_SHORT).show()

    companion object {
        /** The extra a notification puts its note's link in. */
        const val NOTE = "note"
    }
}
