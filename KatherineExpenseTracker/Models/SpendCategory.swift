import Foundation
import SwiftData

/// What an expense was for (Food, Transport, Load & data…) or where income came from (Salary, Remittance…).
/// Listed and edited in Settings > Categories.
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
    /// Income categories show on Income entries; the rest on Expense entries.
    var isIncome: Bool = false
    var createdAt: Date = Date()

    init(key: String = UUID().uuidString, name: String, symbol: String, colorHex: String, sortOrder: Int,
         isIncome: Bool = false) {
        self.key = key
        self.name = name
        self.symbol = symbol
        self.colorHex = colorHex
        self.sortOrder = sortOrder
        self.isIncome = isIncome
    }
}

enum Categories {
    struct Starter {
        let key: String, name: String, symbol: String, hex: String
        var income = false
    }

    /// Added on first launch: what most households in the Philippines spend on and earn from.
    /// Rename, recolor, reorder or delete them in Settings, and add your own.
    static let starters: [Starter] = [
        // Spending
        .init(key: "food", name: "Food", symbol: "fork.knife", hex: "#D97706"),
        .init(key: "transport", name: "Transport", symbol: "bus", hex: "#00A859"),
        .init(key: "groceries", name: "Groceries", symbol: "cart", hex: "#0067B1"),
        .init(key: "utilities", name: "Utilities", symbol: "bolt", hex: "#F26522"),
        .init(key: "load", name: "Load & data", symbol: "simcard", hex: "#0891B2"),
        .init(key: "rent", name: "Rent", symbol: "house", hex: "#57534E"),
        .init(key: "family", name: "Family support", symbol: "heart", hex: "#E11D48"),
        .init(key: "school", name: "School", symbol: "graduationcap", hex: "#2563EB"),
        .init(key: "health", name: "Health", symbol: "cross.case", hex: "#0F766E"),
        .init(key: "shopping", name: "Shopping", symbol: "bag", hex: "#DB2777"),
        .init(key: "household", name: "Household", symbol: "sofa", hex: "#CA8A04"),
        .init(key: "personal", name: "Personal care", symbol: "scissors", hex: "#C026D3"),
        .init(key: "subscriptions", name: "Subscriptions", symbol: "play.rectangle", hex: "#7C3AED"),
        .init(key: "contributions", name: "SSS & PhilHealth", symbol: "building.columns", hex: "#65A30D"),
        .init(key: "giving", name: "Gifts & giving", symbol: "gift", hex: "#9333EA"),
        .init(key: "fun", name: "Going out", symbol: "sparkles", hex: "#E11D48"),
        .init(key: "other", name: "Other", symbol: "ellipsis", hex: "#79697B"),
        // Income
        .init(key: "salary", name: "Salary", symbol: "briefcase", hex: "#0067B1", income: true),
        .init(key: "bonus", name: "13th month & bonus", symbol: "star", hex: "#CA8A04", income: true),
        .init(key: "remittance", name: "Remittance", symbol: "paperplane", hex: "#0891B2", income: true),
        .init(key: "sideline", name: "Sideline & freelance", symbol: "laptopcomputer", hex: "#7C3AED", income: true),
        .init(key: "business", name: "Business", symbol: "storefront", hex: "#00A859", income: true),
        .init(key: "allowance", name: "Allowance", symbol: "banknote", hex: "#D97706", income: true),
        .init(key: "gifts-received", name: "Gifts received", symbol: "gift", hex: "#DB2777", income: true),
        .init(key: "refund", name: "Refunds", symbol: "arrow.uturn.backward", hex: "#57534E", income: true),
        .init(key: "interest", name: "Interest", symbol: "percent", hex: "#65A30D", income: true),
        .init(key: "other-income", name: "Other income", symbol: "ellipsis", hex: "#79697B", income: true),
    ]

    /// Bump when starters are added, so devices that already seeded get the new ones (and only those).
    private static let startersVersion = 2
    private static let startersVersionKey = "categoryStartersVersion"

    /// Icons to pick from when adding or editing a category.
    static let symbols: [String] = [
        "bolt", "fork.knife", "cup.and.saucer", "car", "bus", "fuelpump", "cart", "bag",
        "play.rectangle", "house", "cross.case", "pills", "heart", "sparkles", "gamecontroller", "airplane",
        "book", "graduationcap", "tshirt", "scissors", "pawprint", "gift", "wifi", "phone",
        "drop", "wrench.and.screwdriver", "building.columns", "person", "figure.and.child.holdinghands", "dumbbell",
        "creditcard", "tag", "ellipsis", "simcard", "sofa", "briefcase", "star", "paperplane",
        "laptopcomputer", "storefront", "banknote", "arrow.uturn.backward", "percent", "hammer", "tram",
    ]

    /// Colors to pick from.
    static let colors: [String] = [
        "#F26522", "#D97706", "#CA8A04", "#65A30D", "#00A859", "#0F766E", "#0891B2", "#0067B1",
        "#2563EB", "#7C3AED", "#9333EA", "#C026D3", "#DB2777", "#E11D48", "#57534E", "#79697B",
    ]

    static let noneName = "No category"
    static let noneHex = "#A89EA9"

    private static let seededKey = "seededCategories"

    /// Adds the starter list once per device, adds starters that came with an update, and merges copies with
    /// the same key that iCloud brought in from another device into the oldest one.
    static func setUp(in context: ModelContext) {
        let defaults = UserDefaults.standard
        var all = (try? context.fetch(FetchDescriptor<SpendCategory>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        if all.isEmpty {
            // Only once: after you delete every category on purpose, they don't come back.
            guard !defaults.bool(forKey: seededKey) else { return }
            for (i, s) in starters.enumerated() {
                context.insert(SpendCategory(key: s.key, name: s.name, symbol: s.symbol, colorHex: s.hex,
                                             sortOrder: i, isIncome: s.income))
            }
            defaults.set(true, forKey: seededKey)
            defaults.set(startersVersion, forKey: startersVersionKey)
            try? context.save()
            return
        }
        defaults.set(true, forKey: seededKey)
        var changed = false
        if defaults.integer(forKey: startersVersionKey) < startersVersion {
            // Version 1 had a shorter spending list and no income categories: add what's missing,
            // after the ones you have. Version 1's "Family" becomes "Family support" unless you renamed it.
            let keys = Set(all.map(\.key))
            var order = (all.map(\.sortOrder).max() ?? 0) + 1
            for s in starters where !keys.contains(s.key) {
                let c = SpendCategory(key: s.key, name: s.name, symbol: s.symbol, colorHex: s.hex,
                                      sortOrder: order, isIncome: s.income)
                context.insert(c)
                all.append(c)
                order += 1
            }
            if let family = all.first(where: { $0.key == "family" && $0.name == "Family" }) { family.name = "Family support" }
            defaults.set(startersVersion, forKey: startersVersionKey)
            changed = true
        }
        var seen = Set<String>()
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

    /// Finds a category typed in a spreadsheet: its name, or a common word for a starter ("Electricity", "Padala").
    /// Looks only at income categories for income, and spending categories otherwise.
    static func match(_ text: String, income: Bool, in all: [SpendCategory]) -> SpendCategory? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !t.isEmpty else { return nil }
        let list = all.filter { $0.isIncome == income }
        if let c = list.first(where: { $0.name.lowercased() == t }) { return c }
        let spending: [String: String] = [
            "utility": "utilities", "bills": "utilities", "bill": "utilities", "electricity": "utilities",
            "water": "utilities", "internet": "utilities", "wifi": "utilities",
            "load": "load", "data": "load", "mobile": "load", "phone": "load",
            "transportation": "transport", "commute": "transport", "fare": "transport", "gas": "transport",
            "jeep": "transport", "tricycle": "transport", "grab": "transport",
            "grocery": "groceries", "market": "groceries", "palengke": "groceries",
            "dining": "food", "meals": "food", "restaurant": "food", "eating out": "food", "snacks": "food",
            "padala": "family", "family": "family", "allowance": "family",
            "tuition": "school", "education": "school", "baon": "school",
            "subscription": "subscriptions", "streaming": "subscriptions",
            "medical": "health", "medicine": "health",
            "sss": "contributions", "philhealth": "contributions", "pag-ibig": "contributions", "pagibig": "contributions",
            "gifts": "giving", "church": "giving", "donation": "giving",
            "entertainment": "fun", "leisure": "fun", "fun": "fun",
            "misc": "other", "miscellaneous": "other",
        ]
        let earning: [String: String] = [
            "pay": "salary", "payroll": "salary", "sweldo": "salary", "wage": "salary",
            "13th month": "bonus", "bonus": "bonus",
            "padala": "remittance", "ofw": "remittance",
            "sideline": "sideline", "freelance": "sideline", "raket": "sideline",
            "sales": "business", "gift": "gifts-received", "gifts": "gifts-received",
            "refund": "refund", "cashback": "refund", "interest": "interest",
            "other": "other-income", "misc": "other-income",
        ]
        guard let key = (income ? earning : spending)[t] else { return nil }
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
            ("salary", "salary"),
        ]
        return table.first { n == $0.0 || n.hasPrefix($0.0 + " ") || ($0.0.count > 3 && n.hasPrefix($0.0)) }?.1
    }
}

extension Entry {
    /// The payee on the other side: who it was paid to (expense) or who paid (income).
    var categoryPayee: Account? {
        switch kind {
        case .expense: to
        case .income: from
        case .transfer: nil
        }
    }

    /// The category key Analytics and Home use: the entry's own, else its payee's usual one.
    var effectiveCategoryKey: String? {
        guard kind != .transfer else { return nil }
        if !categoryKey.isEmpty { return categoryKey }
        return categoryPayee?.usualCategoryKey
    }

    /// The entry's category, when it has one of the right kind (spending for expenses, income for income).
    func category(in list: [SpendCategory]) -> SpendCategory? {
        guard let key = effectiveCategoryKey else { return nil }
        return list.first { $0.key == key && $0.isIncome == (kind == .income) }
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
