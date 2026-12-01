import Combine
import SwiftUI

/// Round + button that floats above the tab bar on every screen.
struct QuickAddButton: View {
    let onExpense: () -> Void
    let onIncome: () -> Void

    var body: some View {
        Button(action: onExpense) {
            Image(systemName: "plus")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 60, height: 60)
                .background(Theme.accent.gradient, in: Circle())
                .shadow(color: Theme.accent.opacity(0.4), radius: 14, y: 6)
        }
        .buttonStyle(PressScale())
        .accessibilityLabel("Quick add")
        .contextMenu {
            Button { onExpense() } label: { Label("Add expense", systemImage: "minus.circle") }
            Button { onIncome() } label: { Label("Add income", systemImage: "plus.circle") }
        }
    }
}

/// Fast entry: pick − or +, type the amount on the keypad, tap a category, done.
struct QuickAddSheet: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var sync: BackupManager
    @Environment(\.dismiss) private var dismiss

    @State private var isIncome: Bool
    @State private var digits = ""
    @State private var category = "Food"
    @State private var note = ""
    @State private var taps = 0
    @State private var loaded = false
    @State private var showNewCategory = false
    @State private var newCategoryName = ""
    @State private var accountID: UUID? = nil

    private let separator = Locale.current.decimalSeparator ?? ","

    init(startKind: TxnKind) {
        _isIncome = State(initialValue: startKind == .income)
    }

    private var amount: Double { Money.parse(digits) ?? 0 }
    private var tint: Color { isIncome ? DS.mint : DS.danger }

    var body: some View {
        NavigationStack {
            VStack(spacing: DS.Space.m) {
                HStack(spacing: DS.Space.xs) {
                    signButton("Expense", symbol: "minus", active: !isIncome, color: DS.danger) { isIncome = false }
                    signButton("Income", symbol: "plus", active: isIncome, color: DS.mint) { isIncome = true }
                }

                VStack(spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text((isIncome ? "+" : "−") + (digits.isEmpty ? "0" : digits))
                            .font(DS.figure(60))
                            .monospacedDigit()
                            .foregroundStyle(digits.isEmpty ? Color.secondary : tint)
                            .contentTransition(.numericText())
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                        Text(store.data.currency)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .animation(Motion.snappy, value: digits)
                    .animation(Motion.snappy, value: isIncome)
                    TextField("What was it? (optional)", text: $note)
                        .multilineTextAlignment(.center)
                        .font(.subheadline)
                        .submitLabel(.done)
                    if !store.accounts.isEmpty {
                        Menu {
                            Button(store.mainAccountName) { accountID = nil }
                            ForEach(store.accounts) { a in
                                Button(a.name) { accountID = a.id }
                            }
                        } label: {
                            Label(store.accountName(accountID), systemImage: "creditcard")
                                .font(.footnote.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.secondary.opacity(0.12), in: Capsule())
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(.vertical, DS.Space.xs)

                if !isIncome {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: DS.Space.xs) {
                            Button {
                                newCategoryName = ""
                                showNewCategory = true
                            } label: {
                                Label("New", systemImage: "plus")
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4])))
                            }
                            .buttonStyle(PressScale())
                            ForEach(store.expenseCategories, id: \.self) { c in
                                categoryChip(c)
                            }
                        }
                        .padding(.horizontal, DS.Space.m)
                    }
                    .padding(.horizontal, -DS.Space.m)
                    .transition(.opacity)
                }

                Spacer(minLength: 0)

                keypad

                Button(action: save) {
                    Text(amount > 0
                         ? "Add \(isIncome ? "income" : "expense") · \(store.money(amount))"
                         : "Type an amount")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(tint)
                .controlSize(.large)
                .disabled(amount <= 0)
            }
            .padding(.horizontal, DS.Space.m)
            .padding(.bottom, DS.Space.s)
            .animation(Motion.smooth, value: isIncome)
            .navigationTitle(isIncome ? "Add income" : "Add expense")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .alert("New category", isPresented: $showNewCategory) {
                TextField("Name, e.g. Döner or Gym", text: $newCategoryName)
                Button("Add") {
                    if let name = store.addCustomCategory(newCategoryName) {
                        withAnimation(Motion.snappy) { category = name }
                    }
                }
                Button("Cancel", role: .cancel) { }
            }
            .sensoryFeedback(.selection, trigger: taps)
            .sensoryFeedback(.selection, trigger: isIncome)
            .onAppear {
                if loaded { return }
                loaded = true
                accountID = store.quickAddAccount
                store.quickAddAccount = nil
                if let last = store.data.txns.filter({ $0.kind == .expense }).max(by: { $0.date < $1.date }),
                   store.expenseCategories.contains(last.category) {
                    category = last.category
                }
            }
        }
        .presentationDetents([.large])
    }

    // MARK: Pieces

    private func signButton(_ title: String, symbol: String, active: Bool, color: Color,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.headline.weight(.bold))
                Text(title)
                    .font(.headline)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .foregroundStyle(active ? Color.white : color)
            .background(active ? AnyShapeStyle(color.gradient) : AnyShapeStyle(color.opacity(0.12)),
                        in: RoundedRectangle(cornerRadius: DS.Radius.inner, style: .continuous))
        }
        .buttonStyle(PressScale())
    }

    private func categoryChip(_ c: String) -> some View {
        let style = Cat.style(c)
        let active = c == category
        return Button {
            withAnimation(Motion.snappy) { category = c }
            taps += 1
        } label: {
            HStack(spacing: 6) {
                Image(systemName: style.symbol)
                    .font(.caption.weight(.bold))
                Text(c)
                    .font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundStyle(active ? Color.white : Color.primary)
            .background(active ? AnyShapeStyle(style.color.gradient) : AnyShapeStyle(Color(.secondarySystemFill)),
                        in: Capsule())
        }
        .buttonStyle(PressScale())
        .contextMenu {
            if store.isCustomCategory(c) {
                Button(role: .destructive) {
                    store.removeCustomCategory(c)
                    if category == c { category = "Food" }
                } label: {
                    Label("Delete category", systemImage: "trash")
                }
            }
        }
    }

    private var keypad: some View {
        let rows: [[String]] = [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], [separator, "0", "⌫"]]
        return VStack(spacing: DS.Space.xs) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: DS.Space.xs) {
                    ForEach(row, id: \.self) { key in
                        Button { press(key) } label: {
                            Group {
                                if key == "⌫" {
                                    Image(systemName: "delete.left")
                                } else {
                                    Text(key)
                                }
                            }
                            .font(DS.figure(28, .medium))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .background(Color(.secondarySystemFill),
                                        in: RoundedRectangle(cornerRadius: DS.Radius.inner, style: .continuous))
                        }
                        .buttonStyle(PressScale())
                        .accessibilityLabel(key == "⌫" ? "Delete" : key)
                    }
                }
            }
        }
    }

    // MARK: Logic

    private func press(_ key: String) {
        taps += 1
        if key == "⌫" {
            if !digits.isEmpty { digits.removeLast() }
            return
        }
        if key == separator {
            if !digits.contains(separator) {
                digits += digits.isEmpty ? "0" + separator : separator
            }
            return
        }
        if let sepChar = separator.first, let i = digits.firstIndex(of: sepChar),
           digits.distance(from: i, to: digits.endIndex) >= 3 {
            return
        }
        if digits == "0" {
            digits = key
        } else if digits.count < 9 {
            digits += key
        }
    }

    private func save() {
        let value = amount
        guard value > 0 else { return }
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        store.addTxn(Txn(kind: isIncome ? .income : .expense,
                         amount: value,
                         category: isIncome ? "Income" : category,
                         date: Date(),
                         note: text,
                         accountID: accountID))
        sync.show(Toast(icon: "checkmark.circle.fill",
                        text: "\(isIncome ? "Income" : "Expense") added · \(store.money(value))",
                        canUndo: true, undoEntry: true))
        dismiss()
    }
}
