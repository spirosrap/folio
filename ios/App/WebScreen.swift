import SwiftUI
import WebKit

/// Folio's own page, with this phone's secret in its cookie.
struct WebScreen: UIViewRepresentable {
    let pairing: Pairing
    let load: Int
    let note: (seq: Int, link: String)?
    let onUnpaired: () -> Void
    let onUnreachable: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.applicationNameForUserAgent = "Mobile/15E148 FolioiOS"  // so the page knows it is in the app
        let web = WKWebView(frame: .zero, configuration: config)
        let bg = UIColor(red: 0x0c / 255, green: 0x0f / 255, blue: 0x14 / 255, alpha: 1)
        web.isOpaque = false
        web.backgroundColor = bg
        web.scrollView.backgroundColor = bg
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.navigationDelegate = context.coordinator
        web.uiDelegate = context.coordinator
        let refresh = UIRefreshControl()
        refresh.addTarget(context.coordinator, action: #selector(Coordinator.pulled(_:)), for: .valueChanged)
        web.scrollView.refreshControl = refresh
        context.coordinator.web = web
        context.coordinator.watch(web)
        context.coordinator.start(web)
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        let c = context.coordinator
        c.parent = self
        if c.loaded != load { c.start(web) }
        if let note, note.seq != c.noted, Inbox.isLink(note.link) {
            c.noted = note.seq
            if !web.isLoading, web.url?.host == pairing.base.host {
                web.evaluateJavaScript("location.hash = '\(note.link)'")  // the page opens the note itself
            } else {
                c.start(web, at: note.link)
            }
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: WebScreen
        var loaded = -1
        var noted = 0
        weak var web: WKWebView?
        private var timer: Timer?
        private var titleWatch: NSKeyValueObservation?
        private var gone = false

        init(_ parent: WebScreen) { self.parent = parent }

        /// Puts the secret in the page's cookie store, then loads Folio (at a note's link, if given). Gives up after 20 seconds.
        func start(_ web: WKWebView, at link: String? = nil) {
            loaded = parent.load
            gone = false
            let p = parent.pairing
            let cookie = HTTPCookie(properties: [.name: p.cookie, .value: p.token, .domain: p.host, .path: "/",
                                                 .expires: Date().addingTimeInterval(400 * 86400)])
            let go = { [weak self, weak web] in
                guard let self, let web else { return }
                let url = link.flatMap { URL(string: p.base.absoluteString + "/" + $0) } ?? p.base
                web.load(URLRequest(url: url, timeoutInterval: 20))
                self.timer?.invalidate()
                self.timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: false) { [weak self, weak web] _ in
                    guard let self, let web, web.isLoading else { return }
                    web.stopLoading()
                    self.parent.onUnreachable()
                }
            }
            if let cookie {
                web.configuration.websiteDataStore.httpCookieStore.setCookie(cookie) { go() }
            } else {
                go()
            }
        }

        /// The page goes back to pairing by itself when this phone is removed or unpairs: its title says so.
        func watch(_ web: WKWebView) {
            titleWatch = web.observe(\.title, options: [.new]) { [weak self] web, _ in
                DispatchQueue.main.async { self?.check(web.title) }
            }
        }

        private func check(_ title: String?) {
            guard !gone, let t = title, t.hasPrefix("Folio · Pair") else { return }
            gone = true
            parent.onUnpaired()
        }

        @objc func pulled(_ control: UIRefreshControl) {
            web?.reload()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { control.endRefreshing() }
        }

        func webView(_ web: WKWebView, didFinish navigation: WKNavigation!) {
            timer?.invalidate()
            check(web.title)
        }

        func webView(_ web: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            failed(error)
        }

        func webView(_ web: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            failed(error)
        }

        private func failed(_ error: Error) {
            let e = error as NSError
            if e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled { return }
            if e.domain == "WebKitErrorDomain" && e.code == 102 { return }  // a download or a link handed elsewhere
            timer?.invalidate()
            parent.onUnreachable()
        }

        /// Links to other sites open in Safari; Folio's own pages stay here.
        func webView(_ web: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url else { return decisionHandler(.allow) }
            if (url.scheme == "http" || url.scheme == "https") && url.host != parent.pairing.base.host {
                UIApplication.shared.open(url)
                return decisionHandler(.cancel)
            }
            if action.shouldPerformDownload { return decisionHandler(.cancel) }
            decisionHandler(.allow)
        }

        func webView(_ web: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url { UIApplication.shared.open(url) }
            return nil
        }
    }
}
