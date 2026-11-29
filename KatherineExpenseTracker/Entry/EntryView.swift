import SwiftUI
import SwiftData

/// The one-screen entry: amount hero, Expense / Income / Transfer, two account rails, date wheel, Save & new.
/// Built to be as fast as typing a spreadsheet row: after saving, the amount clears and the selections stay.
struct EntryView: View {
    /// The entry to edit. Nil logs new ones with Save & new.
    var editing: Entry? = nil
    /// An earlier entry to repeat: same type, amount, accounts and note, dated today, saved as a new entry.
    var template: Entry? = nil
    /// Opened from an account's transactions: start with that account picked.
    var preselect: Account? = nil
    /// Opened from another app's link (DueDay after a bill is paid): an expense filled in, ready to save.
    var request: LogRequest? = nil
    /// A recurring entry that's due: filled in with its next date. Saving logs it and moves the rule on.
    var recurring: Recurring? = nil
    /// Opened from Add recurring: starts with Repeat set to this.
    var startRepeating: RepeatFrequency? = nil

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Query(sort: \Person.sortOrder) private var people: [Person]
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query(sort: \Entry.date, order: .reverse) private var pastEntries: [Entry]

    @State private var kind: EntryKind = .expense
    @State private var amountText = ""
    @State private var note = ""
    @State private var showNote = false
    @State private var fromID: PersistentIdentifier?
    @State private var toID: PersistentIdentifier?
    @State private var date = Date.now
    @State private var toast: String?
    @State private var formChoice: AccountSetupPage.OwnerChoice?
    @FocusState private var amountFocused: Bool
    @FocusState private var noteFocused: Bool
    @State private var skipDefaults = false
    @State private var savedCount = 0
    /// Last accounts used per entry type, so the next entry starts where the last one left off.
    @AppStorage("lastAccounts") private var lastAccountsJSON = ""
    @State private var confirmDelete = false
    @State private var askDiscard = false
    /// An edited or repeated entry as it opened, to tell whether anything changed.
    @State private var baseline: String?
    @State private var showWheel = false
    /// Transfer between Kath and someone else's account: lent or borrowed, shown on the Loans screen.
    @State private var isLoan = false
    /// From a link whose payee isn't in your list yet: added as a payee when you save.
    @State private var newPayeeName: String?
    @AppStorage(LinkedMethods.storageKey) private var linkedMethodsJSON = ""
    /// Width of the typed amount at full size, and the width the field has. Used to shrink the amount to fit.
    @State private var amountNaturalWidth: CGFloat = 0
    @State private var amountFieldWidth: CGFloat = 0
    /// New entries only: also set this up to come due again. Nil logs it once.
    @State private var repeatFrequency: RepeatFrequency?
    /// With Repeat on: log it by itself on each date (Auto) instead of waiting on Home (Ask first).
    @State private var repeatAuto = false

    /// Repeat shows for a brand-new entry, not when editing, logging a due one, or filling from a link.
    private var canRepeat: Bool { editing == nil && request == nil && recurring == nil }

    private static let amountMaxSize: CGFloat = 100
    private static let amountMinSize: CGFloat = 40

    /// Like the Phone app: full size while it fits, then shrinks smoothly with the width, never below the minimum.
    private var amountSize: CGFloat {
        guard amountNaturalWidth > 0, amountFieldWidth > 0 else { return Self.amountMaxSize }
        let fit = Self.amountMaxSize * (amountFieldWidth - 8) / amountNaturalWidth
        return min(Self.amountMaxSize, max(Self.amountMinSize, fit))
    }

    private var groups: [RailGroup] { RailGroup.build(people: people, accounts: accounts) }
    /// Payees, then loans, then accounts. Picking a loan here turns the entry into a Transfer.
    private var groupsWithPayees: [RailGroup] {
        RailGroup.build(people: people, accounts: accounts, withPayees: true, withLoans: true)
    }

    /// Payees show only where money leaves to them (Paid to) or comes from them (Received from).
    /// Loans show only on Transfer: lending, borrowing and paybacks are transfers to or from a loan tile.
    private var groupsWithLoans: [RailGroup] { RailGroup.build(people: people, accounts: accounts, withLoans: true) }

    private var fromGroups: [RailGroup] {
        switch kind {
        case .income: groupsWithPayees.filter { $0.label != "Mine" }
        case .transfer: groupsWithLoans
        case .expense: groups
        }
    }
    /// Paid to never lists Kath's own accounts: paying yourself is a transfer, not an expense.
    private var toGroups: [RailGroup] {
        switch kind {
        case .expense: groupsWithPayees.filter { $0.label != "Mine" }
        case .transfer: groupsWithLoans
        case .income: groups
        }
    }

    /// Kath's own accounts, most-used first.
    private var mine: [Account] { groups.first { $0.label == "Mine" }?.accounts ?? [] }

    private var centavos: Int {
        guard let d = Double(amountText.replacingOccurrences(of: ",", with: "")) else { return 0 }
        return Int((d * 100).rounded())
    }

    private var canSave: Bool {
        // Zero is allowed (a bill that came out free); an empty amount isn't.
        guard !amountText.isEmpty, centavos >= 0 else { return false }
        switch kind {
        case .expense: return fromID != nil
        case .income: return toID != nil
        case .transfer: return fromID != nil && toID != nil && fromID != toID
        }
    }

    private var labels: (from: String, to: String) {
        switch kind {
        case .expense: ("Pay from", "Paid to")
        case .income: ("Received from", "Into")
        case .transfer: ("From", "To")
        }
    }

    var body: some View {
        let p = Palette.of(scheme)
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header(p)
                    hero
                    dateCard(p)
                    kindSwitch(p)
                    AccountRail(label: labels.from, groups: fromGroups, selection: $fromID, optional: kind == .income) {
                        formChoice = .init(person: nil, payee: kind == .income)
                    }
                    AccountRail(label: labels.to, groups: toGroups, selection: $toID, optional: kind == .expense) {
                        formChoice = .init(person: nil, payee: kind == .expense)
                    }
                    if let name = newPayeeName, kind == .expense, toID == nil { newPayeeHint(name, p) }
                    if let person = loanOther?.owner { loanToggle(person, p).id("loanToggle") }
                    if canRepeat {
                        HStack(spacing: 8) { repeatTile(p) }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: loanOther?.persistentModelID) { old, new in
                // The loan switch appears under the rails, often below the fold: bring it into view.
                // Not when an existing loan opens with the switch already on.
                guard new != nil, old == nil, !isLoan else { return }
                Task {
                    try? await Task.sleep(for: .milliseconds(180))
                    withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo("loanToggle", anchor: .bottom) }
                }
            }
            }

            HStack(spacing: 10) {
                Button { if dirty { askDiscard = true } else { dismiss() } } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 56, height: 56)
                        .background(p.chip, in: .rect(cornerRadius: 18))
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Close")
                PrimaryButton(title: recurring != nil ? "Log" : (editing == nil && request == nil ? "Save & new" : "Save"),
                              enabled: canSave, action: save)
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 12)
        }
        .foregroundStyle(p.fg)
        .background(p.bg)
        .overlay(alignment: .top) {
            if let toast {
                Text(toast)
                    .font(.outfit(13, .semibold))
                    .foregroundStyle(p.bg)
                    .padding(.horizontal, 16).frame(height: 40)
                    .background(p.fg, in: .capsule)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .sheet(item: $formChoice) { choice in AccountForm(owner: choice.person, payee: choice.payee) }
        .onAppear {
            if let editing {
                load(editing)
            } else if let template {
                load(template)
                date = .now
                amountFocused = true
            } else if let request {
                fill(from: request)
            } else if let recurring {
                load(recurring)
                amountFocused = true
            } else {
                applyDefaults()
                if let preselect { pick(preselect) }
                repeatFrequency = startRepeating
                amountFocused = true
            }
            baseline = fingerprint
        }
        .sensoryFeedback(.success, trigger: savedCount)
        // A swipe down closes the sheet, but not while there are unsaved changes.
        .discardGuard(dirty: dirty, asking: $askDiscard) { dismiss() }
        .onChange(of: toID) { _, id in
            // Lending to someone from Expense: loans move money, they aren't spending.
            if kind == .expense, account(id)?.isLoan == true { switchToTransfer() }
        }
        .onChange(of: fromID) { _, id in
            // Borrowing or a payback from Income: same, it's a Transfer.
            if kind == .income, account(id)?.isLoan == true { switchToTransfer() }
        }
        .onChange(of: kind) {
            if skipDefaults {
                skipDefaults = false
                return
            }
            applyDefaults()
        }
        .confirmationDialog("Delete this entry?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let editing { context.delete(editing) }
                try? context.save()
                dismiss()
            }
        } message: {
            Text("Balances update right away.")
        }
    }

    // MARK: Pieces

    private func header(_ p: Palette) -> some View {
        HStack {
            Text(editing != nil ? "Edit entry" : (recurring != nil ? "Log recurring" : "New entry")).font(.outfit(17, .bold))
            Spacer()
            if editing != nil {
                Button { confirmDelete = true } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color(hex: "#DC2626"))
                        .frame(width: 36, height: 36)
                        .background(p.chip, in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete entry")
                .padding(.trailing, 6)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(date.formatted(.dateTime.month(.abbreviated)).uppercased())
                    .font(.outfit(13, .semibold))
                    .tracking(1)
                Text(date.formatted(.dateTime.day()))
                    .font(.barlow(17, .medium))
            }
            .foregroundStyle(p.muted)
        }
        .padding(.horizontal, 4)
        .frame(height: 40)
    }

    private var hero: some View {
        let dark = scheme == .dark
        let size = amountSize
        return VStack(spacing: 6) {
            Text(kind.rawValue.uppercased())
                .font(.outfit(11, .semibold))
                .tracking(1.8)
                .foregroundStyle(.white.opacity(0.6))
                .frame(maxWidth: .infinity, alignment: .leading)

            ZStack {
                Text("₱")
                    .font(.barlow(34, .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity, alignment: .leading)
                TextField("", text: $amountText, prompt: Text("0").foregroundStyle(.white.opacity(0.28)))
                    .textFieldStyle(.plain)
                    .font(.barlow(size, .semibold))
                    .monospacedDigit()
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                    .tint(.white)
                    .lineLimit(1)
                    .decimalPad()
                    .focused($amountFocused)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { amountFieldWidth = $0 }
                    .background {
                        // Same text at full size, unconstrained, only to measure how wide it wants to be.
                        Text(amountText.isEmpty ? "0" : amountText)
                            .font(.barlow(Self.amountMaxSize, .semibold))
                            .monospacedDigit()
                            .fixedSize()
                            .hidden()
                            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { amountNaturalWidth = $0 }
                    }
                    .padding(.horizontal, 30)
                    .onChange(of: amountText) { _, new in
                        let clean = Self.sanitize(new)
                        if clean != new { amountText = clean }
                    }
                    .accessibilityLabel("Amount in pesos")
            }
            .frame(height: 110)
            .animation(.easeOut(duration: 0.1), value: size)

            if showNote {
                TextField("", text: $note, prompt: Text("Note").foregroundStyle(.white.opacity(0.4)))
                    .focused($noteFocused)
                    .font(.outfit(14))
                    .foregroundStyle(.white)
                    .tint(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14).frame(height: 34)
                    .background(.white.opacity(0.1), in: .capsule)
                noteChips
            } else {
                // Add note, with past notes right beside it so one tap sets a note.
                HStack(spacing: 6) {
                Button {
                    withAnimation { showNote = true }
                    // Focus once the field exists, so she can type right away.
                    Task {
                        try? await Task.sleep(for: .milliseconds(60))
                        noteFocused = true
                    }
                } label: {
                    Label("Add note", systemImage: "text.bubble")
                        .font(.outfit(12, .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.horizontal, 14).frame(height: 30)
                        .background(.white.opacity(0.1), in: .capsule)
                }
                .buttonStyle(.plain)
                .fixedSize()
                noteChips
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(minHeight: 196)
        .background {
            ZStack {
                Color(hex: "#1D161E")
                RadialGradient(colors: [Color(hex: dark ? "#594C5B" : "#79697B").opacity(0.55), .clear],
                               center: .topTrailing, startRadius: 0, endRadius: 260)
                RadialGradient(colors: [Color(hex: "#463947").opacity(0.6), .clear],
                               center: .bottomLeading, startRadius: 0, endRadius: 220)
            }
            .clipShape(.rect(cornerRadius: 28))
        }
        .contentShape(.rect)
        .onTapGesture { amountFocused = true }
    }

    private func kindSwitch(_ p: Palette) -> some View {
        HStack(spacing: 4) {
            ForEach(EntryKind.allCases, id: \.self) { k in
                let on = k == kind
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { kind = k }
                } label: {
                    Text(k.rawValue.capitalized)
                        .font(.outfit(14, on ? .semibold : .medium))
                        .foregroundStyle(on ? p.fg : p.muted)
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 13)
                                    .fill(p.card)
                                    .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
                            }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(p.chip, in: .rect(cornerRadius: 16))
    }

    /// Today / Yesterday / a picked date as chips. The wheel opens only for other days.
    /// On a Transfer between one of Kath's accounts and someone else's, that other account.
    private var loanOther: Account? {
        guard kind == .transfer, let f = account(fromID), let t = account(toID) else { return nil }
        func someoneElses(_ a: Account) -> Bool { !a.isPayee && !a.isLoan && a.owner != nil && a.owner?.isMe == false }
        if f.isMine && someoneElses(t) { return t }
        if t.isMine && someoneElses(f) { return f }
        return nil
    }

    private func loanToggle(_ person: Person, _ p: Palette) -> some View {
        let lending = account(toID)?.persistentModelID == loanOther?.persistentModelID
        return Toggle(isOn: $isLoan.animation(.easeOut(duration: 0.15))) {
            VStack(alignment: .leading, spacing: 2) {
                Text("This is a loan").font(.outfit(15, .semibold))
                Text(isLoan ? (lending ? "\(person.name) will owe you this" : "You'll owe \(person.name) this")
                            : "Lent or borrowed? It shows on the Loans screen")
                    .font(.outfit(12)).foregroundStyle(p.muted)
            }
        }
        .toggleStyle(.app)
        .padding(.horizontal, 16)
        .frame(height: 62)
        .background(p.card, in: .rect(cornerRadius: 18))
        .transition(.opacity)
    }

    private static let wheelAnimation = Animation.spring(response: 0.32, dampingFraction: 0.9)

    private func dateCard(_ p: Palette) -> some View {
        let cal = Calendar.current
        let isToday = cal.isDateInToday(date)
        let isYesterday = cal.isDateInYesterday(date)
        let other = !isToday && !isYesterday
        return VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Date").padding(.horizontal, 4)
            HStack(spacing: 8) {
                dateChip("Today", on: isToday, p) {
                    date = .now
                    withAnimation(Self.wheelAnimation) { showWheel = false }
                }
                dateChip("Yesterday", on: isYesterday, p) {
                    date = cal.date(byAdding: .day, value: -1, to: .now) ?? .now
                    withAnimation(Self.wheelAnimation) { showWheel = false }
                }
                dateChip(other ? date.formatted(.dateTime.month(.abbreviated).day().year()) : "Pick date",
                         on: other || showWheel, p, icon: "calendar") {
                    withAnimation(Self.wheelAnimation) { showWheel.toggle() }
                }
            }
            if showWheel {
                #if os(iOS)
                DatePicker("Date", selection: $date, displayedComponents: .date)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    // Natural wheel height: squeezing it to a shorter frame only hid the edges,
                    // and the hidden part still caught taps over the chips above.
                    .frame(maxWidth: .infinity)
                    .background(p.card, in: .rect(cornerRadius: 22))
                    // Grows out of the chips and fades in; just fades out.
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.94, anchor: .top)),
                        removal: .opacity.animation(.easeOut(duration: 0.12))))
                #else
                DatePicker("Date", selection: $date, displayedComponents: .date)
                    .labelsHidden()
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(p.card, in: .rect(cornerRadius: 22))
                #endif
            }
        }
    }

    private func dateChip(_ title: String, on: Bool, _ p: Palette, icon: String? = nil,
                          action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).font(.system(size: 13, weight: .semibold)) }
                Text(title).font(.outfit(14, .semibold)).lineLimit(1)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .foregroundStyle(on ? p.bg : p.fg)
            .background(on ? p.fg : p.card, in: .rect(cornerRadius: 14))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// The Repeat tile: off, or how often plus Auto / Ask first. Dark when on, like the other extras.
    private func repeatTile(_ p: Palette) -> some View {
        let on = repeatFrequency != nil
        return Menu {
            Picker("Repeat", selection: $repeatFrequency.animation(.easeOut(duration: 0.15))) {
                Text("Don't repeat").tag(RepeatFrequency?.none)
                ForEach(RepeatFrequency.allCases) { f in
                    Text(f.describe(start: date)).tag(Optional(f))
                }
            }
            .pickerStyle(.inline)
            if on {
                Picker("When it comes", selection: $repeatAuto) {
                    Text("Ask first: wait on Home").tag(false)
                    Text("Auto: log it on the day").tag(true)
                }
                .pickerStyle(.inline)
            }
        } label: {
            Group {
                if let f = repeatFrequency {
                    VStack(spacing: 2) {
                        HStack(spacing: 6) {
                            Image(systemName: "repeat").font(.system(size: 14, weight: .semibold))
                            Text(f.label).font(.outfit(12, .semibold)).lineLimit(1)
                        }
                        Text("\(repeatAuto ? "Auto" : "Ask first") · next \(f.date(1, after: date).formatted(.dateTime.month(.abbreviated).day()))")
                            .font(.outfit(11)).opacity(0.7).lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                } else {
                    VStack(spacing: 4) {
                        Image(systemName: "repeat").font(.system(size: 18, weight: .medium))
                        Text("Repeat").font(.outfit(12, .medium))
                    }
                }
            }
            .foregroundStyle(on ? p.bg : p.fg)
            .frame(maxWidth: .infinity)
            .frame(height: 64)
            .background(on ? p.fg : p.card, in: .rect(cornerRadius: 16))
            .contentShape(.rect(cornerRadius: 16))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel(repeatFrequency.map { "Repeats \($0.label), \(repeatAuto ? "Auto" : "Ask first")" } ?? "Repeat")
    }

    // MARK: Logic

    /// Keeps digits, one dot, and at most two decimals, with commas every three digits: "12,500.75".
    static func sanitize(_ s: String) -> String {
        var out = ""
        var seenDot = false
        var decimals = 0
        for ch in s {
            if ch.isASCII, ch.isNumber {
                if seenDot {
                    guard decimals < 2 else { continue }
                    decimals += 1
                }
                if !seenDot, out == "0" { out = "" }
                out.append(ch)
            } else if ch == "." && !seenDot {
                seenDot = true
                if out.isEmpty { out = "0" }
                out.append(ch)
            }
        }
        let parts = out.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        let whole = String(parts.first ?? "").prefix(9)
        var grouped = ""
        for (i, ch) in whole.enumerated() {
            if i > 0 && (whole.count - i) % 3 == 0 { grouped.append(",") }
            grouped.append(ch)
        }
        return parts.count > 1 ? grouped + "." + String(parts[1]) : grouped
    }

    private struct LastPair: Codable {
        var from: PersistentIdentifier?
        var to: PersistentIdentifier?
    }

    private var lastAccounts: [String: LastPair] {
        guard let data = lastAccountsJSON.data(using: .utf8) else { return [:] }
        return (try? JSONDecoder().decode([String: LastPair].self, from: data)) ?? [:]
    }

    private func rememberAccounts() {
        var all = lastAccounts
        all[kind.rawValue] = LastPair(from: fromID, to: toID)
        if let data = try? JSONEncoder().encode(all), let text = String(data: data, encoding: .utf8) {
            lastAccountsJSON = text
        }
    }

    private func applyDefaults() {
        // Start from the accounts used last time for this type, when they still exist and are allowed here.
        if let last = lastAccounts[kind.rawValue] {
            let fromOK = last.from.map { id in fromGroups.contains { $0.accounts.contains { $0.persistentModelID == id } } } ?? false
            let toOK = last.to.map { id in toGroups.contains { $0.accounts.contains { $0.persistentModelID == id } } } ?? false
            if fromOK || toOK {
                // The other side (Paid to on Expense, Received from on Income) is picked fresh every time.
                fromID = fromOK && kind != .income ? last.from : nil
                toID = toOK && kind != .expense ? last.to : nil
                if kind == .transfer, fromID == toID { toID = nil }
                if (kind == .income ? toID != nil : fromID != nil) { return }
            }
        }
        let ids = mine.map(\.persistentModelID)
        switch kind {
        case .expense:
            fromID = ids.first
            toID = nil
        case .income:
            fromID = nil
            toID = ids.first
        case .transfer:
            fromID = ids.first
            toID = ids.count > 1 ? ids[1] : nil
        }
    }

    /// Starts with this account picked: a payee as Paid to, a loan as Transfer to, any other account as Pay from.
    private func pick(_ a: Account) {
        let target: EntryKind = a.isLoan ? .transfer : .expense
        if kind != target {
            skipDefaults = true
            kind = target
            applyDefaults()
        }
        let id = a.persistentModelID
        if a.isPayee || a.isLoan {
            toID = id
            if fromID == id { fromID = nil }
            if fromID == nil { fromID = mine.first(where: { $0.persistentModelID != id })?.persistentModelID }
        } else {
            fromID = id
        }
    }

    /// Notes used before, best first: ones used with the picked payee or account, then the most used, then the newest.
    /// Narrowed to what's typed so far.
    private var noteSuggestions: [String] {
        let counterpart = kind == .income ? fromID : toID
        let typed = note.trimmingCharacters(in: .whitespaces).lowercased()
        var stats: [String: (count: Int, match: Int, last: Date)] = [:]
        for e in pastEntries.prefix(1500) {
            let text = e.note.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            let other = e.kind == .income ? e.from : e.to
            let match = counterpart != nil && other?.persistentModelID == counterpart ? 1 : 0
            let old = stats[text]
            stats[text] = ((old?.count ?? 0) + 1, max(old?.match ?? 0, match), max(old?.last ?? .distantPast, e.date))
        }
        return stats
            .filter { typed.isEmpty || ($0.key.lowercased().contains(typed) && $0.key.lowercased() != typed) }
            .sorted { a, b in
                if a.value.match != b.value.match { return a.value.match > b.value.match }
                if a.value.count != b.value.count { return a.value.count > b.value.count }
                return a.value.last > b.value.last
            }
            .prefix(10)
            .map(\.key)
    }

    /// Past notes as tap-to-fill chips: beside Add note, then under the note field once it is open.
    @ViewBuilder
    private var noteChips: some View {
        let list = noteSuggestions
        if !list.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(list, id: \.self) { text in
                        Button {
                            note = text
                            noteFocused = false
                            if !showNote { withAnimation { showNote = true } }
                        } label: {
                            Text(text)
                                .font(.outfit(12, .medium))
                                .lineLimit(1)
                                .foregroundStyle(.white.opacity(0.85))
                                .padding(.horizontal, 12).frame(height: 28)
                                .background(.white.opacity(0.08), in: .capsule)
                                .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 2)
            }
            .scrollIndicators(.hidden)
            .transition(.opacity)
        }
    }

    /// Keeps both picks and flips the type to Transfer, with a short note why.
    private func switchToTransfer() {
        if kind == .expense, fromID == nil { fromID = mine.first?.persistentModelID }
        if kind == .income, toID == nil { toID = mine.first?.persistentModelID }
        skipDefaults = true
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            kind = .transfer
            toast = "Loans are Transfers, switched for you"
        }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation(.easeOut) { if toast == "Loans are Transfers, switched for you" { toast = nil } }
        }
    }

    /// Fills an expense from another app's link. The payee and account are matched by name, loosely;
    /// the account picked for a payment method is remembered on save.
    private func fill(from r: LogRequest) {
        if kind != .expense {
            skipDefaults = true
            kind = .expense
        }
        applyDefaults()
        if r.hasAmount {
            let c = r.centavos
            amountText = Self.sanitize(c % 100 == 0 ? String(c / 100) : String(format: "%.2f", Double(c) / 100))
        }
        date = r.date
        note = r.note
        showNote = !r.note.isEmpty
        if !r.payee.isEmpty {
            let payees = accounts.filter(\.isPayee)
            if let match = NameMatch.best(r.payee, in: payees, by: \.name) {
                toID = match.persistentModelID
            } else {
                newPayeeName = r.payee
            }
        }
        if let a = LinkedMethods.account(for: r.method, in: mine, json: linkedMethodsJSON) {
            fromID = a.persistentModelID
        }
    }

    private func newPayeeHint(_ name: String, _ p: Palette) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "plus.circle.fill").font(.system(size: 18))
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.outfit(14, .semibold)).lineLimit(1)
                Text("New payee. Added when you save.").font(.outfit(12)).foregroundStyle(p.muted)
            }
            Spacer(minLength: 8)
            Button("Don't add") { withAnimation { newPayeeName = nil } }
                .font(.outfit(13, .semibold))
                .buttonStyle(.plain)
                .foregroundStyle(p.muted)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(p.chip, in: .rect(cornerRadius: 14))
        .padding(.top, -10)
    }

    /// Adds the payee a link named, matching a known biller's color when there is one.
    private func addNewPayee(_ name: String) -> Account {
        let hex = BankPreset.payees.first { NameMatch.score($0.name, name) >= 0.85 }?.hex ?? "#52525B"
        let a = Account(name: name, colorHex: hex, isPayee: true)
        a.sortOrder = (accounts.map(\.sortOrder).max() ?? 0) + 1
        context.insert(a)
        return a
    }

    private func account(_ id: PersistentIdentifier?) -> Account? {
        guard let id else { return nil }
        return accounts.first { $0.persistentModelID == id }
    }

    private var fingerprint: String {
        [String(describing: kind), String(isLoan), amountText, note, fromID.map { "\($0)" } ?? "", toID.map { "\($0)" } ?? "",
         String(date.timeIntervalSinceReferenceDate)].joined(separator: "|")
    }

    /// A new entry counts as changed once an amount or note is typed; an edited, repeated or recurring one once anything differs.
    private var dirty: Bool {
        // After Save & new, a repeated entry is a fresh blank one too.
        if editing == nil && recurring == nil && (template == nil || savedCount > 0) {
            return !amountText.isEmpty || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return baseline != nil && fingerprint != baseline
    }

    /// Fills the screen from the entry being edited.
    private func load(_ e: Entry) {
        fillFields(kind: e.kind, centavos: e.amountCentavos, note: e.note, from: e.from, to: e.to, date: e.date, isLoan: e.isLoan)
    }

    /// Fills the screen from a due recurring entry, dated its next due date.
    private func load(_ r: Recurring) {
        fillFields(kind: r.kind, centavos: r.amountCentavos, note: r.note, from: r.from, to: r.to, date: r.nextDue, isLoan: r.isLoan)
    }

    private func fillFields(kind k: EntryKind, centavos c: Int, note n: String, from: Account?, to: Account?,
                            date d: Date, isLoan loan: Bool) {
        if k != kind {
            skipDefaults = true
            kind = k
        }
        amountText = Self.sanitize(c % 100 == 0 ? String(c / 100) : String(format: "%.2f", Double(c) / 100))
        note = n
        showNote = !n.isEmpty
        fromID = from?.persistentModelID
        toID = to?.persistentModelID
        date = d
        isLoan = loan
    }

    private func save() {
        guard canSave else { return }
        if let editing {
            editing.amountCentavos = centavos
            editing.kind = kind
            editing.date = date
            editing.from = account(fromID)
            editing.to = account(toID)
            editing.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
            editing.isLoan = isLoan && loanOther != nil
            try? context.save()
            dismiss()
            return
        }
        let amount = centavos
        var payee = account(toID)
        if let request {
            if payee == nil, kind == .expense, let name = newPayeeName { payee = addNewPayee(name) }
            if let fromID, kind == .expense {
                linkedMethodsJSON = LinkedMethods.saving(fromID, for: request.method, into: linkedMethodsJSON)
            }
        }
        rememberAccounts()
        savedCount += 1
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let loan = isLoan && loanOther != nil
        // Repeat with a date after today only sets it up: the first one comes on that day.
        let startsLater = canRepeat && repeatFrequency != nil && Calendar.current.startOfDay(for: date) > Calendar.current.startOfDay(for: .now)
        if !startsLater {
            let entry = Entry(amountCentavos: amount, kind: kind, date: date, from: account(fromID), to: payee, note: trimmed)
            entry.isLoan = loan
            context.insert(entry)
        }
        if let recurring {
            // A due one is logged: the rule moves on to its next date.
            recurring.advance()
        }
        var repeats: RepeatFrequency?
        if canRepeat, let f = repeatFrequency {
            let rule = Recurring(amountCentavos: amount, kind: kind, frequency: f, startDate: date,
                                 from: account(fromID), to: payee, note: trimmed)
            rule.isLoan = loan
            rule.autoLog = repeatAuto
            // Logged today or earlier, this entry is the first date and the rule moves on to the next.
            rule.handledCount = startsLater ? 0 : 1
            context.insert(rule)
            repeats = f
        }
        try? context.save()
        if request != nil || recurring != nil {
            // A one-off from another app, or a due recurring entry: done, back to where you were.
            dismiss()
            return
        }

        let peso = (Double(amount) / 100).formatted(.number.precision(.fractionLength(2)))
        let repeatNote = repeats.map { " · repeats \($0.label.lowercased())" } ?? " · ready for the next one"
        withAnimation(.spring(response: 0.35)) {
            toast = startsLater
                ? "Set up ₱\(peso) · first on \(date.formatted(.dateTime.month(.abbreviated).day()))"
                : "Saved ₱\(peso)\(repeatNote)"
        }
        repeatFrequency = nil
        repeatAuto = false
        amountText = ""
        note = ""
        showNote = false
        if kind == .expense { toID = nil }
        if kind == .income { fromID = nil }
        amountFocused = true
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation(.easeOut) { toast = nil }
        }
    }
}

#Preview {
    EntryView()
        .modelContainer(for: [Person.self, Account.self, Entry.self], inMemory: true)
}
