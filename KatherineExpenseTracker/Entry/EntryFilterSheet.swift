import SwiftUI
import SwiftData

/// Which dates the entries sheet shows.
enum EntryRange: Equatable {
    /// The screen's own month (the picked month in an account's view).
    case month
    case allTime
    /// Whole days, both ends included.
    case custom(from: Date, to: Date)

    var isCustom: Bool { if case .custom = self { true } else { false } }
}

extension EntriesView {
    /// True if the entry matches the search: item (payee or payer), account, note, or amount.
    /// Amounts match with or without commas and the peso sign, so "1250", "1,250" and "₱1,250" all find ₱1,250.
    static func matches(_ e: Entry, query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return true }
        let t = text(for: e)
        let names = [t.item, t.sub, e.note, e.from?.name ?? "", e.to?.name ?? ""]
        if names.contains(where: { $0.localizedCaseInsensitiveContains(q) }) { return true }

        let digits = q.replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "₱", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard !digits.isEmpty, digits.allSatisfy({ $0.isNumber || $0 == "." }) else { return false }
        let pesos = e.amountCentavos / 100, cents = e.amountCentavos % 100
        let plain = cents == 0 ? "\(pesos)" : String(format: "%d.%02d", pesos, cents)
        return plain.hasPrefix(digits) || String(format: "%d.%02d", pesos, cents).hasPrefix(digits)
    }

    /// "Nov 3 – Nov 18", with years when the range isn't all in this year.
    static func rangeLabel(from: Date, to: Date) -> String {
        let cal = Calendar.current
        let thisYear = cal.isDate(from, equalTo: .now, toGranularity: .year)
            && cal.isDate(to, equalTo: .now, toGranularity: .year)
        let style: Date.FormatStyle = thisYear
            ? .dateTime.month(.abbreviated).day()
            : .dateTime.month(.abbreviated).day().year()
        if cal.isDate(from, inSameDayAs: to) { return from.formatted(style) }
        return "\(from.formatted(style)) – \(to.formatted(style))"
    }
}

/// Filters for the entries sheet: date range and account. The type switch stays on the screen itself.
struct EntryFilterSheet: View {
    @Binding var range: EntryRange
    @Binding var account: Account?
    /// The month "This month" stands for. Nil in an account's view set to all time.
    let month: Date?
    /// False in an account's view, where the account is fixed.
    let showsAccounts: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Query(sort: \Account.sortOrder) private var accounts: [Account]

    @State private var from = Date.now
    @State private var to = Date.now

    private var cal: Calendar { .current }

    var body: some View {
        let p = Palette.of(scheme)
        VStack(spacing: 0) {
            HStack {
                Text("Filters").font(.outfit(20, .semibold))
                Spacer()
                if range != .month || account != nil {
                    Button("Reset") {
                        withAnimation(.easeOut(duration: 0.15)) {
                            range = .month
                            if showsAccounts { account = nil }
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.outfit(14, .semibold))
                    .foregroundStyle(p.muted)
                    .padding(.trailing, 6)
                }
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .semibold))
                        .frame(width: 34, height: 34)
                        .background(p.chip, in: .circle)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Close")
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    dates(p)
                    if showsAccounts { accountList(p) }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)

            PrimaryButton(title: "Done") { dismiss() }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
        }
        .foregroundStyle(p.fg)
        .background(p.bg)
        .presentationDetents([.large])
        .onAppear {
            if case let .custom(f, t) = range {
                from = f; to = t
            } else {
                // Start a new range on the shown month, or the last 30 days.
                let start = month.flatMap { cal.dateInterval(of: .month, for: $0)?.start }
                from = start ?? cal.date(byAdding: .day, value: -29, to: .now) ?? .now
                let monthEnd = month.flatMap { cal.dateInterval(of: .month, for: $0) }
                    .flatMap { cal.date(byAdding: .day, value: -1, to: $0.end) }
                to = min(monthEnd ?? .now, max(from, .now))
            }
        }
        .onChange(of: from) { _, new in
            if to < new { to = new }
            if range.isCustom { range = .custom(from: from, to: to) }
        }
        .onChange(of: to) { _, new in
            if new < from { from = new }
            if range.isCustom { range = .custom(from: from, to: to) }
        }
    }

    // MARK: Dates

    private func dates(_ p: Palette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            label("Dates", p)
            HStack(spacing: 3) {
                chip(month.map { $0.formatted(.dateTime.month(.wide)) } ?? "This month",
                     on: range == .month, p) { range = .month }
                chip("All time", on: range == .allTime, p) { range = .allTime }
                chip("Custom", on: range.isCustom, p) { range = .custom(from: from, to: to) }
            }
            .padding(3)
            .background(p.chip, in: .rect(cornerRadius: 14))

            if range.isCustom {
                VStack(spacing: 0) {
                    dateRow("From", $from, p)
                    Rectangle().fill(p.chip).frame(height: 1).padding(.leading, 16)
                    dateRow("To", $to, p)
                }
                .background(p.card, in: .rect(cornerRadius: 16))
                .transition(.opacity)

                HStack(spacing: 6) {
                    preset("Last 7 days", days: 7, p)
                    preset("Last 30 days", days: 30, p)
                    preset("This year", days: nil, p)
                }
            }
            Text(range == .month
                 ? "Searching looks across all months."
                 : "Applies to the list, totals and search.")
                .font(.outfit(12))
                .foregroundStyle(p.muted)
        }
        .animation(.easeOut(duration: 0.15), value: range)
    }

    private func dateRow(_ title: String, _ value: Binding<Date>, _ p: Palette) -> some View {
        HStack {
            Text(title).font(.outfit(15, .medium))
            Spacer()
            DatePicker(title, selection: value, displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.compact)
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
    }

    private func preset(_ title: String, days: Int?, _ p: Palette) -> some View {
        Button {
            let end = Date.now
            let start = days.flatMap { cal.date(byAdding: .day, value: -($0 - 1), to: end) }
                ?? cal.dateInterval(of: .year, for: end)?.start ?? end
            from = start; to = end
            range = .custom(from: start, to: end)
        } label: {
            Text(title)
                .font(.outfit(12, .semibold))
                .padding(.horizontal, 10).frame(height: 30)
                .background(p.card, in: .capsule)
        }
        .buttonStyle(.plain)
    }

    // MARK: Accounts

    private func accountList(_ p: Palette) -> some View {
        let banks = accounts.filter { !$0.isPayee && !$0.isLoan }
        let payees = accounts.filter(\.isPayee)
        let loans = accounts.filter(\.isLoan)
        return VStack(alignment: .leading, spacing: 10) {
            label("Account", p)
            VStack(spacing: 0) {
                accountRow(nil, p)
                ForEach(banks) { a in
                    Rectangle().fill(p.chip).frame(height: 1).padding(.leading, 44)
                    accountRow(a, p)
                }
            }
            .background(p.card, in: .rect(cornerRadius: 16))

            if !payees.isEmpty { group("Payees", payees, p) }
            if !loans.isEmpty { group("Loans", loans, p) }
        }
    }

    private func group(_ title: String, _ list: [Account], _ p: Palette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            label(title, p).padding(.top, 8)
            VStack(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.persistentModelID) { i, a in
                    if i > 0 { Rectangle().fill(p.chip).frame(height: 1).padding(.leading, 44) }
                    accountRow(a, p)
                }
            }
            .background(p.card, in: .rect(cornerRadius: 16))
        }
    }

    private func accountRow(_ a: Account?, _ p: Palette) -> some View {
        let on = account?.persistentModelID == a?.persistentModelID
        return Button {
            withAnimation(.easeOut(duration: 0.15)) { account = a }
        } label: {
            HStack(spacing: 12) {
                if let a {
                    RoundedRectangle(cornerRadius: 4).fill(Color(hex: a.colorHex)).frame(width: 16, height: 16)
                } else {
                    Image(systemName: "square.stack")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(p.muted)
                        .frame(width: 16, height: 16)
                }
                Text(a.map { EntriesView.describe($0) } ?? "Any account")
                    .font(.outfit(15, on ? .semibold : .regular))
                    .lineLimit(1)
                Spacer()
                if on {
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Bits

    private func label(_ text: String, _ p: Palette) -> some View {
        Text(text.uppercased())
            .font(.outfit(11, .semibold)).tracking(1.6)
            .foregroundStyle(p.muted)
    }

    private func chip(_ title: String, on: Bool, _ p: Palette, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title.uppercased())
                .font(.outfit(12, .semibold)).tracking(1.2)
                .lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(on ? p.fg : p.muted)
                .frame(maxWidth: .infinity).frame(height: 32)
                .background(on ? p.card : .clear, in: .rect(cornerRadius: 11))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
