import Foundation
import SwiftData

/// How often a recurring entry comes due.
enum RepeatFrequency: String, Codable, CaseIterable, Identifiable {
    case weekly
    case biweekly
    case monthly
    case yearly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .weekly: "Weekly"
        case .biweekly: "Every 2 weeks"
        case .monthly: "Monthly"
        case .yearly: "Yearly"
        }
    }

    /// The date `count` steps after `start`. Counting from the start, not from the last date,
    /// keeps a rule set on the 31st on the last day of shorter months and back on the 31st after.
    func date(_ count: Int, after start: Date, calendar: Calendar = .current) -> Date {
        let value: (Calendar.Component, Int) = switch self {
        case .weekly: (.day, 7 * count)
        case .biweekly: (.day, 14 * count)
        case .monthly: (.month, count)
        case .yearly: (.year, count)
        }
        return calendar.date(byAdding: value.0, value: value.1, to: start) ?? start
    }
}

/// An entry that repeats: salary, rent, a subscription. Nothing is saved on its own.
/// When a date comes, it shows on Home as due, and you log it (as is, or after changing the amount) or skip it.
///
/// Every property has a default and the relationships are optional, so it syncs through CloudKit.
@Model
final class Recurring {
    /// Always positive, in centavos, like Entry.
    var amountCentavos: Int = 0
    var kindRaw: String = EntryKind.expense.rawValue
    var note: String = ""
    /// Transfers only: each logged entry is a loan (see Entry.isLoan).
    var isLoan: Bool = false
    var frequencyRaw: String = RepeatFrequency.monthly.rawValue
    /// The first date. Later dates are counted from it.
    var startDate: Date = Date()
    /// How many dates from the start are done, logged or skipped. The next due date is the one after them.
    var handledCount: Int = 0
    /// Paused rules never come due.
    var isPaused: Bool = false
    var createdAt: Date = Date()

    var from: Account?
    var to: Account?

    var kind: EntryKind {
        get { EntryKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    var frequency: RepeatFrequency {
        get { RepeatFrequency(rawValue: frequencyRaw) ?? .monthly }
        set { frequencyRaw = newValue.rawValue }
    }

    init(amountCentavos: Int, kind: EntryKind, frequency: RepeatFrequency, startDate: Date,
         from: Account?, to: Account?, note: String = "") {
        self.amountCentavos = amountCentavos
        self.kindRaw = kind.rawValue
        self.frequencyRaw = frequency.rawValue
        self.startDate = startDate
        self.from = from
        self.to = to
        self.note = note
    }

    /// The next date that isn't logged or skipped yet.
    var nextDue: Date { frequency.date(handledCount, after: startDate) }

    /// The accounts an entry of this type needs are still there (an account may have been deleted since).
    var hasAccounts: Bool {
        switch kind {
        case .expense: from != nil
        case .income: to != nil
        case .transfer: from != nil && to != nil
        }
    }

    /// Due on or before today, not paused, and able to make an entry.
    func isDue(now: Date = .now, calendar: Calendar = .current) -> Bool {
        !isPaused && hasAccounts && calendar.startOfDay(for: nextDue) <= calendar.startOfDay(for: now)
    }

    /// How many dates are due so far (more than one when some were missed). At most 99.
    func dueCount(now: Date = .now, calendar: Calendar = .current) -> Int {
        guard isDue(now: now, calendar: calendar) else { return 0 }
        let today = calendar.startOfDay(for: now)
        var n = 0
        while n < 99, calendar.startOfDay(for: frequency.date(handledCount + n, after: startDate)) <= today { n += 1 }
        return n
    }

    /// Moves on to the next date, after logging or skipping this one.
    func advance() { handledCount += 1 }

    /// Starts counting again from a new next date.
    func restart(at date: Date) {
        startDate = date
        handledCount = 0
    }

    /// The entry for the next due date, not yet inserted.
    func makeEntry() -> Entry {
        let e = Entry(amountCentavos: amountCentavos, kind: kind, date: nextDue, from: from, to: to, note: note)
        e.isLoan = isLoan
        return e
    }

    /// The name to show: who's paid or who paid, else the note.
    var title: String {
        switch kind {
        case .expense: to?.name ?? (note.isEmpty ? "Expense" : note)
        case .income: from?.name ?? (note.isEmpty ? "Income" : note)
        case .transfer: note.isEmpty ? "Transfer" : note
        }
    }

    /// Where the money moves, like "From GCash •• 4821" or "BDO to Maya".
    var accountsLine: String {
        func name(_ a: Account?) -> String {
            guard let a else { return "Deleted account" }
            var s = a.name
            if let owner = a.owner, !owner.isMe { s = "\(owner.name)'s \(s)" }
            if !a.last4.isEmpty { s += " •• \(a.last4)" }
            return s
        }
        switch kind {
        case .expense: return "From \(name(from))"
        case .income: return "Into \(name(to))"
        case .transfer: return "\(name(from)) to \(name(to))"
        }
    }

    /// The account whose color the row shows, like Home's entry rows.
    var colorAccount: Account? {
        switch kind {
        case .expense: from ?? to
        case .income: from ?? to
        case .transfer: to
        }
    }
}
