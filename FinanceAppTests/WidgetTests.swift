import XCTest
import SwiftData
@testable import FinanceApp

final class DeepLinkTests: XCTestCase {
    func testAddLinks() {
        XCTAssertEqual(DeepLink.add().absoluteString, "financeapp://add")
        let url = DeepLink.add(item: "Fuel & more")
        XCTAssertEqual(url.host, "add")
        let item = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "item" }?.value
        XCTAssertEqual(item, "Fuel & more")
    }
}

final class LastLoggedTests: XCTestCase {
    override func tearDown() { LastLogged.clear() }

    func testUndoWindowIsThreeSeconds() {
        let id = UUID()
        let t = Date()
        LastLogged.record(id: id, name: "Coffee", at: t)
        XCTAssertEqual(LastLogged.recent(now: t.addingTimeInterval(1))?.id, id)
        XCTAssertNil(LastLogged.recent(now: t.addingTimeInterval(3.5)))
    }

    func testClear() {
        LastLogged.record(id: UUID(), name: "x")
        LastLogged.clear()
        XCTAssertNil(LastLogged.recent())
    }
}

@MainActor
final class WidgetSnapshotTests: XCTestCase {
    func testLeftTodayAndItems() throws {
        let context = Persistence.makeContainer(inMemory: true).mainContext
        let cal = Calendar.current
        let now = Date()

        let cat = ExpenseCategory(name: "Groceries", group: .needs, monthlyBudgetFening: 300_000)
        context.insert(cat)
        // Spent earlier this month (only valid if today is not the 1st; use start of today minus nothing).
        let coffee1 = Expense(occurredAt: now, item: "Coffee", amountFening: 1_500)
        let coffee2 = Expense(occurredAt: now.addingTimeInterval(-60), item: "coffee", amountFening: 1_500)
        context.insert(coffee1); context.insert(coffee2)
        try context.save()

        let snap = WidgetSnapshot.load(in: context, now: now, calendar: cal)
        XCTAssertTrue(snap.hasBudget)
        XCTAssertEqual(snap.budgetFening, 300_000)
        XCTAssertEqual(snap.spentTodayFening, 3_000)
        XCTAssertEqual(snap.items.first?.name, "Coffee")
        XCTAssertTrue(snap.items.first?.isFixedPrice ?? false)
        XCTAssertEqual(snap.items.first?.amountFening, 1_500)
        XCTAssertEqual(snap.leftTodayFening, snap.allowanceFening - 3_000)
    }

    func testNoBudget() throws {
        let context = Persistence.makeContainer(inMemory: true).mainContext
        let snap = WidgetSnapshot.load(in: context)
        XCTAssertFalse(snap.hasBudget)
        XCTAssertTrue(snap.items.isEmpty)
    }
}
