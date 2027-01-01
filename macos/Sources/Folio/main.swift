import AppKit

let options = Options(arguments: CommandLine.arguments)

// One Folio at a time: a second one would start a second server on the same ledger.
// (Being checked, or pointed at another ledger with FOLIO_DATA, it is a different Folio and may run beside the first.)
if options.drive == nil, ProcessInfo.processInfo.environment["FOLIO_DATA"] == nil, let id = Bundle.main.bundleIdentifier,
   NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0 != .current }) {
    DistributedNotificationCenter.default().postNotificationName(AppDelegate.showYourself, object: id, userInfo: nil, deliverImmediately: true)
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate(options: options)
app.delegate = delegate
app.setActivationPolicy(options.drive == nil || options.visible ? .regular : .accessory)
app.run()
