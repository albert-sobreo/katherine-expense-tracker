import Foundation
import Observation

/// A currency the app can show amounts in. Amounts are always stored as Int hundredths
/// ("centavos" in the code), whatever the currency; this only changes how they look.
struct Currency: Identifiable, Hashable {
    /// ISO 4217 code, like "PHP".
    let code: String
    /// What sits before the number: "₱", "$", "kr".
    let symbol: String
    /// Digits after the decimal point people use day to day: 2 for most, 0 for yen or won.
    let decimals: Int
    /// The word for one unit, for the welcome page ("Every dollar, one row."). Nil uses a neutral line.
    let word: String?

    var id: String { code }

    /// "Philippine Peso", always in English like the rest of the app.
    var name: String {
        Locale(identifier: "en_US").localizedString(forCurrencyCode: code) ?? code
    }

    static let php = Currency(code: "PHP", symbol: "₱", decimals: 2, word: "peso")

    /// The currencies offered in Settings. Only ones with 0 or 2 decimals, since amounts are stored in hundredths.
    static let all: [Currency] = [
        php,
        Currency(code: "USD", symbol: "$", decimals: 2, word: "dollar"),
        Currency(code: "EUR", symbol: "€", decimals: 2, word: "euro"),
        Currency(code: "GBP", symbol: "£", decimals: 2, word: "pound"),
        Currency(code: "JPY", symbol: "¥", decimals: 0, word: "yen"),
        Currency(code: "CAD", symbol: "$", decimals: 2, word: "dollar"),
        Currency(code: "AUD", symbol: "$", decimals: 2, word: "dollar"),
        Currency(code: "NZD", symbol: "$", decimals: 2, word: "dollar"),
        Currency(code: "SGD", symbol: "$", decimals: 2, word: "dollar"),
        Currency(code: "HKD", symbol: "$", decimals: 2, word: "dollar"),
        Currency(code: "TWD", symbol: "$", decimals: 0, word: "dollar"),
        Currency(code: "CNY", symbol: "¥", decimals: 2, word: "yuan"),
        Currency(code: "KRW", symbol: "₩", decimals: 0, word: "won"),
        Currency(code: "INR", symbol: "₹", decimals: 2, word: "rupee"),
        Currency(code: "IDR", symbol: "Rp", decimals: 0, word: "rupiah"),
        Currency(code: "MYR", symbol: "RM", decimals: 2, word: "ringgit"),
        Currency(code: "THB", symbol: "฿", decimals: 2, word: "baht"),
        Currency(code: "VND", symbol: "₫", decimals: 0, word: "dong"),
        Currency(code: "PKR", symbol: "Rs", decimals: 0, word: "rupee"),
        Currency(code: "BDT", symbol: "৳", decimals: 2, word: "taka"),
        Currency(code: "AED", symbol: "AED", decimals: 2, word: "dirham"),
        Currency(code: "SAR", symbol: "SAR", decimals: 2, word: "riyal"),
        Currency(code: "QAR", symbol: "QAR", decimals: 2, word: "riyal"),
        Currency(code: "ILS", symbol: "₪", decimals: 2, word: "shekel"),
        Currency(code: "TRY", symbol: "₺", decimals: 2, word: "lira"),
        Currency(code: "CHF", symbol: "CHF", decimals: 2, word: "franc"),
        Currency(code: "SEK", symbol: "kr", decimals: 2, word: "krona"),
        Currency(code: "NOK", symbol: "kr", decimals: 2, word: "krone"),
        Currency(code: "DKK", symbol: "kr", decimals: 2, word: "krone"),
        Currency(code: "PLN", symbol: "zł", decimals: 2, word: "złoty"),
        Currency(code: "CZK", symbol: "Kč", decimals: 2, word: "koruna"),
        Currency(code: "HUF", symbol: "Ft", decimals: 0, word: "forint"),
        Currency(code: "BRL", symbol: "R$", decimals: 2, word: "real"),
        Currency(code: "MXN", symbol: "$", decimals: 2, word: "peso"),
        Currency(code: "ZAR", symbol: "R", decimals: 2, word: "rand"),
        Currency(code: "NGN", symbol: "₦", decimals: 2, word: "naira"),
        Currency(code: "KES", symbol: "KSh", decimals: 2, word: "shilling"),
    ]

    static func with(code: String) -> Currency? {
        all.first { $0.code == code.uppercased() }
    }

    /// The app-wide currency. Reading it inside a view's body makes the view redraw when it changes.
    static var current: Currency { CurrencySetting.shared.currency }
}

/// The one currency the whole app uses, picked in Settings. Stored on this device.
@Observable final class CurrencySetting {
    static let shared = CurrencySetting()
    static let key = "currencyCode"

    var code: String {
        didSet { UserDefaults.standard.set(code, forKey: Self.key) }
    }

    var currency: Currency { Currency.with(code: code) ?? .php }

    private init() {
        let defaults = UserDefaults.standard
        if let saved = defaults.string(forKey: Self.key), Currency.with(code: saved) != nil {
            code = saved
        } else {
            // Anyone who used the app before currencies existed was using pesos.
            // A new install starts with the device's currency when it's one we offer.
            let existing = defaults.bool(forKey: "didFinishOnboarding")
            let device = Locale.current.currency?.identifier ?? ""
            code = existing ? "PHP" : (Currency.with(code: device)?.code ?? "USD")
            defaults.set(code, forKey: Self.key)
        }
    }
}

/// Typing amounts with the device's own decimal key: "1,250.50" in the Philippines, "1.250,50" in Germany.
enum AmountText {
    static var decimalSeparator: Character { Locale.current.decimalSeparator?.first ?? "." }
    static var groupingSeparator: String {
        let g = Locale.current.groupingSeparator ?? ","
        return g.first == decimalSeparator ? "," : g
    }

    /// Hundredths from what was typed, or nil when it isn't a number.
    static func centavos(_ text: String) -> Int? {
        var plain = ""
        for ch in text {
            if ch.isASCII, ch.isNumber { plain.append(ch) }
            else if ch == decimalSeparator { plain.append(".") }
        }
        guard let d = Double(plain) else { return nil }
        return Int((d * 100).rounded())
    }

    /// "1250" or "1250.5" (with the device's decimal mark) for a text field, no grouping.
    static func editable(_ centavos: Int) -> String {
        let c = abs(centavos)
        guard c % 100 != 0 else { return String(c / 100) }
        let cents = String(format: "%02d", c % 100)
        return String(c / 100) + String(decimalSeparator) + cents
    }
}
