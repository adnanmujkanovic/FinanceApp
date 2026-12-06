import Foundation

enum TextNormalizer {
    /// Lowercase, strip diacritics, trim and collapse whitespace.
    /// "Konzum" and " konzum " match; "Đurđevak" becomes "durdevak".
    static func normalize(_ text: String) -> String {
        let folded = text
            .lowercased()
            .replacingOccurrences(of: "đ", with: "d")
            .folding(options: .diacriticInsensitive, locale: nil)
        return folded
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

struct CategorizationResult: Equatable {
    var categoryID: UUID?
    var source: CategorySource
    var confidence: Double?

    static let unresolved = CategorizationResult(categoryID: nil, source: .none, confidence: nil)
}

/// Tiers 1 and 2 of categorization, both on device. Tier 3 (Claude via Edge Function)
/// is only called for items this returns `.unresolved` for.
enum Categorizer {
    static func resolve(
        item: String,
        memory: [String: UUID],
        rules: [(keyword: String, categoryID: UUID)]
    ) -> CategorizationResult {
        let key = TextNormalizer.normalize(item)
        guard !key.isEmpty else { return .unresolved }

        if let id = memory[key] {
            return CategorizationResult(categoryID: id, source: .memory, confidence: 1)
        }

        // Longest keyword wins so "bh telecom" beats a hypothetical "bh".
        let hit = rules
            .filter { !$0.keyword.isEmpty && key.contains($0.keyword) }
            .max { $0.keyword.count < $1.keyword.count }
        if let hit {
            return CategorizationResult(categoryID: hit.categoryID, source: .rule, confidence: 1)
        }

        return .unresolved
    }
}

/// Starter keyword rules for Bosnia, keyed by category name (see Seeder).
enum StarterRules {
    static let byCategoryName: [String: [String]] = [
        "Groceries": ["konzum", "bingo", "robot", "mercator", "amko"],
        "Fuel and transport": ["hifa", "energopetrol", "holdina", "gazprom"],
        "Health": ["apoteka"],
        "Utilities": ["elektroprivreda", "vodovod", "toplane"],
        "Phone and internet": ["bh telecom", "m:tel", "mtel", "ht eronet"],
    ]
}
