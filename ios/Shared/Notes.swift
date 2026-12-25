import Foundation

/// A line from Folio's inbox, sent with the figures for a notification (Folio 19.0 and newer).
struct Note: Codable, Equatable {
    var id: String
    var t: Double
    var kind: String
    var title: String
    var body: String?
    var symbol: String?

    /// Opens the note in Folio's page: "#/inbox/<id>". Only Folio's own ids make one.
    var link: String? { Inbox.isID(id) ? "#/inbox/\(id)" : nil }
}

/// Which of Folio's notes to show and when to take one back. Plain logic, checked by Tests/notes/main.swift.
enum Inbox {
    static func isID(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 32 && s.allSatisfy { "0123456789abcdef".contains($0) }
    }

    static func isLink(_ s: String) -> Bool { s.hasPrefix("#/inbox/") && isID(String(s.dropFirst(8))) }

    /// The notes to show now: Folio's own, not shown before, and not read in Folio since. Oldest first.
    static func fresh(_ notes: [Note], seen: Double, shown: [String]) -> [Note] {
        notes.filter { isID($0.id) && !shown.contains($0.id) && $0.t > seen }.sorted { $0.t < $1.t }
    }

    /// Where to ask from next time. A first look starts from Folio's clock; after that, from the newest note seen.
    /// Folio sends the notes at that second again, and `shown` keeps them from showing twice.
    static func nextSince(_ since: Double?, now: Double, notes: [Note]) -> Double {
        max(since ?? now, notes.map(\.t).max() ?? 0)
    }

    /// A note shown here is taken back once Folio's inbox has been opened after it, on any device.
    static func readElsewhere(_ t: Double, seen: Double) -> Bool { t <= seen }
}
