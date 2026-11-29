import Foundation
import SwiftData

/// What an expense was for: Food, Transport, Utilities and so on. Listed and edited in Settings > Categories.
///
/// Entries and payees point at a category by its `key`, not by a relationship, so the copies iCloud can
/// bring in from a second device (each device seeds the same starter list) merge by key with nothing to move.
/// Starter categories use a fixed key ("food"); ones you add get a random one.
@Model
final class SpendCategory {
    /// Stable id. Never changes, even when the category is renamed.
    var key: String = ""
    var name: String = ""
    /// SF Symbol shown on chips and in Home's rows.
    var symbol: String = "tag"
    /// Dot and chip color, e.g. "#F26522".
    var colorHex: String = "#79697B"
    var sortOrder: Int = 0
    var createdAt: Date = Date()

    init(key: String = UUID().uuidString, name: String, symbol: String, colorHex: String, sortOrder: Int) {
        self.key = key
        self.name = name
        self.symbol = symbol
        self.colorHex = colorHex
        self.sortOrder = sortOrder
    }
}

enum Categories {
    struct Starter {
        let key: String, name: String, symbol: String, hex: String
    }

    /// Added on first launch. Rename, recolor, reorder or delete them in Settings.
    static let starters: [Starter] = [
        .init(key: "utilities", name: "Utilities", symbol: "bolt", hex: "#F26522"),
        .init(key: "food", name: "Food", symbol: "fork.knife", hex: "#D97706"),
        .init(key: "transport", name: "Transport", symbol: "car", hex: "#00A859"),
        .init(key: "groceries", name: "Groceries", symbol: "cart", hex: "#0067B1"),
        .init(key: "shopping", name: "Shopping", symbol: "bag", hex: "#DB2777"),
        .init(key: "subscriptions", name: "Subscriptions", symbol: "play.rectangle", hex: "#7C3AED"),
        .init(key: "rent", name: "Rent", symbol: "house", hex: "#57534E"),
        .init(key: "health", name: "Health", symbol: "cross.case", hex: "#0891B2"),
        .init(key: "family", name: "Family", symbol: "heart", hex: "#E11D48"),
        .init(key: "fun", name: "Fun", symbol: "sparkles", hex: "#9333EA"),
        .init(key: "other", name: "Other", symbol: "ellipsis", hex: "#79697B"),
    ]

    /// Icons to pick from when adding or editing a category.
    static let symbols: [String] = [
        "bolt", "fork.knife", "cup.and.saucer", "car", "bus", "fuelpump", "cart", "bag",
        "play.rectangle", "house", "cross.case", "pills", "heart", "sparkles", "gamecontroller", "airplane",
        "book", "graduationcap", "tshirt", "scissors", "pawprint", "gift", "wifi", "phone",
        "drop", "wrench.and.screwdriver", "building.columns", "person", "figure.and.child.holdinghands", "dumbbell",
        "creditcard", "tag", "ellipsis",
    ]

    /// Colors to pick from.
    static let colors: [String] = [
        "#F26522", "#D97706", "#CA8A04", "#65A30D", "#00A859", "#0F766E", "#0891B2", "#0067B1",
        "#2563EB", "#7C3AED", "#9333EA", "#C026D3", "#DB2777", "#E11D48", "#57534E", "#79697B",
    ]

    static let noneName = "No category"
    static let noneHex = "#A89EA9"

    private static let seededKey = "seededCategories"

    /// Adds the starter list once per device, and merges copies with the same key that iCloud brought in
    /// from another device into the oldest one.
    static func setUp(in context: ModelContext) {
        let all = (try? context.fetch(FetchDescriptor<SpendCategory>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        if all.isEmpty {
            // Only once: after you delete every category on purpose, they don't come back.
            guard !UserDefaults.standard.bool(forKey: seededKey) else { return }
            for (i, s) in starters.enumerated() {
                context.insert(SpendCategory(key: s.key, name: s.name, symbol: s.symbol, colorHex: s.hex, sortOrder: i))
            }
            UserDefaults.standard.set(true, forKey: seededKey)
            try? context.save()
            return
        }
        UserDefaults.standard.set(true, forKey: seededKey)
        var seen = Set<String>()
        var changed = false
        for c in all {
            if seen.contains(c.key) {
                context.delete(c)
                changed = true
            } else {
                seen.insert(c.key)
            }
        }
        if changed { try? context.save() }
    }

    /// Deletes a category. Its entries and payees are left with none.
    static func delete(_ category: SpendCategory, in context: ModelContext) {
        let key = category.key
        let entries = (try? context.fetch(FetchDescriptor<Entry>(predicate: #Predicate { $0.categoryKey == key }))) ?? []
        for e in entries { e.categoryKey = "" }
        let payees = (try? context.fetch(FetchDescriptor<Account>(predicate: #Predicate { $0.defaultCategoryKey == key }))) ?? []
        for a in payees { a.defaultCategoryKey = "" }
        context.delete(category)
        try? context.save()
    }

    /// Finds a category typed in a spreadsheet: its name, or a common word for a starter ("Electricity", "Commute").
    static func match(_ text: String, in list: [SpendCategory]) -> SpendCategory? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !t.isEmpty else { return nil }
        if let c = list.first(where: { $0.name.lowercased() == t }) { return c }
        let aliases: [String: String] = [
            "utility": "utilities", "bills": "utilities", "bill": "utilities", "electricity": "utilities",
            "water": "utilities", "internet": "utilities", "load": "utilities",
            "transportation": "transport", "commute": "transport", "fare": "transport", "gas": "transport",
            "grocery": "groceries", "market": "groceries",
            "dining": "food", "meals": "food", "restaurant": "food", "eating out": "food",
            "subscription": "subscriptions", "streaming": "subscriptions",
            "medical": "health", "medicine": "health",
            "entertainment": "fun", "leisure": "fun",
            "misc": "other", "miscellaneous": "other",
        ]
        guard let key = aliases[t] else { return nil }
        return list.first { $0.key == key }
    }

    /// A starting guess for the built-in billers and stores, before you've picked a category for them yourself.
    static func guessKey(forPayee name: String) -> String? {
        let n = name.lowercased()
        let table: [(String, String)] = [
            ("meralco", "utilities"), ("maynilad", "utilities"), ("manila water", "utilities"),
            ("pldt", "utilities"), ("globe", "utilities"), ("smart", "utilities"), ("converge", "utilities"),
            ("grab", "transport"), ("angkas", "transport"), ("joyride", "transport"),
            ("foodpanda", "food"), ("jollibee", "food"), ("mcdonald", "food"), ("7-eleven", "food"),
            ("shopee", "shopping"), ("lazada", "shopping"),
            ("netflix", "subscriptions"), ("spotify", "subscriptions"), ("youtube", "subscriptions"),
            ("mercury drug", "health"), ("watsons", "health"),
            ("puregold", "groceries"), ("sm", "groceries"),
        ]
        return table.first { n == $0.0 || n.hasPrefix($0.0 + " ") || ($0.0.count > 3 && n.hasPrefix($0.0)) }?.1
    }
}

extension Entry {
    /// The category key Analytics and Home use: the entry's own, else its payee's usual one.
    var effectiveCategoryKey: String? {
        guard kind == .expense else { return nil }
        if !categoryKey.isEmpty { return categoryKey }
        return to?.usualCategoryKey
    }

    func category(in list: [SpendCategory]) -> SpendCategory? {
        guard let key = effectiveCategoryKey else { return nil }
        return list.first { $0.key == key }
    }
}

extension Account {
    /// The category last used with this payee, or a guess from its name for the built-in billers.
    var usualCategoryKey: String? {
        guard isPayee else { return nil }
        if !defaultCategoryKey.isEmpty { return defaultCategoryKey }
        return Categories.guessKey(forPayee: name)
    }
}
