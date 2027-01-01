import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation, NSMenuDelegate {
    /// What a second Folio sends before it steps aside: the one already running should come to the front.
    static let showYourself = Notification.Name("com.spiros.folio.show")

    private let options: Options
    private let server = FolioServer()
    private let notifier = Notifier()
    private let follow = Follow(Settings.follow)
    private let following = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private var clock: Timer?
    private var main: MainWindow!
    private var driver: Driver?
    private let goMenu = NSMenu(title: "Go")
    private var pages: [Page] = []
    private var open = ""
    private var signals: [DispatchSourceSignal] = []

    init(options: Options) {
        self.options = options
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let checking = options.drive != nil
        main = MainWindow(offscreen: checking && !options.visible)
        NSApp.mainMenu = menus()
        main.onPages = { [weak self] list, open in self?.listed(list, open) }

        server.onChange = { [weak self] state in
            guard let self else { return }
            self.main.follow(state) { self.server.start() }
            if case .failed(let why) = state { self.driver?.failed(why) }
        }
        notifier.onOpen = { [weak self] link in
            self?.showMain()
            if let link { self?.main.openNote(link) }  // the note opens as if clicked in the inbox
        }
        notifier.start()

        // Asked to stop from outside (an update being installed, a logout): quit properly, so the server is stopped too.
        for number in [SIGTERM, SIGINT] {
            signal(number, SIG_IGN)
            let s = DispatchSource.makeSignalSource(signal: number, queue: .main)
            s.setEventHandler { NSApp.terminate(nil) }
            s.resume()
            signals.append(s)
        }

        if !checking, let id = Bundle.main.bundleIdentifier {
            DistributedNotificationCenter.default().addObserver(forName: AppDelegate.showYourself, object: id, queue: .main) { [weak self] _ in
                self?.showMain()
            }
        }

        if let steps = options.drive {
            driver = Driver(window: main, steps: steps, out: options.out) { [weak self] status in
                self?.server.stop()
                exit(status)
            }
            driver?.onFetch = { [weak self] done in
                guard let self, self.follow != nil else { return done(["following": false]) }
                self.fetch(asked: true) { out in
                    done(["reached": out.reached, "arrived": out.arrived, "changed": out.changed, "replaced": out.replaced, "trouble": out.trouble ?? ""])
                }
            }
            if options.visible { main.show() } else { main.window.orderFrontRegardless() }
        } else {
            showMain()
        }

        // A Folio that follows another one fetches that one's data first, so the server starts on it.
        if let follow {
            main.waiting("Fetching the ledger from \(follow.name)")
            fetch(opening: true) { [weak self] _ in self?.server.start() }
            // A Folio left open keeps looking, so a trade recorded over there shows up here without anyone asking.
            clock = Timer.scheduledTimer(withTimeInterval: Follow.every, repeats: true) { [weak self] _ in self?.look() }
            clock?.tolerance = Follow.every / 10
        } else {
            server.start()
        }
    }

    // Coming to the front again is a moment to look whether the followed Folio has something new.
    func applicationDidBecomeActive(_ notification: Notification) {
        if driver == nil { look() }
    }

    /// An open window keeps following the ledger even when minimized. Closing it pauses automatic fetches.
    private func look() {
        guard let follow, follow.due, main.window.isVisible || main.window.isMiniaturized else { return }
        fetch()
    }

    func applicationWillTerminate(_ notification: Notification) {
        server.stop()
    }

    // Closing the window leaves Folio running in the Dock, still recording the portfolio's value as the Linux service does.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showMain()
        look()
        return true
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    private func showMain() {
        main.show()
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Following another Folio

    /// Fetches the followed Folio's data and says what came of it. `opening`: the server is not running yet.
    /// `asked`: someone chose Fetch Ledger Now, so being unable to reach the other Folio is said too.
    private func fetch(opening: Bool = false, asked: Bool = false, then: ((Follow.Outcome) -> Void)? = nil) {
        guard let follow else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let out = follow.fetch()
            DispatchQueue.main.async {
                if let trouble = out.trouble, opening || asked {
                    let showing = follow.fetched.map { "Showing its ledger as fetched \($0)." } ?? "Showing the ledger kept on this Mac."
                    self.main.say(out.reached ? trouble : trouble + " " + showing, bad: true)
                }
                if out.replaced > 0 { self.replaced(out, by: follow.name) }
                // The page is loaded afresh only for what someone did in the other Folio (or for entries replaced here).
                // What this Mac's own server had written to is put back quietly; the page never showed it differently.
                let news = out.arrived.contains("portfolio.json") && out.replaced == 0 ? "Ledger updated from \(follow.name)" : nil
                if opening {
                    if let news { self.main.say(news) }
                } else if !out.news.isEmpty || out.replaced > 0 {
                    self.main.refresh(saying: news)
                }
                then?(out)
            }
        }
    }

    /// Entries recorded on this Mac were replaced by the followed ledger: too important for a passing line.
    private func replaced(_ out: Follow.Outcome, by name: String) {
        guard driver == nil else { return }
        let alert = NSAlert()
        alert.messageText = out.replaced == 1 ? "An entry recorded on this Mac was replaced" : "\(out.replaced) entries recorded on this Mac were replaced"
        alert.informativeText = "This Folio follows the one on \(name), so that one's ledger has replaced the ledger here. "
            + "The ledger as it was is kept in the backups folder. Record trades in the Folio on \(name)."
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Show in Finder")
        alert.beginSheetModal(for: main.window) { answer in
            if answer == .alertSecondButtonReturn, let kept = out.kept { NSWorkspace.shared.activateFileViewerSelecting([kept]) }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let follow else { return }
        following.title = "Following \(follow.name)" + (follow.fetched.map { ", fetched \($0)" } ?? ", not fetched yet")
    }

    // MARK: - Menus

    private func menus() -> NSMenu {
        let bar = NSMenu()
        func add(_ menu: NSMenu) { let item = NSMenuItem(); item.submenu = menu; bar.addItem(item) }
        func item(_ title: String, _ action: Selector?, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            return i
        }

        let folio = NSMenu(title: "Folio")
        folio.addItem(item("About Folio", #selector(about)))
        folio.addItem(.separator())
        folio.addItem(item("Settings…", #selector(showSettings), ","))
        folio.addItem(.separator())
        folio.addItem(item("Show Data Folder", #selector(showData)))
        folio.addItem(item("Show Log", #selector(showLog)))
        if follow != nil {
            folio.addItem(.separator())
            following.isEnabled = false
            folio.addItem(following)
            folio.addItem(item("Fetch Ledger Now", #selector(fetchNow)))
            folio.delegate = self
            menuNeedsUpdate(folio)
        }
        folio.addItem(.separator())
        let services = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
        services.submenu = NSMenu(title: "Services")
        NSApp.servicesMenu = services.submenu
        folio.addItem(services)
        folio.addItem(.separator())
        folio.addItem(item("Hide Folio", #selector(NSApplication.hide(_:)), "h"))
        folio.addItem(item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]))
        folio.addItem(item("Show All", #selector(NSApplication.unhideAllApplications(_:))))
        folio.addItem(.separator())
        folio.addItem(item("Quit Folio", #selector(NSApplication.terminate(_:)), "q"))
        add(folio)

        let file = NSMenu(title: "File")
        file.addItem(item("Close Window", #selector(NSWindow.performClose(_:)), "w"))
        add(file)

        let edit = NSMenu(title: "Edit")
        edit.addItem(item("Undo", Selector(("undo:")), "z"))
        edit.addItem(item("Redo", Selector(("redo:")), "z", [.command, .shift]))
        edit.addItem(.separator())
        edit.addItem(item("Cut", #selector(NSText.cut(_:)), "x"))
        edit.addItem(item("Copy", #selector(NSText.copy(_:)), "c"))
        edit.addItem(item("Paste", #selector(NSText.paste(_:)), "v"))
        edit.addItem(item("Select All", #selector(NSText.selectAll(_:)), "a"))
        add(edit)

        let view = NSMenu(title: "View")
        view.addItem(item("Reload", #selector(reload), "r"))
        view.addItem(.separator())
        view.addItem(item("Actual Size", #selector(zoomReset), "0"))
        view.addItem(item("Zoom In", #selector(zoomIn), "+"))
        view.addItem(item("Zoom Out", #selector(zoomOut), "-"))
        view.addItem(.separator())
        view.addItem(item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]))
        add(view)

        goMenu.autoenablesItems = true
        fillGo()
        add(goMenu)

        let window = NSMenu(title: "Window")
        window.addItem(item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"))
        window.addItem(item("Zoom", #selector(NSWindow.performZoom(_:))))
        window.addItem(.separator())
        window.addItem(item("Folio", #selector(showWindow), "0", [.command, .option]))
        NSApp.windowsMenu = window
        add(window)

        let help = NSMenu(title: "Help")
        help.addItem(item("Folio for Mac on GitHub", #selector(openSite)))
        help.addItem(item("Folio on GitHub", #selector(openUpstream)))
        NSApp.helpMenu = help
        add(help)
        return bar
    }

    /// The Go menu lists the pages the page itself lists, so a new Folio page needs nothing changed here.
    private func listed(_ list: [Page], _ now: String) {
        open = now
        if !list.isEmpty, list != pages {
            pages = list
            fillGo()
        }
        for item in goMenu.items where item.action == #selector(goPage(_:)) {
            item.state = (item.representedObject as? String) == open ? .on : .off
        }
    }

    private func fillGo() {
        goMenu.removeAllItems()
        let back = NSMenuItem(title: "Back", action: #selector(goBack), keyEquivalent: "[")
        let forward = NSMenuItem(title: "Forward", action: #selector(goForward), keyEquivalent: "]")
        goMenu.addItem(back)
        goMenu.addItem(forward)
        if pages.isEmpty { return }
        goMenu.addItem(.separator())
        for (n, page) in pages.enumerated() {
            let i = NSMenuItem(title: page.name, action: #selector(goPage(_:)), keyEquivalent: n < 9 ? String(n + 1) : "")
            i.representedObject = page.view
            i.toolTip = page.hint
            goMenu.addItem(i)
        }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(goBack): return main.web.canGoBack
        case #selector(goForward): return main.web.canGoForward
        default: return true
        }
    }

    // MARK: - Commands

    @objc private func about() {
        let words = "Your portfolio, read plainly. The same Folio as on Linux, in a Mac window: its server and its page are the very same files."
        let credits = NSAttributedString(string: words, attributes: [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor,
        ])
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func showSettings() {
        showMain()
        main.openSettings()
    }

    @objc private func showData() {
        let ledger = Settings.ledger
        if FileManager.default.fileExists(atPath: ledger.path) {
            NSWorkspace.shared.activateFileViewerSelecting([ledger])
        } else {
            Paths.make(ledger.deletingLastPathComponent())
            NSWorkspace.shared.open(ledger.deletingLastPathComponent())
        }
    }

    @objc private func showLog() {
        Log.shared.write("Log opened.")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { NSWorkspace.shared.open(Paths.log) }
    }

    @objc private func fetchNow() { fetch(asked: true) }
    @objc private func reload() { main.reload() }
    @objc private func zoomReset() { main.zoom(0) }
    @objc private func zoomIn() { main.zoom(1) }
    @objc private func zoomOut() { main.zoom(-1) }
    @objc private func goBack() { main.web.goBack() }
    @objc private func goForward() { main.web.goForward() }
    @objc private func showWindow() { showMain() }

    @objc private func goPage(_ sender: NSMenuItem) {
        guard let view = sender.representedObject as? String else { return }
        showMain()
        main.open(view)
    }

    @objc private func openSite() { NSWorkspace.shared.open(URL(string: "https://github.com/spirosrap/folio/tree/main/macos")!) }
    @objc private func openUpstream() { NSWorkspace.shared.open(URL(string: "https://github.com/spirosrap/folio")!) }
}
