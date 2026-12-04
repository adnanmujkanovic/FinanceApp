import SwiftUI
import SwiftData

/// The homes and apartments the household owns, with an estimated value (size x price per m2).
struct PropertiesView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Property> { !$0.deleted }, sort: \Property.name) private var properties: [Property]
    @Query(filter: #Predicate<Expense> { !$0.deleted }) private var expenses: [Expense]
    @State private var editing: Property?
    @State private var adding = false

    private static let statusLabels = ["home": "We live here", "rented": "Rented out", "empty": "Empty"]

    private static func detail(_ p: Property) -> String {
        let size = p.areaM2.isFinite ? Int(p.areaM2) : 0
        let unit = p.currency == "EUR" ? "€" : "KM"
        let status = statusLabels[p.status] ?? p.status
        return "\(size) m² · \(p.pricePerM2) \(unit)/m² · \(status)"
    }

    /// What was actually spent on a property this year: entries tagged with its name (label) or naming it.
    private func spentThisYear(_ p: Property) -> Int {
        let key = TextNormalizer.normalize(p.name)
        guard !key.isEmpty else { return 0 }
        return expenses.filter { e in
            !e.isTransfer && Calendar.current.isDate(e.occurredAt, equalTo: .now, toGranularity: .year)
                && (e.labels.contains { TextNormalizer.normalize($0) == key } || TextNormalizer.normalize(e.item).contains(key))
        }.reduce(0) { $0 + $1.amountFening }
    }

    var body: some View {
        List {
            Section {
                ForEach(properties) { p in
                    Button { editing = p } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name).foregroundStyle(.primary)
                                Text(Self.detail(p))
                                    .font(.caption).foregroundStyle(.secondary)
                                if let g = p.grossYieldPercent, let n = p.netYieldPercent {
                                    Text("Rent \(Money.format(fening: p.monthlyRentFening))/month · yield \(g.formatted(.number.precision(.fractionLength(1))))% gross, \(n.formatted(.number.precision(.fractionLength(1))))% net")
                                        .font(.caption).foregroundStyle(.green)
                                }
                                let spent = spentThisYear(p)
                                if spent > 0 {
                                    Text("Spent on it this year: \(Money.format(fening: spent))" +
                                         (p.monthlyRentFening > 0 ? " · real result \(Money.format(fening: p.monthlyRentFening * 12 - spent))" : ""))
                                        .font(.caption).foregroundStyle(.orange)
                                }
                            }
                            Spacer()
                            Text(Money.format(fening: p.valueFening)).monospacedDigit().foregroundStyle(.primary)
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            p.deleted = true; p.updatedAt = .now; p.needsSync = true; try? context.save()
                        } label: { Label("Delete", systemImage: "trash") }
                    }
                }
                if properties.isEmpty { Text("No property yet.").foregroundStyle(.secondary) }
            } footer: {
                Text("Estimates only. Update the price per m² now and then; it feeds the Home balance. To track what you really spend on a property, add its name as a label on the expense (for example Avenija) or write it in the item.")
            }

            let rented = properties.filter { $0.monthlyRentFening > 0 }
            if !rented.isEmpty {
                Section("Rental income") {
                    LabeledContent("Rent per month", value: Money.format(fening: rented.reduce(0) { $0 + $1.monthlyRentFening }))
                    LabeledContent("Yearly costs", value: "-" + Money.format(fening: rented.reduce(0) { $0 + $1.yearlyCostsFening }))
                    LabeledContent("Kept per year") {
                        Text(Money.format(fening: rented.reduce(0) { $0 + $1.netIncomeYearFening })).bold().foregroundStyle(.green)
                    }
                }
            }
        }
        .navigationTitle("Properties")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add property") } }
        .sheet(isPresented: $adding) { PropertyEditor(property: nil) }
        .sheet(item: $editing) { PropertyEditor(property: $0) }
    }
}

struct PropertyEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let property: Property?

    @State private var name = ""
    @State private var area = ""
    @State private var price = ""
    @State private var currency = "BAM"
    @State private var status = "home"
    @State private var rent = 0
    @State private var yearlyCosts = 0

    private var valid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && Double(area.replacingOccurrences(of: ",", with: ".")) != nil
            && Int(price) != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                TextField("Size in m²", text: $area).keyboardType(.decimalPad)
                TextField("Price per m²", text: $price).keyboardType(.numberPad)
                Picker("Currency", selection: $currency) {
                    Text("KM").tag("BAM")
                    Text("Euro").tag("EUR")
                }
                .pickerStyle(.segmented)
                Picker("Status", selection: $status) {
                    Text("We live here").tag("home")
                    Text("Rented out").tag("rented")
                    Text("Empty").tag("empty")
                }
                Section {
                    LabeledContent("Rent per month") { MoneyField(title: "0 KM", fening: $rent) }
                    LabeledContent("Costs per year") { MoneyField(title: "0 KM", fening: $yearlyCosts) }
                } header: { Text("Rent (in KM)") } footer: {
                    Text("Costs you pay yourself: property tax, insurance, repairs. If the tenant pays the bills, leave them out.")
                }
            }
            .navigationTitle(property == nil ? "New property" : "Edit property")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(!valid) }
            }
            .onAppear {
                guard let p = property else { return }
                name = p.name; area = String(p.areaM2.formatted()); price = String(p.pricePerM2)
                currency = p.currency; status = p.status
                rent = p.monthlyRentFening; yearlyCosts = p.yearlyCostsFening
            }
        }
    }

    private func save() {
        let a = Double(area.replacingOccurrences(of: ",", with: ".")) ?? 0
        let pr = Int(price) ?? 0
        let n = name.trimmingCharacters(in: .whitespaces)
        if let p = property {
            p.name = n; p.areaM2 = a; p.pricePerM2 = pr; p.currency = currency; p.status = status
            p.monthlyRentFening = rent; p.yearlyCostsFening = yearlyCosts
            p.updatedAt = .now; p.needsSync = true
        } else {
            let created = Property(name: n, areaM2: a, pricePerM2: pr, currency: currency, status: status)
            created.monthlyRentFening = rent; created.yearlyCostsFening = yearlyCosts
            context.insert(created)
        }
        try? context.save()
        dismiss()
    }
}
