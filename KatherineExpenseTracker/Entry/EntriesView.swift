import SwiftUI
import SwiftData

/// Spreadsheet view of a month's entries, like Kath's Excel sheet but phone-width:
/// Date | Item · Account | Amount, two lines per row, no sideways scrolling.
/// The header and the TOTAL row stay pinned while scrolling. Tap a row to edit it.
/// With `account`, it's that account's transactions (all months), signed from the account's side,
/// with a small Edit button for the account itself.
struct EntriesView: View {
    var month: Date? = nil
    var account: Account? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.inSplitDetail) private var inSplitDetail
    @Environment(\.modelContext) private var context
    @Environment(\.colorScheme) private var scheme
    @Query(sort: \Entry.date, order: .reverse) private var entries: [Entry]
    @Query(sort: \Account.sortOrder) private var allAccounts: [Account]

    @State private var filter: EntryKind?
    @State private var editing: Entry?
    @State private var showNew = false
    @State private var editingAccount: Account?
    @State private var query = ""
    /// The search actually applied, 300 ms after typing stops.
    @State private var appliedQuery = ""
    /// Month view only: show just one account's rows.
    @State private var accountFilter: Account?
    /// Dates shown. `.month` is the screen's month, except that a search looks across all months.
    @State private var range: EntryRange = .month
    @State private var showFilters = false
    /// Account view only: the month shown. Nil shows all time.
    @State private var pickedMonth: Date? = EntriesView.startOfMonth(.now)
    @State private var showMonthSheet = false
    /// The last deleted row, kept for a few seconds so it can be undone.
    @State private var undo: Deleted?

    private struct Deleted: Equatable {
        let id = UUID()
        let amount: Int, kind: EntryKind, date: Date, note: String, createdAt: Date
        let from: Account?, to: Account?
        static func == (a: Deleted, b: Deleted) -> Bool { a.id == b.id }
    }

    /// Dates of this account's entries, for the month picker.
    private var accountEntryDates: [Date] {
        guard let id = account?.persistentModelID else { return [] }
        return entries.filter { $0.from?.persistentModelID == id || $0.to?.persistentModelID == id }.map(\.date)
    }

    private static func startOfMonth(_ date: Date) -> Date {
        Calendar.current.dateInterval(of: .month, for: date)?.start ?? date
    }

    /// The month the screen is set to, if any.
    private var activeMonth: Date? { account != nil ? pickedMonth : month }

    private var searching: Bool { !appliedQuery.trimmingCharacters(in: .whitespaces).isEmpty }

    /// The dates the rows are limited to, end excluded. Nil is all time.
    private var bounds: DateInterval? {
        let cal = Calendar.current
        switch range {
        case let .custom(from, to):
            let start = cal.startOfDay(for: from)
            let end = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: to)) ?? to
            return DateInterval(start: start, end: max(start, end))
        case .allTime:
            return nil
        case .month:
            // A search looks across all months, so an old entry can be found from any month.
            if searching { return nil }
            return activeMonth.flatMap { cal.dateInterval(of: .month, for: $0) }
        }
    }

    /// True when the rows all fall in one month, so the date column shows weekdays instead of months.
    private var withinOneMonth: Bool {
        guard let b = bounds else { return false }
        return Calendar.current.isDate(b.start, equalTo: b.end.addingTimeInterval(-1), toGranularity: .month)
    }

    private var showsChips: Bool {
        range != .month || accountFilter != nil || (searching && activeMonth != nil)
    }

    /// Filters set from the filter sheet (the type switch and search are counted apart).
    private var activeFilterCount: Int {
        (range != .month ? 1 : 0) + (accountFilter != nil ? 1 : 0)
    }

    private let dateWidth: CGFloat = 64
    private let amountWidth: CGFloat = 96
    private let rowHeight: CGFloat = 54

    private var rows: [Entry] {
        let id = account?.persistentModelID
        let b = bounds
        return entries.filter { e in
            if let b, e.date < b.start || e.date >= b.end { return false }
            if let id, e.from?.persistentModelID != id, e.to?.persistentModelID != id { return false }
            if let f = accountFilter?.persistentModelID, e.from?.persistentModelID != f, e.to?.persistentModelID != f { return false }
            if filter != nil && e.kind != filter { return false }
            return EntriesView.matches(e, query: appliedQuery)
        }
    }

    /// Money into the account (account view, or the month view narrowed to one account),
    /// otherwise income counted the same way as Home's.
    private func isIn(_ e: Entry) -> Bool {
        if let a = account ?? accountFilter { return e.to?.persistentModelID == a.persistentModelID }
        return e.countsAsIncome
    }

    private func isOut(_ e: Entry) -> Bool {
        if let a = account ?? accountFilter { return e.from?.persistentModelID == a.persistentModelID }
        return e.countsAsExpense
    }

    private var moneyIn: Int { rows.filter(isIn).reduce(0) { $0 + $1.amountCentavos } }
    private var moneyOut: Int { rows.filter(isOut).reduce(0) { $0 + $1.amountCentavos } }

    private var total: (label: String, value: String) {
        if account != nil { return ("In minus out", Money.peso(moneyIn - moneyOut, signed: true)) }
        return switch filter {
        case nil: ("In minus out", Money.peso(moneyIn - moneyOut, signed: true))
        case .expense: ("Expense", Money.peso(-moneyOut))
        case .income: ("Income", Money.peso(moneyIn, signed: true))
        case .transfer: ("Moved", Money.peso(rows.reduce(0) { $0 + $1.amountCentavos }))
        }
    }

    var body: some View {
        let p = Palette.of(scheme)
        VStack(spacing: 14) {
            header(p)
            if account != nil { monthPicker(p) }
            filterSwitch(p)
            searchRow(p)
            if showsChips { filterChips(p) }
            summary(p)
            sheet(p)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .foregroundStyle(p.fg)
        .background(p.bg)
        .overlay(alignment: .bottom) { if undo != nil { undoToast(p) } }
        #if os(iOS)
        .sheet(item: $editingAccount) { AccountForm(editing: $0) }
        .sheet(isPresented: $showMonthSheet) {
            MonthPickerSheet(selection: $pickedMonth, entryDates: accountEntryDates, allowsAllTime: true)
        }
        .sheet(isPresented: $showFilters) { filterSheet }
        .onChange(of: editingAccount) { _, new in
            // Deleting the account from its edit form closes this screen too.
            if new == nil, let account, account.modelContext == nil || account.isDeleted { dismiss() }
        }
        .sheet(item: $editing) { EntryView(editing: $0) }
        .sheet(isPresented: $showNew) { EntryView(preselect: account) }
        #else
        .sheet(item: $editing) { EntryView(editing: $0).frame(minWidth: 420, minHeight: 760) }
        .sheet(isPresented: $showNew) { EntryView(preselect: account).frame(minWidth: 420, minHeight: 760) }
        .sheet(isPresented: $showFilters) { filterSheet.frame(minWidth: 420, minHeight: 640) }
        #endif
        // Picking a month from the account's month picker goes back to month view.
        .onChange(of: pickedMonth) { _, _ in if range != .month { range = .month } }
    }

    // MARK: Top

    private func header(_ p: Palette) -> some View {
        HStack {
            if inSplitDetail {
                Color.clear.frame(width: 36, height: 36)
            } else {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 36, height: 36)
                        .background(p.chip, in: .circle)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Close")
            }
            Spacer()
            if let account {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color(hex: account.colorHex))
                        .frame(width: 18, height: 18)
                    Text(EntriesView.describe(account)).font(.outfit(17, .bold)).lineLimit(1)
                }
                Spacer()
                Button { editingAccount = account } label: {
                    Text("Edit")
                        .font(.outfit(13, .semibold))
                        .padding(.horizontal, 12).frame(height: 30)
                        .background(p.chip, in: .capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit account")
            } else if let month {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(month.formatted(.dateTime.month(.wide))).font(.outfit(17, .bold))
                    Text(month.formatted(.dateTime.year())).font(.barlow(17, .medium)).foregroundStyle(p.muted)
                }
                Spacer()
            } else {
                Text("All entries").font(.outfit(17, .bold))
                Spacer()
            }
            Button { showNew = true } label: {
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(p.bg)
                    .frame(width: 36, height: 36)
                    .background(p.fg, in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("New entry")
        }
        .frame(height: 40)
    }

    /// ‹ November 2026 › — arrows step a month, tapping the name picks a month or All time.
    private func monthPicker(_ p: Palette) -> some View {
        let cal = Calendar.current
        let thisMonth = EntriesView.startOfMonth(.now)
        let current = pickedMonth ?? thisMonth
        let atLatest = pickedMonth.map { cal.isDate($0, equalTo: thisMonth, toGranularity: .month) } ?? true
        if case let .custom(from, to) = range {
            return AnyView(Button { showFilters = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "calendar").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.muted)
                    Text(EntriesView.rangeLabel(from: from, to: to)).font(.outfit(15, .semibold))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(p.muted)
                }
                .frame(maxWidth: .infinity).frame(height: 40)
                .background(p.card, in: .rect(cornerRadius: 14))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dates: \(EntriesView.rangeLabel(from: from, to: to))"))
        }
        if range == .allTime {
            return AnyView(Button { showMonthSheet = true } label: {
                HStack(spacing: 6) {
                    Text("All time").font(.outfit(15, .semibold))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(p.muted)
                }
                .frame(maxWidth: .infinity).frame(height: 40)
                .background(p.card, in: .rect(cornerRadius: 14))
                .contentShape(.rect)
            }
            .buttonStyle(.plain))
        }
        return AnyView(HStack {
            Button {
                pickedMonth = cal.date(byAdding: .month, value: -1, to: current)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Previous month")
            Spacer()
            Button { showMonthSheet = true } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let m = pickedMonth {
                        Text(m.formatted(.dateTime.month(.wide))).font(.outfit(15, .semibold))
                        Text(m.formatted(.dateTime.year())).font(.barlow(16, .medium)).foregroundStyle(p.muted)
                    } else {
                        Text("All time").font(.outfit(15, .semibold))
                    }
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(p.muted)
                }
                .foregroundStyle(p.fg)
                .contentShape(.rect)
            }
            .accessibilityLabel("Pick month")
            .buttonStyle(.plain)
            Spacer()
            Button {
                if let next = cal.date(byAdding: .month, value: 1, to: current) { pickedMonth = next }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(atLatest)
            .opacity(atLatest ? 0.3 : 1)
            .accessibilityLabel("Next month")
        }
        .frame(height: 40)
        .background(p.card, in: .rect(cornerRadius: 14)))
    }

    private func filterSwitch(_ p: Palette) -> some View {
        let options: [EntryKind?] = [nil, .expense, .income, .transfer]
        return HStack(spacing: 3) {
            ForEach(options, id: \.self) { option in
                let on = filter == option
                Button { withAnimation(.easeOut(duration: 0.15)) { filter = option } } label: {
                    Text(option.map { $0.rawValue.uppercased() } ?? "ALL")
                        .font(.outfit(12, .semibold)).tracking(1.4)
                        .foregroundStyle(on ? p.fg : p.muted)
                        .frame(maxWidth: .infinity).frame(height: 32)
                        .background(on ? p.card : .clear, in: .rect(cornerRadius: 11))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(p.chip, in: .rect(cornerRadius: 14))
    }

    /// Search by payee, account, note or amount (across all months), and a button for the filter sheet.
    private func searchRow(_ p: Palette) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(p.muted)
                TextField("Search", text: $query)
                    .font(.outfit(15))
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if !query.isEmpty {
                    Button { query = ""; appliedQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(p.muted)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(p.card, in: .rect(cornerRadius: 12))
            .task(id: query) {
                // Debounce: wait for a pause in typing before filtering.
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                appliedQuery = query
            }

            Button { showFilters = true } label: {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(activeFilterCount > 0 ? p.bg : p.fg)
                    .frame(width: 40, height: 40)
                    .background(activeFilterCount > 0 ? p.fg : p.card, in: .rect(cornerRadius: 12))
                    .overlay(alignment: .topTrailing) {
                        if activeFilterCount > 0 {
                            Text("\(activeFilterCount)")
                                .font(.barlow(12, .bold))
                                .foregroundStyle(p.fg)
                                .frame(width: 17, height: 17)
                                .background(p.card, in: .circle)
                                .overlay(Circle().strokeBorder(p.fg, lineWidth: 1.5))
                                .offset(x: 5, y: -5)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(activeFilterCount > 0 ? "Filters, \(activeFilterCount) on" : "Filters")
        }
    }

    private var filterSheet: some View {
        EntryFilterSheet(range: $range, account: $accountFilter,
                         month: activeMonth ?? (account != nil ? EntriesView.startOfMonth(.now) : nil),
                         showsAccounts: account == nil)
    }

    /// The filters in effect, each with an x to remove it. A search on the month shows that it covers all months.
    private func filterChips(_ p: Palette) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                switch range {
                case .month:
                    if searching && activeMonth != nil {
                        chip(icon: "calendar", text: "All months", p: p, onRemove: nil)
                    }
                case .allTime:
                    chip(icon: "calendar", text: "All time", p: p) { range = .month }
                case let .custom(from, to):
                    chip(icon: "calendar", text: EntriesView.rangeLabel(from: from, to: to), p: p) { range = .month }
                }
                if let a = accountFilter {
                    chip(color: a.colorHex, text: EntriesView.describe(a), p: p) { accountFilter = nil }
                }
            }
        }
        .scrollIndicators(.hidden)
        .frame(height: 30)
    }

    private func chip(icon: String? = nil, color: String? = nil, text: String, p: Palette,
                      onRemove: (() -> Void)?) -> some View {
        HStack(spacing: 6) {
            if let color {
                RoundedRectangle(cornerRadius: 3).fill(Color(hex: color)).frame(width: 10, height: 10)
            } else if let icon {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold)).foregroundStyle(p.muted)
            }
            Text(text).font(.outfit(12, .semibold)).lineLimit(1)
            if let onRemove {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { onRemove() }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(p.muted)
                        .frame(width: 18, height: 18)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(text)")
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, onRemove == nil ? 10 : 4)
        .frame(height: 28)
        .background(p.card, in: .capsule)
    }

    private func summary(_ p: Palette) -> some View {
        HStack(spacing: 0) {
            if let account, !account.isPayee {
                stat(account.kind == .credit ? "Owed" : "Balance",
                     Money.peso(account.kind == .credit ? -account.balanceCentavos : account.balanceCentavos), p)
            } else {
                stat("Rows", "\(rows.count)", p)
            }
            Rectangle().fill(p.line).frame(width: 1, height: 26)
            stat("In", Money.peso(moneyIn), p, color: Color(hex: scheme == .dark ? "#34D399" : "#10B981"))
            Rectangle().fill(p.line).frame(width: 1, height: 26)
            stat("Out", Money.peso(moneyOut), p, color: Color(hex: scheme == .dark ? "#FB7185" : "#F43F5E"))
        }
    }

    private func stat(_ label: String, _ value: String, _ p: Palette, color: Color? = nil) -> some View {
        VStack(spacing: 1) {
            Text(label.uppercased()).font(.outfit(10, .semibold)).tracking(1.6).foregroundStyle(p.muted)
            Text(value).font(.barlow(20)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(color ?? p.fg)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: Sheet

    private func sheet(_ p: Palette) -> some View {
        let dark = scheme == .dark
        let grid = p.chip
        let head = Color(hex: dark ? "#231B24" : "#FAF9FA")
        let stripe = Color(hex: dark ? "#211922" : "#FBFAFB")
        let list = rows
        let cal = Calendar.current
        // Band rows by day, and show the date only on a day's first row.
        var band = 0
        var bands: [Int] = []
        for (i, e) in list.enumerated() {
            if i > 0 && !cal.isDate(e.date, inSameDayAs: list[i - 1].date) { band = 1 - band }
            bands.append(band)
        }
        return ScrollView {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders, .sectionFooters]) {
                Section {
                    ForEach(Array(list.enumerated()), id: \.element.persistentModelID) { i, e in
                        let firstOfDay = i == 0 || !cal.isDate(e.date, inSameDayAs: list[i - 1].date)
                        let lastOfDay = i == list.count - 1 || !cal.isDate(e.date, inSameDayAs: list[i + 1].date)
                        SwipeToDelete(onDelete: { delete(e) }, onTap: { editing = e }) {
                            row(e, firstOfDay: firstOfDay, lastOfDay: lastOfDay,
                                bg: bands[i] == 1 ? stripe : p.card, grid: grid, p: p)
                            .accessibilityHint("Edit")
                            .contextMenu {
                                Button("Edit", systemImage: "pencil") { editing = e }
                                Button("Delete", systemImage: "trash", role: .destructive) { delete(e) }
                            }
                        }
                    }
                    if list.isEmpty { emptyHint(p) }
                    addRow(grid: grid, p: p)
                } header: {
                    HStack(spacing: 0) {
                        headCell("Date", .leading).frame(width: dateWidth)
                        Rectangle().fill(grid).frame(width: 1)
                        headCell("Item · Account", .leading)
                        Rectangle().fill(grid).frame(width: 1)
                        headCell("Amount", .trailing).frame(width: amountWidth)
                    }
                    .frame(height: 32)
                    .foregroundStyle(p.muted)
                    .background(head)
                    .overlay(alignment: .bottom) { Rectangle().fill(grid).frame(height: 1) }
                } footer: {
                    let t = total
                    HStack(spacing: 0) {
                        headCell("Total", .leading).frame(width: dateWidth)
                            .foregroundStyle(p.muted)
                        Rectangle().fill(grid).frame(width: 1)
                        Text(t.label).font(.outfit(12)).foregroundStyle(p.muted)
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Rectangle().fill(grid).frame(width: 1)
                        Text(t.value).font(.barlow(18, .bold)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.6)
                            .padding(.horizontal, 12)
                            .frame(width: amountWidth, alignment: .trailing)
                    }
                    .frame(height: 40)
                    .background(head)
                    .overlay(alignment: .top) { Rectangle().fill(grid).frame(height: 1) }
                }
            }
        }
        .scrollIndicators(.hidden)
        .background(p.card)
        .clipShape(.rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(grid, lineWidth: 1))
        .shadow(color: .black.opacity(dark ? 0 : 0.05), radius: 9, y: 6)
    }

    private func headCell(_ text: String, _ alignment: Alignment) -> some View {
        Text(text.uppercased())
            .font(.outfit(10, .semibold)).tracking(1.2)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
    }

    private func row(_ e: Entry, firstOfDay: Bool, lastOfDay: Bool, bg: Color, grid: Color, p: Palette) -> some View {
        let text = EntriesView.text(for: e)
        // Expenses take the color of the account paid from; income the payer's, transfers the destination's.
        let other: Account? = switch e.kind {
        case .expense: e.from ?? e.to
        case .income: e.from
        case .transfer: e.to
        }
        // In an account's view, the sign is from the account's side: money in +, money out −.
        let signed = account != nil
        let amount: String
        if signed {
            amount = (isIn(e) ? "+" : "−") + Money.number(e.amountCentavos)
        } else {
            switch e.kind {
            case .expense: amount = "−" + Money.number(e.amountCentavos)
            case .income: amount = "+" + Money.number(e.amountCentavos)
            case .transfer: amount = Money.number(e.amountCentavos)
            }
        }
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                if firstOfDay {
                    Text(e.date.formatted(.dateTime.day())).font(.barlow(18)).monospacedDigit()
                    Text((!withinOneMonth ? e.date.formatted(.dateTime.month(.abbreviated)) : e.date.formatted(.dateTime.weekday(.abbreviated))).uppercased())
                        .font(.outfit(10, .semibold)).tracking(0.8).foregroundStyle(p.muted)
                }
            }
            .padding(.leading, 10).padding(.top, 9)
            .frame(width: dateWidth, height: rowHeight, alignment: .topLeading)
            .overlay(alignment: .bottom) { if lastOfDay { Rectangle().fill(grid).frame(height: 1) } }

            Rectangle().fill(grid).frame(width: 1)

            VStack(alignment: .leading, spacing: 3) {
                Text(text.item).font(.outfit(14, .semibold)).lineLimit(1)
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color(hex: other?.colorHex ?? e.from?.colorHex ?? "#3F3F46"))
                        .frame(width: 8, height: 8)
                    Text(text.sub).font(.outfit(12)).foregroundStyle(p.muted).lineLimit(1)
                }
            }
            .padding(.horizontal, 12).padding(.top, 9)
            .frame(maxWidth: .infinity, maxHeight: rowHeight, alignment: .topLeading)
            .overlay(alignment: .bottom) { Rectangle().fill(grid).frame(height: 1) }

            Rectangle().fill(grid).frame(width: 1)

            VStack(alignment: .trailing, spacing: 3) {
                Text(amount)
                    .font(.barlow(18)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(e.kind == .transfer && !signed ? p.muted : p.fg)
                Text(e.kind.rawValue.uppercased())
                    .font(.outfit(10, .semibold)).tracking(1)
                    .foregroundStyle(p.muted)
            }
            .padding(.horizontal, 12).padding(.top, 9)
            .frame(width: amountWidth, height: rowHeight, alignment: .topTrailing)
            .overlay(alignment: .bottom) { Rectangle().fill(grid).frame(height: 1) }
        }
        .frame(height: rowHeight)
        .background(bg)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func delete(_ e: Entry) {
        let gone = Deleted(amount: e.amountCentavos, kind: e.kind, date: e.date, note: e.note,
                           createdAt: e.createdAt, from: e.from, to: e.to)
        withAnimation(.easeOut(duration: 0.2)) {
            context.delete(e)
            try? context.save()
            undo = gone
        }
        Task {
            try? await Task.sleep(for: .seconds(4))
            withAnimation(.easeOut) { if undo == gone { undo = nil } }
        }
    }

    /// Puts the last deleted row back.
    private func restore() {
        guard let d = undo else { return }
        let e = Entry(amountCentavos: d.amount, kind: d.kind, date: d.date,
                      from: d.from.flatMap { $0.isDeleted ? nil : $0 }, to: d.to.flatMap { $0.isDeleted ? nil : $0 },
                      note: d.note)
        e.createdAt = d.createdAt
        withAnimation(.easeOut(duration: 0.2)) {
            context.insert(e)
            try? context.save()
            undo = nil
        }
    }

    private func undoToast(_ p: Palette) -> some View {
        HStack(spacing: 14) {
            Text("Deleted \(Money.peso(undo?.amount ?? 0))").font(.outfit(14, .semibold))
            Button("Undo", action: restore)
                .buttonStyle(.plain)
                .font(.outfit(14, .bold))
                .underline()
        }
        .foregroundStyle(p.bg)
        .padding(.horizontal, 18).frame(height: 44)
        .background(p.fg, in: .capsule)
        .shadow(color: .black.opacity(0.25), radius: 12, y: 8)
        .padding(.bottom, 20)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    /// Shown in the sheet when there are no rows: why, and what to do.
    private func emptyHint(_ p: Palette) -> some View {
        let searching = self.searching || accountFilter != nil || filter != nil || range != .month
        return VStack(spacing: 6) {
            Image(systemName: searching ? "magnifyingglass" : "tablecells")
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(p.muted)
            Text(searching ? "No matching entries" : "Nothing logged here yet")
                .font(.outfit(15, .semibold))
            Text(searching
                 ? "Try another word, or clear the filters."
                 : "Every entry shows up as a row: date, item and account, amount. Tap + or Add a row to log one. Swipe a row left to delete it.")
                .font(.outfit(13))
                .foregroundStyle(p.muted)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 28)
        .frame(maxWidth: .infinity)
    }

    private func addRow(grid: Color, p: Palette) -> some View {
        Button { showNew = true } label: {
            HStack(spacing: 0) {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(p.muted)
                    .frame(width: 24, height: 24)
                    .background(p.chip, in: .rect(cornerRadius: 8))
                    .frame(width: dateWidth)
                Rectangle().fill(grid).frame(width: 1)
                Text("Add a row").font(.outfit(13)).foregroundStyle(p.muted)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    // MARK: Text

    /// Item on the first line, account (and note) on the second.
    static func text(for e: Entry) -> (item: String, sub: String) {
        var item: String
        var sub: String
        switch e.kind {
        case .expense:
            item = e.to?.name ?? (e.note.isEmpty ? "Expense" : e.note)
            sub = describe(e.from)
        case .income:
            item = e.from?.name ?? (e.note.isEmpty ? "Income" : e.note)
            sub = describe(e.to)
        case .transfer:
            item = "To \(describe(e.to))"
            sub = (e.loanPerson != nil ? "Loan · " : "") + "From \(describe(e.from))"
        }
        if !e.note.isEmpty && item != e.note { sub += " · \(e.note)" }
        return (item, sub)
    }

    /// "GCash •• 4821", or "Mama's GCash •• 2290" for someone else's account.
    static func describe(_ a: Account?) -> String {
        guard let a else { return "—" }
        var s = a.name
        if let owner = a.owner, !owner.isMe { s = "\(owner.name)'s \(s)" }
        if !a.last4.isEmpty { s += " •• \(a.last4)" }
        return s
    }
}

#Preview {
    EntriesView(month: .now)
        .modelContainer(for: [Person.self, Account.self, Entry.self], inMemory: true)
}
