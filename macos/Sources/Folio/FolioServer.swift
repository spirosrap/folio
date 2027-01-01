import Foundation

/// Folio's own server (server.py at the top of the repository, the file the Linux version runs), kept running as a child of the app.
final class FolioServer: @unchecked Sendable {
    enum State: Equatable {
        case idle
        case starting(String)   // what is happening, for the waiting screen
        case running(URL)       // the address the page is at
        case failed(String)     // why, in words for the screen
    }

    /// Called on the main thread whenever the state changes.
    var onChange: ((State) -> Void)?

    private let queue = DispatchQueue(label: "folio.server")   // starting and restarting happen here, one at a time
    private let lock = NSLock()                                 // guards the two below, which quitting reads from the main thread
    private var process: Process?
    private var stopping = false
    private var startedAt = Date.distantPast
    private var restarts = 0
    private var state: State = .idle {
        didSet {
            let s = state
            DispatchQueue.main.async { self.onChange?(s) }
        }
    }

    func start() {
        queue.async {
            guard self.current() == nil else { return }
            self.restarts = 0
            self.launch()
        }
    }

    /// Stops the server and waits (briefly) until it is gone. Safe to call when the app quits.
    func stop() {
        lock.lock()
        stopping = true
        let p = process
        lock.unlock()
        guard let p, p.isRunning else { return }
        p.terminate()
        let until = Date().addingTimeInterval(2)
        while p.isRunning && Date() < until { usleep(20_000) }
        if p.isRunning { kill(p.processIdentifier, SIGKILL) }
    }

    private func current() -> Process? {
        lock.lock(); defer { lock.unlock() }
        return process
    }

    private func asked() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return stopping
    }

    // MARK: - Starting

    private func launch() {
        lock.lock(); stopping = false; lock.unlock()
        state = .starting("Starting")

        guard let resources = Paths.resources,
              FileManager.default.fileExists(atPath: resources.appendingPathComponent("folio/server.py").path) else {
            return fail("Folio's own files are missing from the app. Installing it again will put them back.")
        }
        let server = resources.appendingPathComponent("folio/server.py")
        let launcher = resources.appendingPathComponent("mac/launch.py")

        let path = Tools.searchPath()
        guard let python = Tools.python(in: path) else {
            return fail("Folio needs Python 3.9 or newer, and found none on this Mac.\n\nApple's command line tools include it: run  xcode-select --install  in Terminal, then open Folio again. Homebrew's Python works too.")
        }

        let host = Settings.host
        guard let port = Port.settle(Settings.port, host: host) else {
            return fail("Port \(Settings.port) and the ones after it are taken by other programs.\n\nPick another with:  defaults write com.spiros.folio port 8800")
        }

        let ledger = Settings.ledger
        Paths.make(ledger.deletingLastPathComponent())
        Paths.make(Paths.notices)

        var env = ProcessInfo.processInfo.environment
        env["PATH"] = ([resources.appendingPathComponent("mac/bin").path] + path).joined(separator: ":")
        env["FOLIO_DATA"] = ledger.path
        env["FOLIO_PORT"] = String(port)
        env["FOLIO_HOST"] = host
        env["FOLIO_NOTICES"] = Paths.notices.path
        if let via = Settings.pairVia { env["FOLIO_PAIR_VIA"] = via }
        if let claude = Settings.claude { env["FOLIO_CLAUDE"] = claude }
        if let model = Settings.model { env["FOLIO_CLAUDE_MODEL"] = model }
        env["PYTHONUNBUFFERED"] = "1"
        env["PYTHONDONTWRITEBYTECODE"] = "1"   // nothing may be written inside the app
        if env["SSL_CERT_FILE"] == nil, FileManager.default.fileExists(atPath: "/etc/ssl/cert.pem") {
            env["SSL_CERT_FILE"] = "/etc/ssl/cert.pem"   // a Python from python.org brings no certificates of its own
        }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: python.path)
        p.arguments = [launcher.path, server.path]
        p.environment = env
        p.currentDirectoryURL = ledger.deletingLastPathComponent()
        p.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; return }
            Log.shared.write(String(decoding: d, as: UTF8.self), from: "server")
        }
        p.terminationHandler = { [weak self] done in
            self?.queue.async { self?.ended(done) }
        }

        Log.shared.write("Starting the server with Python \(python.version) (\(python.path)) on \(host):\(port), ledger \(ledger.path)")
        do { try p.run() } catch {
            return fail("Python could not be started (\(error.localizedDescription)).")
        }
        lock.lock(); process = p; lock.unlock()
        startedAt = Date()

        // The page is asked for only once the server answers.
        let until = Date().addingTimeInterval(60)
        while Date() < until {
            if asked() || !p.isRunning { return }   // ended() says why
            if Port.answers(port) {
                state = .running(URL(string: "http://127.0.0.1:\(port)/")!)
                return
            }
            usleep(80_000)
        }
        fail("Folio's server did not answer within a minute.")
        lock.lock(); stopping = true; lock.unlock()
        p.terminate()
    }

    private func ended(_ p: Process) {
        lock.lock()
        let mine = process === p, wanted = stopping
        if mine { process = nil }
        lock.unlock()
        guard mine else { return }
        if wanted {
            if case .failed = state {} else { state = .idle }
            return
        }
        Log.shared.write("The server stopped by itself (status \(p.terminationStatus)).")
        // Once it has been running, start it again by itself; a server that cannot start is not retried for ever.
        if Date().timeIntervalSince(startedAt) > 20, restarts < 3 {
            restarts += 1
            launch()
        } else {
            usleep(150_000)   // let its last words reach the log
            let last = Log.shared.tail(8)
            fail("Folio's server stopped." + (last.isEmpty ? "" : "\n\n" + last))
        }
    }

    private func fail(_ why: String) {
        Log.shared.write(why)
        state = .failed(why)
    }
}

/// Looks for the programs Folio's server needs on this Mac.
enum Tools {
    struct Python {
        var path: String
        var version: String
        var rank: Int
    }

    /// The folders to look for programs in. An app opened from the Dock is only given the system's own folders,
    /// so the login shell is asked for the full list (Homebrew, mise, a Claude Code installed with npm …).
    static func searchPath() -> [String] {
        let home = NSHomeDirectory()
        var dirs: [String] = []
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        if ["zsh", "bash", "sh", "ksh"].contains((shell as NSString).lastPathComponent) {
            let out = Shell.run(shell, ["-ilc", "printf '\\n<folio>%s</folio>\\n' \"$PATH\""], timeout: 6).out
            if let a = out.range(of: "<folio>"), let b = out.range(of: "</folio>", range: a.upperBound..<out.endIndex) {
                dirs += out[a.upperBound..<b.lowerBound].split(separator: ":").map(String.init)
            }
        }
        dirs += (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        dirs += ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        var seen = Set<String>()
        return dirs.filter { $0.hasPrefix("/") && seen.insert($0).inserted }
    }

    /// The Python to run the server with: the one set by hand, else the newest Python 3 found.
    static func python(in path: [String]) -> Python? {
        if let chosen = Settings.python, let p = probe(chosen) { return p }

        var candidates = path.map { $0 + "/python3" }
        candidates.append("/Library/Frameworks/Python.framework/Versions/Current/bin/python3")
        // Without Apple's developer tools, /usr/bin/python3 only puts up an offer to install them.
        let tools = Shell.run("/usr/bin/xcode-select", ["-p"], timeout: 5).status == 0
        var seen = Set<String>()
        var best: Python?
        for c in candidates {
            if c == "/usr/bin/python3" && !tools { continue }
            let real = URL(fileURLWithPath: c).resolvingSymlinksInPath().path
            guard seen.insert(real).inserted, let p = probe(c) else { continue }
            if best == nil || p.rank > best!.rank { best = p }
        }
        return best
    }

    private static func probe(_ path: String) -> Python? {
        guard FileManager.default.isExecutableFile(atPath: path) else { return nil }
        let r = Shell.run(path, ["-c", "import sys, ssl; print('%d.%d.%d' % sys.version_info[:3])"], timeout: 10)
        let parts = r.out.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".").compactMap { Int($0) }
        guard r.status == 0, parts.count == 3, parts[0] == 3, parts[1] >= 9 else { return nil }
        return Python(path: path, version: "\(parts[0]).\(parts[1]).\(parts[2])", rank: parts[1] * 1000 + parts[2])
    }
}

enum Port {
    /// The port to use: the wanted one, or the next free one after it when another program holds it.
    /// A Folio that was force-quit a moment ago gives its port back within a couple of seconds, so that is waited for first.
    static func settle(_ wanted: Int, host: String) -> Int? {
        let until = Date().addingTimeInterval(3)
        while Date() < until {
            if free(wanted, host) { return wanted }
            usleep(200_000)
        }
        return ((wanted + 1)...(wanted + 20)).first { free($0, host) }
    }

    /// Whether something answers on this Mac at that port.
    static func answers(_ port: Int) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var addr = address(port, "127.0.0.1")
        return withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0 }
        }
    }

    private static func free(_ port: Int, _ host: String) -> Bool {
        if answers(port) { return false }
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var yes: Int32 = 1   // as Python's server asks for it: a port just given back counts as free
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var addr = address(port, host)
        return withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0 }
        }
    }

    private static func address(_ port: Int, _ host: String) -> sockaddr_in {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(port).bigEndian
        addr.sin_addr.s_addr = inet_addr(host)
        return addr
    }
}
