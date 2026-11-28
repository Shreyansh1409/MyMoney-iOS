import Combine
import Foundation
import PDFKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import Vision

// MARK: - Results

nonisolated struct ParsedTxn: Identifiable, Sendable {
    let id = UUID()
    var date: Date
    var name: String
    var amount: Double
    var isIncome: Bool
    var category: String
}

nonisolated enum StatementStatus: Sendable {
    case ok, locked, wrongPassword, unreadable, noTransactions
}

nonisolated struct StatementResult: Sendable {
    var status: StatementStatus
    var rows: [ParsedTxn]
    var usedOCR: Bool
    var closingBalance: Double? = nil
    var closingDate: Date? = nil
}

nonisolated struct StatementExtract: Sendable {
    var rows: [ParsedTxn]
    var closingBalance: Double?
    var closingDate: Date?
}

/// A transaction line before its direction and name are settled.
nonisolated struct RawStatementRow {
    var date: Date
    var name: String
    var amount: Double
    var sign: Int
    var explicitSign: Bool
    var lowerLine: String
    var extras: [String]
}

nonisolated struct StatementRule: Sendable {
    let category: String
    let words: [String]
}

nonisolated struct StatementPatterns {
    let dmy: NSRegularExpression
    let iso: NSRegularExpression
    let dMonY: NSRegularExpression
    let monDY: NSRegularExpression
    let dm: NSRegularExpression
    let amount: NSRegularExpression
    let refs: NSRegularExpression

    static func make() -> StatementPatterns? {
        guard
            let dmy = try? NSRegularExpression(pattern: #"(?<!\d)(\d{1,2})[./-](\d{1,2})[./-](\d{4}|\d{2})(?!\d)"#),
            let iso = try? NSRegularExpression(pattern: #"(?<!\d)(\d{4})-(\d{1,2})-(\d{1,2})(?!\d)"#),
            let dMonY = try? NSRegularExpression(pattern: #"(?<!\d)(\d{1,2})\.?\s?([A-Za-zÄÖÜäöü]{3,9})\.?,?\s+(\d{4}|\d{2})(?!\d)"#),
            let monDY = try? NSRegularExpression(pattern: #"(?<![A-Za-z])([A-Za-z]{3,9})\.?\s+(\d{1,2}),?\s+(\d{4})(?!\d)"#),
            let dm = try? NSRegularExpression(pattern: #"(?<!\d)(\d{1,2})\.(\d{1,2})\.(?!\d)"#),
            let amount = try? NSRegularExpression(pattern: #"(?<![\d.,])([+\-−]\s?)?(?:€|\$|₹|£|EUR|INR|USD|GBP)?\s?(\d{1,3}(?:[.,']\d{3})+|\d{1,2}(?:,\d{2})+,\d{3}|\d+)([.,]\d{2})(?!\d)(\s?(?:CR|DR|Cr|Dr|H|S)\b|-(?!\w))?"#),
            let refs = try? NSRegularExpression(pattern: #"\b\d{6,}\b|\b(?:EUR|INR|USD|GBP)\b"#)
        else { return nil }
        return StatementPatterns(dmy: dmy, iso: iso, dMonY: dMonY, monDY: monDY, dm: dm, amount: amount, refs: refs)
    }
}

nonisolated struct FoundAmount {
    let range: NSRange
    let value: Double
    let sign: Int
}

nonisolated struct FoundDate {
    let range: NSRange
    let date: Date
}

// MARK: - Parser (runs off the main thread)

nonisolated enum StatementParser {

    static func parse(url: URL, password: String?) -> StatementResult {
        guard let doc = PDFDocument(url: url) else {
            return StatementResult(status: .unreadable, rows: [], usedOCR: false)
        }
        if doc.isLocked {
            guard let pw = password, !pw.isEmpty else {
                return StatementResult(status: .locked, rows: [], usedOCR: false)
            }
            if !doc.unlock(withPassword: pw) {
                return StatementResult(status: .wrongPassword, rows: [], usedOCR: false)
            }
        }
        let pageCount = min(doc.pageCount, 40)
        var lines: [String] = []
        var usedOCR = false
        for i in 0..<pageCount {
            guard let page = doc.page(at: i) else { continue }
            let text = page.string ?? ""
            if text.trimmingCharacters(in: .whitespacesAndNewlines).count > 20 {
                lines.append(contentsOf: text.components(separatedBy: .newlines))
            } else {
                usedOCR = true
                lines.append(contentsOf: ocrLines(page))
            }
        }
        var found = extract(lines)
        // Some PDFs store each column separately, which breaks rows apart.
        // Reading the page as an image keeps visual rows together, so try that.
        if found.rows.isEmpty && !usedOCR {
            var ocr: [String] = []
            for i in 0..<pageCount {
                if let page = doc.page(at: i) { ocr.append(contentsOf: ocrLines(page)) }
            }
            found = extract(ocr)
            usedOCR = !found.rows.isEmpty
        }
        return StatementResult(status: found.rows.isEmpty ? .noTransactions : .ok, rows: found.rows,
                               usedOCR: usedOCR, closingBalance: found.closingBalance,
                               closingDate: found.closingDate)
    }

    /// On-device text recognition, grouped back into visual lines.
    static func ocrLines(_ page: PDFPage) -> [String] {
        let bounds = page.bounds(for: .mediaBox)
        let size = CGSize(width: bounds.width * 2.5, height: bounds.height * 2.5)
        if size.width < 1 || size.height < 1 { return [] }
        let image = page.thumbnail(of: size, for: .mediaBox)
        guard let cg = image.cgImage else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }
        var pieces: [(y: CGFloat, x: CGFloat, text: String)] = []
        for observation in request.results ?? [] {
            guard let s = observation.topCandidates(1).first?.string else { continue }
            pieces.append((y: observation.boundingBox.midY, x: observation.boundingBox.minX, text: s))
        }
        pieces.sort { $0.y > $1.y }
        var lines: [String] = []
        var current: [(y: CGFloat, x: CGFloat, text: String)] = []
        var currentY: CGFloat = 0
        for p in pieces {
            if current.isEmpty || abs(p.y - currentY) < 0.008 {
                if current.isEmpty { currentY = p.y }
                current.append(p)
            } else {
                lines.append(current.sorted { $0.x < $1.x }.map { $0.text }.joined(separator: "  "))
                current = [p]
                currentY = p.y
            }
        }
        if !current.isEmpty {
            lines.append(current.sorted { $0.x < $1.x }.map { $0.text }.joined(separator: "  "))
        }
        return lines
    }

    static func extract(_ rawLines: [String]) -> StatementExtract {
        guard let p = StatementPatterns.make() else {
            return StatementExtract(rows: [], closingBalance: nil, closingDate: nil)
        }
        let today = Date()
        let oldest = Calendar.current.date(byAdding: .year, value: -3, to: today) ?? today
        let newest = today.addingTimeInterval(86400 * 2)
        var rows: [RawStatementRow] = []
        var lastBalance: Double? = nil
        var closing: Double? = nil
        var closingDate: Date? = nil
        var lastIndex: Int? = nil
        var continuation = 0

        for raw in rawLines {
            let line = raw.replacingOccurrences(of: "\u{00A0}", with: " ").trimmingCharacters(in: .whitespaces)
            if line.count < 3 { continue }
            let lower = line.lowercased()
            let dateHits = dates(in: line, p)
            let masked = NSMutableString(string: line)
            for h in dateHits {
                masked.replaceCharacters(in: h.range, with: String(repeating: " ", count: h.range.length))
            }
            let maskedText = masked as String
            let found = amounts(in: maskedText, p.amount)

            // Balance lines ("Kontostand", "Closing balance") are not transactions.
            if skipWords.contains(where: { lower.contains($0) }) {
                if let last = found.last {
                    let value = last.sign < 0 ? -last.value : last.value
                    lastBalance = value
                    closing = value
                    closingDate = dateHits.first?.date ?? rows.last?.date
                }
                lastIndex = nil
                continue
            }

            // Lines without a date or amount often hold the payee name of the row above.
            if dateHits.isEmpty || found.isEmpty {
                if let li = lastIndex, continuation < 2, dateHits.isEmpty, found.isEmpty,
                   line.count < 100, line.contains(where: { $0.isLetter }) {
                    let text = describe(line, removing: [], p)
                    if !text.isEmpty {
                        rows[li].extras.append(text)
                        continuation += 1
                    }
                } else if !dateHits.isEmpty {
                    lastIndex = nil
                }
                continue
            }
            guard let first = dateHits.first else { continue }
            if first.date < oldest || first.date > newest { continue }

            var value = 0.0
            var sign = 0
            var explicit = true
            if found.count >= 2 {
                let bal = found[found.count - 1]
                let balance = bal.sign < 0 ? -bal.value : bal.value
                let candidates = Array(found.dropLast())
                let pick = candidates.first(where: { $0.value > 0 }) ?? candidates[0]
                value = pick.value
                sign = pick.sign
                if let prev = lastBalance {
                    let delta = balance - prev
                    if abs(abs(delta) - value) < 0.02 {
                        sign = delta > 0 ? 1 : -1
                        explicit = false
                    }
                }
                lastBalance = balance
                closing = balance
                closingDate = first.date
            } else {
                value = found[0].value
                sign = found[0].sign
                // A balance seen before this row is an opening balance, not the closing one.
                closing = nil
                closingDate = nil
            }
            if value <= 0 { continue }
            rows.append(RawStatementRow(date: first.date,
                                        name: describe(maskedText, removing: found.map { $0.range }, p),
                                        amount: value,
                                        sign: sign,
                                        explicitSign: explicit && sign != 0,
                                        lowerLine: lower,
                                        extras: []))
            lastIndex = rows.count - 1
            continuation = 0
        }

        // Many banks (Sparkasse and others) write money out with a minus and money in with no sign.
        let negatives = rows.filter { $0.explicitSign && $0.sign < 0 }.count
        let positives = rows.filter { $0.explicitSign && $0.sign > 0 }.count
        let unsignedMeans = (negatives > 0 && positives == 0) ? 1 : -1

        var out: [ParsedTxn] = []
        for r in rows {
            var sign = r.sign
            if sign == 0 {
                if incomeWords.contains(where: { r.lowerLine.contains($0) }) {
                    sign = 1
                } else if expenseWords.contains(where: { r.lowerLine.contains($0) }) {
                    sign = -1
                } else {
                    sign = unsignedMeans
                }
            }
            let isIncome = sign > 0
            var name = r.name
            if isGeneric(name), let better = r.extras.first {
                name = better
            }
            if name.isEmpty { name = isIncome ? "Money in" : "Bank payment" }
            let categoryText = ([name] + r.extras).joined(separator: " ")
            out.append(ParsedTxn(date: r.date, name: name, amount: r.amount, isIncome: isIncome,
                                 category: guessCategory(categoryText, isIncome: isIncome)))
        }
        return StatementExtract(rows: out, closingBalance: closing, closingDate: closingDate)
    }

    /// Booking words such as "Lastschrift" say how money moved, not who it went to.
    static func isGeneric(_ name: String) -> Bool {
        let l = name.lowercased().trimmingCharacters(in: .whitespaces)
        if l.isEmpty { return true }
        if genericWords.contains(l) { return true }
        let words = l.split(separator: " ").count
        return words <= 2 && genericWords.contains(where: { l.hasPrefix($0) })
    }

    static let expenseWords: [String] = [
        "lastschrift", "kartenzahlung", "debitk", "card payment", "payment to", "abbuchung",
        "entgelt", "bargeldauszahlung", "auszahlung", "withdrawal", "purchase"
    ]

    static let genericWords: [String] = [
        "lastschrift", "sepa-lastschrift", "basislastschrift", "kartenzahlung", "überweisung",
        "ueberweisung", "sepa-überweisung", "echtzeitüberweisung", "echtzeit-überweisung",
        "gutschrift", "überweisungsgutschrift", "dauerauftrag", "debitk", "debitkarte", "sepa",
        "card payment", "payment", "transfer", "umbuchung", "bargeldauszahlung", "entgelt",
        "bank payment", "money in", "folgelastschrift", "erstlastschrift"
    ]

    static func amounts(in line: String, _ re: NSRegularExpression) -> [FoundAmount] {
        let ns = line as NSString
        var out: [FoundAmount] = []
        for m in re.matches(in: line, range: NSRange(location: 0, length: ns.length)) {
            let signText = m.range(at: 1).location != NSNotFound ? ns.substring(with: m.range(at: 1)) : ""
            let intText = ns.substring(with: m.range(at: 2))
            let decText = ns.substring(with: m.range(at: 3))
            let suffix = m.range(at: 4).location != NSNotFound
                ? ns.substring(with: m.range(at: 4)).trimmingCharacters(in: .whitespaces).uppercased()
                : ""
            let digits = String(intText.filter { $0.isNumber })
            let dec = String(decText.filter { $0.isNumber })
            guard let v = Double(digits + "." + dec) else { continue }
            var sign = 0
            if signText.contains("-") || signText.contains("−") {
                sign = -1
            } else if signText.contains("+") {
                sign = 1
            } else if suffix == "CR" || suffix == "H" {
                sign = 1
            } else if suffix == "DR" || suffix == "S" || suffix == "-" {
                sign = -1
            }
            out.append(FoundAmount(range: m.range, value: v, sign: sign))
        }
        return out
    }

    static func dates(in line: String, _ p: StatementPatterns) -> [FoundDate] {
        let ns = line as NSString
        let full = NSRange(location: 0, length: ns.length)
        var hits: [FoundDate] = []

        func text(_ m: NSTextCheckingResult, _ i: Int) -> String {
            let r = m.range(at: i)
            return r.location == NSNotFound ? "" : ns.substring(with: r)
        }

        for m in p.dmy.matches(in: line, range: full) {
            var d = Int(text(m, 1)) ?? 0
            var mo = Int(text(m, 2)) ?? 0
            if mo > 12 && d <= 12 { swap(&d, &mo) }
            if let date = makeDate(year(text(m, 3)), mo, d) { hits.append(FoundDate(range: m.range, date: date)) }
        }
        for m in p.iso.matches(in: line, range: full) {
            if let date = makeDate(Int(text(m, 1)) ?? 0, Int(text(m, 2)) ?? 0, Int(text(m, 3)) ?? 0) {
                hits.append(FoundDate(range: m.range, date: date))
            }
        }
        for m in p.dMonY.matches(in: line, range: full) {
            if let mo = monthNumber(text(m, 2)),
               let date = makeDate(year(text(m, 3)), mo, Int(text(m, 1)) ?? 0) {
                hits.append(FoundDate(range: m.range, date: date))
            }
        }
        for m in p.monDY.matches(in: line, range: full) {
            if let mo = monthNumber(text(m, 1)),
               let date = makeDate(Int(text(m, 3)) ?? 0, mo, Int(text(m, 2)) ?? 0) {
                hits.append(FoundDate(range: m.range, date: date))
            }
        }
        for m in p.dm.matches(in: line, range: full) {
            let d = Int(text(m, 1)) ?? 0
            let mo = Int(text(m, 2)) ?? 0
            let thisYear = Calendar.current.component(.year, from: Date())
            if var date = makeDate(thisYear, mo, d) {
                if date > Date().addingTimeInterval(86400 * 2), let earlier = makeDate(thisYear - 1, mo, d) {
                    date = earlier
                }
                hits.append(FoundDate(range: m.range, date: date))
            }
        }

        hits.sort { $0.range.location < $1.range.location }
        var result: [FoundDate] = []
        for h in hits {
            if let last = result.last, NSIntersectionRange(last.range, h.range).length > 0 { continue }
            result.append(h)
        }
        return result
    }

    static func year(_ s: String) -> Int {
        let y = Int(s) ?? 0
        return s.count == 2 ? 2000 + y : y
    }

    static func monthNumber(_ s: String) -> Int? {
        let key = String(s.lowercased().prefix(3))
        let map: [String: Int] = ["jan": 1, "feb": 2, "mar": 3, "mär": 3, "mae": 3, "apr": 4, "may": 5, "mai": 5,
                                  "jun": 6, "jul": 7, "aug": 8, "sep": 9, "oct": 10, "okt": 10, "nov": 11,
                                  "dec": 12, "dez": 12]
        return map[key]
    }

    static func makeDate(_ y: Int, _ m: Int, _ d: Int) -> Date? {
        guard y >= 2000, y <= 2100, m >= 1, m <= 12, d >= 1, d <= 31 else { return nil }
        let cal = Calendar.current
        guard let date = cal.date(from: DateComponents(year: y, month: m, day: d)) else { return nil }
        // Rejects impossible dates such as 31.02.
        if cal.component(.day, from: date) != d { return nil }
        return date
    }

    static func describe(_ masked: String, removing ranges: [NSRange], _ p: StatementPatterns) -> String {
        let m = NSMutableString(string: masked)
        for r in ranges.sorted(by: { $0.location > $1.location }) {
            m.replaceCharacters(in: r, with: " ")
        }
        var s = m as String
        s = p.refs.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length),
                                            withTemplate: " ")
        s = s.components(separatedBy: .whitespaces).filter { !$0.isEmpty }.joined(separator: " ")
        let edges = CharacterSet(charactersIn: " -–|/:*·,;")
        s = s.trimmingCharacters(in: edges)
        let lower = s.lowercased()
        for prefix in prefixes where lower.hasPrefix(prefix) {
            s = String(s.dropFirst(prefix.count))
            break
        }
        s = s.trimmingCharacters(in: edges)
        if s.count > 60 { s = String(s.prefix(60)) }
        return s
    }

    static func guessCategory(_ name: String, isIncome: Bool) -> String {
        if isIncome { return "Income" }
        let lower = name.lowercased()
        let tokens = Set(lower.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty })
        for rule in rules {
            for word in rule.words {
                let simple = word.allSatisfy { $0.isLetter || $0.isNumber }
                if word.count <= 3 && simple {
                    if tokens.contains(word) { return rule.category }
                } else if lower.contains(word) {
                    return rule.category
                }
            }
        }
        return "Other"
    }

    static let skipWords: [String] = [
        "opening balance", "closing balance", "anfangssaldo", "endsaldo", "kontostand", "saldo",
        "alter kontostand", "neuer kontostand",
        "brought forward", "carried forward", "übertrag", "statement period", "balance as on",
        "total debit", "total credit", "total amount", "summe", "gesamtbetrag"
    ]

    static let incomeWords: [String] = [
        "gutschrift", "salary", "gehalt", "lohn", "payroll", "refund", "erstattung", "zinsen",
        "interest", "dividend", "eingang", "deposit", "received", "money in", "cashback",
        "neft cr", "imps cr", "upi cr", "by transfer", "money added"
    ]

    static let prefixes: [String] = [
        "card payment to ", "payment to ", "payment from ", "transfer to ", "transfer from ",
        "money added from ", "kartenzahlung ", "lastschrift ", "gutschrift ", "dauerauftrag ",
        "überweisung ", "ueberweisung ", "pos ", "upi-", "upi/", "neft-", "imps-", "ach-"
    ]

    static let rules: [StatementRule] = [
        StatementRule(category: "Subscriptions", words: ["netflix", "spotify", "apple.com/bill", "icloud", "youtube",
                                                         "prime video", "amazon prime", "disney", "hotstar", "chatgpt",
                                                         "openai", "anthropic", "claude.ai", "google one", "adobe",
                                                         "audible", "patreon", "rundfunk"]),
        StatementRule(category: "Food", words: ["uber eats", "rewe", "lidl", "aldi", "edeka", "kaufland", "netto",
                                                "penny", "norma", "tegut", "globus", "restaurant", "cafe", "café",
                                                "coffee", "starbucks", "mcdonald", "burger", "pizza", "kebab", "döner",
                                                "bäckerei", "backerei", "bakery", "swiggy", "zomato", "bigbasket",
                                                "blinkit", "zepto", "dmart", "instamart", "lieferando", "wolt",
                                                "domino", "kfc", "subway", "supermarket", "supermarkt", "grocery",
                                                "lebensmittel"]),
        StatementRule(category: "Transport", words: ["uber", "bolt", "deutsche bahn", "db", "bvg", "mvg", "hvv",
                                                     "rmv", "flixbus", "flixtrain", "lufthansa", "ryanair",
                                                     "eurowings", "easyjet", "indigo", "air india", "irctc", "ola",
                                                     "rapido", "shell", "aral", "esso", "jet", "totalenergies",
                                                     "tankstelle", "petrol", "fuel", "parking", "parken", "taxi",
                                                     "sixt", "tier", "lime"]),
        StatementRule(category: "Phone & Internet", words: ["vodafone", "telekom", "o2", "airtel", "jio", "congstar",
                                                            "1&1", "1und1", "telefonica", "bsnl", "broadband",
                                                            "mobilfunk", "internet"]),
        StatementRule(category: "Electricity", words: ["stadtwerke", "strom", "vattenfall", "e.on", "eon", "enbw",
                                                       "electricity", "power bill", "bescom", "tata power",
                                                       "adani electricity", "msedcl", "energie"]),
        StatementRule(category: "Water & Gas", words: ["wasser", "water", "gas", "erdgas", "indane", "bharat gas"]),
        StatementRule(category: "Rent & Housing", words: ["miete", "rent", "wohnung", "hausverwaltung", "nebenkosten",
                                                          "housing", "landlord", "vermieter"]),
        StatementRule(category: "Insurance", words: ["versicherung", "insurance", "allianz", "axa", "huk", "ergo",
                                                     "lic", "techniker", "aok", "barmer", "dak", "policy"]),
        StatementRule(category: "Loans & EMI", words: ["emi", "kredit", "loan", "darlehen", "finanzierung",
                                                       "bajaj finance"]),
        StatementRule(category: "Credit card", words: ["credit card", "kreditkarte", "card bill", "amex",
                                                       "american express", "barclaycard"]),
        StatementRule(category: "Shopping", words: ["paypal", "amazon", "amzn", "zalando", "ikea", "h&m", "zara", "primark",
                                                    "flipkart", "myntra", "ajio", "ebay", "otto", "mediamarkt",
                                                    "media markt", "saturn", "decathlon", "apple store", "temu",
                                                    "shein", "aliexpress", "dm-drogerie", "dm drogerie", "rossmann",
                                                    "tk maxx"]),
        StatementRule(category: "Health", words: ["apotheke", "pharmacy", "pharma", "arzt", "doctor", "klinik",
                                                  "clinic", "hospital", "dental", "zahnarzt", "physio", "fitness",
                                                  "gym", "mcfit", "apollo", "1mg", "pharmeasy", "netmeds"]),
        StatementRule(category: "Entertainment", words: ["kino", "cinema", "cinemaxx", "pvr", "inox", "bookmyshow",
                                                         "steam", "playstation", "xbox", "nintendo", "eventim",
                                                         "ticketmaster", "concert"]),
        StatementRule(category: "Education", words: ["udemy", "coursera", "university", "universität", "hochschule",
                                                     "school", "schule", "tuition", "byju", "unacademy", "thalia"])
    ]
}

// MARK: - Screens

struct ReviewRow: Identifiable {
    var parsed: ParsedTxn
    var include: Bool
    let duplicate: Bool
    let billName: String?
    var id: UUID { parsed.id }
}

struct StatementImportView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var sync: BackupManager
    @Environment(\.dismiss) private var dismiss

    enum Phase: Equatable { case start, working, needsPassword, review }

    @State private var phase: Phase = .start
    @State private var picking = false
    @State private var fileURL: URL? = nil
    @State private var password = ""
    @State private var message: String? = nil
    @State private var rows: [ReviewRow] = []
    @State private var usedOCR = false
    @State private var closingBalance: Double? = nil
    @State private var closingDate: Date? = nil
    @State private var useClosing = true
    @State private var alreadyCounted = true

    private var selectedCount: Int { rows.filter { $0.include }.count }

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .start: startView
                case .working: workingView
                case .needsPassword: passwordView
                case .review: reviewView
                }
            }
            .animation(.spring(response: 0.45, dampingFraction: 0.85), value: phase)
            .navigationTitle("Import statement")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        cleanup()
                        dismiss()
                    }
                }
                if phase == .review {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add \(selectedCount)") { importSelected() }
                            .disabled(selectedCount == 0)
                    }
                }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.pdf, .commaSeparatedText, .tabSeparatedText, .plainText], allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let url = urls.first {
                    start(url)
                }
            }
        }
    }

    // MARK: Phases

    private var startView: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 56, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .symbolEffect(.pulse)
                    .padding(.top, 24)
                Text("Add a month from your bank statement")
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                Text("Pick the PDF statement or CSV export from your bank. In Sparkasse online banking, Umsätze > Export > CSV-CAMT gives the most exact result. MyMoney finds every payment and incoming amount with its date and name, guesses the category, and lets you check the list before anything is added.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 12) {
                    Label("Money coming in becomes income, money going out becomes expenses", systemImage: "arrow.left.arrow.right")
                    Label("Entries already in the app are skipped", systemImage: "square.on.square")
                    Label("Payments matching a bill mark that bill as paid", systemImage: "checkmark.seal")
                    Label("Read on this device. Nothing is uploaded.", systemImage: "lock.shield")
                }
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                Button {
                    picking = true
                } label: {
                    Label("Choose PDF or CSV", systemImage: "doc.badge.plus")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                if let message = message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(20)
            .readableWidth()
        }
        .background(Theme.screenBackground)
        .transition(.opacity)
    }

    private var workingView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.large)
            Text("Reading your statement…")
                .font(.headline)
            Text("Scanned pages take a little longer.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.screenBackground)
        .transition(.opacity)
    }

    private var passwordView: some View {
        Form {
            Section(header: Text("This PDF is locked"),
                    footer: Text("Banks often use your date of birth, customer ID or part of your name as the statement password.")) {
                SecureField("PDF password", text: $password)
                Button("Unlock and read") { run(password: password) }
                    .disabled(password.isEmpty)
            }
            if let message = message {
                Section { Text(message).foregroundStyle(.red) }
            }
        }
        .transition(.opacity)
    }

    private var reviewView: some View {
        let chosen = rows.filter { $0.include }
        let inTotal = chosen.filter { $0.parsed.isIncome }.reduce(0) { $0 + $1.parsed.amount }
        let outTotal = chosen.filter { !$0.parsed.isIncome }.reduce(0) { $0 + $1.parsed.amount }
        let duplicates = rows.filter { $0.duplicate }.count
        var note = "Swipe left on a row to switch it between income and expense. Tap the category to change it."
        if duplicates > 0 {
            note = "\(duplicates) already in the app \(duplicates == 1 ? "is" : "are") unticked. " + note
        }
        if usedOCR {
            note += " This PDF was read with text recognition, so please check the amounts."
        }
        let finalNote = note
        return List {
            Section {
                HStack(spacing: 10) {
                    summaryTile("Coming in", inTotal, .green)
                    summaryTile("Going out", outTotal, .primary)
                }
                .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                .listRowBackground(Color.clear)
            } footer: {
                Text(finalNote)
            }
            if closingBalance == nil && store.currentBalance != nil {
                Section {
                    Toggle(isOn: $alreadyCounted) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Already in my bank balance")
                                .font(.subheadline.weight(.semibold))
                            Text("On: your balance stays the same, because these payments already happened.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(DS.mint)
                }
            }
            if let closing = closingBalance {
                Section {
                    Toggle(isOn: $useClosing) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Set account balance to \(store.money(closing))")
                                .font(.subheadline.weight(.semibold))
                            if let date = closingDate {
                                Text("From the statement, \(date.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .tint(DS.mint)
                }
            }
            Section("\(rows.count) found") {
                ForEach($rows) { $row in
                    ReviewRowView(row: $row)
                }
            }
        }
        .transition(.opacity)
    }

    private func summaryTile(_ title: String, _ value: Double, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(store.money(value))
                .font(.title3.bold())
                .monospacedDigit()
                .foregroundStyle(tint)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: Work

    private func start(_ url: URL) {
        message = nil
        password = ""
        let started = url.startAccessingSecurityScopedResource()
        defer { if started { url.stopAccessingSecurityScopedResource() } }
        cleanup()
        let ext = url.pathExtension.isEmpty ? "pdf" : url.pathExtension.lowercased()
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + ext)
        do {
            try FileManager.default.copyItem(at: url, to: copy)
        } catch {
            message = "Could not open that file."
            return
        }
        fileURL = copy
        run(password: nil)
    }

    private func run(password: String?) {
        guard let url = fileURL else { return }
        message = nil
        phase = .working
        Task {
            let isPDF = url.pathExtension.lowercased() == "pdf"
            let result = await Task.detached {
                isPDF ? StatementParser.parse(url: url, password: password) : CSVStatementParser.parse(url: url)
            }.value
            handle(result)
        }
    }

    private func handle(_ result: StatementResult) {
        usedOCR = result.usedOCR
        closingBalance = result.closingBalance
        closingDate = result.closingDate
        useClosing = result.closingBalance != nil
        switch result.status {
        case .locked:
            phase = .needsPassword
        case .wrongPassword:
            message = "That password did not work. Try again."
            phase = .needsPassword
        case .unreadable:
            message = "That file could not be read as a PDF."
            phase = .start
        case .noTransactions:
            message = "No transactions were found in this file. Statements or CSV exports downloaded from your bank's website or app work best."
            phase = .start
        case .ok:
            rows = result.rows
                .sorted { $0.date > $1.date }
                .map { p in
                    let duplicate = store.isDuplicate(date: p.date, amount: p.amount, income: p.isIncome)
                    let bill = p.isIncome ? nil : store.billMatchName(amount: p.amount, date: p.date)
                    return ReviewRow(parsed: p, include: !duplicate, duplicate: duplicate, billName: bill)
                }
            phase = .review
        }
    }

    private func importSelected() {
        let chosen: [Txn] = rows.filter { $0.include }.map { r in
            Txn(kind: r.parsed.isIncome ? .income : .expense,
                amount: r.parsed.amount,
                category: r.parsed.isIncome ? "Income" : r.parsed.category,
                date: r.parsed.date,
                note: r.parsed.name)
        }
        let result = store.importStatement(chosen,
                                           closingBalance: useClosing ? closingBalance : nil,
                                           closingDate: closingDate,
                                           alreadyInBalance: alreadyCounted)
        var text = "Added \(result.added) \(result.added == 1 ? "entry" : "entries")"
        if result.bills > 0 {
            text += ", \(result.bills) \(result.bills == 1 ? "bill" : "bills") marked paid"
        }
        sync.show(Toast(icon: "doc.text.magnifyingglass", text: text))
        store.celebrationID += 1
        cleanup()
        dismiss()
    }

    private func cleanup() {
        if let url = fileURL {
            try? FileManager.default.removeItem(at: url)
            fileURL = nil
        }
    }
}

struct ReviewRowView: View {
    @EnvironmentObject var store: Store
    @Binding var row: ReviewRow

    var body: some View {
        HStack(spacing: 12) {
            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { row.include.toggle() }
            } label: {
                Image(systemName: row.include ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(row.include ? Theme.accent : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(row.include ? "Skip this entry" : "Include this entry")

            VStack(alignment: .leading, spacing: 3) {
                Text(row.parsed.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text(row.parsed.date.formatted(.dateTime.day().month(.abbreviated).year()))
                    if row.parsed.isIncome {
                        Text("· Income")
                    } else {
                        Menu {
                            ForEach(store.expenseCategories, id: \.self) { c in
                                Button(c) { row.parsed.category = c }
                            }
                        } label: {
                            HStack(spacing: 2) {
                                Text("· " + row.parsed.category)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 9, weight: .semibold))
                            }
                        }
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if row.duplicate {
                    Label("Already in the app", systemImage: "exclamationmark.circle")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                if let bill = row.billName {
                    Label("Marks \(bill) as paid", systemImage: "checkmark.seal")
                        .font(.caption2)
                        .foregroundStyle(.green)
                }
            }
            Spacer(minLength: 6)
            Text((row.parsed.isIncome ? "+" : "−") + store.money(row.parsed.amount))
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(row.parsed.isIncome ? Color.green : Color.primary)
        }
        .opacity(row.include ? 1 : 0.5)
        .swipeActions(edge: .trailing) {
            Button {
                withAnimation {
                    row.parsed.isIncome.toggle()
                    row.parsed.category = StatementParser.guessCategory(row.parsed.name, isIncome: row.parsed.isIncome)
                }
            } label: {
                Label(row.parsed.isIncome ? "Make expense" : "Make income", systemImage: "arrow.up.arrow.down")
            }
            .tint(.indigo)
        }
    }
}
