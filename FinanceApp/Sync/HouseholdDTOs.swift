import Foundation

struct ShoppingItemDTO: Codable {
    var id: UUID
    var householdId: UUID
    var name: String
    var quantity: String
    var bought: Bool
    var addedBy: String
    var deleted: Bool
    var updatedAt: Date
}

struct FamilyTaskDTO: Codable {
    var id: UUID
    var householdId: UUID
    var title: String
    var assignee: String
    var dueAt: Date?
    var repeatUnit: String
    var repeatEvery: Int
    var done: Bool
    var doneAt: Date?
    var note: String
    var rotation: String
    var rewardFening: Int
    var deleted: Bool
    var updatedAt: Date
}

struct MealEntryDTO: Codable {
    var id: UUID
    var householdId: UUID
    var dayAt: Date
    var slot: String
    var meal: String
    var ingredients: String
    var deleted: Bool
    var updatedAt: Date
}

struct FamilyDocumentDTO: Codable {
    var id: UUID
    var householdId: UUID
    var title: String
    var kind: String
    var owner: String
    var expiresAt: Date?
    var note: String
    var hasPhoto: Bool
    var deleted: Bool
    var updatedAt: Date
}

extension ShoppingItem {
    func dto(_ household: UUID) -> ShoppingItemDTO {
        ShoppingItemDTO(id: id, householdId: household, name: name, quantity: quantity, bought: bought,
                        addedBy: addedBy, deleted: deleted, updatedAt: updatedAt)
    }
    func apply(_ d: ShoppingItemDTO) {
        name = d.name; quantity = d.quantity; bought = d.bought; addedBy = d.addedBy
        deleted = d.deleted; updatedAt = d.updatedAt; needsSync = false
    }
    convenience init(_ d: ShoppingItemDTO) { self.init(id: d.id, name: d.name); apply(d) }
}

extension FamilyTask {
    func dto(_ household: UUID) -> FamilyTaskDTO {
        FamilyTaskDTO(id: id, householdId: household, title: title, assignee: assignee, dueAt: dueAt,
                      repeatUnit: repeatUnit, repeatEvery: repeatEvery, done: done, doneAt: doneAt, note: note,
                      rotation: rotation, rewardFening: rewardFening, deleted: deleted, updatedAt: updatedAt)
    }
    func apply(_ d: FamilyTaskDTO) {
        title = d.title; assignee = d.assignee; dueAt = d.dueAt; repeatUnit = d.repeatUnit; repeatEvery = d.repeatEvery
        done = d.done; doneAt = d.doneAt; note = d.note; rotation = d.rotation; rewardFening = d.rewardFening; deleted = d.deleted; updatedAt = d.updatedAt; needsSync = false
    }
    convenience init(_ d: FamilyTaskDTO) { self.init(id: d.id, title: d.title); apply(d) }
}

extension MealEntry {
    func dto(_ household: UUID) -> MealEntryDTO {
        MealEntryDTO(id: id, householdId: household, dayAt: dayAt, slot: slot, meal: meal,
                     ingredients: ingredients, deleted: deleted, updatedAt: updatedAt)
    }
    func apply(_ d: MealEntryDTO) {
        dayAt = d.dayAt; slot = d.slot; meal = d.meal; ingredients = d.ingredients
        deleted = d.deleted; updatedAt = d.updatedAt; needsSync = false
    }
    convenience init(_ d: MealEntryDTO) { self.init(id: d.id, dayAt: d.dayAt, slot: d.slot, meal: d.meal); apply(d) }
}

extension FamilyDocument {
    func dto(_ household: UUID) -> FamilyDocumentDTO {
        FamilyDocumentDTO(id: id, householdId: household, title: title, kind: kind, owner: owner, expiresAt: expiresAt,
                          note: note, hasPhoto: hasPhoto, deleted: deleted, updatedAt: updatedAt)
    }
    func apply(_ d: FamilyDocumentDTO) {
        title = d.title; kind = d.kind; owner = d.owner; expiresAt = d.expiresAt; note = d.note
        hasPhoto = d.hasPhoto; deleted = d.deleted; updatedAt = d.updatedAt; needsSync = false
    }
    convenience init(_ d: FamilyDocumentDTO) { self.init(id: d.id, title: d.title, kind: d.kind); apply(d) }
}

extension ShoppingItem: SyncFlagged {}
extension FamilyTask: SyncFlagged {}
extension MealEntry: SyncFlagged {}
extension FamilyDocument: SyncFlagged {}
extension ShoppingItemDTO: Identifiable {}
extension FamilyTaskDTO: Identifiable {}
extension MealEntryDTO: Identifiable {}
extension FamilyDocumentDTO: Identifiable {}

struct SharedCostDTO: Codable {
    var id: UUID
    var householdId: UUID
    var title: String
    var amountFening: Int
    var paidBy: UUID?
    var occurredAt: Date
    var settled: Bool
    var deleted: Bool
    var updatedAt: Date
}

extension SharedCost {
    func dto(_ household: UUID) -> SharedCostDTO {
        SharedCostDTO(id: id, householdId: household, title: title, amountFening: amountFening, paidBy: paidBy,
                      occurredAt: occurredAt, settled: settled, deleted: deleted, updatedAt: updatedAt)
    }
    func apply(_ d: SharedCostDTO) {
        title = d.title; amountFening = d.amountFening; paidBy = d.paidBy; occurredAt = d.occurredAt
        settled = d.settled; deleted = d.deleted; updatedAt = d.updatedAt; needsSync = false
    }
    convenience init(_ d: SharedCostDTO) {
        self.init(id: d.id, title: d.title, amountFening: d.amountFening, paidBy: d.paidBy, occurredAt: d.occurredAt)
        apply(d)
    }
}

extension SharedCost: SyncFlagged {}
extension SharedCostDTO: Identifiable {}

struct PropertyDTO: Codable {
    var id: UUID
    var householdId: UUID
    var name: String
    var areaM2: Double
    var pricePerM2: Int
    var currency: String
    var status: String
    var monthlyRentFening: Int
    var yearlyCostsFening: Int
    var deleted: Bool
    var updatedAt: Date
}

extension Property {
    func dto(_ household: UUID) -> PropertyDTO {
        PropertyDTO(id: id, householdId: household, name: name, areaM2: areaM2, pricePerM2: pricePerM2,
                    currency: currency, status: status, monthlyRentFening: monthlyRentFening,
                    yearlyCostsFening: yearlyCostsFening, deleted: deleted, updatedAt: updatedAt)
    }
    func apply(_ d: PropertyDTO) {
        name = d.name; areaM2 = d.areaM2; pricePerM2 = d.pricePerM2; currency = d.currency
        status = d.status; monthlyRentFening = d.monthlyRentFening; yearlyCostsFening = d.yearlyCostsFening
        deleted = d.deleted; updatedAt = d.updatedAt; needsSync = false
    }
    convenience init(_ d: PropertyDTO) {
        self.init(id: d.id, name: d.name, areaM2: d.areaM2, pricePerM2: d.pricePerM2, currency: d.currency, status: d.status)
        apply(d)
    }
}

extension Property: SyncFlagged {}
extension PropertyDTO: Identifiable {}

struct ExpectationDTO: Codable {
    var id: UUID
    var householdId: UUID
    var title: String
    var amountFening: Int
    var expectedAt: Date?
    var received: Bool
    var deleted: Bool
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, householdId, title, amountFening, expectedAt, received, deleted, updatedAt
    }

    // An empty date must reach the server as null, so the optional is encoded explicitly.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(householdId, forKey: .householdId)
        try c.encode(title, forKey: .title); try c.encode(amountFening, forKey: .amountFening)
        try c.encode(expectedAt, forKey: .expectedAt); try c.encode(received, forKey: .received)
        try c.encode(deleted, forKey: .deleted); try c.encode(updatedAt, forKey: .updatedAt)
    }
}

extension Expectation {
    func dto(_ household: UUID) -> ExpectationDTO {
        ExpectationDTO(id: id, householdId: household, title: title, amountFening: amountFening, expectedAt: expectedAt,
                       received: received, deleted: deleted, updatedAt: updatedAt)
    }
    func apply(_ d: ExpectationDTO) {
        title = d.title; amountFening = d.amountFening; expectedAt = d.expectedAt; received = d.received
        deleted = d.deleted; updatedAt = d.updatedAt; needsSync = false
    }
    convenience init(_ d: ExpectationDTO) {
        self.init(id: d.id, title: d.title, amountFening: d.amountFening, expectedAt: d.expectedAt)
        apply(d)
    }
}

extension Expectation: SyncFlagged {}
extension ExpectationDTO: Identifiable {}

struct PocketEntryDTO: Codable {
    var id: UUID
    var householdId: UUID
    var child: String
    var amountFening: Int
    var note: String
    var occurredAt: Date
    var deleted: Bool
    var updatedAt: Date
}

extension PocketEntry {
    func dto(_ household: UUID) -> PocketEntryDTO {
        PocketEntryDTO(id: id, householdId: household, child: child, amountFening: amountFening, note: note,
                       occurredAt: occurredAt, deleted: deleted, updatedAt: updatedAt)
    }
    func apply(_ d: PocketEntryDTO) {
        child = d.child; amountFening = d.amountFening; note = d.note; occurredAt = d.occurredAt
        deleted = d.deleted; updatedAt = d.updatedAt; needsSync = false
    }
    convenience init(_ d: PocketEntryDTO) {
        self.init(id: d.id, child: d.child, amountFening: d.amountFening)
        apply(d)
    }
}

extension PocketEntry: SyncFlagged {}
extension PocketEntryDTO: Identifiable {}

struct RoutineDTO: Codable {
    var id: UUID
    var householdId: UUID
    var name: String
    var steps: String
    var weekdays: String
    var assignee: String
    var deleted: Bool
    var updatedAt: Date
}

extension Routine {
    func dto(_ household: UUID) -> RoutineDTO {
        RoutineDTO(id: id, householdId: household, name: name, steps: steps, weekdays: weekdays,
                   assignee: assignee, deleted: deleted, updatedAt: updatedAt)
    }
    func apply(_ d: RoutineDTO) {
        name = d.name; steps = d.steps; weekdays = d.weekdays; assignee = d.assignee
        deleted = d.deleted; updatedAt = d.updatedAt; needsSync = false
    }
    convenience init(_ d: RoutineDTO) { self.init(id: d.id, name: d.name); apply(d) }
}

extension Routine: SyncFlagged {}
extension RoutineDTO: Identifiable {}

struct FamilyRecordDTO: Codable {
    var id: UUID
    var householdId: UUID
    var kind: String
    var title: String
    var person: String
    var dueAt: Date?
    var amountFening: Int
    var note: String
    var repeatYearly: Bool
    var done: Bool
    var deleted: Bool
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, householdId, kind, title, person, dueAt, amountFening, note, repeatYearly, done, deleted, updatedAt
    }

    // A cleared date must reach the server as null.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(householdId, forKey: .householdId)
        try c.encode(kind, forKey: .kind); try c.encode(title, forKey: .title); try c.encode(person, forKey: .person)
        try c.encode(dueAt, forKey: .dueAt); try c.encode(amountFening, forKey: .amountFening)
        try c.encode(note, forKey: .note); try c.encode(repeatYearly, forKey: .repeatYearly)
        try c.encode(done, forKey: .done); try c.encode(deleted, forKey: .deleted); try c.encode(updatedAt, forKey: .updatedAt)
    }
}

extension FamilyRecord {
    func dto(_ household: UUID) -> FamilyRecordDTO {
        FamilyRecordDTO(id: id, householdId: household, kind: kind, title: title, person: person, dueAt: dueAt,
                        amountFening: amountFening, note: note, repeatYearly: repeatYearly, done: done,
                        deleted: deleted, updatedAt: updatedAt)
    }
    func apply(_ d: FamilyRecordDTO) {
        kind = d.kind; title = d.title; person = d.person; dueAt = d.dueAt; amountFening = d.amountFening
        note = d.note; repeatYearly = d.repeatYearly; done = d.done; deleted = d.deleted
        updatedAt = d.updatedAt; needsSync = false
    }
    convenience init(_ d: FamilyRecordDTO) { self.init(id: d.id, kind: d.kind, title: d.title); apply(d) }
}

extension FamilyRecord: SyncFlagged {}
extension FamilyRecordDTO: Identifiable {}
