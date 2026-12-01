import Combine
import SwiftUI

// Wallet: every account as a card in a stack, like Apple Wallet.
// Tap a card to bring it to the front and see its balance, actions and entries.

/// One card in the stack. `accountID == nil` is the main bank account.
struct WalletCard: Identifiable, Hashable {
    let accountID: UUID?
    let name: String
    let last4: String
    let style: Int
    var id: String { accountID?.uuidString ?? "main" }
}

enum CardStyle {
    static let count = 8
    static let names = ["MyMoney", "Midnight", "Mint", "Violet", "Sunset", "Rose", "Ocean", "Gold"]

    static func colors(_ style: Int) -> [Color] {
        switch style {
        case 1: return [Color(red: 0.10, green: 0.11, blue: 0.15), Color(red: 0.30, green: 0.32, blue: 0.40)]
        case 2: return [Color(red: 0.02, green: 0.50, blue: 0.40), Color(red: 0.22, green: 0.80, blue: 0.62)]
        case 3: return [Color(red: 0.36, green: 0.20, blue: 0.84), Color(red: 0.70, green: 0.46, blue: 1.0)]
        case 4: return [Color(red: 0.93, green: 0.36, blue: 0.22), Color(red: 1.0, green: 0.70, blue: 0.30)]
        case 5: return [Color(red: 0.80, green: 0.16, blue: 0.42), Color(red: 1.0, green: 0.48, blue: 0.60)]
        case 6: return [Color(red: 0.04, green: 0.32, blue: 0.68), Color(red: 0.20, green: 0.70, blue: 0.90)]
        case 7: return [Color(red: 0.55, green: 0.40, blue: 0.12), Color(red: 0.90, green: 0.76, blue: 0.42)]
        default: return [Theme.meshC, Theme.meshA, Theme.meshB]
        }
    }
}

struct WalletView: View {
    @EnvironmentObject var store: Store
    let open: (SheetKind) -> Void
    @State private var selected: String? = nil
    @AppStorage("hideAmounts") private var hidden = false

    private let cardHeight: CGFloat = 200
    private let peek: CGFloat = 64

    private var cards: [WalletCard] {
        let main = WalletCard(accountID: nil, name: store.mainAccountName,
                              last4: store.data.mainAccountLast4 ?? "", style: 0)
        return [main] + store.accounts.map {
            WalletCard(accountID: $0.id, name: $0.name, last4: $0.last4, style: $0.style)
        }
    }

    var body: some View {
        let list = cards
        let front = list.first { $0.id == selected }

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.m) {
                    totalHeader
                    stack(list, front: front)
                    if let front = front {
                        details(front)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    } else {
                        addCardButton
                        Text("Tap a card to see its balance and entries. Add a card for cash, a second bank or Revolut.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                    }
                }
                .padding(.horizontal, DS.Space.m)
                .padding(.bottom, 96)
            }
            .navigationTitle("Wallet")
            .toolbar { ScreenToolbar(open: open) }
            .sensoryFeedback(.selection, trigger: selected)
            .onChange(of: store.accounts.map { $0.id }) { _, ids in
                // A removed card can't stay in front.
                if let s = selected, s != "main", !ids.map({ $0.uuidString }).contains(s) {
                    withAnimation(Motion.smooth) { selected = nil }
                }
            }
        }
    }

    // MARK: Pieces

    private var totalHeader: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("On all cards")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            if let total = store.walletTotal {
                Text(hidden ? "••••••" : store.money(total))
                    .font(DS.figure(34))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: total))
                    .animation(Motion.smooth, value: total)
            } else {
                Text("Set a balance on a card to see your total")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 4)
    }

    private func stack(_ list: [WalletCard], front: WalletCard?) -> some View {
        let others = list.filter { $0.id != front?.id }
        let height: CGFloat = front == nil
            ? cardHeight + CGFloat(max(list.count - 1, 0)) * peek
            : cardHeight + (others.isEmpty ? 0 : 16 + CGFloat(min(others.count, 3)) * 10)

        return ZStack(alignment: .top) {
            ForEach(Array(list.enumerated()), id: \.element.id) { index, card in
                let isFront = card.id == front?.id
                let behind = others.firstIndex(of: card) ?? 0
                WalletCardView(card: card, balance: store.balance(of: card.accountID),
                               hidden: hidden, live: isFront || (front == nil && index == list.count - 1))
                    .frame(height: cardHeight)
                    .scaleEffect(front == nil || isFront ? 1 : 1 - 0.04 * CGFloat(min(behind, 3) + 1),
                                 anchor: .bottom)
                    .offset(y: offset(index: index, behind: behind, isFront: isFront, hasFront: front != nil))
                    .zIndex(isFront ? 100 : Double(front == nil ? index : -behind))
                    .shadow(color: .black.opacity(0.18), radius: 10, y: 6)
                    .onTapGesture {
                        withAnimation(Motion.smooth) {
                            selected = isFront ? nil : card.id
                        }
                    }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint(isFront ? "Show all cards" : "Show this card")
            }
        }
        .frame(height: height, alignment: .top)
        .animation(Motion.smooth, value: front?.id)
    }

    private func offset(index: Int, behind: Int, isFront: Bool, hasFront: Bool) -> CGFloat {
        if !hasFront { return CGFloat(index) * peek }
        if isFront { return 0 }
        // Collapsed under the front card, like Wallet's pile at the bottom.
        return 16 + CGFloat(min(behind, 3)) * 10
    }

    private var addCardButton: some View {
        Button { open(.editAccount(nil)) } label: {
            Label("Add card", systemImage: "plus")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.inner, style: .continuous)
                    .strokeBorder(Color.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6])))
        }
        .buttonStyle(PressScale())
    }

    @ViewBuilder
    private func details(_ card: WalletCard) -> some View {
        let entries = store.txns(of: card.accountID)
        VStack(alignment: .leading, spacing: DS.Space.m) {
            HStack(spacing: DS.Space.xs) {
                action("Expense", "minus", DS.danger) {
                    store.quickAddAccount = card.accountID
                    open(.quickAdd(.expense))
                }
                action("Income", "plus", DS.mint) {
                    store.quickAddAccount = card.accountID
                    open(.quickAdd(.income))
                }
                action("Move", "arrow.left.arrow.right", Theme.accent) {
                    open(.transfer(card.accountID))
                }
                action("Balance", "pencil", .secondary) {
                    if card.accountID == nil {
                        open(.balance)
                    } else {
                        open(.cardBalance(card.accountID))
                    }
                }
            }

            Button { open(card.accountID == nil ? .editMainCard : .editAccount(card.accountID)) } label: {
                Label("Edit card", systemImage: "slider.horizontal.3")
                    .font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 4)

            SectionHeader(title: "Entries")
            if entries.isEmpty {
                Card {
                    EmptyNote(symbol: "tray", text: card.accountID == nil
                              ? "Nothing yet. Entries without a card land here."
                              : "Nothing yet. Use Expense or Income above to add to this card.")
                }
            } else {
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(entries.prefix(40))) { t in
                            TxnRow(txn: t) { open(.editTxn(t.id)) }
                                .padding(.horizontal, DS.Space.m)
                                .padding(.vertical, 6)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
    }

    private func action(_ title: String, _ symbol: String, _ color: Color,
                        _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(color)
                    .frame(width: 48, height: 48)
                    .background(color.opacity(0.14), in: Circle())
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(PressScale())
    }
}

/// The card face.
struct WalletCardView: View {
    @EnvironmentObject var store: Store
    let card: WalletCard
    let balance: Double?
    let hidden: Bool
    /// Only the card you look at follows the phone's tilt (saves battery).
    var live: Bool = false

    private var symbol: String {
        let n = card.name.lowercased()
        if n.contains("cash") || n.contains("bargeld") { return "banknote.fill" }
        if n.contains("credit") || n.contains("visa") || n.contains("master") { return "creditcard.fill" }
        if n.contains("saving") || n.contains("spar") { return "target" }
        return card.accountID == nil ? "building.columns.fill" : "creditcard.fill"
    }

    var body: some View {
        let face = VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Text(card.name)
                    .font(.headline.weight(.bold))
                    .lineLimit(1)
                Spacer()
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold))
                    .opacity(0.9)
            }
            Spacer(minLength: 0)
            if let balance = balance {
                Text(hidden ? "••••••" : store.money(balance))
                    .font(DS.figure(30))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText(value: balance))
            } else {
                Text("Tap, then Balance to set it")
                    .font(.subheadline.weight(.semibold))
                    .opacity(0.85)
            }
            HStack {
                Text(card.last4.isEmpty ? " " : "•••• \(card.last4)")
                    .font(.subheadline.monospacedDigit().weight(.medium))
                    .opacity(0.85)
                Spacer()
                Circle().fill(Color.white.opacity(0.35)).frame(width: 22, height: 22)
                    .overlay(Circle().fill(Color.white.opacity(0.25)).frame(width: 22, height: 22).offset(x: -11))
            }
            .padding(.top, 6)
        }
        .foregroundStyle(.white)
        .padding(DS.Space.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { background }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
            .strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
        .accessibilityElement(children: .combine)

        if live {
            face.holoTilt(cornerRadius: 22)
        } else {
            face
        }
    }

    @ViewBuilder
    private var background: some View {
        if card.style == 0 {
            HeroBackground()
        } else {
            LinearGradient(colors: CardStyle.colors(card.style), startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

// MARK: - Forms

/// Add or edit an extra card. `editingID == nil` adds a new one.
struct AccountForm: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let editingID: UUID?

    @State private var name = ""
    @State private var last4 = ""
    @State private var style = 1
    @State private var balanceText = ""
    @State private var loaded = false
    @State private var errorText: String? = nil
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    WalletCardView(card: WalletCard(accountID: editingID, name: name.isEmpty ? "Card name" : name,
                                                    last4: last4, style: style),
                                   balance: Money.parse(balanceText), hidden: false)
                        .frame(height: 190)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .animation(Motion.smooth, value: style)
                }
                Section("Card") {
                    TextField("Name, e.g. Cash, Revolut, Sparkasse", text: $name)
                    TextField("Last 4 digits (optional)", text: $last4)
                        .keyboardType(.numberPad)
                        .onChange(of: last4) { _, v in
                            let digits = String(v.filter { $0.isNumber }.prefix(4))
                            if digits != v { last4 = digits }
                        }
                }
                Section("Colour") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(1..<CardStyle.count, id: \.self) { s in
                                Circle()
                                    .fill(LinearGradient(colors: CardStyle.colors(s), startPoint: .topLeading,
                                                         endPoint: .bottomTrailing))
                                    .frame(width: 36, height: 36)
                                    .overlay(Circle().strokeBorder(Color.primary, lineWidth: s == style ? 3 : 0))
                                    .onTapGesture { withAnimation(Motion.snappy) { style = s } }
                                    .accessibilityLabel(CardStyle.names[s])
                                    .accessibilityAddTraits(s == style ? [.isButton, .isSelected] : .isButton)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                Section(header: Text(editingID == nil ? "Balance right now (optional)" : "Balance right now"),
                        footer: Text("Entries you add to this card after this moment change its balance.")) {
                    TextField("0,00", text: $balanceText)
                        .keyboardType(.numbersAndPunctuation)
                }
                if let errorText = errorText {
                    Section { Text(errorText).foregroundStyle(.red) }
                }
                if editingID != nil {
                    Section(footer: Text("Its entries stay in your spending history.")) {
                        Button("Remove card", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(editingID == nil ? "Add card" : "Edit card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
            .confirmationDialog("Remove this card?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Remove card", role: .destructive) {
                    if let id = editingID { store.deleteAccount(id) }
                    dismiss()
                }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        if loaded { return }
        loaded = true
        if let id = editingID, let a = store.accounts.first(where: { $0.id == id }) {
            name = a.name
            last4 = a.last4
            style = a.style
            if let b = store.balance(of: id) { balanceText = String(format: "%.2f", b) }
        } else {
            style = (store.accounts.count % (CardStyle.count - 1)) + 1
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorText = "Give the card a name."
            return
        }
        let text = balanceText.trimmingCharacters(in: .whitespaces)
        var newBalance: Double? = nil
        if !text.isEmpty {
            guard let v = Money.parse(text) else {
                errorText = "Enter the balance, for example 120,50."
                return
            }
            newBalance = v
        }
        if let id = editingID, var a = store.accounts.first(where: { $0.id == id }) {
            let before = store.balance(of: id)
            a.name = trimmed
            a.last4 = last4
            a.style = style
            store.updateAccount(a)
            // Only re-confirm the balance if it was actually changed.
            if let v = newBalance, before == nil || abs((before ?? 0) - v) >= 0.005 {
                store.setBalance(of: id, to: v)
            }
        } else {
            var a = Account(name: trimmed, style: style, last4: last4)
            if let v = newBalance {
                a.balance = v
                a.balanceAt = Date()
            }
            store.addAccount(a)
        }
        dismiss()
    }
}

/// Name and last digits of the main account card.
struct MainCardForm: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var last4 = ""
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section(footer: Text("This is your main bank account: the balance on Home, bank statements and Apple Pay captures all use it.")) {
                    TextField("Name, e.g. Sparkasse", text: $name)
                    TextField("Last 4 digits (optional)", text: $last4)
                        .keyboardType(.numberPad)
                        .onChange(of: last4) { _, v in
                            let digits = String(v.filter { $0.isNumber }.prefix(4))
                            if digits != v { last4 = digits }
                        }
                }
            }
            .navigationTitle("Main card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.renameMainAccount(name.trimmingCharacters(in: .whitespacesAndNewlines), last4: last4)
                        dismiss()
                    }
                }
            }
            .onAppear {
                if loaded { return }
                loaded = true
                name = store.data.mainAccountName ?? ""
                last4 = store.data.mainAccountLast4 ?? ""
            }
        }
    }
}

/// Set an extra card's balance as of now.
struct CardBalanceForm: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let accountID: UUID?
    @State private var text = ""
    @State private var errorText: String? = nil
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("\(store.accountName(accountID)) right now"),
                        footer: Text("Entries you add to this card after this moment change it.")) {
                    TextField("0,00", text: $text)
                        .keyboardType(.numbersAndPunctuation)
                        .font(DS.figure(28))
                }
                if let errorText = errorText {
                    Section { Text(errorText).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Card balance")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let v = Money.parse(text) else {
                            errorText = "Enter the balance, for example 120,50."
                            return
                        }
                        store.setBalance(of: accountID, to: v)
                        dismiss()
                    }
                }
            }
            .onAppear {
                if loaded { return }
                loaded = true
                if let b = store.balance(of: accountID) { text = String(format: "%.2f", b) }
            }
        }
    }
}

/// Move money between two cards, e.g. cash from the ATM. Not counted as spending or income.
struct TransferForm: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let from: UUID?
    @State private var to: UUID? = nil
    @State private var toChosen = false
    @State private var amountText = ""
    @State private var errorText: String? = nil

    private struct Target: Identifiable {
        let id: UUID?
        let name: String
    }

    private var targets: [Target] {
        let list = [Target(id: nil, name: store.mainAccountName)]
            + store.accounts.map { Target(id: $0.id, name: $0.name) }
        return list.filter { $0.id != from }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(footer: Text("Moving money between your own cards is not spending, so it doesn't show up in Spending.")) {
                    LabeledContent("From", value: store.accountName(from))
                    if targets.isEmpty {
                        Text("Add a second card first.").foregroundStyle(.secondary)
                    } else {
                        Picker("To", selection: Binding(get: { toChosen ? to : targets.first?.id },
                                                        set: { to = $0; toChosen = true })) {
                            ForEach(targets) { t in
                                Text(t.name).tag(t.id)
                            }
                        }
                    }
                    TextField("Amount", text: $amountText)
                        .keyboardType(.numbersAndPunctuation)
                        .font(DS.figure(24))
                }
                if let errorText = errorText {
                    Section { Text(errorText).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Move money")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Move") { move() } }
            }
        }
    }

    private func move() {
        guard !targets.isEmpty else { return }
        let target = toChosen ? to : targets.first?.id
        guard let amount = Money.parse(amountText), amount > 0 else {
            errorText = "Enter an amount greater than 0."
            return
        }
        if store.balance(of: from) == nil || store.balance(of: target) == nil {
            errorText = "Both cards need a balance first. Set it with Balance on the card."
            return
        }
        if store.transfer(amount, from: from, to: target) {
            dismiss()
        }
    }
}
