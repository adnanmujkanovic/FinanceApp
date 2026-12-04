import SwiftUI

/// Explains what a catch-up collects, files the request, and shows its status.
struct CatchUpView: View {
    @Environment(BackfillService.self) private var backfill
    @Environment(AuthService.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @AppStorage("currentMemberID", store: AppGroup.defaults) private var currentMemberID = ""

    /// True when shown right after sign-in, with a "Not now" button.
    var offered = false

    var body: some View {
        List {
            Section {
                Label("Bank statements", systemImage: "doc.text")
                Label("Card receipts (Monri, CorvusPay)", systemImage: "creditcard")
                Label("Bills and payment notices", systemImage: "envelope")
            } header: {
                Text("What gets collected from your email")
            } footer: {
                Text("The last 3 months, so the app starts with a real picture: what you spend, which bills repeat, and what is still unpaid. Nothing is added twice, and large transfers wait for your decision.")
            }

            Section {
                Label("Text messages", systemImage: "message")
                    .foregroundStyle(.secondary)
            } header: { Text("What cannot be collected") } footer: {
                Text("iPhone does not let apps read your past text messages. The monthly statements list every transaction anyway, and new bank texts can be logged from now on with the Shortcuts action.")
            }

            Section("Status") {
                statusRow
                if let error = backfill.lastError {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }
                if backfill.latest?.status == "requested" || backfill.latest == nil {
                    Text("Claude does this from your Claude project, where your email is connected. After you start it, open that project and say: run the catch-up.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }

            Section {
                Button {
                    Task { await backfill.request(months: 3, memberID: UUID(uuidString: currentMemberID)) }
                } label: {
                    HStack { Spacer(); if backfill.isWorking { ProgressView() } else { Text(buttonTitle).bold() }; Spacer() }
                }
                .disabled(backfill.isWorking || backfill.isActive || !auth.hasHousehold)
                if offered {
                    Button("Not now") { dismiss() }.foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Catch up")
        .navigationBarTitleDisplayMode(.inline)
        .task { await backfill.refresh() }
        .refreshable { await backfill.refresh() }
    }

    private var buttonTitle: String {
        guard let r = backfill.latest else { return "Collect the past 3 months" }
        return r.status == "done" || r.status == "failed" ? "Run it again" : "Requested"
    }

    @ViewBuilder
    private var statusRow: some View {
        if let r = backfill.latest {
            switch r.status {
            case "requested":
                Label("Waiting for Claude to start (asked \(r.requestedAt.formatted(.relative(presentation: .named))))", systemImage: "hourglass")
            case "running":
                Label("Collecting now…", systemImage: "arrow.triangle.2.circlepath")
            case "done":
                VStack(alignment: .leading, spacing: 4) {
                    Label("Done \(r.finishedAt?.formatted(.relative(presentation: .named)) ?? "")", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    if let s = r.summary { Text(summaryText(s)).font(.footnote).foregroundStyle(.secondary) }
                }
            default:
                Label("The last attempt failed. You can run it again.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
        } else {
            Label("Not started", systemImage: "circle.dashed")
        }
    }

    private func summaryText(_ s: BackfillService.Summary) -> String {
        var parts: [String] = []
        if let n = s.statements { parts.append("\(n) statements") }
        if let n = s.receipts { parts.append("\(n) receipts") }
        if let n = s.bills { parts.append("\(n) bills") }
        if let n = s.orders { parts.append("\(n) payment notices") }
        if let n = s.imported { parts.append("\(n) entries added") }
        if let n = s.heldForReview, n > 0 { parts.append("\(n) held for your review") }
        let line = parts.joined(separator: ", ")
        return [line, s.note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}
