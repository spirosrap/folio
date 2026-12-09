import AppKit
import UserNotifications

/// Shows what Folio's server wants announced (a price alert that fired) as a Mac notification.
/// The server calls notify-send as it does on Linux; Support/notify-send leaves each call as a small file
/// in a folder, and this class turns those files into notifications.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    /// Called when a notification is clicked.
    var onOpen: (() -> Void)?

    private var source: DispatchSourceFileSystemObject?
    private let folder = Paths.notices
    /// Notifications need the app to be a real bundle; a bare build run from a terminal has none.
    private let center: UNUserNotificationCenter? = Bundle.main.bundleIdentifier == nil ? nil : .current()

    func start() {
        center?.delegate = self
        Paths.make(folder)
        for old in waiting() { try? FileManager.default.removeItem(at: old) }   // left from an earlier run: no longer news

        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        s.setEventHandler { [weak self] in self?.collect() }
        s.setCancelHandler { close(fd) }
        s.resume()
        source = s
    }

    private func waiting() -> [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.pathExtension == "notice" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func collect() {
        for file in waiting() {
            let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            try? FileManager.default.removeItem(at: file)
            let lines = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard let title = lines.first, !title.isEmpty else { continue }
            show(title, lines.count > 1 ? lines[1].trimmingCharacters(in: .whitespacesAndNewlines) : "")
        }
    }

    func show(_ title: String, _ body: String) {
        Log.shared.write("Notice: \(title) \(body)")
        guard let center else { return }
        // Asked for when the first alert fires, not when the app opens: someone who sets no alerts is never asked.
        center.requestAuthorization(options: [.alert, .sound]) { allowed, error in
            guard allowed else {
                Log.shared.write("Not shown as a notification: " + (error?.localizedDescription ?? "notifications are switched off for Folio in System Settings."))
                return
            }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }

    // Shown also while Folio is the app in front, as on Linux.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        DispatchQueue.main.async { self.onOpen?() }
        done()
    }
}
