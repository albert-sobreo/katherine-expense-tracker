import SwiftUI

/// Pick the one currency the whole app shows. Only the sign and decimals change; amounts stay as typed,
/// nothing is converted.
struct CurrencySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var search = ""
    private let setting = CurrencySetting.shared

    private var shown: [Currency] {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return Currency.all }
        return Currency.all.filter {
            $0.code.localizedCaseInsensitiveContains(q) || $0.name.localizedCaseInsensitiveContains(q) || $0.symbol == q
        }
    }

    var body: some View {
        let p = Palette.of(scheme)
        VStack(spacing: 0) {
            HStack {
                Text("Currency").font(.outfit(20, .semibold))
                Spacer()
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
            .padding(.top, 24)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(p.muted)
                TextField("Search", text: $search)
                    .font(.outfit(15))
                    .autocorrectionDisabled()
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(p.card, in: .rect(cornerRadius: 14))
            .padding(.horizontal, 16)
            .padding(.top, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Changes the sign on every amount. Amounts you've logged keep their numbers; nothing is converted.")
                        .font(.outfit(14)).foregroundStyle(p.muted)
                        .padding(.horizontal, 4)
                    VStack(spacing: 0) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { i, c in
                            if i > 0 { Rectangle().fill(p.chip).frame(height: 1).padding(.leading, 62) }
                            row(c, p)
                        }
                    }
                    .background(p.card, in: .rect(cornerRadius: 18))
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
        .foregroundStyle(p.fg)
        .background(p.bg)
        .presentationDragIndicator(.visible)
    }

    private func row(_ c: Currency, _ p: Palette) -> some View {
        let on = setting.code == c.code
        return Button {
            setting.code = c.code
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Text(c.symbol)
                    .font(.barlow(c.symbol.count > 2 ? 13 : 18, .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(width: 36, height: 36)
                    .background(p.chip, in: .rect(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 1) {
                    Text(c.name).font(.outfit(15, .semibold)).lineLimit(1)
                    Text(c.code).font(.barlow(14)).foregroundStyle(p.muted)
                }
                Spacer()
                if on {
                    Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold))
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 56)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
