import SwiftUI
import SwiftData
import TipKit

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
    @Query(sort: \SpendCategory.sortOrder) private var allCategories: [SpendCategory]

    @State private var kind: EntryKind = .expense
    @State private var amountText = ""
    @State private var note = ""
    @State private var showNote = false
    /// Optional receipt photo, already shrunk to JPEG.
    @State private var receipt: Data?
    @State private var choosingPhoto = false
    @State private var shootingPhoto = false
    @State private var viewingReceipt = false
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
    /// Expenses only: the key of the category it was for. Filled from the payee's usual category when a payee is picked.
    @State private var categoryKey: String?
    /// Picked by hand (or opened with an entry): the payee no longer fills the category in.
    @State private var categoryTouched = false
    /// The payee the category was filled in from, for "Picked from Meralco".
    @State private var categoryFrom: String?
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
    /// The live tour, when it's on one of this screen's steps.
    private let tour = Tour.shared
    private let transferTip = TransferTip()
    private let extrasTip = ExtrasTip()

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
        AmountText.centavos(amountText) ?? 0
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
                    hero.tourSpot(.amount)
                    dateCard(p).tourSpot(.date)
                    kindSwitch(p).tourSpot(.kind)
                    if kind == .transfer && !tour.isRunning {
                        AppTipView(tip: transferTip)
                    }
                    AccountRail(label: labels.from, groups: fromGroups, selection: $fromID, optional: kind == .income) {
                        formChoice = .init(person: nil, payee: kind == .income)
                    }
                    .tourSpot(.payFrom)
                    .id(TourSpot.payFrom)
                    AccountRail(label: labels.to, groups: toGroups, selection: $toID, optional: kind == .expense) {
                        formChoice = .init(person: nil, payee: kind == .expense)
                    }
                    .tourSpot(.paidTo)
                    .id(TourSpot.paidTo)
                    if let name = newPayeeName, kind == .expense, toID == nil { newPayeeHint(name, p) }
                    if let person = loanOther?.owner { loanToggle(person, p).id("loanToggle") }
                    extras(p)
                        .popoverTip(editing == nil ? tour.tip(extrasTip) : nil, arrowEdge: .bottom)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: tour.step) { _, s in
                guard let s, s.screen == .entry else { return }
                // Past the amount, the keyboard would hide the rest of the form.
                if s != .amount { amountFocused = false }
                // Bring the spotlit rail into view on short screens.
                if s == .payFrom || s == .paidTo {
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(s.spot, anchor: .center) }
                }
            }
            // The buttons float over the form, on a blur that fades in toward the bottom instead of a solid bar.
            .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar(p) }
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
        // The live tour's spotlight and card. Next waits for an amount, then for an account.
        .tourOverlay(.entry, ready: [.amount: !amountText.isEmpty, .payFrom: fromID != nil])
        .sheet(item: $formChoice) { choice in AccountForm(owner: choice.person, payee: choice.payee) }
        .receiptPicker($receipt, choosing: $choosingPhoto, shooting: $shootingPhoto)
        .sheet(isPresented: $viewingReceipt) {
            if let receipt {
                ReceiptViewer(data: receipt,
                              onReplace: { addReceipt() },
                              onRemove: { withAnimation { self.receipt = nil } })
            }
        }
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
                tour.advance(from: .newEntry)
            }
            baseline = fingerprint
        }
        // Closed during the tour: on to Home's steps, or back to New entry if nothing was saved.
        .onDisappear { tour.entryClosed() }
        .sensoryFeedback(.success, trigger: savedCount)
        // A swipe down closes the sheet, but not while there are unsaved changes.
        .discardGuard(dirty: dirty, asking: $askDiscard) { dismiss() }
        .onChange(of: toID) { _, id in
            // Lending to someone from Expense: loans move money, they aren't spending.
            if kind == .expense, account(id)?.isLoan == true { switchToTransfer() }
            // A payee you've used before brings its category along, so most expenses need no extra tap.
            if kind == .expense { fillCategory(from: account(id)) }
        }
        .onChange(of: fromID) { _, id in
            // Borrowing or a payback from Income: same, it's a Transfer.
            if kind == .income, account(id)?.isLoan == true { switchToTransfer() }
            // Same for who paid you: Salary brings Salary.
            if kind == .income { fillCategory(from: account(id)) }
        }
        .onChange(of: kind) {
            // Spending and income have their own categories: a pick from the other list doesn't carry over.
            if let key = categoryKey, !categories.contains(where: { $0.key == key }) {
                categoryKey = nil
                categoryFrom = nil
                categoryTouched = false
            }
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

    /// Close and Save & new, over a progressive blur: clear at the top edge, fully blurred at the bottom.
    private func bottomBar(_ p: Palette) -> some View {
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
            .tourSpot(.close)
            PrimaryButton(title: recurring != nil ? "Log" : (editing == nil && request == nil ? "Save & new" : "Save"),
                          enabled: canSave, action: save)
                .tourSpot(.save)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background {
            ProgressiveBlur(tint: p.bg)
                .padding(.top, -28)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    /// End of the date row: the entry's date ("NOV 29"), and the delete button when editing.
    /// The screen has no title bar, so the amount card sits right at the top. The date is left out when the
    /// Pick date chip already shows it.
    private func dateTrailing(showDate: Bool, _ p: Palette) -> some View {
        HStack(spacing: 10) {
            if showDate {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(date.formatted(.dateTime.month(.abbreviated)).uppercased())
                        .font(.outfit(13, .semibold))
                        .tracking(1)
                    Text(date.formatted(.dateTime.day()))
                        .font(.barlow(17, .medium))
                }
                .foregroundStyle(p.muted)
                .fixedSize()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
            }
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
            }
        }
        .padding(.trailing, 4)
    }

    private var hero: some View {
        let dark = scheme == .dark
        let size = amountSize
        return VStack(spacing: 6) {
            HStack {
                Text(kind.rawValue.uppercased())
                    .font(.outfit(11, .semibold))
                    .tracking(1.8)
                    .foregroundStyle(.white.opacity(0.6))
                    // The Expense / Income / Transfer switch below already says this.
                    .accessibilityHidden(true)
                Spacer()
                if kind != .transfer, let from = categoryFrom, categoryKey != nil {
                    Text("Category from \(from)")
                        .font(.outfit(11, .medium))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                        .transition(.opacity)
                }
            }

            ZStack {
                Text(Money.symbol)
                    .font(.barlow(34, .medium))
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityHidden(true)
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
                    // Room for the currency sign on the left, more for longer ones like "AED".
                    .padding(.horizontal, 30 + CGFloat(max(0, Money.symbol.count - 1)) * 16)
                    .onChange(of: amountText) { _, new in
                        let clean = Self.sanitize(new)
                        if clean != new { amountText = clean }
                    }
                    .accessibilityLabel("\(kind.rawValue.capitalized) amount in \(Currency.current.name)")
            }
            .frame(height: 110)
            .animation(.easeOut(duration: 0.1), value: size)

            if kind != .transfer { categoryChips }
        }
        .padding(.horizontal, Self.heroInset)
        .padding(.vertical, 16)
        .frame(minHeight: 150)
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

    /// Optional extras under the rails, as equal tiles: Note, Receipt, and Repeat on new entries.
    /// The note field opens under the tiles; when editing, the receipt shows as a large photo card.
    private func extras(_ p: Palette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                noteTile(p)
                receiptTile(p)
                if canRepeat { repeatTile(p) }
            }
            if showNote {
                TextField("", text: $note, prompt: Text("Note").foregroundStyle(p.muted))
                    .focused($noteFocused)
                    .font(.outfit(15))
                    .padding(.horizontal, 16).frame(height: 48)
                    .background(p.card, in: .rect(cornerRadius: 16))
                    .submitLabel(.done)
                    .onSubmit { noteFocused = false }
                    .accessibilityLabel("Note")
                    .transition(.opacity.combined(with: .move(edge: .top)))
                noteChips(p)
            }
            if editing != nil, let receipt {
                ReceiptCard(data: receipt, onOpen: { viewingReceipt = true }, onReplace: { addReceipt(now: true) })
                    .padding(.top, 6)
                    .transition(.opacity)
            }
        }
    }

    private func noteTile(_ p: Palette) -> some View {
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return Button {
            withAnimation(.easeOut(duration: 0.2)) { showNote.toggle() }
            if showNote {
                // Focus once the field exists, so typing can start right away.
                Task {
                    try? await Task.sleep(for: .milliseconds(60))
                    noteFocused = true
                }
            } else {
                noteFocused = false
            }
        } label: {
            Group {
                if text.isEmpty {
                    VStack(spacing: 4) {
                        Image(systemName: "pencil").font(.system(size: 18, weight: .medium))
                        Text("Note").font(.outfit(12, .medium))
                    }
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Note").font(.outfit(12, .semibold))
                        Text(text).font(.outfit(12)).opacity(0.7).lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .modifier(ExtraTile(on: !text.isEmpty, p: p))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(text.isEmpty ? "Add note" : "Note: \(text)")
    }

    @ViewBuilder
    private func receiptTile(_ p: Palette) -> some View {
        if let receipt {
            Button { viewingReceipt = true } label: {
                HStack(spacing: 10) {
                    ReceiptImage(data: receipt, maxPixels: 140)
                        .frame(width: 34, height: 44)
                        .clipShape(.rect(cornerRadius: 6))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Receipt").font(.outfit(12, .semibold))
                        Text("Attached").font(.outfit(12)).opacity(0.7)
                    }
                }
                .modifier(ExtraTile(on: true, p: p))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Receipt attached")
            .transition(.opacity)
        } else {
            let label = VStack(spacing: 4) {
                Image(systemName: "camera").font(.system(size: 18, weight: .medium))
                Text("Receipt").font(.outfit(12, .medium))
            }
            .modifier(ExtraTile(on: false, p: p))
            if Receipt.canTakePhoto {
                Menu {
                    Button("Take photo", systemImage: "camera") { shootingPhoto = true }
                    Button("Choose photo", systemImage: "photo.on.rectangle") { choosingPhoto = true }
                } label: { label }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .accessibilityLabel("Add receipt photo")
            } else {
                Button { choosingPhoto = true } label: { label }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add receipt photo")
            }
        }
    }

    /// Camera when there is one, else the photo library.
    private func addReceipt(now: Bool = false) {
        Task {
            // From the viewer: let it finish closing before the next sheet opens.
            if !now { try? await Task.sleep(for: .milliseconds(350)) }
            if Receipt.canTakePhoto { shootingPhoto = true } else { choosingPhoto = true }
        }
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
                        .lineLimit(1).minimumScaleFactor(0.75)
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

    /// The amount card's side padding, and the width of the fade at each end of the category chips.
    private static let heroInset: CGFloat = 18
    private static let chipFade: CGFloat = 24

    /// The categories for this kind of entry: spending ones on Expense, income ones on Income.
    private var categories: [SpendCategory] { allCategories.filter { $0.isIncome == (kind == .income) } }

    /// Fills in the payee's usual category, unless one was picked by hand.
    private func fillCategory(from payee: Account?) {
        guard !categoryTouched, let payee, let usual = payee.usualCategoryKey,
              categories.contains(where: { $0.key == usual }) else { return }
        withAnimation(.easeOut(duration: 0.15)) {
            categoryKey = usual
            categoryFrom = payee.name
        }
    }

    /// What the expense was for, or where the income came from: one scroll of pill chips along the bottom of the amount card.
    /// Optional; tap the picked one again to clear it. Picking a payee fills it in from that payee.
    @ViewBuilder
    private var categoryChips: some View {
        if !categories.isEmpty {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(categories) { c in
                            categoryChip(c, on: c.key == categoryKey).id(c.key)
                        }
                    }
                    // The first chip starts in line with the card's text.
                    .padding(.horizontal, Self.heroInset)
                }
                .scrollIndicators(.hidden)
                // The row runs to the card's edges and fades the chips out there instead of cutting them off.
                .mask {
                    HStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                            .frame(width: Self.chipFade)
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: Self.chipFade)
                    }
                }
                .padding(.horizontal, -Self.heroInset)
                .onChange(of: categoryKey) { _, new in
                    // A category filled in from the payee may sit off screen: bring it into view.
                    guard let new else { return }
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(new, anchor: .center) }
                }
            }
            .transition(.opacity)
        }
    }

    /// White on the dark amount card; the picked one turns white with dark text.
    private func categoryChip(_ c: SpendCategory, on: Bool) -> some View {
        Button {
            categoryTouched = true
            withAnimation(.easeOut(duration: 0.15)) {
                categoryKey = on ? nil : c.key
                categoryFrom = nil
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: c.symbol).font(.system(size: 12, weight: .semibold))
                Text(c.name).font(.outfit(13, .medium)).lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .foregroundStyle(on ? Color(hex: "#1D161E") : Color.white.opacity(0.85))
            .background(on ? Color.white : Color.white.opacity(0.1), in: .capsule)
            .overlay(Capsule().strokeBorder(Color.white.opacity(on ? 0 : 0.12), lineWidth: 1))
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Category \(c.name)")
        .accessibilityAddTraits(on ? .isSelected : [])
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
                         on: other || showWheel, p, icon: "calendar",
                         spoken: other ? date.formatted(.dateTime.month(.wide).day().year()) : "Pick date",
                         hint: showWheel ? "Hides the date wheel" : "Shows a date wheel") {
                    withAnimation(Self.wheelAnimation) { showWheel.toggle() }
                }
                Spacer(minLength: 4)
                dateTrailing(showDate: !other, p)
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
                          spoken: String? = nil, hint: String = "",
                          action: @escaping () -> Void) -> some View {
        Button(action: action) {
            // Compact pills that fit their text, as in the design.
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.system(size: 12, weight: .semibold)) }
                Text(title).font(.outfit(14, .medium)).lineLimit(1)
            }
            .padding(.horizontal, 13)
            .frame(height: 36)
            .foregroundStyle(on ? p.bg : p.fg)
            .background(on ? p.fg : p.chip, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken ?? title)
        .accessibilityHint(hint)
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

    /// Keeps digits, one decimal mark, and at most two decimals (none for yen or won), grouped every
    /// three digits with the device's separators: "12,500.75", or "12.500,75" where commas are decimals.
    static func sanitize(_ s: String) -> String {
        let dot = AmountText.decimalSeparator
        let maxDecimals = Currency.current.decimals
        var out = ""
        var seenDot = false
        var decimals = 0
        for ch in s {
            if ch.isASCII, ch.isNumber {
                if seenDot {
                    guard decimals < maxDecimals else { continue }
                    decimals += 1
                }
                if !seenDot, out == "0" { out = "" }
                out.append(ch)
            } else if ch == dot && !seenDot {
                seenDot = true
                // No decimals in this currency: drop the mark and everything typed after it.
                guard maxDecimals > 0 else { continue }
                if out.isEmpty { out = "0" }
                out.append(".")
            }
        }
        let parts = out.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        let whole = String(parts.first ?? "").prefix(9)
        let group = AmountText.groupingSeparator
        var grouped = ""
        for (i, ch) in whole.enumerated() {
            if i > 0 && (whole.count - i) % 3 == 0 { grouped.append(group) }
            grouped.append(ch)
        }
        return parts.count > 1 ? grouped + String(dot) + String(parts[1]) : grouped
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

    /// Past notes as tap-to-fill chips under the note field.
    @ViewBuilder
    private func noteChips(_ p: Palette) -> some View {
        let list = noteSuggestions
        if !list.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(list, id: \.self) { text in
                        Button {
                            note = text
                            noteFocused = false
                        } label: {
                            Text(text)
                                .font(.outfit(13, .medium))
                                .lineLimit(1)
                                .foregroundStyle(p.fg)
                                .padding(.horizontal, 13).frame(height: 32)
                                .background(p.chip, in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Uses this as the note")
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
            amountText = Self.sanitize(AmountText.editable(c))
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

    /// The payee keeps the category just used, and fills it in next time.
    private func rememberCategory(for payee: Account?) {
        guard let payee, payee.isPayee, let categoryKey else { return }
        if payee.defaultCategoryKey != categoryKey { payee.defaultCategoryKey = categoryKey }
    }

    private func account(_ id: PersistentIdentifier?) -> Account? {
        guard let id else { return nil }
        return accounts.first { $0.persistentModelID == id }
    }

    private var fingerprint: String {
        [String(describing: kind), String(isLoan), categoryKey ?? "", amountText, note, String(receipt?.count ?? -1), fromID.map { "\($0)" } ?? "", toID.map { "\($0)" } ?? "",
         String(date.timeIntervalSinceReferenceDate)].joined(separator: "|")
    }

    /// A new entry counts as changed once an amount or note is typed; an edited, repeated or recurring one once anything differs.
    private var dirty: Bool {
        // After Save & new, a repeated entry is a fresh blank one too.
        if editing == nil && recurring == nil && (template == nil || savedCount > 0) {
            return !amountText.isEmpty || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || receipt != nil
        }
        return baseline != nil && fingerprint != baseline
    }

    /// Fills the screen from the entry being edited.
    private func load(_ e: Entry) {
        fillFields(kind: e.kind, centavos: e.amountCentavos, note: e.note, from: e.from, to: e.to, date: e.date, isLoan: e.isLoan)
        // A repeated entry is a new purchase: it doesn't take the old receipt.
        receipt = e === editing ? e.receipt : nil
        // An older expense with no category shows its payee's usual one, the same one Analytics counts it under.
        categoryKey = e.category(in: allCategories)?.key
        categoryTouched = true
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
        amountText = Self.sanitize(AmountText.editable(c))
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
            if editing.receipt != receipt { editing.receipt = receipt }
            editing.isLoan = isLoan && loanOther != nil
            editing.categoryKey = kind == .transfer ? "" : (categoryKey ?? "")
            if kind != .transfer { rememberCategory(for: kind == .income ? editing.from : editing.to) }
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
        if kind != .transfer { rememberCategory(for: kind == .income ? account(fromID) : payee) }
        if !startsLater {
            let entry = Entry(amountCentavos: amount, kind: kind, date: date, from: account(fromID), to: payee, note: trimmed)
            entry.isLoan = loan
            if kind != .transfer { entry.categoryKey = categoryKey ?? "" }
            entry.receipt = receipt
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
        tour.entrySaved()
        if request != nil || recurring != nil {
            // A one-off from another app, or a due recurring entry: done, back to where you were.
            dismiss()
            return
        }

        let repeatNote = repeats.map { " · repeats \($0.label.lowercased())" } ?? " · ready for the next one"
        withAnimation(.spring(response: 0.35)) {
            toast = startsLater
                ? "Set up \(Money.peso(amount)) · first on \(date.formatted(.dateTime.month(.abbreviated).day()))"
                : "Saved \(Money.peso(amount))\(repeatNote)"
        }
        repeatFrequency = nil
        repeatAuto = false
        amountText = ""
        note = ""
        showNote = false
        receipt = nil
        if kind == .expense { toID = nil }
        if kind == .income { fromID = nil }
        categoryKey = nil
        categoryFrom = nil
        categoryTouched = false
        amountFocused = true
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation(.easeOut) { toast = nil }
        }
    }
}

#Preview {
    EntryView()
        .modelContainer(for: [Person.self, Account.self, Entry.self, SpendCategory.self], inMemory: true)
}

/// One of the equal tiles above Save: light card, or dark once it holds something.
private struct ExtraTile: ViewModifier {
    let on: Bool
    let p: Palette

    func body(content: Content) -> some View {
        content
            .foregroundStyle(on ? p.bg : p.fg)
            .frame(maxWidth: .infinity)
            .frame(height: 64)
            .background(on ? p.fg : p.card, in: .rect(cornerRadius: 16))
            .contentShape(.rect(cornerRadius: 16))
    }
}

/// A blur that ramps from nothing at the top to full at the bottom, with a light tint of the page color
/// so buttons stay readable over busy content.
private struct ProgressiveBlur: View {
    let tint: Color

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.55)],
                                     startPoint: .top, endPoint: .bottom))
            LinearGradient(colors: [tint.opacity(0), tint.opacity(0.45)], startPoint: .top, endPoint: .bottom)
        }
        .allowsHitTesting(false)
    }
}
