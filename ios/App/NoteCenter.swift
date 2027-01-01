import BackgroundTasks
import UserNotifications
import WidgetKit

/// Shows Folio's notes as notifications: on each look at Folio (when the app opens, and when iOS gives it time in the
/// background), the new notes show and the ones read in Folio since are taken back. Tapping one opens it in Folio.
@MainActor
final class NoteCenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NoteCenter()
    /// The background refresh's name, as listed in Info.plist's BGTaskSchedulerPermittedIdentifiers.
    nonisolated static var refreshID: String { (Bundle.main.bundleIdentifier ?? "Folio") + ".refresh" }

    /// Opens a note's link ("#/inbox/<id>") in Folio. Until the app has set it, a tapped note waits in `pending`.
    var onOpen: ((String) -> Void)? {
        didSet { if let link = pending, let onOpen { pending = nil; onOpen(link) } }
    }
    private var pending: String?
    private let center = UNUserNotificationCenter.current()
    private let defaults = UserDefaults.standard

    /// Where to ask for notes from next; unset until the first look.
    private var since: Double? {
        get { defaults.object(forKey: "notesSince") as? Double }
        set { defaults.set(newValue, forKey: "notesSince") }
    }
    /// The notes already shown, newest last, so that none shows twice.
    private var shown: [String] {
        get { defaults.stringArray(forKey: "notesShown") ?? [] }
        set { defaults.set(Array(newValue.suffix(60)), forKey: "notesShown") }
    }

    /// Set first thing, so that a tap that launched the app is not missed.
    func start() { center.delegate = self }

    /// A new pairing starts its notes afresh.
    func forget() {
        since = nil
        shown = []
        center.removeAllDeliveredNotifications()
    }

    /// Asks once whether Folio may show notifications. After that it's the phone's own setting.
    func askOnce() async {
        guard await center.notificationSettings().authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    /// Fetches the figures, with the notes since the last look, and shows the new ones.
    @discardableResult
    func look(_ p: Pairing) async throws -> Glance {
        let g = try await FolioClient.glance(p, since: since)
        await deliver(g)
        since = Inbox.nextSince(since, now: g.now ?? Date().timeIntervalSince1970, notes: g.notes ?? [])
        return g
    }

    private func deliver(_ g: Glance) async {
        let seen = g.seen ?? 0
        let back = await center.deliveredNotifications()
            .filter { ($0.request.content.userInfo["t"] as? Double).map { Inbox.readElsewhere($0, seen: seen) } ?? false }
            .map(\.request.identifier)
        if !back.isEmpty { center.removeDeliveredNotifications(withIdentifiers: back) }
        let fresh = Inbox.fresh(g.notes ?? [], seen: seen, shown: shown)
        guard !fresh.isEmpty else { return }
        shown += fresh.map(\.id)  // notes that can't be shown now are not kept for later
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return }
        for n in fresh {
            let c = UNMutableNotificationContent()
            c.title = n.title
            c.body = n.body ?? ""
            c.sound = n.kind == "alert" ? .default : nil  // a price alert you set makes a sound; the rest arrive quietly
            c.threadIdentifier = n.kind == "alert" ? "alerts" : "notes"
            c.userInfo = ["link": n.link ?? "", "t": n.t]
            try? await center.add(UNNotificationRequest(identifier: "note:" + n.id, content: c, trigger: nil))
        }
    }

    /// Asks iOS for a look in about 15 minutes. iOS decides when, from how the phone is used; it may be hours.
    func schedule() {
        let r = BGAppRefreshTaskRequest(identifier: Self.refreshID)
        r.earliestBeginDate = Date().addingTimeInterval(15 * 60)
        try? BGTaskScheduler.shared.submit(r)
    }

    /// The background refresh: one look, and the next one asked for.
    func backgroundLook() async {
        schedule()
        guard let p = Store.pairing else { return }
        if (try? await look(p)) != nil { WidgetCenter.shared.reloadAllTimelines() }
    }

    // The open page shows new notes itself, so one arriving then goes to Notification Center without a banner.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.list] }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let link = response.notification.request.content.userInfo["link"] as? String ?? ""
        guard Inbox.isLink(link) else { return }
        await MainActor.run {
            if let onOpen = self.onOpen { onOpen(link) } else { self.pending = link }
        }
    }
}
