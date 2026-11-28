import Charts
import Combine
import SwiftUI

struct SpendingView: View {
    @EnvironmentObject var store: Store
    let open: (SheetKind) -> Void
    @State private var offset = 0
    @State private var query = ""

    private var month: Date {
        return Date().startOfMonth.adding(months: offset)
    }

    var body: some View {
        let m = month
        let stats = store.stats(for: m)
        let previous = store.stats(for: m.adding(months: -1))
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let list = q.isEmpty
            ? store.txns(in: m)
            : store.data.txns
                .filter { $0.note.lowercased().contains(q) || $0.category.lowercased().contains(q) }
                .sorted { $0.date > $1.date }
        let days = Array(Set(list.map { $0.date.startOfDay })).sorted(by: >)
        let top = stats.byCategory.first?.amount ?? 1

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.m) {
                    monthNav(m).staggerIn(0)

                    Card {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Spent")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                CountingMoney(target: stats.spent, font: DS.figure(34))
                            }
                            Spacer()
                            comparisonChip(now: stats.spent, before: previous.spent)
                        }
                        HStack(spacing: DS.Space.s) {
                            miniStat("Money in", stats.income, DS.mint, "arrow.down.left")
                            miniStat("Saved", stats.saved, DS.violet, "target")
                        }
                    }
                    .staggerIn(1)

                    SectionHeader(title: "Budgets",
                                  actionTitle: store.categoryBudgets.isEmpty ? "Set up" : "Edit",
                                  action: { open(.budgets) })
                        .staggerIn(2)
                    BudgetsCard(month: m, onEdit: { open(.budgets) })
                        .staggerIn(2)

                    SectionHeader(title: "Where it went")
                        .staggerIn(2)
                    Card {
                        if stats.byCategory.isEmpty {
                            EmptyNote(symbol: "chart.pie", text: "No spending logged for this month.")
                        } else {
                            SpendingDonut(rows: stats.byCategory, total: stats.spent)
                                .padding(.vertical, 4)
                            ForEach(stats.byCategory) { row in
                                BarRow(name: row.name, amount: row.amount, maxAmount: top,
                                       share: stats.spent > 0 ? row.amount / stats.spent : 0,
                                       tint: categoryColor(row.name))
                            }
                        }
                    }
                    .staggerIn(2)

                    SectionHeader(title: "Transactions", actionTitle: "Import PDF", action: { open(.importStatement) })
                        .staggerIn(3)
                    if list.isEmpty {
                        Card {
                            EmptyNote(symbol: "tray", text: "Nothing here yet. Tap + to log an entry, or import a bank statement.")
                        }
                        .staggerIn(3)
                    }
                    ForEach(days, id: \.self) { day in
                        let rows = list.filter { $0.date.startOfDay == day }
                        let dayOut = rows.filter { $0.kind == .expense }.reduce(0) { $0 + $1.amount }
                        VStack(alignment: .leading, spacing: DS.Space.xs) {
                            HStack {
                                Text(dayLabel(day))
                                    .font(.footnote.weight(.bold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                if dayOut > 0 {
                                    Text(store.money(dayOut))
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                            }
                            .padding(.horizontal, 6)
                            Card {
                                ForEach(rows) { t in
                                    VStack(spacing: DS.Space.s) {
                                        TxnRow(txn: t) { open(.editTxn(t.id)) }
                                        if t.id != rows.last?.id { Divider().padding(.leading, 50) }
                                    }
                                    .transition(.rowChange)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, DS.Space.m)
                .padding(.bottom, DS.Space.xl)
                .readableWidth()
                .id(offset)
                .transition(.opacity.combined(with: .move(edge: .trailing)))
            }
            .background(Theme.screenBackground)
            .searchable(text: $query, prompt: "Search all entries")
            .navigationTitle("Spending")
            .toolbar { ScreenToolbar(open: open) }
            .sensoryFeedback(.selection, trigger: offset)
        }
    }

    private func dayLabel(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }

    private func comparisonChip(now: Double, before: Double) -> some View {
        Group {
            if before > 0 {
                let change = (now - before) / before * 100
                let pct = Int(abs(change).rounded())
                if change <= 0 {
                    Chip(text: "\(pct)% less than last month", color: DS.mint, symbol: "arrow.down")
                } else {
                    Chip(text: "\(pct)% more than last month", color: DS.warning, symbol: "arrow.up")
                }
            }
        }
    }

    private func miniStat(_ title: String, _ value: Double, _ tint: Color, _ symbol: String) -> some View {
        HStack(spacing: DS.Space.xs) {
            IconTile(symbol: symbol, color: tint, size: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                CountingMoney(target: value, font: DS.figure(15, .semibold))
            }
            Spacer(minLength: 0)
        }
        .padding(DS.Space.xs)
        .frame(maxWidth: .infinity)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: DS.Radius.inner, style: .continuous))
    }

    private func monthNav(_ m: Date) -> some View {
        HStack {
            Button {
                withAnimation(Motion.smooth) { offset -= 1 }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .glassCapsule()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Previous month")
            Spacer()
            Text(m.formatted(.dateTime.month(.wide).year()))
                .font(.title3.weight(.bold))
                .contentTransition(.numericText())
            Spacer()
            Button {
                withAnimation(Motion.smooth) { offset = min(0, offset + 1) }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .glassCapsule()
            }
            .buttonStyle(.plain)
            .disabled(offset >= 0)
            .opacity(offset >= 0 ? 0.35 : 1)
            .accessibilityLabel("Next month")
        }
        .padding(.top, 4)
    }
}

/// Ring chart of spending by category. Touch and drag around it: the slice under your
/// finger pops out and its amount shows in the middle.
struct SpendingDonut: View {
    @EnvironmentObject var store: Store
    let rows: [CategoryTotal]
    let total: Double
    @State private var grown = false
    @State private var selectedAngle: Double? = nil
    @State private var selectedName: String? = nil

    var body: some View {
        VStack(spacing: 8) {
            Chart(rows) { row in
                SectorMark(angle: .value("Amount", grown ? row.amount : 0.001),
                           innerRadius: .ratio(0.62),
                           outerRadius: .ratio(selectedName == row.name ? 1.0 : 0.9),
                           angularInset: 2)
                    .cornerRadius(6)
                    .foregroundStyle(categoryColor(row.name))
                    .opacity(selectedName == nil || selectedName == row.name ? 1 : 0.35)
            }
            .chartLegend(.hidden)
            .chartAngleSelection(value: $selectedAngle)
            .frame(height: 240)
            .overlay { centerLabel }
            Text("Touch and drag around the ring")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .onChange(of: selectedAngle) { _, newValue in
            var name: String? = nil
            if let value = newValue { name = category(at: value) }
            if name != selectedName {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { selectedName = name }
            }
        }
        .sensoryFeedback(.selection, trigger: selectedName)
        .onAppear {
            withAnimation(.spring(response: 1.0, dampingFraction: 0.85)) { grown = true }
        }
    }

    @ViewBuilder
    private var centerLabel: some View {
        VStack(spacing: 2) {
            if let name = selectedName, let row = rows.first(where: { $0.name == name }) {
                Text(name)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(store.money(row.amount))
                    .font(.title2.bold())
                    .monospacedDigit()
                Text("\(total > 0 ? Int((row.amount / total * 100).rounded()) : 0)% of spending")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Spent")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                CountingMoney(target: total, font: .title2.bold())
            }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.9)))
        .id(selectedName ?? "total")
    }

    private func category(at value: Double) -> String? {
        var running = 0.0
        for r in rows {
            running += r.amount
            if value <= running { return r.name }
        }
        return rows.last?.name
    }
}
