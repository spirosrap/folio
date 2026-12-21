import SwiftUI
import WebKit

/// Folio's own page, with this phone's secret in its cookie.
struct WebScreen: UIViewRepresentable {
    let pairing: Pairing
    let load: Int
    let onUnpaired: () -> Void
    let onUnreachable: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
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
        context.coordinator.parent = self
        if context.coordinator.loaded != load { context.coordinator.start(web) }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: WebScreen
        var loaded = -1
        weak var web: WKWebView?
        private var timer: Timer?
        private var titleWatch: NSKeyValueObservation?
        private var gone = false

        init(_ parent: WebScreen) { self.parent = parent }

        /// Puts the secret in the page's cookie store, then loads Folio. Gives up after 20 seconds.
        func start(_ web: WKWebView) {
            loaded = parent.load
            gone = false
            let p = parent.pairing
            let cookie = HTTPCookie(properties: [.name: p.cookie, .value: p.token, .domain: p.host, .path: "/",
                                                 .expires: Date().addingTimeInterval(400 * 86400)])
            let go = { [weak self, weak web] in
                guard let self, let web else { return }
                web.load(URLRequest(url: p.base, timeoutInterval: 20))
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
