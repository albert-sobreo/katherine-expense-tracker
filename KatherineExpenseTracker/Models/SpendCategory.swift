import Foundation

/// What an expense was for: food, transport, bills and so on. A fixed list, so entry stays one tap
/// and Analytics can add things up across payees.
///
/// Stored as its raw value: `Entry.categoryRaw` on each expense, and `Account.defaultCategoryRaw` on a payee,
/// which remembers the last category used with it so the next expense to that payee fills it in.
/// An empty string means no category.
enum SpendCategory: String, CaseIterable, Identifiable, Codable {
    case food
    case groceries
    case transport
    case bills
    case shopping
    case health
    case home
    case family
    case fun
    case education
    case personal
    case other

    var id: String { rawValue }

    var name: String {
        switch self {
        case .food: "Food"
        case .groceries: "Groceries"
        case .transport: "Transport"
        case .bills: "Bills"
        case .shopping: "Shopping"
        case .health: "Health"
        case .home: "Household"
        case .family: "Family"
        case .fun: "Fun"
        case .education: "School"
        case .personal: "Personal"
        case .other: "Other"
        }
    }

    /// SF Symbol shown on the entry chip.
    var symbol: String {
        switch self {
        case .food: "fork.knife"
        case .groceries: "cart"
        case .transport: "car"
        case .bills: "bolt"
        case .shopping: "bag"
        case .health: "cross.case"
        case .home: "house"
        case .family: "heart"
        case .fun: "sparkles"
        case .education: "book"
        case .personal: "person"
        case .other: "ellipsis"
        }
    }

    /// Chip color in the Analytics tables. Muted so they sit well with the mauve theme.
    var hex: String {
        switch self {
        case .food: "#D97706"
        case .groceries: "#65A30D"
        case .transport: "#0284C7"
        case .bills: "#CA8A04"
        case .shopping: "#DB2777"
        case .health: "#DC2626"
        case .home: "#0F766E"
        case .family: "#E11D48"
        case .fun: "#7C3AED"
        case .education: "#2563EB"
        case .personal: "#C026D3"
        case .other: "#79697B"
        }
    }

    /// Shown for expenses with no category, in Analytics.
    static let noneName = "No category"
    static let noneHex = "#A89EA9"

    init?(raw: String) {
        guard !raw.isEmpty, let c = SpendCategory(rawValue: raw) else { return nil }
        self = c
    }

    /// Reads a category typed in a spreadsheet: "Food", "food", "Transportation", "Utilities".
    static func parse(_ text: String) -> SpendCategory? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !t.isEmpty else { return nil }
        if let c = allCases.first(where: { $0.rawValue == t || $0.name.lowercased() == t }) { return c }
        let aliases: [String: SpendCategory] = [
            "transportation": .transport, "commute": .transport, "fare": .transport, "gas": .transport,
            "utilities": .bills, "utility": .bills, "bill": .bills,
            "grocery": .groceries, "market": .groceries,
            "dining": .food, "meals": .food, "restaurant": .food, "eating out": .food,
            "medical": .health, "medicine": .health,
            "rent": .home, "household": .home,
            "entertainment": .fun, "leisure": .fun,
            "education": .education, "tuition": .education,
            "self care": .personal, "beauty": .personal, "misc": .other, "miscellaneous": .other,
        ]
        return aliases[t]
    }

    /// A starting guess for the built-in billers and stores (BankPreset.payees), before you've picked one yourself.
    static func guess(forPayee name: String) -> SpendCategory? {
        let n = name.lowercased()
        let table: [(String, SpendCategory)] = [
            ("meralco", .bills), ("maynilad", .bills), ("manila water", .bills), ("pldt", .bills),
            ("globe", .bills), ("smart", .bills), ("converge", .bills),
            ("grab", .transport), ("angkas", .transport), ("joyride", .transport),
            ("foodpanda", .food), ("jollibee", .food), ("mcdonald", .food), ("7-eleven", .food),
            ("shopee", .shopping), ("lazada", .shopping),
            ("mercury drug", .health), ("watsons", .health),
            ("puregold", .groceries), ("robinsons supermarket", .groceries),
        ]
        return table.first { n.hasPrefix($0.0) }?.1
    }
}

extension Entry {
    var category: SpendCategory? {
        get { SpendCategory(raw: categoryRaw) }
        set { categoryRaw = newValue?.rawValue ?? "" }
    }

    /// The category Analytics counts this expense under: its own, else its payee's usual one.
    var effectiveCategory: SpendCategory? {
        category ?? to?.usualCategory
    }
}

extension Account {
    /// The category used last with this payee, or a guess from its name for the built-in billers.
    var usualCategory: SpendCategory? {
        guard isPayee else { return nil }
        return SpendCategory(raw: defaultCategoryRaw) ?? SpendCategory.guess(forPayee: name)
    }
}
