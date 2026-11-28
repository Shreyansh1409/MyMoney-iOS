import Combine
import SwiftUI

/// One category budget: what is left, the bar, and any amount rolled over from earlier months.
struct BudgetRow: View {
    @EnvironmentObject var store: Store
    let status: BudgetStatus

    private var tint: Color {
        if status.usedFraction > 1 { return DS.danger }
        if status.usedFraction > 0.85 { return DS.warning }
        return DS.mint
    }

    var body: some View {
        HStack(spacing: DS.Space.s) {
            CategoryAvatar(name: status.category, size: 34)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(status.category)
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(status.left >= 0 ? "\(store.money(status.left)) left" : "\(store.money(-status.left)) over")
                        .font(DS.figure(15, .semibold))
                        .monospacedDigit()
                        .foregroundStyle(status.left >= 0 ? Color.primary : DS.danger)
                }
                ProgressBar(fraction: status.usedFraction, tint: tint, height: 7)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private var detail: String {
        var text = "\(store.money(status.spent)) of \(store.money(status.available))"
        if status.carry > 0.005 {
            text += " · \(store.money(status.carry)) rolled over"
        } else if status.carry < -0.005 {
            text += " · \(store.money(-status.carry)) overspent last time"
        }
        return text
    }
}

/// Set a monthly limit for each category.
struct BudgetsForm: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var texts: [String: String] = [:]
    @State private var rollover = true
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(isOn: $rollover) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Roll leftovers into next month")
                                Text("Unspent money adds to next month's limit; overspending takes from it.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            SettingsIcon(symbol: "arrow.uturn.forward", color: DS.mint)
                        }
                    }
                }
                Section(header: Text("Monthly limit per category"),
                        footer: Text("Leave a category empty to not budget it.")) {
                    ForEach(store.expenseCategories, id: \.self) { category in
                        HStack {
                            Label {
                                Text(category)
                            } icon: {
                                CategoryAvatar(name: category, size: 29)
                            }
                            Spacer()
                            TextField("—", text: Binding(
                                get: { texts[category] ?? "" },
                                set: { texts[category] = $0 }
                            ))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 110)
                        }
                    }
                }
            }
            .navigationTitle("Budgets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
            .onAppear {
                if loaded { return }
                loaded = true
                rollover = store.rolloverOn
                for (category, amount) in store.categoryBudgets {
                    texts[category] = amount == amount.rounded() ? String(Int(amount)) : String(amount)
                }
            }
        }
    }

    private func save() {
        var limits: [String: Double] = [:]
        for (category, text) in texts {
            if let value = Money.parse(text), value > 0 { limits[category] = value }
        }
        store.setCategoryBudgets(limits, rollover: rollover)
        dismiss()
    }
}

/// Budgets card used on Home and Spending.
struct BudgetsCard: View {
    @EnvironmentObject var store: Store
    let month: Date
    var limit: Int = 50
    let onEdit: () -> Void

    var body: some View {
        let statuses = Array(store.budgetStatuses(for: month).prefix(limit))
        Card {
            if statuses.isEmpty {
                VStack(alignment: .leading, spacing: DS.Space.s) {
                    EmptyNote(symbol: "chart.bar.doc.horizontal",
                              text: "Give categories like Food or Shopping a monthly limit. Leftovers roll into next month.")
                    Button("Set budgets", action: onEdit)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
            } else {
                ForEach(statuses) { s in
                    BudgetRow(status: s)
                    if s.id != statuses.last?.id { Divider().padding(.leading, 46) }
                }
            }
        }
    }
}
