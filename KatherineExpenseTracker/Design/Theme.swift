import SwiftUI

/// Tailwind mauve palette (a gray with a soft purple tint), light and dark.
struct Palette {
    let bg: Color
    let card: Color
    let fg: Color
    let muted: Color
    let chip: Color
    let line: Color

    static func of(_ scheme: ColorScheme) -> Palette {
        scheme == .dark
            // mauve-950 bg, -900 card, -50 text, -400 muted, -800 chip, -700 line
            ? Palette(bg: Color(hex: "#0C090C"), card: Color(hex: "#1D161E"), fg: Color(hex: "#FAFAFA"),
                      muted: Color(hex: "#A89EA9"), chip: Color(hex: "#2A212C"), line: Color(hex: "#463947"))
            // mauve-100 bg, white card, -950 text, -500 muted, -200 chip, -300 line
            : Palette(bg: Color(hex: "#F3F1F3"), card: Color(hex: "#FFFFFF"), fg: Color(hex: "#0C090C"),
                      muted: Color(hex: "#79697B"), chip: Color(hex: "#E7E4E7"), line: Color(hex: "#D7D0D7"))
    }
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        let v = UInt64(s, radix: 16) ?? 0x3F3F46
        self.init(.sRGB,
                  red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255,
                  opacity: 1)
    }

    /// True for pale tile colors (white, silver, gold) that need dark text instead of white.
    static func isLight(hex: String) -> Bool {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        let v = UInt64(s, radix: 16) ?? 0
        let r = Double((v >> 16) & 0xFF) / 255, g = Double((v >> 8) & 0xFF) / 255, b = Double(v & 0xFF) / 255
        return 0.299 * r + 0.587 * g + 0.114 * b > 0.66
    }

    /// Text color for a tile of this color: near-black on pale tiles, white otherwise.
    static func tileText(hex: String) -> Color {
        isLight(hex: hex) ? Color(hex: "#1C1917") : .white
    }
}

extension Font {
    /// Outfit for all text. One variable font file, so any weight works.
    /// Scales with Dynamic Type (Settings > Accessibility > Larger Text), following the text style nearest its size.
    static func outfit(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        bundled("Outfit", size: size).weight(weight)
    }

    /// Barlow Condensed for all numbers. Bundled in Medium, SemiBold and Bold.
    /// Scales with Dynamic Type like `outfit`, except display numbers (40pt and up), which already fill their space.
    static func barlow(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        let name: String
        switch weight {
        case .bold, .heavy, .black: name = "BarlowCondensed-Bold"
        case .semibold: name = "BarlowCondensed-SemiBold"
        default: name = "BarlowCondensed-Medium"
        }
        return bundled(name, size: size)
    }

    /// A bundled font that grows with Dynamic Type at the rate of the system text style closest to `size`.
    /// Sizes of 40pt and up stay fixed: they are hero amounts sized to fit their card.
    private static func bundled(_ name: String, size: CGFloat) -> Font {
        guard let style = textStyle(near: size) else { return .custom(name, fixedSize: size) }
        return .custom(name, size: size, relativeTo: style)
    }

    private static func textStyle(near size: CGFloat) -> Font.TextStyle? {
        switch size {
        case ..<11.5: .caption2
        case ..<12.5: .caption
        case ..<14: .footnote
        case ..<16: .subheadline
        case ..<18.5: .body
        case ..<21: .title3
        case ..<25: .title2
        case ..<31: .title
        case ..<40: .largeTitle
        default: nil
        }
    }

    /// Unbounded ExtraBold, only for the KUARTA wordmark.
    static func unbounded(_ size: CGFloat) -> Font {
        .custom("Unbounded-ExtraBold", size: size)
    }
}

extension DynamicTypeSize {
    /// The largest text size the app's layouts are built for. Bigger accessibility sizes are capped here
    /// so fixed-height rows and buttons keep their shape.
    static let appMaximum: DynamicTypeSize = .xxxLarge
    /// The cap for fixed-size pieces: the 88 by 80 account tiles and the spreadsheet rows.
    static let compactMaximum: DynamicTypeSize = .xLarge
}

/// The app's name as a logo: KUARTA in Unbounded ExtraBold, all caps.
struct Wordmark: View {
    var size: CGFloat = 32

    var body: some View {
        Text("KUARTA")
            .font(.unbounded(size))
            .tracking(size * 0.02)
            .accessibilityLabel("Kuarta")
            .accessibilityAddTraits(.isHeader)
    }
}

/// The small uppercase, tracked label used above every section.
struct SectionLabel: View {
    let text: String
    @Environment(\.colorScheme) private var scheme

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.outfit(11, .semibold))
            .tracking(1.8)
            .foregroundStyle(Palette.of(scheme).muted)
    }
}

/// Full-width dark (light in dark mode) button, like Save & new.
struct PrimaryButton: View {
    let title: String
    var enabled = true
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let p = Palette.of(scheme)
        Button(action: action) {
            Text(title.uppercased())
                .font(.outfit(13, .semibold))
                .tracking(2)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .foregroundStyle(p.bg)
                .background(p.fg, in: .rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
    }
}

extension View {
    /// Decimal pad on iPhone; ignored on Mac.
    func decimalPad() -> some View {
        #if os(iOS)
        return self.keyboardType(.decimalPad)
        #else
        return self
        #endif
    }

    /// Number pad on iPhone; ignored on Mac.
    func numberPad() -> some View {
        #if os(iOS)
        return self.keyboardType(.numberPad)
        #else
        return self
        #endif
    }
}
