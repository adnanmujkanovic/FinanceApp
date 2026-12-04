import XCTest
@testable import FinanceApp

final class MoneyTests: XCTestCase {
    func testFormat() {
        XCTAssertEqual(Money.format(fening: 1500), "15 KM")
        XCTAssertEqual(Money.format(fening: 1550), "15,50 KM")
        XCTAssertEqual(Money.format(fening: 5), "0,05 KM")
        XCTAssertEqual(Money.format(fening: -2500), "-25 KM")
        XCTAssertEqual(Money.format(fening: 119_590_213), "1.195.902,13 KM")
        XCTAssertEqual(Money.format(fening: -46_517_582), "-465.175,82 KM")
        XCTAssertEqual(Money.format(fening: 99_900), "999 KM")
        XCTAssertEqual(Money.format(fening: 100_000), "1.000 KM")
    }

    func testCSV() {
        XCTAssertEqual(Money.csv(fening: 1500), "15.00")
        XCTAssertEqual(Money.csv(fening: 5), "0.05")
        XCTAssertEqual(Money.csv(fening: 123456), "1234.56")
    }

    func testParse() {
        XCTAssertEqual(Money.parseFening("12"), 1200)
        XCTAssertEqual(Money.parseFening("12,5"), 1250)
        XCTAssertEqual(Money.parseFening("12.50"), 1250)
        XCTAssertEqual(Money.parseFening(",5"), 50)
        XCTAssertEqual(Money.parseFening("12,"), 1200)
        XCTAssertNil(Money.parseFening("12,345"))
        XCTAssertNil(Money.parseFening("1,2,3"))
        XCTAssertNil(Money.parseFening("abc"))
        XCTAssertNil(Money.parseFening(""))
    }
}

final class AmountEntryTests: XCTestCase {
    func testDigitsAndComma() {
        var a = AmountEntry()
        a.press(digit: 1); a.press(digit: 2); a.pressComma(); a.press(digit: 5)
        XCTAssertEqual(a.display, "12,5")
        XCTAssertEqual(a.fening, 1250)
    }

    func testMaxTwoDecimals() {
        var a = AmountEntry()
        a.pressComma(); a.press(digit: 1); a.press(digit: 2); a.press(digit: 3)
        XCTAssertEqual(a.display, "0,12")
    }

    func testSingleComma() {
        var a = AmountEntry()
        a.press(digit: 4); a.pressComma(); a.pressComma()
        XCTAssertEqual(a.display, "4,")
    }

    func testNoLeadingZeros() {
        var a = AmountEntry()
        a.press(digit: 0); a.press(digit: 0); a.press(digit: 7)
        XCTAssertEqual(a.display, "7")
    }

    func testBackspaceAndEmpty() {
        var a = AmountEntry()
        XCTAssertTrue(a.isEmpty)
        a.press(digit: 9); a.backspace()
        XCTAssertTrue(a.isEmpty)
        XCTAssertEqual(a.display, "0")
    }
}

final class CategorizerTests: XCTestCase {
    private let groceries = UUID()
    private let fuel = UUID()
    private let coffee = UUID()

    func testNormalizeDiacriticsAndWhitespace() {
        XCTAssertEqual(TextNormalizer.normalize("  Konzum "), "konzum")
        XCTAssertEqual(TextNormalizer.normalize("Đurđevak  ČAJ"), "durdevak caj")
        XCTAssertEqual(TextNormalizer.normalize("Bread   and\tmilk"), "bread and milk")
    }

    func testMemoryWinsOverRule() {
        let r = Categorizer.resolve(
            item: "Konzum",
            memory: ["konzum": coffee],
            rules: [("konzum", groceries)]
        )
        XCTAssertEqual(r.categoryID, coffee)
        XCTAssertEqual(r.source, .memory)
    }

    func testRuleMatchesContainedKeyword() {
        let r = Categorizer.resolve(item: "Hifa Ilidža", memory: [:], rules: [("hifa", fuel)])
        XCTAssertEqual(r.categoryID, fuel)
        XCTAssertEqual(r.source, .rule)
    }

    func testLongestKeywordWins() {
        let r = Categorizer.resolve(
            item: "bh telecom racun",
            memory: [:],
            rules: [("bh", groceries), ("bh telecom", fuel)]
        )
        XCTAssertEqual(r.categoryID, fuel)
    }

    func testUnknownAndEmptyAreUnresolved() {
        XCTAssertEqual(Categorizer.resolve(item: "xyz", memory: [:], rules: [("konzum", groceries)]), .unresolved)
        XCTAssertEqual(Categorizer.resolve(item: "   ", memory: [:], rules: [("konzum", groceries)]), .unresolved)
    }
}

final class BudgetMathTests: XCTestCase {
    func testDaysRemainingIncludesToday() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Sarajevo")!
        let dec2 = cal.date(from: DateComponents(year: 2026, month: 12, day: 2))!
        XCTAssertEqual(BudgetMath.daysRemaining(in: dec2, today: dec2, calendar: cal), 30)
        let dec31 = cal.date(from: DateComponents(year: 2026, month: 12, day: 31))!
        XCTAssertEqual(BudgetMath.daysRemaining(in: dec31, today: dec31, calendar: cal), 1)
    }

    func testLeftToday() {
        // 2000 KM budget, 100 KM spent before today, 30 days left -> 63,33 KM/day; 15 KM spent today.
        let left = BudgetMath.leftToday(
            budgetFening: 200_000, spentBeforeTodayFening: 10_000,
            spentTodayFening: 1_500, daysRemaining: 30
        )
        XCTAssertEqual(left, 6_333 - 1_500)
    }

    func testLeftTodayCanGoNegative() {
        let left = BudgetMath.leftToday(
            budgetFening: 10_000, spentBeforeTodayFening: 10_000,
            spentTodayFening: 500, daysRemaining: 10
        )
        XCTAssertEqual(left, -500)
    }
}

final class FrequentItemsTests: XCTestCase {
    private func e(_ item: String, _ fening: Int, daysAgo: Int) -> Expense {
        Expense(occurredAt: Date().addingTimeInterval(TimeInterval(-daysAgo * 86_400)),
                item: item, amountFening: fening)
    }

    func testRanksByCountAndDetectsFixedPrice() {
        let list = [
            e("Coffee", 1500, daysAgo: 1), e("coffee ", 1500, daysAgo: 2), e("Coffee", 1500, daysAgo: 3),
            e("Fuel", 6000, daysAgo: 1), e("Fuel", 7000, daysAgo: 4),
            e("Bread", 150, daysAgo: 0),
            e("", 999, daysAgo: 0),
        ]
        let top = FrequentItems.top(from: list, limit: 6)
        XCTAssertEqual(top.map(\.normalized), ["coffee", "fuel", "bread"])
        XCTAssertTrue(top[0].isFixedPrice)
        XCTAssertFalse(top[1].isFixedPrice)
        XCTAssertEqual(top[1].lastAmountFening, 6000)
    }

    func testLimitAndDeletedIgnored() {
        let gone = e("Ghost", 100, daysAgo: 0)
        gone.deleted = true
        let top = FrequentItems.top(from: [gone, e("A", 1, daysAgo: 0), e("B", 1, daysAgo: 1)], limit: 1)
        XCTAssertEqual(top.count, 1)
        XCTAssertEqual(top[0].normalized, "a")
    }
}

final class EverydayItemsTests: XCTestCase {
    func testBankStatementLinesAreNotOfferedAsItems() {
        XCTAssertTrue(FrequentItems.looksLikeShopName("KORPA D.O.O. SARAJEVO"))
        XCTAssertTrue(FrequentItems.looksLikeShopName("ATM 090009 N. SARAJEVO"))
        XCTAssertTrue(FrequentItems.looksLikeShopName("40404-01331434-29056"))
        XCTAssertFalse(FrequentItems.looksLikeShopName("Coffee"))
        XCTAssertFalse(FrequentItems.looksLikeShopName("Chicken"))
        XCTAssertFalse(FrequentItems.looksLikeShopName("A"))
    }
}
