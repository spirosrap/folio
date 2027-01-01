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

/// When today isn't an ordinary trading day on an exchange behind the holdings (Folio 19.1 and newer): a line saying
/// so ("Closed for New Year's Day"), a shorter one ("Closed"), and when each exchange opens again or closes. Each
/// `say` goes before a time ("Xetra opens", "New York", "opens"); the phone writes the times, on its own clock.
struct Off: Codable, Equatable {
    struct Next: Codable, Equatable {
        var say: String
        var t: Double
    }
    var line: String
    var brief: String
    var next: [Next]

    /// "Xetra opens Mon 10:00", then "New York 16:30" on the same day; today's times go without the day.
    func times(now: Date, first n: Int = .max, calendar: Calendar = .current, locale: Locale = .current) -> [String] {
        let weekday = DateFormatter(), hm = DateFormatter()
        for f in [weekday, hm] { f.locale = locale; f.timeZone = calendar.timeZone }
        weekday.dateFormat = "EEE"
        hm.dateFormat = "HH:mm"
        var last: Date?
        return next.prefix(n).map { x in
            let d = Date(timeIntervalSince1970: x.t)
            let same = calendar.isDate(d, inSameDayAs: now) || last.map { calendar.isDate(d, inSameDayAs: $0) } == true
            last = d
            return "\(x.say) \(same ? "" : weekday.string(from: d) + " ")\(hm.string(from: d))"
        }
    }

    /// The whole line: "Closed for New Year's Day · Xetra opens Mon 10:00 · New York 16:30".
    func text(now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        ([line] + times(now: now, calendar: calendar, locale: locale)).joined(separator: " · ")
    }

    /// For small places: "Closed · Xetra opens Mon 10:00".
    func short(now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        ([brief] + times(now: now, first: 1, calendar: calendar, locale: locale)).joined(separator: " · ")
    }
}
