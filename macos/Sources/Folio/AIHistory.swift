import Foundation

/// A provider runs on the computer that asked. Keep its newer answers across a
/// fetch, without writing them back or changing the followed trades or settings.
enum AIHistory {
    private typealias Object = [String: Any]
    private static let files = ["claude.json", "learn.json", "inside.json", "reasons.json"]

    static func merge(_ name: String, local: Data?, previous: Data?, incoming: Data) -> Data {
        guard files.contains(name), let local, let previous, local != previous,
              let here = try? JSONSerialization.jsonObject(with: local) as? Object,
              let before = try? JSONSerialization.jsonObject(with: previous) as? Object,
              let there = try? JSONSerialization.jsonObject(with: incoming) as? Object else { return incoming }
        var result = there
        func time(_ value: Any?) -> Int { (value as? Object)?["at"] as? Int ?? 0 }
        func newer(_ item: Any?, than old: Any?, and remote: Any?) -> Bool {
            time(item) > max(time(old), time(remote))
        }
        switch name {
        case "claude.json":
            // The follow-up questions belong to one particular Next analysis.
            if newer(here["read"], than: before["read"], and: there["read"]) {
                result["read"] = here["read"]
                result["asks"] = here["asks"]
            } else if time(here["read"]) == time(there["read"]) {
                func last(_ box: Object) -> Int { time((box["asks"] as? [Object])?.last) }
                if last(here) > max(last(before), last(there)) { result["asks"] = here["asks"] }
            }
            if newer(here["brief"], than: before["brief"], and: there["brief"]) {
                result["brief"] = here["brief"]
            }
            // A sync must not reset the local request limit.
            if let calls = here["calls"] as? Object, let day = calls["day"] as? String {
                let remote = there["calls"] as? Object ?? [:]
                let otherDay = remote["day"] as? String ?? ""
                if day > otherDay || (day == otherDay && (calls["n"] as? Int ?? 0) > (remote["n"] as? Int ?? 0)) {
                    result["calls"] = calls
                }
            }
        case "learn.json":
            guard let notes = here["notes"] as? [Object], let remote = there["notes"] as? [Object] else { return incoming }
            let known = Set(((before["notes"] as? [Object] ?? []) + remote).compactMap { $0["id"] as? String })
            let extra = notes.filter { note in
                guard let id = note["id"] as? String, note["model"] is String, time(note) > 0 else { return false }
                return !known.contains(id)
            }
            if !extra.isEmpty { result["notes"] = Array((remote + extra).sorted { time($0) < time($1) }.suffix(80)) }
        case "inside.json", "reasons.json":
            let drafts = name == "reasons.json"
            func items(_ box: Object) -> Object { drafts ? (box["draft"] as? Object ?? [:]) : box }
            var merged = items(there)
            let old = items(before)
            for (symbol, item) in items(here) where newer(item, than: old[symbol], and: merged[symbol]) {
                merged[symbol] = item
            }
            if drafts {
                if !merged.isEmpty { result["draft"] = merged }
            } else {
                for key in merged.keys.sorted(by: { time(merged[$0]) > time(merged[$1]) }).dropFirst(40) {
                    merged.removeValue(forKey: key)
                }
                result = merged
            }
        default: return incoming
        }
        if NSDictionary(dictionary: result).isEqual(to: there) { return incoming }
        if NSDictionary(dictionary: result).isEqual(to: here) { return local }
        return (try? JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])) ?? incoming
    }
}
