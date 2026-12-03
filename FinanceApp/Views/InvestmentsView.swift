import SwiftUI

struct InvestmentsView: View {
    @Environment(InvestmentsService.self) private var investments

    var body: some View {
        List {
            if investments.latestSnapshots.isEmpty && investments.positions.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("No investments yet", systemImage: "chart.line.uptrend.xyaxis")
                    } description: {
                        Text(investments.loaded
                             ? "Send Claude your Revolut consolidated statement (CSV) and it appears here."
                             : "Pull down to refresh.")
                    }
                }
            } else {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Portfolio value").font(.subheadline).foregroundStyle(.secondary)
                        Text(Money.formatEuro(cents: investments.totalValueEurCents))
                            .font(.system(size: 38, weight: .bold, design: .rounded))
                        Text("≈ " + Money.format(fening: Money.bamFening(euroCents: investments.totalValueEurCents)))
                            .font(.subheadline).foregroundStyle(.secondary)
                        if let d = investments.statementDate {
                            Text("As of your statement dated \(d)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .card()
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }

                Section {
                    LabeledContent("Cost of what you hold", value: Money.formatEuro(cents: investments.totalCostEurCents))
                    LabeledContent("Profit or loss on what you sold",
                                   value: Money.formatEuro(cents: investments.realizedEurCents, signed: true))
                        .foregroundStyle(investments.realizedEurCents < 0 ? Color.red : Color.primary)
                    ForEach(investments.latestSnapshots) { s in
                        if let v = s.valueEurCents {
                            LabeledContent(s.label.capitalized, value: Money.formatEuro(cents: v))
                        }
                    }
                } header: { Text("Summary") }

                AllocationSection(positions: investments.positions)

                Section {
                    ForEach(investments.positions) { p in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.symbol).font(.body.weight(.semibold))
                                Text(p.name == p.symbol ? p.isin : p.name)
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(Money.formatEuro(cents: p.costEurCents)).monospacedDigit()
                                Text(String(format: "%.4f units", p.units)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: { Text("Holdings (at cost)") } footer: {
                    Text("Values are the ones printed on your latest Revolut statement. The app does not connect to Revolut and has no live prices, so holdings show what you paid. To update, send Claude a new consolidated statement.")
                }
            }
        }
        .navigationTitle("Investments")
        .navigationBarTitleDisplayMode(.inline)
        .task { await investments.refresh() }
        .refreshable { await investments.refresh() }
    }
}
