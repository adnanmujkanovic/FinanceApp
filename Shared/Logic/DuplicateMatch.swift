import Foundation

/// Decides when two records are the same purchase, so a spend you typed, the bank's text about it, and the card receipt
/// email end up as one entry.
///
/// Labels carry the state (they sync, so both phones agree):
///   - a "bank side" label says the entry came from the bank: `sms` (bank text), `online` (card receipt),
///     `order` (payment-order notice), `bank` (statement);
///   - `sms` also means "a bank text has confirmed this entry";
///   - `hand` means "a person's entry is part of this one".
/// Two different purchases of the same amount (two coffees) stay separate because each text can confirm only one entry
/// and each typed entry can join only one bank-side entry.
enum DuplicateMatch {
    /// How far apart two records of the same amount can be and still count as one purchase.
    static let window: TimeInterval = 3 * 3600

    static let smsLabel = "sms"
    static let handLabel = "hand"
    static let bankLabels: Set<String> = ["sms", "online", "order", "bank"]
    private static let genericItems: Set<String> = ["card payment", "pos purchase"]

    static func hasBankSide(_ e: Expense) -> Bool { !bankLabels.isDisjoint(with: e.labels) }

    /// An item name that says nothing, so a typed name should replace it.
    static func isGeneric(item: String) -> Bool {
        let n = TextNormalizer.normalize(item)
        return n.isEmpty || genericItems.contains(n) || n.hasPrefix("payment order")
    }

    static func accountsCompatible(_ a: UUID?, _ b: UUID?) -> Bool { a == nil || b == nil || a == b }

    /// A bank text just arrived: the entry it confirms, if one is already there and no text has confirmed it yet.
    static func candidateForSMS(amount: Int, accountID: UUID?, at date: Date, in expenses: [Expense]) -> Expense? {
        nearest(amount, accountID, date, expenses) { !$0.labels.contains(smsLabel) }
    }

    /// A person just typed a spend: the bank-side entry it belongs to, if one is already there and nobody has joined it.
    static func candidateForManual(amount: Int, accountID: UUID?, at date: Date, in expenses: [Expense]) -> Expense? {
        nearest(amount, accountID, date, expenses) { hasBankSide($0) && !$0.labels.contains(handLabel) }
    }

    private static func nearest(_ amount: Int, _ accountID: UUID?, _ date: Date, _ expenses: [Expense],
                                where extra: (Expense) -> Bool) -> Expense? {
        expenses
            .filter {
                !$0.deleted && $0.amountFening == amount
                    && abs($0.occurredAt.timeIntervalSince(date)) <= window
                    && accountsCompatible($0.accountID, accountID) && extra($0)
            }
            .min { abs($0.occurredAt.timeIntervalSince(date)) < abs($1.occurredAt.timeIntervalSince(date)) }
    }
}
