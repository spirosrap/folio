import Foundation

/// Keeps this Folio's data a copy of another Folio's.
///
/// The other Folio (on Linux, say) is the one trades are recorded in. Its data folder is read each time this app
/// opens, when it comes to the front or is opened again from the Dock, and every five minutes while its window is
/// open. The ledger and its files replace the ones here, except for newer AI answers and what was read or cleared
/// in the inbox on this Mac. Nothing is ever written to the other Folio. Entries recorded here are therefore replaced at the
/// next fetch. When that happens the ledger as it was is kept in the backups folder and the app says so.
final class Follow: @unchecked Sendable {
    struct Outcome {
        var reached = false          // the other Folio's folder was read
        var arrived: [String] = []   // the files that are new over there since the last fetch
        var changed: [String] = []   // the files replaced here (also those this Mac's own server had written to)
        var replaced = 0             // entries recorded here that the other ledger did not have
        var kept: URL?               // where the ledger as it was has been kept, when entries were replaced
        var trouble: String?         // why the other Folio could not be read, in words for the screen

        /// What someone did in the other Folio: a trade, a reason, a lesson read, Claude asked.
        var news: [String] { arrived.filter { !Follow.routine.contains($0) } }
    }

    /// The files both servers write to by themselves all day (the value history, the inbox, each day's priced swings,
    /// what was last seen of each rule). They are kept in step like the rest, but are no news to anyone.
    static let routine: Set<String> = ["history.jsonl", "inbox.json", "ahead.json", "rules.json"]

    /// The other computer's name, or the folder's, for the screen.
    let name: String

    private let source: String
    private let remote: Bool
    private let from: String        // as rsync wants it
    private let lock = NSLock()     // one fetch at a time
    /// What was fetched is kept beside the data, with a note of where it came from; the note's date is when.
    private var stage: URL { Settings.ledger.deletingLastPathComponent().appendingPathComponent(".following", isDirectory: true) }
    private var note: URL { stage.appendingPathComponent(".from") }
    private var busy = false
    private var tried = Date.distantPast

    init?(_ setting: String?) {
        guard let s = setting else { return nil }
        source = s
        let local = s.hasPrefix("/") || s.hasPrefix("~") || s.hasPrefix(".")
        if !local, let colon = s.firstIndex(of: ":") {
            remote = true
            let host = String(s[..<colon])
            var folder = String(s[s.index(after: colon)...])
            while folder.hasSuffix("/") { folder.removeLast() }
            name = host.split(separator: "@").last.map(String.init) ?? host
            // The folder is read by the other computer's shell, which takes a space as the end of a word.
            from = host + ":" + folder.replacingOccurrences(of: " ", with: "\\ ") + "/"
        } else {
            remote = false
            var folder = (s as NSString).expandingTildeInPath
            while folder.count > 1, folder.hasSuffix("/") { folder.removeLast() }
            name = (folder as NSString).lastPathComponent
            from = folder + "/"
        }
    }

    /// How often an open Folio looks by itself, in seconds. (FOLIO_FOLLOW_EVERY shortens it for Tests/follow.sh.)
    static let every: TimeInterval = max(5, ProcessInfo.processInfo.environment["FOLIO_FOLLOW_EVERY"].flatMap { Double($0) } ?? 300)

    /// Whether it is time to look again: not while a fetch is running, and not right after the last one.
    var due: Bool {
        lock.lock(); defer { lock.unlock() }
        return !busy && Date().timeIntervalSince(tried) > min(120, Follow.every / 2)
    }

    /// When the other Folio's data was last fetched, in words: "today at 18:42".
    var fetched: String? {
        guard (try? String(contentsOf: note, encoding: .utf8)) == source,
              let at = (try? FileManager.default.attributesOfItem(atPath: note.path))?[.modificationDate] as? Date else { return nil }
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        f.doesRelativeDateFormatting = true
        return f.string(from: at).replacingOccurrences(of: "Today", with: "today").replacingOccurrences(of: "Yesterday", with: "yesterday")
    }

    /// Reads the other Folio's folder and replaces what differs here. Takes as long as the network does: not for the main thread.
    func fetch() -> Outcome {
        lock.lock()
        if busy { lock.unlock(); return Outcome() }
        busy = true
        tried = Date()
        lock.unlock()
        defer { lock.lock(); busy = false; lock.unlock() }

        let files = FileManager.default
        let folder = Settings.ledger.deletingLastPathComponent()
        let stage = self.stage
        // What was fetched from somewhere else says nothing about this source.
        if let was = try? String(contentsOf: note, encoding: .utf8), was != source { try? files.removeItem(at: stage) }
        Paths.make(stage)
        let before = Follow.entries(stage.appendingPathComponent("portfolio.json"))
        let had = Follow.contents(of: stage)

        // Into a folder of its own first: nothing here is touched until the other ledger has arrived whole.
        // The devices paired with the other Folio stay there: each computer decides who may open its own Folio.
        var args = ["-a", "--delete", "--timeout=20", "--exclude=devices.json", "--include=*.json", "--include=*.jsonl", "--exclude=*"]
        if remote { args += ["-e", "ssh -o BatchMode=yes -o ConnectTimeout=5"] }
        let r = Shell.run("/usr/bin/rsync", args + [from, stage.path + "/"], timeout: 90, errors: true)
        guard r.status == 0 else {
            Log.shared.write("Could not fetch from \(source): " + r.out.trimmingCharacters(in: .whitespacesAndNewlines))
            return Outcome(trouble: "Could not reach \(name).")
        }
        guard let now = Follow.entries(stage.appendingPathComponent("portfolio.json")) else {
            Log.shared.write("No ledger (portfolio.json) in \(source)")
            return Outcome(trouble: "There is no Folio ledger in the folder set for \(name).")
        }

        var out = Outcome(reached: true)
        let have = Follow.contents(of: stage)
        out.arrived = have.keys.filter { have[$0] != had[$0] }.sorted()
        let mine = (Follow.entries(Settings.ledger) ?? []).subtracting(before ?? []).subtracting(now)
        for name in have.keys.sorted() {
            guard var bytes = have[name] else { continue }
            // The value history is added to line by line; a line caught half-written is left for next time.
            if name.hasSuffix(".jsonl"), let end = bytes.lastIndex(of: 0x0a), end != bytes.count - 1 { bytes = Data(bytes[...end]) }
            let target = folder.appendingPathComponent(name)
            let local = files.contents(atPath: target.path)
            if local == bytes { continue }
            bytes = AIHistory.merge(name, local: local, previous: had[name], incoming: bytes)
            if local == bytes { continue }
            if name == "inbox.json", let previous = had[name], let local {
                // The first fetch seeds the inbox. After that, an unchanged source has nothing to add,
                // even if the Mac's server has saved a different inbox in the meantime.
                guard previous != bytes else { continue }
                guard let merged = Follow.inbox(local: local, previous: previous, incoming: bytes) else {
                    Log.shared.write("Could not read the inbox for this fetch. Keeping the inbox on this Mac.")
                    continue
                }
                bytes = merged
            }
            if name == "portfolio.json", !mine.isEmpty {
                let backups = folder.appendingPathComponent("backups", isDirectory: true)
                Paths.make(backups)
                let stamp = DateFormatter()
                stamp.dateFormat = "yyyyMMdd-HHmmss"
                let keep = backups.appendingPathComponent("replaced-\(stamp.string(from: Date())).json")
                guard (try? files.copyItem(at: target, to: keep)) != nil else {
                    Log.shared.write("Entries recorded here could not be kept in backups, so the ledger was left as it is.")
                    out.trouble = "Entries recorded on this Mac could not be put aside, so its ledger was left as it is."
                    continue
                }
                out.replaced = mine.count
                out.kept = keep
            }
            do {
                try bytes.write(to: target, options: .atomic)
                out.changed.append(name)
            } catch {
                Log.shared.write("Could not replace \(name): \(error.localizedDescription)")
            }
        }
        try? source.write(to: note, atomically: true, encoding: .utf8)
        if !out.news.isEmpty { Log.shared.write("New from \(source): " + out.news.joined(separator: ", ")) }
        if out.replaced > 0 { Log.shared.write("\(out.replaced) entries recorded here were replaced; the ledger as it was is \(out.kept?.lastPathComponent ?? "")") }
        return out
    }

    /// Compare the two source snapshots by id. An item missing here may have been cleared. Import only
    /// additions, and honour removals over there without losing notices generated by this Mac's own server.
    private static func inbox(local: Data, previous: Data, incoming: Data) -> Data? {
        typealias Object = [String: Any]
        guard var here = try? JSONSerialization.jsonObject(with: local) as? Object,
              let before = try? JSONSerialization.jsonObject(with: previous) as? Object,
              let there = try? JSONSerialization.jsonObject(with: incoming) as? Object,
              let localEvents = here["events"] as? [Object],
              let oldEvents = before["events"] as? [Object],
              let events = there["events"] as? [Object] else { return nil }
        let oldIDs = Set(oldEvents.compactMap { $0["id"] as? String })
        let incomingIDs = Set(events.compactMap { $0["id"] as? String })
        let removed = oldIDs.subtracting(incomingIDs)
        var kept = localEvents.filter { !removed.contains($0["id"] as? String ?? "") }
        var known = oldIDs.union(kept.compactMap { $0["id"] as? String })

        // emit() gives the same occurrence a different id on each computer. Its stable key is in
        // marks, recorded at the event's second. Several occurrences can share that second.
        let localMarks = here["marks"] as? [String: Int] ?? [:]
        let marks = there["marks"] as? [String: Int] ?? [:]
        let byTime = Dictionary(grouping: marks, by: { $0.value })
        for event in events {
            guard let id = event["id"] as? String, known.insert(id).inserted,
                  let time = event["t"] as? Int else { continue }
            if let group = byTime[time], group.allSatisfy({ localMarks[$0.key] != nil }) { continue }
            kept.append(event)
        }
        kept.sort { ($0["t"] as? Int ?? 0) < ($1["t"] as? Int ?? 0) }
        here["events"] = Array(kept.suffix(80))   // the server's own limit
        here["marks"] = localMarks.merging(marks, uniquingKeysWith: max)
        here["seen"] = max(here["seen"] as? Int ?? 0, there["seen"] as? Int ?? 0)
        return try? JSONSerialization.data(withJSONObject: here, options: [.sortedKeys])
    }

    /// Folio's data files in a folder, by name.
    private static func contents(of folder: URL) -> [String: Data] {
        var all: [String: Data] = [:]
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasSuffix(".json") || name.hasSuffix(".jsonl") {
            all[name] = FileManager.default.contents(atPath: folder.appendingPathComponent(name).path)
        }
        return all
    }

    /// The ids of a ledger's entries; nil when the file is not a ledger.
    private static func entries(_ file: URL) -> Set<String>? {
        guard let data = FileManager.default.contents(atPath: file.path) else { return nil }
        if let doc = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            guard let list = doc["transactions"] as? [[String: Any]] else { return nil }
            return Set(list.compactMap { $0["id"] as? String })
        }
        // Python writes numbers that strict JSON has no word for (NaN); read the ids as text then.
        guard let text = String(data: data, encoding: .utf8), text.contains("\"transactions\""),
              let ids = try? NSRegularExpression(pattern: "\"id\"\\s*:\\s*\"([^\"]+)\"") else { return nil }
        let all = ids.matches(in: text, range: NSRange(text.startIndex..., in: text))
        return Set(all.compactMap { Range($0.range(at: 1), in: text).map { String(text[$0]) } })
    }
}
