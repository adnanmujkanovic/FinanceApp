import Foundation
import SwiftData

enum CategoryGroup: String, Codable, CaseIterable {
    case needs = "Needs"
    case wants = "Wants"
    case savings = "Savings"
}

enum CategorySource: String, Codable {
    case memory, rule, claude, manual, none
}

enum AccountType: String, Codable {
    case cash, current, overdraft, credit
}

/// Amounts are integer fening (1 KM = 100 fening). Relations are stored as IDs,
/// not SwiftData relationships, so rows map 1:1 to the Supabase tables for sync.
@Model
final class Expense {
    @Attribute(.unique) var id: UUID
    var occurredAt: Date
    var item: String
    var amountFening: Int
    var currency: String
    var categoryID: UUID?
    var accountID: UUID?
    var memberID: UUID?
    var labels: [String]
    var note: String
    var categorySource: CategorySource
    var confidence: Double?
    var deleted: Bool
    var updatedAt: Date
    /// Local-only flag: true until the row has been upserted to Supabase.
    var needsSync: Bool

    init(
        id: UUID = UUID(),
        occurredAt: Date = .now,
        item: String,
        amountFening: Int,
        currency: String = "BAM",
        categoryID: UUID? = nil,
        accountID: UUID? = nil,
        memberID: UUID? = nil,
        labels: [String] = [],
        note: String = "",
        categorySource: CategorySource = .none,
        confidence: Double? = nil
    ) {
        self.id = id
        self.occurredAt = occurredAt
        self.item = item
        self.amountFening = amountFening
        self.currency = currency
        self.categoryID = categoryID
        self.accountID = accountID
        self.memberID = memberID
        self.labels = labels
        self.note = note
        self.categorySource = categorySource
        self.confidence = confidence
        self.deleted = false
        self.updatedAt = .now
        self.needsSync = true
    }

    /// Claude answers below this confidence are flagged "Check" in the list.
    static let checkThreshold = 0.7

    var needsCheck: Bool {
        categorySource == .claude && (confidence ?? 1) < Expense.checkThreshold
    }
}

@Model
final class ExpenseCategory {
    @Attribute(.unique) var id: UUID
    var name: String
    var group: CategoryGroup
    var icon: String
    var monthlyBudgetFening: Int
    var archived: Bool
    var sortOrder: Int
    var defaultAccountID: UUID?
    var updatedAt: Date
    var needsSync: Bool

    init(
        id: UUID = UUID(),
        name: String,
        group: CategoryGroup,
        icon: String = "tag",
        monthlyBudgetFening: Int = 0,
        sortOrder: Int = 0
    ) {
        self.id = id
        self.name = name
        self.group = group
        self.icon = icon
        self.monthlyBudgetFening = monthlyBudgetFening
        self.archived = false
        self.sortOrder = sortOrder
        self.defaultAccountID = nil
        self.updatedAt = .now
        self.needsSync = true
    }
}

@Model
final class Account {
    @Attribute(.unique) var id: UUID
    var name: String
    var type: AccountType
    var overdraftLimitFening: Int
    var openingBalanceFening: Int
    var sortOrder: Int
    var updatedAt: Date
    var needsSync: Bool
    /// Yearly interest rate in percent, for credit cards and overdrafts (0 = not set).
    var aprPercent: Double = 0

    init(
        id: UUID = UUID(),
        name: String,
        type: AccountType,
        overdraftLimitFening: Int = 0,
        openingBalanceFening: Int = 0,
        sortOrder: Int = 0
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.overdraftLimitFening = overdraftLimitFening
        self.openingBalanceFening = openingBalanceFening
        self.sortOrder = sortOrder
        self.updatedAt = .now
        self.needsSync = true
    }
}

@Model
final class Member {
    @Attribute(.unique) var id: UUID
    var name: String
    var updatedAt: Date
    var needsSync: Bool

    init(id: UUID = UUID(), name: String) {
        self.id = id
        self.name = name
        self.updatedAt = .now
        self.needsSync = true
    }
}

/// Savings pot (v1.1). Declared now so the store schema is stable.
@Model
final class Pot {
    @Attribute(.unique) var id: UUID
    var name: String
    var targetFening: Int
    var monthlyContributionFening: Int
    var balanceFening: Int
    var archived: Bool
    var updatedAt: Date
    var needsSync: Bool
    /// SF Symbol name and colour name (see GoalStyle) so each goal looks like itself; deadline is optional.
    var icon: String = "target"
    var color: String = "green"
    var deadline: Date?
    /// A child's name makes this their pocket-money goal; empty means a family goal.
    var owner: String = ""

    init(id: UUID = UUID(), name: String, targetFening: Int = 0, monthlyContributionFening: Int = 0) {
        self.archived = false
        self.id = id
        self.name = name
        self.targetFening = targetFening
        self.monthlyContributionFening = monthlyContributionFening
        self.balanceFening = 0
        self.updatedAt = .now
        self.needsSync = true
    }
}

/// A family calendar entry: trip, kids' activity, or anything else the household shares.
@Model
final class FamilyEvent {
    @Attribute(.unique) var id: UUID
    var title: String
    var startsAt: Date
    var endsAt: Date?
    var allDay: Bool
    var kind: String            // trip | kids | family | other
    var location: String
    var driverMemberID: UUID?   // who takes them
    var attendeeIDs: String     // comma separated member ids: who is going
    var note: String
    var potID: UUID?            // savings goal this trip is paid from
    var deleted: Bool
    var updatedAt: Date
    var needsSync: Bool
    /// SF Symbol chosen by hand; empty means pick one from the title (see EventStyle).
    var icon: String = ""
    /// Comma separated names of the children this is for.
    var kids: String = ""
    /// Who brings them home.
    var pickupMemberID: UUID?
    /// True on the newest event of a weekly series: the app keeps adding the next weeks after it.
    var repeatWeekly: Bool = false
    /// Shared by every event of one weekly series (the first event uses its own id as the key).
    var seriesID: UUID?

    init(id: UUID = UUID(), title: String, startsAt: Date = .now) {
        self.id = id
        self.title = title
        self.startsAt = startsAt
        self.allDay = false
        self.kind = "other"
        self.location = ""
        self.attendeeIDs = ""
        self.note = ""
        self.deleted = false
        self.updatedAt = .now
        self.needsSync = true
    }

    var kidNames: [String] {
        get { kids.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        set { kids = newValue.joined(separator: ", ") }
    }

    var attendees: [UUID] {
        get { attendeeIDs.split(separator: ",").compactMap { UUID(uuidString: String($0)) } }
        set { attendeeIDs = newValue.map { $0.uuidString }.joined(separator: ",") }
    }
}

/// Tier 1 of categorization: normalized item text -> category the family last chose.
@Model
final class CategoryMemory {
    @Attribute(.unique) var normalizedItem: String
    var categoryID: UUID
    var hits: Int
    var updatedAt: Date
    var needsSync: Bool

    init(normalizedItem: String, categoryID: UUID) {
        self.normalizedItem = normalizedItem
        self.categoryID = categoryID
        self.hits = 1
        self.updatedAt = .now
        self.needsSync = true
    }
}

/// Tier 2 of categorization: editable keyword -> category rules. Local-only in v1.
@Model
final class KeywordRule {
    @Attribute(.unique) var keyword: String
    var categoryID: UUID

    init(keyword: String, categoryID: UUID) {
        self.keyword = keyword
        self.categoryID = categoryID
    }
}

/// Rent, utilities, phone, kindergarten: a bill that repeats on a day of the month.
@Model
final class PlannedPayment {
    @Attribute(.unique) var id: UUID
    var name: String
    var amountFening: Int
    var categoryID: UUID?
    var accountID: UUID?
    var dayOfMonth: Int
    var remindDaysBefore: Int
    var active: Bool
    var updatedAt: Date
    var needsSync: Bool
    /// 1 = every month; 3, 6 or 12 for quarterly, half-yearly and yearly bills.
    var everyMonths: Int = 1
    /// For bills that are not monthly: a month (1...12) the bill falls in; the others follow every `everyMonths`.
    var anchorMonth: Int = 1

    init(
        id: UUID = UUID(),
        name: String,
        amountFening: Int,
        categoryID: UUID? = nil,
        accountID: UUID? = nil,
        dayOfMonth: Int,
        remindDaysBefore: Int = 1
    ) {
        self.id = id
        self.name = name
        self.amountFening = amountFening
        self.categoryID = categoryID
        self.accountID = accountID
        self.dayOfMonth = min(max(dayOfMonth, 1), 31)
        self.remindDaysBefore = remindDaysBefore
        self.active = true
        self.updatedAt = .now
        self.needsSync = true
    }
}

/// Money in: salary or anything else received. Counts towards account balances and the month's income line.
@Model
final class Income {
    @Attribute(.unique) var id: UUID
    var receivedAt: Date
    var source: String
    var amountFening: Int
    var accountID: UUID?
    var memberID: UUID?
    var note: String
    var oneOff: Bool = false        // bonus, profit share, gift: not part of the regular monthly income
    var deleted: Bool
    var updatedAt: Date
    var needsSync: Bool

    init(
        id: UUID = UUID(),
        receivedAt: Date = .now,
        source: String = "Salary",
        amountFening: Int,
        accountID: UUID? = nil,
        memberID: UUID? = nil,
        note: String = ""
    ) {
        self.id = id
        self.receivedAt = receivedAt
        self.source = source
        self.amountFening = amountFening
        self.accountID = accountID
        self.memberID = memberID
        self.note = note
        self.deleted = false
        self.updatedAt = .now
        self.needsSync = true
    }
}

/// A recurring expected income: a salary, or rent from a tenant. "Mark received" turns it into an Income entry.
@Model
final class IncomeSource {
    @Attribute(.unique) var id: UUID
    var name: String
    var amountFening: Int
    var dayOfMonth: Int
    var accountID: UUID?
    var memberID: UUID?
    var active: Bool
    var updatedAt: Date
    var needsSync: Bool
    /// True for money that is meant to be saved (for example rent): left out of "free to spend".
    var savingsOnly: Bool = false
    /// The savings goal (Pot id) this income feeds when it is received.
    var savingsGoalID: UUID?

    init(
        id: UUID = UUID(),
        name: String,
        amountFening: Int,
        dayOfMonth: Int = 1,
        accountID: UUID? = nil,
        memberID: UUID? = nil
    ) {
        self.id = id
        self.name = name
        self.amountFening = amountFening
        self.dayOfMonth = min(max(dayOfMonth, 1), 31)
        self.accountID = accountID
        self.memberID = memberID
        self.active = true
        self.updatedAt = .now
        self.needsSync = true
    }
}

/// A loan being paid down. `balanceFening` is what is still owed; recording a payment lowers it by the
/// principal part (payment minus the month's interest at `aprPercent`).
@Model
final class Loan {
    @Attribute(.unique) var id: UUID
    var name: String
    var lender: String
    var originalFening: Int
    var balanceFening: Int
    var aprPercent: Double
    var monthlyPaymentFening: Int
    var dayOfMonth: Int
    var accountID: UUID?
    var active: Bool
    var paidFromSalary: Bool = false   // taken by the employer before the salary arrives
    var updatedAt: Date
    var needsSync: Bool

    init(
        id: UUID = UUID(),
        name: String,
        lender: String = "",
        originalFening: Int,
        balanceFening: Int,
        aprPercent: Double = 0,
        monthlyPaymentFening: Int = 0,
        dayOfMonth: Int = 1,
        accountID: UUID? = nil
    ) {
        self.id = id
        self.name = name
        self.lender = lender
        self.originalFening = originalFening
        self.balanceFening = balanceFening
        self.aprPercent = aprPercent
        self.monthlyPaymentFening = monthlyPaymentFening
        self.dayOfMonth = min(max(dayOfMonth, 1), 31)
        self.accountID = accountID
        self.active = true
        self.updatedAt = .now
        self.needsSync = true
    }
}

/// A bill found in an email (or entered by hand) that still needs paying.
/// `sourceRef` is the email message id, so scanning twice never creates a duplicate.
@Model
final class BillInboxItem {
    static let pending = "pending", paid = "paid", dismissed = "dismissed"

    @Attribute(.unique) var id: UUID
    var vendor: String
    var amountFening: Int
    var dueAt: Date?
    var status: String
    var source: String
    var sourceRef: String
    var note: String
    var updatedAt: Date
    var needsSync: Bool

    init(
        id: UUID = UUID(),
        vendor: String,
        amountFening: Int,
        dueAt: Date? = nil,
        status: String = BillInboxItem.pending,
        source: String = "manual",
        sourceRef: String = "",
        note: String = ""
    ) {
        self.id = id
        self.vendor = vendor
        self.amountFening = amountFening
        self.dueAt = dueAt
        self.status = status
        self.source = source
        self.sourceRef = sourceRef
        self.note = note
        self.updatedAt = .now
        self.needsSync = true
    }

    func isOverdue(now: Date = .now, calendar: Calendar = .current) -> Bool {
        guard status == BillInboxItem.pending, let dueAt else { return false }
        return dueAt < calendar.startOfDay(for: now)
    }
}
