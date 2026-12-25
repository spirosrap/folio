// Checks Shared/Notes.swift without Xcode:  swiftc Shared/Notes.swift Tests/notes/main.swift -o /tmp/notes && /tmp/notes
import Foundation

var failed = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    if !ok { failed += 1; print("FAIL line \(line): \(what)") }
}

struct G: Decodable { var now: Double?; var seen: Double?; var notify: String?; var notes: [Note]? }
let json = """
{"version":"19.0","total":1000.0,"now":1798133000,"seen":1798132000,"notify":"all","notes":[
 {"id":"aa11bb22cc","t":1798132900,"kind":"move","title":"AAA is up 5.2% today","body":"Now $10.52.","symbol":"AAA","tone":"up","key":"k","link":"#/inbox/aa11bb22cc"},
 {"id":"0011223344","t":1798131000,"kind":"summary","title":"The day closed up 0.7%","body":null,"symbol":null,"tone":"up"},
 {"id":"x');alert(1)//","t":1798132950,"kind":"alert","title":"x","body":"y"}]}
"""
let g = try! JSONDecoder().decode(G.self, from: Data(json.utf8))
let notes = g.notes ?? []
check(notes.count == 3, "all three decode")
check(notes[1].body == nil, "a null body is nil")
check(notes[0].link == "#/inbox/aa11bb22cc", "a note's link")
check(notes[2].link == nil, "an id that is not Folio's makes no link")
check(Inbox.fresh(notes, seen: g.seen!, shown: []).map(\.id) == ["aa11bb22cc"], "only Folio's, unread, unshown notes show")
check(Inbox.fresh(notes, seen: g.seen!, shown: ["aa11bb22cc"]).isEmpty, "a shown note does not show again")
check(Inbox.nextSince(nil, now: g.now!, notes: []) == 1798133000, "a first look starts from Folio's clock")
check(Inbox.nextSince(1798132000, now: g.now!, notes: notes) == 1798132950, "then from the newest note")
check(Inbox.nextSince(1798132999, now: g.now!, notes: []) == 1798132999, "never backwards")
check(Inbox.readElsewhere(1798131000, seen: g.seen!) && !Inbox.readElsewhere(1798132900, seen: g.seen!), "read elsewhere")
check(Inbox.isLink("#/inbox/aa11bb22cc") && !Inbox.isLink("#/inbox/aa';x") && !Inbox.isLink("#/next"), "links")
let old = try! JSONDecoder().decode(G.self, from: Data(#"{"total":1}"#.utf8))
check(old.notes == nil && old.notify == nil, "an older Folio's glance still reads")
print(failed == 0 ? "notes: all checks passed" : "notes: \(failed) failed")
exit(failed == 0 ? 0 : 1)
