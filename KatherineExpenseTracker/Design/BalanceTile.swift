import SwiftUI

/// Account tile for Home: name top-left, "Credit •• 3456" under it, balance bottom-right.
struct BalanceTile: View {
    let account: Account

    var body: some View {
        let sub = account.isLoan ? account.loanStatus : [account.kind == .credit ? "Credit" : nil,
                   account.last4.isEmpty ? nil : "•• \(account.last4)"]
            .compactMap { $0 }.joined(separator: " ")
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 22)
                .fill(Color(hex: account.colorHex))
                .overlay(
                    LinearGradient(colors: [.white.opacity(0.16), .clear], startPoint: .topLeading, endPoint: .center)
                        .clipShape(.rect(cornerRadius: 22))
                )
                .overlay(RoundedRectangle(cornerRadius: 22)
                    .strokeBorder(Color.black.opacity(Color.isLight(hex: account.colorHex) ? 0.12 : 0.06), lineWidth: 1))
            VStack(alignment: .leading, spacing: 1) {
                Text(account.name)
                    .font(.outfit(13, .semibold))
                    .lineLimit(1)
                if !sub.isEmpty {
                    Text(sub)
                        .font(.barlow(13))
                        .opacity(0.75)
                }
            }
            .padding(.top, 10)
            .padding(.horizontal, 11)
            Text(Money.short(account.balanceCentavos))
                .privateAmount()
                .font(.barlow(19))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(.trailing, 11)
                .padding(.bottom, 8)
        }
        .foregroundStyle(Color.tileText(hex: account.colorHex))
        .shadow(color: .black.opacity(Color.isLight(hex: account.colorHex) ? 0 : 0.22), radius: 1, y: 1)
        .frame(width: 88, height: 80)
        .scaleEffect(0.95)
        .dynamicTypeSize(...DynamicTypeSize.compactMaximum)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
    }

    /// "BPI, credit card ending in 3456, owes 12,400 Philippine pesos".
    private var spokenLabel: String {
        let a = account, b = a.balanceCentavos
        if a.isLoan { return "\(a.name) loan, \(a.loanStatus.lowercased()) \(Money.spoken(abs(b)))" }
        let credit = a.kind == .credit
        let kind = [credit ? "credit card" : nil, a.last4.isEmpty ? nil : "ending in \(a.last4)"]
            .compactMap { $0 }.joined(separator: " ")
        let amount = credit && b < 0 ? "owes \(Money.spoken(-b))" : "balance \(Money.spoken(b))"
        return ([a.name, kind.isEmpty ? nil : kind, amount] as [String?]).compactMap { $0 }.joined(separator: ", ")
    }
}
