import AppIntents
import Combine
import SwiftUI

/// Opens MyMoney directly on the quick-add keypad with "− Expense" selected.
struct AddExpenseIntent: AppIntent {
    static let title: LocalizedStringResource = "Add expense"
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Store.shared.pendingQuickAdd = .expense
        return .result()
    }
}

/// Opens MyMoney directly on the quick-add keypad with "+ Income" selected.
struct AddIncomeIntent: AppIntent {
    static let title: LocalizedStringResource = "Add income"
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Store.shared.pendingQuickAdd = .income
        return .result()
    }
}

/// Ready-made shortcuts. iOS shows these in the Shortcuts app, Spotlight and Siri without any setup,
/// and they can be put on the Action button, in Control Center or on the Home Screen.
struct MyMoneyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddExpenseIntent(),
                    phrases: ["Add expense in \(.applicationName)",
                              "Log spending in \(.applicationName)"],
                    shortTitle: "Add expense",
                    systemImageName: "minus.circle.fill")
        AppShortcut(intent: AddIncomeIntent(),
                    phrases: ["Add income in \(.applicationName)"],
                    shortTitle: "Add income",
                    systemImageName: "plus.circle.fill")
        AppShortcut(intent: LogPurchaseIntent(),
                    phrases: ["Log a purchase in \(.applicationName)"],
                    shortTitle: "Log purchase",
                    systemImageName: "creditcard.fill")
    }
}
