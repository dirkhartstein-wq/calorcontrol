import Foundation
import Combine
#if canImport(UserNotifications)
import UserNotifications
#endif

/// Zentraler Speicher für Heiz-/Ventilverlauf, eigene Wochenplan-Vorlagen,
/// iCloud-KVS-Abgleich, CSV-Export und gedrosselte Batterie-Warnungen.
public final class HeatingHistoryStore: ObservableObject {
    public static let shared = HeatingHistoryStore()
    
    private static let maxLocalEntries = 1500
    private static let maxICloudEntries = 500
    private static let maxRetentionSeconds: TimeInterval = 90 * 24 * 60 * 60
    private static let minSampleInterval: TimeInterval = 15 * 60
    private static let batteryNotifyThrottleSeconds: TimeInterval = 7 * 24 * 60 * 60
    
    private let templatesDefaultsKey = "CalorControl_CustomTemplates_v1"
    private let scenesDefaultsKey = "CalorControl_CustomScenes_v1"
    private let holidaysDefaultsKey = "CalorControl_PlannedHolidays_v1"
    private let lastBatteryNotifyKey = "CalorControl_LastBatteryNotify_v1"
    private let historyKVSKey = "CalorControl_HeatingHistory_KVS_v1"
    private let templatesKVSKey = "CalorControl_CustomTemplates_KVS_v1"
    private let scenesKVSKey = "CalorControl_CustomScenes_KVS_v1"
    private let holidaysKVSKey = "CalorControl_PlannedHolidays_KVS_v1"
    
    @Published public private(set) var entries: [HeatingHistoryEntry] = []
    @Published public private(set) var customTemplates: [CustomScheduleTemplate] = []
    @Published public private(set) var customScenes: [CustomHeatingScene] = []
    @Published public private(set) var plannedHolidays: [PlannedHoliday] = []
    
    private var localHistoryURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("CalorControl_HeatingHistory.json")
    }
    
    private init() {
        loadLocalHistory()
        loadLocalTemplates()
        loadLocalScenes()
        loadLocalHolidays()
        mergeFromICloud()
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(iCloudDidChange(_:)),
            name: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: NSUbiquitousKeyValueStore.default
        )
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
    }
    
    // MARK: - Heizverlauf aufzeichnen
    
    public func recordSample(from thermostat: Thermostat) {
        if ThermostatManager.shared.isDemoMode { return }
        let now = Date()
        let mode: String
        if thermostat.isBoost {
            mode = "Boost"
        } else if thermostat.isHoliday {
            mode = "Urlaub"
        } else if thermostat.isManual {
            mode = "Manuell"
        } else {
            mode = "Auto"
        }
        
        let effectiveValve = thermostat.effectiveValvePosition
        let shouldRecord: Bool
        if let last = entries.last(where: { $0.deviceId == thermostat.id }) {
            let elapsed = now.timeIntervalSince(last.timestamp)
            let tempDiff = abs(thermostat.targetTemperature - last.targetTemperature)
            let valveDiff = abs(effectiveValve - last.valvePosition)
            let modeChanged = (last.modeLabel != mode || last.isBoost != thermostat.isBoost || last.isHoliday != thermostat.isHoliday)
            shouldRecord = elapsed >= Self.minSampleInterval || tempDiff >= 0.5 || valveDiff >= 5 || modeChanged
        } else {
            shouldRecord = true
        }
        
        guard shouldRecord else { return }
        
        let entry = HeatingHistoryEntry(
            timestamp: now,
            deviceId: thermostat.id,
            deviceName: thermostat.displayName,
            roomName: thermostat.roomName,
            targetTemperature: thermostat.targetTemperature,
            valvePosition: effectiveValve,
            modeLabel: mode,
            isBoost: thermostat.isBoost,
            isHoliday: thermostat.isHoliday
        )
        
        entries.append(entry)
        trimEntries()
        saveLocalHistory()
        syncHistoryToICloud()
    }
    
    public func clearHistory() {
        entries.removeAll()
        saveLocalHistory()
        syncHistoryToICloud()
    }
    
    // MARK: - Eigene Wochenplan-Vorlagen
    
    @discardableResult
    public func addCustomTemplate(name: String, days: [DaySchedule]) -> CustomScheduleTemplate? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let sortedDays = days.sorted { $0.dayIndex < $1.dayIndex }
        let template = CustomScheduleTemplate(name: trimmed, days: sortedDays)
        customTemplates.insert(template, at: 0)
        saveLocalTemplates()
        syncTemplatesToICloud()
        AppLogger.shared.log("SCHEDULE", "Eigene Vorlage '\(trimmed)' gespeichert")
        return template
    }
    
    public func deleteCustomTemplate(id: UUID) {
        customTemplates.removeAll { $0.id == id }
        saveLocalTemplates()
        syncTemplatesToICloud()
    }
    
    // MARK: - Eigene Heizszenen
    
    public func saveCustomScene(_ scene: CustomHeatingScene) {
        if let idx = customScenes.firstIndex(where: { $0.id == scene.id }) {
            customScenes[idx] = scene
        } else {
            customScenes.insert(scene, at: 0)
        }
        saveLocalScenes()
        syncScenesToICloud()
        AppLogger.shared.log("CMD", "Eigene Szene '\(scene.name)' gespeichert (\(scene.rules.count) Regeln)")
    }
    
    public func deleteCustomScene(id: UUID) {
        customScenes.removeAll { $0.id == id }
        saveLocalScenes()
        syncScenesToICloud()
    }
    
    // MARK: - Vorgemerkte Urlaube (mit lokaler Start-Erinnerung)
    
    public func savePlannedHoliday(_ holiday: PlannedHoliday) {
        if let idx = plannedHolidays.firstIndex(where: { $0.id == holiday.id }) {
            plannedHolidays[idx] = holiday
        } else {
            plannedHolidays.append(holiday)
        }
        plannedHolidays.sort { $0.startDate < $1.startDate }
        saveLocalHolidays()
        syncHolidaysToICloud()
        
        if holiday.reminderScheduled {
            requestNotificationPermissionIfNeeded()
            scheduleHolidayReminder(for: holiday)
        } else {
            cancelHolidayReminder(id: holiday.id)
        }
        AppLogger.shared.log("CMD", "Urlaub '\(holiday.title)' vorgemerkt")
    }
    
    public func deletePlannedHoliday(id: UUID) {
        plannedHolidays.removeAll { $0.id == id }
        saveLocalHolidays()
        syncHolidaysToICloud()
        cancelHolidayReminder(id: id)
    }
    
    private func scheduleHolidayReminder(for holiday: PlannedHoliday) {
        #if canImport(UserNotifications)
        let center = UNUserNotificationCenter.current()
        let identifier = "calorcontrol_holiday_\(holiday.id.uuidString)"
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard holiday.startDate > Date().addingTimeInterval(5) else { return }
        
        let content = UNMutableNotificationContent()
        content.title = NSLocalizedString("Urlaub startet heute", comment: "Planned holiday reminder title")
        let template = NSLocalizedString("Tippe hier, um „%@“ (%.1f °C) jetzt an deine Thermostate zu übertragen.", comment: "Planned holiday reminder body")
        content.body = String(format: template, holiday.title, holiday.temperature)
        content.sound = .default
        
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: holiday.startDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        center.add(request)
        #endif
    }
    
    private func cancelHolidayReminder(id: UUID) {
        #if canImport(UserNotifications)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["calorcontrol_holiday_\(id.uuidString)"])
        #endif
    }
    
    // MARK: - Backup-Wiederherstellung / Zusammenführen
    
    public func replaceOrMerge(
        history: [HeatingHistoryEntry],
        templates: [CustomScheduleTemplate],
        scenes: [CustomHeatingScene] = [],
        holidays: [PlannedHoliday] = [],
        clearExisting: Bool
    ) {
        if clearExisting {
            entries = history.sorted { $0.timestamp < $1.timestamp }
            customTemplates = templates.sorted { $0.createdAt > $1.createdAt }
            if !scenes.isEmpty {
                customScenes = scenes.sorted { $0.createdAt > $1.createdAt }
            }
            if !holidays.isEmpty {
                plannedHolidays = holidays.sorted { $0.startDate < $1.startDate }
            }
        } else {
            var entryMap = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
            for h in history { entryMap[h.id] = h }
            entries = entryMap.values.sorted { $0.timestamp < $1.timestamp }
            
            var tplMap = Dictionary(uniqueKeysWithValues: customTemplates.map { ($0.id, $0) })
            for t in templates { tplMap[t.id] = t }
            customTemplates = tplMap.values.sorted { $0.createdAt > $1.createdAt }
            
            var sceneMap = Dictionary(uniqueKeysWithValues: customScenes.map { ($0.id, $0) })
            for s in scenes { sceneMap[s.id] = s }
            customScenes = sceneMap.values.sorted { $0.createdAt > $1.createdAt }
            
            var holMap = Dictionary(uniqueKeysWithValues: plannedHolidays.map { ($0.id, $0) })
            for hol in holidays { holMap[hol.id] = hol }
            plannedHolidays = holMap.values.sorted { $0.startDate < $1.startDate }
        }
        trimEntries()
        saveLocalHistory()
        saveLocalTemplates()
        saveLocalScenes()
        saveLocalHolidays()
        syncToICloud()
    }
    
    // MARK: - CSV-Export (UTF-8 mit BOM, Semikolon-getrennt für Excel & Numbers)
    
    public func exportCSVFileURL(deviceId: UUID? = nil) -> URL? {
        let filtered: [HeatingHistoryEntry]
        if let deviceId = deviceId {
            filtered = entries.filter { $0.deviceId == deviceId }.sorted { $0.timestamp < $1.timestamp }
        } else {
            filtered = entries.sorted { $0.timestamp < $1.timestamp }
        }
        
        let dateFmt = DateFormatter()
        dateFmt.locale = Locale(identifier: "de_DE")
        dateFmt.dateFormat = "dd.MM.yyyy"
        
        let timeFmt = DateFormatter()
        timeFmt.locale = Locale(identifier: "de_DE")
        timeFmt.dateFormat = "HH:mm:ss"
        
        var lines: [String] = []
        lines.append("Datum;Uhrzeit;Raum;Thermostat;Solltemperatur (°C);Ventilöffnung (%);Modus;Boost")
        
        for item in filtered {
            let dateStr = dateFmt.string(from: item.timestamp)
            let timeStr = timeFmt.string(from: item.timestamp)
            let room = csvEscape(item.roomName ?? "")
            let name = csvEscape(item.deviceName)
            let temp = String(format: "%.1f", item.targetTemperature).replacingOccurrences(of: ".", with: ",")
            let valve = "\(item.valvePosition)"
            let mode = csvEscape(item.modeLabel)
            let boost = item.isBoost ? "Ja" : "Nein"
            lines.append("\(dateStr);\(timeStr);\(room);\(name);\(temp);\(valve);\(mode);\(boost)")
        }
        
        let bom = "\u{FEFF}"
        let csvContent = bom + lines.joined(separator: "\r\n")
        
        let fileFmt = DateFormatter()
        fileFmt.dateFormat = "yyyy-MM-dd"
        let suffix = fileFmt.string(from: Date())
        let fileName = deviceId == nil
            ? "CalorControl_Heizverlauf_\(suffix).csv"
            : "CalorControl_Heizverlauf_Raum_\(suffix).csv"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try csvContent.write(to: url, atomically: true, encoding: .utf8)
            AppLogger.shared.log("EXPORT", "CSV erstellt: \(fileName) (\(filtered.count) Zeilen)")
            return url
        } catch {
            AppLogger.shared.log("ERROR", "CSV-Export fehlgeschlagen: \(error.localizedDescription)")
            return nil
        }
    }
    
    private func csvEscape(_ value: String) -> String {
        let cleaned = value.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
        if cleaned.contains(";") || cleaned.contains("\"") {
            return "\"\(cleaned.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return cleaned
    }
    
    // MARK: - Lokale Batterie-Warnung (max. 1x pro Woche je Gerät)
    
    public func requestNotificationPermissionIfNeeded() {
        #if canImport(UserNotifications)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        #endif
    }
    
    public func maybeNotifyLowBattery(for thermostat: Thermostat) {
        if ThermostatManager.shared.isDemoMode { return }
        guard thermostat.isLowBattery,
              AppSettingsManager.shared.settings.lowBatteryNotificationsEnabled else { return }
        
        let now = Date()
        var lastMap = UserDefaults.standard.dictionary(forKey: lastBatteryNotifyKey) as? [String: TimeInterval] ?? [:]
        let key = thermostat.id.uuidString
        if let lastTime = lastMap[key], now.timeIntervalSince1970 - lastTime < Self.batteryNotifyThrottleSeconds {
            return
        }
        
        lastMap[key] = now.timeIntervalSince1970
        UserDefaults.standard.set(lastMap, forKey: lastBatteryNotifyKey)
        
        #if canImport(UserNotifications)
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
            let content = UNMutableNotificationContent()
            content.title = NSLocalizedString("Batterie schwach", comment: "Low battery notification title")
            let template = NSLocalizedString("Das Thermostat „%@“ meldet einen schwachen Batteriestand.", comment: "Low battery notification body")
            content.body = String(format: template, thermostat.displayName)
            content.sound = .default
            let request = UNNotificationRequest(
                identifier: "calorcontrol_lowbat_\(key)",
                content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
            )
            center.add(request)
        }
        #endif
    }
    
    // MARK: - Persistenz (Lokal + iCloud KVS)
    
    private func trimEntries() {
        let cutoff = Date().addingTimeInterval(-Self.maxRetentionSeconds)
        entries = entries.filter { $0.timestamp >= cutoff }
        if entries.count > Self.maxLocalEntries {
            entries = Array(entries.suffix(Self.maxLocalEntries))
        }
    }
    
    private func loadLocalHistory() {
        guard let data = try? Data(contentsOf: localHistoryURL),
              let decoded = try? JSONDecoder().decode([HeatingHistoryEntry].self, from: data) else {
            entries = []
            return
        }
        entries = decoded.sorted { $0.timestamp < $1.timestamp }
        trimEntries()
    }
    
    private func saveLocalHistory() {
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: localHistoryURL, options: .atomic)
        }
    }
    
    private func loadLocalTemplates() {
        guard let data = UserDefaults.standard.data(forKey: templatesDefaultsKey),
              let decoded = try? JSONDecoder().decode([CustomScheduleTemplate].self, from: data) else {
            customTemplates = []
            return
        }
        customTemplates = decoded.sorted { $0.createdAt > $1.createdAt }
    }
    
    private func saveLocalTemplates() {
        if let data = try? JSONEncoder().encode(customTemplates) {
            UserDefaults.standard.set(data, forKey: templatesDefaultsKey)
        }
    }
    
    private func loadLocalScenes() {
        guard let data = UserDefaults.standard.data(forKey: scenesDefaultsKey),
              let decoded = try? JSONDecoder().decode([CustomHeatingScene].self, from: data) else {
            customScenes = []
            return
        }
        customScenes = decoded.sorted { $0.createdAt > $1.createdAt }
    }
    
    private func saveLocalScenes() {
        if let data = try? JSONEncoder().encode(customScenes) {
            UserDefaults.standard.set(data, forKey: scenesDefaultsKey)
        }
    }
    
    private func loadLocalHolidays() {
        guard let data = UserDefaults.standard.data(forKey: holidaysDefaultsKey),
              let decoded = try? JSONDecoder().decode([PlannedHoliday].self, from: data) else {
            plannedHolidays = []
            return
        }
        plannedHolidays = decoded.sorted { $0.startDate < $1.startDate }
    }
    
    private func saveLocalHolidays() {
        if let data = try? JSONEncoder().encode(plannedHolidays) {
            UserDefaults.standard.set(data, forKey: holidaysDefaultsKey)
        }
    }
    
    public func syncToICloud() {
        syncHistoryToICloud()
        syncTemplatesToICloud()
        syncScenesToICloud()
        syncHolidaysToICloud()
    }
    
    private func syncHistoryToICloud() {
        let capped = Array(entries.suffix(Self.maxICloudEntries))
        guard let data = try? JSONEncoder().encode(capped), data.count < 700_000 else { return }
        let kvs = NSUbiquitousKeyValueStore.default
        kvs.set(data, forKey: historyKVSKey)
        kvs.synchronize()
    }
    
    private func syncTemplatesToICloud() {
        guard let data = try? JSONEncoder().encode(customTemplates), data.count < 200_000 else { return }
        let kvs = NSUbiquitousKeyValueStore.default
        kvs.set(data, forKey: templatesKVSKey)
        kvs.synchronize()
    }
    
    private func syncScenesToICloud() {
        guard let data = try? JSONEncoder().encode(customScenes), data.count < 150_000 else { return }
        let kvs = NSUbiquitousKeyValueStore.default
        kvs.set(data, forKey: scenesKVSKey)
        kvs.synchronize()
    }
    
    private func syncHolidaysToICloud() {
        guard let data = try? JSONEncoder().encode(plannedHolidays), data.count < 100_000 else { return }
        let kvs = NSUbiquitousKeyValueStore.default
        kvs.set(data, forKey: holidaysKVSKey)
        kvs.synchronize()
    }
    
    private func mergeFromICloud() {
        let kvs = NSUbiquitousKeyValueStore.default
        kvs.synchronize()
        var changedAny = false
        if let data = kvs.data(forKey: historyKVSKey),
           let cloudEntries = try? JSONDecoder().decode([HeatingHistoryEntry].self, from: data) {
            var map = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
            let beforeCount = map.count
            for e in cloudEntries { map[e.id] = e }
            if map.count > beforeCount {
                entries = map.values.sorted { $0.timestamp < $1.timestamp }
                trimEntries()
                saveLocalHistory()
                changedAny = true
            }
        }
        
        if let data = kvs.data(forKey: templatesKVSKey),
           let cloudTemplates = try? JSONDecoder().decode([CustomScheduleTemplate].self, from: data) {
            var map = Dictionary(uniqueKeysWithValues: customTemplates.map { ($0.id, $0) })
            let beforeCount = map.count
            for t in cloudTemplates { map[t.id] = t }
            if map.count > beforeCount {
                customTemplates = map.values.sorted { $0.createdAt > $1.createdAt }
                saveLocalTemplates()
                changedAny = true
            }
        }
        
        if let data = kvs.data(forKey: scenesKVSKey),
           let cloudScenes = try? JSONDecoder().decode([CustomHeatingScene].self, from: data) {
            var map = Dictionary(uniqueKeysWithValues: customScenes.map { ($0.id, $0) })
            let beforeCount = map.count
            for s in cloudScenes { map[s.id] = s }
            if map.count > beforeCount {
                customScenes = map.values.sorted { $0.createdAt > $1.createdAt }
                saveLocalScenes()
                changedAny = true
            }
        }
        
        if let data = kvs.data(forKey: holidaysKVSKey),
           let cloudHolidays = try? JSONDecoder().decode([PlannedHoliday].self, from: data) {
            var map = Dictionary(uniqueKeysWithValues: plannedHolidays.map { ($0.id, $0) })
            let beforeCount = map.count
            for h in cloudHolidays { map[h.id] = h }
            if map.count > beforeCount {
                plannedHolidays = map.values.sorted { $0.startDate < $1.startDate }
                saveLocalHolidays()
                changedAny = true
            }
        }
        if changedAny {
            AppLogger.shared.log("BACKUP", "Verlauf/Vorlagen/Szenen aus iCloud zusammengeführt")
        }
    }
    
    @objc private func iCloudDidChange(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            self?.mergeFromICloud()
        }
    }
}
