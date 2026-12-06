import Foundation
import SwiftData

/// Household setup flows. A phone seeds its own starter data on first launch; once it joins a
/// household that already has data, the local seed is replaced by the household's rows and any
/// entries logged in the meantime are re-pointed by category/account name.
extension SyncEngine {
    private static var currentMemberKey: String { "currentMemberID" }

    /// Sign-in finished: reattach to the household this Apple ID already belongs to (second phone, reinstall).
    /// Returns false when the user has no household yet and must create or join one.
    @discardableResult
    func attachExistingHousehold(context: ModelContext) async throws -> Bool {
        guard let row = try await auth.findExistingMembership() else { return false }
        let remap = captureAndReset(context: context)
        AppGroup.defaults.set(row.id.uuidString, forKey: Self.currentMemberKey)
        await auth.adopt(householdID: row.householdId)
        await syncNow()
        applyRemap(remap, memberID: row.id, context: context)
        requestSync()
        return true
    }

    /// First phone: the local seed becomes the household's data.
    func createHousehold(name: String, memberName: String, context: ModelContext) async throws {
        let member = currentMember(in: context)
        member.name = memberName
        member.updatedAt = .now
        member.needsSync = true
        try context.save()
        try await auth.createHousehold(name: name, memberID: member.id, memberName: memberName)
        await syncNow()
    }

    /// Partner's phone: swap the local seed for the household's data.
    func joinHousehold(code: String, memberName: String, context: ModelContext) async throws {
        let newMemberID = UUID()
        let remap = captureAndReset(context: context)
        do {
            try await auth.joinHousehold(code: code, memberID: newMemberID, memberName: memberName)
        } catch {
            // Joining failed (bad code): put a fresh seed back so the app keeps working.
            AppGroup.defaults.removeObject(forKey: Self.currentMemberKey)
            Seeder.seedIfNeeded(in: context)
            applyRemap(remap, memberID: nil, context: context)
            throw error
        }
        AppGroup.defaults.set(newMemberID.uuidString, forKey: Self.currentMemberKey)
        await syncNow()
        applyRemap(remap, memberID: newMemberID, context: context)
        requestSync()
    }

    // MARK: - Local seed swap

    struct Remap {
        var categoryNames: [UUID: String] = [:]
        var accountNames: [UUID: String] = [:]
    }

    private func currentMember(in context: ModelContext) -> Member {
        let members = (try? context.fetch(FetchDescriptor<Member>())) ?? []
        if let id = AppGroup.defaults.string(forKey: Self.currentMemberKey).flatMap(UUID.init(uuidString:)),
           let m = members.first(where: { $0.id == id }) { return m }
        if let first = members.first { return first }
        let m = Member(name: "Me")
        context.insert(m)
        AppGroup.defaults.set(m.id.uuidString, forKey: Self.currentMemberKey)
        return m
    }

    /// Remembers what local entries pointed at (by name), then deletes the local reference data.
    /// Entries themselves are kept and marked dirty so they upload under the household.
    private func captureAndReset(context: ModelContext) -> Remap {
        var remap = Remap()
        for c in (try? context.fetch(FetchDescriptor<ExpenseCategory>())) ?? [] {
            remap.categoryNames[c.id] = c.name
            context.delete(c)
        }
        for a in (try? context.fetch(FetchDescriptor<Account>())) ?? [] {
            remap.accountNames[a.id] = a.name
            context.delete(a)
        }
        for m in (try? context.fetch(FetchDescriptor<Member>())) ?? [] { context.delete(m) }
        for m in (try? context.fetch(FetchDescriptor<CategoryMemory>())) ?? [] { context.delete(m) }
        for r in (try? context.fetch(FetchDescriptor<KeywordRule>())) ?? [] { context.delete(r) }
        for p in (try? context.fetch(FetchDescriptor<Pot>())) ?? [] { context.delete(p) }
        for p in (try? context.fetch(FetchDescriptor<PlannedPayment>())) ?? [] { context.delete(p) }
        for e in (try? context.fetch(FetchDescriptor<FamilyEvent>())) ?? [] { context.delete(e) }
        for x in (try? context.fetch(FetchDescriptor<ShoppingItem>())) ?? [] { context.delete(x) }
        for x in (try? context.fetch(FetchDescriptor<FamilyTask>())) ?? [] { context.delete(x) }
        for x in (try? context.fetch(FetchDescriptor<MealEntry>())) ?? [] { context.delete(x) }
        for x in (try? context.fetch(FetchDescriptor<SharedCost>())) ?? [] { context.delete(x) }
        for x in (try? context.fetch(FetchDescriptor<Property>())) ?? [] { context.delete(x) }
        for x in (try? context.fetch(FetchDescriptor<Expectation>())) ?? [] { context.delete(x) }
        for x in (try? context.fetch(FetchDescriptor<PocketEntry>())) ?? [] { context.delete(x) }
        for x in (try? context.fetch(FetchDescriptor<Routine>())) ?? [] { context.delete(x) }
        for x in (try? context.fetch(FetchDescriptor<FamilyRecord>())) ?? [] { context.delete(x) }
        for x in (try? context.fetch(FetchDescriptor<FamilyDocument>())) ?? [] { context.delete(x) }
        try? context.save()
        // The old cursors point at a different household's rows; start the pull from scratch.
        for key in AppGroup.defaults.dictionaryRepresentation().keys where key.hasPrefix("pull.") {
            AppGroup.defaults.removeObject(forKey: key)
        }
        return remap
    }

    private func applyRemap(_ remap: Remap, memberID: UUID?, context: ModelContext) {
        let cats = (try? context.fetch(FetchDescriptor<ExpenseCategory>())) ?? []
        let accounts = (try? context.fetch(FetchDescriptor<Account>())) ?? []
        let catByName = Dictionary(cats.map { ($0.name, $0.id) }, uniquingKeysWith: { a, _ in a })
        let accByName = Dictionary(accounts.map { ($0.name, $0.id) }, uniquingKeysWith: { a, _ in a })
        let validCats = Set(cats.map(\.id))
        let validAccounts = Set(accounts.map(\.id))

        for e in (try? context.fetch(FetchDescriptor<Expense>())) ?? [] {
            var changed = false
            if let old = e.categoryID, !validCats.contains(old) {
                e.categoryID = remap.categoryNames[old].flatMap { catByName[$0] }
                changed = true
            }
            if let old = e.accountID, !validAccounts.contains(old) {
                e.accountID = remap.accountNames[old].flatMap { accByName[$0] }
                changed = true
            }
            if let memberID, e.memberID != memberID {
                e.memberID = memberID
                changed = true
            }
            if changed { ExpenseStore.touch(e) }
        }
        for i in (try? context.fetch(FetchDescriptor<Income>())) ?? [] {
            var changed = false
            if let old = i.accountID, !validAccounts.contains(old) {
                i.accountID = remap.accountNames[old].flatMap { accByName[$0] }
                changed = true
            }
            if let memberID, i.memberID != memberID {
                i.memberID = memberID
                changed = true
            }
            if changed { i.updatedAt = .now; i.needsSync = true }
        }
        for s in (try? context.fetch(FetchDescriptor<IncomeSource>())) ?? [] {
            var changed = false
            if let old = s.accountID, !validAccounts.contains(old) {
                s.accountID = remap.accountNames[old].flatMap { accByName[$0] }
                changed = true
            }
            if let memberID, s.memberID != memberID { s.memberID = memberID; changed = true }
            if changed { s.updatedAt = .now; s.needsSync = true }
        }
        for l in (try? context.fetch(FetchDescriptor<Loan>())) ?? [] {
            if let old = l.accountID, !validAccounts.contains(old) {
                l.accountID = remap.accountNames[old].flatMap { accByName[$0] }
                l.updatedAt = .now; l.needsSync = true
            }
        }
        Seeder.seedKeywordRules(in: context)
        try? context.save()
    }
}
