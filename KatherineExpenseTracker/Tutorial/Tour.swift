import SwiftUI
import TipKit

/// The live tour: a spotlight on the real buttons, with a small card that says what each one does.
/// It walks through logging a real first entry, then points out the main parts of Home.
/// Offered once after onboarding ("Take a quick tour?"), and any time from Settings > Help.
@MainActor @Observable
final class Tour {
    static let shared = Tour()

    /// The screen a step's spotlight is on. Each screen draws its own spotlight layer.
    enum Screen { case home, entry }

    /// How a step moves on: by doing the thing (tapping the spotlit button), or with the card's Next button.
    enum Advance: Equatable {
        case tap(String)
        case next
    }

    enum Step: CaseIterable {
        case addAccount, newEntry
        case amount, date, kind, payFrom, paidTo, save, close
        case totals, budget, balances, tools

        var screen: Screen {
            switch self {
            case .amount, .date, .kind, .payFrom, .paidTo, .save, .close: .entry
            default: .home
            }
        }

        var spot: TourSpot {
            switch self {
            case .addAccount: .addAccount
            case .newEntry: .newEntry
            case .amount: .amount
            case .date: .date
            case .kind: .kind
            case .payFrom: .payFrom
            case .paidTo: .paidTo
            case .save: .save
            case .close: .close
            case .totals: .totals
            case .budget: .budget
            case .balances: .balances
            case .tools: .tools
            }
        }

        var title: String {
            switch self {
            case .addAccount: "Add your first account"
            case .newEntry: "Log your first entry"
            case .amount: "Type the amount"
            case .date: "When it happened"
            case .kind: "Expense, Income or Transfer"
            case .payFrom: "Where the money came from"
            case .paidTo: "Who you paid"
            case .save: "Save it"
            case .close: "Saved"
            case .totals: "Your month at a glance"
            case .budget: "Set a budget"
            case .balances: "Your balances"
            case .tools: "Find anything"
            }
        }

        var message: String {
            switch self {
            case .addAccount:
                "Start with the account you spend from most, like your bank or e-wallet."
            case .newEntry:
                "Logging takes one screen, as quick as a row in a spreadsheet."
            case .amount:
                "Type how much you spent."
            case .date:
                "Entries start on today. Tap Yesterday or Pick date for older ones."
            case .kind:
                "Expense is money out, Income is money in. Transfer moves money between accounts, like paying a credit card bill."
            case .payFrom:
                "Your accounts, most used first. Your last pick is remembered for next time."
            case .paidTo:
                "Optional. Pick a store or bill, and a category in the amount card. Next time, that payee fills in its category for you."
            case .save:
                "The form stays open after saving, ready for the next one."
            case .close:
                "Close the form to see your entry on Home."
            case .totals:
                "What you spent this month, with income, expense and net balance. Tap Net balance to see just this month. Swipe sideways to change month."
            case .budget:
                "Tap here to set one monthly limit. You'll see what's left and how much you can spend a day."
            case .balances:
                "Each account's balance, kept up to date by your entries. Tap an account to see its transactions, or Balances to add more accounts."
            case .tools:
                "Search, the spreadsheet view, analytics and settings. You can take this tour again from Settings."
            }
        }

        var advance: Advance {
            switch self {
            case .addAccount: .tap("Tap Add accounts")
            case .newEntry: .tap("Tap New entry")
            case .save: .tap("Tap Save & new")
            case .close: .tap("Tap the close button")
            default: .next
            }
        }

        /// Shown in place of Next until the step's condition is met (see `tourOverlay(ready:)`).
        var waitingHint: String {
            switch self {
            case .amount: "Type an amount to go on"
            case .payFrom: "Pick an account to go on"
            default: ""
            }
        }
    }

    /// The step on screen, or nil when the tour isn't running.
    private(set) var step: Step?
    /// This run's steps. Add your first account is left out when you already have one.
    private(set) var steps: [Step] = []
    /// Set once the tour's entry is saved, so closing the form moves on to Home.
    private(set) var loggedEntry = false

    var isRunning: Bool { step != nil }

    /// A tip to show, or nil while the tour runs so the two never overlap.
    func tip(_ tip: any Tip) -> (any Tip)? { isRunning ? nil : tip }

    /// 1-based position of the current step, and the number of steps, for "2 OF 12".
    var position: (index: Int, count: Int)? {
        guard let step, let i = steps.firstIndex(of: step) else { return nil }
        return (i + 1, steps.count)
    }

    func start(hasAccount: Bool) {
        steps = Step.allCases.filter { hasAccount ? $0 != .addAccount : true }
        loggedEntry = false
        go(steps[0])
    }

    /// Moves on, but only from `step`: a late or repeated event can't skip ahead.
    func advance(from step: Step) {
        guard self.step == step else { return }
        next()
    }

    func next() {
        guard let step, let i = steps.firstIndex(of: step) else { return }
        if i + 1 < steps.count { go(steps[i + 1]) } else { finish() }
    }

    /// The tour's entry was saved.
    func entrySaved() {
        guard step == .save else { return }
        loggedEntry = true
        next()
    }

    /// The entry form closed during the tour: on to Home's steps once the entry is saved, otherwise back to New entry.
    func entryClosed() {
        guard let step, step.screen == .entry else { return }
        go(loggedEntry ? .totals : .newEntry)
    }

    func skip() { end() }

    func finish() {
        // The tour has just shown these, so their tips aren't needed.
        MonthSwipeTip().invalidate(reason: .actionPerformed)
        BalancesTip().invalidate(reason: .actionPerformed)
        end()
    }

    private func end() {
        withAnimation(.easeOut(duration: 0.2)) { step = nil }
        steps = []
        loggedEntry = false
    }

    private func go(_ new: Step) {
        withAnimation(.easeOut(duration: 0.25)) { step = new }
        // The card isn't focused by VoiceOver on its own, so read it out.
        let spoken: String = "\(new.title). \(new.message)"
        AccessibilityNotification.Announcement(spoken).post()
    }

    // MARK: Offer

    /// Set when onboarding finishes, so Home asks "Take a quick tour?" once. Existing users only get the tour from Settings.
    static let offerKey = "tourOffer"
}

/// The views the tour can spotlight. Each one marks itself with `.tourSpot(_:)`.
enum TourSpot: Hashable {
    case addAccount, newEntry
    case amount, date, kind, payFrom, paidTo, save, close
    case totals, budget, balances, tools
}
