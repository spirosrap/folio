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

    /// A holiday, the weekend or a short day, and when things open again: only while the figures are today's.
    private func off(_ g: Glance) -> Off? {
        guard let off = g.off else { return nil }
        return Calendar.current.isDate(Date(timeIntervalSince1970: g.now ?? g.asOf), inSameDayAs: entry.date) ? off : nil
    }

    private var onLockScreen: Bool {
        family == .accessoryInline || family == .accessoryCircular || family == .accessoryRectangular
    }

    var body: some View {
        Group {
            if onLockScreen {
                lockScreen
            } else if let g = entry.glance {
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
        .containerBackground(for: .widget) {
            if onLockScreen { Color.clear } else { Theme.bg }
        }
    }

    /// On the Lock Screen (and in StandBy) iOS draws in one tint, so these use the system's text styles, not Folio's colours.
    @ViewBuilder private var lockScreen: some View {
        let g = entry.glance
        switch family {
        case .accessoryInline:
            if let g {
                Label("\(Fmt.money(g.total)) \(Fmt.pct(g.dayPct))", systemImage: arrow(g))
            } else {
                Label("Folio", systemImage: "chart.line.uptrend.xyaxis")
            }
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                if let g {
                    VStack(spacing: 0) {
                        Image(systemName: arrow(g)).font(.system(size: 11, weight: .bold))
                        Text(Fmt.pct(g.dayPct).replacingOccurrences(of: "%", with: ""))
                            .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                            .minimumScaleFactor(0.5)
                            .lineLimit(1)
                        Text("%").font(.system(size: 9, weight: .medium))
                    }
                    .padding(.horizontal, 3)
                } else {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                }
            }
            .widgetAccentable()
        default:
            VStack(alignment: .leading, spacing: 1) {
                if let g, let o = off(g) {
                    Label(o.short(now: entry.date), systemImage: "moon.zzz")
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .widgetAccentable()
                } else {
                    Label("Folio", systemImage: "chart.line.uptrend.xyaxis")
                        .font(.caption2.weight(.semibold))
                        .widgetAccentable()
                }
                if let g {
                    Text(Fmt.money(g.total))
                        .font(.system(.title3, design: .rounded).weight(.bold))
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Text("\(Fmt.signed(g.dayChange)) · \(Fmt.pct(g.dayPct)) today")
                        .font(.caption.monospacedDigit())
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                } else {
                    Text(entry.paired ? "Open Folio once" : "Open Folio to pair")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func arrow(_ g: Glance) -> String {
        g.dayChange > 0.004 ? "arrow.up.right" : g.dayChange < -0.004 ? "arrow.down.right" : "arrow.right"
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
            if entry.fresh, let o = off(g) {
                Text(family == .systemMedium ? o.text(now: entry.date) : o.short(now: entry.date))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.text2)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            } else {
                Text((entry.fresh ? "as of " : "from ") + Fmt.when(g.asOfDate))
                    .font(.caption2)
                    .foregroundStyle(entry.fresh ? Theme.text3 : Theme.warn)
            }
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
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}
