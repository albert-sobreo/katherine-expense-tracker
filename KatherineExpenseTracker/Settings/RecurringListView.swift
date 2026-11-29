import SwiftUI
import SwiftData

/// Recurring: what repeats, what it costs a month, and what's coming in the next 30 days.
/// Opened from Home's Coming up and from Settings. Tap a row to change it.
struct RecurringListView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Query(sort: \Recurring.createdAt) private var rules: [Recurring]
    @State private var editing: Recurring?
    @State private var adding = false

    private var active: [Recurring] { rules.filter { !$0.isPaused }.sorted { $0.nextDue < $1.nextDue } }
    private var paused: [Recurring] { rules.filter(\.isPaused) }

    private var limit30: Date {
        Calendar.current.date(byAdding: .day, value: 30, to: Calendar.current.startOfDay(for: .now)) ?? .now
    }
    private var next30: [Recurring] { active.filter { $0.nextDue < limit30 } }
    private var later: [Recurring] { active.filter { $0.nextDue >= limit30 } }

    /// Money going out (expenses and transfers) per month across active rules. Income isn't counted.
    private var everyMonth: Int {
        Int(active.filter { $0.kind != .income }
            .reduce(0.0) { $0 + Double($1.amountCentavos) * $1.frequency.perMonth }.rounded())
    }

    /// Money still going out from today to the end of this month, including anything not logged yet.
    private var leftThisMonth: Int {
        let cal = Calendar.current
        guard let end = cal.dateInterval(of: .month, for: .now)?.end else { return 0 }
        return active.filter { $0.kind != .income && $0.hasAccounts }.reduce(0) { sum, r in
            sum + r.dates(from: .distantPast, to: end.addingTimeInterval(-1)).count * r.amountCentavos
        }
    }

    var body: some View {
        let p = Palette.of(scheme)
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(width: 44, height: 44)
                            .background(p.chip, in: .circle)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel("Back")
                    Text("Recurring").font(.outfit(26, .bold))
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 18)
                .padding(.bottom, 12)

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if rules.isEmpty {
                            emptyCard(p)
                        } else {
                            HStack(spacing: 10) {
                                stat("Every month", everyMonth, p)
                                stat("Left this month", leftThisMonth, p)
                            }
                            if !next30.isEmpty { section("Next 30 days", next30, p) }
                            if !later.isEmpty { section("Later", later, p) }
                            if !paused.isEmpty { section("Paused", paused, p) }
                            (Text("Auto").foregroundStyle(p.fg).bold()
                             + Text(" logs itself on the day. ")
                             + Text("Ask first").foregroundStyle(p.fg).bold()
                             + Text(" waits on Home under Coming up, so you can fix the amount before it counts."))
                                .font(.outfit(13))
                                .foregroundStyle(p.muted)
                                .lineSpacing(3)
                                .padding(.horizontal, 4)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 130)
                }
                .scrollIndicators(.hidden)
            }

            LinearGradient(colors: [p.bg.opacity(0), p.bg], startPoint: .top, endPoint: .init(x: 0.5, y: 0.7))
                .frame(height: 120)
                .allowsHitTesting(false)
                .ignoresSafeArea(edges: .bottom)

            Button { adding = true } label: {
                Label("Add recurring", systemImage: "plus")
                    .font(.outfit(13, .semibold)).tracking(2).textCase(.uppercase)
                    .foregroundStyle(p.bg)
                    .padding(.leading, 20).padding(.trailing, 24).frame(height: 56)
                    .background(p.fg, in: .capsule)
                    .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.28), radius: 14, y: 12)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 18)
        }
        .foregroundStyle(p.fg)
        .background(p.bg)
        .sheet(item: $editing) { RecurringEditSheet(rule: $0) }
        #if os(iOS)
        .sheet(isPresented: $adding) { EntryView(startRepeating: .monthly) }
        #else
        .sheet(isPresented: $adding) { EntryView(startRepeating: .monthly).frame(minWidth: 420, minHeight: 760) }
        #endif
    }

    private func emptyCard(_ p: Palette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Nothing repeats yet").font(.outfit(17, .semibold))
            Text("Add salary, rent or a subscription once. Auto ones log themselves on the day; Ask first ones wait on Home for you to log.")
                .font(.outfit(14))
                .foregroundStyle(p.muted)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(p.card, in: .rect(cornerRadius: 22))
    }

    private func stat(_ label: String, _ value: Int, _ p: Palette) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased()).font(.outfit(10, .semibold)).tracking(1.6).foregroundStyle(p.muted)
            Text(Money.peso(value)).font(.barlow(28)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(p.card, in: .rect(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }

    private func section(_ title: String, _ list: [Recurring], _ p: Palette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title).padding(.horizontal, 4)
            VStack(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.persistentModelID) { i, r in
                    if i > 0 { Rectangle().fill(scheme == .dark ? p.chip : p.bg).frame(height: 1) }
                    Button { editing = r } label: { row(r, p) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Edit")
                }
            }
            .background(p.card, in: .rect(cornerRadius: 18))
        }
    }

    private func row(_ r: Recurring, _ p: Palette) -> some View {
        let how = r.kind == .transfer ? "Transfer from \(r.from?.name ?? "deleted account")" : r.frequency.describe(start: r.startDate)
        let sub: String = if !r.hasAccounts {
            "Its account was deleted. Tap to delete it."
        } else if r.isPaused {
            "\(how) · paused"
        } else {
            "\(ComingUpCard.dayLabel(r.nextDue)) · \(how)"
        }
        return HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(hex: r.colorAccount?.colorHex ?? "#3F3F46"))
                .frame(width: 36, height: 36)
                .opacity(r.isPaused ? 0.45 : 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(r.title).font(.outfit(15, .semibold)).lineLimit(1)
                HStack(spacing: 6) {
                    Text(sub).font(.outfit(12))
                        .foregroundStyle(r.hasAccounts ? p.muted : Color(hex: "#DC2626"))
                        .lineLimit(1)
                    if r.hasAccounts && !r.isPaused { tag(r.autoLog, p) }
                }
            }
            Spacer(minLength: 8)
            Text(ComingUpCard.amount(r))
                .font(.barlow(20))
                .monospacedDigit()
                .foregroundStyle(r.isPaused ? p.muted : p.fg)
        }
        .padding(.horizontal, 14)
        .frame(height: 64)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    /// "Auto" dark, "Ask first" light.
    private func tag(_ auto: Bool, _ p: Palette) -> some View {
        Text(auto ? "Auto" : "Ask first")
            .font(.outfit(10, .semibold)).tracking(1.2).textCase(.uppercase)
            .foregroundStyle(auto ? p.bg : p.fg)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(auto ? p.fg : p.chip, in: .rect(cornerRadius: 6))
            .fixedSize()
    }
}

/// Changes a recurring entry: amount, note, how often, the next date, Auto or Ask first, paused. To change its accounts
/// or type, delete it and turn on Repeat on a new entry.
struct RecurringEditSheet: View {
    let rule: Recurring

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.modelContext) private var context

    @State private var amountText = ""
    @State private var note = ""
    @State private var frequency: RepeatFrequency = .monthly
    @State private var nextDate = Date.now
    @State private var isPaused = false
    @State private var autoLog = false
    @State private var confirmDelete = false

    private var centavos: Int? {
        guard let d = Double(amountText.replacingOccurrences(of: ",", with: "")), d >= 0 else { return nil }
        return Int((d * 100).rounded())
    }

    var body: some View {
        let p = Palette.of(scheme)
        VStack(spacing: 0) {
            HStack {
                Text("Edit recurring").font(.outfit(17, .bold))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 36, height: 36)
                        .background(p.chip, in: .circle)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Close")
            }
            .frame(height: 40)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(rule.kind.rawValue.capitalized) · \(rule.title)").font(.outfit(15, .semibold))
                        Text(rule.accountsLine).font(.outfit(13))
                            .foregroundStyle(rule.hasAccounts ? p.muted : Color(hex: "#DC2626"))
                    }
                    .padding(.horizontal, 4)

                    field("Amount", p) {
                        HStack(spacing: 6) {
                            Text("₱").font(.barlow(22, .medium)).foregroundStyle(p.muted)
                            TextField("0", text: $amountText)
                                .font(.barlow(28))
                                .monospacedDigit()
                                .decimalPad()
                                .onChange(of: amountText) { _, new in
                                    let clean = EntryView.sanitize(new)
                                    if clean != new { amountText = clean }
                                }
                        }
                    }

                    field("Note", p) {
                        TextField("Optional", text: $note).font(.outfit(15))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel("Repeats").padding(.horizontal, 4)
                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                ForEach(RepeatFrequency.allCases) { f in
                                    let on = f == frequency
                                    Button { frequency = f } label: {
                                        Text(f.describe(start: nextDate)).font(.outfit(14, .semibold))
                                            .padding(.horizontal, 16).frame(height: 42)
                                            .foregroundStyle(on ? p.bg : p.fg)
                                            .background(on ? p.fg : p.card, in: .rect(cornerRadius: 14))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(on ? .isSelected : [])
                                }
                            }
                            .padding(.horizontal, 1)
                        }
                        .scrollIndicators(.hidden)
                    }

                    field("Next date", p) {
                        DatePicker("Next date", selection: $nextDate, displayedComponents: .date)
                            .labelsHidden()
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel("When it comes").padding(.horizontal, 4)
                        HStack(spacing: 4) {
                            modeButton("Ask first", on: !autoLog, p) { autoLog = false }
                            modeButton("Auto", on: autoLog, p) { autoLog = true }
                        }
                        .padding(4)
                        .background(p.chip, in: .rect(cornerRadius: 16))
                        Text(autoLog ? "Logs itself on the day." : "Waits on Home under Coming up until you log it.")
                            .font(.outfit(12)).foregroundStyle(p.muted).padding(.horizontal, 4)
                    }

                    Toggle(isOn: $isPaused) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Paused").font(.outfit(15, .semibold))
                            Text("A paused one never comes due").font(.outfit(12)).foregroundStyle(p.muted)
                        }
                    }
                    .toggleStyle(.app)
                    .padding(.horizontal, 16)
                    .frame(height: 62)
                    .background(p.card, in: .rect(cornerRadius: 18))

                    Button { confirmDelete = true } label: {
                        Text("Delete recurring entry")
                            .font(.outfit(13, .semibold)).tracking(1.6).textCase(.uppercase)
                            .foregroundStyle(Color(hex: "#DC2626"))
                            .frame(maxWidth: .infinity).frame(height: 52)
                            .background(p.chip, in: .rect(cornerRadius: 18))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 6)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)

            PrimaryButton(title: "Save", enabled: centavos != nil && rule.hasAccounts, action: save)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 12)
        }
        .foregroundStyle(p.fg)
        .background(p.bg)
        .onAppear {
            let c = rule.amountCentavos
            amountText = EntryView.sanitize(c % 100 == 0 ? String(c / 100) : String(format: "%.2f", Double(c) / 100))
            note = rule.note
            frequency = rule.frequency
            nextDate = rule.nextDue
            isPaused = rule.isPaused
            autoLog = rule.autoLog
        }
        .confirmationDialog("Delete this recurring entry?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                context.delete(rule)
                try? context.save()
                dismiss()
            }
        } message: {
            Text("Entries already logged stay. It just won't come due again.")
        }
    }

    private func modeButton(_ title: String, on: Bool, _ p: Palette, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.outfit(14, on ? .semibold : .medium))
                .foregroundStyle(on ? p.fg : p.muted)
                .frame(maxWidth: .infinity).frame(height: 38)
                .background {
                    if on {
                        RoundedRectangle(cornerRadius: 13).fill(p.card)
                            .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func field<Content: View>(_ title: String, _ p: Palette, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title).padding(.horizontal, 4)
            content()
                .padding(.horizontal, 16)
                .frame(minHeight: 54)
                .background(p.card, in: .rect(cornerRadius: 18))
        }
    }

    private func save() {
        guard let c = centavos else { return }
        rule.amountCentavos = c
        rule.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        rule.isPaused = isPaused
        rule.autoLog = autoLog
        let cal = Calendar.current
        let dateChanged = !cal.isDate(nextDate, inSameDayAs: rule.nextDue)
        if frequency != rule.frequency || dateChanged {
            // Count again from the next date, so the rest follow the new schedule.
            let start = dateChanged ? nextDate : rule.nextDue
            rule.frequency = frequency
            rule.restart(at: start)
        }
        try? context.save()
        dismiss()
    }
}
