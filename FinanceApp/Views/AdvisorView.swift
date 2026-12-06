import SwiftUI

struct AdvisorView: View {
    @Environment(AdvisorService.self) private var advisor
    @State private var question = ""
    @FocusState private var asking: Bool

    private static let suggestions = [
        "Where did I mess up yesterday?",
        "What did we spend most on this week?",
        "Which small buys are adding up?",
        "Can I afford 200 KM for something fun this month?",
    ]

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

    private var askSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Ask Claude", systemImage: "bubble.left.and.text.bubble.right").font(.headline).foregroundStyle(Palette.forest)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Self.suggestions, id: \.self) { s in
                        Button { send(s) } label: {
                            Text(s).font(.footnote.weight(.semibold)).padding(.horizontal, 12).frame(minHeight: 44)
                                .background(Capsule().fill(Palette.forest.opacity(0.12))).foregroundStyle(Palette.forest)
                        }
                        .buttonStyle(.plain).disabled(advisor.isAsking)
                    }
                }
            }
            ForEach(advisor.exchanges) { e in
                VStack(alignment: .leading, spacing: 6) {
                    Text(e.question).font(.subheadline.weight(.heavy))
                    if let a = e.answer {
                        Text(a).font(.subheadline).foregroundStyle(e.failed ? Palette.terracotta : Palette.ink)
                            .textSelection(.enabled)
                    } else {
                        HStack(spacing: 8) { ProgressView(); Text("Reading your spending…").foregroundStyle(Palette.muted) }
                            .font(.subheadline)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.sand))
            }
            HStack(spacing: 8) {
                TextField("Ask about your money…", text: $question, axis: .vertical)
                    .lineLimit(1...3).focused($asking).submitLabel(.send).onSubmit { send(question) }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.sand))
                Button { send(question) } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 34))
                        .foregroundStyle(question.trimmingCharacters(in: .whitespaces).isEmpty || advisor.isAsking ? Palette.line : Palette.forest)
                        .frame(width: 44, height: 44)
                }
                .disabled(question.trimmingCharacters(in: .whitespaces).isEmpty || advisor.isAsking)
                .accessibilityLabel("Send question")
            }
        }
        .card()
    }

    private func send(_ text: String) {
        let q = text
        question = ""
        asking = false
        Task { await advisor.ask(q) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                askSection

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
        .scrollDismissesKeyboard(.interactively)
        .sandBackground()
        .navigationTitle("Advisor")
        .navigationBarTitleDisplayMode(.inline)
        .task { await advisor.refresh() }
        .refreshable { await advisor.refresh() }
    }
}
