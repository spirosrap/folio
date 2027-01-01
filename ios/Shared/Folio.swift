import Foundation
import Security
import SwiftUI

/// Where this phone's Folio is, and the secret it was given when it was paired.
struct Pairing: Codable, Equatable {
    var base: URL
    var token: String
    var cookie: String

    var host: String { base.host ?? base.absoluteString }
}

/// The few figures the widget and the offline screen show (Folio's GET /api/glance), and from Folio 19.0 the inbox's
/// notes for this phone since it last asked. `now` is Folio's clock; `seen` is when its inbox was last opened.
/// From 19.1, `off` when today isn't an ordinary trading day on an exchange behind the holdings.
struct Glance: Codable, Equatable {
    struct Holding: Codable, Equatable, Hashable {
        var symbol: String
        var value: Double
        var dayPct: Double
    }
    var version: String?
    var total: Double
    var dayChange: Double
    var dayPct: Double
    var cash: Double?
    var invested: Double?
    var pl: Double?
    var market: String?
    var asOf: Double
    var holdings: [Holding]
    var now: Double?
    var seen: Double?
    var notify: String?
    var notes: [Note]?
    var off: Off?

    var asOfDate: Date { Date(timeIntervalSince1970: asOf) }

    /// Made-up figures for the widget gallery.
    static let sample = Glance(version: nil, total: 12480.25, dayChange: 38.10, dayPct: 0.31, cash: 0, invested: 12480.25, pl: 1480.25,
                               market: "open", asOf: Date().timeIntervalSince1970,
                               holdings: [.init(symbol: "AAPL", value: 4200, dayPct: 0.8), .init(symbol: "MSFT", value: 3900, dayPct: 0),
                                          .init(symbol: "VOO", value: 3100, dayPct: -0.4)])
}

/// What the app and its widget share: the pairing in the Keychain (in the app group's access group), the last
/// glance as a file in the app group's container.
enum Store {
    static var group: String? {
        (Bundle.main.object(forInfoDictionaryKey: "FolioAppGroup") as? String).flatMap { $0.isEmpty || $0.contains("$(") ? nil : $0 }
    }

    static var folder: URL {
        if let g = group, let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: g) {
            return shared
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        return support
    }

    private static func query(group: String?) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: "Folio pairing", kSecAttrAccount as String: "folio"]
        if let group { q[kSecAttrAccessGroup as String] = group }
        return q
    }

    /// The file the pairing falls back to when the Keychain will not take it.
    private static var pairingFile: URL { folder.appendingPathComponent("pairing.json") }

    static var pairing: Pairing? {
        get {
            var q = query(group: group)
            q[kSecReturnData as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var out: CFTypeRef?
            if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data,
               let p = try? JSONDecoder().decode(Pairing.self, from: data) {
                return p
            }
            if let data = try? Data(contentsOf: pairingFile) { return try? JSONDecoder().decode(Pairing.self, from: data) }
            return nil
        }
        set {
            SecItemDelete(query(group: group) as CFDictionary)
            try? FileManager.default.removeItem(at: pairingFile)
            guard let value = newValue, let data = try? JSONEncoder().encode(value) else { return }
            var q = query(group: group)
            q[kSecValueData as String] = data
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock  // the widget reads it while the phone is locked
            if SecItemAdd(q as CFDictionary, nil) != errSecSuccess {
                try? data.write(to: pairingFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
        }
    }

    private static var glanceFile: URL { folder.appendingPathComponent("glance.json") }

    static func saveGlance(_ data: Data) {
        try? data.write(to: glanceFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func lastGlance() -> Glance? {
        guard let data = try? Data(contentsOf: glanceFile) else { return nil }
        return try? JSONDecoder().decode(Glance.self, from: data)
    }

    static func forgetGlance() { try? FileManager.default.removeItem(at: glanceFile) }
}

enum FolioError: LocalizedError {
    case unpaired
    case said(String)
    case unreachable(String)

    var errorDescription: String? {
        switch self {
        case .unpaired: return "This phone is no longer paired with Folio."
        case .said(let s), .unreachable(let s): return s
        }
    }
}

/// Folio's server, asked directly (the page asks it itself).
enum FolioClient {
    /// The address part of what was typed or scanned: scheme, host and port. "computer:8791" gets http://.
    static func base(from text: String) -> URL? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return nil }
        if !t.contains("://") { t = "http://" + t }
        guard var c = URLComponents(string: t), let host = c.host, !host.isEmpty, c.scheme == "http" || c.scheme == "https" else { return nil }
        c.path = ""
        c.query = nil
        c.fragment = nil
        return c.url
    }

    /// The address and code a QR code or a folio:// link carries.
    static func parse(_ text: String) -> (base: URL, code: String)? {
        guard let c = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        let items = c.queryItems ?? []
        let code = items.first { $0.name == "c" }?.value ?? ""
        if c.scheme == "folio" {
            guard let b = items.first(where: { $0.name == "base" })?.value, let base = base(from: b) else { return nil }
            return (base, code)
        }
        guard let base = base(from: text) else { return nil }
        return (base, code)
    }

    static func pair(base: URL, code: String, name: String) async throws -> Pairing {
        var r = URLRequest(url: base.appendingPathComponent("api/pair"), timeoutInterval: 15)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: ["code": code, "name": name])
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: r)
        } catch {
            throw FolioError.unreachable("Can't reach Folio on \(base.host ?? "that computer"). Check that Tailscale is on and that the computer is awake.")
        }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (response as? HTTPURLResponse)?.statusCode == 200, let token = json["token"] as? String else {
            throw FolioError.said(json["error"] as? String ?? "That did not work. Is this a Folio address?")
        }
        let port = base.port.map { "\($0)" } ?? "8791"
        return Pairing(base: base, token: token, cookie: json["cookie"] as? String ?? "folio_\(port)")
    }

    /// The figures, and with `since` the notes from then on (a first look, without it, gets none).
    static func glance(_ p: Pairing, timeout: TimeInterval = 20, since: Double? = nil) async throws -> Glance {
        var url = p.base.appendingPathComponent("api/glance")
        if let since, var c = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            c.queryItems = [URLQueryItem(name: "since", value: String(Int(since)))]
            url = c.url ?? url
        }
        var r = URLRequest(url: url, timeoutInterval: timeout)
        r.setValue("Bearer \(p.token)", forHTTPHeaderField: "Authorization")
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: r)
        } catch {
            throw FolioError.unreachable(error.localizedDescription)
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { throw FolioError.unpaired }
        guard code == 200, let g = try? JSONDecoder().decode(Glance.self, from: data) else {
            throw FolioError.said("Folio answered \(code).")
        }
        Store.saveGlance(data)
        return g
    }
}

enum Fmt {
    private static func currency(_ digits: Int) -> NumberFormatter {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "USD"
        f.locale = Locale(identifier: "en_US")
        f.minimumFractionDigits = digits
        f.maximumFractionDigits = digits
        return f
    }

    static func money(_ v: Double) -> String {
        currency(abs(v) >= 1000 ? 0 : 2).string(from: NSNumber(value: v)) ?? "$\(v)"
    }

    static func signed(_ v: Double) -> String {
        (v > 0.004 ? "+" : v < -0.004 ? "−" : "") + (currency(2).string(from: NSNumber(value: abs(v))) ?? "")
    }

    static func pct(_ v: Double) -> String {
        (v > 0.004 ? "+" : v < -0.004 ? "−" : "") + String(format: "%.2f%%", abs(v))
    }

    static func when(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = Calendar.current.isDateInToday(d) ? "HH:mm" : "MMM d, HH:mm"
        return f.string(from: d)
    }
}

enum Theme {
    static let bg = Color(red: 0x0c / 255, green: 0x0f / 255, blue: 0x14 / 255)
    static let surface = Color(red: 0x15 / 255, green: 0x1a / 255, blue: 0x22 / 255)
    static let line = Color(red: 0x34 / 255, green: 0x3c / 255, blue: 0x4a / 255)
    static let text = Color(red: 0xf0 / 255, green: 0xef / 255, blue: 0xec / 255)
    static let text2 = Color(red: 0xb9 / 255, green: 0xbd / 255, blue: 0xc6 / 255)
    static let text3 = Color(red: 0x7d / 255, green: 0x84 / 255, blue: 0x92 / 255)
    static let accent = Color(red: 0x39 / 255, green: 0x87 / 255, blue: 0xe5 / 255)
    static let up = Color(red: 0x2c / 255, green: 0xc4 / 255, blue: 0x6a / 255)
    static let down = Color(red: 0xf0 / 255, green: 0x60 / 255, blue: 0x5d / 255)
    static let warn = Color(red: 0xc9 / 255, green: 0x85 / 255, blue: 0x00 / 255)

    static func tone(_ v: Double) -> Color { v > 0.004 ? up : v < -0.004 ? down : text2 }
}
