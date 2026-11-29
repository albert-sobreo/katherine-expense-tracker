import Foundation
import SwiftData

/// How often a recurring entry comes due.
enum RepeatFrequency: String, Codable, CaseIterable, Identifiable {
    case weekly
    case biweekly
    /// Two dates a month, 15 days apart, like a salary on the 15th and 30th.
    case twiceMonthly
    case monthly
    case yearly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .weekly: "Weekly"
        case .biweekly: "Every 2 weeks"
        case .twiceMonthly: "Twice a month"
        case .monthly: "Monthly"
        case .yearly: "Yearly"
        }
    }

    /// The date `count` steps after `start`. Counting from the start, not from the last date,
    /// keeps a rule set on the 31st on the last day of shorter months and back on the 31st after.
    func date(_ count: Int, after start: Date, calendar: Calendar = .current) -> Date {
        if self == .twiceMonthly { return Self.twiceMonthlyDate(count, after: start, calendar: calendar) }
        let value: (Calendar.Component, Int) = switch self {
        case .weekly: (.day, 7 * count)
        case .biweekly: (.day, 14 * count)
        case .twiceMonthly, .monthly: (.month, count)
        case .yearly: (.year, count)
        }
        return calendar.date(byAdding: value.0, value: value.1, to: start) ?? start
    }

    /// The two days of the month a twice-a-month rule falls on, earlier first: the start's day
    /// and the one 15 days from it, like 15 and 30, or 5 and 20.
    static func twiceMonthlyDays(_ start: Date, calendar: Calendar = .current) -> (Int, Int) {
        let day = calendar.component(.day, from: start)
        return day <= 15 ? (day, day + 15) : (day - 15, day)
    }

    /// Alternates between the two days, month after month. A day past the month's end
    /// (the 30th in February) falls on its last day.
    private static func twiceMonthlyDate(_ count: Int, after start: Date, calendar: Calendar) -> Date {
        let (early, late) = twiceMonthlyDays(start, calendar: calendar)
        let startsLate = calendar.component(.day, from: start) == late && early != late
        let k = count + (startsLate ? 1 : 0)
        let firstOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: start)) ?? start
        guard let month = calendar.date(byAdding: .month, value: k / 2, to: firstOfMonth) else { return start }
        let days = calendar.range(of: .day, in: .month, for: month)?.count ?? 28
        let day = min(k % 2 == 0 ? early : late, days)
        let time = calendar.dateComponents([.hour, .minute, .second], from: start)
        var parts = calendar.dateComponents([.year, .month], from: month)
        parts.day = day
        parts.hour = time.hour
        parts.minute = time.minute
        parts.second = time.second
        return calendar.date(from: parts) ?? start
    }

    /// Roughly how many times a month, to turn a rule into a monthly amount.
    var perMonth: Double {
        switch self {
        case .weekly: 52.0 / 12
        case .biweekly: 26.0 / 12
        case .twiceMonthly: 2
        case .monthly: 1
        case .yearly: 1.0 / 12
        }
    }

    /// The frequency as a row shows it, like "Monthly" or "Every 15th & 30th".
    func describe(start: Date, calendar: Calendar = .current) -> String {
        guard self == .twiceMonthly else { return label }
        let (a, b) = Self.twiceMonthlyDays(start, calendar: calendar)
        return "Every \(a.ordinal) & \(b.ordinal)"
    }
}

/// An entry that repeats: salary, rent, a subscription.
/// Ask first (the default) waits on Home under Coming up: you log it, as is or after changing the amount, or skip it.
/// Auto logs itself on the day (HomeView runs `logAutoDue` when the app opens or comes back).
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
    /// Auto: logs itself on the day. Off (Ask first): waits on Home under Coming up until you log it.
    var autoLog: Bool = false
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

    /// The entry for the next date, not yet inserted. Logged early, it's dated today.
    func makeEntry(now: Date = .now) -> Entry {
        let e = Entry(amountCentavos: amountCentavos, kind: kind, date: min(nextDue, now), from: from, to: to, note: note)
        e.isLoan = isLoan
        return e
    }

    /// The account the money leaves (or, for income, lands in), as Coming up shows it: "RCBC Card", "BDO •• 1234".
    var mainAccountName: String {
        guard let a = kind == .income ? to : from else { return "Deleted account" }
        return a.last4.isEmpty ? a.name : "\(a.name) •• \(a.last4)"
    }

    /// Next dates of this rule that fall from `start` up to `end`.
    func dates(from start: Date, to end: Date, calendar: Calendar = .current) -> [Date] {
        var out: [Date] = []
        var i = handledCount
        while out.count < 70 {
            let d = frequency.date(i, after: startDate, calendar: calendar)
            if d > end { break }
            if d >= start { out.append(d) }
            i += 1
        }
        return out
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

    /// Logs every Auto rule's dates up to today, then saves. Nothing happens for Ask first rules.
    /// A date that already has the same entry (logged on another device and synced) is just passed.
    @MainActor
    static func logAutoDue(in context: ModelContext, now: Date = .now) {
        let rules = (try? context.fetch(FetchDescriptor<Recurring>())) ?? []
        var changed = false
        for r in rules where r.autoLog {
            var guardCount = 0
            while r.isDue(now: now), guardCount < 60 {
                if !r.alreadyLogged(on: r.nextDue) { context.insert(r.makeEntry(now: now)) }
                r.advance()
                guardCount += 1
                changed = true
            }
        }
        if changed { try? context.save() }
    }

    /// An entry with this amount, type and accounts on that day exists already.
    private func alreadyLogged(on day: Date, calendar: Calendar = .current) -> Bool {
        let list = kind == .income ? (to?.incoming ?? []) : (from?.outgoing ?? [])
        return list.contains { e in
            e.amountCentavos == amountCentavos && e.kind == kind
                && e.from?.persistentModelID == from?.persistentModelID
                && e.to?.persistentModelID == to?.persistentModelID
                && calendar.isDate(e.date, inSameDayAs: day)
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

private extension Int {
    /// 1st, 2nd, 3rd, 15th, 30th.
    var ordinal: String {
        let tens = self % 100
        let suffix = (11...13).contains(tens) ? "th" : (self % 10 == 1 ? "st" : self % 10 == 2 ? "nd" : self % 10 == 3 ? "rd" : "th")
        return "\(self)\(suffix)"
    }
}
