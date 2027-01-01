import Foundation

/// What the app was started with. Only `--drive` exists, and it is for checking the app, not for using it.
struct Options {
    var drive: String?     // a file of steps to carry out in the page (see Tests/)
    var out: String?       // where pictures taken along the way go
    var visible = false    // carry the steps out in the normal window instead of one kept off the screen

    init(arguments: [String]) {
        var rest = arguments.dropFirst().makeIterator()
        while let a = rest.next() {
            switch a {
            case "--drive": drive = rest.next()
            case "--out": out = rest.next()
            case "--visible": visible = true
            default: break
            }
        }
    }
}

/// The few things that can be set, all with `defaults write com.spiros.folio <key> <value>`.
/// A FOLIO_… variable in the environment wins over the stored value, as it does for server.py on Linux.
enum Settings {
    private static let store = UserDefaults.standard
    private static let env = ProcessInfo.processInfo.environment

    /// The port Folio's server listens on.
    static var port: Int {
        if let p = env["FOLIO_PORT"].flatMap({ Int($0) }) { return p }
        let p = store.integer(forKey: "port")
        return (1024...65535).contains(p) ? p : 8791
    }

    /// Who may reach the server: this Mac only, unless set to 0.0.0.0 (then any computer that can reach this one).
    static var host: String {
        env["FOLIO_HOST"] ?? store.string(forKey: "host") ?? "127.0.0.1"
    }

    /// The ledger. The rest of Folio's files live beside it.
    static var ledger: URL {
        if let p = env["FOLIO_DATA"] ?? store.string(forKey: "data") {
            return URL(fileURLWithPath: (p as NSString).expandingTildeInPath)
        }
        return Paths.support.appendingPathComponent("portfolio.json")
    }

    /// Another Folio's data folder that this one keeps a copy of: "computer:folder" (reached over SSH) or a folder on this Mac.
    static var follow: String? {
        // A ledger named in the environment is another Folio (a check, a second portfolio). What the stored setting
        // follows is meant for this Mac's own ledger and must not replace that one; only FOLIO_FOLLOW speaks for it.
        let stored = env["FOLIO_DATA"] == nil ? store.string(forKey: "follow") : nil
        let s = (env["FOLIO_FOLLOW"] ?? stored ?? "").trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? nil : s
    }

    /// The Folio whose phones and other devices this one pairs: the computer it follows over SSH, at its port
    /// (`follow_port`, 8791 unless set). Pairing there means a phone opens the ledger trades are recorded in.
    static var pairVia: String? {
        if let v = env["FOLIO_PAIR_VIA"] { return v.isEmpty ? nil : v }
        guard let f = follow, !(f.hasPrefix("/") || f.hasPrefix("~") || f.hasPrefix(".")), let colon = f.firstIndex(of: ":") else { return nil }
        let p = store.integer(forKey: "follow_port")
        return String(f[..<colon]) + ":" + String((1024...65535).contains(p) ? p : 8791)
    }

    /// A particular Python to run the server with, when the newest one found is not the one wanted.
    static var python: String? {
        (env["FOLIO_PYTHON"] ?? store.string(forKey: "python")).map { ($0 as NSString).expandingTildeInPath }
    }

    /// The Claude Code command and the model Folio's server asks, when not the ones it would pick itself.
    static var claude: String? { env["FOLIO_CLAUDE"] ?? store.string(forKey: "claude") }
    static var model: String? { env["FOLIO_CLAUDE_MODEL"] ?? store.string(forKey: "model") }

    /// The size the page is shown at (1 = as written).
    static var zoom: Double {
        get { let z = store.double(forKey: "zoom"); return z >= 0.5 && z <= 3 ? z : 1 }
        set { store.set(newValue, forKey: "zoom") }
    }

    /// Lets Safari's Web Inspector look into the page.
    static var inspect: Bool { store.bool(forKey: "inspect") }
}

enum Paths {
    private static let files = FileManager.default
    private static let library = files.urls(for: .libraryDirectory, in: .userDomainMask)[0]

    static let support = library.appendingPathComponent("Application Support/Folio", isDirectory: true)
    static let logs = library.appendingPathComponent("Logs/Folio", isDirectory: true)
    static let log = logs.appendingPathComponent("folio.log")
    /// Where the stand-in for notify-send leaves what the server wants announced.
    static let notices = library.appendingPathComponent("Caches/com.spiros.folio/notices", isDirectory: true)

    /// Folio's own files and the Mac-side ones, inside the app (or wherever FOLIO_RESOURCES says, when run from a build folder).
    static var resources: URL? {
        if let p = ProcessInfo.processInfo.environment["FOLIO_RESOURCES"] { return URL(fileURLWithPath: p, isDirectory: true) }
        return Bundle.main.resourceURL
    }

    static func make(_ dir: URL) {
        try? files.createDirectory(at: dir, withIntermediateDirectories: true)
    }
}

/// Runs a small command and waits for what it prints, giving up after `timeout`.
enum Shell {
    struct Result {
        var status: Int32
        var out: String
    }

    /// With `errors`, what the command prints about going wrong is part of `out`.
    static func run(_ exe: String, _ args: [String], timeout: TimeInterval = 10, errors: Bool = false) -> Result {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = errors ? pipe : FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return Result(status: -1, out: "") }

        let read = DispatchSemaphore(value: 0)
        let box = Box()
        DispatchQueue.global(qos: .userInitiated).async {
            box.set(pipe.fileHandleForReading.readDataToEndOfFile())
            read.signal()
        }
        if read.wait(timeout: .now() + timeout) == .timedOut {
            kill(p.processIdentifier, SIGKILL)
            _ = read.wait(timeout: .now() + 1)
            return Result(status: -1, out: String(decoding: box.get(), as: UTF8.self))
        }
        p.waitUntilExit()
        return Result(status: p.terminationStatus, out: String(decoding: box.get(), as: UTF8.self))
    }

    private final class Box: @unchecked Sendable {
        private var data = Data()
        private let lock = NSLock()
        func set(_ d: Data) { lock.lock(); data = d; lock.unlock() }
        func get() -> Data { lock.lock(); defer { lock.unlock() }; return data }
    }
}

/// The app's own log: what the server prints, and what goes wrong in the page.
final class Log: @unchecked Sendable {
    static let shared = Log()
    private let queue = DispatchQueue(label: "folio.log")
    private var handle: FileHandle?
    private let stamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    func write(_ text: String, from: String = "app") {
        let now = Date()
        queue.async {
            self.open()
            let lines = text.split(whereSeparator: \.isNewline).map { "\(self.stamp.string(from: now)) \(from): \($0)\n" }.joined()
            if let d = lines.data(using: .utf8) { try? self.handle?.write(contentsOf: d) }
        }
    }

    /// The last lines, for the screen shown when the server cannot start.
    func tail(_ count: Int = 12) -> String {
        queue.sync {
            guard let text = try? String(contentsOf: Paths.log, encoding: .utf8) else { return "" }
            return text.split(whereSeparator: \.isNewline).suffix(count).joined(separator: "\n")
        }
    }

    private func open() {
        let files = FileManager.default
        if let size = (try? files.attributesOfItem(atPath: Paths.log.path))?[.size] as? Int, size > 1_000_000 {
            try? handle?.close()
            handle = nil
            let old = Paths.logs.appendingPathComponent("folio.previous.log")
            try? files.removeItem(at: old)
            try? files.moveItem(at: Paths.log, to: old)
        }
        guard handle == nil else { return }
        Paths.make(Paths.logs)
        if !files.fileExists(atPath: Paths.log.path) { _ = files.createFile(atPath: Paths.log.path, contents: nil) }
        handle = try? FileHandle(forWritingTo: Paths.log)
        _ = try? handle?.seekToEnd()
    }
}
