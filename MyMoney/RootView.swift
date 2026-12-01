import Combine
import SwiftUI
import UniformTypeIdentifiers

enum AppTab: Hashable {
    case home, wallet, bills, spending, savings
}

enum SheetKind: Identifiable, Hashable {
    case addTxn(TxnKind)
    case editTxn(UUID)
    case addBill
    case editBill(UUID)
    case addGoal
    case editGoal(UUID)
    case contribute(UUID)
    case settings
    case importStatement
    case balance
    case budgets
    case quickAdd(TxnKind)
    case explain
    case editAccount(UUID?)
    case editMainCard
    case cardBalance(UUID?)
    case transfer(UUID?)

    var id: String {
        switch self {
        case .addTxn(let k): return "addTxn-\(k.rawValue)"
        case .editTxn(let id): return "editTxn-\(id.uuidString)"
        case .addBill: return "addBill"
        case .editBill(let id): return "editBill-\(id.uuidString)"
        case .addGoal: return "addGoal"
        case .editGoal(let id): return "editGoal-\(id.uuidString)"
        case .contribute(let id): return "contribute-\(id.uuidString)"
        case .settings: return "settings"
        case .importStatement: return "importStatement"
        case .balance: return "balance"
        case .budgets: return "budgets"
        case .quickAdd(let k): return "quickAdd-\(k.rawValue)"
        case .explain: return "explain"
        case .editAccount(let id): return "editAccount-\(id?.uuidString ?? "new")"
        case .editMainCard: return "editMainCard"
        case .cardBalance(let id): return "cardBalance-\(id?.uuidString ?? "main")"
        case .transfer(let id): return "transfer-\(id?.uuidString ?? "main")"
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var sync: BackupManager
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab: AppTab = .home
    @State private var sheet: SheetKind? = nil
    @State private var showSplash = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TabView(selection: $tab) {
            HomeView(open: { sheet = $0 }, goTo: { tab = $0 })
                .tabItem { Label("Home", systemImage: "house.fill") }
                .tag(AppTab.home)

            WalletView(open: { sheet = $0 })
                .tabItem { Label("Wallet", systemImage: "wallet.bifold.fill") }
                .tag(AppTab.wallet)

            BillsView(open: { sheet = $0 })
                .tabItem { Label("Bills", systemImage: "calendar") }
                .tag(AppTab.bills)

            SpendingView(open: { sheet = $0 })
                .tabItem { Label("Spending", systemImage: "chart.pie.fill") }
                .tag(AppTab.spending)

            SavingsView(open: { sheet = $0 })
                .tabItem { Label("Savings", systemImage: "target") }
                .tag(AppTab.savings)
        }
        .minimizeTabBarOnScroll()
        .sensoryFeedback(.selection, trigger: tab)
        .sensoryFeedback(.success, trigger: sync.toast?.id)
        .overlay(alignment: .bottomTrailing) {
            QuickAddButton(onExpense: { sheet = .quickAdd(.expense) },
                           onIncome: { sheet = .quickAdd(.income) })
                .padding(.trailing, 20)
                .padding(.bottom, 76)
        }
        .overlay(alignment: .top) {
            ToastOverlay()
        }
        .overlay {
            ConfettiView(trigger: store.celebrationID)
        }
        .sensoryFeedback(.success, trigger: store.celebrationID)
        .overlay {
            if showSplash {
                LaunchSplash()
                    .transition(.opacity.combined(with: .scale(scale: 1.25)))
            }
        }
        .task {
            if reduceMotion {
                showSplash = false
                return
            }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            withAnimation(.easeInOut(duration: 0.5)) { showSplash = false }
        }
        .sheet(item: $sheet) { kind in
            sheetContent(kind)
                .environmentObject(store)
                .environmentObject(sync)
        }
        .fileImporter(isPresented: $sync.showFolderPicker,
                      allowedContentTypes: [.folder],
                      allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first {
                Task { await sync.folderPicked(url) }
            } else {
                sync.folderPickerCancelled()
            }
        }
        .confirmationDialog(askTitle, isPresented: askShown, titleVisibility: .visible, presenting: sync.ask) { ask in
            switch ask {
            case .overwriteNewerRemote:
                Button("Replace iCloud copy with this device", role: .destructive) {
                    Task { await sync.save(force: true, manual: true) }
                }
                Button("Load the iCloud copy instead") {
                    Task { await sync.load(force: true) }
                }
            case .replaceLocalChanges:
                Button("Use the iCloud copy", role: .destructive) {
                    Task { await sync.load(force: true) }
                }
                Button("Save this device to iCloud instead") {
                    Task { await sync.save(force: true, manual: true) }
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: { ask in
            Text(askMessage(ask))
        }
        .onAppear { openPendingQuickAdd() }
        .onChange(of: store.pendingQuickAdd) { _, _ in openPendingQuickAdd() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                store.rescheduleReminders()
                Task { await sync.checkRemote() }
            }
            if phase == .background {
                sync.scheduleAutoBackup(delaySeconds: 0)
            }
        }
    }

    /// Opens the keypad when a shortcut (Action button, Siri, Home Screen) asked for it.
    private func openPendingQuickAdd() {
        guard let kind = store.pendingQuickAdd else { return }
        store.pendingQuickAdd = nil
        sheet = .quickAdd(kind)
    }

    private var askShown: Binding<Bool> {
        Binding(get: { sync.ask != nil }, set: { if !$0 { sync.ask = nil } })
    }

    private var askTitle: String {
        switch sync.ask {
        case .overwriteNewerRemote?: return "iCloud has newer data"
        case .replaceLocalChanges?: return "This device has unsaved changes"
        case nil: return ""
        }
    }

    private func askMessage(_ ask: SyncAsk) -> String {
        switch ask {
        case .overwriteNewerRemote(let device, let date):
            let when = date.formatted(date: .abbreviated, time: .shortened)
            return "Saved from your \(device) on \(when). Replacing it loses those changes."
        case .replaceLocalChanges(let device, let date):
            let when = date.formatted(date: .abbreviated, time: .shortened)
            return "The iCloud copy is from your \(device) on \(when). Loading it replaces the changes on this device. You can undo right after."
        }
    }

    @ViewBuilder
    private func sheetContent(_ kind: SheetKind) -> some View {
        switch kind {
        case .addTxn(let k): TxnForm(editingID: nil, startKind: k)
        case .editTxn(let id): TxnForm(editingID: id, startKind: .expense)
        case .addBill: BillForm(editingID: nil)
        case .editBill(let id): BillForm(editingID: id)
        case .addGoal: GoalForm(editingID: nil)
        case .editGoal(let id): GoalForm(editingID: id)
        case .contribute(let id): ContributeForm(goalID: id)
        case .settings: SettingsView()
        case .importStatement: StatementImportView()
        case .balance: BalanceForm()
        case .budgets: BudgetsForm()
        case .quickAdd(let k): QuickAddSheet(startKind: k)
        case .explain: NumbersExplained()
        case .editAccount(let id): AccountForm(editingID: id)
        case .editMainCard: MainCardForm()
        case .cardBalance(let id): CardBalanceForm(accountID: id)
        case .transfer(let id): TransferForm(from: id)
        }
    }
}

/// The "+" menu shown in every screen's top-right corner.
struct AddMenu: View {
    let open: (SheetKind) -> Void

    var body: some View {
        Menu {
            Button { open(.quickAdd(.expense)) } label: { Label("Expense", systemImage: "minus.circle") }
            Button { open(.quickAdd(.income)) } label: { Label("Income", systemImage: "plus.circle") }
            Button { open(.addBill) } label: { Label("Bill", systemImage: "calendar.badge.plus") }
            Button { open(.addGoal) } label: { Label("Savings goal", systemImage: "target") }
            Divider()
            Button { open(.importStatement) } label: {
                Label("Import bank statement (PDF or CSV)", systemImage: "doc.text.magnifyingglass")
            }
        } label: {
            Image(systemName: "plus")
                .font(.body.weight(.semibold))
        }
        .accessibilityLabel("Add")
    }
}

struct SettingsButton: View {
    let open: (SheetKind) -> Void

    var body: some View {
        Button { open(.settings) } label: {
            Image(systemName: "slider.horizontal.3")
        }
        .accessibilityLabel("Settings")
    }
}

/// Toolbar used by all four screens: settings on the left, cloud buttons and + on the right.
struct ScreenToolbar: ToolbarContent {
    let open: (SheetKind) -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            SettingsButton(open: open)
        }
        ToolbarItem(placement: .topBarTrailing) {
            SyncButtons()
        }
        ToolbarItem(placement: .topBarTrailing) {
            AddMenu(open: open)
        }
    }
}
