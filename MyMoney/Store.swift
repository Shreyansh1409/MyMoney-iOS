import Combine
import Foundation
import SwiftUI
import UserNotifications

struct CategoryTotal: Identifiable {
    let name: String
    let amount: Double
    var id: String { name }
}

struct MonthStats {
    var income: Double = 0
    var spent: Double = 0
    var saved: Double = 0
    var byCategory: [CategoryTotal] = []
}

struct BillItem: Identifiable {
    let bill: Bill
    let due: Date
    let key: String
    let paid: Bool
    let daysAway: Int
    var id: String { bill.id.uuidString + "|" + key }
}

struct ReminderSpec {
    let id: String
    let title: String
    let body: String
    let fire: Date
}

struct BudgetStatus: Identifiable {
    let category: String
    let budget: Double
    let carry: Double
    let spent: Double
    var available: Double { budget + carry }
    var left: Double { available - spent }
    var usedFraction: Double {
        if available > 0 { return spent / available }
        return spent > 0 ? 1.5 : 0
    }
    var id: String { category }
}

@MainActor
final class Store: ObservableObject {
    /// One shared store, so the Apple Pay action and the app see the same data.
    static let shared = Store()

    @Published var data: AppData {
        didSet { save() }
    }

    /// Saves to and loads from a folder the user chose in the Files app (iCloud Drive).
    let backup = BackupManager()

    /// When the data on this device last changed (used to compare with the iCloud copy).
    @Published private(set) var lastChange: Date
    /// Card the next quick add should use (set by the Wallet); nil = main account.
    @Published var quickAddAccount: UUID? = nil
    /// Copy of the data before the last add or delete, for Undo.
    private var undoSnapshot: AppData? = nil

    /// Set by the "Add expense" / "Add income" shortcuts; the app then opens the keypad.
    @Published var pendingQuickAdd: TxnKind? = nil

    /// Goes up by one whenever the app should throw confetti.
    @Published var celebrationID: Int = 0
    private var isImporting = false
    private static let lastChangeKey = "lastChange"

    // MARK: - Persistence

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("pocketbook.json")
    }

    init() {
        let result = Store.load()
        let loaded = result.data
        if let loaded = loaded {
            data = loaded
        } else if result.damaged {
            // The saved file exists but could not be read. It was moved aside (never overwritten);
            // start empty instead of showing sample data.
            var empty = AppData()
            empty.currency = Store.detectCurrency()
            data = empty
        } else {
            data = Store.makeSample()
        }
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Store.lastChangeKey) != nil {
            lastChange = Date(timeIntervalSince1970: defaults.double(forKey: Store.lastChangeKey))
        } else if let loaded = loaded, !loaded.isSample {
            // Existing real data from before this update counts as a fresh change,
            // so loading from iCloud asks before replacing it.
            lastChange = Date()
        } else {
            lastChange = .distantPast
        }
        backup.store = self
    }

    /// Reads the saved file. If it exists but cannot be decoded, it is renamed so it is kept for recovery.
    private static func load() -> (data: AppData?, damaged: Bool) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else { return (nil, false) }
        guard let raw = try? Data(contentsOf: fileURL) else { return (nil, true) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode(AppData.self, from: raw) {
            return (decoded, false)
        }
        let stamp = Int(Date().timeIntervalSince1970)
        let kept = fileURL.deletingLastPathComponent().appendingPathComponent("pocketbook-unreadable-\(stamp).json")
        try? fm.moveItem(at: fileURL, to: kept)
        return (nil, true)
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let raw = try? encoder.encode(data) {
            try? raw.write(to: Store.fileURL, options: .atomic)
        }
        if !isImporting {
            lastChange = Date()
            UserDefaults.standard.set(lastChange.timeIntervalSince1970, forKey: Store.lastChangeKey)
            backup.scheduleAutoBackup()
        }
    }

    /// Replaces the data with a copy loaded from iCloud Drive, keeping that copy's change time.
    func applyImported(_ imported: AppData, changedAt: Date) {
        isImporting = true
        data = imported
        isImporting = false
        lastChange = changedAt
        UserDefaults.standard.set(changedAt.timeIntervalSince1970, forKey: Store.lastChangeKey)
        rescheduleReminders()
    }

    func backupJSON() -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let raw = try? encoder.encode(data) else { return "" }
        return String(data: raw, encoding: .utf8) ?? ""
    }

    func restore(from text: String) -> Bool {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let raw = text.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              var restored = try? decoder.decode(AppData.self, from: raw),
              restored.version == 1 else { return false }
        restored.isSample = false
        data = restored
        rescheduleReminders()
        return true
    }

    /// Clears all money data but keeps preferences (currency, reminders). Can be undone right after.
    func eraseAll() {
        undoSnapshot = data
        var d = data
        d.txns = []
        d.bills = []
        d.goals = []
        d.budget = 0
        d.isSample = false
        d.accountBalance = nil
        d.balanceAt = nil
        d.openingBalance = nil
        d.categoryBudgets = nil
        d.budgetStarts = nil
        d.customCategories = nil
        d.accounts = nil
        d.mainAccountName = nil
        d.mainAccountLast4 = nil
        data = d
        rescheduleReminders()
        backup.show(Toast(icon: "trash.fill", text: "All data erased", canUndo: true, undoEntry: true))
    }

    // MARK: - Formatting

    func money(_ value: Double) -> String {
        return Money.format(value, currency: data.currency)
    }

    // MARK: - Transactions

    func addTxn(_ t: Txn) {
        undoSnapshot = data
        data.txns.append(t)
        rescheduleReminders()
    }

    func undoLast() {
        guard let previous = undoSnapshot else { return }
        undoSnapshot = nil
        data = previous
        rescheduleReminders()
        backup.show(Toast(icon: "arrow.uturn.backward.circle.fill", text: "Undone"))
    }

    /// Saves an edited entry. Links the edit form doesn't know about (bill, goal, card) are kept.
    func updateTxn(_ t: Txn) {
        guard let i = data.txns.firstIndex(where: { $0.id == t.id }) else { return }
        undoSnapshot = data
        var merged = t
        let old = data.txns[i]
        if merged.billRef == nil { merged.billRef = old.billRef }
        if merged.goalID == nil { merged.goalID = old.goalID }
        if merged.accountID == nil { merged.accountID = old.accountID }
        data.txns[i] = merged
    }

    func deleteTxn(_ id: UUID) {
        guard let t = data.txns.first(where: { $0.id == id }) else { return }
        undoSnapshot = data
        defer {
            backup.show(Toast(icon: "trash.fill", text: "Deleted \(t.note.isEmpty ? t.category : t.note)",
                              canUndo: true, undoEntry: true))
        }
        if let ref = t.billRef {
            let parts = ref.split(separator: "|").map { String($0) }
            if parts.count == 2,
               let bi = data.bills.firstIndex(where: { $0.id.uuidString == parts[0] }) {
                data.bills[bi].paid[parts[1]] = nil
            }
        }
        if t.kind == .saving, let gid = t.goalID,
           let gi = data.goals.firstIndex(where: { $0.id == gid }) {
            data.goals[gi].saved = max(0, data.goals[gi].saved - t.amount)
        }
        data.txns.removeAll { $0.id == id }
        rescheduleReminders()
    }

    func txns(in month: Date) -> [Txn] {
        return data.txns
            .filter { Calendar.current.isDate($0.date, equalTo: month, toGranularity: .month) }
            .sorted { $0.date > $1.date }
    }

    func stats(for month: Date) -> MonthStats {
        var s = MonthStats()
        var cats: [String: Double] = [:]
        for t in data.txns where Calendar.current.isDate(t.date, equalTo: month, toGranularity: .month) {
            switch t.kind {
            case .income:
                s.income += t.amount
            case .saving:
                s.saved += t.amount
            case .expense:
                s.spent += t.amount
                cats[t.category, default: 0] += t.amount
            }
        }
        s.byCategory = cats
            .map { CategoryTotal(name: $0.key, amount: $0.value) }
            .sorted { $0.amount > $1.amount }
        return s
    }

    // MARK: - Bills

    func addBill(_ b: Bill) {
        data.bills.append(b)
        rescheduleReminders()
    }

    func updateBill(_ b: Bill) {
        if let i = data.bills.firstIndex(where: { $0.id == b.id }) {
            var updated = b
            updated.paid = data.bills[i].paid
            updated.since = data.bills[i].since
            data.bills[i] = updated
            rescheduleReminders()
        }
    }

    /// Removes the bill but keeps its past payments as normal expenses (they really happened).
    func deleteBill(_ id: UUID) {
        let prefix = id.uuidString + "|"
        var d = data
        for i in d.txns.indices where (d.txns[i].billRef ?? "").hasPrefix(prefix) {
            d.txns[i].billRef = nil
        }
        d.bills.removeAll { $0.id == id }
        data = d
        rescheduleReminders()
    }

    /// Due dates of a bill between two dates (inclusive), with their "yyyy-MM" key.
    func occurrences(of b: Bill, from: Date, to: Date) -> [(date: Date, key: String)] {
        var out: [(date: Date, key: String)] = []
        let cal = Calendar.current
        var cursor = from.startOfMonth
        let last = to.startOfMonth
        while cursor <= last {
            let comps = cal.dateComponents([.year, .month], from: cursor)
            let month0 = (comps.month ?? 1) - 1
            if b.freq == .monthly || month0 == b.month {
                let daysInMonth = cal.range(of: .day, in: .month, for: cursor)?.count ?? 28
                var dc = comps
                dc.day = min(b.day, daysInMonth)
                if let d = cal.date(from: dc), d >= from, d <= to {
                    out.append((date: d, key: cursor.monthKey))
                }
            }
            guard let next = cal.date(byAdding: .month, value: 1, to: cursor) else { break }
            cursor = next
        }
        return out
    }

    /// Every bill occurrence from 45 days ago to 45 days ahead, soonest first.
    func billItems() -> [BillItem] {
        let today = Date().startOfDay
        let from = today.adding(days: -45)
        let to = today.adding(days: 45)
        var items: [BillItem] = []
        for b in data.bills {
            let since = b.since.startOfDay
            for o in occurrences(of: b, from: from, to: to) {
                if o.date < since { continue }
                let item = BillItem(bill: b, due: o.date, key: o.key,
                                    paid: b.paid[o.key] == true,
                                    daysAway: today.daysUntil(o.date))
                items.append(item)
            }
        }
        return items.sorted { $0.due < $1.due }
    }

    /// The next unpaid occurrence of each bill (one row per bill).
    func nextPerBill(_ items: [BillItem]) -> [BillItem] {
        var seen = Set<UUID>()
        var out: [BillItem] = []
        for it in items where !it.paid && it.daysAway >= 0 {
            if seen.insert(it.bill.id).inserted { out.append(it) }
        }
        return out
    }

    func setPaid(_ item: BillItem, _ on: Bool) {
        guard let i = data.bills.firstIndex(where: { $0.id == item.bill.id }) else { return }
        let ref = item.bill.id.uuidString + "|" + item.key
        if on {
            data.bills[i].paid[item.key] = true
            data.txns.append(Txn(kind: .expense, amount: item.bill.amount, category: item.bill.category,
                                 date: Date(), note: item.bill.name + " (bill)", billRef: ref))
            if allBillsPaidThisMonth() { celebrationID += 1 }
        } else {
            data.bills[i].paid[item.key] = nil
            data.txns.removeAll { $0.billRef == ref }
        }
        rescheduleReminders()
    }

    // MARK: - Account balance
    //
    // Bank rule: balance now = the balance confirmed at a moment + money in - money out dated after it.
    // New entries are dated "now", so they move the balance at once; entries dated before the moment
    // (forgotten items, imported statements) are already part of the bank's number and do not.
    // Savings goals only earmark money and never change it.

    static func net(_ txns: [Txn]) -> Double {
        var total = 0.0
        for t in txns {
            if t.kind == .income { total += t.amount }
            if t.kind == .expense { total -= t.amount }
        }
        return total
    }

    private var txnsSinceBalance: [Txn] {
        guard let at = data.balanceAt else { return [] }
        return data.txns.filter { $0.accountID == nil && $0.date > at }
    }
    var inSinceBalance: Double { txnsSinceBalance.filter { $0.kind == .income }.reduce(0) { $0 + $1.amount } }
    var outSinceBalance: Double { txnsSinceBalance.filter { $0.kind == .expense }.reduce(0) { $0 + $1.amount } }

    var currentBalance: Double? {
        guard let base = data.accountBalance, data.balanceAt != nil else { return nil }
        return base + Store.net(txnsSinceBalance)
    }

    /// Makes the balance equal `amount` right now, keeping every entry.
    func setBalance(_ amount: Double, at moment: Date = Date()) {
        var d = data
        d.accountBalance = amount
        d.balanceAt = moment
        data = d
    }

    // MARK: - Wallet cards
    //
    // The main card is the bank account above (entries with no card). Every extra card follows the
    // same bank rule with its own confirmed balance. Entries of a deleted card stay in the history
    // (spending still counts them) but no longer count towards any balance.

    var accounts: [Account] { data.accounts ?? [] }
    var mainAccountName: String { data.mainAccountName ?? "Main account" }

    func accountName(_ id: UUID?) -> String {
        guard let id = id else { return mainAccountName }
        return accounts.first { $0.id == id }?.name ?? "Removed card"
    }

    /// Balance of one card; nil means the main account.
    func balance(of id: UUID?) -> Double? {
        guard let id = id else { return currentBalance }
        guard let a = accounts.first(where: { $0.id == id }),
              let base = a.balance, let at = a.balanceAt else { return nil }
        return base + Store.net(data.txns.filter { $0.accountID == id && $0.date > at })
    }

    /// Everything on all cards that have a balance.
    var walletTotal: Double? {
        let values = [currentBalance] + accounts.map { balance(of: $0.id) }
        let known = values.compactMap { $0 }
        return known.isEmpty ? nil : known.reduce(0, +)
    }

    func txns(of id: UUID?) -> [Txn] {
        return data.txns.filter { $0.accountID == id && $0.kind != .saving }.sorted { $0.date > $1.date }
    }

    func addAccount(_ a: Account) {
        undoSnapshot = data
        var d = data
        d.accounts = (d.accounts ?? []) + [a]
        data = d
    }

    func updateAccount(_ a: Account) {
        var d = data
        var list = d.accounts ?? []
        guard let i = list.firstIndex(where: { $0.id == a.id }) else { return }
        list[i] = a
        d.accounts = list
        data = d
    }

    func renameMainAccount(_ name: String, last4: String) {
        var d = data
        d.mainAccountName = name.isEmpty ? nil : name
        d.mainAccountLast4 = last4.isEmpty ? nil : last4
        data = d
    }

    func deleteAccount(_ id: UUID) {
        undoSnapshot = data
        var d = data
        d.accounts = (d.accounts ?? []).filter { $0.id != id }
        data = d
        backup.show(Toast(icon: "trash.fill", text: "Card removed", canUndo: true, undoEntry: true))
    }

    /// Sets a card's balance as of now; nil id = main account.
    func setBalance(of id: UUID?, to amount: Double, at moment: Date = Date()) {
        guard let id = id else {
            setBalance(amount, at: moment)
            return
        }
        var d = data
        var list = d.accounts ?? []
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        list[i].balance = amount
        list[i].balanceAt = moment
        d.accounts = list
        data = d
    }

    /// Moves money between two cards (cash withdrawal, top-up). Not spending or income, so it
    /// only re-confirms both balances as of now. Both cards need a balance.
    @discardableResult
    func transfer(_ amount: Double, from: UUID?, to: UUID?) -> Bool {
        guard amount > 0, from != to,
              let fromNow = balance(of: from), let toNow = balance(of: to) else { return false }
        undoSnapshot = data
        let now = Date()
        setBalance(of: from, to: fromNow - amount, at: now)
        setBalance(of: to, to: toNow + amount, at: now)
        backup.show(Toast(icon: "arrow.left.arrow.right", text: "Moved \(money(amount)) to \(accountName(to))",
                          canUndo: true, undoEntry: true))
        return true
    }

    func clearBalance() {
        var d = data
        d.openingBalance = nil
        d.accountBalance = nil
        d.balanceAt = nil
        data = d
    }

    /// Unpaid bills due by the end of this month, including overdue ones.
    var billsStillDueThisMonth: Double {
        let endOfMonth = Date().startOfMonth.adding(months: 1)
        return billItems()
            .filter { !$0.paid && $0.due < endOfMonth }
            .reduce(0) { $0 + $1.bill.amount }
    }

    // MARK: - Bank statement import

    /// An existing entry that is probably the same payment: same amount and direction, within 3 days
    /// (5 for bills marked paid in the app), each existing entry matched at most once.
    func findDuplicate(date: Date, amount: Double, income: Bool, excluding used: Set<UUID>) -> UUID? {
        var best: (id: UUID, days: Int)? = nil
        for t in data.txns where t.kind != .saving && !used.contains(t.id) {
            if (t.kind == .income) != income { continue }
            if abs(t.amount - amount) >= 0.005 { continue }
            let days = abs(t.date.startOfDay.daysUntil(date.startOfDay))
            let window = t.billRef != nil ? 5 : 3
            if days > window { continue }
            if best == nil || days < (best?.days ?? Int.max) { best = (id: t.id, days: days) }
        }
        return best?.id
    }

    /// An unpaid bill with the same amount (within 1%) due within 10 days of `date`.
    private func matchBill(in d: AppData, amount: Double, date: Date) -> (billID: UUID, key: String)? {
        for b in d.bills {
            let tolerance = max(0.01, b.amount * 0.01)
            if abs(b.amount - amount) > tolerance { continue }
            for o in occurrences(of: b, from: date.adding(days: -10), to: date.adding(days: 10)) {
                if b.paid[o.key] != true { return (billID: b.id, key: o.key) }
            }
        }
        return nil
    }

    func billMatchName(amount: Double, date: Date) -> String? {
        guard let m = matchBill(in: data, amount: amount, date: date) else { return nil }
        return data.bills.first { $0.id == m.billID }?.name
    }

    /// Adds statement entries in one save, ticking off bills they paid.
    func importStatement(_ entries: [Txn], closingBalance: Double? = nil,
                         closingDate: Date? = nil) -> (added: Int, bills: Int) {
        var d = data
        var billsMatched = 0
        for entry in entries {
            var t = entry
            if t.kind == .expense, let m = matchBill(in: d, amount: t.amount, date: t.date),
               let bi = d.bills.firstIndex(where: { $0.id == m.billID }) {
                d.bills[bi].paid[m.key] = true
                t.billRef = m.billID.uuidString + "|" + m.key
                t.category = d.bills[bi].category
                billsMatched += 1
            }
            d.txns.append(t)
        }
        if let closing = closingBalance, let end = Store.statementEnd(closingDate),
           d.balanceAt == nil || end >= (d.balanceAt ?? end) {
            // The statement balance includes everything up to the end of its last day.
            d.accountBalance = closing
            d.balanceAt = end
        }
        data = d
        rescheduleReminders()
        return (added: entries.count, bills: billsMatched)
    }

    /// End of the statement's last day.
    static func statementEnd(_ date: Date?) -> Date? {
        guard let date = date else { return nil }
        return date.startOfDay.adding(days: 1).addingTimeInterval(-1)
    }

    /// True when a statement balance is at least as recent as the balance the app already has.
    func isNewerBalance(_ date: Date?) -> Bool {
        guard let end = Store.statementEnd(date) else { return false }
        guard let at = data.balanceAt else { return true }
        return end >= at
    }

    private func allBillsPaidThisMonth() -> Bool {
        let start = Date().startOfMonth
        let end = start.adding(months: 1).adding(days: -1)
        var count = 0
        for b in data.bills {
            for o in occurrences(of: b, from: start, to: end) {
                count += 1
                if b.paid[o.key] != true { return false }
            }
        }
        return count > 0
    }

    func monthlyEquivalent(_ b: Bill) -> Double {
        return b.freq == .yearly ? b.amount / 12 : b.amount
    }

    // MARK: - Goals

    func addGoal(_ g: Goal) {
        data.goals.append(g)
    }

    func updateGoal(_ g: Goal) {
        if let i = data.goals.firstIndex(where: { $0.id == g.id }) {
            data.goals[i] = g
        }
    }

    func deleteGoal(_ id: UUID) {
        data.goals.removeAll { $0.id == id }
    }

    func contribute(goalID: UUID, amount: Double, date: Date) {
        guard let gi = data.goals.firstIndex(where: { $0.id == goalID }) else { return }
        data.goals[gi].saved += amount
        data.txns.append(Txn(kind: .saving, amount: amount, category: "Savings", date: date,
                             note: data.goals[gi].name, goalID: goalID))
        celebrationID += 1
    }

    // MARK: - Reminders

    func requestNotificationPermission() {
        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            if settings.authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            }
            self.rescheduleReminders()
        }
    }

    func rescheduleReminders() {
        let now = Date()
        let lead = data.reminderDaysBefore
        var specs: [ReminderSpec] = []
        let items = (data.remindersOn && !data.isSample) ? billItems().filter { !$0.paid && $0.daysAway >= 0 } : []
        for it in items {
            let amount = money(it.bill.amount)
            if let fire = atNineAM(it.due), fire > now {
                specs.append(ReminderSpec(id: it.id + "|due",
                                          title: "\(it.bill.name) is due today",
                                          body: amount,
                                          fire: fire))
            }
            if lead > 0, let fire = atNineAM(it.due.adding(days: -lead)), fire > now {
                let unit = lead == 1 ? "day" : "days"
                specs.append(ReminderSpec(id: it.id + "|early",
                                          title: "\(it.bill.name) is due in \(lead) \(unit)",
                                          body: amount,
                                          fire: fire))
            }
        }
        specs.append(contentsOf: dailySpecs(now: now))
        specs.sort { $0.fire < $1.fire }
        Task { await Reminders.apply(specs) }
    }

    // MARK: - Daily "log your spending" reminder

    var dailyReminderOn: Bool { data.dailyReminderOn ?? false }
    var dailyReminderMinutes: Int { data.dailyReminderMinutes ?? (20 * 60 + 30) }

    func setDailyReminder(on: Bool) {
        data.dailyReminderOn = on
        if on { requestNotificationPermission() } else { rescheduleReminders() }
    }

    func setDailyReminderTime(_ date: Date) {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        data.dailyReminderMinutes = (c.hour ?? 20) * 60 + (c.minute ?? 30)
        rescheduleReminders()
    }

    /// The next 7 evenings, skipping today if something was already logged today.
    private func dailySpecs(now: Date) -> [ReminderSpec] {
        guard dailyReminderOn else { return [] }
        let minutes = dailyReminderMinutes
        let loggedToday = data.txns.contains { Calendar.current.isDateInToday($0.date) }
        var out: [ReminderSpec] = []
        for offset in 0..<7 {
            if offset == 0 && loggedToday { continue }
            let day = now.startOfDay.adding(days: offset)
            guard let fire = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day),
                  fire > now else { continue }
            out.append(ReminderSpec(id: "daily-\(offset)",
                                    title: "Anything spent today?",
                                    body: "Log it in a few seconds so your budgets stay right.",
                                    fire: fire))
        }
        return out
    }

    // MARK: - Apple Pay capture

    /// Called by the "Log purchase" action that a Wallet automation in Shortcuts runs after each tap.
    func logCapturedPurchase(amount: Double, merchant: String) {
        let category = StatementParser.guessCategory(merchant, isIncome: false)
        data.txns.append(Txn(kind: .expense, amount: amount, category: category, date: Date(), note: merchant))
        rescheduleReminders()
    }

    // MARK: - Categories

    var expenseCategories: [String] {
        return (data.customCategories ?? []) + Cat.spendingPicker
    }

    func isCustomCategory(_ name: String) -> Bool {
        return (data.customCategories ?? []).contains(name)
    }

    /// Adds a category; returns the name to select, or nil if it was empty.
    func addCustomCategory(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return nil }
        if let existing = expenseCategories.first(where: { $0.lowercased() == name.lowercased() }) {
            return existing
        }
        var list = data.customCategories ?? []
        list.append(String(name.prefix(24)))
        data.customCategories = list
        return list.last
    }

    func removeCustomCategory(_ name: String) {
        data.customCategories = (data.customCategories ?? []).filter { $0 != name }
    }

    // MARK: - Category budgets

    var categoryBudgets: [String: Double] { data.categoryBudgets ?? [:] }
    var rolloverOn: Bool { data.rolloverOn ?? true }

    func setCategoryBudgets(_ limits: [String: Double], rollover: Bool) {
        var d = data
        var starts = d.budgetStarts ?? [:]
        var budgets: [String: Double] = [:]
        for (category, amount) in limits where amount > 0 {
            budgets[category] = amount
            if starts[category] == nil { starts[category] = Date().startOfMonth }
        }
        for key in starts.keys where budgets[key] == nil {
            starts[key] = nil
        }
        d.categoryBudgets = budgets
        d.budgetStarts = starts
        d.rolloverOn = rollover
        data = d
    }

    func spent(in category: String, month: Date) -> Double {
        var total = 0.0
        for t in data.txns where t.kind == .expense && t.category == category
            && Calendar.current.isDate(t.date, equalTo: month, toGranularity: .month) {
            total += t.amount
        }
        return total
    }

    /// Limit, rolled-over leftover and spending for each budgeted category in a month.
    func budgetStatuses(for month: Date) -> [BudgetStatus] {
        let target = month.startOfMonth
        var out: [BudgetStatus] = []
        for (category, amount) in categoryBudgets where amount > 0 {
            var carry = 0.0
            if rolloverOn, let start = data.budgetStarts?[category]?.startOfMonth {
                var m = start
                var steps = 0
                while m < target && steps < 36 {
                    carry += amount - spent(in: category, month: m)
                    m = m.adding(months: 1)
                    steps += 1
                }
            }
            out.append(BudgetStatus(category: category, budget: amount, carry: carry,
                                    spent: spent(in: category, month: target)))
        }
        return out.sorted { $0.usedFraction > $1.usedFraction }
    }

    private func atNineAM(_ d: Date) -> Date? {
        return Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: d)
    }

    // MARK: - Sample data

    static func detectCurrency() -> String {
        let id = Locale.current.currency?.identifier ?? "USD"
        return Money.currencies.contains(id) ? id : "USD"
    }

    static func makeSample() -> AppData {
        let cal = Calendar.current
        let today = Date().startOfDay
        let d0 = cal.component(.day, from: today)
        let cur = detectCurrency()
        let scale: Double = cur == "INR" ? 25 : 1

        func r(_ n: Double) -> Double {
            return cur == "INR" ? (n * scale / 10).rounded() * 10 : n.rounded()
        }
        func ahead(_ n: Int) -> Int { return ((d0 - 1 + n) % 28) + 1 }
        func day(of monthStart: Date, _ d: Int) -> Date {
            return cal.date(byAdding: .day, value: d - 1, to: monthStart) ?? monthStart
        }

        let thisStart = today.startOfMonth
        let prevStart = thisStart.adding(months: -1)
        let since = thisStart.adding(months: -2)
        let thisKey = thisStart.monthKey
        let prevKey = prevStart.monthKey
        let overdueDay = d0 > 3 ? d0 - 3 : 28

        struct Def {
            var name: String
            var cat: String
            var amount: Double
            var day: Int
            var overdue: Bool = false
            var yearly: Bool = false
            var month: Int = 0
        }
        let nextMonth0 = (cal.component(.month, from: today)) % 12
        let defs: [Def] = [
            Def(name: "Rent", cat: "Rent & Housing", amount: r(1200), day: 1),
            Def(name: "Electricity", cat: "Electricity", amount: r(64), day: overdueDay, overdue: true),
            Def(name: "Home internet", cat: "Phone & Internet", amount: r(45), day: ahead(2)),
            Def(name: "Mobile plan", cat: "Phone & Internet", amount: r(22), day: ahead(6)),
            Def(name: "Streaming", cat: "Subscriptions", amount: r(15), day: ahead(9)),
            Def(name: "Health insurance", cat: "Insurance", amount: r(540), day: ahead(11), yearly: true, month: nextMonth0),
            Def(name: "Car loan EMI", cat: "Loans & EMI", amount: r(310), day: ahead(13)),
            Def(name: "Credit card", cat: "Credit card", amount: r(180), day: ahead(20))
        ]

        var bills: [Bill] = []
        var txns: [Txn] = []

        for d in defs {
            var b = Bill(name: d.name, amount: d.amount, category: d.cat,
                         freq: d.yearly ? .yearly : .monthly, day: d.day, month: d.month, since: since)
            if !d.yearly {
                if !(d.overdue && d0 <= 3) {
                    b.paid[prevKey] = true
                    txns.append(Txn(kind: .expense, amount: b.amount, category: b.category,
                                    date: day(of: prevStart, min(b.day, 28)), note: b.name + " (bill)",
                                    billRef: b.id.uuidString + "|" + prevKey))
                }
                if !d.overdue && b.day < d0 {
                    b.paid[thisKey] = true
                    txns.append(Txn(kind: .expense, amount: b.amount, category: b.category,
                                    date: day(of: thisStart, b.day), note: b.name + " (bill)",
                                    billRef: b.id.uuidString + "|" + thisKey))
                }
            }
            bills.append(b)
        }

        let spend: [(Int, String, String, Double)] = [
            (0, "Food", "Lunch", 9), (1, "Transport", "Metro top-up", 20), (2, "Food", "Groceries", 62),
            (3, "Shopping", "Headphones", 48), (4, "Entertainment", "Movie night", 24),
            (6, "Food", "Dinner out", 38), (7, "Health", "Pharmacy", 17), (9, "Food", "Groceries", 71),
            (10, "Transport", "Fuel", 45), (12, "Shopping", "Shoes", 80), (14, "Food", "Coffee & snacks", 12),
            (16, "Education", "Online course", 29), (34, "Food", "Groceries", 88),
            (38, "Shopping", "Clothes", 96), (41, "Transport", "Fuel", 52)
        ]
        for s in spend {
            txns.append(Txn(kind: .expense, amount: r(s.3), category: s.1,
                            date: today.adding(days: -s.0), note: s.2))
        }
        txns.append(Txn(kind: .income, amount: r(3400), category: "Income", date: thisStart, note: "Salary"))
        txns.append(Txn(kind: .income, amount: r(3400), category: "Income", date: prevStart, note: "Salary"))
        txns.append(Txn(kind: .income, amount: r(250), category: "Income", date: today.adding(days: -5), note: "Freelance"))

        let g1 = Goal(name: "Emergency fund", target: r(6000), saved: r(2400))
        let g2 = Goal(name: "Trip", target: r(1800), saved: r(650), targetDate: today.adding(months: 6))
        txns.append(Txn(kind: .saving, amount: r(200), category: "Savings", date: today.adding(days: -2),
                        note: g1.name, goalID: g1.id))

        var d = AppData()
        d.currency = cur
        d.budget = r(3000)
        d.isSample = true
        d.txns = txns
        d.bills = bills
        d.goals = [g1, g2]
        return d
    }
}

/// Schedules the local notifications (runs off the Store so it can use async APIs).
enum Reminders {
    static func apply(_ specs: [ReminderSpec]) async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        if specs.isEmpty { return }
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized
                || settings.authorizationStatus == .provisional else { return }
        // iOS keeps at most 64 pending notifications per app.
        for spec in specs.prefix(60) {
            let content = UNMutableNotificationContent()
            content.title = spec.title
            content.body = spec.body
            content.sound = .default
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: spec.fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let request = UNNotificationRequest(identifier: spec.id, content: content, trigger: trigger)
            try? await center.add(request)
        }
    }
}
