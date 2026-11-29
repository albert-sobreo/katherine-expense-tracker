import SwiftUI
import SwiftData

/// Lays children out in rows, wrapping to the next row when one is full. For the category chips in Settings.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for i in row.indices {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row { var indices: [Int] = []; var y: CGFloat = 0; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            var row = rows[rows.count - 1]
            if !row.indices.isEmpty && row.width + spacing + size.width > width {
                let y = row.y + row.height + spacing
                rows.append(Row(y: y))
                row = rows[rows.count - 1]
            }
            row.width += (row.indices.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.indices.append(i)
            rows[rows.count - 1] = row
        }
        return rows.filter { !$0.indices.isEmpty }
    }
}

/// Settings' Categories cards (one for spending, one for income): each category as a chip with its color dot,
/// and a dashed "+ Add" chip.
/// Tapping a chip edits it.
struct CategoryChips: View {
    let categories: [SpendCategory]
    var onEdit: (SpendCategory) -> Void
    var onAdd: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let p = Palette.of(scheme)
        FlowLayout(spacing: 8) {
            ForEach(categories) { c in
                Button { onEdit(c) } label: {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 3).fill(Color(hex: c.colorHex)).frame(width: 10, height: 10)
                        Text(c.name).font(.outfit(13, .medium)).lineLimit(1)
                    }
                    .padding(.horizontal, 11)
                    .frame(height: 32)
                    .background(scheme == .dark ? p.chip : p.bg, in: .capsule)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Edit")
            }
            Button(action: onAdd) {
                Text("+ Add").font(.outfit(13, .medium))
                    .padding(.horizontal, 11)
                    .frame(height: 32)
                    .overlay(Capsule().strokeBorder(p.muted, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add category")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(p.card, in: .rect(cornerRadius: 18))
    }
}

/// Add or edit one category: name, icon and color.
struct CategoryForm: View {
    /// Nil adds a new category.
    var editing: SpendCategory? = nil
    /// For a new one: start as an income category.
    var income = false

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @State private var name = ""
    @State private var symbol = "tag"
    @State private var colorHex = Categories.colors[0]
    @State private var isIncome = false
    @State private var askDiscard = false
    @State private var confirmDelete = false
    @State private var baseline = ""

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }
    private var fingerprint: String { [trimmed, symbol, colorHex, String(isIncome)].joined(separator: "|") }
    private var dirty: Bool { fingerprint != baseline }

    var body: some View {
        let p = Palette.of(scheme)
        VStack(spacing: 0) {
            HStack {
                Button("Cancel") { if dirty { askDiscard = true } else { dismiss() } }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.plain)
                    .font(.outfit(15, .semibold))
                    .padding(.horizontal, 14).frame(height: 34)
                    .background(p.chip, in: .capsule)
                Spacer()
                Text(editing == nil ? "New category" : "Edit category").font(.outfit(17, .bold))
                Spacer()
                Button(editing == nil ? "Add" : "Save", action: save)
                    .buttonStyle(.plain)
                    .font(.outfit(15, .bold))
                    .foregroundStyle(p.bg)
                    .padding(.horizontal, 14).frame(height: 34)
                    .background(p.fg, in: .capsule)
                    .disabled(trimmed.isEmpty)
                    .opacity(trimmed.isEmpty ? 0.35 : 1)
            }
            .padding(.horizontal, 16)
            .padding(.top, 20)
            .padding(.bottom, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Preview, as the chip looks on the entry screen.
                    HStack(spacing: 6) {
                        Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
                        Text(trimmed.isEmpty ? "Category" : trimmed).font(.outfit(14, .medium)).lineLimit(1)
                    }
                    .padding(.horizontal, 13).frame(height: 36)
                    .foregroundStyle(.white)
                    .background(Color(hex: colorHex), in: .capsule)
                    .frame(maxWidth: .infinity)

                    kindSwitch(p)

                    HStack {
                        Text("Name").font(.outfit(15, .medium))
                        TextField(isIncome ? "e.g. Rental income" : "e.g. Pets", text: $name)
                            .font(.outfit(15, .semibold))
                            .multilineTextAlignment(.trailing)
                            .submitLabel(.done)
                    }
                    .padding(.horizontal, 16).frame(minHeight: 52)
                    .background(p.card, in: .rect(cornerRadius: 16))

                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel("Icon").padding(.horizontal, 4)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 6) {
                            ForEach(Categories.symbols, id: \.self) { s in
                                let on = s == symbol
                                Button { symbol = s } label: {
                                    Image(systemName: s)
                                        .font(.system(size: 17, weight: .medium))
                                        .frame(maxWidth: .infinity).frame(height: 44)
                                        .foregroundStyle(on ? p.bg : p.fg)
                                        .background(on ? p.fg : p.chip, in: .rect(cornerRadius: 12))
                                        .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(s)
                                .accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                        .padding(10)
                        .background(p.card, in: .rect(cornerRadius: 18))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel("Color").padding(.horizontal, 4)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 8), spacing: 10) {
                            ForEach(Categories.colors, id: \.self) { hex in
                                let on = hex == colorHex
                                Button { colorHex = hex } label: {
                                    Circle().fill(Color(hex: hex))
                                        .frame(width: 30, height: 30)
                                        .padding(3)
                                        .overlay(Circle().strokeBorder(on ? p.fg : .clear, lineWidth: 2))
                                        .frame(maxWidth: .infinity).frame(height: 44)
                                        .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Color \(hex)")
                                .accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                        .padding(10)
                        .background(p.card, in: .rect(cornerRadius: 18))
                    }

                    if editing != nil {
                        Button { confirmDelete = true } label: {
                            Text("Delete category")
                                .font(.outfit(15, .semibold))
                                .foregroundStyle(Color(hex: "#DC2626"))
                                .frame(maxWidth: .infinity).frame(height: 52)
                                .background(p.card, in: .rect(cornerRadius: 16))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
        }
        .foregroundStyle(p.fg)
        .background(p.bg)
        .presentationDragIndicator(.visible)
        .onAppear {
            if let editing {
                name = editing.name
                symbol = editing.symbol
                colorHex = editing.colorHex
                isIncome = editing.isIncome
            } else {
                isIncome = income
            }
            baseline = fingerprint
        }
        .discardGuard(dirty: dirty, asking: $askDiscard) { dismiss() }
        .confirmationDialog("Delete \(editing?.name ?? "this category")?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let editing { Categories.delete(editing, in: context) }
                dismiss()
            }
        } message: {
            Text("Expenses in it are kept, with no category.")
        }
    }

    /// Spending (shows on Expense entries) or Income (shows on Income entries).
    private func kindSwitch(_ p: Palette) -> some View {
        HStack(spacing: 4) {
            ForEach([false, true], id: \.self) { income in
                let on = isIncome == income
                Button { withAnimation(.easeOut(duration: 0.15)) { isIncome = income } } label: {
                    Text(income ? "Income" : "Spending")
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
        }
        .padding(4)
        .background(p.chip, in: .rect(cornerRadius: 16))
    }

    private func save() {
        guard !trimmed.isEmpty else { return }
        if let editing {
            editing.name = trimmed
            editing.symbol = symbol
            editing.colorHex = colorHex
            editing.isIncome = isIncome
        } else {
            context.insert(SpendCategory(name: trimmed, symbol: symbol, colorHex: colorHex,
                                         sortOrder: (categories.map(\.sortOrder).max() ?? 0) + 1, isIncome: isIncome))
        }
        try? context.save()
        dismiss()
    }
}

/// Settings > Categories > Edit: spending and income lists. Hold and drag to reorder (the order chips show on the entry screen), swipe to delete,
/// tap to edit.
struct CategoriesSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @State private var editing: SpendCategory?
    @State private var adding = false

    var body: some View {
        let p = Palette.of(scheme)
        VStack(spacing: 0) {
            HStack {
                Button("Add") { adding = true }
                    .buttonStyle(.plain)
                    .font(.outfit(15, .semibold))
                    .padding(.horizontal, 14).frame(height: 34)
                    .background(p.chip, in: .capsule)
                Spacer()
                Text("Categories").font(.outfit(17, .bold))
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.plain)
                    .font(.outfit(15, .bold))
                    .foregroundStyle(p.bg)
                    .padding(.horizontal, 14).frame(height: 34)
                    .background(p.fg, in: .capsule)
            }
            .padding(.horizontal, 16)
            .padding(.top, 20)
            .padding(.bottom, 8)

            List {
                Section("Spending") { rows(spending) }
                Section("Income") { rows(income) }
            }
            .scrollContentBackground(.hidden)

            Text("Hold and drag to reorder. Swipe to delete; its entries are kept, with no category.")
                .font(.outfit(12))
                .foregroundStyle(p.muted)
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
        }
        .foregroundStyle(p.fg)
        .background(p.bg)
        .presentationDragIndicator(.visible)
        .sheet(item: $editing) { CategoryForm(editing: $0) }
        .sheet(isPresented: $adding) { CategoryForm() }
    }

    private var spending: [SpendCategory] { categories.filter { !$0.isIncome } }
    private var income: [SpendCategory] { categories.filter(\.isIncome) }

    private func rows(_ list: [SpendCategory]) -> some View {
        let p = Palette.of(scheme)
        return ForEach(list) { c in
            Button { editing = c } label: {
                HStack(spacing: 12) {
                    Image(systemName: c.symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Color(hex: c.colorHex), in: .rect(cornerRadius: 9))
                    Text(c.name).font(.outfit(15, .semibold))
                    Spacer()
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .listRowBackground(p.card)
        }
        .onMove { move(list, from: $0, to: $1) }
        .onDelete { offsets in
            for i in offsets { Categories.delete(list[i], in: context) }
        }
    }

    /// Reorders within one list (spending or income); the other list keeps its order.
    private func move(_ section: [SpendCategory], from source: IndexSet, to destination: Int) {
        var list = section
        list.move(fromOffsets: source, toOffset: destination)
        let others = categories.filter { c in !section.contains { $0.persistentModelID == c.persistentModelID } }
        for (i, c) in (others + list).enumerated() where c.sortOrder != i { c.sortOrder = i }
        try? context.save()
    }
}
