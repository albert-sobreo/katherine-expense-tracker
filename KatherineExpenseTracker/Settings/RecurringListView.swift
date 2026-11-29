import SwiftUI
import SwiftData

/// Settings > Recurring entries: every rule with how often and when it's next due. Tap one to change it.
struct RecurringListView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Query(sort: \Recurring.createdAt) private var rules: [Recurring]
    @State private var editing: Recurring?

    private var active: [Recurring] { rules.filter { !$0.isPaused }.sorted { $0.nextDue < $1.nextDue } }
    private var paused: [Recurring] { rules.filter(\.isPaused) }

    var body: some View {
        let p = Palette.of(scheme)
        VStack(spacing: 0) {
            HStack {
                Text("Recurring entries").font(.outfit(17, .bold))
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
                VStack(alignment: .leading, spacing: 22) {
                    if rules.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Nothing repeats yet").font(.outfit(17, .semibold))
                            Text("When you log salary, rent or a subscription, pick how often it repeats under Repeat. Each time it comes due, it waits on Home for you to log or skip it.")
                                .font(.outfit(14))
                                .foregroundStyle(p.muted)
                        }
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(p.card, in: .rect(cornerRadius: 22))
                    }
                    if !active.isEmpty { section("Active", active, p) }
                    if !paused.isEmpty { section("Paused", paused, p) }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
        }
        .foregroundStyle(p.fg)
        .background(p.bg)
        .sheet(item: $editing) { RecurringEditSheet(rule: $0) }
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
        let sub: String = if !r.hasAccounts {
            "Its account was deleted. Tap to delete it."
        } else if r.isPaused {
            "\(r.frequency.label) · paused"
        } else {
            "\(r.frequency.label) · next \(r.nextDue.formatted(.dateTime.month(.abbreviated).day().year()))"
        }
        return HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 11)
                .fill(Color(hex: r.colorAccount?.colorHex ?? "#3F3F46"))
                .frame(width: 34, height: 34)
                .opacity(r.isPaused ? 0.45 : 1)
            VStack(alignment: .leading, spacing: 1) {
                Text(r.title).font(.outfit(15, .semibold)).lineLimit(1)
                Text(sub).font(.outfit(12))
                    .foregroundStyle(r.hasAccounts ? p.muted : Color(hex: "#DC2626"))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(Money.peso(r.amountCentavos))
                .font(.barlow(20))
                .monospacedDigit()
                .foregroundStyle(r.isPaused ? p.muted : p.fg)
        }
        .padding(.horizontal, 14)
        .frame(height: 60)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Changes a recurring entry: amount, note, how often, the next date, paused. To change its accounts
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
                                        Text(f.label).font(.outfit(14, .semibold))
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
