import Combine
import SwiftUI

// MARK: - Surfaces

/// Grouped surface used for each block on a screen. Eases in and out while scrolling.
struct Card<Content: View>: View {
    var padding: CGFloat = DS.Space.m
    let content: Content

    init(padding: CGFloat = DS.Space.m, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(padding)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
        .scrollFade()
    }
}

/// Small title inside a card (kept for screens that still use it).
struct CardTitle: View {
    let text: String
    var trailing: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack {
            Text(text.uppercased())
                .font(.caption.weight(.bold))
                .tracking(0.8)
                .foregroundStyle(.secondary)
            Spacer()
            if let trailing = trailing, let action = action {
                Button(trailing, action: action)
                    .font(.subheadline.weight(.semibold))
            }
        }
    }
}

/// Gentle empty state inside a card.
struct EmptyNote: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(spacing: DS.Space.s) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(.secondary)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }
}

// MARK: - Animated values

/// Bar that grows from the left when it appears and when its value changes.
struct ProgressBar: View {
    var fraction: Double
    var tint: Color = Theme.accent
    var track: Color = Color(.tertiarySystemFill)
    var height: CGFloat = 8
    @State private var shown: Double = 0

    private func clamp(_ v: Double) -> Double {
        if v.isNaN || v.isInfinite { return 0 }
        return min(1, max(0, v))
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(tint.gradient)
                    .frame(width: geo.size.width * shown)
            }
        }
        .frame(height: height)
        .onAppear {
            withAnimation(Motion.slow.delay(0.15)) { shown = clamp(fraction) }
        }
        .onChange(of: fraction) { _, newValue in
            withAnimation(Motion.smooth) { shown = clamp(newValue) }
        }
    }
}

/// Text that interpolates between money values, so a change counts up smoothly.
struct AnimatedMoney: View, Animatable {
    var value: Double
    var currency: String

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(Money.format(value.rounded(), currency: currency))
    }
}

/// Money figure that counts up from zero when it appears.
struct CountingMoney: View {
    @EnvironmentObject var store: Store
    let target: Double
    var font: Font = DS.figure(17)
    @State private var shown: Double = 0

    var body: some View {
        AnimatedMoney(value: shown, currency: store.data.currency)
            .font(font)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            .onAppear {
                withAnimation(.easeOut(duration: 0.8)) { shown = target }
            }
            .onChange(of: target) { _, newValue in
                withAnimation(.easeOut(duration: 0.5)) { shown = newValue }
            }
    }
}

/// Slides and fades a block in, one after another. Replays each time the screen appears.
struct StaggerIn: ViewModifier {
    let index: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 18)
            .scaleEffect(shown ? 1 : 0.98)
            .onAppear {
                if reduceMotion {
                    shown = true
                } else {
                    withAnimation(Motion.smooth.delay(Double(index) * 0.06)) { shown = true }
                }
            }
            .onDisappear { shown = false }
    }
}

extension View {
    func staggerIn(_ index: Int) -> some View {
        modifier(StaggerIn(index: index))
    }
}

extension AnyTransition {
    static var rowChange: AnyTransition {
        .asymmetric(insertion: .opacity.combined(with: .move(edge: .top)),
                    removal: .opacity.combined(with: .scale(scale: 0.92)))
    }
}

// MARK: - Rows

struct CategoryAvatar: View {
    let name: String
    var size: CGFloat = 38

    var body: some View {
        let style = Cat.style(name)
        IconTile(symbol: style.symbol, color: style.color, size: size)
    }
}

/// Status of a bill as a small chip.
struct DueChip: View {
    let item: BillItem

    var body: some View {
        let n = item.daysAway
        if item.paid {
            Chip(text: "Paid", color: DS.mint, symbol: "checkmark")
        } else if n < 0 {
            Chip(text: "Overdue \(-n)d", color: DS.danger, symbol: "exclamationmark")
        } else if n == 0 {
            Chip(text: "Today", color: DS.warning)
        } else if n == 1 {
            Chip(text: "Tomorrow", color: DS.warning)
        } else if n <= 3 {
            Chip(text: "In \(n) days", color: DS.warning)
        } else {
            Chip(text: "In \(n) days", color: .secondary)
        }
    }
}

/// Round tick shared by bill rows and bill cards: shows a check, then reports the tap.
struct PayTick: View {
    let paid: Bool
    let name: String
    let onToggle: () -> Void
    var size: CGFloat = 28
    @State private var ticked = false

    var body: some View {
        let done = paid || ticked
        Button(action: tap) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: size))
                .foregroundStyle(done ? DS.mint : Color.secondary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size + 14, height: size + 14)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(paid ? "Mark \(name) as unpaid" : "Mark \(name) as paid")
    }

    private func tap() {
        if paid {
            onToggle()
            return
        }
        withAnimation(Motion.bouncy) { ticked = true }
        Task {
            try? await Task.sleep(nanoseconds: 450_000_000)
            onToggle()
            ticked = false
        }
    }
}

struct BillRow: View {
    @EnvironmentObject var store: Store
    let item: BillItem
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: DS.Space.s) {
            CategoryAvatar(name: item.bill.category)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.bill.name)
                    .font(.body.weight(.semibold))
                    .strikethrough(item.paid, color: .secondary)
                HStack(spacing: 6) {
                    DueChip(item: item)
                    Text(item.due.formatted(.dateTime.day().month(.abbreviated)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 6)
            Text(store.money(item.bill.amount))
                .font(DS.figure(17, .semibold))
                .monospacedDigit()
            PayTick(paid: item.paid, name: item.bill.name, onToggle: onToggle)
        }
    }
}

/// Swipeable bill card used on Home.
struct BillTicket: View {
    @EnvironmentObject var store: Store
    let item: BillItem
    let onToggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(alignment: .top) {
                CategoryAvatar(name: item.bill.category, size: 34)
                Spacer()
                DueChip(item: item)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.bill.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(item.due.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(alignment: .center) {
                Text(store.money(item.bill.amount))
                    .font(DS.figure(22))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 4)
                PayTick(paid: item.paid, name: item.bill.name, onToggle: onToggle)
            }
        }
        .padding(DS.Space.m)
        .frame(width: 214, alignment: .leading)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
        .overlay {
            if !item.paid && item.daysAway < 0 {
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .strokeBorder(DS.danger.opacity(0.45), lineWidth: 1.5)
            }
        }
    }
}

struct TxnRow: View {
    @EnvironmentObject var store: Store
    let txn: Txn
    let onTap: () -> Void

    private var title: String {
        if !txn.note.isEmpty { return txn.note }
        return txn.kind == .income ? "Income" : txn.category
    }

    private var subtitle: String {
        switch txn.kind {
        case .income: return "Money in"
        case .saving: return "Saved to goal"
        case .expense: return txn.category
        }
    }

    private var amountText: String {
        switch txn.kind {
        case .income: return "+" + store.money(txn.amount)
        case .saving, .expense: return store.money(txn.amount)
        }
    }

    private var tint: Color {
        switch txn.kind {
        case .income: return DS.mint
        case .saving: return DS.violet
        case .expense: return .primary
        }
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: DS.Space.s) {
                CategoryAvatar(name: txn.kind == .saving ? "Savings" : txn.category)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(amountText)
                    .font(DS.figure(17, .semibold))
                    .monospacedDigit()
                    .foregroundStyle(tint)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .contextMenu {
            Button(action: onTap) { Label("Edit", systemImage: "pencil") }
            Button(role: .destructive) {
                withAnimation(Motion.smooth) { store.deleteTxn(txn.id) }
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}

/// Category with its share of spending.
struct BarRow: View {
    @EnvironmentObject var store: Store
    let name: String
    let amount: Double
    let maxAmount: Double
    var share: Double? = nil
    var tint: Color = Theme.accent

    var body: some View {
        HStack(spacing: DS.Space.s) {
            CategoryAvatar(name: name, size: 32)
            VStack(spacing: 6) {
                HStack {
                    Text(name).font(.subheadline.weight(.semibold))
                    if let share = share {
                        Text("\(Int((share * 100).rounded()))%")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(store.money(amount))
                        .font(DS.figure(15, .semibold))
                        .monospacedDigit()
                }
                ProgressBar(fraction: maxAmount > 0 ? amount / maxAmount : 0, tint: tint, height: 6)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Goals

func goalNote(_ goal: Goal, money: (Double) -> String) -> String {
    let left = max(0, goal.target - goal.saved)
    if left <= 0 { return "Goal reached" }
    if let date = goal.targetDate {
        let comps = Calendar.current.dateComponents([.month], from: Date().startOfMonth, to: date.startOfMonth)
        let months = comps.month ?? 0
        if months >= 1 {
            let perMonth = (left / Double(months)).rounded(.up)
            let when = date.formatted(.dateTime.month(.abbreviated).year())
            return "\(money(perMonth)) a month to reach it by \(when)"
        }
        return "Target date is this month or has passed"
    }
    return "\(money(left)) to go"
}

func goalFraction(_ goal: Goal) -> Double {
    guard goal.target > 0 else { return 0 }
    return min(1, max(0, goal.saved / goal.target))
}

/// Compact goal line used on Home.
struct GoalRowCompact: View {
    @EnvironmentObject var store: Store
    let goal: Goal

    var body: some View {
        let fraction = goalFraction(goal)
        HStack(spacing: DS.Space.s) {
            ZStack {
                RingView(progress: fraction, lineWidth: 6, colors: [DS.violet, Theme.accent],
                         track: Color(.tertiarySystemFill))
                Text("\(Int((fraction * 100).rounded()))")
                    .font(DS.figure(12))
                    .monospacedDigit()
            }
            .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(goal.name)
                    .font(.body.weight(.semibold))
                Text("\(store.money(goal.saved)) of \(store.money(goal.target))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer()
            if fraction >= 1 {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(DS.mint)
                    .font(.title3)
            }
        }
    }
}

/// Full goal card used on the Savings tab.
struct GoalCard: View {
    @EnvironmentObject var store: Store
    let goal: Goal
    let onAdd: () -> Void
    let onEdit: () -> Void

    var body: some View {
        let fraction = goalFraction(goal)
        Card {
            HStack(alignment: .center, spacing: DS.Space.m) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        IconTile(symbol: "target", color: DS.violet, size: 28)
                        Text(goal.name)
                            .font(.headline)
                    }
                    Text(store.money(goal.saved))
                        .font(DS.figure(28))
                        .monospacedDigit()
                        .padding(.top, 4)
                    Text("of \(store.money(goal.target))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer(minLength: 0)
                ZStack {
                    RingView(progress: fraction, lineWidth: 11, colors: [DS.violet, Theme.accent],
                             track: Color(.tertiarySystemFill))
                    VStack(spacing: 0) {
                        Text("\(Int((fraction * 100).rounded()))%")
                            .font(DS.figure(18))
                            .monospacedDigit()
                        if fraction >= 1 {
                            Image(systemName: "checkmark")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(DS.mint)
                        }
                    }
                }
                .frame(width: 96, height: 96)
            }
            Text(goalNote(goal, money: { store.money($0) }))
                .font(.footnote)
                .foregroundStyle(.secondary)
            HStack(spacing: DS.Space.xs) {
                Button(action: onAdd) {
                    Label("Add money", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(DS.violet)
                Button("Edit", action: onEdit)
                    .buttonStyle(.bordered)
            }
            .controlSize(.regular)
            .padding(.top, 2)
        }
    }
}

// MARK: - Home hero

/// The brand card on Home: what is safe to spend, the month's ring, and the three monthly totals.
struct BudgetHero: View {
    @EnvironmentObject var store: Store
    let spent: Double
    let income: Double
    let saved: Double
    let budget: Double
    let daysLeft: Int
    let dueThisMonth: Double
    let onSetBudget: () -> Void

    var body: some View {
        let left = budget - spent
        let used = budget > 0 ? spent / budget : 0
        VStack(alignment: .leading, spacing: DS.Space.m) {
            if budget > 0 {
                HStack(alignment: .center, spacing: DS.Space.m) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(left >= 0 ? "Safe to spend" : "Over budget")
                            .font(.subheadline.weight(.semibold))
                            .opacity(0.85)
                        CountingMoney(target: abs(left), font: DS.figure(42))
                            .foregroundStyle(left < 0 ? Color(red: 1, green: 0.8, blue: 0.82) : Color.white)
                        if left > 0 {
                            let perDay = (left / Double(max(daysLeft, 1))).rounded(.down)
                            Text("About \(store.money(perDay)) a day")
                                .font(.footnote.weight(.medium))
                                .opacity(0.85)
                        }
                    }
                    Spacer(minLength: 0)
                    ZStack {
                        RingView(progress: used, lineWidth: 11,
                                 colors: used > 1 ? [Color(red: 1, green: 0.7, blue: 0.7), Color(red: 1, green: 0.5, blue: 0.5)]
                                                   : [Color.white, DS.mintOnBrand])
                        VStack(spacing: 0) {
                            Text("\(Int((min(used, 9.99) * 100).rounded()))%")
                                .font(DS.figure(18))
                                .monospacedDigit()
                            Text("used")
                                .font(.caption2.weight(.semibold))
                                .opacity(0.8)
                        }
                    }
                    .frame(width: 96, height: 96)
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Spent this month")
                        .font(.subheadline.weight(.semibold))
                        .opacity(0.85)
                    CountingMoney(target: spent, font: DS.figure(42))
                    Button("Set a monthly budget", action: onSetBudget)
                        .buttonStyle(.bordered)
                        .tint(.white)
                }
            }

            Rectangle()
                .fill(Color.white.opacity(0.18))
                .frame(height: 1)

            HStack(spacing: 0) {
                heroStat("Income", income)
                heroDivider
                heroStat("Spent", spent)
                heroDivider
                heroStat("Saved", saved)
            }

            if dueThisMonth > 0 {
                Label("\(store.money(dueThisMonth)) of bills still due this month", systemImage: "calendar.badge.clock")
                    .font(.footnote.weight(.medium))
                    .opacity(0.9)
            }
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

    private var heroDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.18))
            .frame(width: 1, height: 30)
    }

    private func heroStat(_ title: String, _ value: Double) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption.weight(.semibold))
                .opacity(0.75)
            CountingMoney(target: value, font: DS.figure(16))
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Balance-first Home

/// The blue card: how much is in the account now, and this month's money in, out and net.
struct BalanceHero: View {
    @EnvironmentObject var store: Store
    @AppStorage("hideAmounts") private var hidden = false
    let monthIn: Double
    let monthOut: Double
    let billsDue: Double
    let onEditBalance: () -> Void
    let onExplain: () -> Void

    var body: some View {
        let balance = store.currentBalance
        VStack(alignment: .leading, spacing: DS.Space.m) {
            HStack {
                Text("In your account")
                    .font(.subheadline.weight(.semibold))
                    .opacity(0.85)
                Spacer()
                Button {
                    withAnimation(Motion.snappy) { hidden.toggle() }
                } label: {
                    Image(systemName: hidden ? "eye.slash" : "eye")
                        .font(.body.weight(.semibold))
                        .opacity(0.85)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(hidden ? "Show amounts" : "Hide amounts")
                Button(action: onExplain) {
                    Image(systemName: "info.circle")
                        .font(.body.weight(.semibold))
                        .opacity(0.85)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("How these numbers work")
            }

            if let balance = balance {
                Button(action: onEditBalance) {
                    Text(hidden ? "••••••" : store.money(balance))
                        .font(DS.figure(44))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .foregroundStyle(balance < 0 ? Color(red: 1, green: 0.8, blue: 0.82) : Color.white)
                        .contentTransition(.numericText(value: balance))
                        .animation(Motion.smooth, value: balance)
                }
                .buttonStyle(PressScale())
                .accessibilityHint("Tap to correct the balance")
                if billsDue > 0 && !hidden {
                    Text("\(store.money(balance - billsDue)) free after \(store.money(billsDue)) of bills this month")
                        .font(.footnote.weight(.medium))
                        .opacity(0.9)
                }
                if !store.accounts.isEmpty, let total = store.walletTotal, !hidden {
                    Text("\(store.money(total)) on all cards in Wallet")
                        .font(.footnote.weight(.medium))
                        .opacity(0.9)
                }
            } else {
                Text("Add your bank balance once, then every entry keeps it up to date.")
                    .font(.subheadline)
                    .opacity(0.9)
                Button("Add bank balance", action: onEditBalance)
                    .buttonStyle(.bordered)
                    .tint(.white)
            }

            Rectangle()
                .fill(Color.white.opacity(0.18))
                .frame(height: 1)

            HStack(spacing: 0) {
                stat("In this month", monthIn, prefix: "+")
                divider
                stat("Out this month", monthOut, prefix: "−")
                divider
                stat("Net", monthIn - monthOut, prefix: monthIn - monthOut >= 0 ? "+" : "−", absolute: true)
            }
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

    private var divider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.18))
            .frame(width: 1, height: 30)
    }

    private func stat(_ title: String, _ value: Double, prefix: String, absolute: Bool = false) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption.weight(.semibold))
                .opacity(0.75)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(hidden ? "•••" : prefix + store.money(absolute ? abs(value) : value))
                .font(DS.figure(16))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
    }
}

/// This month's spending, measured against the monthly budget when one is set.
struct MonthSpendCard: View {
    @EnvironmentObject var store: Store
    let spent: Double
    let budget: Double
    let daysLeft: Int
    let monthName: String
    let onSetBudget: () -> Void

    var body: some View {
        let used = budget > 0 ? spent / budget : 0
        let left = budget - spent
        Card {
            HStack(spacing: DS.Space.m) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Spent in \(monthName)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    CountingMoney(target: spent, font: DS.figure(30))
                    if budget > 0 {
                        if left >= 0 {
                            Text("\(store.money(left)) left of \(store.money(budget)) · about \(store.money((left / Double(max(daysLeft, 1))).rounded(.down))) a day")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("\(store.money(-left)) over your \(store.money(budget)) budget")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(DS.danger)
                        }
                    } else {
                        Button("Set a monthly budget", action: onSetBudget)
                            .font(.footnote.weight(.semibold))
                    }
                }
                Spacer(minLength: 0)
                if budget > 0 {
                    ZStack {
                        RingView(progress: used, lineWidth: 9,
                                 colors: used > 1 ? [DS.danger, DS.danger] : (used > 0.85 ? [DS.warning, DS.warning] : [DS.mint, Theme.accent]),
                                 track: Color(.tertiarySystemFill))
                        Text("\(Int((min(used, 9.99) * 100).rounded()))%")
                            .font(DS.figure(14))
                            .monospacedDigit()
                    }
                    .frame(width: 70, height: 70)
                }
            }
        }
    }
}
