import Foundation
import Observation

/// The AI money review. A report is written by the `advise` Edge Function (the phone never holds the Anthropic key)
/// and stored in Supabase, so both phones see the same latest report.
@Observable
@MainActor
final class AdvisorService {
    struct Item: Decodable, Identifiable {
        let kind: String
        let title: String
        let detail: String
        var id: String { kind + title }
    }

    struct SplitLine: Decodable, Identifiable {
        let label: String
        let amountKm: Double
        let note: String?
        var id: String { label }
    }

    struct Report: Decodable, Identifiable {
        let id: UUID
        let createdAt: Date
        let summary: String
        let items: [Item]
        let split: [SplitLine]
    }

    private(set) var latest: Report?
    private(set) var isWorking = false
    private(set) var loaded = false
    var lastError: String?

    private let auth: AuthService
    init(auth: AuthService) { self.auth = auth }

    /// A new report is worth asking for once the newest one is a week old.
    var isStale: Bool {
        guard let latest else { return true }
        return Date.now.timeIntervalSince(latest.createdAt) > 7 * 24 * 3600
    }

    func refresh() async {
        guard let hid = auth.householdID, let token = try? await auth.validAccessToken() else { return }
        let query = [
            URLQueryItem(name: "household_id", value: "eq.\(hid.uuidString.lowercased())"),
            URLQueryItem(name: "order", value: "created_at.desc"),
            URLQueryItem(name: "limit", value: "1"),
        ]
        if let data = try? await SupabaseAPI.send("GET", path: "rest/v1/advice", query: query, token: token),
           let rows = try? SyncCoding.decoder.decode([Report].self, from: data) {
            latest = rows.first
        }
        loaded = true
    }

    struct Exchange: Identifiable {
        let id = UUID()
        let question: String
        var answer: String?
        var failed = false
    }

    /// Questions asked this session, newest last.
    private(set) var exchanges: [Exchange] = []
    private(set) var isAsking = false

    /// "Where did I mess up yesterday?" Claude reads the snapshot and the last weeks of spending and answers.
    func ask(_ question: String) async {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !isAsking, let hid = auth.householdID else { return }
        isAsking = true
        let history = exchanges.compactMap { e in e.answer.map { ["q": e.question, "a": $0] } }
        exchanges.append(Exchange(question: q))
        let index = exchanges.count - 1
        defer { isAsking = false }
        do {
            let token = try await auth.validAccessToken()
            let day = DateFormatter()
            day.dateFormat = "yyyy-MM-dd"
            day.locale = Locale(identifier: "en_US_POSIX")
            let payload: [String: Any] = [
                "household_id": hid.uuidString.lowercased(), "question": q,
                "today": day.string(from: .now), "history": history,
            ]
            let data = try await SupabaseAPI.send("POST", path: "functions/v1/ask",
                                                  body: try JSONSerialization.data(withJSONObject: payload), token: token)
            let answer = (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["answer"] as? String
            exchanges[index].answer = answer ?? "No answer came back."
            exchanges[index].failed = answer == nil
        } catch {
            exchanges[index].answer = error.localizedDescription
            exchanges[index].failed = true
        }
    }

    /// Asks Claude for a fresh review (takes up to about half a minute) and shows it.
    func generate() async {
        guard !isWorking, let hid = auth.householdID else { return }
        isWorking = true
        lastError = nil
        defer { isWorking = false }
        do {
            let token = try await auth.validAccessToken()
            let body = try JSONSerialization.data(withJSONObject: ["household_id": hid.uuidString.lowercased()])
            _ = try await SupabaseAPI.send("POST", path: "functions/v1/advise", body: body, token: token)
            await refresh()
        } catch {
            lastError = error.localizedDescription
        }
    }
}
