import AppKit
import WebKit

/// One page of Folio, as the page itself lists them.
struct Page: Equatable {
    var view: String
    var name: String
    var hint: String
}

/// The window: Folio's page, shown as it is, with the Mac's own parts around it
/// (save and open panels, links that open in the browser, the frame's colour).
final class MainWindow: NSObject, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, WKScriptMessageHandler {
    let window: NSWindow
    let web: WKWebView

    /// The page's list of pages and the one that is open, for the Go menu.
    var onPages: (([Page], String) -> Void)?
    /// Something went wrong in the page.
    var onError: ((String) -> Void)?
    /// The page is on the screen.
    var onReady: (() -> Void)?
    /// When set, downloads go straight into this folder (used when the app is being checked).
    var saveInto: URL?

    private let cover = Cover()
    private var home: URL?
    private var loaded = false
    private var retries = 0
    private var awake: NSObjectProtocol?
    private var saved: [ObjectIdentifier: URL] = [:]
    private var lines: [(text: String, bad: Bool)] = []   // waiting to be said once the page is there

    init(offscreen: Bool = false) {
        let config = WKWebViewConfiguration()
        config.preferences.isElementFullscreenEnabled = true   // the wall display
        if Settings.inspect { config.preferences.setValue(true, forKey: "developerExtrasEnabled") }
        config.applicationNameForUserAgent = "Folio/\(MainWindow.version)"
        if let res = Paths.resources, let js = try? String(contentsOf: res.appendingPathComponent("mac/bridge.js"), encoding: .utf8) {
            config.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }

        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1440, height: 900), configuration: config)
        web.allowsBackForwardNavigationGestures = false
        web.allowsMagnification = false
        web.pageZoom = Settings.zoom
        web.autoresizingMask = [.width, .height]
        if #available(macOS 13.3, *) { web.isInspectable = Settings.inspect }

        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = NSSize(width: min(1480, screen.width * 0.92), height: min(980, screen.height * 0.92))
        window = QuietWindow(contentRect: NSRect(origin: .zero, size: size),
                             styleMask: offscreen ? [.borderless] : [.titled, .closable, .miniaturizable, .resizable],
                             backing: .buffered, defer: false)
        super.init()

        web.configuration.userContentController.add(Relay(self), name: "folio")
        web.navigationDelegate = self
        web.uiDelegate = self

        window.title = "Folio"
        window.titleVisibility = .hidden            // the page carries its own name
        window.titlebarAppearsTransparent = true    // so the frame takes the page's colour
        window.backgroundColor = Cover.paper
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.collectionBehavior = [.fullScreenPrimary]
        window.minSize = NSSize(width: 380, height: 480)
        window.delegate = self

        let content = NSView(frame: NSRect(origin: .zero, size: size))
        web.frame = content.bounds
        cover.frame = content.bounds
        cover.autoresizingMask = [.width, .height]
        content.addSubview(web)
        content.addSubview(cover)
        window.contentView = content
        web.underPageBackgroundColor = Cover.paper

        if offscreen {
            window.setFrameOrigin(NSPoint(x: -30000, y: -30000))
            // Kept off the screen, the page would be treated as hidden and stop drawing.
            let quiet = Selector(("_setWindowOcclusionDetectionEnabled:"))
            if web.responds(to: quiet) { web.perform(quiet, with: nil) }
        } else {
            window.center()
            window.setFrameAutosaveName("Folio")
        }
    }

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(web)
    }

    // MARK: - Words from the app

    /// Words on the waiting screen, before the server is started.
    func waiting(_ what: String) {
        cover.wait(what)
        cover.isHidden = false
        cover.alphaValue = 1
    }

    /// A line said the way the page says things (its own small message at the bottom), now or as soon as the page is there.
    func say(_ text: String, bad: Bool = false) {
        if loaded { speak(text, bad) } else { lines.append((text, bad)) }
    }

    private func speak(_ text: String, _ bad: Bool) {
        guard let data = try? JSONSerialization.data(withJSONObject: [text]), let list = String(data: data, encoding: .utf8) else { return }
        web.evaluateJavaScript("typeof toast === 'function' && toast(\(list)[0], \(bad))", completionHandler: nil)
    }

    /// Loads the page afresh because its data changed underneath it. A form that is open in the page is left alone:
    /// the page picks the new figures up by itself a little later.
    func refresh(saying text: String?) {
        guard loaded else {
            if let text { lines.append((text, false)) }
            return
        }
        web.evaluateJavaScript("!!document.querySelector('dialog[open]')") { [weak self] open, _ in
            guard let self else { return }
            if (open as? Bool) == true {
                if let text { self.speak(text, false) }
            } else {
                if let text { self.lines.append((text, false)) }
                self.web.reload()
            }
        }
    }

    // MARK: - What the server is doing

    func follow(_ state: FolioServer.State, retry: @escaping () -> Void) {
        switch state {
        case .idle:
            break
        case .starting(let what):
            cover.wait(what)
            cover.isHidden = false
            cover.alphaValue = 1
        case .running(let url):
            if loaded, home == url {
                web.reload()   // the server came back at the same address
            } else {
                home = url
                retries = 0
                web.load(URLRequest(url: url))
            }
        case .failed(let why):
            loaded = false
            cover.fail(why, retry: retry)
            cover.isHidden = false
            cover.alphaValue = 1
        }
    }

    private func uncover() {
        guard !cover.isHidden else { return }
        NSAnimationContext.runAnimationGroup({ c in
            c.duration = 0.25
            cover.animator().alphaValue = 0
        }, completionHandler: { [weak self] in self?.cover.isHidden = true })
        window.makeFirstResponder(web)
    }

    // MARK: - Menu commands

    func open(_ view: String) {
        let name = view.replacingOccurrences(of: "\"", with: "")
        web.evaluateJavaScript("document.querySelector('#views button[data-view=\"\(name)\"]')?.click()", completionHandler: nil)
    }

    /// Opens one of the inbox's notes ("#/inbox/<id>"): the page acts on it as if it were clicked in the inbox.
    func openNote(_ link: String) {
        guard Notifier.isNote(link) else { return }
        web.evaluateJavaScript("location.hash = '\(link)'", completionHandler: nil)
    }

    func openSettings() {
        web.evaluateJavaScript("typeof toggleLook === 'function' && toggleLook(true)", completionHandler: nil)
    }

    func reload() {
        if loaded { web.reload() } else if let home { web.load(URLRequest(url: home)) }
    }

    func zoom(_ step: Int) {
        let sizes: [Double] = [0.5, 0.67, 0.75, 0.8, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3]
        let now = sizes.enumerated().min { abs($0.element - web.pageZoom) < abs($1.element - web.pageZoom) }!.offset
        let z = step == 0 ? 1 : sizes[max(0, min(sizes.count - 1, now + step))]
        web.pageZoom = z
        Settings.zoom = z
    }

    // MARK: - Messages from the page (Support/bridge.js)

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let name = body["name"] as? String else { return }
        switch name {
        case "ready":
            loaded = true
            retries = 0
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                self?.uncover()
                self?.onReady?()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
                guard let self else { return }
                for line in self.lines { self.speak(line.text, line.bad) }
                self.lines.removeAll()
            }
        case "look":
            look(paper: body["paper"] as? String ?? "", chosen: body["chosen"] as? String ?? "")
        case "pages":
            let list = (body["list"] as? [[String: Any]] ?? []).compactMap { p -> Page? in
                guard let v = p["view"] as? String, let n = p["name"] as? String, !v.isEmpty, !n.isEmpty else { return nil }
                return Page(view: v, name: n, hint: p["hint"] as? String ?? "")
            }
            onPages?(list, body["open"] as? String ?? "")
        case "view":
            onPages?([], body["open"] as? String ?? "")
        case "wall":
            keepAwake(body["on"] as? Bool ?? false)
        case "error":
            let text = [body["text"] as? String, body["at"] as? String].compactMap { $0 }.joined(separator: " at ")
            Log.shared.write(text, from: "page")
            onError?(text)
        default:
            break
        }
    }

    /// The frame takes the page's background, and its buttons the page's light or dark side.
    /// While the page follows the system the window does too, so the page keeps hearing about changes.
    private func look(paper: String, chosen: String) {
        if let c = NSColor(css: paper) {
            window.backgroundColor = c
            web.underPageBackgroundColor = c
        }
        let wanted: NSAppearance? = chosen == "dark" ? NSAppearance(named: .darkAqua) : chosen == "light" ? NSAppearance(named: .aqua) : nil
        if window.appearance?.name != wanted?.name { window.appearance = wanted }
    }

    private func keepAwake(_ on: Bool) {
        if on, awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: [.idleDisplaySleepDisabled, .userInitiated], reason: "Folio's wall display is showing")
        } else if !on, let a = awake {
            ProcessInfo.processInfo.endActivity(a)
            awake = nil
        }
    }

    // MARK: - Where links lead

    private func isFolio(_ url: URL) -> Bool {
        guard let home else { return false }
        return url.scheme == home.scheme && url.host == home.host && url.port == home.port
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { return decisionHandler(.cancel) }
        if action.shouldPerformDownload { return decisionHandler(.download) }   // the picture, the exports
        if isFolio(url) || ["about", "blob", "data"].contains(url.scheme ?? "") { return decisionHandler(.allow) }
        if action.targetFrame?.isMainFrame ?? true {   // anything else belongs in the browser: news, a company's site
            NSWorkspace.shared.open(url)
            return decisionHandler(.cancel)
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let disposition = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition") ?? ""
        decisionHandler(disposition.lowercased().hasPrefix("attachment") || !response.canShowMIMEType ? .download : .allow)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url, !isFolio(url) { NSWorkspace.shared.open(url) }
        else if let url = action.request.url { webView.load(URLRequest(url: url)) }
        return nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let e = error as NSError
        if e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled { return }
        if e.domain == "WebKitErrorDomain" && e.code == 102 { return }   // became a download
        // The server answered a moment ago; give it a few more tries before saying so.
        guard let home, retries < 20 else { return }
        retries += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.web.load(URLRequest(url: home)) }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        Log.shared.write("The page's process ended; loading it again.")
        reload()
    }

    // MARK: - Saving what the page offers (the picture, the CSV and JSON exports)

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
                  completionHandler: @escaping (URL?) -> Void) {
        let files = FileManager.default
        if let saveInto {
            let to = saveInto.appendingPathComponent(suggestedFilename)
            try? files.removeItem(at: to)
            saved[ObjectIdentifier(download)] = to
            return completionHandler(to)
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedFilename
        panel.directoryURL = files.urls(for: .downloadsDirectory, in: .userDomainMask).first
        panel.canCreateDirectories = true
        panel.beginSheetModal(for: window) { [weak self] answer in
            guard answer == .OK, let to = panel.url else { return completionHandler(nil) }
            try? files.removeItem(at: to)   // the panel has already asked about replacing it
            self?.saved[ObjectIdentifier(download)] = to
            completionHandler(to)
        }
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let to = saved.removeValue(forKey: ObjectIdentifier(download)) else { return }
        // Makes the Downloads folder in the Dock take notice, as it does for a browser's download.
        DistributedNotificationCenter.default().post(name: Notification.Name("com.apple.DownloadFileFinished"), object: to.path)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        saved.removeValue(forKey: ObjectIdentifier(download))
        let e = error as NSError
        if e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled { return }
        Log.shared.write("Saving failed: \(error.localizedDescription)")
        let alert = NSAlert()
        alert.messageText = "The file could not be saved"
        alert.informativeText = error.localizedDescription
        alert.beginSheetModal(for: window)
    }

    // MARK: - Panels the page asks for

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = false
        panel.beginSheetModal(for: window) { answer in completionHandler(answer == .OK ? panel.urls : nil) }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.beginSheetModal(for: window) { _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { completionHandler($0 == .alertFirstButtonReturn) }
    }

    // MARK: - The window

    func windowWillClose(_ notification: Notification) {
        keepAwake(false)
    }
}

/// Folio's page takes plain keys (O for the Overview, J for the Journey …) without marking them as used, so each
/// would come back to the window as a key nobody wanted, which a Mac answers with its alert sound. Not here.
final class QuietWindow: NSWindow {
    override func noResponder(for eventSelector: Selector) {
        if eventSelector == #selector(keyDown(with:)) { return }
        super.noResponder(for: eventSelector)
    }

    // A window without a title bar (the one kept off the screen while the app is checked) may still be the key window.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// WebKit keeps whatever receives the page's messages alive; this keeps that from being the window itself.
private final class Relay: NSObject, WKScriptMessageHandler {
    weak var to: MainWindow?
    init(_ to: MainWindow) { self.to = to }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        to?.userContentController(controller, didReceive: message)
    }
}

/// What the window shows until the page is there: Folio's mark while the server starts, or why it could not.
final class Cover: NSView {
    /// The page's background in its dark and its light theme, before the page can say which it is using.
    static let paper = NSColor(name: nil) { look in
        look.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0x0c / 255, green: 0x0f / 255, blue: 0x14 / 255, alpha: 1)
            : NSColor(srgbRed: 0xf1 / 255, green: 0xf1 / 255, blue: 0xee / 255, alpha: 1)
    }

    private let mark = NSImageView()
    private let spinner = NSProgressIndicator()
    private let line = NSTextField(wrappingLabelWithString: "")
    private let again = NSButton(title: "Try Again", target: nil, action: nil)
    private let log = NSButton(title: "Show Log", target: nil, action: nil)
    private var retry: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true

        mark.image = NSApp.applicationIconImage
        mark.imageScaling = .scaleProportionallyUpOrDown
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        line.alignment = .center
        line.textColor = .secondaryLabelColor
        line.font = .systemFont(ofSize: 13)
        line.isSelectable = true
        line.maximumNumberOfLines = 14
        again.bezelStyle = .rounded
        again.keyEquivalent = "\r"
        again.target = self
        again.action = #selector(tryAgain)
        log.bezelStyle = .rounded
        log.target = self
        log.action = #selector(showLog)

        let buttons = NSStackView(views: [log, again])
        buttons.spacing = 10
        let stack = NSStackView(views: [mark, spinner, line, buttons])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 14
        stack.setCustomSpacing(18, after: mark)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            mark.widthAnchor.constraint(equalToConstant: 84),
            mark.heightAnchor.constraint(equalToConstant: 84),
            line.widthAnchor.constraint(lessThanOrEqualToConstant: 560),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -10),
            stack.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -48),
        ])
        wait("Starting")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = Cover.paper.cgColor
    }

    // Clicks stop here while the cover is up.
    override func mouseDown(with event: NSEvent) {}

    func wait(_ what: String) {
        line.stringValue = what + "…"
        line.font = .systemFont(ofSize: 13)
        line.alignment = .center
        spinner.startAnimation(nil)
        spinner.isHidden = false
        again.isHidden = true
        log.isHidden = true
    }

    func fail(_ why: String, retry: @escaping () -> Void) {
        self.retry = retry
        line.stringValue = why
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        again.isHidden = false
        log.isHidden = false
    }

    @objc private func tryAgain() { retry?() }

    @objc private func showLog() { NSWorkspace.shared.open(Paths.log) }
}

extension NSColor {
    /// A colour as a page reports it: "rgb(12, 15, 20)", "rgba(…)" or "color(srgb 0.05 0.06 0.08)".
    convenience init?(css: String) {
        let numbers = css.replacingOccurrences(of: "srgb", with: "")
            .split(whereSeparator: { !"0123456789.".contains($0) }).compactMap { Double($0) }
        guard numbers.count >= 3 else { return nil }
        let unit = css.hasPrefix("color(") ? 1.0 : 255.0
        let alpha = numbers.count >= 4 ? numbers[3] : 1
        guard alpha > 0.99 else { return nil }
        self.init(srgbRed: numbers[0] / unit, green: numbers[1] / unit, blue: numbers[2] / unit, alpha: 1)
    }
}
