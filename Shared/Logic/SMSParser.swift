import Foundation

struct ParsedSMS: Equatable {
    enum Kind { case expense, income }
    var kind: Kind
    var amountFening: Int
    var merchant: String?
}

/// Reads a bank or card SMS and pulls out the amount, whether money went out or came in, and the merchant.
/// Deliberately permissive: Bosnian banks word these messages differently, so it looks for an amount next to
/// KM/BAM, skips balance figures, and treats an unclear message as an expense (the entry can be edited).
enum SMSParser {
    private static let balanceWords = ["raspolo", "stanje", "saldo", "balance", "available", "limit", "ukupno dugovanje"]
    private static let incomeWords = ["priliv", "odobrenje", "odobren", "primili ste", "credited", "deposit", "isplata plate", "uplata plate"]
    private static let expenseWords = ["placanje", "kupovina", "pos ", "terecenje", "podizanje", "debit", "purchase", "payment", "transakcija", "isplata", "withdrawal"]
    private static let merchantMarkers = ["kod", "at", "opis", "trgovac", "merchant", "lokacija", "primalac", "location"]

    static func parse(_ text: String) -> ParsedSMS? {
        let lower = TextNormalizer.normalize(text)
        guard let amount = firstSpendAmount(in: text) else { return nil }

        let income = incomeWords.contains { lower.contains($0) }
        let expense = expenseWords.contains { lower.contains($0) }
        let kind: ParsedSMS.Kind = (income && !expense) ? .income : .expense
        return ParsedSMS(kind: kind, amountFening: amount, merchant: merchant(in: text))
    }

    // MARK: Amount

    private static let amountPattern = try! NSRegularExpression(
        pattern: #"(?:(KM|BAM)\s*[:\-]?\s*)?(\d{1,3}(?:[.,\s]\d{3})+(?:[.,]\d{1,2})?|\d+(?:[.,]\d{1,2})?)\s*(KM|BAM)?"#,
        options: [.caseInsensitive]
    )

    /// First amount that carries a KM/BAM marker and is not a balance figure.
    static func firstSpendAmount(in text: String) -> Int? {
        let ns = text as NSString
        for m in amountPattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let hasMarker = m.range(at: 1).location != NSNotFound || m.range(at: 3).location != NSNotFound
            guard hasMarker, m.range(at: 2).location != NSNotFound else { continue }

            let start = max(0, m.range.location - 28)
            let before = TextNormalizer.normalize(ns.substring(with: NSRange(location: start, length: m.range.location - start)))
            if balanceWords.contains(where: { before.contains($0) }) { continue }

            if let fening = parseAmount(ns.substring(with: m.range(at: 2))), fening > 0 { return fening }
        }
        return nil
    }

    /// "1.234,56" and "1,234.56" and "15,50" and "15.000" (thousands) all work.
    static func parseAmount(_ raw: String) -> Int? {
        var s = raw.replacingOccurrences(of: " ", with: "")
        let dot = s.lastIndex(of: "."), comma = s.lastIndex(of: ",")
        switch (dot, comma) {
        case let (d?, c?):
            let decimalIsComma = c > d
            s = s.replacingOccurrences(of: decimalIsComma ? "." : ",", with: "")
            if decimalIsComma { s = s.replacingOccurrences(of: ",", with: ".") }
        case let (d?, nil), let (nil, d?):
            let parts = s.split(separator: s[d], omittingEmptySubsequences: false)
            // A single separator followed by exactly three digits (and a short head) is a thousands mark.
            if parts.count >= 2, parts.last?.count == 3, (parts.first?.count ?? 0) <= 3, parts.count == 2 || parts.dropFirst().allSatisfy({ $0.count == 3 }) {
                s = s.replacingOccurrences(of: String(s[d]), with: "")
            } else {
                s = s.replacingOccurrences(of: ",", with: ".")
            }
        default:
            break
        }
        return Money.parseFening(s)
    }

    // MARK: Merchant

    static func merchant(in text: String) -> String? {
        for marker in merchantMarkers {
            let pattern = #"(?:^|[\s,;])"# + marker + #"\s*[:\-]?\s+([^,;\n\r]{2,60})"#
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let ns = text as NSString
            guard let m = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { continue }
            var name = ns.substring(with: m.range(at: 1))
            // Cut at a date, a time, an amount or a balance phrase that follows the name.
            if let cut = name.range(of: #"\s+(\d{1,2}[.:]\d{2}|\d{4}-|raspolo|stanje|iznos|datum|kartica)"#, options: [.regularExpression, .caseInsensitive]) {
                name = String(name[..<cut.lowerBound])
            }
            name = name.trimmingCharacters(in: CharacterSet(charactersIn: " .:-\t"))
            if name.count >= 2 { return String(name.prefix(40)) }
        }
        return nil
    }
}
