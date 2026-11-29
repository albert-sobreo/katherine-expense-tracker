import SwiftUI
import SwiftData

/// Search every entry, across all months, by payee, account, note or amount, with filter chips
/// for type, dates and account. Opened from the magnifying glass on Home. Tap a result to edit it.
struct SearchView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Query(sort: \Entry.date, order: .reverse) private var entries: [Entry]
    @Query(sort: \Account.sortOrder) private var accounts: [Account]

    @State private var query = ""
    /// The search actually applied, 250 ms after typing stops.
    @State private var appliedQuery = ""
    @State private var kind: EntryKind?
    @State private var range: SearchRange = .allTime
    @State private var account: Account?
    @State private var editing: Entry?
    @State private var showCustomRange = false
    @State private var customFrom = Calendar.current.date(byAdding: .month, value: -1, to: .now) ?? .now
    @State private var customTo = Date.now
    @FocusState private var fieldFocused: Bool

    private var hasFilters: Bool { kind != nil || range != .allTime || account != nil }
    private var isActive: Bool { !appliedQuery.trimmingCharacters(in: .whitespaces).isEmpty || hasFilters }

    private var results: [Entry] {
        guard isActive else { return [] }
        let bounds = range.interval
        let accountID = account?.persistentModelID
        return entries.filter { e in
            if let kind, e.kind != kind { return false }
            if let bounds, !bounds.contains(e.date) || e.date == bounds.end { return false }
            if let accountID, e.from?.persistentModelID != accountID, e.to?.persistentModelID != accountID { return false }
            return SearchView.matches(e, query: appliedQuery)
        }
    }

    var body: some View {
        let p = Palette.of(scheme)
        let found = results
        VStack(spacing: 14) {
            searchBar(p)
            chips(p)
            if isActive {
                summary(found, p)
                if found.isEmpty { emptyState(p) } else { list(found, p) }
            } else {
                hint(p)
            }
        }
        .padding(.top, 12)
        .foregroundStyle(p.fg)
        .background(p.bg)
        .onAppear { fieldFocused = true }
        .sheet(isPresented: $showCustomRange) { customRangeSheet(p) }
        #if os(iOS)
        .sheet(item: $editing) { EntryView(editing: $0) }
        #else
        .sheet(item: $editing) { EntryView(editing: $0).frame(minWidth: 420, minHeight: 760) }
        #endif
    }

    // MARK: Search bar

    private func searchBar(_ p: Palette) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(p.muted)
                TextField("Payee, note, account, amount", text: $query)
                    .font(.outfit(16, .medium))
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($fieldFocused)
                if !query.isEmpty {
                    Button { query = ""; appliedQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(p.muted)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 46)
            .background(p.card, in: .rect(cornerRadius: 14))
            .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.05), radius: 1, y: 1)
            .task(id: query) {
                // Wait for a pause in typing before searching.
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                appliedQuery = query
            }

            Button("Cancel") { dismiss() }
                .buttonStyle(.plain)
                .font(.outfit(15, .medium))
                .frame(height: 44)
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 16)
    }

    // MARK: Chips

    private func chips(_ p: Palette) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                // Type
                Menu {
                    ForEach(EntryKind.allCases, id: \.self) { k in
                        Button(k.rawValue.capitalized) { kind = k }
                    }
                } label: {
                    chipLabel(kind.map { $0.rawValue.capitalized } ?? "Type", on: kind != nil, p, chevron: kind == nil)
                }
                .menuIndicator(.hidden)
                .buttonStyle(.plain)
                .overlay(alignment: .trailing) { if kind != nil { clearButton(p) { kind = nil } } }

                // Dates
                Menu {
                    ForEach(SearchRange.presets, id: \.self) { r in
                        Button(r.label) { range = r }
                    }
                    Button("Custom range…") { showCustomRange = true }
                } label: {
                    chipLabel(range.label, on: range != .allTime, p, chevron: true)
                }
                .menuIndicator(.hidden)
                .buttonStyle(.plain)

                // Account
                Menu {
                    Button("Any account") { account = nil }
                    accountSection("Accounts", accounts.filter { !$0.isPayee && !$0.isLoan })
                    accountSection("Payees", accounts.filter(\.isPayee))
                    accountSection("Loans", accounts.filter(\.isLoan))
                } label: {
                    chipLabel(account?.name ?? "Account", on: account != nil, p,
                              chevron: account == nil, color: account?.colorHex)
                }
                .menuIndicator(.hidden)
                .buttonStyle(.plain)
                .overlay(alignment: .trailing) { if account != nil { clearButton(p) { account = nil } } }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
        .animation(.easeOut(duration: 0.15), value: hasFilters)
    }

    @ViewBuilder
    private func accountSection(_ title: String, _ list: [Account]) -> some View {
        if !list.isEmpty {
            Section(title) {
                ForEach(list) { a in
                    Button(EntriesView.describe(a)) { account = a }
                }
            }
        }
    }

    /// A pill. Dark when on; a chip that can be cleared leaves room for its x on the right.
    private func chipLabel(_ title: String, on: Bool, _ p: Palette, chevron: Bool = true,
                           color: String? = nil) -> some View {
        let clearable = on && !chevron
        return HStack(spacing: 6) {
            if let color {
                RoundedRectangle(cornerRadius: 3).fill(Color(hex: color)).frame(width: 10, height: 10)
            }
            Text(title).font(.outfit(14, .medium)).lineLimit(1)
            if chevron && !clearable {
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, clearable ? 34 : 14)
        .frame(height: 36)
        .foregroundStyle(on ? p.bg : p.fg)
        .background(on ? p.fg : p.chip, in: .capsule)
        .contentShape(.capsule)
    }

    private func clearButton(_ p: Palette, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { action() }
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(p.bg)
                .frame(width: 32, height: 36)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Clear filter")
    }

    // MARK: Summary

    /// With a type picked, the plain sum of those rows. Otherwise income minus expenses (transfers left out).
    private func total(_ list: [Entry]) -> Int {
        if kind != nil { return list.reduce(0) { $0 + $1.amountCentavos } }
        return list.reduce(0) { sum, e in
            switch e.kind {
            case .income: sum + e.amountCentavos
            case .expense: sum - e.amountCentavos
            case .transfer: sum
            }
        }
    }

    private func totalText(_ list: [Entry]) -> String {
        Money.peso(total(list), signed: kind == nil)
    }

    private func summary(_ list: [Entry], _ p: Palette) -> some View {
        let dark = scheme == .dark
        let average = list.isEmpty ? 0 : list.reduce(0) { $0 + $1.amountCentavos } / list.count
        let bg = dark ? p.card : p.fg
        let fg = dark ? p.fg : p.bg
        let label = dark ? p.muted : Color(hex: "#BFB3C1")
        let divider = Color(hex: dark ? "#463947" : "#3A303B")
        return HStack(spacing: 0) {
            stat("Found", "\(list.count)", label: label)
            Rectangle().fill(divider).frame(width: 1, height: 30)
            stat("Total", totalText(list), label: label)
            Rectangle().fill(divider).frame(width: 1, height: 30)
            stat("Average", Money.peso(average), label: label)
        }
        .foregroundStyle(fg)
        .padding(.vertical, 14)
        .background(bg, in: .rect(cornerRadius: 18))
        .padding(.horizontal, 16)
    }

    private func stat(_ title: String, _ value: String, label: Color) -> some View {
        VStack(spacing: 2) {
            Text(title.uppercased()).font(.outfit(10, .semibold)).tracking(1.6).foregroundStyle(label)
            Text(value).font(.barlow(24)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: Results

    private func list(_ found: [Entry], _ p: Palette) -> some View {
        let cal = Calendar.current
        let groups = Dictionary(grouping: found) { cal.dateInterval(of: .month, for: $0.date)?.start ?? $0.date }
        let months = groups.keys.sorted(by: >)
        let thisYear = cal.component(.year, from: .now)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(months, id: \.self) { m in
                    let rows = groups[m] ?? []
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text((cal.component(.year, from: m) == thisYear
                                  ? m.formatted(.dateTime.month(.wide))
                                  : m.formatted(.dateTime.month(.wide).year())).uppercased())
                                .font(.outfit(11, .semibold)).tracking(1.6)
                            Spacer()
                            Text(totalText(rows)).font(.barlow(14)).monospacedDigit()
                        }
                        .foregroundStyle(p.muted)
                        .padding(.horizontal, 4)

                        VStack(spacing: 0) {
                            ForEach(Array(rows.enumerated()), id: \.element.persistentModelID) { i, e in
                                if i > 0 { Rectangle().fill(p.bg).frame(height: 1) }
                                Button { editing = e } label: { row(e, p) }
                                    .buttonStyle(.plain)
                                    .accessibilityHint("Edit")
                            }
                        }
                        .background(p.card, in: .rect(cornerRadius: 18))
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
    }

    private func row(_ e: Entry, _ p: Palette) -> some View {
        let text = EntriesView.text(for: e)
        // Same colors as the spreadsheet: the account paid from, the payer, or the destination.
        let colorAccount: Account? = switch e.kind {
        case .expense: e.from ?? e.to
        case .income: e.from ?? e.to
        case .transfer: e.to
        }
        let amount: String = switch e.kind {
        case .expense: "−" + Money.peso(e.amountCentavos)
        case .income: "+" + Money.peso(e.amountCentavos)
        case .transfer: Money.peso(e.amountCentavos)
        }
        let date = e.date.formatted(.dateTime.month(.abbreviated).day())
        return HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 11)
                .fill(Color(hex: colorAccount?.colorHex ?? "#3F3F46"))
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(highlight(text.item, p)).font(.outfit(15, .semibold)).lineLimit(1)
                Text(highlight("\(date) · \(text.sub)", p)).font(.outfit(12)).foregroundStyle(p.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(amount)
                .font(.barlow(20)).monospacedDigit().lineLimit(1)
                .foregroundStyle(e.kind == .transfer ? p.muted : p.fg)
        }
        .padding(.horizontal, 14)
        .frame(height: 58)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    /// Marks every place the search word appears.
    private func highlight(_ s: String, _ p: Palette) -> AttributedString {
        var out = AttributedString(s)
        let q = appliedQuery.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return out }
        let mark = Color(hex: scheme == .dark ? "#854D0E" : "#FDE68A")
        var searchStart = out.startIndex
        while searchStart < out.endIndex,
              let r = out[searchStart...].range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) {
            out[r].backgroundColor = mark
            out[r].foregroundColor = p.fg
            searchStart = r.upperBound
        }
        return out
    }

    // MARK: Empty states

    private func hint(_ p: Palette) -> some View {
        message(icon: "magnifyingglass", title: "Search all your entries",
                body: "Type a payee, note, account or amount, or pick a filter. Every month is searched.", p)
    }

    private func emptyState(_ p: Palette) -> some View {
        message(icon: "magnifyingglass", title: "No matching entries",
                body: "Try another word, or clear a filter.", p)
    }

    private func message(icon: String, title: String, body: String, _ p: Palette) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 22, weight: .medium)).foregroundStyle(p.muted)
            Text(title).font(.outfit(15, .semibold))
            Text(body).font(.outfit(13)).foregroundStyle(p.muted).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 32)
        .padding(.top, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: Custom range

    private func customRangeSheet(_ p: Palette) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Custom range").font(.outfit(20, .semibold))
            VStack(spacing: 0) {
                dateRow("From", $customFrom)
                Rectangle().fill(p.chip).frame(height: 1).padding(.leading, 16)
                dateRow("To", $customTo)
            }
            .background(p.card, in: .rect(cornerRadius: 16))
            PrimaryButton(title: "Apply") {
                let from = min(customFrom, customTo), to = max(customFrom, customTo)
                range = .custom(from: from, to: to)
                showCustomRange = false
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .padding(.top, 8)
        .foregroundStyle(p.fg)
        .background(p.bg)
        .presentationDetents([.height(320)])
    }

    private func dateRow(_ title: String, _ value: Binding<Date>) -> some View {
        HStack {
            Text(title).font(.outfit(15, .medium))
            Spacer()
            DatePicker(title, selection: value, displayedComponents: .date).labelsHidden()
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
    }

    // MARK: Matching

    /// True if the entry matches the search: payee or payer, account (including whose it is), note, or amount.
    /// Amounts match with or without commas and the currency sign, so "1250", "1,250" and "₱1,250" all find ₱1,250.
    static func matches(_ e: Entry, query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return true }
        let t = EntriesView.text(for: e)
        let names = [t.item, t.sub, e.note, Money.number(e.amountCentavos)]
        if names.contains(where: { $0.localizedCaseInsensitiveContains(q) }) { return true }

        let digits = q.replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "₱", with: "")
            .replacingOccurrences(of: Money.symbol, with: "")
            .trimmingCharacters(in: .whitespaces)
        guard !digits.isEmpty, digits.allSatisfy({ $0.isNumber || $0 == "." }) else { return false }
        let pesos = e.amountCentavos / 100, cents = e.amountCentavos % 100
        let withCents = String(format: "%d.%02d", pesos, cents)
        return (cents == 0 && "\(pesos)".hasPrefix(digits)) || withCents.hasPrefix(digits)
    }
}

/// The dates a search covers.
enum SearchRange: Hashable {
    case allTime
    case thisMonth
    case lastThreeMonths
    case thisYear
    /// Whole days, both ends included.
    case custom(from: Date, to: Date)

    static let presets: [SearchRange] = [.allTime, .thisMonth, .lastThreeMonths, .thisYear]

    var label: String {
        switch self {
        case .allTime: "All time"
        case .thisMonth: "This month"
        case .lastThreeMonths: "Last 3 months"
        case .thisYear: "This year"
        case let .custom(from, to):
            Calendar.current.isDate(from, inSameDayAs: to)
                ? from.formatted(.dateTime.month(.abbreviated).day())
                : "\(from.formatted(.dateTime.month(.abbreviated).day())) – \(to.formatted(.dateTime.month(.abbreviated).day()))"
        }
    }

    /// Start included, end excluded. Nil is all time.
    var interval: DateInterval? {
        let cal = Calendar.current
        let now = Date.now
        switch self {
        case .allTime:
            return nil
        case .thisMonth:
            return cal.dateInterval(of: .month, for: now)
        case .lastThreeMonths:
            // This month and the two before it.
            guard let month = cal.dateInterval(of: .month, for: now),
                  let start = cal.date(byAdding: .month, value: -2, to: month.start) else { return nil }
            return DateInterval(start: start, end: month.end)
        case .thisYear:
            return cal.dateInterval(of: .year, for: now)
        case let .custom(from, to):
            let start = cal.startOfDay(for: from)
            let end = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: to)) ?? to
            return DateInterval(start: start, end: max(start, end))
        }
    }
}

#Preview {
    SearchView()
        .modelContainer(for: [Person.self, Account.self, Entry.self, SpendCategory.self], inMemory: true)
}
