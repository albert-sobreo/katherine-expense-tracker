import SwiftUI
import TipKit

/// One-time tips, shown the first time you reach a feature and never again once closed.
/// TipKit keeps track of what's been shown. At most one new tip a day, so they never pile up.
/// Settings > Help > Show tips again brings them all back on the next launch (see `KuartaTips.configure`).
enum KuartaTips {
    /// Set by Show tips again. TipKit can only be reset before it starts, so this waits for the next launch.
    static let resetKey = "resetTipsOnLaunch"

    /// Call once at launch.
    static func configure() {
        if UserDefaults.standard.bool(forKey: resetKey) {
            try? Tips.resetDatastore()
            UserDefaults.standard.set(false, forKey: resetKey)
        }
        try? Tips.configure([.displayFrequency(.daily)])
    }
}

/// Home's New entry button, after a few entries: long-press repeats a recent one.
struct RepeatEntryTip: Tip {
    /// How many entries there are. Home keeps it current; other tips' rules use it too.
    @Parameter static var entryCount: Int = 0

    var title: Text { Text("Repeat a recent entry").font(.outfit(15, .semibold)) }
    var message: Text? { Text("Touch and hold New entry to log one of your last five again, dated today.").font(.outfit(13)) }
    var image: Image? { Image(systemName: "arrow.counterclockwise") }
    var rules: [Rule] { [#Rule(Self.$entryCount) { $0 >= 3 }] }
}

/// Home's totals, once there's something to see.
struct MonthSwipeTip: Tip {
    var title: Text { Text("Other months").font(.outfit(15, .semibold)) }
    var message: Text? { Text("Swipe the totals sideways to change month. Tap Net balance to see just this month's balance.").font(.outfit(13)) }
    var image: Image? { Image(systemName: "hand.draw") }
    var rules: [Rule] { [#Rule(RepeatEntryTip.$entryCount) { $0 >= 1 }] }
}

/// Home's Balances row.
struct BalancesTip: Tip {
    var title: Text { Text("Account history").font(.outfit(15, .semibold)) }
    var message: Text? { Text("Tap an account to see its transactions. Tap Balances to add or edit accounts.").font(.outfit(13)) }
    var image: Image? { Image(systemName: "creditcard") }
    var rules: [Rule] { [#Rule(RepeatEntryTip.$entryCount) { $0 >= 1 }] }
}

/// The entry screen, the first time you pick Transfer.
struct TransferTip: Tip {
    var title: Text { Text("Transfers aren't spending").font(.outfit(15, .semibold)) }
    var message: Text? {
        Text("Moving money between accounts never counts as income or expense. Sending to someone else's account? Turn on This is a loan to keep track of who owes whom.")
            .font(.outfit(13))
    }
    var image: Image? { Image(systemName: "arrow.left.arrow.right") }
}

/// The entry screen's Note, Receipt and Repeat tiles, after a couple of entries.
struct ExtrasTip: Tip {
    var title: Text { Text("Notes, receipts and repeats").font(.outfit(15, .semibold)) }
    var message: Text? { Text("Add a note or a photo of the receipt, or make an entry repeat, like rent or salary.").font(.outfit(13)) }
    var image: Image? { Image(systemName: "paperclip") }
    var rules: [Rule] { [#Rule(RepeatEntryTip.$entryCount) { $0 >= 2 }] }
}

/// The account form, the first time you pick Credit.
struct CreditCardTip: Tip {
    var title: Text { Text("How cards work here").font(.outfit(15, .semibold)) }
    var message: Text? {
        Text("A card purchase counts as spending on the day you buy. Paying the bill later is a Transfer from your bank to the card, so nothing counts twice.")
            .font(.outfit(13))
    }
    var image: Image? { Image(systemName: "creditcard") }
}

/// Inline tips styled like the app's cards.
struct AppTipView<T: Tip>: View {
    let tip: T
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let p = Palette.of(scheme)
        TipView(tip)
            .tipBackground(p.card)
            .tint(p.fg)
            .foregroundStyle(p.fg)
    }
}
