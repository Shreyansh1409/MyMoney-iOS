import Combine
import SwiftUI

struct SavingsView: View {
    @EnvironmentObject var store: Store
    let open: (SheetKind) -> Void

    var body: some View {
        let today = Date().startOfDay
        let stats = store.stats(for: today)
        let total = store.data.goals.reduce(0) { $0 + $1.saved }
        let target = store.data.goals.reduce(0) { $0 + $1.target }
        let overall = target > 0 ? total / target : 0
        let rate: Int? = stats.income > 0 ? Int((stats.saved / stats.income * 100).rounded()) : nil

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.m) {
                    hero(total: total, overall: overall, addedThisMonth: stats.saved, rate: rate, today: today)
                        .staggerIn(0)

                    SectionHeader(title: "Goals", actionTitle: "New goal", action: { open(.addGoal) })
                        .staggerIn(1)

                    if store.data.goals.isEmpty {
                        Card {
                            VStack(spacing: DS.Space.s) {
                                IconTile(symbol: "target", color: DS.violet, size: 52)
                                Text("Start your first goal")
                                    .font(.headline)
                                Text("An emergency fund, a trip, a new phone. Add money whenever you save and watch the ring fill up.")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                Button {
                                    open(.addGoal)
                                } label: {
                                    Label("New goal", systemImage: "plus")
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(DS.violet)
                                .padding(.top, 4)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, DS.Space.s)
                        }
                        .staggerIn(2)
                    } else {
                        ForEach(Array(store.data.goals.enumerated()), id: \.element.id) { index, goal in
                            GoalCard(goal: goal,
                                     onAdd: { open(.contribute(goal.id)) },
                                     onEdit: { open(.editGoal(goal.id)) })
                                .transition(.rowChange)
                                .staggerIn(2 + min(index, 4))
                        }
                    }
                }
                .padding(.horizontal, DS.Space.m)
                .padding(.bottom, DS.Space.xl)
                .readableWidth()
            }
            .background(Theme.screenBackground)
            .navigationTitle("Savings")
            .toolbar { ScreenToolbar(open: open) }
        }
    }

    private func hero(total: Double, overall: Double, addedThisMonth: Double, rate: Int?, today: Date) -> some View {
        HStack(alignment: .center, spacing: DS.Space.m) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Saved across all goals")
                    .font(.subheadline.weight(.semibold))
                    .opacity(0.85)
                CountingMoney(target: total, font: DS.figure(40))
                Text("\(store.money(addedThisMonth)) added in \(today.formatted(.dateTime.month(.wide)))")
                    .font(.footnote.weight(.medium))
                    .opacity(0.85)
                if let rate = rate {
                    Text("\(rate)% of this month's income")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.18), in: Capsule())
                        .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
            ZStack {
                RingView(progress: overall, lineWidth: 11)
                VStack(spacing: 0) {
                    Text("\(Int((min(overall, 1) * 100).rounded()))%")
                        .font(DS.figure(18))
                        .monospacedDigit()
                    Text("of goals")
                        .font(.caption2.weight(.semibold))
                        .opacity(0.8)
                }
            }
            .frame(width: 96, height: 96)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.Space.l)
        .background { HeroBackground() }
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.hero, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DS.Radius.hero, style: .continuous)
                .strokeBorder(Color.white.opacity(0.2), lineWidth: 1)
        }
        .holoTilt(cornerRadius: DS.Radius.hero)
        .shadow(color: Theme.meshA.opacity(0.35), radius: 22, y: 12)
    }
}
