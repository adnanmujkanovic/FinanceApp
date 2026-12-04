import Foundation
import Network
import Observation
import SwiftData

/// Local-first sync: every save lands in SwiftData first, then rows flagged `needsSync` are upserted
/// to Supabase and newer remote rows are merged in. Conflicts resolve by latest `updated_at` per row
/// (the server also enforces this with the keep_newer trigger).
@Observable
@MainActor
final class SyncEngine {
    enum Status: Equatable {
        case idle
        case syncing
        case offline
        case failed(String)
    }

    private(set) var status: Status = .idle
    private(set) var lastSyncAt: Date?
    private(set) var isOnline = true

    let auth: AuthService
    private let container: ModelContainer
    private var running = false
    private var runAgain = false
    private var debounce: Task<Void, Never>?
    private let monitor = NWPathMonitor()
    private static let pageSize = 1000
    /// Tolerance so a row echoed back by the server (millisecond precision) never looks newer.
    private static let epsilon: TimeInterval = 0.002

    init(auth: AuthService, container: ModelContainer) {
        self.auth = auth
        self.container = container
        lastSyncAt = AppGroup.defaults.object(forKey: "lastSyncAt") as? Date
    }

    // MARK: Triggers

    /// Call once at launch: watches connectivity and local saves.
    func start() {
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                guard let self else { return }
                let online = path.status == .satisfied
                let cameOnline = online && !self.isOnline
                self.isOnline = online
                if !online, self.status != .syncing { self.status = .offline }
                if cameOnline { self.requestSync() }
            }
        }
        monitor.start(queue: DispatchQueue(label: "sync.network"))

        NotificationCenter.default.addObserver(
            forName: ModelContext.didSave, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.requestSync(after: 1.5) }
        }
        requestSync()
    }

    /// Debounced; safe to call as often as you like.
    func requestSync(after delay: TimeInterval = 0.3) {
        guard auth.isSignedIn, auth.hasHousehold else { return }
        debounce?.cancel()
        debounce = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await self?.syncNow()
        }
    }

    // MARK: Sync

    func syncNow() async {
        guard auth.isSignedIn, let household = auth.householdID else { return }
        guard isOnline else { status = .offline; return }
        if running { runAgain = true; return }
        running = true
        status = .syncing
        defer { running = false }

        repeat {
            runAgain = false
            let context = ModelContext(container)
            context.autosaveEnabled = false
            resetCursorsIfStoreWasWiped(household: household, context: context)
            do {
                try await push(household: household, context: context)
                try await pull(household: household, context: context)
                try context.save()
                await categorizePending(context: context)
                lastSyncAt = .now
                AppGroup.defaults.set(lastSyncAt, forKey: "lastSyncAt")
                status = .idle
                ExpenseStore.reloadWidgets()
            } catch let e as APIError where e.status == 0 {
                status = .offline
            } catch is URLError {
                status = .offline
            } catch {
                status = .failed(error.localizedDescription)
            }
        } while runAgain && status == .idle
    }

    // MARK: Push

    private func push(household: UUID, context: ModelContext) async throws {
        let token = try await auth.validAccessToken()

        try await pushTable("members", Member.self, context, token) { $0.dto(household) }
        try await pushTable("accounts", Account.self, context, token) { $0.dto(household) }
        try await pushTable("categories", ExpenseCategory.self, context, token) { $0.dto(household) }
        try await pushTable("pots", Pot.self, context, token) { $0.dto(household) }
        try await pushTable("family_events", FamilyEvent.self, context, token) { $0.dto(household) }
        try await pushTable("shopping_items", ShoppingItem.self, context, token) { $0.dto(household) }
        try await pushTable("family_tasks", FamilyTask.self, context, token) { $0.dto(household) }
        try await pushTable("shared_costs", SharedCost.self, context, token) { $0.dto(household) }
        try await pushTable("properties", Property.self, context, token) { $0.dto(household) }
        try await pushTable("pocket_entries", PocketEntry.self, context, token) { $0.dto(household) }
        try await pushTable("family_records", FamilyRecord.self, context, token) { $0.dto(household) }
        try await pushTable("routines", Routine.self, context, token) { $0.dto(household) }
        try await pushTable("expectations", Expectation.self, context, token) { $0.dto(household) }
        try await pushTable("meal_entries", MealEntry.self, context, token) { $0.dto(household) }
        try await pushTable("family_documents", FamilyDocument.self, context, token) { $0.dto(household) }
        try await pushTable("planned_payments", PlannedPayment.self, context, token) { $0.dto(household) }
        try await pushTable("bill_inbox", BillInboxItem.self, context, token) { $0.dto(household) }
        try await pushTable("income_sources", IncomeSource.self, context, token) { $0.dto(household) }
        try await pushTable("loans", Loan.self, context, token) { $0.dto(household) }
        try await pushTable("incomes", Income.self, context, token) { $0.dto(household) }
        try await pushTable("expenses", Expense.self, context, token) { $0.dto(household) }
        try await pushTable("category_memory", CategoryMemory.self, context, token, onConflict: "household_id,normalized_item") {
            $0.dto(household)
        }
    }

    /// Anything with a needsSync flag; abstracts over the models for the generic push.
    private func pushTable<M: PersistentModel & SyncFlagged, D: Encodable>(
        _ table: String,
        _ type: M.Type,
        _ context: ModelContext,
        _ token: String,
        onConflict: String = "id",
        map: (M) -> D
    ) async throws {
        // A home-display tablet never sends or receives money tables.
        if HomeMode.enabled && HomeMode.moneyTables.contains(table) { return }
        // Filtered in memory: #Predicate cannot see through the generic SyncFlagged requirement.
        let dirty = try context.fetch(FetchDescriptor<M>()).filter { $0.needsSync }
        guard !dirty.isEmpty else { return }

        let snapshot = dirty.map { ($0, $0.updatedAt) }
        for chunk in stride(from: 0, to: dirty.count, by: 200).map({ Array(dirty[$0 ..< min($0 + 200, dirty.count)]) }) {
            let body = try SyncCoding.encoder.encode(chunk.map(map))
            _ = try await SupabaseAPI.send(
                "POST", path: "rest/v1/\(table)",
                query: [URLQueryItem(name: "on_conflict", value: onConflict)],
                body: body, token: token,
                headers: ["Prefer": "resolution=merge-duplicates,return=minimal"]
            )
        }
        // Rows edited while the request was in flight stay dirty.
        for (row, sentAt) in snapshot where row.updatedAt == sentAt { row.needsSync = false }
    }

    // MARK: Pull

    /// After a reinstall the pull bookmarks can survive (shared App Group storage) while the local database is
    /// empty, so only brand-new rows would be downloaded. An empty store means: download everything again.
    private func resetCursorsIfStoreWasWiped(household: UUID, context: ModelContext) {
        guard !HomeMode.enabled else { return }
        let expenses = (try? context.fetchCount(FetchDescriptor<Expense>())) ?? 0
        let accounts = (try? context.fetchCount(FetchDescriptor<Account>())) ?? 0
        let events = (try? context.fetchCount(FetchDescriptor<FamilyEvent>())) ?? 0
        guard expenses == 0, accounts == 0, events == 0 else { return }
        for key in AppGroup.defaults.dictionaryRepresentation().keys where key.hasPrefix("pull.") {
            AppGroup.defaults.removeObject(forKey: key)
        }
    }

    private func pull(household: UUID, context: ModelContext) async throws {
        let token = try await auth.validAccessToken()

        try await pullTable("members", MemberDTO.self, context, token, household,
                            key: { $0.id }, existing: Member.self,
                            make: { Member($0) }, update: { $0.apply($1) }, stamp: { $0.updatedAt })
        try await pullTable("accounts", AccountDTO.self, context, token, household,
                            key: { $0.id }, existing: Account.self,
                            make: { Account($0) }, update: { $0.apply($1) }, stamp: { $0.updatedAt })
        try await pullTable("categories", CategoryDTO.self, context, token, household,
                            key: { $0.id }, existing: ExpenseCategory.self,
                            make: { ExpenseCategory($0) }, update: { $0.apply($1) }, stamp: { $0.updatedAt })
        try await pullTable("pots", PotDTO.self, context, token, household,
                            key: { $0.id }, existing: Pot.self,
                            make: { Pot($0) }, update: { $0.apply($1) }, stamp: { $0.updatedAt })
        try await pullTable("family_events", FamilyEventDTO.self, context, token, household,
                            key: { $0.id }, existing: FamilyEvent.self,
                            make: { FamilyEvent($0) }, update: { $0.apply($1) }, stamp: { $0.updatedAt })
        try await pullTable("shopping_items", ShoppingItemDTO.self, context, token, household,
                            key: { $0.id }, existing: ShoppingItem.self,
                            make: { ShoppingItem($0) }, update: { $0.apply($1) }, stamp: { $0.updatedAt })
        try await pullTable("family_tasks", FamilyTaskDTO.self, context, token, household,
                            key: { $0.id }, existing: FamilyTask.self,
                            make: { FamilyTask($0) }, update: { $0.apply($1) }, stamp: { $0.updatedAt })
        try await pullTable("shared_costs", SharedCostDTO.self, context, token, household,
                            key: { $0.id }, existing: SharedCost.self,
                            make: { SharedCost($0) }, update: { $0.apply($1) }, stamp: { $0.updatedAt })
        try await pullTable("properties", PropertyDTO.self, context, token, household,
                            key: { $0.id }, existing: Property.self,
                            make: { Property($0) }, update: { $0.apply($1) }, stamp: { $0.updatedAt })
        try await pullTable("pocket_entries", PocketEntryDTO.self, context, token, household,
                            key: { $0.id }, existing: PocketEntry.self,
                            make: { PocketEntry($0) }, update: { $0.apply($1) }, stamp: { $0.updatedAt })
        try await pullTable("family_records", FamilyRecordDTO.self, context, token, household,
                            key: { $0.id }, existing: FamilyRecord.self,
                            make: { FamilyRecord($0) }, update: { $0.apply($1) }, stamp: { $0.updatedAt })
        try await pullTable("routines", RoutineDTO.self, context, token, household,
                            key: { $0.id }, existing: Routine.self,
                            make: { Routine($0) }, update: { $0.apply($1) }, stamp: { $0.updatedAt })
        try await pullTable("expectations", ExpectationDTO.self, context, token, household,
                            key: { $0.id }, existing: Expectation.self,
                            make: { Expectation($0) }, update: { $0.apply($1) }, stamp: { $0.updatedAt })
        try await pullTable("meal_entries", MealEntryDTO.self, context, token, household,
                            key: { $0.id }, existing: MealEntry.self,
                            make: { MealEntry($0) }, update: { $0.apply($1) }, stamp: { $0.updatedAt })
        try await pullTable("family_documents", FamilyDocumentDTO.self, context, token, household,
                            key: { $0.id }, existing: FamilyDocument.self,
                            make: { FamilyDocument($0) }, update: { $0.apply($1) }, stamp: { $0.updatedAt })
        try await pullTable("planned_payments", PlannedPaymentDTO.self, context, token, household,
                            key: { $0.id }, existing: PlannedPayment.self,
                            make: { PlannedPayment($0) }, update: { $0.apply($1) }, stamp: { $0.updatedAt })
        try await pullTable("bill_inbox", BillInboxDTO.self, context, token, household,
                            key: { $0.id }, existing: BillInboxItem.self,
                            make: { BillInboxItem($0) }, update: { $0.apply($1) }, stamp: { $0.updatedAt })
        try await pullTable("income_sources", IncomeSourceDTO.self, context, token, household,
                            key: { $0.id }, existing: IncomeSource.self,
                            make: { IncomeSource($0) }, update: { $0.apply($1) }, stamp: { $0.updatedAt })
        try await pullTable("loans", LoanDTO.self, context, token, household,
                            key: { $0.id }, existing: Loan.self,
                            make: { Loan($0) }, update: { $0.apply($1) }, stamp: { $0.updatedAt })
        try await pullTable("incomes", IncomeDTO.self, context, token, household,
                            key: { $0.id }, existing: Income.self,
                            make: { Income($0) }, update: { $0.apply($1) }, stamp: { $0.updatedAt })
        try await pullTable("expenses", ExpenseDTO.self, context, token, household,
                            key: { $0.id }, existing: Expense.self,
                            make: { Expense($0) }, update: { $0.apply($1) }, stamp: { $0.updatedAt })
        try await pullMemory(context, token, household)
    }

    private func cursorKey(_ table: String, _ household: UUID) -> String { "pull.\(household.uuidString).\(table)" }

    private func pullTable<D: Decodable, M: PersistentModel & SyncFlagged, K: Hashable>(
        _ table: String,
        _ dto: D.Type,
        _ context: ModelContext,
        _ token: String,
        _ household: UUID,
        key: @escaping (M) -> K,
        existing: M.Type,
        make: (D) -> M,
        update: (M, D) -> Void,
        stamp: (D) -> Date
    ) async throws where D: Identifiable, D.ID == K {
        if HomeMode.enabled && HomeMode.moneyTables.contains(table) { return }
        let cursor = cursorKey(table, household)
        let since = AppGroup.defaults.string(forKey: cursor)
        let rows: [D] = try await fetchPages(table, since: since, token: token, household: household)
        guard !rows.isEmpty else { return }

        var local: [K: M] = [:]
        for m in try context.fetch(FetchDescriptor<M>()) { local[key(m)] = m }

        var newest = since.flatMap(SyncCoding.date(from:)) ?? .distantPast
        for d in rows {
            let remoteDate = stamp(d)
            if remoteDate > newest { newest = remoteDate }
            if let m = local[d.id] {
                // Remote wins only if strictly newer; a newer local edit is pushed next round.
                if remoteDate.timeIntervalSince(m.updatedAt) > Self.epsilon { update(m, d) }
                else if abs(remoteDate.timeIntervalSince(m.updatedAt)) <= Self.epsilon { m.needsSync = false }
            } else {
                context.insert(make(d))
            }
        }
        AppGroup.defaults.set(SyncCoding.string(from: newest), forKey: cursor)
    }

    private func pullMemory(_ context: ModelContext, _ token: String, _ household: UUID) async throws {
        if HomeMode.enabled { return }
        let cursor = cursorKey("category_memory", household)
        let since = AppGroup.defaults.string(forKey: cursor)
        let rows: [MemoryDTO] = try await fetchPages("category_memory", since: since, token: token, household: household)
        guard !rows.isEmpty else { return }

        var local: [String: CategoryMemory] = [:]
        for m in try context.fetch(FetchDescriptor<CategoryMemory>()) { local[m.normalizedItem] = m }

        var newest = since.flatMap(SyncCoding.date(from:)) ?? .distantPast
        for d in rows {
            if d.updatedAt > newest { newest = d.updatedAt }
            if let m = local[d.normalizedItem] {
                if d.updatedAt.timeIntervalSince(m.updatedAt) > Self.epsilon { m.apply(d) }
            } else {
                context.insert(CategoryMemory(d))
            }
        }
        AppGroup.defaults.set(SyncCoding.string(from: newest), forKey: cursor)
    }

    private func fetchPages<D: Decodable>(_ table: String, since: String?, token: String, household: UUID) async throws -> [D] {
        var all: [D] = []
        var offset = 0
        while true {
            var query = [
                URLQueryItem(name: "household_id", value: "eq.\(household.uuidString.lowercased())"),
                URLQueryItem(name: "order", value: "updated_at.asc"),
                URLQueryItem(name: "limit", value: String(Self.pageSize)),
                URLQueryItem(name: "offset", value: String(offset)),
            ]
            // gte (not gt) so rows sharing the cursor's timestamp are never skipped; merging is idempotent.
            if let since { query.append(URLQueryItem(name: "updated_at", value: "gte.\(since)")) }
            let data = try await SupabaseAPI.send("GET", path: "rest/v1/\(table)", query: query, token: token)
            let page = try SyncCoding.decoder.decode([D].self, from: data)
            all.append(contentsOf: page)
            if page.count < Self.pageSize { break }
            offset += Self.pageSize
        }
        return all
    }

    // MARK: Claude categorization (tier 3)

    /// Entries the device could not resolve (no memory, no rule) go to the Edge Function once online.
    func categorizePending(context: ModelContext) async {
        let pending = (try? context.fetch(FetchDescriptor<Expense>(
            predicate: #Predicate { $0.deleted == false && $0.categoryID == nil && $0.item != "" }
        ))) ?? []

        // Entries created outside the app (card receipts, bank statements, payment orders) arrive uncategorized. Try the
        // family's remembered corrections and keyword rules first: they need no network and always win over a guess.
        let memory = ExpenseStore.memoryMap(in: context)
        let rules = ExpenseStore.ruleList(in: context)
        var needsClaude: [Expense] = []
        for e in pending where e.categorySource == .none {
            let r = Categorizer.resolve(item: e.item, memory: memory, rules: rules)
            if let id = r.categoryID {
                e.categoryID = id
                e.categorySource = r.source
                e.confidence = r.confidence
                ExpenseStore.touch(e)
            } else {
                needsClaude.append(e)
            }
        }
        if context.hasChanges { try? context.save() }

        guard let token = try? await auth.validAccessToken() else { return }
        for e in needsClaude.prefix(20) {
            struct Req: Encodable { let item: String; let amountFening: Int; let occurredAt: Date }
            struct Res: Decodable { let categoryId: UUID?; let confidence: Double? }
            guard let body = try? SyncCoding.encoder.encode(Req(item: e.item, amountFening: e.amountFening, occurredAt: e.occurredAt)),
                  let data = try? await SupabaseAPI.send("POST", path: "functions/v1/categorize", body: body, token: token),
                  let res = try? SyncCoding.decoder.decode(Res.self, from: data),
                  let id = res.categoryId
            else { continue }

            let confidence = res.confidence ?? 0
            e.categoryID = id
            e.categorySource = .claude
            e.confidence = confidence
            ExpenseStore.touch(e)
            // A confident answer is accepted implicitly; a low one waits for "Check" to be confirmed.
            if confidence >= Expense.checkThreshold {
                ExpenseStore.remember(item: e.item, categoryID: id, in: context)
            }
        }
        if context.hasChanges { try? context.save() }
    }
}

/// Lets the sync engine treat all synced models uniformly.
protocol SyncFlagged: AnyObject {
    var needsSync: Bool { get set }
    var updatedAt: Date { get }
}

extension Expense: SyncFlagged {}
extension ExpenseCategory: SyncFlagged {}
extension Account: SyncFlagged {}
extension Member: SyncFlagged {}
extension Pot: SyncFlagged {}
extension FamilyEvent: SyncFlagged {}
extension PlannedPayment: SyncFlagged {}
extension CategoryMemory: SyncFlagged {}
extension Income: SyncFlagged {}
extension IncomeSource: SyncFlagged {}
extension Loan: SyncFlagged {}
extension BillInboxItem: SyncFlagged {}

extension MemberDTO: Identifiable {}
extension AccountDTO: Identifiable {}
extension CategoryDTO: Identifiable {}
extension PotDTO: Identifiable {}
extension FamilyEventDTO: Identifiable {}
extension PlannedPaymentDTO: Identifiable {}
extension ExpenseDTO: Identifiable {}
extension IncomeDTO: Identifiable {}
extension IncomeSourceDTO: Identifiable {}
extension LoanDTO: Identifiable {}
extension BillInboxDTO: Identifiable {}
