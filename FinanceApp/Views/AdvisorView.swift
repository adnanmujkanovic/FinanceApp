import SwiftUI

struct AdvisorView: View {
    @Environment(AdvisorService.self) private var advisor

    private func icon(_ kind: String) -> (name: String, color: Color) {
        switch kind {
        case "warning": ("exclamationmark.triangle.fill", .orange)
        case "debt": ("creditcard.fill", .red)
        case "saving": ("banknote.fill", .green)
        case "spending": ("cart.fill", .blue)
        case "bill": ("doc.text.fill", .purple)
        case "goal": ("target", .teal)
        default: ("lightbulb.fill", .yellow)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let report = advisor.latest {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Where you stand").font(.headline)
                        Text(report.summary).font(.body)
                        Text("Written \(report.createdAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .card()

                    ForEach(report.items) { item in
                        let look = icon(item.kind)
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: look.name).foregroundStyle(look.color).font(.title3).frame(width: 28)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title).font(.subheadline.weight(.semibold))
                                Text(item.detail).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .card()
                    }

                    if !report.split.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Suggested monthly split").font(.headline)
                            ForEach(report.split) { line in
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text(line.label)
                                        Spacer()
                                        Text(Money.format(fening: Int((line.amountKm * 100).rounded()))).monospacedDigit()
                                    }
                                    if let note = line.note, !note.isEmpty {
                                        Text(note).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        .card()
                    }

                    Text("These are suggestions to help you decide, not financial advice. Claude only sees what is in the app, so a missing account or an unlabelled transfer can skew them.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    ContentUnavailableView {
                        Label("No review yet", systemImage: "sparkles")
                    } description: {
                        Text(advisor.loaded
                             ? "Ask Claude to look at your accounts, loans, cards and goals."
                             : "Pull down to refresh.")
                    }
                }

                if let err = advisor.lastError {
                    Text(err).font(.caption).foregroundStyle(.red)
                }

                Button {
                    Task { await advisor.generate() }
                } label: {
                    HStack {
                        if advisor.isWorking { ProgressView() }
                        Text(advisor.isWorking ? "Claude is reading your numbers…" : (advisor.latest == nil ? "Review my money" : "Review again"))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(advisor.isWorking)
            }
            .padding(16)
            .readableWidth()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Advisor")
        .navigationBarTitleDisplayMode(.inline)
        .task { await advisor.refresh() }
        .refreshable { await advisor.refresh() }
    }
}
