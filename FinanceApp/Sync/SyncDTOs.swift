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
    var aprPercent: Double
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
    var icon: String
    var color: String
    var deadline: Date?
    var owner: String
    var updatedAt: Date
}

struct FamilyEventDTO: Codable {
    var id: UUID
    var householdId: UUID
    var title: String
    var startsAt: Date
    var endsAt: Date?
    var allDay: Bool
    var kind: String
    var location: String
    var driverMemberId: UUID?
    var pickupMemberId: UUID?
    var attendeeIds: String
    var note: String
    var potId: UUID?
    var icon: String
    var kids: String
    var repeatWeekly: Bool
    var seriesId: UUID?
    var deleted: Bool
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
    var everyMonths: Int
    var anchorMonth: Int

    enum CodingKeys: String, CodingKey {
        case id, householdId, name, amountFening, categoryId, accountId, dayOfMonth, remindDaysBefore, active, updatedAt, everyMonths, anchorMonth
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(householdId, forKey: .householdId)
        try c.encode(name, forKey: .name); try c.encode(amountFening, forKey: .amountFening)
        try c.encode(categoryId, forKey: .categoryId); try c.encode(accountId, forKey: .accountId)
        try c.encode(dayOfMonth, forKey: .dayOfMonth); try c.encode(remindDaysBefore, forKey: .remindDaysBefore)
        try c.encode(active, forKey: .active); try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(everyMonths, forKey: .everyMonths); try c.encode(anchorMonth, forKey: .anchorMonth)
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
            sortOrder: sortOrder, updatedAt: updatedAt, aprPercent: aprPercent
        )
    }

    func apply(_ d: AccountDTO) {
        name = d.name; type = AccountType(rawValue: d.type) ?? .current
        overdraftLimitFening = d.overdraftLimitFening; openingBalanceFening = d.openingBalanceFening
        sortOrder = d.sortOrder; updatedAt = d.updatedAt; aprPercent = d.aprPercent; needsSync = false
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
            archived: archived, icon: icon, color: color, deadline: deadline, owner: owner, updatedAt: updatedAt
        )
    }

    func apply(_ d: PotDTO) {
        name = d.name; targetFening = d.targetFening; monthlyContributionFening = d.monthlyContributionFening
        balanceFening = d.balanceFening; archived = d.archived; icon = d.icon; color = d.color; deadline = d.deadline; owner = d.owner
        updatedAt = d.updatedAt; needsSync = false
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
            remindDaysBefore: remindDaysBefore, active: active, updatedAt: updatedAt,
            everyMonths: everyMonths, anchorMonth: anchorMonth
        )
    }

    func apply(_ d: PlannedPaymentDTO) {
        name = d.name; amountFening = d.amountFening; categoryID = d.categoryId; accountID = d.accountId
        dayOfMonth = d.dayOfMonth; remindDaysBefore = d.remindDaysBefore; active = d.active
        everyMonths = d.everyMonths; anchorMonth = d.anchorMonth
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
    var oneOff: Bool
    var deleted: Bool
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, householdId, receivedAt, source, amountFening, accountId, memberId, note, oneOff, deleted, updatedAt
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(householdId, forKey: .householdId)
        try c.encode(receivedAt, forKey: .receivedAt); try c.encode(source, forKey: .source)
        try c.encode(amountFening, forKey: .amountFening)
        try c.encode(accountId, forKey: .accountId); try c.encode(memberId, forKey: .memberId)
        try c.encode(note, forKey: .note); try c.encode(oneOff, forKey: .oneOff)
        try c.encode(deleted, forKey: .deleted)
        try c.encode(updatedAt, forKey: .updatedAt)
    }
}

extension Income {
    func dto(_ household: UUID) -> IncomeDTO {
        IncomeDTO(id: id, householdId: household, receivedAt: receivedAt, source: source, amountFening: amountFening,
                  accountId: accountID, memberId: memberID, note: note, oneOff: oneOff, deleted: deleted, updatedAt: updatedAt)
    }

    func apply(_ d: IncomeDTO) {
        receivedAt = d.receivedAt; source = d.source; amountFening = d.amountFening
        accountID = d.accountId; memberID = d.memberId; note = d.note; oneOff = d.oneOff
        deleted = d.deleted; updatedAt = d.updatedAt; needsSync = false
    }

    convenience init(_ d: IncomeDTO) {
        self.init(id: d.id, amountFening: d.amountFening)
        apply(d)
    }
}

struct IncomeSourceDTO: Codable {
    var id: UUID
    var householdId: UUID
    var name: String
    var amountFening: Int
    var dayOfMonth: Int
    var accountId: UUID?
    var memberId: UUID?
    var active: Bool
    var updatedAt: Date
    var savingsOnly: Bool
    var savingsGoalId: UUID?

    enum CodingKeys: String, CodingKey {
        case id, householdId, name, amountFening, dayOfMonth, accountId, memberId, active, updatedAt, savingsOnly, savingsGoalId
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(householdId, forKey: .householdId)
        try c.encode(name, forKey: .name); try c.encode(amountFening, forKey: .amountFening)
        try c.encode(dayOfMonth, forKey: .dayOfMonth)
        try c.encode(accountId, forKey: .accountId); try c.encode(memberId, forKey: .memberId)
        try c.encode(active, forKey: .active); try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(savingsOnly, forKey: .savingsOnly)
        try c.encode(savingsGoalId, forKey: .savingsGoalId)
    }
}

struct LoanDTO: Codable {
    var id: UUID
    var householdId: UUID
    var name: String
    var lender: String
    var originalFening: Int
    var balanceFening: Int
    var aprPercent: Double
    var monthlyPaymentFening: Int
    var dayOfMonth: Int
    var accountId: UUID?
    var active: Bool
    var paidFromSalary: Bool
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, householdId, name, lender, originalFening, balanceFening, aprPercent
        case monthlyPaymentFening, dayOfMonth, accountId, active, paidFromSalary, updatedAt
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(householdId, forKey: .householdId)
        try c.encode(name, forKey: .name); try c.encode(lender, forKey: .lender)
        try c.encode(originalFening, forKey: .originalFening); try c.encode(balanceFening, forKey: .balanceFening)
        try c.encode(aprPercent, forKey: .aprPercent); try c.encode(monthlyPaymentFening, forKey: .monthlyPaymentFening)
        try c.encode(dayOfMonth, forKey: .dayOfMonth); try c.encode(accountId, forKey: .accountId)
        try c.encode(active, forKey: .active); try c.encode(paidFromSalary, forKey: .paidFromSalary)
        try c.encode(updatedAt, forKey: .updatedAt)
    }
}

extension IncomeSource {
    func dto(_ household: UUID) -> IncomeSourceDTO {
        IncomeSourceDTO(id: id, householdId: household, name: name, amountFening: amountFening, dayOfMonth: dayOfMonth,
                        accountId: accountID, memberId: memberID, active: active, updatedAt: updatedAt, savingsOnly: savingsOnly, savingsGoalId: savingsGoalID)
    }

    func apply(_ d: IncomeSourceDTO) {
        name = d.name; amountFening = d.amountFening; dayOfMonth = d.dayOfMonth
        accountID = d.accountId; memberID = d.memberId; active = d.active; savingsOnly = d.savingsOnly; savingsGoalID = d.savingsGoalId
        updatedAt = d.updatedAt; needsSync = false
    }

    convenience init(_ d: IncomeSourceDTO) {
        self.init(id: d.id, name: d.name, amountFening: d.amountFening)
        apply(d)
    }
}

extension Loan {
    func dto(_ household: UUID) -> LoanDTO {
        LoanDTO(id: id, householdId: household, name: name, lender: lender, originalFening: originalFening,
                balanceFening: balanceFening, aprPercent: aprPercent, monthlyPaymentFening: monthlyPaymentFening,
                dayOfMonth: dayOfMonth, accountId: accountID, active: active, paidFromSalary: paidFromSalary, updatedAt: updatedAt)
    }

    func apply(_ d: LoanDTO) {
        name = d.name; lender = d.lender; originalFening = d.originalFening; balanceFening = d.balanceFening
        aprPercent = d.aprPercent; monthlyPaymentFening = d.monthlyPaymentFening; dayOfMonth = d.dayOfMonth
        accountID = d.accountId; active = d.active; paidFromSalary = d.paidFromSalary; updatedAt = d.updatedAt; needsSync = false
    }

    convenience init(_ d: LoanDTO) {
        self.init(id: d.id, name: d.name, originalFening: d.originalFening, balanceFening: d.balanceFening)
        apply(d)
    }
}

struct BillInboxDTO: Codable {
    var id: UUID
    var householdId: UUID
    var vendor: String
    var amountFening: Int
    var dueAt: Date?
    var status: String
    var source: String
    var sourceRef: String
    var note: String
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, householdId, vendor, amountFening, dueAt, status, source, sourceRef, note, updatedAt
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(householdId, forKey: .householdId)
        try c.encode(vendor, forKey: .vendor); try c.encode(amountFening, forKey: .amountFening)
        try c.encode(dueAt, forKey: .dueAt); try c.encode(status, forKey: .status)
        try c.encode(source, forKey: .source); try c.encode(sourceRef, forKey: .sourceRef)
        try c.encode(note, forKey: .note); try c.encode(updatedAt, forKey: .updatedAt)
    }
}

extension BillInboxItem {
    func dto(_ household: UUID) -> BillInboxDTO {
        BillInboxDTO(id: id, householdId: household, vendor: vendor, amountFening: amountFening, dueAt: dueAt,
                     status: status, source: source, sourceRef: sourceRef, note: note, updatedAt: updatedAt)
    }

    func apply(_ d: BillInboxDTO) {
        vendor = d.vendor; amountFening = d.amountFening; dueAt = d.dueAt; status = d.status
        source = d.source; sourceRef = d.sourceRef; note = d.note; updatedAt = d.updatedAt; needsSync = false
    }

    convenience init(_ d: BillInboxDTO) {
        self.init(id: d.id, vendor: d.vendor, amountFening: d.amountFening)
        apply(d)
    }
}

extension FamilyEvent {
    func dto(_ household: UUID) -> FamilyEventDTO {
        FamilyEventDTO(
            id: id, householdId: household, title: title, startsAt: startsAt, endsAt: endsAt, allDay: allDay,
            kind: kind, location: location, driverMemberId: driverMemberID, pickupMemberId: pickupMemberID,
            attendeeIds: attendeeIDs, note: note,
            potId: potID, icon: icon, kids: kids, repeatWeekly: repeatWeekly, seriesId: seriesID,
            deleted: deleted, updatedAt: updatedAt
        )
    }

    func apply(_ d: FamilyEventDTO) {
        title = d.title; startsAt = d.startsAt; endsAt = d.endsAt; allDay = d.allDay; kind = d.kind
        location = d.location; driverMemberID = d.driverMemberId; pickupMemberID = d.pickupMemberId; attendeeIDs = d.attendeeIds; note = d.note
        potID = d.potId; icon = d.icon; kids = d.kids; repeatWeekly = d.repeatWeekly; seriesID = d.seriesId; deleted = d.deleted; updatedAt = d.updatedAt; needsSync = false
    }

    convenience init(_ d: FamilyEventDTO) {
        self.init(id: d.id, title: d.title, startsAt: d.startsAt)
        apply(d)
    }
}
