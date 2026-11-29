import Combine
import Foundation
import SwiftUI
import UIKit

extension Date {
    var startOfDay: Date { Calendar.current.startOfDay(for: self) }

    var startOfMonth: Date {
        let c = Calendar.current.dateComponents([.year, .month], from: self)
        return Calendar.current.date(from: c) ?? self
    }

    func adding(days: Int) -> Date {
        return Calendar.current.date(byAdding: .day, value: days, to: self) ?? self
    }

    func adding(months: Int) -> Date {
        return Calendar.current.date(byAdding: .month, value: months, to: self) ?? self
    }

    /// "yyyy-MM"
    var monthKey: String {
        let c = Calendar.current.dateComponents([.year, .month], from: self)
        let y = c.year ?? 0
        let m = c.month ?? 0
        return "\(y)-" + (m < 10 ? "0\(m)" : "\(m)")
    }

    /// Whole days from this date to `other`, ignoring time of day.
    func daysUntil(_ other: Date) -> Int {
        return Calendar.current.dateComponents([.day], from: self.startOfDay, to: other.startOfDay).day ?? 0
    }
}

func ordinal(_ n: Int) -> String {
    let tens = n % 100
    if tens >= 11 && tens <= 13 { return "\(n)th" }
    switch n % 10 {
    case 1: return "\(n)st"
    case 2: return "\(n)nd"
    case 3: return "\(n)rd"
    default: return "\(n)th"
    }
}

nonisolated enum Money {
    static let currencies = ["EUR", "USD", "GBP", "INR", "CHF", "CAD", "AUD", "NZD", "JPY", "CNY", "SEK", "NOK",
                             "DKK", "PLN", "CZK", "HUF", "RON", "TRY", "AED", "SAR", "SGD", "HKD", "ZAR", "BRL", "MXN"]

    static func format(_ value: Double, currency: String) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        switch currency {
        case "INR": f.locale = Locale(identifier: "en_IN")
        case "EUR": f.locale = Locale(identifier: "en_IE")
        case "GBP": f.locale = Locale(identifier: "en_GB")
        case "USD": f.locale = Locale(identifier: "en_US")
        default: f.locale = Locale.current
        }
        f.currencyCode = currency
        let rounded = (value * 100).rounded() / 100
        let whole = rounded == rounded.rounded()
        f.maximumFractionDigits = 2
        f.minimumFractionDigits = whole ? 0 : 2
        return f.string(from: NSNumber(value: rounded)) ?? "\(rounded)"
    }

    /// Reads amounts typed in any style: 2940,31 / 2.940,31 / 2940.31 / 1,25,000.00 / -16,66.
    static func parse(_ text: String) -> Double? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: " ", with: "")
        for symbol in ["€", "₹", "$", "£", "'"] {
            s = s.replacingOccurrences(of: symbol, with: "")
        }
        let negative = s.hasPrefix("-") || s.hasPrefix("−")
        s = String(s.filter { $0.isNumber || $0 == "." || $0 == "," })
        if s.isEmpty { return nil }

        var decimalSeparator: Character? = nil
        let lastDot = s.lastIndex(of: ".")
        let lastComma = s.lastIndex(of: ",")
        if let d = lastDot, let c = lastComma {
            decimalSeparator = d > c ? "." : ","
        } else if let index = lastDot ?? lastComma {
            let separator = s[index]
            let after = s[s.index(after: index)...]
            let count = s.filter { $0 == separator }.count
            // One separator followed by exactly three digits (2.940) is a thousands mark.
            if count == 1 && after.count != 3 { decimalSeparator = separator }
        }

        var whole = s
        var fraction = ""
        if let separator = decimalSeparator, let index = s.lastIndex(of: separator) {
            whole = String(s[..<index])
            fraction = String(s[s.index(after: index)...])
        }
        let wholeDigits = String(whole.filter { $0.isNumber })
        let fractionDigits = String(fraction.filter { $0.isNumber })
        let number = (wholeDigits.isEmpty ? "0" : wholeDigits) + (fractionDigits.isEmpty ? "" : "." + fractionDigits)
        guard let value = Double(number) else { return nil }
        return negative ? -value : value
    }
}

enum Theme {
    static let accent = Color(red: 0.153, green: 0.267, blue: 0.91)

    static let hero = Color(UIColor { traits in
        if traits.userInterfaceStyle == .dark {
            return UIColor(red: 0.14, green: 0.20, blue: 0.47, alpha: 1)
        }
        return UIColor(red: 0.12, green: 0.23, blue: 0.84, alpha: 1)
    })

    static let cardBackground = Color(.secondarySystemGroupedBackground)
    static let screenBackground = Color(.systemGroupedBackground)
}
