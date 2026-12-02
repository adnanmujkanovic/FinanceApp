import Foundation

// Wire formats for the Supabase tables. Optional columns are encoded as explicit nulls
// (never omitted) so clearing a value on one phone clears it on the other.
// Keys are snake_cased by SyncCoding's encoder/decoder.

struct ExpenseDTO: Codable {
    var id: UUID
    var householdId: UUID
    var occurredAt: Date
    var item: String
    var amountFening: Int
    var currency: String
    var categoryId: UUID?
    var accountId: UUID?
    var memberId: UUID?
    var labels: [String]
    var note: String
    var categorySource: String
    var confidence: Double?
    var deleted: Bool
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, householdId, occurredAt, item, amountFening, currency, categoryId, accountId, memberId
        case labels, note, categorySource, confidence, deleted, updatedAt
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(householdId, forKey: .householdId)
        try c.encode(occurredAt, forKey: .occurredAt); try c.encode(item, forKey: .item)
        try c.encode(amountFening, forKey: .amountFening); try c.encode(currency, forKey: .currency)
        try c.encode(categoryId, forKey: .categoryId); try c.encode(accountId, forKey: .accountId)
        try c.encode(memberId, forKey: .memberId); try c.encode(labels, forKey: .labels)
        try c.encode(note, forKey: .note); try c.encode(categorySource, forKey: .categorySource)
        try c.encode(confidence, forKey: .confidence); try c.encode(deleted, forKey: .deleted)
        try c.encode(updatedAt, forKey: .updatedAt)
    }
}

struct CategoryDTO: Codable {
    var id: UUID
    var householdId: UUID
    var name: String
    var grp: String
    var icon: String
    var monthlyBudgetFening: Int
    var archived: Bool
    var sortOrder: Int
    var defaultAccountId: UUID?
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, householdId, name, grp, icon, monthlyBudgetFening, archived, sortOrder, defaultAccountId, updatedAt
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(householdId, forKey: .householdId)
        try c.encode(name, forKey: .name); try c.encode(grp, forKey: .grp); try c.encode(icon, forKey: .icon)
        try c.encode(monthlyBudgetFening, forKey: .monthlyBudgetFening)
        try c.encode(archived, forKey: .archived); try c.encode(sortOrder, forKey: .sortOrder)
        try c.encode(defaultAccountId, forKey: .defaultAccountId); try c.encode(updatedAt, forKey: .updatedAt)
    }
}

struct AccountDTO: Codable {
    var id: UUID
    var householdId: UUID
    var name: String
    var type: String
    var overdraftLimitFening: Int
    var openingBalanceFening: Int
    var sortOrder: Int
    var updatedAt: Date
}

/// user_id is deliberately not part of the DTO: it is set only by the bootstrap RPCs.
struct MemberDTO: Codable {
    var id: UUID
    var householdId: UUID
    var name: String
    var updatedAt: Date
}

struct PotDTO: Codable {
    var id: UUID
    var householdId: UUID
    var name: String
    var targetFening: Int
    var monthlyContributionFening: Int
    var balanceFening: Int
    var archived: Bool
    var updatedAt: Date
}

struct PlannedPaymentDTO: Codable {
    var id: UUID
    var householdId: UUID
    var name: String
    var amountFening: Int
    var categoryId: UUID?
    var accountId: UUID?
    var dayOfMonth: Int
    var remindDaysBefore: Int
    var active: Bool
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, householdId, name, amountFening, categoryId, accountId, dayOfMonth, remindDaysBefore, active, updatedAt
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(householdId, forKey: .householdId)
        try c.encode(name, forKey: .name); try c.encode(amountFening, forKey: .amountFening)
        try c.encode(categoryId, forKey: .categoryId); try c.encode(accountId, forKey: .accountId)
        try c.encode(dayOfMonth, forKey: .dayOfMonth); try c.encode(remindDaysBefore, forKey: .remindDaysBefore)
        try c.encode(active, forKey: .active); try c.encode(updatedAt, forKey: .updatedAt)
    }
}

struct MemoryDTO: Codable {
    var householdId: UUID
    var normalizedItem: String
    var categoryId: UUID
    var hits: Int
    var updatedAt: Date
}

// MARK: - Model <-> DTO

extension Expense {
    func dto(_ household: UUID) -> ExpenseDTO {
        ExpenseDTO(
            id: id, householdId: household, occurredAt: occurredAt, item: item, amountFening: amountFening,
            currency: currency, categoryId: categoryID, accountId: accountID, memberId: memberID,
            labels: labels, note: note, categorySource: categorySource.rawValue, confidence: confidence,
            deleted: deleted, updatedAt: updatedAt
        )
    }

    func apply(_ d: ExpenseDTO) {
        occurredAt = d.occurredAt; item = d.item; amountFening = d.amountFening; currency = d.currency
        categoryID = d.categoryId; accountID = d.accountId; memberID = d.memberId
        labels = d.labels; note = d.note
        categorySource = CategorySource(rawValue: d.categorySource) ?? .none
        confidence = d.confidence; deleted = d.deleted; updatedAt = d.updatedAt; needsSync = false
    }

    convenience init(_ d: ExpenseDTO) {
        self.init(id: d.id, occurredAt: d.occurredAt, item: d.item, amountFening: d.amountFening)
        apply(d)
    }
}

extension ExpenseCategory {
    func dto(_ household: UUID) -> CategoryDTO {
        CategoryDTO(
            id: id, householdId: household, name: name, grp: group.rawValue, icon: icon,
            monthlyBudgetFening: monthlyBudgetFening, archived: archived, sortOrder: sortOrder,
            defaultAccountId: defaultAccountID, updatedAt: updatedAt
        )
    }

    func apply(_ d: CategoryDTO) {
        name = d.name; group = CategoryGroup(rawValue: d.grp) ?? .wants; icon = d.icon
        monthlyBudgetFening = d.monthlyBudgetFening; archived = d.archived; sortOrder = d.sortOrder
        defaultAccountID = d.defaultAccountId; updatedAt = d.updatedAt; needsSync = false
    }

    convenience init(_ d: CategoryDTO) {
        self.init(id: d.id, name: d.name, group: .wants)
        apply(d)
    }
}

extension Account {
    func dto(_ household: UUID) -> AccountDTO {
        AccountDTO(
            id: id, householdId: household, name: name, type: type.rawValue,
            overdraftLimitFening: overdraftLimitFening, openingBalanceFening: openingBalanceFening,
            sortOrder: sortOrder, updatedAt: updatedAt
        )
    }

    func apply(_ d: AccountDTO) {
        name = d.name; type = AccountType(rawValue: d.type) ?? .current
        overdraftLimitFening = d.overdraftLimitFening; openingBalanceFening = d.openingBalanceFening
        sortOrder = d.sortOrder; updatedAt = d.updatedAt; needsSync = false
    }

    convenience init(_ d: AccountDTO) {
        self.init(id: d.id, name: d.name, type: .current)
        apply(d)
    }
}

extension Member {
    func dto(_ household: UUID) -> MemberDTO {
        MemberDTO(id: id, householdId: household, name: name, updatedAt: updatedAt)
    }

    func apply(_ d: MemberDTO) { name = d.name; updatedAt = d.updatedAt; needsSync = false }

    convenience init(_ d: MemberDTO) {
        self.init(id: d.id, name: d.name)
        apply(d)
    }
}

extension Pot {
    func dto(_ household: UUID) -> PotDTO {
        PotDTO(
            id: id, householdId: household, name: name, targetFening: targetFening,
            monthlyContributionFening: monthlyContributionFening, balanceFening: balanceFening,
            archived: archived, updatedAt: updatedAt
        )
    }

    func apply(_ d: PotDTO) {
        name = d.name; targetFening = d.targetFening; monthlyContributionFening = d.monthlyContributionFening
        balanceFening = d.balanceFening; archived = d.archived; updatedAt = d.updatedAt; needsSync = false
    }

    convenience init(_ d: PotDTO) {
        self.init(id: d.id, name: d.name)
        apply(d)
    }
}

extension PlannedPayment {
    func dto(_ household: UUID) -> PlannedPaymentDTO {
        PlannedPaymentDTO(
            id: id, householdId: household, name: name, amountFening: amountFening,
            categoryId: categoryID, accountId: accountID, dayOfMonth: dayOfMonth,
            remindDaysBefore: remindDaysBefore, active: active, updatedAt: updatedAt
        )
    }

    func apply(_ d: PlannedPaymentDTO) {
        name = d.name; amountFening = d.amountFening; categoryID = d.categoryId; accountID = d.accountId
        dayOfMonth = d.dayOfMonth; remindDaysBefore = d.remindDaysBefore; active = d.active
        updatedAt = d.updatedAt; needsSync = false
    }

    convenience init(_ d: PlannedPaymentDTO) {
        self.init(id: d.id, name: d.name, amountFening: d.amountFening, dayOfMonth: d.dayOfMonth)
        apply(d)
    }
}

extension CategoryMemory {
    func dto(_ household: UUID) -> MemoryDTO {
        MemoryDTO(householdId: household, normalizedItem: normalizedItem, categoryId: categoryID, hits: hits, updatedAt: updatedAt)
    }

    func apply(_ d: MemoryDTO) {
        categoryID = d.categoryId; hits = d.hits; updatedAt = d.updatedAt; needsSync = false
    }

    convenience init(_ d: MemoryDTO) {
        self.init(normalizedItem: d.normalizedItem, categoryID: d.categoryId)
        apply(d)
    }
}

struct IncomeDTO: Codable {
    var id: UUID
    var householdId: UUID
    var receivedAt: Date
    var source: String
    var amountFening: Int
    var accountId: UUID?
    var memberId: UUID?
    var note: String
    var deleted: Bool
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, householdId, receivedAt, source, amountFening, accountId, memberId, note, deleted, updatedAt
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(householdId, forKey: .householdId)
        try c.encode(receivedAt, forKey: .receivedAt); try c.encode(source, forKey: .source)
        try c.encode(amountFening, forKey: .amountFening)
        try c.encode(accountId, forKey: .accountId); try c.encode(memberId, forKey: .memberId)
        try c.encode(note, forKey: .note); try c.encode(deleted, forKey: .deleted)
        try c.encode(updatedAt, forKey: .updatedAt)
    }
}

extension Income {
    func dto(_ household: UUID) -> IncomeDTO {
        IncomeDTO(id: id, householdId: household, receivedAt: receivedAt, source: source, amountFening: amountFening,
                  accountId: accountID, memberId: memberID, note: note, deleted: deleted, updatedAt: updatedAt)
    }

    func apply(_ d: IncomeDTO) {
        receivedAt = d.receivedAt; source = d.source; amountFening = d.amountFening
        accountID = d.accountId; memberID = d.memberId; note = d.note
        deleted = d.deleted; updatedAt = d.updatedAt; needsSync = false
    }

    convenience init(_ d: IncomeDTO) {
        self.init(id: d.id, amountFening: d.amountFening)
        apply(d)
    }
}
