import SwiftUI

extension EnvironmentValues {
    /// True on Home when Settings > Privacy > Hide amounts on Home is on.
    @Entry var hidesAmounts = false
}

/// Blanks out a peso amount (a soft bar the shape of the text) when amounts are hidden.
private struct PrivateAmount: ViewModifier {
    @Environment(\.hidesAmounts) private var hides

    func body(content: Content) -> some View {
        content
            .redacted(reason: hides ? .placeholder : [])
            .accessibilityHidden(hides)
    }
}

extension View {
    func privateAmount() -> some View { modifier(PrivateAmount()) }
}
