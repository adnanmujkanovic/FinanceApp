import Foundation

/// All money is integer fening (1 KM = 100 fening).
enum Money {
    /// The BAM is fixed to the euro at 1.95583, so this conversion is exact (to the fening), not an estimate.
    static let bamPerEuro = 1.95583

    static func bamFening(euroCents: Int) -> Int { Int((Double(euroCents) * bamPerEuro).rounded()) }

    /// "€913.39", or "+€2.29" / "-€9.89" when `signed`.
    static func formatEuro(cents: Int, signed: Bool = false) -> String {
        let sign = cents < 0 ? "-" : (signed && cents > 0 ? "+" : "")
        let a = abs(cents)
        return "\(sign)€\(a / 100).\(String(format: "%02d", a % 100))"
    }

    /// "15 KM" for whole amounts, "15,50 KM" otherwise (Bosnian decimal comma), with a dot between thousands:
    /// "1.195.902,13 KM".
    static func format(fening: Int) -> String {
        let sign = fening < 0 ? "-" : ""
        let a = abs(fening)
        let whole = grouped(a / 100)
        let frac = a % 100
        if frac == 0 { return "\(sign)\(whole) KM" }
        return "\(sign)\(whole),\(String(format: "%02d", frac)) KM"
    }

    /// 1195902 -> "1.195.902".
    static func grouped(_ n: Int) -> String {
        let digits = Array(String(n))
        var out = ""
        for (i, c) in digits.enumerated() {
            if i > 0 && (digits.count - i) % 3 == 0 { out.append(".") }
            out.append(c)
        }
        return out
    }

    /// CSV form with a dot and two decimals: "15.00".
    static func csv(fening: Int) -> String {
        let sign = fening < 0 ? "-" : ""
        let a = abs(fening)
        return "\(sign)\(a / 100).\(String(format: "%02d", a % 100))"
    }

    /// Like parseFening but accepts a leading minus ("-520", "−12,5"), for balances that can be negative.
    static func parseSignedFening(_ text: String) -> Int? {
        var t = text.trimmingCharacters(in: .whitespaces)
        var negative = false
        if t.hasPrefix("-") || t.hasPrefix("\u{2212}") { negative = true; t.removeFirst() }
        guard !t.isEmpty, let v = parseFening(t) else { return nil }
        return negative ? -v : v
    }

    /// Parses "12", "12,5", "12.50", ",5" into fening. Returns nil for junk or >2 decimals.
    static func parseFening(_ text: String) -> Int? {
        let normalized = text
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ".", with: ",")
        guard !normalized.isEmpty else { return nil }
        let parts = normalized.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count <= 2 else { return nil }

        let wholeText = parts[0].isEmpty ? "0" : String(parts[0])
        guard wholeText.allSatisfy(\.isNumber), let whole = Int(wholeText) else { return nil }

        var frac = 0
        if parts.count == 2 {
            let fracText = String(parts[1])
            guard fracText.count <= 2, fracText.allSatisfy(\.isNumber) else { return nil }
            if !fracText.isEmpty {
                let padded = fracText.count == 1 ? fracText + "0" : fracText
                frac = Int(padded) ?? 0
            }
        }
        return whole * 100 + frac
    }
}

/// State of the quick-add keypad: digits and one decimal comma, max 2 decimals.
struct AmountEntry: Equatable {
    private(set) var text = ""

    static let maxWholeDigits = 7

    mutating func press(digit: Int) {
        guard (0...9).contains(digit) else { return }
        let d = Character(String(digit))
        if let comma = text.firstIndex(of: ",") {
            let decimals = text[text.index(after: comma)...].count
            guard decimals < 2 else { return }
            text.append(d)
        } else if text == "0" {
            text = String(d)
        } else {
            guard text.count < AmountEntry.maxWholeDigits else { return }
            text.append(d)
        }
    }

    mutating func pressComma() {
        guard !text.contains(",") else { return }
        if text.isEmpty { text = "0" }
        text.append(",")
    }

    mutating func backspace() {
        guard !text.isEmpty else { return }
        text.removeLast()
    }

    var fening: Int { Money.parseFening(text) ?? 0 }
    var isEmpty: Bool { fening == 0 }
    var display: String { text.isEmpty ? "0" : text }
}
