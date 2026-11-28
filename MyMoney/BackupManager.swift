import Combine
import Foundation
import SwiftUI
import UIKit

/// What the iCloud Drive file holds: the data, when it was last changed, and on which device.
struct SyncEnvelope: Codable {
    var savedAt: Date
    var device: String
    var data: AppData
}

/// Small message that slides in from the top of the screen.
struct Toast: Identifiable, Equatable {
    let id = UUID()
    let icon: String
    let text: String
    var canUndo: Bool = false
    var isError: Bool = false
    /// Undo restores the last entry change (true) or the last iCloud import (false).
    var undoEntry: Bool = false
}

/// A question the app must ask before it could lose data.
enum SyncAsk: Identifiable, Equatable {
    case overwriteNewerRemote(device: String, date: Date)
    case replaceLocalChanges(device: String, date: Date)

    var id: String {
        switch self {
        case .overwriteNewerRemote: return "overwrite"
        case .replaceLocalChanges: return "replace"
        }
    }
}

/// Saves the app's data to one file in a folder the user picked once (for example in iCloud Drive)
/// and loads it back. Used by the cloud buttons at the top of every screen.
@MainActor
final class BackupManager: ObservableObject {
    static let fileName = "pocketbook-sync.json"

    private static let bookmarkKey = "syncFolderBookmark"
    private static let nameKey = "syncFolderName"
    private static let syncedKey = "syncLastSyncedAt"
    private static let savedTimeKey = "syncLastSaveTime"
    private static let autoKey = "syncAutoOn"

    private enum Pending { case save, load }

    weak var store: Store?

    @Published var folderName: String?
    /// The "savedAt" of the version this device and the file last agreed on.
    @Published var lastSyncedAt: Date?
    /// Clock time of the last successful save from this device.
    @Published var lastSaveTime: Date?
    @Published var busy: Bool = false
    @Published var remoteIsNewer: Bool = false
    @Published var toast: Toast? = nil
    @Published var ask: SyncAsk? = nil
    @Published var showFolderPicker: Bool = false
    @Published var status: String = ""
    @Published var autoOn: Bool {
        didSet { UserDefaults.standard.set(autoOn, forKey: BackupManager.autoKey) }
    }

    private var pending: Pending? = nil
    private var autoTask: Task<Void, Never>? = nil
    private var toastTask: Task<Void, Never>? = nil
    private var undoData: AppData? = nil
    private var undoChange: Date = .distantPast
    private var undoSynced: Date? = nil

    init() {
        let d = UserDefaults.standard
        folderName = d.string(forKey: BackupManager.nameKey)
        let synced = d.double(forKey: BackupManager.syncedKey)
        lastSyncedAt = synced != 0 ? Date(timeIntervalSince1970: synced) : nil
        let saved = d.double(forKey: BackupManager.savedTimeKey)
        lastSaveTime = saved > 0 ? Date(timeIntervalSince1970: saved) : nil
        if d.object(forKey: BackupManager.autoKey) == nil {
            autoOn = true
        } else {
            autoOn = d.bool(forKey: BackupManager.autoKey)
        }
    }

    static var deviceName: String {
        return UIDevice.current.model
    }

    // MARK: - Buttons

    func saveTapped() {
        Task { await save(force: false, manual: true) }
    }

    func loadTapped() {
        Task { await load(force: false) }
    }

    // MARK: - Folder

    /// Called when a folder was picked (from the cloud buttons or from Settings).
    func folderPicked(_ url: URL) async {
        let started = url.startAccessingSecurityScopedResource()
        defer { if started { url.stopAccessingSecurityScopedResource() } }
        do {
            let bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(bookmark, forKey: BackupManager.bookmarkKey)
            UserDefaults.standard.set(url.lastPathComponent, forKey: BackupManager.nameKey)
            folderName = url.lastPathComponent
            status = ""
        } catch {
            status = "Could not use that folder. Pick a different one."
            show(Toast(icon: "exclamationmark.icloud.fill", text: "Could not use that folder", isError: true))
            pending = nil
            return
        }
        let next = pending
        pending = nil
        switch next {
        case .save?:
            await save(force: false, manual: true)
        case .load?:
            await load(force: false)
        case nil:
            await checkRemote()
        }
    }

    func folderPickerCancelled() {
        pending = nil
    }

    private func resolveFolder() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: BackupManager.bookmarkKey) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil,
                                 bookmarkDataIsStale: &stale) else { return nil }
        if stale {
            let started = url.startAccessingSecurityScopedResource()
            if let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
                UserDefaults.standard.set(fresh, forKey: BackupManager.bookmarkKey)
            }
            if started { url.stopAccessingSecurityScopedResource() }
        }
        return url
    }

    // MARK: - Save

    func save(force: Bool, manual: Bool) async {
        guard let store = store else { return }
        guard let folder = resolveFolder() else {
            if manual {
                pending = .save
                showFolderPicker = true
            }
            return
        }
        if busy { return }
        busy = true
        defer { busy = false }

        let started = folder.startAccessingSecurityScopedResource()
        defer { if started { folder.stopAccessingSecurityScopedResource() } }
        let target = folder.appendingPathComponent(BackupManager.fileName)

        if !force, let remote = await readEnvelope(target) {
            let agreed = lastSyncedAt ?? .distantPast
            if remote.savedAt > agreed && remote.savedAt != store.lastChange {
                remoteIsNewer = true
                if manual {
                    ask = .overwriteNewerRemote(device: remote.device, date: remote.savedAt)
                }
                return
            }
        }

        let envelope = SyncEnvelope(savedAt: store.lastChange, device: BackupManager.deviceName, data: store.data)
        do {
            let raw = try BackupManager.encode(envelope)
            try await Task.detached { try BackupManager.write(data: raw, to: target) }.value
            setSynced(envelope.savedAt)
            let now = Date()
            lastSaveTime = now
            UserDefaults.standard.set(now.timeIntervalSince1970, forKey: BackupManager.savedTimeKey)
            remoteIsNewer = false
            status = ""
            if manual {
                show(Toast(icon: "checkmark.icloud.fill", text: "Saved to iCloud Drive"))
            }
        } catch {
            status = "Could not save. Check that the folder still exists."
            if manual {
                show(Toast(icon: "exclamationmark.icloud.fill", text: "Could not save", isError: true))
            }
        }
    }

    /// Called after every change. Waits a few seconds so a burst of edits makes one save.
    /// Never overwrites a newer copy from another device; it marks the import button instead.
    func scheduleAutoBackup(delaySeconds: Double = 3) {
        guard folderName != nil, autoOn else { return }
        autoTask?.cancel()
        autoTask = Task { [weak self] in
            if delaySeconds > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delaySeconds * 1_000_000_000))
            }
            if Task.isCancelled { return }
            guard let self = self else { return }
            await self.save(force: false, manual: false)
        }
    }

    // MARK: - Load

    func load(force: Bool) async {
        guard let store = store else { return }
        guard let folder = resolveFolder() else {
            pending = .load
            showFolderPicker = true
            return
        }
        if busy { return }
        busy = true
        defer { busy = false }

        let started = folder.startAccessingSecurityScopedResource()
        defer { if started { folder.stopAccessingSecurityScopedResource() } }
        let target = folder.appendingPathComponent(BackupManager.fileName)

        guard let remote = await readEnvelope(target) else {
            show(Toast(icon: "icloud.slash", text: "Nothing saved in iCloud yet"))
            return
        }

        if !force && remote.savedAt <= store.lastChange {
            remoteIsNewer = false
            if remote.savedAt == store.lastChange {
                setSynced(remote.savedAt)
                show(Toast(icon: "checkmark.circle.fill", text: "Already up to date"))
            } else {
                show(Toast(icon: "iphone", text: "This device is newer. Tap save to upload it."))
            }
            return
        }

        let agreed = lastSyncedAt ?? .distantPast
        let hasLocalChanges = store.lastChange > agreed
        if hasLocalChanges && !force {
            ask = .replaceLocalChanges(device: remote.device, date: remote.savedAt)
            return
        }

        undoData = store.data
        undoChange = store.lastChange
        undoSynced = lastSyncedAt
        store.applyImported(remote.data, changedAt: remote.savedAt)
        setSynced(remote.savedAt)
        remoteIsNewer = false
        show(Toast(icon: "arrow.down.circle.fill", text: "Loaded from \(remote.device)", canUndo: true))
    }

    func undoImport() {
        guard let store = store, let previous = undoData else { return }
        store.applyImported(previous, changedAt: undoChange)
        lastSyncedAt = undoSynced
        if let s = undoSynced {
            UserDefaults.standard.set(s.timeIntervalSince1970, forKey: BackupManager.syncedKey)
        } else {
            UserDefaults.standard.removeObject(forKey: BackupManager.syncedKey)
        }
        undoData = nil
        show(Toast(icon: "arrow.uturn.backward.circle.fill", text: "Import undone"))
    }

    /// Looks at the file without changing anything, to light up the import button.
    func checkRemote() async {
        guard let store = store, let folder = resolveFolder(), !busy else { return }
        let started = folder.startAccessingSecurityScopedResource()
        defer { if started { folder.stopAccessingSecurityScopedResource() } }
        let target = folder.appendingPathComponent(BackupManager.fileName)
        if let remote = await readEnvelope(target) {
            let newest = max(store.lastChange, lastSyncedAt ?? .distantPast)
            remoteIsNewer = remote.savedAt > newest
        }
    }

    // MARK: - Helpers

    private func setSynced(_ date: Date) {
        lastSyncedAt = date
        UserDefaults.standard.set(date.timeIntervalSince1970, forKey: BackupManager.syncedKey)
    }

    func show(_ t: Toast) {
        withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { toast = t }
        toastTask?.cancel()
        let seconds: UInt64 = t.canUndo ? 6 : 3
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            if Task.isCancelled { return }
            guard let self = self else { return }
            if self.toast?.id == t.id {
                withAnimation(.easeOut(duration: 0.3)) { self.toast = nil }
            }
        }
    }

    private func readEnvelope(_ url: URL) async -> SyncEnvelope? {
        let raw = await Task.detached { try? BackupManager.read(url: url) }.value
        guard let raw = raw else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(SyncEnvelope.self, from: raw)
    }

    static func encode(_ envelope: SyncEnvelope) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return try encoder.encode(envelope)
    }

    // MARK: - File access (coordinated, so iCloud Drive and Google Drive folders work)

    nonisolated static func write(data: Data, to target: URL) throws {
        var coordinationError: NSError?
        var writeError: Error?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(writingItemAt: target, options: .forReplacing, error: &coordinationError) { url in
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                writeError = error
            }
        }
        if let e = coordinationError { throw e }
        if let e = writeError { throw e }
    }

    nonisolated static func read(url: URL) throws -> Data {
        var coordinationError: NSError?
        var readError: Error?
        var result: Data?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { readURL in
            do {
                result = try Data(contentsOf: readURL)
            } catch {
                readError = error
            }
        }
        if let e = coordinationError { throw e }
        if let e = readError { throw e }
        guard let data = result else { throw CocoaError(.fileReadUnknown) }
        return data
    }
}
