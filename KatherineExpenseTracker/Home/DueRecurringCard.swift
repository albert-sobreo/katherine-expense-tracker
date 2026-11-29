import SwiftUI
import SwiftData

/// Home's "Due" list: recurring entries whose date has come. Nothing is logged on its own:
/// Log saves it as set up, Skip passes this date, and tapping the row opens it to change the amount first.
struct DueRecurringCard: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.modelContext) private var context
    @Query(sort: \Recurring.createdAt) private var rules: [Recurring]
    @State private var logging: Recurring?
    @State private var logged = 0

    private var due: [Recurring] {
        rules.filter { $0.isDue() }.sorted { $0.nextDue < $1.nextDue }
    }

    var body: some View {
        let p = Palette.of(scheme)
        let list = due
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    SectionLabel("Due")
                    Spacer()
                    Text(list.count == 1 ? "1 to confirm" : "\(list.count) to confirm")
                        .font(.outfit(12, .medium))
                        .foregroundStyle(p.muted)
                }
                .padding(.horizontal, 4)

                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.persistentModelID) { i, r in
                        if i > 0 { Rectangle().fill(scheme == .dark ? p.chip : p.bg).frame(height: 1) }
                        row(r, p)
                    }
                }
                .background(p.card, in: .rect(cornerRadius: 18))
                .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.05), radius: 9, y: 6)
            }
            .padding(.horizontal, 16)
            .sensoryFeedback(.success, trigger: logged)
            #if os(iOS)
            .sheet(item: $logging) { EntryView(recurring: $0) }
            #else
            .sheet(item: $logging) { EntryView(recurring: $0).frame(minWidth: 420, minHeight: 760) }
            #endif
        }
    }

    private func row(_ r: Recurring, _ p: Palette) -> some View {
        let count = r.dueCount()
        let when = Self.dueLabel(r.nextDue)
        let sub = count > 1 ? "\(when) · \(count) due" : when
        return HStack(spacing: 12) {
            Button { logging = r } label: {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 11)
                        .fill(Color(hex: r.colorAccount?.colorHex ?? "#3F3F46"))
                        .frame(width: 34, height: 34)
                        .overlay {
                            Image(systemName: "repeat")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Color.tileText(hex: r.colorAccount?.colorHex ?? "#3F3F46"))
                        }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(r.title).font(.outfit(15, .semibold)).lineLimit(1)
                        Text(sub).font(.outfit(12)).foregroundStyle(p.muted).lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    Text(amount(r))
                        .font(.barlow(20))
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
                withAnimation(.easeOut(duration: 0.2)) { r.advance() }
                try? context.save()
            } label: {
                Text("Skip")
                    .font(.outfit(13, .semibold))
                    .foregroundStyle(p.muted)
                    .padding(.horizontal, 10).frame(height: 34)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Skip \(r.title) for \(r.nextDue.formatted(date: .abbreviated, time: .omitted))")

            Button {
                withAnimation(.easeOut(duration: 0.2)) {
                    context.insert(r.makeEntry())
                    r.advance()
                }
                try? context.save()
                logged += 1
            } label: {
                Text("Log")
                    .font(.outfit(13, .semibold))
                    .foregroundStyle(p.bg)
                    .padding(.horizontal, 14).frame(height: 34)
                    .background(p.fg, in: .capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Log \(r.title), \(Money.peso(r.amountCentavos))")
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .frame(height: 62)
    }

    private func amount(_ r: Recurring) -> String {
        switch r.kind {
        case .expense: Money.peso(-r.amountCentavos)
        case .income: Money.peso(r.amountCentavos, signed: true)
        case .transfer: Money.peso(r.amountCentavos)
        }
    }

    /// "Due today", "Due yesterday", or "Due Nov 15".
    static func dueLabel(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Due today" }
        if cal.isDateInYesterday(date) { return "Due yesterday" }
        if cal.isDateInTomorrow(date) { return "Due tomorrow" }
        return "Due \(date.formatted(.dateTime.month(.abbreviated).day()))"
    }
}
