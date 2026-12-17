// swiftc Sources/Folio/AIHistory.swift Tests/ai-history.swift -o .build/test-ai && .build/test-ai
import Foundation

@main
enum MergeCheck {
    typealias Box = [String: Any]

    static func main() throws {
        func data(_ box: Box) throws -> Data { try JSONSerialization.data(withJSONObject: box) }
        func merge(_ name: String, _ local: Box, _ old: Box, _ incoming: Box) throws -> Box {
            let bytes = AIHistory.merge(name, local: try data(local), previous: try data(old), incoming: try data(incoming))
            return try JSONSerialization.jsonObject(with: bytes) as! Box
        }
        let first: Box = ["at": 1, "id": "1", "model": "Claude"]
        let second: Box = ["at": 2, "id": "2", "model": "Codex"]
        let third: Box = ["at": 3, "id": "3", "model": "Claude"]
        let old: Box = ["read": first, "asks": [], "brief": first]
        let fresh: Box = ["read": second, "asks": [second], "calls": ["day": "2026-12-17", "n": 4]]
        let remote: Box = ["read": first, "asks": [], "brief": third, "calls": ["day": "2026-12-17", "n": 1]]
        let kept = try merge("claude.json", fresh, old, remote)
        precondition((kept["read"] as? Box)?["id"] as? String == "2")
        precondition((kept["asks"] as? [Box])?.count == 1)
        precondition((kept["brief"] as? Box)?["id"] as? String == "3")
        precondition((kept["calls"] as? Box)?["n"] as? Int == 4)
        let next = try merge("claude.json", kept, remote, ["read": third, "asks": []])
        precondition((next["read"] as? Box)?["id"] as? String == "3")
        precondition((next["asks"] as? [Box])?.isEmpty == true)
        let learn = try merge("learn.json", ["notes": [first, second]], ["notes": [first]], ["notes": [third], "home": "source"])
        precondition((learn["notes"] as! [Box]).compactMap { $0["id"] as? String } == ["2", "3"])
        precondition(learn["home"] as? String == "source")
        let inside = try merge("inside.json", ["X": second], ["X": first], ["X": first, "Y": third])
        precondition((inside["X"] as? Box)?["id"] as? String == "2" && inside["Y"] != nil)
        let draft = try merge("reasons.json", ["draft": ["X": second]], [:], ["items": ["X": "source"]])
        precondition((draft["draft"] as? Box)?["X"] != nil && (draft["items"] as? Box)?["X"] as? String == "source")
        let ledger = try merge("portfolio.json", fresh, old, remote)
        precondition(NSDictionary(dictionary: ledger).isEqual(to: remote))
        print("AI results, daily limit and source ledger passed")
    }
}
