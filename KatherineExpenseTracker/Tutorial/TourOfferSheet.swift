import SwiftUI

/// Asked once on Home after onboarding: start the tour now, or later from Settings.
struct TourOfferSheet: View {
    /// Called with true for Start tour, false for Not now.
    var onChoice: (Bool) -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let p = Palette.of(scheme)
        VStack(spacing: 0) {
            Image(systemName: "hand.tap")
                .font(.system(size: 26, weight: .medium))
                .frame(width: 64, height: 64)
                .background(p.chip, in: .circle)
                .padding(.top, 28)
                .accessibilityHidden(true)
            Text("Take a quick tour?")
                .font(.outfit(24, .bold))
                .padding(.top, 16)
            Text("Log your first entry with a guide, then see where everything is. It takes about a minute.")
                .font(.outfit(15))
                .foregroundStyle(p.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 24)
                .padding(.top, 8)
            Spacer(minLength: 20)
            PrimaryButton(title: "Start tour") { onChoice(true) }
                .padding(.horizontal, 16)
            Button { onChoice(false) } label: {
                Text("Not now")
                    .font(.outfit(15, .semibold))
                    .foregroundStyle(p.muted)
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            Text("You can take it any time from Settings.")
                .font(.outfit(12))
                .foregroundStyle(p.muted)
                .padding(.bottom, 12)
        }
        .foregroundStyle(p.fg)
        .frame(maxWidth: .infinity)
        .background(p.bg)
        .presentationDetents([.height(400)])
        .presentationDragIndicator(.visible)
    }
}

#Preview {
    Color.gray.sheet(isPresented: .constant(true)) { TourOfferSheet { _ in } }
}
