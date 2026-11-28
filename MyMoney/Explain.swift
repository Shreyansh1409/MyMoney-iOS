import Combine
import SwiftUI

/// Shows exactly how the numbers on Home are worked out, with the real figures.
struct NumbersExplained: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let month = store.stats(for: Date())
        NavigationStack {
            List {
                Section(header: Text("In your account"),
                        footer: Text("Adding an entry changes the balance straight away; deleting it undoes that. Tap the big number on Home to correct it from your bank app.")) {
                    if let balance = store.currentBalance, let opening = store.data.openingBalance {
                        line("Starting amount", opening)
                        line("+ All money in", store.totalIn)
                        line("− All money out", -store.totalOut)
                        line("= In your account", balance, bold: true)
                    } else {
                        Text("Add your bank balance once from Home. After that, this shows the sum.")
                            .foregroundStyle(.secondary)
                    }
                }
                Section(header: Text("This month"),
                        footer: Text("Only entries dated in this month. Paid bills, Apple Pay captures and imported statements all count.")) {
                    line("In this month", month.income)
                    line("− Out this month", -month.spent)
                    line("= Net", month.income - month.spent, bold: true)
                }
                Section(header: Text("Free after bills")) {
                    if let balance = store.currentBalance {
                        line("In your account", balance)
                        line("− Bills still due this month", -store.billsStillDueThisMonth)
                        line("= Free after bills", balance - store.billsStillDueThisMonth, bold: true)
                    } else {
                        Text("Needs your bank balance.").foregroundStyle(.secondary)
                    }
                }
                Section {
                    Text("Savings goals don't take money out of your account. They only mark part of it for a goal, so they never change these numbers.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("How the numbers work")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func line(_ title: String, _ value: Double, bold: Bool = false) -> some View {
        HStack {
            Text(title)
                .fontWeight(bold ? .bold : .regular)
            Spacer()
            Text(store.money(value))
                .font(DS.figure(16, bold ? .bold : .medium))
                .monospacedDigit()
                .foregroundStyle(value < 0 ? DS.danger : Color.primary)
        }
    }
}
