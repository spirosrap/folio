import SwiftUI
import WidgetKit

@main
struct FolioApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .onOpenURL { model.open($0) }
        }
        .onChange(of: phase) { _, now in
            if now == .active { model.refreshGlance() }
        }
    }
}

/// Which screen shows, and what the app knows about its Folio.
@MainActor
final class AppModel: ObservableObject {
    enum Screen { case pair, web, offline }

    @Published var pairing: Pairing?
    @Published var screen: Screen
    @Published var glance: Glance?
    @Published var note: String?          // why the pair screen is showing again
    @Published var offer: (base: String, code: String)?   // what a folio:// link brought, for the pair form
    @Published var load = 0               // raised to load the page again

    init() {
        let p = Store.pairing
        pairing = p
        screen = p == nil ? .pair : .web
        glance = Store.lastGlance()
    }

    /// folio://pair?base=…&c=… fills the pair form; folio://open (the widget) just opens the app.
    func open(_ url: URL) {
        guard url.scheme == "folio", url.host == "pair", let found = FolioClient.parse(url.absoluteString) else { return }
        offer = (found.base.absoluteString, found.code)
        screen = .pair
    }

    func paired(_ p: Pairing) {
        Store.pairing = p
        Store.forgetGlance()
        pairing = p
        glance = nil
        note = nil
        offer = nil
        screen = .web
        load += 1
        refreshGlance()
    }

    func unpaired(_ why: String) {
        Store.pairing = nil
        Store.forgetGlance()
        pairing = nil
        glance = nil
        note = why
        screen = .pair
        WidgetCenter.shared.reloadAllTimelines()
    }

    func unreachable() {
        screen = .offline
        refreshGlance()
    }

    func retry() {
        screen = .web
        load += 1
        refreshGlance()
    }

    func refreshGlance() {
        guard let p = pairing else { return }
        Task {
            do {
                glance = try await FolioClient.glance(p)
                WidgetCenter.shared.reloadAllTimelines()
            } catch FolioError.unpaired {
                unpaired("This phone was removed in Folio's Settings. Pair it again to open Folio.")
            } catch {}
        }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            switch model.screen {
            case .pair:
                PairView()
            case .web:
                if let p = model.pairing {
                    WebScreen(pairing: p, load: model.load,
                              onUnpaired: { model.unpaired("This phone was unpaired from Folio. Pair it again to open Folio.") },
                              onUnreachable: { model.unreachable() })
                } else {
                    PairView()
                }
            case .offline:
                OfflineView()
            }
        }
    }
}
