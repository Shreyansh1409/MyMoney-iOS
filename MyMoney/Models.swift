import Combine
import Foundation

enum TxnKind: String, Codable, Hashable {
    case expense, income, saving
}

enum BillFreq: String, Codable, Hashable {
    case monthly, yearly
}

struct Txn: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var kind: TxnKind
    var amount: Double
    var category: String
    var date: Date
    var note: String = ""
    /// Set when this expense was created by marking a bill as paid: "<billUUID>|<yyyy-MM>".
    var billRef: String? = nil
    /// Set when this entry was created by adding money to a savings goal.
    var goalID: UUID? = nil
    /// The wallet card it was paid with or paid into. nil = the main bank account.
    var accountID: UUID? = nil
}

/// A card in the Wallet: a second bank, a cash wallet, a Revolut account...
/// Works like the main account: balance confirmed at a moment + entries dated after it.
struct Account: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var style: Int = 0
    var last4: String = ""
    var balance: Double? = nil
    var balanceAt: Date? = nil
}

struct Bill: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var amount: Double
    var category: String
    var freq: BillFreq = .monthly
    var day: Int
    /// 0...11, only used when freq == .yearly
    var month: Int = 0
    /// Occurrences before this date are ignored (so a newly added bill is not instantly "overdue").
    var since: Date
    /// Keys are "yyyy-MM" of the due date.
    var paid: [String: Bool] = [:]
}

struct Goal: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var target: Double
    var saved: Double
    var targetDate: Date? = nil
}

struct AppData: Codable {
    var version: Int = 1
    var currency: String = "USD"
    var budget: Double = 0
    var isSample: Bool = false
    var remindersOn: Bool = true
    var reminderDaysBefore: Int = 1
    var txns: [Txn] = []
    var bills: [Bill] = []
    var goals: [Goal] = []
    /// Bank balance the user entered (or read from a statement) and when it was true.
    var accountBalance: Double? = nil
    var balanceAt: Date? = nil
    /// Balance = openingBalance + all money in - all money out.
    var openingBalance: Double? = nil
    /// Categories the user created, shown before the built-in ones.
    var customCategories: [String]? = nil
    /// Monthly limit per category, and the month each limit started (for rollover).
    var categoryBudgets: [String: Double]? = nil
    var budgetStarts: [String: Date]? = nil
    var rolloverOn: Bool? = nil
    /// Daily "log your spending" reminder; time is minutes after midnight.
    var dailyReminderOn: Bool? = nil
    var dailyReminderMinutes: Int? = nil
    /// Extra wallet cards and how the main account card looks.
    var accounts: [Account]? = nil
    var mainAccountName: String? = nil
    var mainAccountLast4: String? = nil
}

enum Cat {
    static let bills = ["Rent & Housing", "Electricity", "Water & Gas", "Phone & Internet",
                        "Subscriptions", "Insurance", "Loans & EMI", "Credit card", "Other"]
    static let spending = ["Food", "Transport", "Shopping", "Health", "Entertainment", "Education", "Other"]

    static var spendingPicker: [String] {
        return spending + bills.filter { !spending.contains($0) }
    }

    static var all: [String] {
        return bills + spending.filter { !bills.contains($0) } + ["Income", "Savings"]
    }

    /// 0...1 hue, stable per category name.
    static func hue(_ name: String) -> Double {
        let list = all
        let i = list.firstIndex(of: name) ?? list.count
        let degrees = (Double(i) * 360.0 / Double(list.count + 1) + 8.0).truncatingRemainder(dividingBy: 360.0)
        return degrees / 360.0
    }

    static func initials(_ name: String) -> String {
        let words = name.split(separator: " ").filter { $0.first?.isLetter == true }
        if words.count > 1, let a = words[0].first, let b = words[1].first {
            return String([a, b]).uppercased()
        }
        return String(name.prefix(2)).uppercased()
    }
}
