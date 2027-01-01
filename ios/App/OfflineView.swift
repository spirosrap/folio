import SwiftUI

/// When Folio can't be reached: the last figures this phone saw, and what to check.
struct OfflineView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Image(systemName: "wifi.slash")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Theme.text3)
                    .padding(.top, 40)
                Text("Can't reach Folio on \(model.pairing?.host ?? "your computer"). Check that Tailscale is on and that the computer is awake.")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.text)
                if let g = model.glance {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Last seen \(Fmt.when(g.asOfDate))")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.text3)
                        Text(Fmt.money(g.total))
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.text)
                        Text("\(Fmt.signed(g.dayChange)) (\(Fmt.pct(g.dayPct))) that day")
                            .foregroundStyle(Theme.tone(g.dayChange))
                        ForEach(g.holdings.prefix(5), id: \.symbol) { h in
                            HStack {
                                Text(h.symbol).foregroundStyle(Theme.text)
                                Spacer()
                                Text(Fmt.money(h.value)).foregroundStyle(Theme.text2)
                                Text(Fmt.pct(h.dayPct)).foregroundStyle(Theme.tone(h.dayPct)).frame(width: 74, alignment: .trailing)
                            }
                            .font(.callout.monospacedDigit())
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
                }
                Button { model.retry() } label: {
                    Text("Try again")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(.white)
                }
                Button("Pair with another Folio") { model.screen = .pair }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(Theme.text2)
            }
            .padding(.horizontal, 22)
        }
    }
}
