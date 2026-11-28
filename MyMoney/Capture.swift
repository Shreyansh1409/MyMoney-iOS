import AppIntents
import Combine
import SwiftUI

/// "Log purchase" action for Shortcuts. A Wallet automation runs it after every Apple Pay tap
/// and passes the merchant and amount, so the purchase is logged without opening the app.
struct LogPurchaseIntent: AppIntent {
    static let title: LocalizedStringResource = "Log purchase"

    @Parameter(title: "Amount")
    var amount: String

    @Parameter(title: "Merchant")
    var merchant: String

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$amount) at \(\.$merchant)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let value = Money.parse(amount), value != 0 else {
            return .result(dialog: "MyMoney could not read that amount.")
        }
        let trimmed = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? "Apple Pay" : trimmed
        let store = Store.shared
        let spent = abs(value)
        store.logCapturedPurchase(amount: spent, merchant: name)
        let message = "Logged \(store.money(spent)) at \(name)."
        return .result(dialog: "\(message)")
    }
}

/// Step-by-step guide shown from Settings.
struct ApplePaySetupView: View {
    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: DS.Space.s) {
                    IconTile(symbol: "wave.3.right", color: .black, size: 44)
                    Text("Log every Apple Pay tap automatically")
                        .font(.title3.weight(.bold))
                    Text("Your iPhone tells MyMoney the shop and amount right after you pay. No bank login, nothing leaves your phone.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
            }
            Section {
                Label("Action button: Settings > Action Button > Shortcut > MyMoney > Add expense", systemImage: "button.vertical.right.press")
                Label("Home Screen: Shortcuts app > MyMoney > touch and hold Add expense > Add to Home Screen", systemImage: "apps.iphone")
                Label("Control Center: swipe down > + > Add a Control > Shortcuts > Add expense", systemImage: "switch.2")
                Label("Siri: say \"Add expense in MyMoney\"", systemImage: "mic.fill")
            } header: {
                Text("One-tap shortcuts, ready to use")
            }
            Section("Apple Pay automation: set it up once (about 1 minute)") {
                step(1, "Open the Shortcuts app and tap Automation at the bottom.")
                step(2, "Tap + (or New Automation), scroll down and choose Transaction.")
                step(3, "Select your cards. Untick any transit card. Choose Run Immediately, then tap Next.")
                step(4, "Tap New Blank Automation, then Add Action. Search for MyMoney and choose Log purchase. It reads: Log Amount at Merchant.")
                step(5, "Tap the blue word Amount, choose Shortcut Input, then tap Shortcut Input again and pick Amount.")
                step(6, "Tap the blue word Merchant, choose Shortcut Input, then tap it again and pick Merchant. Tap Done.")
                step(7, "Pay with Apple Pay once. The purchase appears in MyMoney with an Undo option if it is wrong.")
            }
            Section {
                Link(destination: URL(string: "shortcuts://")!) {
                    Label("Open Shortcuts", systemImage: "arrow.up.forward.app")
                }
            } footer: {
                Text("Works when you tap your iPhone or Apple Watch at a shop. Online payments and direct debits are not included: bring those in with statement import, which skips anything already logged.")
            }
        }
        .navigationTitle("Apple Pay auto-capture")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: DS.Space.s) {
            Text("\(n)")
                .font(DS.figure(14))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(Theme.accent, in: Circle())
            Text(text)
                .font(.subheadline)
        }
        .padding(.vertical, 2)
    }
}
