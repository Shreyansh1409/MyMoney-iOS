import Combine
import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var sync: BackupManager
    let open: (SheetKind) -> Void
    let goTo: (AppTab) -> Void
    @State private var paidCount = 0

    var body: some View {
        let today = Date().startOfDay
        let stats = store.stats(for: today)
        let items = store.billItems()
        let overdue = items.filter { !$0.paid && $0.daysAway < 0 }
        let upcoming = store.nextPerBill(items)
        let comingUp = Array((overdue + upcoming).prefix(6))
        let daysInMonth = Calendar.current.range(of: .day, in: .month, for: today)?.count ?? 30
        let daysLeft = max(1, daysInMonth - Calendar.current.component(.day, from: today) + 1)
        let recent = Array(store.data.txns.sorted { $0.date > $1.date }.prefix(5))

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.m) {
                    Text("\(today.formatted(.dateTime.weekday(.wide).day().month(.wide))) · \(daysLeft) \(daysLeft == 1 ? "day" : "days") left")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                        .staggerIn(0)

                    if store.data.isSample {
                        sampleBanner.staggerIn(0)
                    }

                    BalanceHero(monthIn: stats.income,
                                monthOut: stats.spent,
                                billsDue: store.billsStillDueThisMonth,
                                onEditBalance: { open(.balance) },
                                onExplain: { open(.explain) })
                        .stretchOnPull()
                        .staggerIn(1)

                    MonthSpendCard(spent: stats.spent,
                                   budget: store.data.budget,
                                   daysLeft: daysLeft,
                                   monthName: today.formatted(.dateTime.month(.wide)),
                                   onSetBudget: { open(.settings) })
                        .staggerIn(2)

                    if !overdue.isEmpty {
                        overdueBanner(overdue).staggerIn(2)
                    }

                    SectionHeader(title: "Upcoming bills", actionTitle: "See all", action: { goTo(.bills) })
                        .staggerIn(2)
                    if comingUp.isEmpty {
                        Card {
                            EmptyNote(symbol: "checkmark.seal.fill", text: "All caught up. Add bills with the + button.")
                        }
                        .staggerIn(3)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: DS.Space.s) {
                                ForEach(comingUp) { item in
                                    BillTicket(item: item) { toggle(item) }
                                        .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                            content
                                                .scaleEffect(phase.isIdentity ? 1 : 0.92)
                                                .opacity(phase.isIdentity ? 1 : 0.6)
                                        }
                                        .transition(.rowChange)
                                }
                            }
                            .scrollTargetLayout()
                        }
                        .scrollTargetBehavior(.viewAligned)
                        .contentMargins(.horizontal, DS.Space.m, for: .scrollContent)
                        .padding(.horizontal, -DS.Space.m)
                        .staggerIn(3)
                    }

                    if !store.categoryBudgets.isEmpty {
                        SectionHeader(title: "Budgets", actionTitle: "See all", action: { goTo(.spending) })
                            .staggerIn(4)
                        BudgetsCard(month: today, limit: 3, onEdit: { open(.budgets) })
                            .staggerIn(4)
                    }

                    SectionHeader(title: "Savings goals", actionTitle: "See all", action: { goTo(.savings) })
                        .staggerIn(4)
                    Card {
                        if store.data.goals.isEmpty {
                            EmptyNote(symbol: "target", text: "No goals yet. Tap + and choose Savings goal.")
                        } else {
                            ForEach(Array(store.data.goals.prefix(3))) { goal in
                                GoalRowCompact(goal: goal)
                                if goal.id != store.data.goals.prefix(3).last?.id { Divider().padding(.leading, 58) }
                            }
                        }
                    }
                    .staggerIn(4)

                    SectionHeader(title: "Recent activity", actionTitle: "See all", action: { goTo(.spending) })
                        .staggerIn(5)
                    Card {
                        if recent.isEmpty {
                            EmptyNote(symbol: "tray", text: "Nothing logged yet. Tap + to add an expense.")
                        } else {
                            ForEach(recent) { t in
                                VStack(spacing: DS.Space.s) {
                                    TxnRow(txn: t) { open(.editTxn(t.id)) }
                                    if t.id != recent.last?.id { Divider().padding(.leading, 50) }
                                }
                                .transition(.rowChange)
                            }
                        }
                    }
                    .staggerIn(5)
                }
                .padding(.horizontal, DS.Space.m)
                .padding(.bottom, DS.Space.xl)
                .readableWidth()
            }
            .refreshable {
                await sync.load(force: false)
            }
            .background(Theme.screenBackground)
            .navigationTitle(today.formatted(.dateTime.month(.wide)))
            .toolbar { ScreenToolbar(open: open) }
            .sensoryFeedback(.success, trigger: paidCount)
        }
    }

    private func toggle(_ item: BillItem) {
        withAnimation(Motion.smooth) {
            store.setPaid(item, !item.paid)
        }
        paidCount += 1
    }

    private var sampleBanner: some View {
        HStack(spacing: DS.Space.s) {
            Image(systemName: "sparkles")
                .foregroundStyle(DS.warning)
            Text("Sample data")
                .font(.subheadline.weight(.semibold))
            Spacer()
            Button("Start fresh") {
                withAnimation(Motion.smooth) { store.eraseAll() }
            }
            .font(.subheadline.weight(.bold))
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, DS.Space.m)
        .padding(.vertical, DS.Space.s)
        .background(DS.warning.opacity(0.14), in: Capsule())
    }

    private func overdueBanner(_ overdue: [BillItem]) -> some View {
        let total = overdue.reduce(0) { $0 + $1.bill.amount }
        let label = "\(overdue.count) \(overdue.count == 1 ? "bill" : "bills") overdue · \(store.money(total))"
        return Button { goTo(.bills) } label: {
            HStack(spacing: DS.Space.s) {
                IconTile(symbol: "exclamationmark.triangle.fill", color: DS.danger, size: 30)
                    .symbolEffect(.pulse)
                Text(label)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(DS.danger)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .padding(DS.Space.s)
            .background(DS.danger.opacity(0.1), in: RoundedRectangle(cornerRadius: DS.Radius.inner, style: .continuous))
        }
        .buttonStyle(PressScale())
    }
}
