import AppKit
import WebKit

/// Carries out a list of steps in the page and reports what it finds: how the app is checked without anyone at the screen.
///
///     Folio --drive steps.json --out pictures/
///
/// steps.json is a list; each entry is one of
///     {"size": [1440, 900]}                 the page's size
///     {"key": "j", "with": ["command"]}     a key pressed in the window, as from the keyboard
///     {"js": "return document.title"}       run in the page (may await); the answer is reported
///     {"until": "expression", "for": 20}    wait until it is true, at most that many seconds
///     {"wait": 1.5}                         seconds
///     {"shot": "name.png"}                  a picture of the page, into --out
///     {"frame": "name.png"}                 a picture of the whole window, title bar included (with --visible)
///     {"minimize": true}                    minimize the window, leaving the app running
///     {"window": true}                      report the window's colour, look and zoom, and the Go menu
///     {"fetch": true}                       fetch the followed Folio's data now (as Fetch Ledger Now does) and report
/// Every line it prints is JSON. It ends with {"done": true, "errors": […]} and status 0, or status 1 if a step failed
/// or the page reported an error.
final class Driver {
    private let window: MainWindow
    private let out: URL
    private let finish: (Int32) -> Void
    private var steps: [[String: Any]] = []
    private var errors: [String] = []
    private var started = false

    /// Set by the app: fetches the followed Folio's data and answers with what came of it.
    var onFetch: ((@escaping ([String: Any]) -> Void) -> Void)?

    init(window: MainWindow, steps path: String, out: String?, finish: @escaping (Int32) -> Void) {
        self.window = window
        self.out = URL(fileURLWithPath: out ?? FileManager.default.currentDirectoryPath, isDirectory: true)
        self.finish = finish
        if let data = FileManager.default.contents(atPath: path),
           let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            steps = list
        } else {
            say(["error": "No steps could be read from \(path)"])
            DispatchQueue.main.async { finish(2) }
            return
        }
        Paths.make(self.out)
        window.saveInto = self.out
        window.onError = { [weak self] text in
            self?.errors.append(text)
            self?.say(["page_error": text])
        }
        window.onReady = { [weak self] in
            guard let self, !self.started else { return }
            self.started = true
            Task { @MainActor in await self.run() }
        }
    }

    func failed(_ why: String) {
        say(["error": why])
        finish(1)
    }

    private func say(_ line: [String: Any]) {
        if let d = try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys, .fragmentsAllowed]) {
            FileHandle.standardOutput.write(d + Data("\n".utf8))
        }
    }

    @MainActor
    private func run() async {
        var bad = false
        for (n, step) in steps.enumerated() {
            do {
                if let size = step["size"] as? [Double], size.count == 2 {
                    window.window.setContentSize(NSSize(width: size[0], height: size[1]))
                    try await pause(0.4)
                } else if let key = step["key"] as? String {
                    var flags: NSEvent.ModifierFlags = []
                    for name in step["with"] as? [String] ?? [] {
                        switch name {
                        case "command": flags.insert(.command)
                        case "shift": flags.insert(.shift)
                        case "option": flags.insert(.option)
                        case "control": flags.insert(.control)
                        default: break
                        }
                    }
                    let w = window.window
                    w.makeFirstResponder(window.web)
                    for kind in [NSEvent.EventType.keyDown, .keyUp] {
                        guard let e = NSEvent.keyEvent(with: kind, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: w.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key,
                                                       isARepeat: false, keyCode: Driver.codes[key] ?? 0) else { continue }
                        // A key with ⌘ goes to the menus first, as it does from the keyboard.
                        if kind == .keyDown, flags.contains(.command), NSApp.mainMenu?.performKeyEquivalent(with: e) == true { break }
                        w.sendEvent(e)
                    }
                    try await pause(0.5)
                } else if let js = step["js"] as? String {
                    let value = try await window.web.callAsyncJavaScript(js, arguments: [:], in: nil, contentWorld: .page)
                    say(["step": n, "value": value ?? NSNull()])
                } else if let test = step["until"] as? String {
                    let limit = step["for"] as? Double ?? 20
                    let began = Date()
                    while true {
                        let ok = try await window.web.callAsyncJavaScript("return !!(\(test))", arguments: [:], in: nil, contentWorld: .page) as? Bool ?? false
                        if ok { break }
                        if Date().timeIntervalSince(began) > limit {
                            throw Problem(text: "Still not true after \(Int(limit)) s: \(test)")
                        }
                        try await pause(0.25)
                    }
                    say(["step": n, "after": (Date().timeIntervalSince(began) * 10).rounded() / 10])
                } else if let name = step["frame"] as? String {
                    let w = window.window
                    guard let whole = w.contentView?.superview, let rep = whole.bitmapImageRepForCachingDisplay(in: whole.bounds) else {
                        throw Problem(text: "No window to picture")
                    }
                    w.displayIfNeeded()
                    whole.cacheDisplay(in: whole.bounds, to: rep)
                    let page = try await window.web.takeSnapshot(configuration: nil)
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
                    page.draw(in: window.web.convert(window.web.bounds, to: whole))
                    NSGraphicsContext.restoreGraphicsState()
                    guard let png = rep.representation(using: .png, properties: [:]) else { throw Problem(text: "No picture for \(name)") }
                    try png.write(to: out.appendingPathComponent(name))
                    say(["step": n, "frame": name, "pixels": [rep.pixelsWide, rep.pixelsHigh]])
                } else if step["fetch"] != nil {
                    let came: [String: Any] = await withCheckedContinuation { c in
                        if let onFetch { onFetch { c.resume(returning: $0) } } else { c.resume(returning: [:]) }
                    }
                    say(["step": n, "fetch": came])
                    try await pause(1.5)
                } else if step["minimize"] as? Bool == true {
                    let w = window.window
                    w.styleMask.insert(.miniaturizable)   // the offscreen test window normally has no buttons
                    w.miniaturize(nil)
                    try await pause(0.6)
                    guard w.isMiniaturized else { throw Problem(text: "The window did not minimize") }
                    say(["step": n, "minimized": true])
                } else if step["window"] != nil {
                    let w = window.window
                    let c = w.backgroundColor.usingColorSpace(.sRGB)
                    let go = NSApp.mainMenu?.items.first { $0.submenu?.title == "Go" }?.submenu?.items ?? []
                    say(["step": n, "window": [
                        "paper": c.map { String(format: "#%02x%02x%02x", Int(($0.redComponent * 255).rounded()), Int(($0.greenComponent * 255).rounded()), Int(($0.blueComponent * 255).rounded())) } ?? "",
                        "look": w.appearance?.name.rawValue ?? "the system's",
                        "zoom": window.web.pageZoom,
                        "minimized": w.isMiniaturized,
                        "go": go.filter { !$0.isSeparatorItem }.map { $0.title + ($0.state == .on ? " ✓" : "") },
                    ] as [String: Any]])
                } else if let seconds = step["wait"] as? Double {
                    try await pause(seconds)
                } else if let name = step["shot"] as? String {
                    let image = try await window.web.takeSnapshot(configuration: nil)
                    guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                          let png = rep.representation(using: .png, properties: [:]) else { throw Problem(text: "No picture for \(name)") }
                    try png.write(to: out.appendingPathComponent(name))
                    say(["step": n, "shot": name, "pixels": [rep.pixelsWide, rep.pixelsHigh]])
                }
            } catch {
                bad = true
                say(["step": n, "error": (error as? Problem)?.text ?? String(describing: error)])
            }
        }
        say(["done": true, "errors": errors])
        finish(bad || !errors.isEmpty ? 1 : 0)
    }

    /// The keyboard's own numbers for the keys the checks press.
    private static let codes: [String: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
        "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "o": 31, "u": 32, "i": 34, "p": 35,
        "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, "/": 44, "\u{1b}": 53,
    ]

    private func pause(_ seconds: Double) async throws {
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    private struct Problem: Error {
        var text: String
    }
}
