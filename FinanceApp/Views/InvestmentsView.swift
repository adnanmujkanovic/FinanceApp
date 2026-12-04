import SwiftUI

struct InvestmentsView: View {
    @Environment(InvestmentsService.self) private var investments
    @State private var adding: AddInvestmentSheet.Start?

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
                            Button { adding = .init(platform: s.platform, name: s.label) } label: {
                                LabeledContent(s.label.capitalized, value: Money.formatEuro(cents: v))
                            }
                            .foregroundStyle(.primary)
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
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { adding = .init(platform: "", name: "") } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add investment")
            }
        }
        .sheet(item: $adding) { AddInvestmentSheet(start: $0) }
        .task { await investments.refresh() }
        .refreshable { await investments.refresh() }
    }
}


/// Add something you hold yourself, or tap an existing row to update what it is worth today.
struct AddInvestmentSheet: View {
    struct Start: Identifiable {
        let platform: String
        let name: String
        var id: String { platform + "/" + name }
    }

    let start: Start
    @Environment(\.dismiss) private var dismiss
    @Environment(InvestmentsService.self) private var investments

    @State private var platform = ""
    @State private var name = ""
    @State private var units = ""
    @State private var cost = ""
    @State private var value = ""
    @State private var saving = false
    @State private var error: String?

    private func number(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".")) }
    private var valid: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && (number(value) ?? 0) > 0 }
    private var updating: Bool { !start.name.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Where (Revolut, a bank, a broker)", text: $platform).disabled(updating)
                    TextField("What (Nvidia, S&P 500 fund, gold)", text: $name).disabled(updating)
                }
                Section {
                    TextField("Worth today, in euro", text: $value).keyboardType(.decimalPad)
                    if !updating {
                        TextField("Paid in total, in euro (optional)", text: $cost).keyboardType(.decimalPad)
                        TextField("Units or shares (optional)", text: $units).keyboardType(.decimalPad)
                    }
                } footer: { Text("There is no live price. Update the value now and then; the Home balance uses the last value you saved.") }
                if let error { Text(error).foregroundStyle(.red).font(.footnote) }
            }
            .navigationTitle(updating ? "Update value" : "Add investment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : "Save") { Task { await save() } }.disabled(!valid || saving)
                }
            }
            .onAppear { platform = start.platform; name = start.name }
        }
    }

    private func save() async {
        saving = true; error = nil
        defer { saving = false }
        do {
            try await investments.addManual(
                platform: platform.isEmpty ? "manual" : platform, name: name, units: updating ? nil : number(units),
                costEur: updating ? nil : number(cost), valueEur: number(value) ?? 0)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
