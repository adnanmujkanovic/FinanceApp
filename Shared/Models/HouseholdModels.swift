import Foundation
import SwiftData

/// Something to buy. Shared by both phones; "bought" items stay visible (struck out) until cleared.
@Model
final class ShoppingItem {
    @Attribute(.unique) var id: UUID
    var name: String
    var quantity: String
    var bought: Bool
    var addedBy: String
    var deleted: Bool
    var updatedAt: Date
    var needsSync: Bool

    init(id: UUID = UUID(), name: String, quantity: String = "", addedBy: String = "") {
        self.id = id
        self.name = name
        self.quantity = quantity
        self.bought = false
        self.addedBy = addedBy
        self.deleted = false
        self.updatedAt = .now
        self.needsSync = true
    }
}

/// A to-do or chore with an owner (a parent's or a child's name), a due date and optional repeat.
@Model
final class FamilyTask {
    @Attribute(.unique) var id: UUID
    var title: String
    var assignee: String
    var dueAt: Date?
    var repeatUnit: String      // "" | day | week | month | year
    var repeatEvery: Int
    var done: Bool
    var doneAt: Date?
    var note: String
    var rotation: String = ""       // comma separated names, taking turns
    var rewardFening: Int = 0       // paid into the assignee's goal when done
    var deleted: Bool
    var updatedAt: Date
    var needsSync: Bool

    init(id: UUID = UUID(), title: String) {
        self.id = id
        self.title = title
        self.assignee = ""
        self.repeatUnit = ""
        self.repeatEvery = 1
        self.done = false
        self.note = ""
        self.deleted = false
        self.updatedAt = .now
        self.needsSync = true
    }

    var repeats: Bool { !repeatUnit.isEmpty }
    var rotationNames: [String] { rotation.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
}

/// What is for lunch or dinner on one day.
@Model
final class MealEntry {
    @Attribute(.unique) var id: UUID
    var dayAt: Date             // start of the day
    var slot: String            // lunch | dinner
    var meal: String
    var ingredients: String     // comma separated
    var deleted: Bool
    var updatedAt: Date
    var needsSync: Bool

    init(id: UUID = UUID(), dayAt: Date, slot: String = "dinner", meal: String) {
        self.id = id
        self.dayAt = dayAt
        self.slot = slot
        self.meal = meal
        self.ingredients = ""
        self.deleted = false
        self.updatedAt = .now
        self.needsSync = true
    }

    var ingredientList: [String] {
        ingredients.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

/// Passport, insurance, warranty, school paper. The photo itself lives in Supabase Storage (private bucket).
@Model
final class FamilyDocument {
    @Attribute(.unique) var id: UUID
    var title: String
    var kind: String            // passport | insurance | warranty | school | health | car | other
    var owner: String
    var expiresAt: Date?
    var note: String
    var hasPhoto: Bool
    var deleted: Bool
    var updatedAt: Date
    var needsSync: Bool

    init(id: UUID = UUID(), title: String, kind: String = "other") {
        self.id = id
        self.title = title
        self.kind = kind
        self.owner = ""
        self.note = ""
        self.hasPhoto = false
        self.deleted = false
        self.updatedAt = .now
        self.needsSync = true
    }
}

/// Something one adult paid for the whole family (school trip, plumber). Split equally between the adults.
@Model
final class SharedCost {
    @Attribute(.unique) var id: UUID
    var title: String
    var amountFening: Int
    var paidBy: UUID?           // Member.id
    var occurredAt: Date
    var settled: Bool
    var deleted: Bool
    var updatedAt: Date
    var needsSync: Bool

    init(id: UUID = UUID(), title: String, amountFening: Int, paidBy: UUID?, occurredAt: Date = .now) {
        self.id = id
        self.title = title
        self.amountFening = amountFening
        self.paidBy = paidBy
        self.occurredAt = occurredAt
        self.settled = false
        self.deleted = false
        self.updatedAt = .now
        self.needsSync = true
    }
}

/// A home or apartment the household owns. Size times price per m2 gives an estimated value.
@Model
final class Property {
    @Attribute(.unique) var id: UUID
    var name: String
    var areaM2: Double
    var pricePerM2: Int         // whole units of `currency`
    var currency: String        // "BAM" or "EUR"
    var status: String          // "home", "rented" or "empty"
    var monthlyRentFening: Int = 0
    var yearlyCostsFening: Int = 0     // tax, insurance, repairs you pay yourself
    var deleted: Bool
    var updatedAt: Date
    var needsSync: Bool

    init(id: UUID = UUID(), name: String, areaM2: Double, pricePerM2: Int, currency: String = "BAM", status: String = "home") {
        self.id = id
        self.name = name
        self.areaM2 = areaM2
        self.pricePerM2 = pricePerM2
        self.currency = currency
        self.status = status
        self.deleted = false
        self.updatedAt = .now
        self.needsSync = true
    }

    /// Estimated value in fening (BAM x 100). Euro prices are converted at the fixed peg.
    var valueFening: Int {
        let units = areaM2 * Double(pricePerM2)
        return currency == "EUR" ? Int((units * 100 * Money.bamPerEuro).rounded()) : Int((units * 100).rounded())
    }

    /// Rent per year minus the yearly costs, in fening (KM).
    var netIncomeYearFening: Int { monthlyRentFening * 12 - yearlyCostsFening }
    /// Yearly rent as a share of the value, in percent. Nil when there is no rent or no value.
    var grossYieldPercent: Double? {
        guard monthlyRentFening > 0, valueFening > 0 else { return nil }
        return Double(monthlyRentFening * 12) / Double(valueFening) * 100
    }
    var netYieldPercent: Double? {
        guard monthlyRentFening > 0, valueFening > 0 else { return nil }
        return Double(netIncomeYearFening) / Double(valueFening) * 100
    }
}

/// Money the household expects but does not have yet: a profit share, a bonus, a tax refund.
@Model
final class Expectation {
    @Attribute(.unique) var id: UUID
    var title: String
    var amountFening: Int
    var expectedAt: Date?
    var received: Bool
    var deleted: Bool
    var updatedAt: Date
    var needsSync: Bool

    init(id: UUID = UUID(), title: String, amountFening: Int, expectedAt: Date? = nil) {
        self.id = id
        self.title = title
        self.amountFening = amountFening
        self.expectedAt = expectedAt
        self.received = false
        self.deleted = false
        self.updatedAt = .now
        self.needsSync = true
    }
}

/// One line in a child's pocket-money ledger: chore rewards and monthly money in, spending and cash paid out.
@Model
final class PocketEntry {
    @Attribute(.unique) var id: UUID
    var child: String
    var amountFening: Int       // positive = in, negative = out
    var note: String
    var occurredAt: Date
    var deleted: Bool
    var updatedAt: Date
    var needsSync: Bool

    init(id: UUID = UUID(), child: String, amountFening: Int, note: String = "", occurredAt: Date = .now) {
        self.id = id
        self.child = child
        self.amountFening = amountFening
        self.note = note
        self.occurredAt = occurredAt
        self.deleted = false
        self.updatedAt = .now
        self.needsSync = true
    }
}

/// A checklist that repeats on certain weekdays: school morning, Friday pickup, bedtime.
@Model
final class Routine {
    @Attribute(.unique) var id: UUID
    var name: String
    var steps: String           // one step per line
    var weekdays: String        // comma separated Calendar weekday numbers (1 = Sunday ... 7 = Saturday)
    var assignee: String
    var deleted: Bool
    var updatedAt: Date
    var needsSync: Bool

    init(id: UUID = UUID(), name: String, steps: String = "", weekdays: String = "2,3,4,5,6", assignee: String = "") {
        self.id = id
        self.name = name
        self.steps = steps
        self.weekdays = weekdays
        self.assignee = assignee
        self.deleted = false
        self.updatedAt = .now
        self.needsSync = true
    }

    var stepList: [String] { steps.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    var weekdayNumbers: Set<Int> { Set(weekdays.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }) }

    func runs(on date: Date, calendar: Calendar = .current) -> Bool {
        weekdayNumbers.contains(calendar.component(.weekday, from: date))
    }
}

/// A dated family record: a birthday with a gift budget, a health check, a car deadline, a school note,
/// or an item on a trip's packing list. `kind` says which.
@Model
final class FamilyRecord {
    @Attribute(.unique) var id: UUID
    var kind: String            // birthday | health | car | school | pack
    var title: String
    var person: String          // who it is for (for "pack": the trip event id)
    var dueAt: Date?
    var amountFening: Int       // gift budget or cost
    var note: String            // gift ideas, details
    var repeatYearly: Bool
    var done: Bool
    var deleted: Bool
    var updatedAt: Date
    var needsSync: Bool

    init(id: UUID = UUID(), kind: String, title: String, person: String = "", dueAt: Date? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.person = person
        self.dueAt = dueAt
        self.amountFening = 0
        self.note = ""
        self.repeatYearly = false
        self.done = false
        self.deleted = false
        self.updatedAt = .now
        self.needsSync = true
    }

    /// The next time this is due: a yearly record rolls forward to the coming date.
    func nextDue(now: Date = .now, calendar: Calendar = .current) -> Date? {
        guard let d = dueAt else { return nil }
        guard repeatYearly else { return d }
        var next = d
        let today = calendar.startOfDay(for: now)
        while next < today, let y = calendar.date(byAdding: .year, value: 1, to: next) { next = y }
        return next
    }
}
