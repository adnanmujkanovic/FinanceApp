import SwiftData
import XCTest
@testable import FinanceApp

private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Europe/Sarajevo")!
    return cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
}

private var sarajevo: Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Europe/Sarajevo")!
    return cal
}

final class MonthStatsTests: XCTestCase {
    func testSpentByCategoryAndMonthFilter() {
        let cat = UUID()
        let list = [
            Expense(occurredAt: date(2026, 12, 2), item: "a", amountFening: 1000, categoryID: cat),
            Expense(occurredAt: date(2026, 12, 15), item: "b", amountFening: 500, categoryID: cat),
            Expense(occurredAt: date(2026, 12, 15), item: "c", amountFening: 250),
            Expense(occurredAt: date(2026, 11, 30), item: "old", amountFening: 9999, categoryID: cat),
        ]
        let spent = MonthStats.spentByCategory(list, in: date(2026, 12, 10), calendar: sarajevo)
        XCTAssertEqual(spent[cat], 1500)
        XCTAssertEqual(spent[Optional<UUID>.none], 250)
    }

    func testDailyTotalsIncludesZeroDays() {
        let list = [
            Expense(occurredAt: date(2026, 12, 2), item: "a", amountFening: 100),
            Expense(occurredAt: date(2026, 12, 2), item: "b", amountFening: 200),
        ]
        let days = MonthStats.dailyTotals(list, in: date(2026, 12, 1), calendar: sarajevo)
        XCTAssertEqual(days.count, 31)
        XCTAssertEqual(days[1].total, 300)
        XCTAssertEqual(days[0].total, 0)
    }

    func testOverdraftBalanceGoesNegative() {
        let bbi = Account(name: "BBI", type: .overdraft, overdraftLimitFening: 150_000, openingBalanceFening: 20_000)
        let list = [
            Expense(item: "rent", amountFening: 50_000, accountID: bbi.id),
            Expense(item: "other account", amountFening: 99_999, accountID: UUID()),
        ]
        let bal = MonthStats.balance(of: bbi, expenses: list)
        XCTAssertEqual(bal, -30_000)
        XCTAssertEqual(MonthStats.overdraftUsage(balanceFening: bal, limitFening: 150_000)!, 0.2, accuracy: 0.0001)
        XCTAssertNil(MonthStats.overdraftUsage(balanceFening: bal, limitFening: 0))
    }

    func testProgress() {
        XCTAssertEqual(MonthStats.progress(spent: 50, budget: 200)!, 0.25, accuracy: 0.0001)
        XCTAssertNil(MonthStats.progress(spent: 50, budget: 0))
    }
}

final class CSVExportTests: XCTestCase {
    func testHeaderAndRowMatchSpecFormat() {
        let cash = Account(name: "Cash", type: .cash)
        let adnan = Member(name: "Adnan")
        let eating = ExpenseCategory(name: "Eating out/coffee", group: .wants)
        let id = UUID(uuidString: "6F1C2B9E-0D3A-4A4E-9B1E-2F5F3C7D8A10")!
        let e = Expense(id: id, occurredAt: date(2026, 12, 2, 9), item: "Coffee", amountFening: 1500,
                        categoryID: eating.id, accountID: cash.id, memberID: adnan.id)
        e.updatedAt = Date(timeIntervalSince1970: 1_796_198_531) // 2026-12-02T08:02:11Z

        let csv = CSVExport.make(expenses: [e], categories: [eating], accounts: [cash], members: [adnan])
        let lines = csv.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines[0], "date,item,category,amount_bam,account,member,labels,id,updated_at")
        XCTAssertEqual(lines[1], "2026-12-02,Coffee,Eating out/coffee,15.00,Cash,Adnan,,6f1c2b9e-0d3a-4a4e-9b1e-2f5f3c7d8a10,2026-12-02T08:02:11Z")
    }

    func testEscapingDeletedAndUncategorized() {
        let e1 = Expense(occurredAt: date(2026, 12, 2), item: "Bread, milk \"fresh\"", amountFening: 350)
        e1.labels = ["trip", "gift"]
        let gone = Expense(item: "deleted", amountFening: 1)
        gone.deleted = true
        let csv = CSVExport.make(expenses: [e1, gone], categories: [], accounts: [], members: [])
        XCTAssertTrue(csv.contains("\"Bread, milk \"\"fresh\"\"\",Uncategorized,3.50,,,trip|gift,"))
        XCTAssertFalse(csv.contains("deleted"))
    }
}

final class PlannedMathTests: XCTestCase {
    func testDayClampedToMonthLength() {
        let feb = PlannedMath.dueDate(day: 31, inMonthOf: date(2026, 2, 10), calendar: sarajevo)
        XCTAssertEqual(sarajevo.component(.day, from: feb), 28)
    }

    func testNextDueRollsToNextMonth() {
        let next = PlannedMath.nextDue(day: 5, from: date(2026, 12, 10), calendar: sarajevo)
        XCTAssertEqual(sarajevo.component(.month, from: next), 1)
        XCTAssertEqual(sarajevo.component(.day, from: next), 5)
        let same = PlannedMath.nextDue(day: 10, from: date(2026, 12, 10), calendar: sarajevo)
        XCTAssertEqual(sarajevo.component(.month, from: same), 12)
    }

    func testDueSoonWindow() {
        let now = date(2026, 12, 10)
        XCTAssertTrue(PlannedMath.isDueSoon(day: 14, within: 7, now: now, calendar: sarajevo))
        XCTAssertFalse(PlannedMath.isDueSoon(day: 25, within: 7, now: now, calendar: sarajevo))
        // Day 5 already passed this month: next one is ~26 days away.
        XCTAssertFalse(PlannedMath.isDueSoon(day: 5, within: 7, now: now, calendar: sarajevo))
    }

    func testIsPaidMatchesNameInMonth() {
        let rent = PlannedPayment(name: "Rent", amountFening: 50_000, dayOfMonth: 1)
        let paid = Expense(occurredAt: date(2026, 12, 1), item: " rent ", amountFening: 50_000)
        let lastMonth = Expense(occurredAt: date(2026, 11, 1), item: "Rent", amountFening: 50_000)
        XCTAssertTrue(PlannedMath.isPaid(rent, expenses: [paid], now: date(2026, 12, 10), calendar: sarajevo))
        XCTAssertFalse(PlannedMath.isPaid(rent, expenses: [lastMonth], now: date(2026, 12, 10), calendar: sarajevo))
    }
}

final class NudgeMathTests: XCTestCase {
    func testThresholds() {
        XCTAssertNil(NudgeMath.newThreshold(spent: 700, budget: 1000, alreadySent: []))
        XCTAssertEqual(NudgeMath.newThreshold(spent: 800, budget: 1000, alreadySent: []), 80)
        XCTAssertNil(NudgeMath.newThreshold(spent: 900, budget: 1000, alreadySent: [80]))
        XCTAssertEqual(NudgeMath.newThreshold(spent: 1000, budget: 1000, alreadySent: [80]), 100)
        XCTAssertEqual(NudgeMath.newThreshold(spent: 1500, budget: 1000, alreadySent: []), 100)
        XCTAssertNil(NudgeMath.newThreshold(spent: 1500, budget: 1000, alreadySent: [80, 100]))
        XCTAssertNil(NudgeMath.newThreshold(spent: 500, budget: 0, alreadySent: []))
    }
}

final class PinnedItemsTests: XCTestCase {
    func testPinnedComeFirstAndUnknownPinnedKept() {
        let list = [
            Expense(occurredAt: date(2026, 12, 1), item: "Coffee", amountFening: 1500),
            Expense(occurredAt: date(2026, 12, 2), item: "Coffee", amountFening: 1500),
            Expense(occurredAt: date(2026, 12, 3), item: "Bread", amountFening: 150),
        ]
        let top = FrequentItems.top(from: list, limit: 3, pinned: ["bread", "Pharmacy"])
        XCTAssertEqual(top.map(\.normalized), ["bread", "pharmacy", "coffee"])
        XCTAssertEqual(top[1].count, 0)
        XCTAssertFalse(top[1].isFixedPrice)
    }
}

final class SyncCodingTests: XCTestCase {
    func testPostgresTimestampParsing() {
        let d1 = SyncCoding.date(from: "2026-12-02T08:02:11.123456+00:00")
        let d2 = SyncCoding.date(from: "2026-12-02T08:02:11+00:00")
        XCTAssertNotNil(d1); XCTAssertNotNil(d2)
        XCTAssertEqual(d1!.timeIntervalSince1970, 1_796_198_531.123, accuracy: 0.001)
    }

    func testDateStringHasNoPlusForQueryStrings() {
        let s = SyncCoding.string(from: Date(timeIntervalSince1970: 1_796_198_531.5))
        XCTAssertTrue(s.hasSuffix("Z"))
        XCTAssertFalse(s.contains("+"))
    }

    func testOptionalsEncodeAsExplicitNull() throws {
        let dto = ExpenseDTO(
            id: UUID(), householdId: UUID(), occurredAt: Date(), item: "x", amountFening: 100, currency: "BAM",
            categoryId: nil, accountId: nil, memberId: nil, labels: [], note: "", categorySource: "none",
            confidence: nil, deleted: false, updatedAt: Date()
        )
        let json = String(data: try SyncCoding.encoder.encode(dto), encoding: .utf8)!
        XCTAssertTrue(json.contains("\"category_id\":null"), json)
        XCTAssertTrue(json.contains("\"household_id\""), json)
        XCTAssertTrue(json.contains("\"amount_fening\":100"), json)
    }

    func testDTORoundTrip() throws {
        let e = Expense(item: "Konzum", amountFening: 1234, categoryID: UUID(), categorySource: .rule, confidence: 1)
        let hid = UUID()
        let data = try SyncCoding.encoder.encode(e.dto(hid))
        let back = try SyncCoding.decoder.decode(ExpenseDTO.self, from: data)
        XCTAssertEqual(back.id, e.id)
        XCTAssertEqual(back.householdId, hid)
        XCTAssertEqual(back.categorySource, "rule")
        XCTAssertEqual(back.updatedAt.timeIntervalSince1970, e.updatedAt.timeIntervalSince1970, accuracy: 0.002)
    }
}

final class IncomeAndMemberStatsTests: XCTestCase {
    func testBalanceIncludesIncomeAndIgnoresDeleted() {
        let acc = Account(name: "Intesa", type: .current, openingBalanceFening: 10_000)
        let spend = Expense(item: "x", amountFening: 2_500, accountID: acc.id)
        let salary = Income(amountFening: 150_000, accountID: acc.id)
        let gone = Income(amountFening: 99_999, accountID: acc.id)
        gone.deleted = true
        let other = Income(amountFening: 77_777, accountID: UUID())
        XCTAssertEqual(MonthStats.balance(of: acc, expenses: [spend], incomes: [salary, gone, other]), 157_500)
        XCTAssertEqual(MonthStats.balance(of: acc, expenses: [spend]), 7_500)
    }

    func testIncomeTotalOnlyCountsTheMonth() {
        let dec = Income(receivedAt: date(2026, 12, 1), amountFening: 100_000)
        let nov = Income(receivedAt: date(2026, 11, 30), amountFening: 50_000)
        XCTAssertEqual(MonthStats.incomeTotal([dec, nov], in: date(2026, 12, 15), calendar: sarajevo), 100_000)
    }

    func testSpentAndIncomeByMember() {
        let adnan = UUID(), wife = UUID()
        let list = [
            Expense(occurredAt: date(2026, 12, 2), item: "a", amountFening: 1_000, memberID: adnan),
            Expense(occurredAt: date(2026, 12, 3), item: "b", amountFening: 500, memberID: wife),
            Expense(occurredAt: date(2026, 12, 4), item: "c", amountFening: 250, memberID: adnan),
            Expense(occurredAt: date(2026, 12, 4), item: "d", amountFening: 75),
            Expense(occurredAt: date(2026, 11, 4), item: "old", amountFening: 9_999, memberID: wife),
        ]
        let spent = MonthStats.spentByMember(list, in: date(2026, 12, 10), calendar: sarajevo)
        XCTAssertEqual(spent[adnan], 1_250)
        XCTAssertEqual(spent[wife], 500)
        XCTAssertEqual(spent[Optional<UUID>.none], 75)

        let earned = MonthStats.incomeByMember(
            [Income(receivedAt: date(2026, 12, 1), amountFening: 200_000, memberID: adnan),
             Income(receivedAt: date(2026, 12, 5), amountFening: 150_000, memberID: wife)],
            in: date(2026, 12, 10), calendar: sarajevo)
        XCTAssertEqual(earned[adnan], 200_000)
        XCTAssertEqual(earned[wife], 150_000)
    }

    func testIncomeDTOEncodesNullsAndRoundTrips() throws {
        let inc = Income(source: "Salary", amountFening: 150_000)
        let hid = UUID()
        let json = String(data: try SyncCoding.encoder.encode(inc.dto(hid)), encoding: .utf8)!
        XCTAssertTrue(json.contains("\"account_id\":null"), json)
        XCTAssertTrue(json.contains("\"received_at\""), json)
        let back = try SyncCoding.decoder.decode(IncomeDTO.self, from: Data(json.utf8))
        XCTAssertEqual(back.amountFening, 150_000)
        XCTAssertEqual(back.householdId, hid)
    }
}

final class DebtTests: XCTestCase {
    func testSignedParsing() {
        XCTAssertEqual(Money.parseSignedFening("-520"), -52_000)
        XCTAssertEqual(Money.parseSignedFening("\u{2212}12,5"), -1_250)
        XCTAssertEqual(Money.parseSignedFening("300"), 30_000)
        XCTAssertNil(Money.parseSignedFening("-"))
        XCTAssertNil(Money.parseSignedFening("--5"))
        XCTAssertNil(Money.parseSignedFening("abc"))
    }

    func testInterestAndPrincipalSplit() {
        // 12,000 KM at 6% a year: interest this month is 60 KM.
        XCTAssertEqual(LoanMath.interestPortion(balance: 1_200_000, aprPercent: 6), 6_000)
        XCTAssertEqual(LoanMath.principalPortion(payment: 50_000, balance: 1_200_000, aprPercent: 6), 44_000)
        // Payment below interest repays nothing; payment above the balance is capped.
        XCTAssertEqual(LoanMath.principalPortion(payment: 4_000, balance: 1_200_000, aprPercent: 6), 0)
        XCTAssertEqual(LoanMath.principalPortion(payment: 99_999_999, balance: 5_000, aprPercent: 0), 5_000)
    }

    func testPayoffSimulation() {
        // Interest-free: 1,000 KM at 100 KM a month is exactly 10 months and no interest.
        let free = LoanMath.payoff(balance: 100_000, aprPercent: 0, payment: 10_000)
        XCTAssertEqual(free, LoanMath.Payoff(months: 10, totalInterestFening: 0))
        // With interest it takes longer and costs something.
        let paid = LoanMath.payoff(balance: 100_000, aprPercent: 12, payment: 10_000)!
        XCTAssertGreaterThan(paid.months, 10)
        XCTAssertGreaterThan(paid.totalInterestFening, 0)
        // A payment that never covers the interest never pays off.
        XCTAssertNil(LoanMath.payoff(balance: 1_000_000, aprPercent: 24, payment: 10_000))
        XCTAssertNil(LoanMath.payoff(balance: 1_000, aprPercent: 5, payment: 0))
        XCTAssertEqual(LoanMath.payoff(balance: 0, aprPercent: 5, payment: 0), LoanMath.Payoff(months: 0, totalInterestFening: 0))
    }

    func testPaidFractionIsClamped() {
        XCTAssertEqual(LoanMath.paidFraction(original: 100_000, balance: 25_000), 0.75, accuracy: 0.0001)
        XCTAssertEqual(LoanMath.paidFraction(original: 100_000, balance: 150_000), 0)
        XCTAssertEqual(LoanMath.paidFraction(original: 0, balance: 0), 0)
    }

    func testCreditCardBalanceAndUsage() {
        let visa = Account(name: "Visa", type: .credit, overdraftLimitFening: 300_000, openingBalanceFening: -100_000)
        let spend = Expense(item: "shop", amountFening: 20_000, accountID: visa.id)
        let bal = MonthStats.balance(of: visa, expenses: [spend])
        XCTAssertEqual(bal, -120_000)
        XCTAssertEqual(MonthStats.overdraftUsage(balanceFening: bal, limitFening: 300_000)!, 0.4, accuracy: 0.0001)
    }

    func testIncomeBySourceGroupsAndReceivedDetection() {
        let may = date(2026, 12, 2)
        let list = [
            Income(receivedAt: may, source: "Salary", amountFening: 200_000),
            Income(receivedAt: may, source: "Rent: flat 1", amountFening: 60_000),
            Income(receivedAt: may, source: " rent: FLAT 1 ", amountFening: 5_000),
            Income(receivedAt: date(2026, 11, 2), source: "Salary", amountFening: 999_999),
        ]
        let rows = IncomeBreakdown.bySource(list, in: may, calendar: sarajevo)
        XCTAssertEqual(rows.map(\.total), [200_000, 65_000])
        let source = IncomeSource(name: "Rent: flat 1", amountFening: 60_000)
        XCTAssertTrue(IncomeBreakdown.isReceived(source, incomes: list, now: may, calendar: sarajevo))
        XCTAssertFalse(IncomeBreakdown.isReceived(IncomeSource(name: "Rent: flat 2", amountFening: 1), incomes: list, now: may, calendar: sarajevo))
    }

    func testLoanAndSourceDTOsEncodeNulls() throws {
        let hid = UUID()
        let loan = Loan(name: "Car", originalFening: 2_000_000, balanceFening: 1_500_000, aprPercent: 6.5)
        let json = String(data: try SyncCoding.encoder.encode(loan.dto(hid)), encoding: .utf8)!
        XCTAssertTrue(json.contains("\"account_id\":null"), json)
        XCTAssertTrue(json.contains("\"apr_percent\":6.5"), json)
        let back = try SyncCoding.decoder.decode(LoanDTO.self, from: Data(json.utf8))
        XCTAssertEqual(back.balanceFening, 1_500_000)
        let src = String(data: try SyncCoding.encoder.encode(IncomeSource(name: "Rent", amountFening: 100).dto(hid)), encoding: .utf8)!
        XCTAssertTrue(src.contains("\"member_id\":null"), src)
    }
}

/// The SMS samples below are invented guesses at how Bosnian banks word their messages, not real messages.
/// They pin down the parser's rules; real examples from BBI and Intesa should be added once available.
final class SMSParserTests: XCTestCase {
    func testAmountFormats() {
        XCTAssertEqual(SMSParser.parseAmount("15,50"), 1_550)
        XCTAssertEqual(SMSParser.parseAmount("15.50"), 1_550)
        XCTAssertEqual(SMSParser.parseAmount("1.234,56"), 123_456)
        XCTAssertEqual(SMSParser.parseAmount("1,234.56"), 123_456)
        XCTAssertEqual(SMSParser.parseAmount("15.000"), 1_500_000)
        XCTAssertEqual(SMSParser.parseAmount("1 234,50"), 123_450)
        XCTAssertEqual(SMSParser.parseAmount("12"), 1_200)
    }

    func testCardPurchase() {
        let r = SMSParser.parse("Kupovina POS 23.50 KM kod Konzum Sarajevo. Raspolozivo: 1.204,10 KM")
        XCTAssertEqual(r?.kind, .expense)
        XCTAssertEqual(r?.amountFening, 2_350)
        XCTAssertEqual(r?.merchant, "Konzum Sarajevo")
    }

    func testBalanceIsNotTakenAsTheAmount() {
        let r = SMSParser.parse("Raspolozivo stanje 3.400,00 KM. Placanje 12,00 KM Bingo")
        XCTAssertEqual(r?.amountFening, 1_200)
    }

    func testIncome() {
        let r = SMSParser.parse("Priliv na racun 2.150,00 KM. Opis: Plata 11/2026")
        XCTAssertEqual(r?.kind, .income)
        XCTAssertEqual(r?.amountFening, 215_000)
    }

    func testAmbiguousDefaultsToExpense() {
        XCTAssertEqual(SMSParser.parse("Transakcija 45,00 KM")?.kind, .expense)
    }

    func testNoAmountMeansNil() {
        XCTAssertNil(SMSParser.parse("Vas PIN je promijenjen."))
        XCTAssertNil(SMSParser.parse("Verifikacioni kod 482913"))
    }
}

final class BillInboxTests: XCTestCase {
    func testOverdueOnlyWhenPendingAndPastDue() {
        let now = date(2026, 12, 2)
        let past = BillInboxItem(vendor: "BH Telecom", amountFening: 19_830, dueAt: date(2026, 11, 25))
        let future = BillInboxItem(vendor: "m:tel", amountFening: 100, dueAt: date(2026, 12, 20))
        let paid = BillInboxItem(vendor: "x", amountFening: 1, dueAt: date(2026, 11, 1), status: BillInboxItem.paid)
        XCTAssertTrue(past.isOverdue(now: now, calendar: sarajevo))
        XCTAssertFalse(future.isOverdue(now: now, calendar: sarajevo))
        XCTAssertFalse(paid.isOverdue(now: now, calendar: sarajevo))
    }

    func testDTONullDueDateAndRoundTrip() throws {
        let hid = UUID()
        let bill = BillInboxItem(vendor: "ASA Banka", amountFening: 110_628, source: "gmail", sourceRef: "msg-1")
        let json = String(data: try SyncCoding.encoder.encode(bill.dto(hid)), encoding: .utf8)!
        XCTAssertTrue(json.contains("\"due_at\":null"), json)
        XCTAssertTrue(json.contains("\"source_ref\":\"msg-1\""), json)
        let back = try SyncCoding.decoder.decode(BillInboxDTO.self, from: Data(json.utf8))
        XCTAssertEqual(back.amountFening, 110_628)
        XCTAssertEqual(back.status, "pending")
    }
}

/// The pairing rules that stop one purchase becoming two entries when it is typed, texted by the bank and emailed as a receipt.
final class DuplicateMatchTests: XCTestCase {
    private let now = Date()
    private let intesa = UUID()
    private let bbi = UUID()

    private func entry(_ amount: Int, labels: [String] = [], account: UUID? = nil, secondsAgo: TimeInterval = 0) -> Expense {
        Expense(occurredAt: now.addingTimeInterval(-secondsAgo), item: "x", amountFening: amount, accountID: account, labels: labels)
    }

    func testTextConfirmsTypedEntry() {
        let typed = entry(250)
        XCTAssertTrue(DuplicateMatch.candidateForSMS(amount: 250, accountID: intesa, at: now, in: [typed]) === typed)
    }

    func testTypedJoinsTextEntryButNotTwice() {
        let fromText = entry(250, labels: ["sms"], account: intesa)
        XCTAssertTrue(DuplicateMatch.candidateForManual(amount: 250, accountID: nil, at: now, in: [fromText]) === fromText)
        fromText.labels.append("hand")
        XCTAssertNil(DuplicateMatch.candidateForManual(amount: 250, accountID: nil, at: now, in: [fromText]))
    }

    func testTypedEntryIsNeverACandidateForAnotherTypedEntry() {
        XCTAssertNil(DuplicateMatch.candidateForManual(amount: 250, accountID: nil, at: now, in: [entry(250)]))
    }

    func testOneTextConfirmsOnlyOneEntry() {
        let first = entry(250, labels: ["sms", "hand"], account: intesa, secondsAgo: 60)
        let second = entry(250, secondsAgo: 10)
        XCTAssertTrue(DuplicateMatch.candidateForSMS(amount: 250, accountID: intesa, at: now, in: [first, second]) === second)
        XCTAssertNil(DuplicateMatch.candidateForSMS(amount: 250, accountID: intesa, at: now, in: [first]))
    }

    func testReceiptEntryCanBeConfirmedByTextAndJoinedByHand() {
        let receipt = entry(4440, labels: ["online"], account: intesa)
        XCTAssertTrue(DuplicateMatch.candidateForSMS(amount: 4440, accountID: intesa, at: now, in: [receipt]) === receipt)
        XCTAssertTrue(DuplicateMatch.candidateForManual(amount: 4440, accountID: nil, at: now, in: [receipt]) === receipt)
    }

    func testDifferentAmountTimeOrAccountNeverMatch() {
        let e = entry(500, labels: ["sms"], account: bbi)
        XCTAssertNil(DuplicateMatch.candidateForManual(amount: 501, accountID: nil, at: now, in: [e]))
        XCTAssertNil(DuplicateMatch.candidateForManual(amount: 500, accountID: intesa, at: now, in: [e]))
        let old = entry(500, labels: ["sms"], secondsAgo: 5 * 3600)
        XCTAssertNil(DuplicateMatch.candidateForManual(amount: 500, accountID: nil, at: now, in: [old]))
        let deleted = entry(500, labels: ["sms"]); deleted.deleted = true
        XCTAssertNil(DuplicateMatch.candidateForManual(amount: 500, accountID: nil, at: now, in: [deleted]))
    }

    func testNearestInTimeWins() {
        let near = entry(250, secondsAgo: 60), far = entry(250, secondsAgo: 3000)
        XCTAssertTrue(DuplicateMatch.candidateForSMS(amount: 250, accountID: nil, at: now, in: [far, near]) === near)
    }

    func testGenericItemNamesAreReplaceable() {
        XCTAssertTrue(DuplicateMatch.isGeneric(item: "Card payment"))
        XCTAssertTrue(DuplicateMatch.isGeneric(item: "POS purchase"))
        XCTAssertTrue(DuplicateMatch.isGeneric(item: "Payment order 1031307"))
        XCTAssertTrue(DuplicateMatch.isGeneric(item: ""))
        XCTAssertFalse(DuplicateMatch.isGeneric(item: "Konzum"))
    }
}

final class EuroMoneyTests: XCTestCase {
    func testFixedPegConversion() {
        XCTAssertEqual(Money.bamFening(euroCents: 100), 196)       // 1.00 EUR = 1.95583 KM
        XCTAssertEqual(Money.bamFening(euroCents: 91339), 178_644) // 913.39 EUR
        XCTAssertEqual(Money.bamFening(euroCents: -550), -1076)
    }

    func testEuroFormatting() {
        XCTAssertEqual(Money.formatEuro(cents: 91339), "€913.39")
        XCTAssertEqual(Money.formatEuro(cents: -989), "-€9.89")
        XCTAssertEqual(Money.formatEuro(cents: 229, signed: true), "+€2.29")
        XCTAssertEqual(Money.formatEuro(cents: 5), "€0.05")
    }
}

final class GoalMathTests: XCTestCase {
    func testProgressIsSavedOverTarget() {
        let pot = Pot(name: "Japan", targetFening: 100_000)
        pot.balanceFening = 40_000
        XCTAssertEqual(GoalMath.progress(pot), 0.4, accuracy: 0.0001)
    }

    func testNoTargetMeansNoProgress() {
        XCTAssertEqual(GoalMath.progress(Pot(name: "Rainy day")), 0)
    }

    func testNeededPerMonthRoundsUp() {
        let pot = Pot(name: "Greece", targetFening: 100_000)
        pot.balanceFening = 40_000
        pot.deadline = Calendar.current.date(byAdding: .month, value: 5, to: .now)
        // 600 KM left over 6 monthly payments counting this month.
        XCTAssertEqual(GoalMath.neededPerMonth(pot), 10_000)
    }

    func testReachedGoalNeedsNothing() {
        let pot = Pot(name: "Done", targetFening: 1_000)
        pot.balanceFening = 1_000
        pot.deadline = .now
        XCTAssertEqual(GoalMath.neededPerMonth(pot), 0)
    }
}

final class EventStyleTests: XCTestCase {
    func testIconComesFromTheTitle() {
        XCTAssertEqual(EventStyle.symbol(title: "Odbojka", kind: .kids, picked: ""), "figure.volleyball")
        XCTAssertEqual(EventStyle.symbol(title: "Singing lesson", kind: .kids, picked: ""), "mic.fill")
        XCTAssertEqual(EventStyle.symbol(title: "Plivanje", kind: .other, picked: ""), "figure.pool.swim")
    }

    func testPickedIconWinsAndUnknownFallsBackToTheType() {
        XCTAssertEqual(EventStyle.symbol(title: "Odbojka", kind: .kids, picked: "star.fill"), "star.fill")
        XCTAssertEqual(EventStyle.symbol(title: "Something", kind: .trip, picked: ""), "airplane")
    }

    func testKidNamesRoundTrip() {
        let e = FamilyEvent(title: "x")
        e.kidNames = ["Ema", "Lana"]
        XCTAssertEqual(e.kids, "Ema, Lana")
        XCTAssertEqual(e.kidNames, ["Ema", "Lana"])
    }
}

final class BriefingTests: XCTestCase {
    func testTasksForOnePersonTodayAndOverdue() {
        let now = date(2026, 12, 3)
        let overdue = FamilyTask(title: "Pay kindergarten")
        overdue.assignee = "Adnan"
        overdue.dueAt = date(2026, 12, 1)
        let today = FamilyTask(title: "Call dentist")
        today.assignee = "Adnan"
        today.dueAt = date(2026, 12, 3, 9)
        let other = FamilyTask(title: "Tidy room")
        other.assignee = "Ema"
        other.dueAt = date(2026, 12, 3)
        let later = FamilyTask(title: "Renew insurance")
        later.assignee = "Adnan"
        later.dueAt = date(2026, 12, 20)

        let text = Briefing.tasks(person: "adnan", tasks: [overdue, today, other, later], now: now)
        XCTAssertTrue(text.contains("2 things"))
        XCTAssertTrue(text.contains("Pay kindergarten, overdue"))
        XCTAssertTrue(text.contains("Call dentist"))
        XCTAssertFalse(text.contains("Tidy room"))
        XCTAssertFalse(text.contains("Renew insurance"))
    }

    func testEmptyTasksAndCalendar() {
        XCTAssertTrue(Briefing.tasks(person: "Adnan", tasks: [], now: date(2026, 12, 3)).hasPrefix("Nothing is due today"))
        XCTAssertEqual(Briefing.calendar(dayOffset: 0, events: [], members: [], now: date(2026, 12, 3)), "Today the calendar is empty.")
    }

    func testCalendarReadsKidAndTime() {
        let e = FamilyEvent(title: "Volleyball", startsAt: date(2026, 12, 3, 17))
        e.kidNames = ["Ema"]
        let text = Briefing.calendar(dayOffset: 0, events: [e], members: [], now: date(2026, 12, 3, 8))
        XCTAssertTrue(text.contains("Volleyball for Ema"))
        XCTAssertTrue(text.hasPrefix("Today you have 1 thing"))
    }

    func testShoppingAndMeals() {
        XCTAssertEqual(Briefing.shopping([]), "The shopping list is empty.")
        let milk = ShoppingItem(name: "Milk")
        let bread = ShoppingItem(name: "Bread")
        XCTAssertEqual(Briefing.shopping([milk, bread]), "2 things to buy: Milk and Bread.")
        let dinner = MealEntry(dayAt: date(2026, 12, 3, 0), slot: "dinner", meal: "Pasta")
        XCTAssertEqual(Briefing.meals(meals: [dinner], now: date(2026, 12, 3)), "Dinner today is Pasta.")
    }
}

@MainActor
final class TaskRepeatTests: XCTestCase {
    private var context: ModelContext { Persistence.makeContainer(inMemory: true).mainContext }

    func testRepeatMovesToTheNextFutureDate() {
        let t = FamilyTask(title: "Tire swap")
        t.dueAt = date(2026, 4, 1)
        t.repeatUnit = "month"
        t.repeatEvery = 6
        HouseholdStore.complete(t, in: context, now: date(2026, 4, 2))
        XCTAssertFalse(t.done)
        XCTAssertEqual(t.dueAt, date(2026, 10, 1))
    }

    func testPlainTaskIsDone() {
        let t = FamilyTask(title: "Sign form")
        HouseholdStore.complete(t, in: context)
        XCTAssertTrue(t.done)
    }

    func testRotationHandsOverAndRewardIsPaid() {
        let ctx = context
        let pot = Pot(name: "Mia's pocket money")
        pot.owner = "Mia"
        ctx.insert(pot)
        let t = FamilyTask(title: "Dishes")
        t.assignee = "Mia"
        t.rotation = "Mia, Lea"
        t.rewardFening = 200
        t.dueAt = date(2026, 12, 6)
        t.repeatUnit = "week"
        HouseholdStore.complete(t, in: ctx, now: date(2026, 12, 6))
        XCTAssertEqual(t.assignee, "Lea")
        XCTAssertEqual(pot.balanceFening, 200)
        XCTAssertEqual(t.dueAt, date(2026, 12, 13))
    }
}

final class SplitMathTests: XCTestCase {
    func testOneAdultPaidAndOwesAreSquared() {
        let a = UUID(), b = UUID()
        let c1 = SharedCost(title: "Plumber", amountFening: 10_000, paidBy: a)
        let c2 = SharedCost(title: "School trip", amountFening: 4_000, paidBy: b)
        let bal = SplitMath.balances(costs: [c1, c2], members: [a, b])
        XCTAssertEqual(bal.first { $0.memberID == a }?.netFening, 3_000)
        let t = SplitMath.settleUp(bal)
        XCTAssertEqual(t, [SplitMath.Transfer(from: b, to: a, fening: 3_000)])
    }

    func testSettledCostsAreIgnored() {
        let a = UUID(), b = UUID()
        let c = SharedCost(title: "Old", amountFening: 5_000, paidBy: a)
        c.settled = true
        XCTAssertTrue(SplitMath.settleUp(SplitMath.balances(costs: [c], members: [a, b])).isEmpty)
    }
}

final class StarterTaskTests: XCTestCase {
    func testFirstDueIsNextOccurrence() {
        let s = StarterTask.all.first { $0.id == "tire-spring" }!
        XCTAssertEqual(s.firstDue(now: date(2026, 12, 3)), date(2027, 4, 1))
        XCTAssertEqual(s.firstDue(now: date(2026, 2, 1)), date(2026, 4, 1))
    }
}

final class DecisionTests: XCTestCase {
    func testRepayingSkipsInterestAndEndsSooner() {
        let r = RepayVsInvest.compare(balance: 1_000_000, aprPercent: 4, payment: 100_000, lumpSum: 200_000, expectedReturnPercent: 0)
        XCTAssertNotNil(r)
        XCTAssertGreaterThan(r!.interestSavedFening, 0)
        XCTAssertGreaterThan(r!.monthsSaved, 0)
        XCTAssertEqual(r!.investedGainFening, 0)
        XCTAssertTrue(r!.repayingWins)
    }

    func testHighReturnCanBeatALowRateLoan() {
        let r = RepayVsInvest.compare(balance: 1_000_000, aprPercent: 1, payment: 50_000, lumpSum: 200_000, expectedReturnPercent: 10)
        XCTAssertEqual(r?.repayingWins, false)
    }

    func testLumpSumLargerThanBalanceIsRejected() {
        XCTAssertNil(RepayVsInvest.compare(balance: 100, aprPercent: 4, payment: 50, lumpSum: 500, expectedReturnPercent: 5))
    }

    func testConcentrationWarning() {
        let s = PortfolioMath.slices([("NVDA", 50_000), ("MSFT", 5_000), ("VRT", 5_000)])
        XCTAssertEqual(s.first?.symbol, "NVDA")
        XCTAssertNotNil(PortfolioMath.concentrationNote(s))
        let even = PortfolioMath.slices([("A", 100), ("B", 100), ("C", 100), ("D", 100)])
        XCTAssertNil(PortfolioMath.concentrationNote(even))
    }
}

final class HomeBalanceTests: XCTestCase {
    func testNetWorthCombinesCashCardsLoansAndInvestments() {
        let bank = Account(name: "BBI", type: .current)
        bank.openingBalanceFening = 500_000
        let card = Account(name: "Visa", type: .credit)
        card.openingBalanceFening = -100_000
        let loan = Loan(name: "Mortgage", originalFening: 5_000_000, balanceFening: 4_000_000)
        let source = IncomeSource(name: "Salary", amountFening: 500_000)
        let b = HomeBalance.make(accounts: [bank, card], expenses: [], incomes: [], loans: [loan],
                                 sources: [source], pots: [], investmentsEurCents: 100_000)
        XCTAssertEqual(b.onHandFening, 500_000)
        XCTAssertEqual(b.cardDebtFening, 100_000)
        XCTAssertEqual(b.freeAfterCardsFening, 400_000)
        XCTAssertEqual(b.monthlyIncomeFening, 500_000)
        XCTAssertEqual(b.netWorthFening, 500_000 + 195_583 - 100_000 - 4_000_000)
    }
}

final class PropertyValueTests: XCTestCase {
    func testValueUsesSizeAndPriceAndConvertsEuro() {
        let home = Property(name: "Home", areaM2: 106, pricePerM2: 5700)
        XCTAssertEqual(home.valueFening, 60_420_000)
        let athens = Property(name: "Athens", areaM2: 30, pricePerM2: 3000, currency: "EUR", status: "empty")
        XCTAssertEqual(athens.valueFening, Int((9_000_000 * Money.bamPerEuro).rounded()))
    }

    func testTotalWorthAddsProperty() {
        let loan = Loan(name: "Mortgage", originalFening: 5_000_000, balanceFening: 4_000_000)
        let home = Property(name: "Home", areaM2: 100, pricePerM2: 1000)
        let b = HomeBalance.make(accounts: [], expenses: [], incomes: [], loans: [loan], sources: [], pots: [],
                                 investmentsEurCents: 0, properties: [home])
        XCTAssertEqual(b.propertyFening, 10_000_000)
        XCTAssertEqual(b.totalWorthFening, 6_000_000)
    }
}

final class YearlyBillTests: XCTestCase {
    func testYearlyBillOnlyOccursInItsMonth() {
        let p = PlannedPayment(name: "Alarm", amountFening: 120_000, dayOfMonth: 10)
        p.everyMonths = 12; p.anchorMonth = 9
        XCTAssertTrue(PlannedMath.occurs(p, inMonthOf: date(2026, 9, 1)))
        XCTAssertFalse(PlannedMath.occurs(p, inMonthOf: date(2026, 10, 1)))
        XCTAssertEqual(PlannedMath.monthlyEquivalent(p), 10_000)
    }

    func testNextDueSkipsMonthsTheBillDoesNotFallIn() {
        let p = PlannedPayment(name: "Alarm", amountFening: 120_000, dayOfMonth: 10)
        p.everyMonths = 12; p.anchorMonth = 9
        let next = PlannedMath.nextDue(p, from: date(2026, 12, 3))
        XCTAssertEqual(Calendar.current.component(.month, from: next), 9)
        XCTAssertEqual(Calendar.current.component(.year, from: next), 2027)
    }

    func testTransferExpensesAreNotSpending() {
        let atm = Expense(occurredAt: date(2026, 12, 1), item: "ATM", amountFening: 10_000, labels: ["transfer"])
        let shop = Expense(occurredAt: date(2026, 12, 1), item: "Bread", amountFening: 300)
        let spent = MonthStats.entries([atm, shop], in: date(2026, 12, 1)).reduce(0) { $0 + $1.amountFening }
        XCTAssertEqual(spent, 300)
    }
}

final class ForecastTests: XCTestCase {
    func testForecastAddsExpectedMoneyInItsMonthAndYearlyBillsOnce() {
        let now = date(2026, 12, 3)
        let salary = IncomeSource(name: "Salary", amountFening: 400_000, dayOfMonth: 10)
        let alarm = PlannedPayment(name: "Alarm", amountFening: 120_000, dayOfMonth: 10)
        alarm.everyMonths = 12; alarm.anchorMonth = 9
        let profit = Expectation(title: "Profit", amountFening: 6_000_000, expectedAt: date(2026, 12, 31))
        let m = Forecast.months(now: now, startFening: 0, sources: [salary], bills: [alarm], loans: [],
                                expectations: [profit], variableFening: 0)
        XCTAssertEqual(m.count, 12)
        XCTAssertEqual(m[0].inFening, 400_000 + 6_000_000)
        XCTAssertEqual(m.filter { $0.outFening == 120_000 }.count, 1)
    }

    func testFixedCostsSkipLoansPaidFromSalary() {
        let salary = IncomeSource(name: "Salary", amountFening: 400_000)
        let loan = Loan(name: "ASA", originalFening: 1_000_000, balanceFening: 500_000, monthlyPaymentFening: 50_000)
        loan.paidFromSalary = true
        XCTAssertEqual(FixedCosts.make(sources: [salary], bills: [], loans: [loan]).availableFening, 400_000)
    }
}

final class PocketMoneyTests: XCTestCase {
    func testRotationStaysWithOneChildWithoutNames() {
        let t = FamilyTask(title: "Table")
        t.assignee = "Mila"
        XCTAssertEqual(HouseholdStore.nextInRotation(t), "Mila")
    }
}

final class SavingsOnlyTests: XCTestCase {
    func testSavingsOnlyIncomeIsNotFreeToSpend() {
        let salary = IncomeSource(name: "Salary", amountFening: 400_000)
        let rent = IncomeSource(name: "Rent", amountFening: 110_000)
        rent.savingsOnly = true
        let fixed = FixedCosts.make(sources: [salary, rent], bills: [], loans: [])
        XCTAssertEqual(fixed.availableFening, 400_000)
        XCTAssertEqual(fixed.savingsFening, 110_000)
    }
}

@MainActor
final class IncomeReceiverTests: XCTestCase {
    func testSavingsOnlyRentFillsItsGoal() throws {
        let container = try ModelContainer(for: Pot.self, Income.self, IncomeSource.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let pot = Pot(name: "Athens")
        context.insert(pot)
        let rent = IncomeSource(name: "Athens rent", amountFening: 78_000)
        rent.savingsOnly = true
        rent.savingsGoalID = pot.id
        context.insert(rent)
        IncomeReceiver.receive(rent, memberID: nil, in: context)
        XCTAssertEqual(pot.balanceFening, 78_000)
        let incomes = try context.fetch(FetchDescriptor<Income>())
        XCTAssertEqual(incomes.count, 1)
    }
}

final class RoutineTests: XCTestCase {
    func testRoutineRunsOnItsWeekdaysOnly() {
        let r = Routine(name: "Friday pickup", steps: "A\nB\n\nC", weekdays: "6")
        XCTAssertEqual(r.stepList, ["A", "B", "C"])
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Sarajevo")!
        XCTAssertTrue(r.runs(on: date(2026, 12, 4), calendar: cal))   // a Friday
        XCTAssertFalse(r.runs(on: date(2026, 12, 3), calendar: cal))  // a Thursday
    }
}

final class SubscriptionAndReviewTests: XCTestCase {
    func testDetectsMonthlyPaymentAndSkipsPlannedOnes() {
        let now = date(2026, 12, 4)
        var expenses: [Expense] = []
        for m in [8, 9, 10, 11] { expenses.append(Expense(occurredAt: date(2026, m, 12), item: "Netflix", amountFening: 1_200)) }
        for m in [9, 10, 11] { expenses.append(Expense(occurredAt: date(2026, m, 3), item: "Bakery", amountFening: 500 * m)) }
        let found = SubscriptionDetector.find(expenses: expenses, planned: [], now: now)
        XCTAssertEqual(found.map(\.name), ["Netflix"])
        let planned = PlannedPayment(name: "Netflix", amountFening: 1_200, dayOfMonth: 12)
        XCTAssertTrue(SubscriptionDetector.find(expenses: expenses, planned: [planned], now: now).isEmpty)
    }

    func testReviewIgnoresTransfersAndCountsUncategorized() {
        let month = date(2026, 11, 15)
        let atm = Expense(occurredAt: date(2026, 11, 2), item: "ATM", amountFening: 10_000, labels: ["transfer"])
        let a = Expense(occurredAt: date(2026, 11, 5), item: "Bread", amountFening: 300)
        let r = MonthlyReview.make(month: month, expenses: [atm, a], incomes: [], categories: [], sources: [], planned: [])
        XCTAssertEqual(r.spentFening, 300)
        XCTAssertEqual(r.uncategorizedCount, 1)
    }

    func testSeriesIDIsStable() {
        let s = UUID()
        let d = date(2026, 12, 11)
        XCTAssertEqual(EventSeries.derivedID(series: s, start: d), EventSeries.derivedID(series: s, start: d))
        XCTAssertNotEqual(EventSeries.derivedID(series: s, start: d), EventSeries.derivedID(series: s, start: date(2026, 12, 18)))
    }
}

final class RecordTests: XCTestCase {
    func testYearlyRecordRollsToTheNextBirthday() {
        let r = FamilyRecord(kind: "birthday", title: "Mila", person: "Mila", dueAt: date(2020, 3, 10))
        r.repeatYearly = true
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Sarajevo")!
        let next = r.nextDue(now: date(2026, 12, 4), calendar: cal)!
        XCTAssertEqual(cal.component(.year, from: next), 2027)
        XCTAssertEqual(cal.component(.month, from: next), 3)
    }

    func testOneOffRecordKeepsItsDate() {
        let r = FamilyRecord(kind: "car", title: "Registration", dueAt: date(2027, 5, 1))
        XCTAssertEqual(r.nextDue(now: date(2026, 12, 4)), date(2027, 5, 1))
    }
}
