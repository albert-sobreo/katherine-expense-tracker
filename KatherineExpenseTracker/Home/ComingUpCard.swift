import SwiftUI
import SwiftData

/// Home's "Coming up": recurring entries due in the next week, plus any still waiting from earlier days.
/// Log saves one (dated today if it's early), tapping a row opens it to change the amount first,
/// and a long press skips it or edits the rule. Auto ones log themselves on the day (HomeView runs them).
struct ComingUpCard: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.modelContext) private var context
    @Query(sort: \Recurring.createdAt) private var rules: [Recurring]
    @State private var logging: Recurring?
    @State private var editing: Recurring?
    @State private var showAll = false
    @State private var logged = 0

    /// How far ahead Coming up looks.
    static let daysAhead = 7

    private var upcoming: [Recurring] {
        let cal = Calendar.current
        let limit = cal.date(byAdding: .day, value: Self.daysAhead, to: cal.startOfDay(for: .now)) ?? .now
        return rules
            .filter { !$0.isPaused && $0.hasAccounts && $0.nextDue < limit }
            .sorted { $0.nextDue < $1.nextDue }
    }

    var body: some View {
        let p = Palette.of(scheme)
        let list = upcoming
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    SectionLabel("Coming up")
                    Spacer()
                    Button("Recurring") { showAll = true }
                        .buttonStyle(.plain)
                        .font(.outfit(13, .medium))
                }
                .padding(.horizontal, 4)

                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.persistentModelID) { i, r in
                        if i > 0 { Rectangle().fill(scheme == .dark ? p.chip : p.bg).frame(height: 1) }
                        row(r, first: i == 0, p)
                    }
                }
                .background(p.card, in: .rect(cornerRadius: 18))
                .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.05), radius: 9, y: 6)
            }
            .padding(.horizontal, 16)
            .sensoryFeedback(.success, trigger: logged)
            .sheet(item: $editing) { RecurringEditSheet(rule: $0) }
            #if os(iOS)
            .sheet(item: $logging) { EntryView(recurring: $0) }
            .sheet(isPresented: $showAll) { RecurringListView() }
            #else
            .sheet(item: $logging) { EntryView(recurring: $0).frame(minWidth: 420, minHeight: 760) }
            .sheet(isPresented: $showAll) { RecurringListView().frame(minWidth: 420, minHeight: 760) }
            #endif
        }
    }

    private func row(_ r: Recurring, first: Bool, _ p: Palette) -> some View {
        let count = r.dueCount()
        let when = Self.dayLabel(r.nextDue)
        let sub = (count > 1 ? "\(count) due · " : "") + "\(when) · \(r.mainAccountName)"
        return HStack(spacing: 12) {
            Button { logging = r } label: {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 11)
                        .fill(Color(hex: r.colorAccount?.colorHex ?? "#3F3F46"))
                        .frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(r.title).font(.outfit(15, .semibold)).lineLimit(1)
                        Text(sub).font(.outfit(12)).foregroundStyle(p.muted).lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    Text(Self.amount(r))
                        .privateAmount()
                        .font(.barlow(19))
                        .monospacedDigit()
                        .lineLimit(1)
                        .foregroundStyle(r.kind == .transfer ? p.muted : p.fg)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Open to change before logging")

            Button {
                withAnimation(.easeOut(duration: 0.2)) {
                    context.insert(r.makeEntry())
                    r.advance()
                }
                try? context.save()
                logged += 1
            } label: {
                Text("Log")
                    .font(.outfit(12, .semibold)).tracking(1.2).textCase(.uppercase)
                    .foregroundStyle(first ? p.bg : p.fg)
                    .padding(.horizontal, 14).frame(height: 36)
                    .background(first ? p.fg : p.chip, in: .rect(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Log \(r.title), \(Money.peso(r.amountCentavos))")
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(height: 58)
        .contextMenu {
            Button {
                withAnimation(.easeOut(duration: 0.2)) { r.advance() }
                try? context.save()
            } label: {
                Label("Skip this one", systemImage: "forward")
            }
            Button { editing = r } label: { Label("Edit recurring", systemImage: "pencil") }
        }
    }

    /// Expenses negative, income signed positive, transfers plain, like Home's entry rows.
    static func amount(_ r: Recurring) -> String {
        switch r.kind {
        case .expense: Money.peso(r.amountCentavos)
        case .income: Money.peso(r.amountCentavos, signed: true)
        case .transfer: Money.peso(r.amountCentavos)
        }
    }

    /// "Today", "Tomorrow", "Yesterday", or "Dec 1".
    static func dayLabel(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Today" }
        if cal.isDateInTomorrow(date) { return "Tomorrow" }
        if cal.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }
}
