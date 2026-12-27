import Foundation
import Combine
#if canImport(UIKit)
import UIKit
#endif

/// Verwaltet lokale und iCloud-Sicherungen für CalorControl
public final class BackupManager: ObservableObject {
    public static let shared = BackupManager()
    
    public static let maxBackupCount = 10
    private let iCloudIndexKey = "CalorBT_Backups_Index_v1"
    private let iCloudItemPrefix = "CalorBT_Backup_Item_"
    private let firstLaunchKey = "CalorBT_HasCompletedInitialSetup_v1"
    
    @Published public var backups: [AppBackup] = []
    @Published public var isSyncing: Bool = false
    @Published public var lastSyncError: String? = nil
    
    private var cancellables = Set<AnyCancellable>()
    
    public init() {
        createLocalBackupDirectoryIfNeeded()
        loadAllBackups()
        
        // Auf externe Änderungen in der iCloud (z.B. Backup von anderem Gerät wie iPad/iPhone) lauschen
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(iCloudStoreDidChange(_:)),
            name: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: NSUbiquitousKeyValueStore.default
        )
        
        // iCloud synchronisieren
        NSUbiquitousKeyValueStore.default.synchronize()
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
    }
    
    // MARK: - Aktueller Gerätetyp & Name
    
    public var currentDeviceType: BackupDeviceType {
        #if canImport(UIKit)
        if UIDevice.current.userInterfaceIdiom == .pad {
            return .iPad
        }
        return .iPhone
        #else
        return .iPhone
        #endif
    }
    
    public var currentDeviceName: String {
        #if canImport(UIKit)
        return UIDevice.current.name
        #else
        return "Apple Device"
        #endif
    }
    
    // MARK: - Lokale Verzeichnispfade
    
    private var localBackupDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("CalorBT_Backups", isDirectory: true)
    }
    
    private func createLocalBackupDirectoryIfNeeded() {
        let dir = localBackupDirectory
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }
    
    // MARK: - Laden aller Sicherungen (Lokal + iCloud)
    
    public func loadAllBackups() {
        var map: [String: AppBackup] = [:]
        
        // 1. Lokale Dateien laden
        let localDir = localBackupDirectory
        if let files = try? FileManager.default.contentsOfDirectory(at: localDir, includingPropertiesForKeys: nil) {
            for file in files where file.pathExtension.lowercased() == "json" {
                if let data = try? Data(contentsOf: file),
                   let backup = try? JSONDecoder().decode(AppBackup.self, from: data) {
                    map[backup.id] = backup
                }
            }
        }
        
        // 2. iCloud KVS Sicherungen laden
        NSUbiquitousKeyValueStore.default.synchronize()
        if let indexList = NSUbiquitousKeyValueStore.default.array(forKey: iCloudIndexKey) as? [String] {
            for id in indexList {
                if let data = NSUbiquitousKeyValueStore.default.data(forKey: iCloudItemPrefix + id),
                   let backup = try? JSONDecoder().decode(AppBackup.self, from: data) {
                    if let existing = map[id] {
                        var merged = existing
                        merged.isStoredInICloud = true
                        map[id] = merged
                    } else {
                        var cloudBackup = backup
                        cloudBackup.isStoredInICloud = true
                        map[id] = cloudBackup
                        // Lokal als Cache speichern
                        saveToLocalFile(cloudBackup)
                    }
                }
            }
        }
        
        // Nach Erstelldatum sortieren (neueste zuerst)
        let sorted = map.values.sorted { $0.createdAt > $1.createdAt }
        
        // Rollierend auf maximal maxBackupCount (10) begrenzen
        self.backups = enforceLimit(backups: sorted)
    }
    
    // MARK: - Sicherung erstellen
    
    /// Erstellt eine manuelle Komplettsicherung aller Geräte
    @discardableResult
    public func createAllDevicesBackup(items: [ThermostatBackupItem]) -> AppBackup {
        let prefix = currentDeviceType.rawValue // "iPhone" oder "iPad"
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let timestamp = formatter.string(from: Date())
        let backupId = "\(prefix)_\(timestamp)"
        
        let backup = AppBackup(
            id: backupId,
            deviceType: currentDeviceType,
            deviceName: currentDeviceName,
            createdAt: Date(),
            scope: .allDevices,
            items: items,
            appSettings: AppSettingsManager.shared.settings,
            customTemplates: HeatingHistoryStore.shared.customTemplates,
            heatingHistory: Array(HeatingHistoryStore.shared.entries.suffix(150)),
            customScenes: HeatingHistoryStore.shared.customScenes,
            plannedHolidays: HeatingHistoryStore.shared.plannedHolidays,
            appVersion: AppVersion.fullString,
            isStoredInICloud: true
        )
        
        saveBackup(backup)
        HeatingHistoryStore.shared.syncToICloud()
        AppLogger.shared.log("BACKUP", "Komplettsicherung '\(backup.id)' mit \(items.count) Geräten, Vorlagen & Verlauf erstellt (Lokal & iCloud)")
        return backup
    }
    
    /// Erstellt eine Sicherung für ein einzelnes Thermostat
    @discardableResult
    public func createSingleDeviceBackup(item: ThermostatBackupItem) -> AppBackup {
        let prefix = currentDeviceType.rawValue
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let timestamp = formatter.string(from: Date())
        let safeName = item.displayName.replacingOccurrences(of: " ", with: "_").prefix(12)
        let backupId = "\(prefix)_\(safeName)_\(timestamp)"
        
        let backup = AppBackup(
            id: backupId,
            deviceType: currentDeviceType,
            deviceName: currentDeviceName,
            createdAt: Date(),
            scope: .singleDevice,
            targetDeviceName: item.displayName,
            targetDeviceId: item.id,
            items: [item],
            appVersion: AppVersion.fullString,
            isStoredInICloud: true
        )
        
        saveBackup(backup)
        AppLogger.shared.log("BACKUP", "Einzelsicherung '\(backup.id)' für \(item.displayName) erstellt (Lokal & iCloud)")
        return backup
    }
    
    // MARK: - Speichern & Begrenzung auf 10 Sicherungen
    
    private func saveBackup(_ backup: AppBackup) {
        // 1. Lokal sichern
        saveToLocalFile(backup)
        
        // 2. In iCloud KVS sichern
        saveToICloud(backup)
        
        // 3. Zur Liste hinzufügen und auf max 10 begrenzen
        var current = backups.filter { $0.id != backup.id }
        current.insert(backup, at: 0)
        backups = enforceLimit(backups: current)
    }
    
    private func saveToLocalFile(_ backup: AppBackup) {
        createLocalBackupDirectoryIfNeeded()
        let fileURL = localBackupDirectory.appendingPathComponent("\(backup.id).json")
        if let data = try? JSONEncoder().encode(backup) {
            try? data.write(to: fileURL, options: .atomic)
            // Hinweis: Wir setzen KEIN isExcludedFromBackup, sodass iOS-Systeme
            // diese Dateien automatisch beim regulären iCloud-/iTunes-Gerätebackup sichern!
        }
    }
    
    private func saveToICloud(_ backup: AppBackup) {
        guard let data = try? JSONEncoder().encode(backup) else { return }
        let store = NSUbiquitousKeyValueStore.default
        let itemKey = iCloudItemPrefix + backup.id
        store.set(data, forKey: itemKey)
        
        // Index aktualisieren
        var index = store.array(forKey: iCloudIndexKey) as? [String] ?? []
        if !index.contains(backup.id) {
            index.insert(backup.id, at: 0)
        }
        store.set(index, forKey: iCloudIndexKey)
        store.synchronize()
    }
    
    /// Stellt sicher, dass maximal 10 Sicherungen aufbewahrt werden (ältere werden verworfen)
    private func enforceLimit(backups: [AppBackup]) -> [AppBackup] {
        guard backups.count > Self.maxBackupCount else { return backups }
        
        let kept = Array(backups.prefix(Self.maxBackupCount))
        let discarded = Array(backups.dropFirst(Self.maxBackupCount))
        
        for old in discarded {
            deleteBackupFiles(id: old.id)
            AppLogger.shared.log("BACKUP", "Alte Sicherung '\(old.id)' automatisch verworfen (FIFO-Limit: \(Self.maxBackupCount))")
        }
        
        return kept
    }
    
    // MARK: - Löschen
    
    public func deleteBackup(id: String) {
        deleteBackupFiles(id: id)
        backups.removeAll { $0.id == id }
        AppLogger.shared.log("BACKUP", "Sicherung '\(id)' gelöscht")
    }
    
    private func deleteBackupFiles(id: String) {
        // Lokal löschen
        let fileURL = localBackupDirectory.appendingPathComponent("\(id).json")
        try? FileManager.default.removeItem(at: fileURL)
        
        // Aus iCloud KVS löschen
        let store = NSUbiquitousKeyValueStore.default
        let itemKey = iCloudItemPrefix + id
        store.removeObject(forKey: itemKey)
        
        var index = store.array(forKey: iCloudIndexKey) as? [String] ?? []
        index.removeAll { $0 == id }
        store.set(index, forKey: iCloudIndexKey)
        store.synchronize()
    }
    
    // MARK: - Import von extern (AirDrop, Multipeer, Dateien-App)
    
    public func importReceivedBackup(_ backup: AppBackup) {
        saveToLocalFile(backup)
        var current = backups.filter { $0.id != backup.id }
        current.insert(backup, at: 0)
        backups = enforceLimit(backups: current)
        AppLogger.shared.log("BACKUP", "Sicherung '\(backup.id)' erfolgreich importiert")
    }
    
    public func exportBackupFileURL(backup: AppBackup) -> URL? {
        let tempDir = FileManager.default.temporaryDirectory
        let fileURL = tempDir.appendingPathComponent("CalorControl_\(backup.id).calorcontrol")
        if let data = try? JSONEncoder().encode(backup) {
            try? data.write(to: fileURL, options: .atomic)
            return fileURL
        }
        return nil
    }
    
    @discardableResult
    public func importBackup(from fileURL: URL, into manager: ThermostatManager? = nil) -> AppBackup? {
        guard let data = try? Data(contentsOf: fileURL),
              let backup = try? JSONDecoder().decode(AppBackup.self, from: data) else {
            return nil
        }
        importReceivedBackup(backup)
        if let m = manager {
            m.restoreFromBackup(backup)
        }
        return backup
    }
    
    // MARK: - Erstmaliger App-Start & iCloud-Prüfung
    
    /// Prüft, ob der Benutzer die App zum ersten Mal startet
    public var isFirstLaunch: Bool {
        !UserDefaults.standard.bool(forKey: firstLaunchKey)
    }
    
    public func markInitialSetupCompleted() {
        UserDefaults.standard.set(true, forKey: firstLaunchKey)
    }
    
    /// Prüft beim Erststart, ob eine Sicherung in der iCloud vorhanden ist
    public func checkForICloudBackupOnFirstLaunch() -> AppBackup? {
        loadAllBackups()
        
        // Gibt es überhaupt Backups?
        guard !backups.isEmpty else { return nil }
        
        // Bevorzuge eine Komplettsicherung, ansonsten die neueste Sicherung
        if let complete = backups.first(where: { $0.scope == .allDevices }) {
            return complete
        }
        return backups.first
    }
    
    // MARK: - iCloud Synchronisation Callback
    
    @objc private func iCloudStoreDidChange(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            AppLogger.shared.log("BACKUP", "iCloud-Sicherungsstand extern aktualisiert")
            self.loadAllBackups()
        }
    }
}
