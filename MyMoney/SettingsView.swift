import Combine
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var sync: BackupManager
    @Environment(\.dismiss) private var dismiss
    @State private var budgetText = ""
    @State private var confirmErase = false
    @State private var loaded = false
    @State private var picking = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Money") {
                    Picker(selection: $store.data.currency) {
                        ForEach(Money.currencies, id: \.self) { Text($0).tag($0) }
                    } label: {
                        Label { Text("Currency") } icon: { SettingsIcon(symbol: "dollarsign", color: DS.mint) }
                    }
                    HStack {
                        Label { Text("Monthly budget") } icon: { SettingsIcon(symbol: "chart.pie.fill", color: Theme.accent) }
                        Spacer()
                        TextField("0", text: $budgetText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                }

                SyncSection(picking: $picking)

                Section(header: Text("Logging"),
                        footer: Text("The daily reminder is skipped on days you have already logged something.")) {
                    NavigationLink {
                        ApplePaySetupView()
                    } label: {
                        Label { Text("Apple Pay auto-capture") } icon: { SettingsIcon(symbol: "wave.3.right", color: .black) }
                    }
                    Toggle(isOn: Binding(get: { store.dailyReminderOn },
                                         set: { store.setDailyReminder(on: $0) })) {
                        Label { Text("Daily reminder to log") } icon: { SettingsIcon(symbol: "bell.fill", color: .orange) }
                    }
                    if store.dailyReminderOn {
                        DatePicker("Time", selection: Binding(
                            get: {
                                let m = store.dailyReminderMinutes
                                return Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
                            },
                            set: { store.setDailyReminderTime($0) }
                        ), displayedComponents: .hourAndMinute)
                    }
                }

                Section(header: Text("Reminders"),
                        footer: Text("Reminders arrive at 9:00 am for bills that are not marked paid.")) {
                    Toggle(isOn: $store.data.remindersOn) {
                        Label { Text("Bill reminders") } icon: { SettingsIcon(symbol: "bell.badge.fill", color: .red) }
                    }
                    if store.data.remindersOn {
                        Stepper(value: $store.data.reminderDaysBefore, in: 0...7) {
                            Text(store.data.reminderDaysBefore == 0
                                 ? "Only on the due day"
                                 : "Also \(store.data.reminderDaysBefore) \(store.data.reminderDaysBefore == 1 ? "day" : "days") before")
                        }
                    }
                }

                Section(header: Text("Manual backup"),
                        footer: Text("Share a backup to Notes or Mail, and paste it back with Restore.")) {
                    ShareLink(item: store.backupJSON(), subject: Text("Pocketbook backup")) {
                        Label("Share backup", systemImage: "square.and.arrow.up")
                    }
                    NavigationLink {
                        RestoreView()
                    } label: {
                        Label("Restore from backup", systemImage: "arrow.counterclockwise")
                    }
                }

                Section {
                    Button(role: .destructive) { confirmErase = true } label: {
                        Label { Text("Erase all data") } icon: { SettingsIcon(symbol: "trash.fill", color: .gray) }
                    }
                        .confirmationDialog("Erase every bill, entry and goal on this device?",
                                            isPresented: $confirmErase, titleVisibility: .visible) {
                            Button("Erase everything", role: .destructive) {
                                store.eraseAll()
                                dismiss()
                            }
                        }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder],
                          allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let url = urls.first {
                    Task { await sync.folderPicked(url) }
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { commit() } }
            }
            .onAppear {
                if loaded { return }
                loaded = true
                let b = store.data.budget
                budgetText = b <= 0 ? "" : (b == b.rounded() ? String(Int(b)) : String(b))
            }
            .onChange(of: store.data.remindersOn) { _, on in
                if on { store.requestNotificationPermission() } else { store.rescheduleReminders() }
            }
            .onChange(of: store.data.reminderDaysBefore) { _, _ in
                store.rescheduleReminders()
            }
        }
    }

    private func commit() {
        if budgetText.trimmingCharacters(in: .whitespaces).isEmpty {
            store.data.budget = 0
        } else if let b = Money.parse(budgetText), b >= 0 {
            store.data.budget = b
        }
        dismiss()
    }
}

/// Folder choice and options for the cloud buttons.
struct SyncSection: View {
    @EnvironmentObject var sync: BackupManager
    @Binding var picking: Bool

    private var lastText: String {
        if let d = sync.lastSaveTime {
            return d.formatted(date: .abbreviated, time: .shortened)
        }
        return "Not yet"
    }

    private var footerText: String {
        if sync.folderName == nil {
            return "Pick a folder in iCloud Drive once. Then the cloud buttons at the top of every screen save and load with one tap. On your iPad, install the app the same way and pick the same folder."
        }
        return "Up arrow: save this device to iCloud. Down arrow: load the newest copy. An orange dot means unsaved changes, a blue dot means newer data is waiting in iCloud."
    }

    var body: some View {
        Section(header: Text("iCloud Drive sync"), footer: Text(footerText)) {
            if sync.folderName == nil {
                Button {
                    picking = true
                } label: {
                    Label("Choose iCloud Drive folder…", systemImage: "folder.badge.plus")
                }
            } else {
                LabeledContent("Folder", value: sync.folderName ?? "")
                LabeledContent("Last saved", value: lastText)
                Toggle("Save automatically after changes", isOn: $sync.autoOn)
                Button {
                    picking = true
                } label: {
                    Label("Change folder…", systemImage: "folder")
                }
            }
            if !sync.status.isEmpty {
                Text(sync.status)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }
}

struct RestoreView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var failed = false
    @State private var confirm = false

    var body: some View {
        Form {
            Section(header: Text("Paste your backup text"),
                    footer: Text("Restoring replaces everything currently in the app.")) {
                TextEditor(text: $text)
                    .frame(minHeight: 180)
                    .font(.system(.footnote, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
            Section {
                Button("Restore") { confirm = true }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .confirmationDialog("Replace all current data?", isPresented: $confirm,
                                        titleVisibility: .visible) {
                        Button("Replace", role: .destructive) {
                            if store.restore(from: text) { dismiss() } else { failed = true }
                        }
                    }
            }
        }
        .navigationTitle("Restore")
        .navigationBarTitleDisplayMode(.inline)
        .alert("That is not a Pocketbook backup", isPresented: $failed) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Copy the whole backup text and try again.")
        }
    }
}
