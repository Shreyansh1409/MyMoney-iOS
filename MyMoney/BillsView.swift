import Combine
import SwiftUI

struct BillsView: View {
    @EnvironmentObject var store: Store
    let open: (SheetKind) -> Void
    @State private var paidCount = 0
    @State private var segment = 0

    var body: some View {
        let today = Date().startOfDay
        let items = store.billItems()
        let overdue = items.filter { !$0.paid && $0.daysAway < 0 }
        let upcoming = store.nextPerBill(items)
        let thisWeek = upcoming.filter { $0.daysAway <= 7 }
        let later = upcoming.filter { $0.daysAway > 7 }
        let paidRecently = Array(items.filter { $0.paid && $0.daysAway <= 0 }.reversed().prefix(12))
        let month = monthTotals(today)
        let byType = typeTotals()
        let monthlyTotal = byType.reduce(0) { $0 + $1.amount }

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.m) {
                    summaryCard(month: month, today: today).staggerIn(0)

                    Picker("Show", selection: $segment.animation(Motion.snappy)) {
                        Text("Upcoming").tag(0)
                        Text("Paid").tag(1)
                        Text("All bills").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .staggerIn(1)

                    if segment == 0 {
                        if overdue.isEmpty && thisWeek.isEmpty && later.isEmpty {
                            Card {
                                EmptyNote(symbol: store.data.bills.isEmpty ? "calendar.badge.plus" : "checkmark.seal.fill",
                                          text: store.data.bills.isEmpty
                                              ? "No bills yet. Tap + and choose Bill."
                                              : "Nothing due in the next 45 days.")
                            }
                            .staggerIn(2)
                        }
                        group("Overdue", overdue, color: DS.danger, index: 2)
                        group("This week", thisWeek, color: .secondary, index: 3)
                        group("Later", later, color: .secondary, index: 4)
                    } else if segment == 1 {
                        if paidRecently.isEmpty {
                            Card { EmptyNote(symbol: "tray", text: "No bills paid in the last 45 days.") }
                        } else {
                            group("Paid recently", paidRecently, color: DS.mint, index: 2)
                        }
                    } else {
                        allBills.staggerIn(2)
                    }

                    if !byType.isEmpty {
                        SectionHeader(title: "What you pay for")
                            .staggerIn(5)
                        Card {
                            HStack(alignment: .firstTextBaseline) {
                                Text(store.money(monthlyTotal))
                                    .font(DS.figure(24))
                                    .monospacedDigit()
                                Text("a month")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            StackedBar(parts: byType)
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                                      alignment: .leading, spacing: 10) {
                                ForEach(byType) { row in
                                    HStack(spacing: 6) {
                                        Circle().fill(categoryColor(row.name)).frame(width: 8, height: 8)
                                        Text(row.name)
                                            .font(.caption.weight(.medium))
                                            .lineLimit(1)
                                        Spacer(minLength: 2)
                                        Text(store.money(row.amount))
                                            .font(.caption.weight(.semibold))
                                            .monospacedDigit()
                                    }
                                }
                            }
                            .padding(.top, 2)
                            Text("Yearly bills are counted as one twelfth per month.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .staggerIn(5)
                    }
                }
                .padding(.horizontal, DS.Space.m)
                .padding(.bottom, DS.Space.xl)
                .readableWidth()
            }
            .background(Theme.screenBackground)
            .navigationTitle("Bills")
            .toolbar { ScreenToolbar(open: open) }
            .sensoryFeedback(.success, trigger: paidCount)
            .sensoryFeedback(.selection, trigger: segment)
        }
    }

    private func summaryCard(month: (total: Double, paid: Double), today: Date) -> some View {
        let fraction = month.total > 0 ? month.paid / month.total : 0
        let left = max(0, month.total - month.paid)
        return Card {
            HStack(spacing: DS.Space.m) {
                ZStack {
                    RingView(progress: fraction, lineWidth: 10, colors: [DS.mint, Theme.accent],
                             track: Color(.tertiarySystemFill))
                    Image(systemName: fraction >= 1 && month.total > 0 ? "checkmark" : "calendar")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(fraction >= 1 && month.total > 0 ? DS.mint : Color.secondary)
                        .contentTransition(.symbolEffect(.replace))
                }
                .frame(width: 78, height: 78)
                VStack(alignment: .leading, spacing: 4) {
                    Text(today.formatted(.dateTime.month(.wide)))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        CountingMoney(target: month.paid, font: DS.figure(28))
                        Text("paid")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    Text(left > 0 ? "\(store.money(left)) still to pay of \(store.money(month.total))" : "Everything is paid this month")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private func group(_ title: String, _ list: [BillItem], color: Color, index: Int) -> some View {
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Text(title.uppercased())
                    .font(.caption.weight(.bold))
                    .tracking(0.8)
                    .foregroundStyle(color)
                    .padding(.leading, 6)
                Card {
                    ForEach(list) { item in
                        VStack(spacing: DS.Space.s) {
                            BillRow(item: item) { toggle(item) }
                            if item.id != list.last?.id { Divider().padding(.leading, 50) }
                        }
                        .transition(.rowChange)
                    }
                }
            }
            .staggerIn(index)
        }
    }

    @ViewBuilder
    private var allBills: some View {
        if store.data.bills.isEmpty {
            Card { EmptyNote(symbol: "calendar.badge.plus", text: "No bills yet. Tap + and choose Bill.") }
        } else {
            let sorted = store.data.bills.sorted { $0.day < $1.day }
            Card {
                ForEach(sorted) { b in
                    VStack(spacing: DS.Space.s) {
                        Button { open(.editBill(b.id)) } label: {
                            HStack(spacing: DS.Space.s) {
                                CategoryAvatar(name: b.category)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(b.name).font(.body.weight(.semibold)).foregroundStyle(.primary)
                                    Text(freqLabel(b))
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                                Text(store.money(b.amount))
                                    .font(DS.figure(17, .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(.primary)
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressScale())
                        if b.id != sorted.last?.id { Divider().padding(.leading, 50) }
                    }
                }
            }
        }
    }

    private func toggle(_ item: BillItem) {
        withAnimation(Motion.smooth) {
            store.setPaid(item, !item.paid)
        }
        paidCount += 1
    }

    private func freqLabel(_ b: Bill) -> String {
        if b.freq == .yearly {
            let symbols = Calendar.current.shortMonthSymbols
            let name = (b.month >= 0 && b.month < symbols.count) ? symbols[b.month] : ""
            return "\(b.category) · Every year, \(b.day) \(name)"
        }
        return "\(b.category) · Every month on the \(ordinal(b.day))"
    }

    private func monthTotals(_ date: Date) -> (total: Double, paid: Double) {
        let start = date.startOfMonth
        let end = start.adding(months: 1).adding(days: -1)
        var total = 0.0
        var paid = 0.0
        for b in store.data.bills {
            for o in store.occurrences(of: b, from: start, to: end) {
                total += b.amount
                if b.paid[o.key] == true { paid += b.amount }
            }
        }
        return (total, paid)
    }

    private func typeTotals() -> [CategoryTotal] {
        var sums: [String: Double] = [:]
        for b in store.data.bills {
            sums[b.category, default: 0] += store.monthlyEquivalent(b)
        }
        return sums
            .map { CategoryTotal(name: $0.key, amount: $0.value) }
            .sorted { $0.amount > $1.amount }
    }
}
