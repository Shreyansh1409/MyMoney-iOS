import Combine
import Foundation

/// Reads CSV exports from online banking (Sparkasse, Revolut and most others) by column name.
nonisolated enum CSVStatementParser {

    static let dateKeys = ["buchungstag", "buchungsdatum", "started date", "date", "datum", "booking date",
                           "transaction date", "completed date", "valutadatum", "wertstellung"]
    static let amountKeys = ["betrag", "amount", "umsatz", "betrag (eur)", "amount (eur)", "value"]
    static let debitKeys = ["soll", "debit", "withdrawal", "ausgang", "money out", "paid out"]
    static let creditKeys = ["haben", "credit", "deposit", "eingang", "money in", "paid in"]
    static let nameKeys = ["beguenstigter/zahlungspflichtiger", "begünstigter/zahlungspflichtiger",
                           "name zahlungsbeteiligter", "zahlungsempfänger", "zahlungsempfaenger", "auftraggeber",
                           "payee", "merchant", "counterparty", "description", "name"]
    static let purposeKeys = ["verwendungszweck", "reference", "purpose", "memo", "notes", "details"]
    static let kindKeys = ["buchungstext", "type", "transaction type", "umsatzart"]
    static let balanceKeys = ["saldo", "balance", "kontostand"]

    static func parse(url: URL) -> StatementResult {
        guard let raw = try? Data(contentsOf: url) else {
            return StatementResult(status: .unreadable, rows: [], usedOCR: false)
        }
        var text = String(data: raw, encoding: .utf8)
            ?? String(data: raw, encoding: .windowsCP1252)
            ?? String(data: raw, encoding: .isoLatin1)
            ?? ""
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        guard let p = StatementPatterns.make() else {
            return StatementResult(status: .unreadable, rows: [], usedOCR: false)
        }
        let lines = text.components(separatedBy: .newlines)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if lines.isEmpty {
            return StatementResult(status: .noTransactions, rows: [], usedOCR: false)
        }

        // The separator is whichever of ; , or tab appears most in the first lines.
        let sample = Array(lines.prefix(15))
        var delimiter: Character = ";"
        var bestCount = -1
        for d in [Character(";"), Character(","), Character("\t")] {
            let count = sample.reduce(0) { total, line in total + line.filter { $0 == d }.count }
            if count > bestCount {
                bestCount = count
                delimiter = d
            }
        }

        // The header is the first line naming a date column and an amount column.
        var headerIndex: Int? = nil
        var header: [String] = []
        for (i, line) in sample.enumerated() {
            let cells = splitRow(line, delimiter).map { $0.lowercased() }
            let hasAmount = column(cells, amountKeys) != nil
                || (column(cells, debitKeys) != nil && column(cells, creditKeys) != nil)
            if column(cells, dateKeys) != nil && hasAmount {
                headerIndex = i
                header = cells
                break
            }
        }
        guard let start = headerIndex else {
            return StatementResult(status: .noTransactions, rows: [], usedOCR: false)
        }

        let cDate = column(header, dateKeys)
        let cAmount = column(header, amountKeys)
        let cDebit = column(header, debitKeys)
        let cCredit = column(header, creditKeys)
        let cName = column(header, nameKeys)
        var cPurpose = column(header, purposeKeys)
        if cPurpose == cName { cPurpose = nil }
        let cKind = column(header, kindKeys)
        let cBalance = column(header, balanceKeys)

        let today = Date()
        let oldest = Calendar.current.date(byAdding: .year, value: -3, to: today) ?? today
        let newest = today.addingTimeInterval(86400 * 2)
        var rows: [ParsedTxn] = []
        var closing: Double? = nil
        var closingDate: Date? = nil

        for line in lines.dropFirst(start + 1) {
            let r = splitRow(line, delimiter)
            func cell(_ index: Int?) -> String {
                guard let i = index, i < r.count else { return "" }
                return r[i]
            }
            let lowered = r.map { $0.lowercased() }
            if lowered.contains("reverted") || lowered.contains("declined") || lowered.contains("failed") { continue }

            guard let date = StatementParser.dates(in: cell(cDate), p).first?.date else { continue }
            if date < oldest || date > newest { continue }

            var amount: Double? = nil
            if cAmount != nil { amount = Money.parse(cell(cAmount)) }
            if amount == nil {
                let debit = Money.parse(cell(cDebit)) ?? 0
                let credit = Money.parse(cell(cCredit)) ?? 0
                if credit != 0 {
                    amount = abs(credit)
                } else if debit != 0 {
                    amount = -abs(debit)
                }
            }
            guard let value = amount, value != 0 else { continue }

            let purpose = StatementParser.describe(cell(cPurpose), removing: [], p)
            var name = StatementParser.describe(cell(cName), removing: [], p)
            if name.isEmpty || StatementParser.isGeneric(name) { name = purpose }
            let isIncome = value > 0
            if name.isEmpty { name = isIncome ? "Money in" : "Bank payment" }

            if cBalance != nil, let balance = Money.parse(cell(cBalance)) {
                if closingDate == nil || date >= (closingDate ?? date) {
                    closing = balance
                    closingDate = date
                }
            }

            let categoryText = [name, purpose, cell(cKind)].joined(separator: " ")
            rows.append(ParsedTxn(date: date, name: name, amount: abs(value), isIncome: isIncome,
                                  category: StatementParser.guessCategory(categoryText, isIncome: isIncome)))
        }
        return StatementResult(status: rows.isEmpty ? .noTransactions : .ok, rows: rows, usedOCR: false,
                               closingBalance: closing, closingDate: closingDate)
    }

    /// Exact header match first, then "contains" for longer keys.
    static func column(_ header: [String], _ keys: [String]) -> Int? {
        for key in keys {
            if let i = header.firstIndex(of: key) { return i }
        }
        for key in keys where key.count >= 4 {
            if let i = header.firstIndex(where: { $0.contains(key) }) { return i }
        }
        return nil
    }

    /// Splits one CSV line, respecting "quoted; values" and "" escapes.
    static func splitRow(_ line: String, _ delimiter: Character) -> [String] {
        var out: [String] = []
        var current = ""
        var quoted = false
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "\"" {
                if quoted && i + 1 < chars.count && chars[i + 1] == "\"" {
                    current.append("\"")
                    i += 1
                } else {
                    quoted.toggle()
                }
            } else if c == delimiter && !quoted {
                out.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(c)
            }
            i += 1
        }
        out.append(current.trimmingCharacters(in: .whitespaces))
        return out
    }
}
