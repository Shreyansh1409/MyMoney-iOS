import Combine
import SwiftUI

// MARK: - Expense / income

struct TxnForm: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    let editingID: UUID?
    @State private var kind: TxnKind
    @State private var amountText = ""
    @State private var category = "Food"
    @State private var date = Date()
    @State private var note = ""
    @State private var errorText: String? = nil
    @State private var confirmDelete = false
    @State private var loaded = false

    init(editingID: UUID?, startKind: TxnKind) {
        self.editingID = editingID
        _kind = State(initialValue: startKind == .income ? .income : .expense)
    }

    private var existing: Txn? {
        guard let id = editingID else { return nil }
        return store.data.txns.first { $0.id == id }
    }

    private var isLinked: Bool {
        guard let t = existing else { return false }
        return t.billRef != nil || t.kind == .saving
    }

    var body: some View {
        NavigationStack {
            Form {
                if isLinked, let t = existing {
                    Section {
                        LabeledContent("Amount", value: store.money(t.amount))
                        LabeledContent("Note", value: t.note)
                        LabeledContent("Date", value: t.date.formatted(date: .abbreviated, time: .omitted))
                    }
                    Section {
                        Text(t.billRef != nil
                             ? "This payment came from a bill. Deleting it marks the bill as unpaid again."
                             : "This came from a savings goal. Deleting it takes the amount back out of the goal.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    deleteSection
                } else {
                    if editingID == nil {
                        Section {
                            Picker("Type", selection: $kind) {
                                Text("Expense").tag(TxnKind.expense)
                                Text("Income").tag(TxnKind.income)
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                    Section("Amount") {
                        TextField("0", text: $amountText)
                            .keyboardType(.decimalPad)
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                    }
                    if kind == .expense {
                        Section {
                            Picker("Category", selection: $category) {
                                ForEach(store.expenseCategories, id: \.self) { c in
                                    Label(c, systemImage: Cat.style(c).symbol).tag(c)
                                }
                            }
                        }
                    }
                    Section {
                        DatePicker("Date", selection: $date, displayedComponents: .date)
                        TextField("Note (optional)", text: $note)
                    }
                    if let errorText = errorText {
                        Section { Text(errorText).foregroundStyle(.red) }
                    }
                    if editingID != nil { deleteSection }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                if !isLinked {
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
                }
            }
            .onAppear(perform: prefill)
        }
    }

    private var title: String {
        if editingID == nil { return kind == .income ? "Add income" : "Add expense" }
        return isLinked ? "Entry" : "Edit entry"
    }

    private var deleteSection: some View {
        Section {
            Button("Delete", role: .destructive) { confirmDelete = true }
                .confirmationDialog("Delete this entry?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) {
                        if let id = editingID { store.deleteTxn(id) }
                        dismiss()
                    }
                }
        }
    }

    private func prefill() {
        if loaded { return }
        loaded = true
        if let t = existing {
            kind = t.kind == .income ? .income : .expense
            amountText = t.amount == t.amount.rounded() ? String(Int(t.amount)) : String(t.amount)
            category = t.category
            date = t.date
            note = t.note
        }
    }

    private func save() {
        guard let amount = Money.parse(amountText), amount > 0 else {
            errorText = "Enter an amount greater than 0."
            return
        }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        var t = Txn(kind: kind, amount: amount,
                    category: kind == .expense ? category : "Income",
                    date: date, note: trimmed)
        if let id = editingID {
            t.id = id
            store.updateTxn(t)
        } else {
            store.addTxn(t)
        }
        dismiss()
    }
}

// MARK: - Bill

struct BillForm: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    let editingID: UUID?
    @State private var name = ""
    @State private var amountText = ""
    @State private var category = "Electricity"
    @State private var freq: BillFreq = .monthly
    @State private var day = 1
    @State private var month = 0
    @State private var errorText: String? = nil
    @State private var confirmDelete = false
    @State private var loaded = false

    private var existing: Bill? {
        guard let id = editingID else { return nil }
        return store.data.bills.first { $0.id == id }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Bill name, e.g. Electricity", text: $name)
                    TextField("Amount", text: $amountText)
                        .keyboardType(.decimalPad)
                    Picker("Type", selection: $category) {
                        ForEach(Cat.bills, id: \.self) { c in
                            Label(c, systemImage: Cat.style(c).symbol).tag(c)
                        }
                    }
                }
                Section("Schedule") {
                    Picker("Repeats", selection: $freq) {
                        Text("Every month").tag(BillFreq.monthly)
                        Text("Every year").tag(BillFreq.yearly)
                    }
                    .pickerStyle(.segmented)
                    if freq == .yearly {
                        Picker("Month", selection: $month) {
                            ForEach(0..<12, id: \.self) { i in
                                Text(Calendar.current.monthSymbols[i]).tag(i)
                            }
                        }
                    }
                    Picker("Due day", selection: $day) {
                        ForEach(1...31, id: \.self) { Text("\($0)").tag($0) }
                    }
                }
                if let errorText = errorText {
                    Section { Text(errorText).foregroundStyle(.red) }
                }
                if editingID != nil {
                    Section {
                        Button("Delete bill", role: .destructive) { confirmDelete = true }
                            .confirmationDialog("Delete this bill and its payment history?",
                                                isPresented: $confirmDelete, titleVisibility: .visible) {
                                Button("Delete", role: .destructive) {
                                    if let id = editingID { store.deleteBill(id) }
                                    dismiss()
                                }
                            }
                    }
                }
            }
            .navigationTitle(editingID == nil ? "Add bill" : "Edit bill")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
            .onAppear(perform: prefill)
        }
    }

    private func prefill() {
        if loaded { return }
        loaded = true
        if let b = existing {
            name = b.name
            amountText = b.amount == b.amount.rounded() ? String(Int(b.amount)) : String(b.amount)
            category = b.category
            freq = b.freq
            day = b.day
            month = b.month
        } else {
            day = Calendar.current.component(.day, from: Date())
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { errorText = "Give the bill a name."; return }
        guard let amount = Money.parse(amountText), amount > 0 else {
            errorText = "Enter the bill amount."
            return
        }
        if let old = existing {
            var b = old
            b.name = trimmed
            b.amount = amount
            b.category = category
            b.freq = freq
            b.day = day
            b.month = month
            store.updateBill(b)
        } else {
            let b = Bill(name: trimmed, amount: amount, category: category, freq: freq,
                         day: day, month: month, since: Date().startOfDay)
            store.addBill(b)
            store.requestNotificationPermission()
        }
        dismiss()
    }
}

// MARK: - Goal

struct GoalForm: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    let editingID: UUID?
    @State private var name = ""
    @State private var targetText = ""
    @State private var savedText = ""
    @State private var hasDate = false
    @State private var targetDate = Date().adding(months: 6)
    @State private var errorText: String? = nil
    @State private var confirmDelete = false
    @State private var loaded = false

    private var existing: Goal? {
        guard let id = editingID else { return nil }
        return store.data.goals.first { $0.id == id }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Goal name, e.g. Emergency fund", text: $name)
                    TextField("Target amount", text: $targetText)
                        .keyboardType(.decimalPad)
                    TextField(editingID == nil ? "Already saved (optional)" : "Saved so far", text: $savedText)
                        .keyboardType(.decimalPad)
                }
                Section {
                    Toggle("Target date", isOn: $hasDate.animation())
                    if hasDate {
                        DatePicker("Reach it by", selection: $targetDate, in: Date()..., displayedComponents: .date)
                    }
                }
                if let errorText = errorText {
                    Section { Text(errorText).foregroundStyle(.red) }
                }
                if editingID != nil {
                    Section {
                        Button("Delete goal", role: .destructive) { confirmDelete = true }
                            .confirmationDialog("Delete this goal?", isPresented: $confirmDelete,
                                                titleVisibility: .visible) {
                                Button("Delete", role: .destructive) {
                                    if let id = editingID { store.deleteGoal(id) }
                                    dismiss()
                                }
                            }
                    }
                }
            }
            .navigationTitle(editingID == nil ? "Add goal" : "Edit goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
            .onAppear(perform: prefill)
        }
    }

    private func prefill() {
        if loaded { return }
        loaded = true
        if let g = existing {
            name = g.name
            targetText = g.target == g.target.rounded() ? String(Int(g.target)) : String(g.target)
            savedText = g.saved == g.saved.rounded() ? String(Int(g.saved)) : String(g.saved)
            if let d = g.targetDate {
                hasDate = true
                targetDate = d
            }
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { errorText = "Give the goal a name."; return }
        guard let target = Money.parse(targetText), target > 0 else {
            errorText = "Enter a target amount."
            return
        }
        let saved = savedText.isEmpty ? 0 : (Money.parse(savedText) ?? -1)
        if saved < 0 { errorText = "Saved amount cannot be negative."; return }
        if var g = existing {
            g.name = trimmed
            g.target = target
            g.saved = saved
            g.targetDate = hasDate ? targetDate : nil
            store.updateGoal(g)
        } else {
            store.addGoal(Goal(name: trimmed, target: target, saved: saved,
                               targetDate: hasDate ? targetDate : nil))
        }
        dismiss()
    }
}

// MARK: - Add money to a goal

struct ContributeForm: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    let goalID: UUID
    @State private var amountText = ""
    @State private var date = Date()
    @State private var errorText: String? = nil

    private var goal: Goal? {
        return store.data.goals.first { $0.id == goalID }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Amount") {
                    TextField("0", text: $amountText)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                }
                Section {
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                }
                if let errorText = errorText {
                    Section { Text(errorText).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Add to \(goal?.name ?? "goal")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add") { save() } }
            }
        }
    }

    private func save() {
        guard let amount = Money.parse(amountText), amount > 0 else {
            errorText = "Enter an amount greater than 0."
            return
        }
        store.contribute(goalID: goalID, amount: amount, date: date)
        dismiss()
    }
}

// MARK: - Account balance

struct BalanceForm: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var amountText = ""
    @State private var errorText: String? = nil
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Balance in your bank app right now"),
                        footer: Text("Copy the number from your bank app. From then on MyMoney adds money in and takes away money out as you record it. Importing a bank statement updates it automatically.")) {
                    TextField("0,00", text: $amountText)
                        .keyboardType(.numbersAndPunctuation)
                        .font(DS.figure(28))
                }
                if let errorText = errorText {
                    Section { Text(errorText).foregroundStyle(.red) }
                }
                if store.data.accountBalance != nil {
                    Section {
                        Button("Stop tracking the balance", role: .destructive) {
                            store.clearBalance()
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle("Account balance")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
            .onAppear {
                if loaded { return }
                loaded = true
                if let current = store.currentBalance {
                    amountText = String(format: "%.2f", current)
                }
            }
        }
    }

    private func save() {
        guard let value = Money.parse(amountText) else {
            errorText = "Enter the balance, for example 2940,31."
            return
        }
        store.setBalance(value)
        dismiss()
    }
}
