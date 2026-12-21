import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
    let date: Date
    let glance: Glance?
    let fresh: Bool      // fetched just now, not the last figures kept
    let paired: Bool
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: Date(), glance: .sample, fresh: true, paired: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: Date(), glance: Store.lastGlance() ?? .sample, fresh: true, paired: true))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        Task {
            let pairing = Store.pairing
            var glance = Store.lastGlance()
            var fresh = false
            if let pairing, let now = try? await FolioClient.glance(pairing, timeout: 12) {
                glance = now
                fresh = true
            }
            let entry = Entry(date: Date(), glance: pairing == nil ? nil : glance, fresh: fresh, paired: pairing != nil)
            completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(15 * 60))))
        }
    }
}

struct FolioWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        Group {
            if let g = entry.glance {
                if family == .systemMedium {
                    HStack(alignment: .top, spacing: 14) {
                        summary(g)
                        holdings(g)
                    }
                } else {
                    summary(g)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    title
                    Spacer()
                    Text(entry.paired ? "Open Folio once to load your figures." : "Open Folio to pair this phone.")
                        .font(.footnote)
                        .foregroundStyle(Theme.text2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .widgetURL(URL(string: "folio://open"))
        .containerBackground(for: .widget) { Theme.bg }
    }

    private var title: some View {
        HStack(spacing: 5) {
            Image(systemName: "chart.line.uptrend.xyaxis").foregroundStyle(Theme.accent)
            Text("Folio").foregroundStyle(Theme.text2)
        }
        .font(.caption.weight(.semibold))
    }

    private func summary(_ g: Glance) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            title
            Spacer(minLength: 2)
            Text(Fmt.money(g.total))
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .foregroundStyle(Theme.text)
            Text(Fmt.signed(g.dayChange))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.tone(g.dayChange))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(Fmt.pct(g.dayPct) + " today")
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.tone(g.dayChange))
            Spacer(minLength: 2)
            Text((entry.fresh ? "as of " : "from ") + Fmt.when(g.asOfDate))
                .font(.caption2)
                .foregroundStyle(entry.fresh ? Theme.text3 : Theme.warn)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func holdings(_ g: Glance) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Spacer(minLength: 0)
            ForEach(g.holdings.prefix(3), id: \.symbol) { h in
                HStack {
                    Text(h.symbol.components(separatedBy: ".").first ?? h.symbol)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    Text(Fmt.pct(h.dayPct))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.tone(h.dayPct))
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

@main
struct FolioWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "FolioWidget", provider: Provider()) { entry in
            FolioWidgetView(entry: entry)
        }
        .configurationDisplayName("Folio")
        .description("Your portfolio's total and today's change.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
