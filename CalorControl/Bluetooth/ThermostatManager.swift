import Foundation
import CoreBluetooth
import Combine
import Security
#if canImport(UIKit)
import UIKit
#endif
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Persistiert Daten im iOS-Schlüsselbund (Keychain), sodass sie App-Updates und
/// sogar ein Löschen & Neuinstallieren der App überleben!
public final class KeychainStore {
    public static let shared = KeychainStore()
    private let service = "de.smart.CalorBT.storage"
    
    public func save(key: String, data: Data) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        SecItemDelete(query as CFDictionary)
        SecItemAdd(query as CFDictionary, nil)
    }
    
    public func load(key: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess, let data = item as? Data {
            return data
        }
        return nil
    }
    
    public func delete(key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
    }
}

/// Modell eines gefundenen eQ-3 Thermostats mit Signalstärke und Pairing-Status
public struct DiscoveredDevice: Identifiable, Equatable {
    public var id: UUID
    public var peripheral: CBPeripheral?
    public var name: String
    public var customName: String?
    public var roomName: String?
    public var rssi: Int
    public var lastSeen: Date
    public var isPairingCandidate: Bool
    public var lastTemperature: Double?
    public var isManual: Bool?
    public var isBoost: Bool?
    public var isHoliday: Bool?
    public var valvePosition: Int?
    public var isLowBattery: Bool?
    public var isLocked: Bool?
    
    public var displayName: String {
        if let custom = customName, !custom.trimmingCharacters(in: .whitespaces).isEmpty {
            return custom
        }
        return name
    }
    
    public var modeDescription: String? {
        if isBoost == true {
            return "Boost"
        } else if isHoliday == true {
            return "Urlaub"
        } else if isManual == true {
            return "Manuell"
        } else if isManual == false {
            return "Auto"
        }
        return nil
    }
    
    /// Gibt den tatsächlichen Ventilöffnungsgrad zurück (im Boost immer mindestens 80%)
    public var effectiveValvePosition: Int {
        if isBoost == true {
            return (valvePosition ?? 0) > 0 ? (valvePosition ?? 80) : 80
        }
        return valvePosition ?? 0
    }
    
    public var isOnline: Bool {
        peripheral != nil && Date().timeIntervalSince(lastSeen) < 180
    }
    
    public var isRecentlySeen: Bool {
        Date().timeIntervalSince(lastSeen) < 45
    }
    
    /// Gibt an, ob zwar ein Signal empfangen wurde, dieses aber sehr schwach ist (<= -88 dBm)
    public var isWeakSignal: Bool {
        isRecentlySeen && rssi <= -88
    }
    
    public static func == (lhs: DiscoveredDevice, rhs: DiscoveredDevice) -> Bool {
        lhs.id == rhs.id &&
        lhs.rssi == rhs.rssi &&
        lhs.isPairingCandidate == rhs.isPairingCandidate &&
        lhs.customName == rhs.customName &&
        lhs.lastTemperature == rhs.lastTemperature &&
        lhs.isManual == rhs.isManual &&
        lhs.isBoost == rhs.isBoost &&
        lhs.isHoliday == rhs.isHoliday &&
        lhs.valvePosition == rhs.valvePosition &&
        lhs.isLowBattery == rhs.isLowBattery &&
        lhs.isLocked == rhs.isLocked &&
        (lhs.peripheral != nil) == (rhs.peripheral != nil)
    }
}

/// Vordefinierte Sammel-Szenen für alle erreichbaren Räume
public enum HeatingScene: String, CaseIterable, Identifiable {
    case syncAll
    case eco
    case auto
    case comfort
    case summerOff
    
    public var id: String { rawValue }
    
    public var title: String {
        switch self {
        case .syncAll: return "Alle sync"
        case .eco: return "Alle Eco"
        case .auto: return "Alle Auto"
        case .comfort: return "Alle Komfort"
        case .summerOff: return "Sommerpause"
        }
    }
    
    public var iconName: String {
        switch self {
        case .syncAll: return "arrow.triangle.2.circlepath"
        case .eco: return "moon.fill"
        case .auto: return "calendar"
        case .comfort: return "sun.max.fill"
        case .summerOff: return "snowflake"
        }
    }
    
    public var commandBytes: [UInt8] {
        switch self {
        case .syncAll: return []
        case .eco: return [0x44]
        case .auto: return [0x40, 0x00]
        case .comfort: return [0x43]
        case .summerOff: return [0x41, 0x09] // 4.5°C / OFF (Entkalkungsfahrt bleibt aktiv)
        }
    }
}

/// Verwaltet die CoreBluetooth-Verbindung und das eQ-3 / Calor BT Protokoll
public class ThermostatManager: NSObject, ObservableObject {
    public static let shared = ThermostatManager()
    
    // Bekannte Service-UUIDs (Variante 1 und 2)
    public static let serviceUUID1 = CBUUID(string: "3e135142-652f-90b2-9d92-d3e502e3b33a")
    public static let serviceUUID2 = CBUUID(string: "3e135142-654f-9090-134a-a6ff5bb77046")
    
    // Befehls- & Status-Characteristic (Write & Notify)
    public static let commandCharUUID = CBUUID(string: "3fa4585a-ce4a-3bad-db4b-b8df8179ea09")
    public static let notifyCharUUID = CBUUID(string: "d0e8434d-cd29-0996-af41-6c90f4e0eb2a")
    
    // Persistenz-Schlüssel
    private let customNamesKey = "ThermostatCustomNames"
    private let customRoomsKey = "ThermostatCustomRooms"
    private let savedThermostatsKey = "SavedThermostatsState"
    private let deletedDevicesKey = "ThermostatDeletedIds"
    
    // UI-Bindings via Published
    @Published public var bluetoothState: CBManagerState = .unknown
    @Published public var isScanning: Bool = false
    @Published public var discoveredPeripherals: [CBPeripheral] = []
    @Published public var discoveredDevices: [DiscoveredDevice] = []
    @Published public var unassignedDevices: [DiscoveredDevice] = []
    @Published public var deletedDeviceIds: Set<String> = []
    @Published public var pairingDetectedThermostat: DiscoveredDevice? = nil
    @Published public var autoConnectOnPair: Bool = true
    @Published public var connectedPeripheral: CBPeripheral? = nil
    @Published public var isConnecting: Bool = false
    @Published public var isConnected: Bool = false
    @Published public var statusMessage: String = "Bereit"
    @Published public var thermostat: Thermostat? = nil
    @Published public var lastLoadedScheduleDay: Int? = nil
    @Published public var isFetchingSchedule: Bool = false
    @Published public var isSendingScheduleBatch: Bool = false
    @Published public var scheduleBatchCompleted: Int = 0
    @Published public var scheduleBatchTotal: Int = 0
    @Published public var hasReceivedStatusInSession: Bool = false
    @Published public var showNoStatusWarning: Bool = false
    @Published public var showSyncCompleteBanner: Bool = false
    @Published public var isRunningScene: Bool = false
    @Published public var sceneProgressText: String = ""
    @Published public var sceneResultBanner: String? = nil
    @Published public var isDemoMode: Bool = false
    @Published public var identifyingDeviceId: UUID? = nil
    
    private var demoThermostats: [UUID: Thermostat] = [:]
    private var realDevicesBackup: [DiscoveredDevice] = []
    private var realThermostatBackup: Thermostat? = nil
    
    private var centralManager: CBCentralManager!
    private var commandCharacteristic: CBCharacteristic? = nil
    private var statusPollTimer: Timer?
    private var scheduleCheckTimer: Timer?
    private var connectionWatchdogTimer: Timer?
    private var scanTimeoutTimer: Timer?
    private var schedulePostSyncWorkItem: DispatchWorkItem?
    private var scheduleAckTimeoutWorkItem: DispatchWorkItem?
    private var scheduleNextStepWorkItem: DispatchWorkItem?
    private var syncCompleteHideWorkItem: DispatchWorkItem?
    private var sessionReceivedScheduleDays: Set<Int> = []
    private var sceneQueue: [DiscoveredDevice] = []
    private var activeScene: HeatingScene? = nil
    private var activeSceneDeviceId: UUID? = nil
    private var sceneTotalCount: Int = 0
    private var sceneCompletedCount: Int = 0
    private var sceneSucceededCount: Int = 0
    private var sceneStepTimeoutWorkItem: DispatchWorkItem?
    private var sceneNextDeviceWorkItem: DispatchWorkItem?
    private var sceneBannerHideWorkItem: DispatchWorkItem?
    private var pendingScheduleQueue: [(dayIndex: Int, slots: [ScheduleSlot])] = []
    private var awaitingScheduleAckEq3Day: UInt8? = nil
    private var lastBatchDayName: String = ""
    private var statusResponseCheckWorkItem: DispatchWorkItem?
    private var seenInCurrentScan: Set<UUID> = []
    private var totalBLEPacketsInScan: Set<UUID> = []
    private var backgroundObserver: NSObjectProtocol?
    private var foregroundObserver: NSObjectProtocol?
    
    /// ID des aktuell am nächsten empfangenen bekannten Thermostats (mindestens normales Signal > -86 dBm)
    public var closestReachableDeviceId: UUID? {
        let reachable = discoveredDevices.filter { $0.isRecentlySeen && $0.rssi > -86 }
        guard !reachable.isEmpty else { return nil }
        let strongest = reachable.max(by: { $0.rssi < $1.rssi })
        guard discoveredDevices.count > 1 || (strongest?.rssi ?? -100) >= -75 else { return nil }
        return strongest?.id
    }
    
    public override init() {
        super.init()
        deletedDeviceIds = loadDeletedDevices()
        loadPersistedDevicesIntoList()
        centralManager = CBCentralManager(delegate: self, queue: .main)
        startScheduleTransitionObserver()
        setupLifecycleObservers()
    }
    
    deinit {
        if let obs = backgroundObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = foregroundObserver { NotificationCenter.default.removeObserver(obs) }
    }
    
    private func setupLifecycleObservers() {
        #if canImport(UIKit)
        backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            if self.isConnected || self.isConnecting || self.connectedPeripheral != nil {
                AppLogger.shared.log("BLE", "App wechselt in Hintergrund – gebe Bluetooth-Verbindung frei")
                self.disconnect()
            }
            if self.isScanning {
                self.stopScan()
            }
        }
        
        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            if self.centralManager.state == .poweredOn && !self.isConnected && !self.isConnecting {
                self.startScan()
            }
        }
        #endif
    }
    
    /// Überwacht im verbundenen Zustand regelmässig den Status am Thermostat.
    /// Offline werden NIEMALS gespeicherte Werte überschrieben – es bleibt exakt der letzte Online-Stand erhalten!
    private func startScheduleTransitionObserver() {
        scheduleCheckTimer?.invalidate()
        scheduleCheckTimer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { [weak self] _ in
            self?.refreshAutoScheduleTemperatures()
        }
    }
    
    public func refreshAutoScheduleTemperatures() {
        // Wichtig: Nur wenn aktiv per Bluetooth mit dem Thermostat verbunden, echten Hardware-Status abfragen.
        // Offline darf die zuletzt online empfangene Temperatur NIEMALS durch Standard-Zeitpläne überschrieben werden!
        guard isConnected, let current = thermostat, connectedPeripheral?.identifier == current.id else {
            return
        }
        if !current.isManual && !current.isBoost && !current.isHoliday {
            syncClockAndQueryStatus()
        }
    }
    
    /// Lädt sofort alle bekannten, gespeicherten Thermostate in die Liste,
    /// sodass die Liste beim App-Start NIEMALS leer ist und exakt den letzten Online-Zustand zeigt!
    public func loadPersistedDevicesIntoList() {
        var savedStates = loadSavedStates()
        let customNames = loadCustomNames()
        let customRooms = loadRoomNames()
        var statesUpdated = false
        
        var loaded: [DiscoveredDevice] = []
        let allIds = Set(savedStates.keys).union(customNames.keys)
        
        // Prüfen, ob konfigurierte/benannte Räume existieren (z.B. aus Backup oder Einrichtung)
        let hasNamedDevices = allIds.contains {
            if let name = customNames[$0], !name.trimmingCharacters(in: .whitespaces).isEmpty { return true }
            if let data = savedStates[$0], let t = try? JSONDecoder().decode(Thermostat.self, from: data), let cn = t.customName, !cn.trimmingCharacters(in: .whitespaces).isEmpty { return true }
            return false
        }
        
        for idStr in allIds {
            guard !deletedDeviceIds.contains(idStr),
                  let uuid = UUID(uuidString: idStr) else {
                continue
            }
            
            var state: Thermostat? = nil
            if let data = savedStates[idStr] {
                if var decoded = try? JSONDecoder().decode(Thermostat.self, from: data) {
                    decoded.propagateSyncedSchedulesToDefaultDays()
                    state = decoded
                    if let reencoded = try? JSONEncoder().encode(decoded) {
                        savedStates[idStr] = reencoded
                        statesUpdated = true
                    }
                }
            }
            
            let custom = customNames[idStr] ?? state?.customName
            let room = customRooms[idStr] ?? state?.roomName
            
            // Wenn benannte Räume existieren, unbenannte "CC-RT-BLE" Scan-Leichen NICHT in die Raumliste laden!
            if hasNamedDevices && (custom == nil || custom?.trimmingCharacters(in: .whitespaces).isEmpty == true) {
                continue
            }
            
            let dev = DiscoveredDevice(
                id: uuid,
                peripheral: nil,
                name: state?.name ?? "CC-RT-BLE",
                customName: custom,
                roomName: room,
                rssi: state?.rssi ?? -75,
                lastSeen: Date.distantPast,
                isPairingCandidate: false,
                lastTemperature: state?.targetTemperature,
                isManual: state?.isManual,
                isBoost: state?.isBoost,
                isHoliday: state?.isHoliday,
                valvePosition: state?.valvePosition,
                isLowBattery: state?.isLowBattery,
                isLocked: state?.isLocked
            )
            loaded.append(dev)
        }
        
        if statesUpdated {
            saveSavedStates(savedStates)
        }
        
        self.discoveredDevices = loaded
        sortDevices()
        publishWidgetSnapshots()
    }
    
    // MARK: - Duale Persistenz (Keychain + UserDefaults)
    
    private func saveCustomNames(_ dict: [String: String]) {
        UserDefaults.standard.set(dict, forKey: customNamesKey)
        if let data = try? JSONEncoder().encode(dict) {
            KeychainStore.shared.save(key: customNamesKey, data: data)
        }
    }
    
    private func loadCustomNames() -> [String: String] {
        if let data = KeychainStore.shared.load(key: customNamesKey),
           let dict = try? JSONDecoder().decode([String: String].self, from: data) {
            return dict
        }
        return UserDefaults.standard.dictionary(forKey: customNamesKey) as? [String: String] ?? [:]
    }
    
    public func saveRoomNames(_ dict: [String: String]) {
        UserDefaults.standard.set(dict, forKey: customRoomsKey)
        if let data = try? JSONEncoder().encode(dict) {
            KeychainStore.shared.save(key: customRoomsKey, data: data)
        }
    }
    
    public func loadRoomNames() -> [String: String] {
        if let data = KeychainStore.shared.load(key: customRoomsKey),
           let dict = try? JSONDecoder().decode([String: String].self, from: data) {
            return dict
        }
        return UserDefaults.standard.dictionary(forKey: customRoomsKey) as? [String: String] ?? [:]
    }
    
    public func setRoomName(id: UUID, newRoom: String?) {
        let trimmed = newRoom?.trimmingCharacters(in: .whitespacesAndNewlines)
        var dict = loadRoomNames()
        if let t = trimmed, !t.isEmpty {
            dict[id.uuidString] = t
        } else {
            dict.removeValue(forKey: id.uuidString)
        }
        saveRoomNames(dict)
        
        let finalRoom = (trimmed?.isEmpty ?? true) ? nil : trimmed
        if let idx = discoveredDevices.firstIndex(where: { $0.id == id }) {
            discoveredDevices[idx].roomName = finalRoom
        }
        if thermostat?.id == id {
            thermostat?.roomName = finalRoom
        }
        sortDevices()
        saveCurrentState()
    }
    
    public func roomName(for id: UUID) -> String? {
        let dict = loadRoomNames()
        return dict[id.uuidString]
    }
    
    private func saveSavedStates(_ dict: [String: Data]) {
        UserDefaults.standard.set(dict, forKey: savedThermostatsKey)
        if let data = try? JSONEncoder().encode(dict) {
            KeychainStore.shared.save(key: savedThermostatsKey, data: data)
        }
    }
    
    private func loadSavedStates() -> [String: Data] {
        if let data = KeychainStore.shared.load(key: savedThermostatsKey),
           let dict = try? JSONDecoder().decode([String: Data].self, from: data) {
            return dict
        }
        return UserDefaults.standard.dictionary(forKey: savedThermostatsKey) as? [String: Data] ?? [:]
    }
    
    private func saveDeletedDevices() {
        let arr = Array(deletedDeviceIds)
        UserDefaults.standard.set(arr, forKey: deletedDevicesKey)
        if let data = try? JSONEncoder().encode(arr) {
            KeychainStore.shared.save(key: deletedDevicesKey, data: data)
        }
    }
    
    private func loadDeletedDevices() -> Set<String> {
        if let data = KeychainStore.shared.load(key: deletedDevicesKey),
           let arr = try? JSONDecoder().decode([String].self, from: data) {
            return Set(arr)
        }
        let arr = UserDefaults.standard.stringArray(forKey: deletedDevicesKey) ?? []
        return Set(arr)
    }
    
    public func renameThermostat(id: UUID, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        var dict = loadCustomNames()
        if trimmed.isEmpty {
            dict.removeValue(forKey: id.uuidString)
        } else {
            dict[id.uuidString] = trimmed
        }
        saveCustomNames(dict)
        
        if let idx = discoveredDevices.firstIndex(where: { $0.id == id }) {
            discoveredDevices[idx].customName = trimmed.isEmpty ? nil : trimmed
        }
        if thermostat?.id == id {
            thermostat?.customName = trimmed.isEmpty ? nil : trimmed
        }
        sortDevicesAlphabetically()
        saveCurrentState()
    }
    
    public func customName(for id: UUID) -> String? {
        let dict = loadCustomNames()
        return dict[id.uuidString]
    }
    
    public func saveCurrentState() {
        guard let current = thermostat else { return }
        if isDemoMode {
            demoThermostats[current.id] = current
            return
        }
        var dict = loadSavedStates()
        if let encoded = try? JSONEncoder().encode(current) {
            dict[current.id.uuidString] = encoded
            saveSavedStates(dict)
        }
        publishWidgetSnapshots()
    }
    
    /// Veröffentlicht den letzten bekannten Status aller Thermostate in die App Group für WidgetKit
    public func publishWidgetSnapshots() {
        if isDemoMode { return }
        let snapshots: [WidgetThermostatSnapshot] = discoveredDevices.map { dev in
            let saved = loadSavedState(for: dev.id)
            let temp = dev.lastTemperature ?? saved?.targetTemperature ?? 20.0
            let valve = dev.effectiveValvePosition
            let mode = dev.modeDescription ?? (saved?.isHoliday == true ? "Urlaub" : (saved?.isBoost == true ? "Boost" : (saved?.isManual == false ? "Auto" : "Manuell")))
            return WidgetThermostatSnapshot(
                id: dev.id,
                name: dev.displayName,
                temperature: temp,
                valvePosition: valve,
                modeLabel: mode,
                isBoost: dev.isBoost ?? saved?.isBoost ?? false,
                isHoliday: dev.isHoliday ?? saved?.isHoliday ?? false,
                isLowBattery: dev.isLowBattery ?? saved?.isLowBattery ?? false,
                isLocked: dev.isLocked ?? saved?.isLocked ?? false,
                lastUpdated: saved?.lastUpdated ?? saved?.lastSyncedDate
            )
        }
        WidgetSnapshotStore.save(snapshots)
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
        CalorControlShortcuts.updateAppShortcutParameters()
    }
    
    public func loadSavedState(for id: UUID) -> Thermostat? {
        if isDemoMode {
            return demoThermostats[id]
        }
        let dict = loadSavedStates()
        guard let data = dict[id.uuidString],
              let decoded = try? JSONDecoder().decode(Thermostat.self, from: data) else {
            return nil
        }
        return decoded
    }
    
    // MARK: - Interaktiver Demo-Modus (100% lokal im Arbeitsspeicher)
    
    /// Startet den interaktiven Demo-Modus mit 4 Beispielthermostaten ohne echte BLE-/iCloud-Änderungen
    public func enterDemoMode() {
        guard !isDemoMode else { return }
        if isScanning { stopScan() }
        if isConnected || isConnecting { disconnect() }
        
        realDevicesBackup = discoveredDevices
        realThermostatBackup = thermostat
        isDemoMode = true
        demoThermostats.removeAll()
        unassignedDevices.removeAll()
        pairingDetectedThermostat = nil
        
        let living1Id = UUID(uuidString: "11111111-1111-4111-8111-000000000001")!
        let living2Id = UUID(uuidString: "11111111-1111-4111-8111-000000000002")!
        let kidsId    = UUID(uuidString: "11111111-1111-4111-8111-000000000003")!
        let bathId    = UUID(uuidString: "11111111-1111-4111-8111-000000000004")!
        
        func makeWeek(_ weekdaySlots: [ScheduleSlot], _ weekendSlots: [ScheduleSlot]) -> [DaySchedule] {
            (0..<7).map { d in
                DaySchedule(dayIndex: d, slots: d >= 5 ? weekendSlots : weekdaySlots)
            }
        }
        
        let livingWeek = makeWeek(
            [
                ScheduleSlot(endHour: 6, endMinute: 30, temperature: 17.5),
                ScheduleSlot(endHour: 22, endMinute: 0, temperature: 21.5),
                ScheduleSlot(endHour: 24, endMinute: 0, temperature: 17.5)
            ],
            [
                ScheduleSlot(endHour: 8, endMinute: 0, temperature: 18.0),
                ScheduleSlot(endHour: 23, endMinute: 0, temperature: 22.0),
                ScheduleSlot(endHour: 24, endMinute: 0, temperature: 18.0)
            ]
        )
        let kidsWeek = makeWeek(
            [
                ScheduleSlot(endHour: 6, endMinute: 0, temperature: 17.0),
                ScheduleSlot(endHour: 8, endMinute: 0, temperature: 20.5),
                ScheduleSlot(endHour: 14, endMinute: 0, temperature: 18.0),
                ScheduleSlot(endHour: 20, endMinute: 30, temperature: 21.0),
                ScheduleSlot(endHour: 24, endMinute: 0, temperature: 17.0)
            ],
            [
                ScheduleSlot(endHour: 8, endMinute: 0, temperature: 17.5),
                ScheduleSlot(endHour: 21, endMinute: 0, temperature: 21.0),
                ScheduleSlot(endHour: 24, endMinute: 0, temperature: 17.5)
            ]
        )
        let bathWeek = makeWeek(
            [
                ScheduleSlot(endHour: 5, endMinute: 30, temperature: 18.0),
                ScheduleSlot(endHour: 8, endMinute: 30, temperature: 23.0),
                ScheduleSlot(endHour: 18, endMinute: 0, temperature: 18.5),
                ScheduleSlot(endHour: 22, endMinute: 0, temperature: 22.5),
                ScheduleSlot(endHour: 24, endMinute: 0, temperature: 18.0)
            ],
            [
                ScheduleSlot(endHour: 7, endMinute: 30, temperature: 18.5),
                ScheduleSlot(endHour: 11, endMinute: 0, temperature: 23.5),
                ScheduleSlot(endHour: 19, endMinute: 0, temperature: 19.0),
                ScheduleSlot(endHour: 22, endMinute: 30, temperature: 23.0),
                ScheduleSlot(endHour: 24, endMinute: 0, temperature: 18.5)
            ]
        )
        
        let now = Date()
        let demoList: [Thermostat] = [
            Thermostat(id: living1Id, name: "CC-RT-BLE", customName: "Wohnzimmer • Sofa", rssi: -64, targetTemperature: 21.5, valvePosition: 42, isManual: false, isBoost: false, isHoliday: false, isLowBattery: false, isWindowOpen: false, isLocked: false, roomName: "Wohnzimmer", comfortTemperature: 21.5, ecoTemperature: 17.5, lastUpdated: now, lastSyncedDate: now, weeklySchedule: livingWeek, syncedScheduleDays: Set(0..<7)),
            Thermostat(id: living2Id, name: "CC-RT-BLE", customName: "Wohnzimmer • Fenster", rssi: -71, targetTemperature: 19.5, valvePosition: 18, isManual: false, isBoost: false, isHoliday: false, isLowBattery: false, isWindowOpen: false, isLocked: false, roomName: "Wohnzimmer", comfortTemperature: 21.5, ecoTemperature: 17.5, lastUpdated: now, lastSyncedDate: now, weeklySchedule: livingWeek, syncedScheduleDays: Set(0..<7)),
            Thermostat(id: kidsId, name: "CC-RT-BLE", customName: "Kinderzimmer", rssi: -79, targetTemperature: 20.0, valvePosition: 25, isManual: false, isBoost: false, isHoliday: false, isLowBattery: false, isWindowOpen: false, isLocked: true, roomName: "Kinderzimmer", comfortTemperature: 21.0, ecoTemperature: 17.0, lastUpdated: now, lastSyncedDate: now, weeklySchedule: kidsWeek, syncedScheduleDays: Set(0..<7)),
            Thermostat(id: bathId, name: "CC-RT-BLE", customName: "Badezimmer", rssi: -88, targetTemperature: 23.0, valvePosition: 80, isManual: false, isBoost: true, isHoliday: false, isLowBattery: true, isWindowOpen: false, isLocked: false, roomName: "Badezimmer", comfortTemperature: 23.0, ecoTemperature: 18.0, lastUpdated: now, lastSyncedDate: now, weeklySchedule: bathWeek, syncedScheduleDays: Set(0..<7))
        ]
        
        var devs: [DiscoveredDevice] = []
        for t in demoList {
            demoThermostats[t.id] = t
            devs.append(DiscoveredDevice(
                id: t.id,
                peripheral: nil,
                name: t.name,
                customName: t.customName,
                roomName: t.roomName,
                rssi: t.rssi,
                lastSeen: now,
                isPairingCandidate: false,
                lastTemperature: t.targetTemperature,
                isManual: t.isManual,
                isBoost: t.isBoost,
                isHoliday: t.isHoliday,
                valvePosition: t.valvePosition,
                isLowBattery: t.isLowBattery,
                isLocked: t.isLocked
            ))
        }
        
        discoveredDevices = devs
        thermostat = demoList.first
        isConnected = true
        isConnecting = false
        statusMessage = "Demo-Modus aktiv (Beispieldaten)"
        AppLogger.shared.log("SYSTEM", "Demo-Modus mit \(demoList.count) Beispielgeräten gestartet")
    }
    
    /// Beendet den Demo-Modus und stellt den vorherigen Echtzustand wieder her
    public func exitDemoMode() {
        guard isDemoMode else { return }
        isDemoMode = false
        demoThermostats.removeAll()
        isConnected = false
        isConnecting = false
        identifyingDeviceId = nil
        sceneResultBanner = nil
        sceneProgressText = ""
        isRunningScene = false
        discoveredDevices = realDevicesBackup
        thermostat = realThermostatBackup
        realDevicesBackup.removeAll()
        realThermostatBackup = nil
        if discoveredDevices.isEmpty {
            loadPersistedDevicesIntoList()
        }
        statusMessage = "Demo-Modus beendet"
        AppLogger.shared.log("SYSTEM", "Demo-Modus beendet")
        if centralManager.state == .poweredOn {
            startScan()
        }
    }
    
    // MARK: - Gerät löschen & wiederherstellen
    
    public func deleteDevice(id: UUID) {
        if connectedPeripheral?.identifier == id {
            disconnect()
        }
        discoveredDevices.removeAll { $0.id == id }
        discoveredPeripherals.removeAll { $0.identifier == id }
        
        let idStr = id.uuidString
        deletedDeviceIds.insert(idStr)
        saveDeletedDevices()
        
        var names = loadCustomNames()
        names.removeValue(forKey: idStr)
        saveCustomNames(names)
        
        var states = loadSavedStates()
        states.removeValue(forKey: idStr)
        saveSavedStates(states)
        
        if thermostat?.id == id {
            thermostat = nil
        }
    }
    
    public func restoreDeletedDevices() {
        deletedDeviceIds.removeAll()
        saveDeletedDevices()
        discoveredDevices.removeAll()
        discoveredPeripherals.removeAll()
        loadPersistedDevicesIntoList()
        startScan()
    }
    
    /// Weist ein in Reichweite gefundenes Bluetooth-Thermostat einem konfigurierten Raum zu
    public func assignPeripheral(unassigned: DiscoveredDevice, toRoom room: DiscoveredDevice) {
        unassignedDevices.removeAll { $0.id == unassigned.id }
        if pairingDetectedThermostat?.id == unassigned.id {
            pairingDetectedThermostat = nil
        }
        
        var states = loadSavedStates()
        var names = loadCustomNames()
        var rooms = loadRoomNames()
        
        // Altes Backup-Objekt des Raums holen (inkl. Wochenprogramm & Solltemperatur!)
        let oldState = loadSavedState(for: room.id)
        let customDisplayName = room.displayName
        let assignedRoomChip = rooms[room.id.uuidString] ?? oldState?.roomName ?? room.roomName
        
        // Altes Device-ID aus Speichern entfernen
        states.removeValue(forKey: room.id.uuidString)
        names.removeValue(forKey: room.id.uuidString)
        rooms.removeValue(forKey: room.id.uuidString)
        
        // Live-CBPeripheral sicherstellen
        let livePeripheral = unassigned.peripheral
            ?? discoveredPeripherals.first(where: { $0.identifier == unassigned.id })
            ?? centralManager.retrievePeripherals(withIdentifiers: [unassigned.id]).first
        
        if let p = livePeripheral, !discoveredPeripherals.contains(where: { $0.identifier == p.identifier }) {
            discoveredPeripherals.append(p)
        }
        
        // Neues Thermostat mit der Bluetooth-UUID dieses Geräts und den Raum-Einstellungen anlegen
        names[unassigned.id.uuidString] = customDisplayName
        if let chip = assignedRoomChip, !chip.isEmpty {
            rooms[unassigned.id.uuidString] = chip
        }
        let initialTemp = oldState?.currentEffectiveTemperature ?? oldState?.targetTemperature ?? unassigned.lastTemperature ?? 20.0
        let newThermostat = Thermostat(
            id: unassigned.id,
            name: "CC-RT-BLE",
            customName: customDisplayName,
            targetTemperature: initialTemp,
            valvePosition: oldState?.valvePosition ?? 0,
            isManual: oldState?.isManual ?? false,
            isBoost: oldState?.isBoost ?? false,
            roomName: assignedRoomChip,
            offsetTemperature: oldState?.offsetTemperature ?? 0.0,
            windowOpenTemperature: oldState?.windowOpenTemperature ?? 12.0,
            windowOpenDurationMinutes: oldState?.windowOpenDurationMinutes ?? 15,
            comfortTemperature: oldState?.comfortTemperature ?? 21.0,
            ecoTemperature: oldState?.ecoTemperature ?? 17.0,
            firmwareVersion: oldState?.firmwareVersion,
            lastSyncedDate: oldState?.lastSyncedDate,
            weeklySchedule: oldState?.weeklySchedule ?? DaySchedule.defaultWeek()
        )
        if let data = try? JSONEncoder().encode(newThermostat) {
            states[unassigned.id.uuidString] = data
        }
        
        saveCustomNames(names)
        saveRoomNames(rooms)
        saveSavedStates(states)
        
        // Sortier-Reihenfolge ebenfalls auf neue UUID umschreiben
        if let sortIdx = AppSettingsManager.shared.settings.customSortOrder.firstIndex(of: room.id.uuidString) {
            AppSettingsManager.shared.settings.customSortOrder[sortIdx] = unassigned.id.uuidString
            AppSettingsManager.shared.saveSettings()
        }
        
        let linkedDevice = DiscoveredDevice(
            id: unassigned.id,
            peripheral: livePeripheral,
            name: "CC-RT-BLE",
            customName: customDisplayName,
            roomName: assignedRoomChip,
            rssi: unassigned.rssi,
            lastSeen: Date(),
            isPairingCandidate: false,
            lastTemperature: newThermostat.currentEffectiveTemperature,
            isManual: newThermostat.isManual,
            isBoost: newThermostat.isBoost,
            isHoliday: newThermostat.isHoliday,
            valvePosition: newThermostat.valvePosition,
            isLowBattery: newThermostat.isLowBattery
        )
        
        // In discoveredDevices aktualisieren
        if let idx = discoveredDevices.firstIndex(where: { $0.id == room.id }) {
            discoveredDevices[idx] = linkedDevice
        } else if let idx2 = discoveredDevices.firstIndex(where: { $0.id == unassigned.id }) {
            discoveredDevices[idx2] = linkedDevice
        } else {
            discoveredDevices.append(linkedDevice)
        }
        
        sortDevicesAlphabetically()
        
        // Detailansicht sofort auf den neu verknüpften Raum schalten und verbinden
        self.thermostat = newThermostat
        selectAndConnect(to: linkedDevice)
        AppLogger.shared.log("BLE", "Thermostat '\(unassigned.id.uuidString.prefix(8))' erfolgreich Raum '\(customDisplayName)' zugewiesen.")
    }
    
    public func sortDevices() {
        let option = AppSettingsManager.shared.settings.sortOption
        switch option {
        case .nameAsc:
            discoveredDevices.sort { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        case .nameDesc:
            discoveredDevices.sort { $0.displayName.localizedStandardCompare($1.displayName) == .orderedDescending }
        case .room:
            discoveredDevices.sort { d1, d2 in
                let r1 = d1.roomName ?? "ZZZ_Ohne_Raum"
                let r2 = d2.roomName ?? "ZZZ_Ohne_Raum"
                if r1 != r2 {
                    return r1.localizedStandardCompare(r2) == .orderedAscending
                }
                return d1.displayName.localizedStandardCompare(d2.displayName) == .orderedAscending
            }
        case .custom:
            let customOrder = AppSettingsManager.shared.settings.customSortOrder
            if !customOrder.isEmpty {
                discoveredDevices.sort { d1, d2 in
                    let idx1 = customOrder.firstIndex(of: d1.id.uuidString) ?? 9999
                    let idx2 = customOrder.firstIndex(of: d2.id.uuidString) ?? 9999
                    if idx1 != idx2 {
                        return idx1 < idx2
                    }
                    return d1.displayName.localizedStandardCompare(d2.displayName) == .orderedAscending
                }
            } else {
                discoveredDevices.sort { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
            }
        }
    }
    
    public func sortDevicesAlphabetically() {
        sortDevices()
    }
    
    // MARK: - Sicherung & Wiederherstellung (Backup & Restore)
    
    /// Exportiert alle bekannten Thermostate als Sicherungsobjekte
    public func exportAllThermostatsForBackup() -> [ThermostatBackupItem] {
        var items: [ThermostatBackupItem] = []
        let savedStates = loadSavedStates()
        let customNames = loadCustomNames()
        let customRooms = loadRoomNames()
        let allIds = Set(savedStates.keys).union(customNames.keys)
        
        for idStr in allIds {
            guard !deletedDeviceIds.contains(idStr),
                  let uuid = UUID(uuidString: idStr) else { continue }
            
            var state: Thermostat? = nil
            if let data = savedStates[idStr] {
                state = try? JSONDecoder().decode(Thermostat.self, from: data)
            }
            
            let custom = customNames[idStr] ?? state?.customName
            let name = state?.name ?? "CC-RT-BLE"
            let targetTemp = state?.targetTemperature ?? 20.0
            let valve = state?.valvePosition ?? 0
            let manual = state?.isManual ?? true
            let boost = state?.isBoost ?? false
            let sched = state?.weeklySchedule ?? DaySchedule.defaultWeek()
            let lastSync = state?.lastSyncedDate
            
            let item = ThermostatBackupItem(
                id: uuid,
                name: name,
                customName: custom,
                targetTemperature: targetTemp,
                valvePosition: valve,
                isManual: manual,
                isBoost: boost,
                weeklySchedule: sched,
                lastSyncedDate: lastSync,
                roomName: state?.roomName ?? customRooms[idStr],
                offsetTemperature: state?.offsetTemperature,
                windowOpenTemperature: state?.windowOpenTemperature,
                windowOpenDurationMinutes: state?.windowOpenDurationMinutes,
                comfortTemperature: state?.comfortTemperature,
                ecoTemperature: state?.ecoTemperature,
                firmwareVersion: state?.firmwareVersion
            )
            items.append(item)
        }
        
        items.sort { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        return items
    }
    
    /// Exportiert ein einzelnes Thermostat
    public func exportSingleThermostatForBackup(id: UUID) -> ThermostatBackupItem? {
        let saved = loadSavedState(for: id)
        let custom = customName(for: id)
        let room = roomName(for: id)
        let name = saved?.name ?? "CC-RT-BLE"
        let targetTemp = saved?.targetTemperature ?? 20.0
        let valve = saved?.valvePosition ?? 0
        let manual = saved?.isManual ?? true
        let boost = saved?.isBoost ?? false
        let sched = saved?.weeklySchedule ?? DaySchedule.defaultWeek()
        
        return ThermostatBackupItem(
            id: id,
            name: name,
            customName: custom,
            targetTemperature: targetTemp,
            valvePosition: valve,
            isManual: manual,
            isBoost: boost,
            weeklySchedule: sched,
            lastSyncedDate: saved?.lastSyncedDate,
            roomName: room ?? saved?.roomName,
            offsetTemperature: saved?.offsetTemperature,
            windowOpenTemperature: saved?.windowOpenTemperature,
            windowOpenDurationMinutes: saved?.windowOpenDurationMinutes,
            comfortTemperature: saved?.comfortTemperature,
            ecoTemperature: saved?.ecoTemperature,
            firmwareVersion: saved?.firmwareVersion
        )
    }
    
    /// Stellt ein einzelnes Thermostat aus einem Backup wieder her
    public func restoreSingleThermostat(from item: ThermostatBackupItem) {
        let idStr = item.id.uuidString
        deletedDeviceIds.remove(idStr)
        saveDeletedDevices()
        
        var names = loadCustomNames()
        if let custom = item.customName, !custom.isEmpty {
            names[idStr] = custom
        }
        saveCustomNames(names)
        
        var rooms = loadRoomNames()
        if let r = item.roomName, !r.isEmpty {
            rooms[idStr] = r
            saveRoomNames(rooms)
        }
        
        var states = loadSavedStates()
        let t = Thermostat(
            id: item.id,
            name: item.name,
            customName: item.customName,
            targetTemperature: item.targetTemperature,
            valvePosition: item.valvePosition,
            isManual: item.isManual,
            isBoost: item.isBoost,
            roomName: item.roomName,
            offsetTemperature: item.offsetTemperature ?? 0.0,
            windowOpenTemperature: item.windowOpenTemperature ?? 12.0,
            windowOpenDurationMinutes: item.windowOpenDurationMinutes ?? 15,
            comfortTemperature: item.comfortTemperature ?? 21.0,
            ecoTemperature: item.ecoTemperature ?? 17.0,
            firmwareVersion: item.firmwareVersion,
            lastSyncedDate: item.lastSyncedDate,
            weeklySchedule: item.weeklySchedule
        )
        if let data = try? JSONEncoder().encode(t) {
            states[idStr] = data
            saveSavedStates(states)
        }
        
        if thermostat?.id == item.id {
            thermostat = t
        }
        
        loadPersistedDevicesIntoList()
        AppLogger.shared.log("RESTORE", "'\(item.displayName)' erfolgreich aus Sicherung wiederhergestellt")
    }
    
    /// Stellt eine komplette Sicherung (mehrere Thermostate) wieder her.
    /// Bei `clearExisting: true` werden alle bisherigen Einträge vollständig gelöscht und durch die Sicherung ersetzt.
    public func restoreFromBackup(_ backup: AppBackup, clearExisting: Bool = true) {
        if clearExisting {
            if isConnected {
                disconnect()
            }
            saveSavedStates([:])
            saveCustomNames([:])
            saveRoomNames([:])
            deletedDeviceIds.removeAll()
            saveDeletedDevices()
            discoveredDevices.removeAll()
            discoveredPeripherals.removeAll()
            thermostat = nil
        }
        
        var names = loadCustomNames()
        var rooms = loadRoomNames()
        var states = loadSavedStates()
        
        for item in backup.items {
            let idStr = item.id.uuidString
            deletedDeviceIds.remove(idStr)
            
            if let custom = item.customName, !custom.isEmpty {
                names[idStr] = custom
            }
            if let r = item.roomName, !r.isEmpty {
                rooms[idStr] = r
            }
            
            let t = Thermostat(
                id: item.id,
                name: item.name,
                customName: item.customName,
                targetTemperature: item.targetTemperature,
                valvePosition: item.valvePosition,
                isManual: item.isManual,
                isBoost: item.isBoost,
                roomName: item.roomName,
                offsetTemperature: item.offsetTemperature ?? 0.0,
                windowOpenTemperature: item.windowOpenTemperature ?? 12.0,
                windowOpenDurationMinutes: item.windowOpenDurationMinutes ?? 15,
                comfortTemperature: item.comfortTemperature ?? 21.0,
                ecoTemperature: item.ecoTemperature ?? 17.0,
                firmwareVersion: item.firmwareVersion,
                lastSyncedDate: item.lastSyncedDate,
                weeklySchedule: item.weeklySchedule
            )
            if let data = try? JSONEncoder().encode(t) {
                states[idStr] = data
            }
        }
        
        saveCustomNames(names)
        saveRoomNames(rooms)
        saveSavedStates(states)
        saveDeletedDevices()
        
        // App- und Designeinstellungen wiederherstellen (falls in Sicherung enthalten)
        if let restoredSettings = backup.appSettings {
            AppSettingsManager.shared.settings = restoredSettings
            AppLogger.shared.log("RESTORE", "Persönliche App-Einstellungen erfolgreich aus Sicherung übernommen")
        }
        
        // Eigene Vorlagen, Szenen, Urlaube & Heizverlauf wiederherstellen (falls in Sicherung enthalten)
        if backup.customTemplates != nil || backup.heatingHistory != nil || backup.customScenes != nil || backup.plannedHolidays != nil {
            HeatingHistoryStore.shared.replaceOrMerge(
                history: backup.heatingHistory ?? [],
                templates: backup.customTemplates ?? [],
                scenes: backup.customScenes ?? [],
                holidays: backup.plannedHolidays ?? [],
                clearExisting: clearExisting
            )
        }
        
        loadPersistedDevicesIntoList()
        
        // Erstes Gerät als Standard auswählen, falls keines aktiv
        if thermostat == nil, let first = discoveredDevices.first {
            selectAndConnect(to: first)
        }
        
        AppLogger.shared.log("RESTORE", "\(backup.title) mit \(backup.items.count) Geräten wiederhergestellt (Vorhandene gelöscht: \(clearExisting))")
    }
    
    // MARK: - Scan- und Verbindungssteuerung
    
    public func startScan() {
        if isDemoMode {
            statusMessage = "Demo-Modus aktiv (Beispieldaten)"
            return
        }
        guard centralManager.state == .poweredOn else {
            statusMessage = "Bluetooth ist nicht eingeschaltet"
            return
        }
        
        guard !isScanning else { return }
        
        seenInCurrentScan.removeAll()
        totalBLEPacketsInScan.removeAll()
        isScanning = true
        statusMessage = "Suche nach eQ-3 Thermostaten..."
        AppLogger.shared.log("BLE", "Suchlauf gestartet (12s)")
        
        // Prüfen, ob bereits verbundene eQ-3 Peripherals im System bekannt sind
        let alreadyConnected = centralManager.retrieveConnectedPeripherals(withServices: [Self.serviceUUID1, Self.serviceUUID2])
        for p in alreadyConnected {
            let name = customName(for: p.identifier) ?? p.name ?? p.identifier.uuidString.prefix(8).description
            AppLogger.shared.log("BLE", "System-Hinweis: \(name) [ID: \(p.identifier.uuidString.prefix(8))] wird bereits vom iOS-System als verbunden gemeldet")
            if let idx = discoveredDevices.firstIndex(where: { $0.id == p.identifier }) {
                discoveredDevices[idx].peripheral = p
                discoveredDevices[idx].lastSeen = Date()
            }
            if !discoveredPeripherals.contains(where: { $0.identifier == p.identifier }) {
                discoveredPeripherals.append(p)
            }
        }
        
        centralManager.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
        
        scanTimeoutTimer?.invalidate()
        scanTimeoutTimer = Timer.scheduledTimer(withTimeInterval: 12.0, repeats: false) { [weak self] _ in
            guard let self = self, self.isScanning else { return }
            self.stopScan(completedAutomatically: true)
        }
    }
    
    public func stopScan(completedAutomatically: Bool = false) {
        scanTimeoutTimer?.invalidate()
        scanTimeoutTimer = nil
        centralManager.stopScan()
        isScanning = false
        
        let seenKnown = discoveredDevices.filter { $0.isRecentlySeen }.count
        if completedAutomatically {
            AppLogger.shared.log("BLE", "Suchlauf abgeschlossen: \(seenKnown)/\(discoveredDevices.count) Thermostate in Reichweite (\(totalBLEPacketsInScan.count) BLE-Signale gesamt)")
        } else {
            AppLogger.shared.log("BLE", "Suchlauf beendet")
        }
        
        if connectedPeripheral == nil && !isConnecting {
            if !discoveredDevices.isEmpty {
                statusMessage = seenKnown > 0
                    ? "\(seenKnown) von \(discoveredDevices.count) Thermostaten in Reichweite"
                    : "Keine Thermostate gefunden (\(totalBLEPacketsInScan.count) andere BLE-Signale)"
            } else {
                statusMessage = unassignedDevices.isEmpty ? "Keine eQ-3 Thermostate gefunden" : "\(unassignedDevices.count) neues Thermostat gefunden"
            }
        }
    }
    
    public func selectAndConnect(to device: DiscoveredDevice) {
        let saved = loadSavedState(for: device.id)
        let custom = customName(for: device.id)
        let room = roomName(for: device.id)
        if var s = saved {
            s.customName = custom
            s.roomName = room ?? s.roomName
            self.thermostat = s
        } else {
            self.thermostat = Thermostat(
                id: device.id,
                name: device.name,
                customName: custom,
                targetTemperature: device.lastTemperature ?? 20.0,
                valvePosition: device.valvePosition ?? 0,
                isManual: device.isManual ?? true,
                isBoost: device.isBoost ?? false,
                roomName: room
            )
        }
        
        if isDemoMode {
            isConnected = true
            isConnecting = false
            statusMessage = "Demo verbunden: \(device.displayName)"
            return
        }
        
        // Falls noch nicht mit genau diesem Thermostat verbunden, Verbindung aufbauen
        if connectedPeripheral?.identifier != device.id || !isConnected {
            connect(to: device)
        }
    }
    
    public func connect(to device: DiscoveredDevice) {
        if let peripheral = device.peripheral ?? discoveredPeripherals.first(where: { $0.identifier == device.id }) {
            connect(to: peripheral)
        } else {
            // Versuche das Peripheral über CoreBluetooth anhand der bekannten UUID abzurufen
            let retrieved = centralManager.retrievePeripherals(withIdentifiers: [device.id])
            if let p = retrieved.first {
                if let idx = discoveredDevices.firstIndex(where: { $0.id == device.id }) {
                    discoveredDevices[idx].peripheral = p
                }
                if !discoveredPeripherals.contains(where: { $0.identifier == p.identifier }) {
                    discoveredPeripherals.append(p)
                }
                connect(to: p)
            } else {
                statusMessage = "Suche \(device.displayName)..."
                isConnecting = true
                connectedPeripheral = nil
                commandCharacteristic = nil
                startConnectionWatchdog(for: device.id, displayName: device.displayName)
                startScan()
            }
        }
    }
    
    public func connect(to peripheral: CBPeripheral) {
        if let current = connectedPeripheral, current.identifier != peripheral.identifier {
            centralManager.cancelPeripheralConnection(current)
        }
        statusResponseCheckWorkItem?.cancel()
        schedulePostSyncWorkItem?.cancel()
        resetSessionSyncState()
        hasReceivedStatusInSession = false
        showNoStatusWarning = false
        commandCharacteristic = nil
        isConnecting = true
        isConnected = false
        
        if !discoveredPeripherals.contains(where: { $0.identifier == peripheral.identifier }) {
            discoveredPeripherals.append(peripheral)
        }
        
        let saved = loadSavedState(for: peripheral.identifier)
        let custom = customName(for: peripheral.identifier)
        let room = roomName(for: peripheral.identifier)
        let displayName = custom ?? peripheral.name ?? "CC-RT-BLE"
        
        let lastSeenDate = discoveredDevices.first(where: { $0.id == peripheral.identifier })?.lastSeen ?? Date.distantPast
        let seenAgo = Date().timeIntervalSince(lastSeenDate)
        let signalHint = seenAgo < 60 ? "Signal vor \(Int(seenAgo))s" : "Noch kein aktuelles Signal"
        
        statusMessage = "Verbinde mit \(displayName)..."
        AppLogger.shared.log("BLE", "Verbinde mit \(displayName) (ID: \(peripheral.identifier.uuidString.prefix(8)), \(signalHint))")
        connectedPeripheral = peripheral
        peripheral.delegate = self
        
        if var s = saved {
            s.customName = custom
            s.roomName = room ?? s.roomName
            thermostat = s
        } else {
            thermostat = Thermostat(
                id: peripheral.identifier,
                name: peripheral.name ?? "CC-RT-BLE",
                customName: custom,
                roomName: room
            )
            saveCurrentState()
        }
        
        startConnectionWatchdog(for: peripheral.identifier, displayName: displayName)
        
        // Verbindung aufbauen; falls noch nicht im Scan gesehen, Scan kurz weiterlaufen lassen
        if seenAgo >= 30 && !isScanning {
            startScan()
        }
        centralManager.connect(peripheral, options: nil)
    }
    
    private func startConnectionWatchdog(for targetId: UUID, displayName: String) {
        connectionWatchdogTimer?.invalidate()
        connectionWatchdogTimer = Timer.scheduledTimer(withTimeInterval: 12.0, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            if self.isConnecting && !self.isConnected && (self.connectedPeripheral?.identifier == targetId || self.thermostat?.id == targetId) {
                self.isConnecting = false
                if let pending = self.connectedPeripheral, pending.identifier == targetId {
                    self.centralManager.cancelPeripheralConnection(pending)
                    self.connectedPeripheral = nil
                }
                let dev = self.discoveredDevices.first(where: { $0.id == targetId })
                let lastSeenDate = dev?.lastSeen ?? Date.distantPast
                let wasSeenRecently = Date().timeIntervalSince(lastSeenDate) < 30.0
                if wasSeenRecently {
                    if let rssi = dev?.rssi, rssi <= -88 {
                        self.statusMessage = "\(displayName): Schwaches Signal (\(rssi) dBm) – bitte näher herangehen"
                        AppLogger.shared.log("BLE", "Timeout für \(displayName): Schwaches Signal (\(rssi) dBm), Verbindungsaufbau abgebrochen")
                    } else {
                        self.statusMessage = "\(displayName) antwortet nicht (ggf. PIN/Batterie prüfen)"
                        AppLogger.shared.log("BLE", "Timeout für \(displayName): Signal war sichtbar, aber Verbindungsaufbau fehlgeschlagen")
                    }
                } else {
                    self.statusMessage = "\(displayName) nicht erreichbar (evtl. iPad/Eqiva-App aktiv?)"
                    AppLogger.shared.log("BLE", "Timeout für \(displayName): Kein Bluetooth-Signal empfangen (evtl. noch mit anderem Gerät verbunden oder Batterie prüfen)")
                }
                self.startScan()
            }
        }
    }
    
    public func disconnect() {
        disconnect(preserveScene: false)
    }
    
    private func disconnect(preserveScene: Bool) {
        if !preserveScene && isRunningScene {
            cancelScene()
        }
        connectionWatchdogTimer?.invalidate()
        connectionWatchdogTimer = nil
        statusResponseCheckWorkItem?.cancel()
        schedulePostSyncWorkItem?.cancel()
        scheduleAckTimeoutWorkItem?.cancel()
        scheduleAckTimeoutWorkItem = nil
        scheduleNextStepWorkItem?.cancel()
        scheduleNextStepWorkItem = nil
        pendingScheduleQueue.removeAll()
        awaitingScheduleAckEq3Day = nil
        isSendingScheduleBatch = false
        scheduleBatchCompleted = 0
        scheduleBatchTotal = 0
        resetSessionSyncState()
        hasReceivedStatusInSession = false
        showNoStatusWarning = false
        stopPeriodicStatusPolling()
        if let peripheral = connectedPeripheral {
            statusMessage = "Trenne Verbindung..."
            AppLogger.shared.log("BLE", "Trenne Verbindung zu \(peripheral.name ?? "Gerät")")
            centralManager.cancelPeripheralConnection(peripheral)
        }
        commandCharacteristic = nil
        connectedPeripheral = nil
        pairingDetectedThermostat = nil
        isConnected = false
        isConnecting = false
        statusMessage = "Getrennt"
    }
    
    // MARK: - eQ-3 Protokoll Befehle
    
    // MARK: - Periodische Statusabfrage & Stellmotor-Tracking
    
    private func startPeriodicStatusPolling() {
        statusPollTimer?.invalidate()
        // Fragt alle 12 Sekunden aktuellen Status & Ventilposition ab
        statusPollTimer = Timer.scheduledTimer(withTimeInterval: 12.0, repeats: true) { [weak self] _ in
            guard let self = self, self.isConnected else { return }
            self.syncClockAndQueryStatus()
        }
    }
    
    private func stopPeriodicStatusPolling() {
        statusPollTimer?.invalidate()
        statusPollTimer = nil
    }
    
    /// Führt gestaffelte Status-Abfragen nach einem Steuerbefehl durch,
    /// damit die sich langsam ändernde Ventilöffnung des Stellmotors erfasst wird
    private func schedulePostCommandQueries() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self = self, self.isConnected else { return }
            self.syncClockAndQueryStatus()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { [weak self] in
            guard let self = self, self.isConnected else { return }
            self.syncClockAndQueryStatus()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 12.0) { [weak self] in
            guard let self = self, self.isConnected else { return }
            self.syncClockAndQueryStatus()
        }
    }
    
    // MARK: - eQ-3 Protokoll Befehle
    
    /// Setzt die Zieltemperatur (4.5°C bis 30.0°C in 0.5°C Schritten)
    public func setTemperature(_ temperature: Double) {
        if isDemoMode {
            let clamped = max(4.5, min(30.0, temperature))
            thermostat?.targetTemperature = clamped
            thermostat?.isBoost = false
            thermostat?.isHoliday = false
            thermostat?.isManual = true
            if let id = thermostat?.id, let idx = discoveredDevices.firstIndex(where: { $0.id == id }) {
                discoveredDevices[idx].lastTemperature = clamped
                discoveredDevices[idx].isBoost = false
                discoveredDevices[idx].isHoliday = false
                discoveredDevices[idx].isManual = true
            }
            saveCurrentState()
            statusMessage = "Demo: \(String(format: "%.1f", clamped))°C gesetzt"
            return
        }
        guard isConnected, commandCharacteristic != nil else {
            statusMessage = "Nicht verbunden – letzte Online-Temperatur bleibt erhalten"
            return
        }
        let clamped = max(4.5, min(30.0, temperature))
        let tempVal = UInt8(round(clamped * 2.0))
        
        thermostat?.targetTemperature = clamped
        if let id = thermostat?.id, let idx = discoveredDevices.firstIndex(where: { $0.id == id }) {
            discoveredDevices[idx].lastTemperature = clamped
        }
        saveCurrentState()
        
        let payload: [UInt8] = [0x41, tempVal]
        statusMessage = "Setze \(String(format: "%.1f", clamped))°C..."
        sendBytes(payload)
        schedulePostCommandQueries()
        Task { @MainActor in StoreManager.shared.recordSuccessfulActionAndMaybeRequestReview() }
    }
    
    /// Modus umschalten: Manuell (0x40 | Temp*2) oder Auto (0x00)
    public func setMode(manual: Bool) {
        if isDemoMode {
            thermostat?.isManual = manual
            thermostat?.isBoost = false
            thermostat?.isHoliday = false
            if let id = thermostat?.id, let idx = discoveredDevices.firstIndex(where: { $0.id == id }) {
                discoveredDevices[idx].isManual = manual
                discoveredDevices[idx].isBoost = false
                discoveredDevices[idx].isHoliday = false
            }
            saveCurrentState()
            statusMessage = manual ? "Demo: Manuell aktiv" : "Demo: Auto aktiv"
            return
        }
        guard isConnected, commandCharacteristic != nil else {
            statusMessage = "Nicht verbunden"
            return
        }
        let currentTemp = thermostat?.targetTemperature ?? 20.0
        let clamped = max(4.5, min(30.0, currentTemp))
        let tempVal = UInt8(round(clamped * 2.0))
        
        // Auto: [0x40, 0x00], Manuell: [0x40, 0x40 | tempVal]
        let payload: [UInt8] = manual ? [0x40, 0x40 | tempVal] : [0x40, 0x00]
        
        thermostat?.isManual = manual
        thermostat?.isBoost = false
        if let id = thermostat?.id, let idx = discoveredDevices.firstIndex(where: { $0.id == id }) {
            discoveredDevices[idx].isManual = manual
            discoveredDevices[idx].isBoost = false
        }
        saveCurrentState()
        
        statusMessage = manual ? "Schalte auf Manuell..." : "Schalte auf Auto..."
        sendBytes(payload)
        schedulePostCommandQueries()
        Task { @MainActor in StoreManager.shared.recordSuccessfulActionAndMaybeRequestReview() }
    }
    
    /// Boost-Modus aktivieren (0x01) oder beenden (0x00)
    public func setBoost(active: Bool) {
        if isDemoMode {
            thermostat?.isBoost = active
            thermostat?.valvePosition = active ? 80 : 25
            if let id = thermostat?.id, let idx = discoveredDevices.firstIndex(where: { $0.id == id }) {
                discoveredDevices[idx].isBoost = active
                discoveredDevices[idx].valvePosition = active ? 80 : 25
            }
            saveCurrentState()
            statusMessage = active ? "Demo: Boost aktiviert (80%)" : "Demo: Boost beendet"
            return
        }
        guard isConnected, commandCharacteristic != nil else {
            statusMessage = "Nicht verbunden"
            return
        }
        let payload: [UInt8] = [0x45, active ? 0x01 : 0x00]
        thermostat?.isBoost = active
        if active {
            // Im Boost-Modus fährt eQ-3 das Ventil fest auf 80% Öffnung
            thermostat?.valvePosition = 80
        }
        if let id = thermostat?.id, let idx = discoveredDevices.firstIndex(where: { $0.id == id }) {
            discoveredDevices[idx].isBoost = active
            if active {
                discoveredDevices[idx].valvePosition = 80
            }
        }
        saveCurrentState()
        
        statusMessage = active ? "Boost aktiviert (80%)" : "Boost beendet"
        sendBytes(payload)
        schedulePostCommandQueries()
        Task { @MainActor in StoreManager.shared.recordSuccessfulActionAndMaybeRequestReview() }
    }
    
    /// Komfort-Temperatur aktivieren (0x43)
    public func setComfort() {
        if isDemoMode {
            let temp = thermostat?.comfortTemperature ?? 21.0
            thermostat?.targetTemperature = temp
            thermostat?.isBoost = false
            thermostat?.isHoliday = false
            if let id = thermostat?.id, let idx = discoveredDevices.firstIndex(where: { $0.id == id }) {
                discoveredDevices[idx].lastTemperature = temp
                discoveredDevices[idx].isBoost = false
                discoveredDevices[idx].isHoliday = false
            }
            saveCurrentState()
            statusMessage = "Demo: Komfort (\(String(format: "%.1f", temp))°C)"
            return
        }
        guard isConnected, commandCharacteristic != nil else {
            statusMessage = "Nicht verbunden"
            return
        }
        statusMessage = "Komfort-Temperatur..."
        sendBytes([0x43])
        schedulePostCommandQueries()
        Task { @MainActor in StoreManager.shared.recordSuccessfulActionAndMaybeRequestReview() }
    }
    
    /// Eco-Temperatur aktivieren (0x44)
    public func setEco() {
        if isDemoMode {
            let temp = thermostat?.ecoTemperature ?? 17.0
            thermostat?.targetTemperature = temp
            thermostat?.isBoost = false
            thermostat?.isHoliday = false
            if let id = thermostat?.id, let idx = discoveredDevices.firstIndex(where: { $0.id == id }) {
                discoveredDevices[idx].lastTemperature = temp
                discoveredDevices[idx].isBoost = false
                discoveredDevices[idx].isHoliday = false
            }
            saveCurrentState()
            statusMessage = "Demo: Eco (\(String(format: "%.1f", temp))°C)"
            return
        }
        guard isConnected, commandCharacteristic != nil else {
            statusMessage = "Nicht verbunden"
            return
        }
        statusMessage = "Eco-Temperatur..."
        sendBytes([0x44])
        schedulePostCommandQueries()
        Task { @MainActor in StoreManager.shared.recordSuccessfulActionAndMaybeRequestReview() }
    }
    
    /// Urlaubs- & Abwesenheitsmodus (0x40) mit fester Temperatur bis Enddatum/-uhrzeit aktivieren
    public func setHolidayMode(temperature: Double, until endDate: Date) {
        if isDemoMode {
            let clamped = max(4.5, min(30.0, temperature))
            thermostat?.isHoliday = true
            thermostat?.isManual = false
            thermostat?.isBoost = false
            thermostat?.targetTemperature = clamped
            thermostat?.holidayEndDate = endDate
            if let id = thermostat?.id, let idx = discoveredDevices.firstIndex(where: { $0.id == id }) {
                discoveredDevices[idx].lastTemperature = clamped
                discoveredDevices[idx].isHoliday = true
                discoveredDevices[idx].isManual = false
                discoveredDevices[idx].isBoost = false
            }
            saveCurrentState()
            statusMessage = "Demo: Urlaubsmodus (\(String(format: "%.1f", clamped))°C)"
            return
        }
        guard isConnected, commandCharacteristic != nil else {
            statusMessage = "Nicht verbunden"
            return
        }
        let clamped = max(4.5, min(30.0, temperature))
        let tempVal = UInt8(round(clamped * 2.0))
        let cal = Calendar.current
        let day = cal.component(.day, from: endDate)
        let month = cal.component(.month, from: endDate)
        let year = cal.component(.year, from: endDate)
        let hour = cal.component(.hour, from: endDate)
        let minute = cal.component(.minute, from: endDate)
        let halfHours = min(47, max(0, hour * 2 + (minute >= 30 ? 1 : 0)))
        
        let payload: [UInt8] = [
            0x40,
            0x80 | tempVal,
            UInt8(min(31, max(1, day))),
            UInt8(min(99, max(0, year - 2000))),
            UInt8(halfHours),
            UInt8(min(12, max(1, month)))
        ]
        
        thermostat?.isHoliday = true
        thermostat?.isManual = false
        thermostat?.isBoost = false
        thermostat?.targetTemperature = clamped
        thermostat?.holidayEndDate = endDate
        if let id = thermostat?.id, let idx = discoveredDevices.firstIndex(where: { $0.id == id }) {
            discoveredDevices[idx].lastTemperature = clamped
            discoveredDevices[idx].isHoliday = true
            discoveredDevices[idx].isManual = false
            discoveredDevices[idx].isBoost = false
        }
        saveCurrentState()
        
        let formatter = DateFormatter()
        formatter.dateFormat = "dd.MM. HH:mm"
        statusMessage = "Urlaubsmodus (\(String(format: "%.1f", clamped))°C bis \(formatter.string(from: endDate)))..."
        AppLogger.shared.log("CMD", "Aktiviere Urlaubsmodus: \(clamped)°C bis \(formatter.string(from: endDate))")
        sendBytes(payload)
        schedulePostCommandQueries()
        Task { @MainActor in StoreManager.shared.recordSuccessfulActionAndMaybeRequestReview() }
    }
    
    /// Beendet den aktiven Urlaubsmodus und kehrt in das Auto-Wochenprogramm zurück
    public func cancelHolidayMode() {
        thermostat?.isHoliday = false
        thermostat?.holidayEndDate = nil
        if let id = thermostat?.id, let idx = discoveredDevices.firstIndex(where: { $0.id == id }) {
            discoveredDevices[idx].isHoliday = false
        }
        setMode(manual: false)
    }
    
    // MARK: - Alle-Räume-Szenen (Sequenzielle Sammelsteuerung)
    
    /// Steuert eine Liste von Thermostaten nacheinander mit der gewählten Szene an
    public func runScene(_ scene: HeatingScene, devices: [DiscoveredDevice]) {
        guard !isRunningScene, !devices.isEmpty else { return }
        
        if isDemoMode {
            isRunningScene = true
            sceneBannerHideWorkItem?.cancel()
            sceneResultBanner = nil
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                for (idx, dev) in devices.enumerated() {
                    self.sceneProgressText = "\(scene.title): \(dev.displayName) (\(idx + 1)/\(devices.count))"
                    self.selectAndConnect(to: dev)
                    switch scene {
                    case .syncAll: self.syncClockAndQueryStatus()
                    case .eco: self.setEco()
                    case .auto: self.setMode(manual: false)
                    case .comfort: self.setComfort()
                    case .summerOff: self.setTemperature(4.5)
                    }
                    try? await Task.sleep(nanoseconds: 150_000_000)
                }
                self.isRunningScene = false
                self.sceneProgressText = ""
                let banner = "✓ \(scene.title): \(devices.count)/\(devices.count)"
                self.sceneResultBanner = banner
                self.statusMessage = banner
                self.scheduleSceneBannerHide(after: 4.0)
            }
            return
        }
        
        // Erreichbare Geräte (nach Signalstärke) zuerst, danach übrige
        let reachable = devices.filter { $0.isRecentlySeen }.sorted { $0.rssi > $1.rssi }
        let other = devices.filter { !$0.isRecentlySeen }
        let ordered = reachable + other
        
        sceneBannerHideWorkItem?.cancel()
        sceneResultBanner = nil
        sceneStepTimeoutWorkItem?.cancel()
        sceneNextDeviceWorkItem?.cancel()
        stopPeriodicStatusPolling()
        if isScanning { stopScan() }
        
        activeScene = scene
        sceneQueue = ordered
        sceneTotalCount = ordered.count
        sceneCompletedCount = 0
        sceneSucceededCount = 0
        isRunningScene = true
        
        AppLogger.shared.log("CMD", "Starte Szene '\(scene.title)' für \(ordered.count) Thermostate")
        runNextSceneDevice()
    }
    
    /// Bricht eine laufende Szenen-Ausführung ab
    public func cancelScene() {
        sceneStepTimeoutWorkItem?.cancel()
        sceneStepTimeoutWorkItem = nil
        sceneNextDeviceWorkItem?.cancel()
        sceneNextDeviceWorkItem = nil
        sceneQueue.removeAll()
        activeScene = nil
        activeSceneDeviceId = nil
        isRunningScene = false
        sceneProgressText = ""
        statusMessage = "Szene abgebrochen"
        AppLogger.shared.log("CMD", "Szene durch Benutzer abgebrochen")
        if centralManager.state == .poweredOn && !isConnected {
            startScan()
        }
    }
    
    private func runNextSceneDevice() {
        guard isRunningScene, let scene = activeScene else { return }
        
        guard !sceneQueue.isEmpty else {
            sceneStepTimeoutWorkItem?.cancel()
            sceneStepTimeoutWorkItem = nil
            sceneNextDeviceWorkItem?.cancel()
            sceneNextDeviceWorkItem = nil
            let succeeded = sceneSucceededCount
            let total = sceneTotalCount
            let finishedTitle = scene.title
            
            isRunningScene = false
            activeScene = nil
            activeSceneDeviceId = nil
            sceneProgressText = ""
            
            let banner = "✓ \(finishedTitle): \(succeeded)/\(total)"
            sceneResultBanner = banner
            statusMessage = banner
            AppLogger.shared.log("STATUS", "Szene abgeschlossen: \(banner)")
            
            sceneBannerHideWorkItem?.cancel()
            let hideWork = DispatchWorkItem { [weak self] in
                self?.sceneResultBanner = nil
            }
            sceneBannerHideWorkItem = hideWork
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.5, execute: hideWork)
            
            if succeeded > 0 {
                Task { @MainActor in StoreManager.shared.recordSuccessfulActionAndMaybeRequestReview() }
            }
            publishWidgetSnapshots()
            if centralManager.state == .poweredOn && !isConnected {
                startScan()
            }
            return
        }
        
        let nextDev = sceneQueue.removeFirst()
        activeSceneDeviceId = nextDev.id
        sceneProgressText = "\(scene.title): \(nextDev.displayName) (\(sceneCompletedCount + 1)/\(sceneTotalCount))"
        statusMessage = sceneProgressText
        
        sceneStepTimeoutWorkItem?.cancel()
        let timeoutWork = DispatchWorkItem { [weak self] in
            guard let self = self, self.isRunningScene, self.activeSceneDeviceId == nextDev.id else { return }
            AppLogger.shared.log("WARN", "Szene '\(scene.title)': Timeout bei \(nextDev.displayName) – überspringe")
            if self.connectedPeripheral?.identifier == nextDev.id {
                self.disconnect(preserveScene: true)
            }
            self.sceneCompletedCount += 1
            self.activeSceneDeviceId = nil
            let stepWork = DispatchWorkItem { [weak self] in
                self?.runNextSceneDevice()
            }
            self.sceneNextDeviceWorkItem = stepWork
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: stepWork)
        }
        sceneStepTimeoutWorkItem = timeoutWork
        DispatchQueue.main.asyncAfter(deadline: .now() + 7.0, execute: timeoutWork)
        
        if isConnected && connectedPeripheral?.identifier == nextDev.id && commandCharacteristic != nil {
            executeActiveSceneCommand(on: nextDev.id)
        } else {
            selectAndConnect(to: nextDev)
        }
    }
    
    private func executeActiveSceneCommand(on deviceId: UUID) {
        guard isRunningScene, let scene = activeScene, activeSceneDeviceId == deviceId else { return }
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self = self,
                  self.isRunningScene,
                  self.activeSceneDeviceId == deviceId,
                  self.isConnected,
                  self.connectedPeripheral?.identifier == deviceId else { return }
            
            if !scene.commandBytes.isEmpty {
                self.sendBytes(scene.commandBytes)
                AppLogger.shared.log("CMD", "Szene '\(scene.title)' an Gerät \(deviceId.uuidString.prefix(8)) gesendet")
            } else {
                AppLogger.shared.log("CMD", "Synchronisiere Gerät \(deviceId.uuidString.prefix(8)) (Status & Uhrzeit)")
            }
            
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self = self, self.isRunningScene, self.isConnected, self.connectedPeripheral?.identifier == deviceId else { return }
                self.syncClockAndQueryStatus()
            }
            
            self.sceneNextDeviceWorkItem?.cancel()
            let finishStep = DispatchWorkItem { [weak self] in
                guard let self = self, self.isRunningScene, self.activeSceneDeviceId == deviceId else { return }
                self.sceneStepTimeoutWorkItem?.cancel()
                self.sceneSucceededCount += 1
                self.sceneCompletedCount += 1
                self.activeSceneDeviceId = nil
                if !self.sceneQueue.isEmpty {
                    self.disconnect(preserveScene: true)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                        self?.runNextSceneDevice()
                    }
                } else {
                    self.disconnect(preserveScene: true)
                    self.runNextSceneDevice()
                }
            }
            self.sceneNextDeviceWorkItem = finishStep
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: finishStep)
        }
    }
    
    /// Führt eine beliebige Aktion nacheinander auf allen Thermostaten eines Raums aus (Raum-Synchronisation)
    @MainActor
    public func applyRoomAction(
        roomName: String,
        label: String,
        devices: [DiscoveredDevice],
        action: @escaping (ThermostatManager) -> Void
    ) {
        guard !isRunningScene, !devices.isEmpty else { return }
        let ordered = devices.filter { $0.isRecentlySeen }.sorted { $0.rssi > $1.rssi } + devices.filter { !$0.isRecentlySeen }
        isRunningScene = true
        sceneBannerHideWorkItem?.cancel()
        sceneResultBanner = nil
        
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            var succeeded = 0
            for (idx, dev) in ordered.enumerated() {
                self.sceneProgressText = "\(roomName) • \(label): \(dev.displayName) (\(idx + 1)/\(ordered.count))"
                self.statusMessage = self.sceneProgressText
                let ok = await self.performIntentCommand(deviceId: dev.id, action: action)
                if ok { succeeded += 1 }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            self.isRunningScene = false
            self.sceneProgressText = ""
            let banner = "✓ \(roomName) – \(label): \(succeeded)/\(ordered.count)"
            self.sceneResultBanner = banner
            self.statusMessage = banner
            self.sceneBannerHideWorkItem?.cancel()
            let hideWork = DispatchWorkItem { [weak self] in self?.sceneResultBanner = nil }
            self.sceneBannerHideWorkItem = hideWork
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.5, execute: hideWork)
            if succeeded > 0 {
                StoreManager.shared.recordSuccessfulActionAndMaybeRequestReview()
            }
            self.publishWidgetSnapshots()
        }
    }
    
    /// Klont ein komplettes 7-Tage-Wochenprogramm auf ein anderes bekanntes Thermostat
    @MainActor
    public func cloneWeeklySchedule(_ days: [DaySchedule], to targetDevice: DiscoveredDevice) async -> Bool {
        let payloads = days.sorted { $0.dayIndex < $1.dayIndex }.map { ($0.dayIndex, $0.slots) }
        guard !payloads.isEmpty else { return false }
        let ok = await performIntentCommand(deviceId: targetDevice.id) { mgr in
            _ = mgr.sendSchedules(payloads)
        }
        if ok {
            // Warte auf den sequenziellen ACK-Versand aller 7 Tage (~3s)
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            publishWidgetSnapshots()
        }
        return ok
    }
    
    /// Identifiziert ein Thermostat über einen kurzen Boost-Impuls (Stellmotor-Geräusch & „bOO“ im Display)
    @MainActor
    public func identifyDevice(_ device: DiscoveredDevice) {
        guard identifyingDeviceId == nil, !isRunningScene else { return }
        identifyingDeviceId = device.id
        AppSettingsManager.shared.triggerHapticFeedback()
        
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            defer { self.identifyingDeviceId = nil }
            
            if self.isDemoMode {
                self.statusMessage = "Demo: „\(device.displayName)“ reagiert (Stellmotor/Display)"
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                let banner = "✓ \(device.displayName) angestoßen (Stellmotor/Display)"
                self.sceneResultBanner = banner
                self.statusMessage = banner
                self.scheduleSceneBannerHide(after: 4.0)
                return
            }
            
            let wasBoost = device.isBoost ?? self.loadSavedState(for: device.id)?.isBoost ?? false
            self.statusMessage = "Identifiziere \(device.displayName)..."
            let ok = await self.performIntentCommand(deviceId: device.id) { mgr in
                mgr.setBoost(active: !wasBoost)
            }
            if ok {
                try? await Task.sleep(nanoseconds: wasBoost ? 1_500_000_000 : 2_200_000_000)
                _ = await self.performIntentCommand(deviceId: device.id) { mgr in
                    mgr.setBoost(active: wasBoost)
                }
                AppLogger.shared.log("CMD", "Thermostat '\(device.displayName)' identifiziert (Stellmotor-Impuls)")
                let banner = "✓ \(device.displayName) angestoßen (Stellmotor/Display)"
                self.sceneResultBanner = banner
                self.statusMessage = banner
                self.scheduleSceneBannerHide(after: 4.0)
            } else {
                self.statusMessage = "\(device.displayName) konnte nicht erreicht werden"
            }
        }
    }
    
    /// Führt eine selbst definierte Heizszene nacheinander auf allen passenden Räumen aus
    @MainActor
    public func runCustomScene(_ scene: CustomHeatingScene, accessibleDevices: [DiscoveredDevice]) {
        guard !isRunningScene else { return }
        let deviceMap = Dictionary(uniqueKeysWithValues: accessibleDevices.map { ($0.id, $0) })
        let matched = scene.rules.compactMap { rule -> (CustomSceneRoomRule, DiscoveredDevice)? in
            guard let dev = deviceMap[rule.deviceId] else { return nil }
            return (rule, dev)
        }
        guard !matched.isEmpty else {
            statusMessage = "Keine erreichbaren Geräte in „\(scene.name)“"
            return
        }
        
        let ordered = matched.filter { $0.1.isRecentlySeen }.sorted { $0.1.rssi > $1.1.rssi }
            + matched.filter { !$0.1.isRecentlySeen }
        
        isRunningScene = true
        sceneBannerHideWorkItem?.cancel()
        sceneResultBanner = nil
        
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            var succeeded = 0
            for (idx, pair) in ordered.enumerated() {
                let (rule, dev) = pair
                self.sceneProgressText = "\(scene.name): \(dev.displayName) (\(idx + 1)/\(ordered.count))"
                self.statusMessage = self.sceneProgressText
                let ok = await self.performIntentCommand(deviceId: dev.id) { mgr in
                    switch rule.actionType {
                    case .setTemperature: mgr.setTemperature(rule.temperature)
                    case .eco: mgr.setEco()
                    case .auto: mgr.setMode(manual: false)
                    case .comfort: mgr.setComfort()
                    case .boost: mgr.setBoost(active: true)
                    case .off: mgr.setTemperature(4.5)
                    }
                }
                if ok { succeeded += 1 }
                try? await Task.sleep(nanoseconds: self.isDemoMode ? 120_000_000 : 250_000_000)
            }
            self.isRunningScene = false
            self.sceneProgressText = ""
            let banner = "✓ \(scene.name): \(succeeded)/\(ordered.count)"
            self.sceneResultBanner = banner
            self.statusMessage = banner
            self.scheduleSceneBannerHide(after: 4.5)
            if succeeded > 0 && !self.isDemoMode {
                StoreManager.shared.recordSuccessfulActionAndMaybeRequestReview()
                self.publishWidgetSnapshots()
            }
        }
    }
    
    /// Überträgt einen vorgemerkten Urlaub sofort an alle gewählten (oder alle zugänglichen) Thermostate
    @MainActor
    public func activatePlannedHoliday(_ holiday: PlannedHoliday, accessibleDevices: [DiscoveredDevice]) {
        let targets = holiday.deviceIds.isEmpty
            ? accessibleDevices
            : accessibleDevices.filter { holiday.deviceIds.contains($0.id) }
        guard !targets.isEmpty else { return }
        applyRoomAction(roomName: holiday.title, label: "Urlaub", devices: targets) {
            $0.setHolidayMode(temperature: holiday.temperature, until: holiday.endDate)
        }
    }
    
    private func scheduleSceneBannerHide(after delay: TimeInterval) {
        sceneBannerHideWorkItem?.cancel()
        let hideWork = DispatchWorkItem { [weak self] in self?.sceneResultBanner = nil }
        sceneBannerHideWorkItem = hideWork
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: hideWork)
    }
    
    /// Kindersicherung ein-/ausschalten
    public func setLock(locked: Bool) {
        if isDemoMode {
            thermostat?.isLocked = locked
            if let id = thermostat?.id, let idx = discoveredDevices.firstIndex(where: { $0.id == id }) {
                discoveredDevices[idx].isLocked = locked
            }
            saveCurrentState()
            statusMessage = locked ? "Demo: Tastensperre aktiv" : "Demo: Tastensperre aus"
            return
        }
        guard isConnected, commandCharacteristic != nil else {
            statusMessage = "Nicht verbunden"
            return
        }
        let payload: [UInt8] = [0x80, locked ? 0x01 : 0x00]
        thermostat?.isLocked = locked
        if let id = thermostat?.id, let idx = discoveredDevices.firstIndex(where: { $0.id == id }) {
            discoveredDevices[idx].isLocked = locked
        }
        saveCurrentState()
        
        statusMessage = locked ? "Tastensperre aktiv" : "Tastensperre aus"
        sendBytes(payload)
    }
    
    /// Temperatur-Offset (-3.5°C bis +3.5°C in 0.5°C Schritten) per 0x13 setzen
    public func setOffsetTemperature(_ offset: Double) {
        if isDemoMode {
            let clamped = min(3.5, max(-3.5, (round(offset * 2.0) / 2.0)))
            thermostat?.offsetTemperature = clamped
            saveCurrentState()
            statusMessage = "Demo: Offset \(String(format: "%+.1f", clamped))°C"
            return
        }
        guard isConnected, commandCharacteristic != nil else {
            statusMessage = "Nicht verbunden"
            return
        }
        let clamped = min(3.5, max(-3.5, (round(offset * 2.0) / 2.0)))
        let offsetVal = UInt8(round((clamped + 3.5) * 2.0))
        thermostat?.offsetTemperature = clamped
        saveCurrentState()
        
        statusMessage = "Setze Offset \(String(format: "%+.1f", clamped))°C..."
        AppLogger.shared.log("CMD", "Sende Offset \(clamped)°C (Byte: 0x\(String(format: "%02X", offsetVal)))")
        sendBytes([0x13, offsetVal])
        schedulePostCommandQueries()
    }
    
    /// Fenster-Auf-Erkennung konfigurieren per 0x14: Absenktemperatur (5-30°C) & Dauer (5-60 Min)
    public func setWindowOpenConfig(temperature: Double, durationMinutes: Int) {
        if isDemoMode {
            let clampedTemp = min(30.0, max(5.0, temperature))
            let clampedMinutes = min(60, max(5, (durationMinutes / 5) * 5))
            thermostat?.windowOpenTemperature = clampedTemp
            thermostat?.windowOpenDurationMinutes = clampedMinutes
            saveCurrentState()
            statusMessage = "Demo: Fenster-Auf (\(String(format: "%.1f", clampedTemp))°C, \(clampedMinutes) Min)"
            return
        }
        guard isConnected, commandCharacteristic != nil else {
            statusMessage = "Nicht verbunden"
            return
        }
        let clampedTemp = min(30.0, max(5.0, temperature))
        let clampedMinutes = min(60, max(5, (durationMinutes / 5) * 5))
        let tempVal = UInt8(round(clampedTemp * 2.0))
        let durationBlocks = UInt8(clampedMinutes / 5)
        
        thermostat?.windowOpenTemperature = clampedTemp
        thermostat?.windowOpenDurationMinutes = clampedMinutes
        saveCurrentState()
        
        statusMessage = "Setze Fenster-Auf (\(String(format: "%.1f", clampedTemp))°C, \(clampedMinutes) Min)..."
        AppLogger.shared.log("CMD", "Sende Fenster-Auf: \(clampedTemp)°C, \(clampedMinutes) Min (Blocks: \(durationBlocks))")
        sendBytes([0x14, tempVal, durationBlocks])
        schedulePostCommandQueries()
    }
    
    /// Komfort- und Eco-Temperaturen im internen Speicher des Thermostats ablegen (0x11)
    public func setComfortEcoConfig(comfort: Double, eco: Double) {
        if isDemoMode {
            let clampedComfort = min(30.0, max(5.0, comfort))
            let clampedEco = min(30.0, max(5.0, eco))
            thermostat?.comfortTemperature = clampedComfort
            thermostat?.ecoTemperature = clampedEco
            saveCurrentState()
            statusMessage = "Demo: Komfort & Eco gespeichert"
            return
        }
        guard isConnected, commandCharacteristic != nil else {
            statusMessage = "Nicht verbunden"
            return
        }
        let clampedComfort = min(30.0, max(5.0, comfort))
        let clampedEco = min(30.0, max(5.0, eco))
        let comfortVal = UInt8(round(clampedComfort * 2.0))
        let ecoVal = UInt8(round(clampedEco * 2.0))
        
        thermostat?.comfortTemperature = clampedComfort
        thermostat?.ecoTemperature = clampedEco
        saveCurrentState()
        
        statusMessage = "Speichere Komfort (\(String(format: "%.1f", clampedComfort))°) & Eco (\(String(format: "%.1f", clampedEco))°)..."
        AppLogger.shared.log("CMD", "Sende Komfort/Eco Schwellen: Komfort=\(clampedComfort)°C, Eco=\(clampedEco)°C")
        sendBytes([0x11, comfortVal, ecoVal])
        schedulePostCommandQueries()
    }
    
    /// Schnelle Temperatur-Verstellung direkt auf dem Dashboard (mit Taptic Feedback)
    public func adjustTemperature(for deviceId: UUID, by delta: Double) {
        AppSettingsManager.shared.triggerHapticFeedback()
        if let idx = discoveredDevices.firstIndex(where: { $0.id == deviceId }) {
            let current = discoveredDevices[idx].lastTemperature ?? 20.0
            let target = min(30.0, max(4.5, (round((current + delta) * 2.0) / 2.0)))
            
            if isDemoMode {
                selectAndConnect(to: discoveredDevices[idx])
                setTemperature(target)
                return
            }
            
            // Wenn bereits verbunden, sofort Sollwert setzen
            if isConnected && connectedPeripheral?.identifier == deviceId && commandCharacteristic != nil {
                setTemperature(target)
            } else {
                // Nur verbinden und erst nach erfolgreichem Verbindungsaufbau Temperatur ändern
                // (damit offline im Bus die letzte Online-Temperatur nicht überschrieben wird!)
                selectAndConnect(to: discoveredDevices[idx])
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    guard let self = self, self.connectedPeripheral?.identifier == deviceId else { return }
                    if self.isConnected && self.commandCharacteristic != nil {
                        self.setTemperature(target)
                    } else if self.isConnecting {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                            guard let self = self, self.isConnected, self.connectedPeripheral?.identifier == deviceId, self.commandCharacteristic != nil else { return }
                            self.setTemperature(target)
                        }
                    }
                }
            }
        }
    }
    
    /// Fragt das Tages-Heizprogramm per 0x20 vom Thermostat ab
    public func querySchedule(dayIndex: Int) {
        guard isConnected, commandCharacteristic != nil, !isSendingScheduleBatch else { return }
        isFetchingSchedule = true
        // eQ-3 Wochentage: 0=Samstag, 1=Sonntag, 2=Montag, 3=Dienstag, 4=Mittwoch, 5=Donnerstag, 6=Freitag
        let eq3DayIndex = UInt8((dayIndex + 2) % 7)
        let dayName = DaySchedule.dayNames[min(max(0, dayIndex), 6)]
        AppLogger.shared.log("CMD", "Frage Zeitplan für \(dayName) ab (eQ-3 Tag \(eq3DayIndex))...")
        sendBytes([0x20, eq3DayIndex])
    }
    
    /// Überträgt ein oder mehrere Tages-Heizprogramme sequenziell und ACK-gesteuert per 0x10 an das Thermostat
    @discardableResult
    public func sendSchedules(_ schedules: [(dayIndex: Int, slots: [ScheduleSlot])]) -> Bool {
        guard !schedules.isEmpty else { return false }
        
        // Deduplizieren unter Beibehaltung der Reihenfolge (letzter Eintrag pro Tag gewinnt)
        var deduped: [(dayIndex: Int, slots: [ScheduleSlot])] = []
        for entry in schedules {
            if let existingIdx = deduped.firstIndex(where: { $0.dayIndex == entry.dayIndex }) {
                deduped.remove(at: existingIdx)
            }
            deduped.append(entry)
        }
        
        if isDemoMode {
            if thermostat != nil {
                for entry in deduped {
                    if let sIdx = thermostat?.weeklySchedule.firstIndex(where: { $0.dayIndex == entry.dayIndex }) {
                        thermostat?.weeklySchedule[sIdx].slots = entry.slots
                        thermostat?.syncedScheduleDays.insert(entry.dayIndex)
                    }
                }
                saveCurrentState()
            }
            statusMessage = "Demo: Wochenplan aktualisiert"
            return true
        }
        guard isConnected, commandCharacteristic != nil else {
            let label = deduped.count == 1
                ? DaySchedule.dayNames[min(max(0, deduped[0].dayIndex), 6)]
                : "\(deduped.count) Tage"
            statusMessage = "Nicht verbunden – \(label) nicht an Thermostat gesendet"
            AppLogger.shared.log("WARN", "Wochenplan für \(label) nicht übertragen: Keine aktive Bluetooth-Verbindung")
            return false
        }
        
        // Laufende Timer/Abfragen anhalten, damit 0x03/0x20 nicht mit den 0x10-Schreibbefehlen kollidieren
        schedulePostSyncWorkItem?.cancel()
        schedulePostSyncWorkItem = nil
        scheduleAckTimeoutWorkItem?.cancel()
        scheduleAckTimeoutWorkItem = nil
        scheduleNextStepWorkItem?.cancel()
        scheduleNextStepWorkItem = nil
        stopPeriodicStatusPolling()
        
        if var current = thermostat {
            for entry in deduped {
                if let idx = current.weeklySchedule.firstIndex(where: { $0.dayIndex == entry.dayIndex }) {
                    current.weeklySchedule[idx].slots = entry.slots
                } else {
                    current.weeklySchedule.append(DaySchedule(dayIndex: entry.dayIndex, slots: entry.slots))
                }
                current.syncedScheduleDays.insert(entry.dayIndex)
            }
            current.propagateSyncedSchedulesToDefaultDays()
            thermostat = current
            saveCurrentState()
        }
        
        pendingScheduleQueue = deduped
        scheduleBatchTotal = deduped.count
        scheduleBatchCompleted = 0
        isSendingScheduleBatch = true
        awaitingScheduleAckEq3Day = nil
        
        sendNextQueuedSchedule()
        return true
    }
    
    /// Tages-Heizprogramm (Wochenprofil) per 0x10 an das Thermostat übertragen
    @discardableResult
    public func sendSchedule(dayIndex: Int, slots: [ScheduleSlot]) -> Bool {
        return sendSchedules([(dayIndex, slots)])
    }
    
    private func sendNextQueuedSchedule() {
        guard !pendingScheduleQueue.isEmpty, isConnected, commandCharacteristic != nil else {
            scheduleAckTimeoutWorkItem?.cancel()
            scheduleAckTimeoutWorkItem = nil
            scheduleNextStepWorkItem?.cancel()
            scheduleNextStepWorkItem = nil
            pendingScheduleQueue.removeAll()
            awaitingScheduleAckEq3Day = nil
            isSendingScheduleBatch = false
            
            if isConnected {
                statusMessage = scheduleBatchTotal > 1
                    ? "✓ \(scheduleBatchTotal) Tage erfolgreich gespeichert"
                    : "✓ \(lastBatchDayName) erfolgreich gespeichert"
                startPeriodicStatusPolling()
                Task { @MainActor in StoreManager.shared.recordSuccessfulActionAndMaybeRequestReview() }
                
                // Entprellte (debounced) Status-Abfrage am Ende der Übertragung
                schedulePostSyncWorkItem?.cancel()
                let work = DispatchWorkItem { [weak self] in
                    guard let self = self, self.isConnected else { return }
                    self.syncClockAndQueryStatus()
                }
                schedulePostSyncWorkItem = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
            }
            return
        }
        
        let next = pendingScheduleQueue.removeFirst()
        let dayIndex = next.dayIndex
        let slots = next.slots
        let dayName = DaySchedule.dayNames[min(max(0, dayIndex), 6)]
        lastBatchDayName = dayName
        
        // eQ-3 Wochentage: 0=Samstag, 1=Sonntag, 2=Montag, 3=Dienstag, 4=Mittwoch, 5=Donnerstag, 6=Freitag
        let eq3DayIndex = UInt8((dayIndex + 2) % 7)
        var payload: [UInt8] = [0x10, eq3DayIndex]
        
        // Reihenfolge im eQ-3 Protokoll: [Zieltemperatur * 2, Endzeitpunkt (Raster 10 Min)]
        for slot in slots.prefix(7) {
            payload.append(slot.tempValue)
            payload.append(slot.timeValue)
        }
        
        // Mit 24:00 (144) abschließen, falls noch nicht erreicht
        if let last = slots.last, last.timeValue < 144 {
            payload.append(last.tempValue)
            payload.append(144)
        }
        
        awaitingScheduleAckEq3Day = eq3DayIndex
        statusMessage = scheduleBatchTotal > 1
            ? "Übertrage \(dayName) (\(scheduleBatchCompleted + 1)/\(scheduleBatchTotal))..."
            : "Übertrage Programm für \(dayName)..."
        AppLogger.shared.log("CMD", "Sende Zeitplan für \(dayName) (eQ-3 Tag \(eq3DayIndex)): \(payload.count) Bytes")
        sendBytes(payload)
        
        scheduleAckTimeoutWorkItem?.cancel()
        let timeoutWork = DispatchWorkItem { [weak self] in
            guard let self = self,
                  self.isSendingScheduleBatch,
                  self.awaitingScheduleAckEq3Day == eq3DayIndex else { return }
            AppLogger.shared.log("WARN", "ACK-Timeout für \(dayName) (eQ-3 Tag \(eq3DayIndex)) – fahre mit nächstem Tag fort")
            self.advanceScheduleQueue(acked: false)
        }
        scheduleAckTimeoutWorkItem = timeoutWork
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3, execute: timeoutWork)
    }
    
    private func advanceScheduleQueue(acked: Bool) {
        scheduleAckTimeoutWorkItem?.cancel()
        scheduleAckTimeoutWorkItem = nil
        awaitingScheduleAckEq3Day = nil
        scheduleBatchCompleted += 1
        
        scheduleNextStepWorkItem?.cancel()
        let nextWork = DispatchWorkItem { [weak self] in
            guard let self = self, self.isSendingScheduleBatch else { return }
            self.sendNextQueuedSchedule()
        }
        scheduleNextStepWorkItem = nextWork
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: nextWork)
    }
    
    /// Synchronisiert Datum und Uhrzeit mit dem iPhone und fordert Status an
    public func syncClockAndQueryStatus() {
        let now = Date()
        thermostat?.lastSyncedDate = now
        saveCurrentState()
        if isDemoMode {
            statusMessage = "Demo: Uhrzeit & Status aktuell"
            return
        }
        
        let calendar = Calendar.current
        let year = UInt8(calendar.component(.year, from: now) - 2000)
        let month = UInt8(calendar.component(.month, from: now))
        let day = UInt8(calendar.component(.day, from: now))
        let hour = UInt8(calendar.component(.hour, from: now))
        let minute = UInt8(calendar.component(.minute, from: now))
        let second = UInt8(calendar.component(.second, from: now))
        
        let payload: [UInt8] = [0x03, year, month, day, hour, minute, second]
        statusMessage = "Synchronisiere..."
        sendBytes(payload)
    }
    
    private func sendBytes(_ bytes: [UInt8]) {
        guard let peripheral = connectedPeripheral,
              let characteristic = commandCharacteristic else {
            statusMessage = "Nicht verbunden"
            return
        }
        
        let hex = bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
        AppLogger.shared.log("CMD", "Sende [\(hex)]")
        
        let data = Data(bytes)
        let writeType: CBCharacteristicWriteType = characteristic.properties.contains(.write) ? .withResponse : .withoutResponse
        peripheral.writeValue(data, for: characteristic, type: writeType)
    }
}

// MARK: - CBCentralManagerDelegate
extension ThermostatManager: CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        bluetoothState = central.state
        switch central.state {
        case .poweredOn:
            // Bekannte Thermostate direkt bei CoreBluetooth re-identifizieren
            let knownUUIDs = discoveredDevices.map { $0.id }
            if !knownUUIDs.isEmpty {
                let retrieved = central.retrievePeripherals(withIdentifiers: knownUUIDs)
                for p in retrieved {
                    let stateStr: String
                    switch p.state {
                    case .disconnected: stateStr = "disconnected"
                    case .connecting: stateStr = "connecting"
                    case .connected: stateStr = "connected"
                    case .disconnecting: stateStr = "disconnecting"
                    @unknown default: stateStr = "unknown"
                    }
                    let dName = customName(for: p.identifier) ?? p.name ?? "CC-RT-BLE"
                    AppLogger.shared.log("BLE", "Gerät bekannt: \(dName) [ID: \(p.identifier.uuidString.prefix(8)), iOS-Status=\(stateStr)]")
                    if let idx = discoveredDevices.firstIndex(where: { $0.id == p.identifier }) {
                        discoveredDevices[idx].peripheral = p
                    }
                    if !discoveredPeripherals.contains(where: { $0.identifier == p.identifier }) {
                        discoveredPeripherals.append(p)
                    }
                }
            }
            
            statusMessage = discoveredDevices.isEmpty ? "Suche nach eQ-3 Thermostaten..." : "Bereit (\(discoveredDevices.count) Thermostate)"
            // Automatisch scannen, damit Live-RSSI und Geräte sofort aktiv sind
            startScan()
            
        case .poweredOff:
            statusMessage = "Bluetooth ist ausgeschaltet"
            disconnect()
        case .unauthorized:
            statusMessage = "Bluetooth-Zugriff verweigert"
        case .unsupported:
            statusMessage = "BLE nicht unterstützt"
        default:
            statusMessage = "Bluetooth: \(central.state.rawValue)"
        }
    }
    
    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String : Any], rssi RSSI: NSNumber) {
        totalBLEPacketsInScan.insert(peripheral.identifier)
        
        // Ignoriere explizit gelöschte Geräte
        guard !deletedDeviceIds.contains(peripheral.identifier.uuidString) else { return }
        
        let isKnownInList = discoveredDevices.contains(where: { $0.id == peripheral.identifier })
        let advertisedName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = peripheral.name ?? advertisedName ?? ""
        
        let serviceUUIDs = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let hasMatchingService = serviceUUIDs.contains(Self.serviceUUID1) || serviceUUIDs.contains(Self.serviceUUID2)
        let isMatchingName = name.localizedCaseInsensitiveContains("cc-rt")
            || name.localizedCaseInsensitiveContains("eq-3")
            || name.localizedCaseInsensitiveContains("eq3")
            || name.localizedCaseInsensitiveContains("eqiva")
            || name.localizedCaseInsensitiveContains("calor")
            || name.localizedCaseInsensitiveContains("thermostat")
        
        guard isKnownInList || isMatchingName || hasMatchingService else { return }
        
        let displayName = name.isEmpty ? "CC-RT-BLE" : name
        let rssiVal = RSSI.intValue
        let validRSSI = (rssiVal <= 0 && rssiVal > -110) ? rssiVal : -75
        let now = Date()
        
        let custom = customName(for: peripheral.identifier)
        let room = roomName(for: peripheral.identifier)
        
        if !seenInCurrentScan.contains(peripheral.identifier) {
            seenInCurrentScan.insert(peripheral.identifier)
            AppLogger.shared.log("BLE", "Signal empfangen: \(custom ?? displayName) [ID: \(peripheral.identifier.uuidString.prefix(8))] (RSSI: \(validRSSI) dBm, bekannt=\(isKnownInList))")
        }
        
        // Pairing-Kandidat: Nur für neue/unbekannte Geräte in unmittelbarer Nähe
        let isStrongSignal = validRSSI >= -68
        
        let savedState = loadSavedState(for: peripheral.identifier)
        let savedTemp = savedState?.targetTemperature
        let savedManual = savedState?.isManual
        let savedBoost = savedState?.isBoost
        let savedHoliday = savedState?.isHoliday
        let savedValve = savedState?.valvePosition
        let savedBattery = savedState?.isLowBattery
        
        let device = DiscoveredDevice(
            id: peripheral.identifier,
            peripheral: peripheral,
            name: displayName,
            customName: custom,
            roomName: room ?? savedState?.roomName,
            rssi: validRSSI,
            lastSeen: now,
            isPairingCandidate: !isKnownInList && isStrongSignal,
            lastTemperature: savedTemp,
            isManual: savedManual,
            isBoost: savedBoost,
            isHoliday: savedHoliday,
            valvePosition: savedValve,
            isLowBattery: savedBattery
        )
        
        // 1. Ist das Gerät bereits in "Meine Thermostate"?
        if let index = discoveredDevices.firstIndex(where: { $0.id == peripheral.identifier }) {
            discoveredDevices[index].peripheral = peripheral
            discoveredDevices[index].name = displayName
            discoveredDevices[index].customName = custom
            if let r = room, !r.isEmpty {
                discoveredDevices[index].roomName = r
            }
            discoveredDevices[index].rssi = validRSSI
            discoveredDevices[index].lastSeen = now
            discoveredDevices[index].isPairingCandidate = false
            if discoveredDevices[index].lastTemperature == nil {
                discoveredDevices[index].lastTemperature = savedTemp
            }
            if discoveredDevices[index].isManual == nil {
                discoveredDevices[index].isManual = savedManual
            }
            if discoveredDevices[index].isBoost == nil {
                discoveredDevices[index].isBoost = savedBoost
            }
            if discoveredDevices[index].isHoliday == nil {
                discoveredDevices[index].isHoliday = savedHoliday
            }
            if discoveredDevices[index].valvePosition == nil {
                discoveredDevices[index].valvePosition = savedValve
            }
            if discoveredDevices[index].isLowBattery == nil {
                discoveredDevices[index].isLowBattery = savedBattery
            }
        } else if custom != nil {
            // Hat einen benutzerdefinierten Raumnamen -> zu meinen Thermostaten
            discoveredDevices.append(device)
            sortDevices()
        } else if discoveredDevices.isEmpty {
            // Noch gar keine Thermostate in der App (Ersteinrichtung) -> anzeigen
            discoveredDevices.append(device)
            sortDevices()
        } else {
            // Unbekanntes Gerät ohne Raumnamen -> in unassignedDevices halten (flutet nicht die Hauptliste!)
            if let uIdx = unassignedDevices.firstIndex(where: { $0.id == peripheral.identifier }) {
                unassignedDevices[uIdx].peripheral = peripheral
                unassignedDevices[uIdx].rssi = validRSSI
                unassignedDevices[uIdx].lastSeen = now
                unassignedDevices[uIdx].isPairingCandidate = isStrongSignal
            } else {
                unassignedDevices.append(device)
            }
            unassignedDevices.sort { $0.rssi > $1.rssi }
        }
        
        if !discoveredPeripherals.contains(where: { $0.identifier == peripheral.identifier }) {
            discoveredPeripherals.append(peripheral)
        }
        
        // Auto-Connect bei Pairing NUR für neue / noch nicht eingerichtete Thermostate auslösen
        // (auf Zweitgeräten mit noch unverknüpften Backup-Räumen zeigen wir stattdessen die Raum-Zuweisung an!)
        if !isKnownInList && isStrongSignal && (pairingDetectedThermostat?.id != peripheral.identifier || pairingDetectedThermostat == nil) && !isConnected {
            pairingDetectedThermostat = device
            
            #if canImport(UIKit)
            DispatchQueue.main.async {
                let generator = UINotificationFeedbackGenerator()
                generator.notificationOccurred(.success)
            }
            #endif
            
            let hasUnlinkedBackupRooms = discoveredDevices.contains(where: { $0.peripheral == nil })
            if autoConnectOnPair && !hasUnlinkedBackupRooms && !isConnecting && !isConnected {
                connect(to: peripheral)
            }
        }
        
        // Falls der Nutzer dieses Gerät angetippt hat und darauf gewartet wird:
        if isConnecting && !isConnected && thermostat?.id == peripheral.identifier && connectedPeripheral == nil {
            connect(to: peripheral)
        }
    }
    
    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connectionWatchdogTimer?.invalidate()
        connectionWatchdogTimer = nil
        if isScanning {
            stopScan()
        }
        isConnecting = false
        isConnected = true
        pairingDetectedThermostat = nil
        let custom = customName(for: peripheral.identifier)
        let displayName = custom ?? peripheral.name ?? "CC-RT-BLE"
        statusMessage = "Verbunden mit \(displayName)"
        AppLogger.shared.log("BLE", "Verbunden mit \(displayName)")
        
        if let idx = discoveredDevices.firstIndex(where: { $0.id == peripheral.identifier }) {
            discoveredDevices[idx].peripheral = peripheral
            discoveredDevices[idx].lastSeen = Date()
        }
        
        startPeriodicStatusPolling()
        peripheral.discoverServices([Self.serviceUUID1, Self.serviceUUID2])
    }
    
    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        // Nur abbrechen, wenn dieses Peripheral noch das aktuell ausgewählte Ziel ist!
        guard connectedPeripheral?.identifier == peripheral.identifier else { return }
        connectionWatchdogTimer?.invalidate()
        connectionWatchdogTimer = nil
        isConnecting = false
        isConnected = false
        stopPeriodicStatusPolling()
        statusMessage = "Verbindungsfehler"
        AppLogger.shared.log("ERROR", "Verbindungsfehler zu \(peripheral.name ?? "Gerät"): \(error?.localizedDescription ?? "Unbekannt")")
    }
    
    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        let errorSuffix = error != nil ? " (\(error!.localizedDescription))" : ""
        // Wichtig: Wenn wir gerade zu einem NEUEN Thermostat gewechselt sind, darf das verspätete Disconnect-Event
        // des ALTEN Thermostats nicht den Verbindungsaufbau zum neuen Gerät abbrechen!
        guard connectedPeripheral?.identifier == peripheral.identifier else {
            AppLogger.shared.log("BLE", "Vorherige Verbindung getrennt (\(peripheral.name ?? "CC-RT-BLE"))\(errorSuffix)")
            return
        }
        connectionWatchdogTimer?.invalidate()
        connectionWatchdogTimer = nil
        scheduleAckTimeoutWorkItem?.cancel()
        scheduleAckTimeoutWorkItem = nil
        scheduleNextStepWorkItem?.cancel()
        scheduleNextStepWorkItem = nil
        pendingScheduleQueue.removeAll()
        awaitingScheduleAckEq3Day = nil
        isSendingScheduleBatch = false
        scheduleBatchCompleted = 0
        scheduleBatchTotal = 0
        resetSessionSyncState()
        isConnecting = false
        isConnected = false
        commandCharacteristic = nil
        pairingDetectedThermostat = nil
        statusMessage = error != nil ? "Verbindung abgebrochen" : "Getrennt"
        stopPeriodicStatusPolling()
        let displayName = customName(for: peripheral.identifier) ?? peripheral.name ?? "Gerät"
        AppLogger.shared.log("BLE", "Getrennt von \(displayName)\(errorSuffix)")
    }
    
    /// Führt einen Befehl für Siri / Apple Kurzbefehle asynchron über CoreBluetooth aus
    @MainActor
    public func performIntentCommand(deviceId: UUID, action: @escaping (ThermostatManager) -> Void) async -> Bool {
        if isDemoMode {
            guard let dev = discoveredDevices.first(where: { $0.id == deviceId }) else { return false }
            selectAndConnect(to: dev)
            action(self)
            try? await Task.sleep(nanoseconds: 150_000_000)
            return true
        }
        // Warten, bis CoreBluetooth hochgefahren ist (max. 2s bei Kaltstart durch Siri)
        for _ in 0..<10 {
            if bluetoothState == .poweredOn { break }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        guard bluetoothState == .poweredOn else { return false }
        
        if isConnected && connectedPeripheral?.identifier == deviceId && commandCharacteristic != nil {
            action(self)
            try? await Task.sleep(nanoseconds: 600_000_000)
            return true
        }
        
        if let dev = discoveredDevices.first(where: { $0.id == deviceId }) {
            selectAndConnect(to: dev)
        } else if let retrieved = centralManager.retrievePeripherals(withIdentifiers: [deviceId]).first {
            connect(to: retrieved)
        } else {
            return false
        }
        
        for _ in 0..<40 {
            if isConnected && connectedPeripheral?.identifier == deviceId && commandCharacteristic != nil {
                try? await Task.sleep(nanoseconds: 200_000_000)
                action(self)
                try? await Task.sleep(nanoseconds: 600_000_000)
                return true
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        return false
    }
    
    private func resetSessionSyncState() {
        syncCompleteHideWorkItem?.cancel()
        syncCompleteHideWorkItem = nil
        sessionReceivedScheduleDays.removeAll()
        showSyncCompleteBanner = false
    }
}

// MARK: - CBPeripheralDelegate
extension ThermostatManager: CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let services = peripheral.services, !services.isEmpty else { return }
        for service in services {
            // Alle Characteristics entdecken, um sowohl Command (3fa4...) als auch Notify (d0e8...) zu erfassen
            peripheral.discoverCharacteristics([Self.commandCharUUID, Self.notifyCharUUID], for: service)
        }
    }
    
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let characteristics = service.characteristics else { return }
        
        for characteristic in characteristics {
            let uuidStr = characteristic.uuid.uuidString
            AppLogger.shared.log("BLE", "Gefundene Characteristic: \(uuidStr)")
            
            if characteristic.uuid == Self.commandCharUUID {
                self.commandCharacteristic = characteristic
                if characteristic.properties.contains(.notify) || characteristic.properties.contains(.indicate) {
                    peripheral.setNotifyValue(true, for: characteristic)
                }
            } else if characteristic.uuid == Self.notifyCharUUID {
                // WICHTIG: eQ-3 CC-RT-BLE sendet alle Status- (0x02) und Zeitplan-Antworten (0x21)
                // über diese Notify-Characteristic (0x0421 / D0E8434D-CD29-0996-AF41-6C90F4E0EB2A)!
                peripheral.setNotifyValue(true, for: characteristic)
                AppLogger.shared.log("BLE", "Empfangskanal aktiviert (\(uuidStr))")
            }
        }
        
        // Sobald commandCharacteristic gebunden ist, entweder Szene ausführen oder regulären Erst-Status + 7 Wochentage abrufen
        if self.commandCharacteristic != nil {
            if self.isRunningScene && self.activeSceneDeviceId == peripheral.identifier {
                self.executeActiveSceneCommand(on: peripheral.identifier)
                return
            }
            
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.syncClockAndQueryStatus()
            }
            
            let weekday = Calendar.current.component(.weekday, from: Date())
            let todayUIIndex = (weekday + 5) % 7
            let orderedDays = [todayUIIndex] + (0..<7).filter { $0 != todayUIIndex }
            for (stepIdx, dayIdx) in orderedDays.enumerated() {
                let delay = 1.1 + Double(stepIdx) * 0.45
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self = self, self.isConnected, self.connectedPeripheral?.identifier == peripheral.identifier else { return }
                    self.querySchedule(dayIndex: dayIdx)
                }
            }
            
            statusResponseCheckWorkItem?.cancel()
            let checkWork = DispatchWorkItem { [weak self] in
                guard let self = self, self.isConnected, !self.hasReceivedStatusInSession else { return }
                self.showNoStatusWarning = true
                self.statusMessage = "Keine Rückmeldung – ggf. Stellrad 3 Sek. auf PAIR drücken"
                AppLogger.shared.log("WARN", "Verbunden, aber nach 4,5s noch keine Status-Antwort vom Thermostat erhalten – evtl. Pairing/PIN erneuern (PAIR)")
            }
            statusResponseCheckWorkItem = checkWork
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.5, execute: checkWork)
        }
    }
    
    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        if let error = error {
            let nsErr = error as NSError
            // Nur den bekannten harmlosen CCCD-Hinweis (0x2902 fehlt bei eQ-3) ignorieren –
            // echte Security-, Pairing- oder Verbindungsfehler jedoch sichtbar loggen!
            let isHarmlessCCCD = characteristic.uuid == Self.notifyCharUUID &&
                nsErr.domain == CBATTErrorDomain &&
                (nsErr.code == CBATTError.attributeNotFound.rawValue || nsErr.code == CBATTError.requestNotSupported.rawValue)
            if isHarmlessCCCD {
                return
            }
            AppLogger.shared.log("ERROR", "Notify-Fehler für \(characteristic.uuid.uuidString): \(error.localizedDescription) (Code \(nsErr.code))")
            let lower = error.localizedDescription.lowercased()
            if lower.contains("encrypt") || lower.contains("auth") || lower.contains("pair") || (nsErr.domain == CBATTErrorDomain && (nsErr.code == 5 || nsErr.code == 15)) {
                DispatchQueue.main.async { [weak self] in
                    self?.showNoStatusWarning = true
                    self?.statusMessage = "Pairing nötig – bitte Stellrad 3 Sek. auf PAIR drücken"
                }
            }
        } else {
            AppLogger.shared.log("BLE", "Notify aktiv (\(characteristic.isNotifying)) für \(characteristic.uuid.uuidString)")
        }
    }
    
    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value, !data.isEmpty else { return }
        statusResponseCheckWorkItem?.cancel()
        if !hasReceivedStatusInSession || showNoStatusWarning {
            DispatchQueue.main.async { [weak self] in
                self?.hasReceivedStatusInSession = true
                self?.showNoStatusWarning = false
            }
        }
        let bytes = [UInt8](data)
        let hex = bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
        
        // eQ-3 Statusantwort beginnt typischerweise mit 0x02
        if bytes.count >= 6 && bytes[0] == 0x02 {
            let modeFlags = bytes[2]
            let valvePct = Int(bytes[3])
            let targetTemp = Double(bytes[5]) / 2.0
            
            let isManual = (modeFlags & 0x01) != 0
            let isHoliday = (modeFlags & 0x02) != 0
            let isBoost = (modeFlags & 0x04) != 0
            let isDst = (modeFlags & 0x08) != 0
            let isWindowOpen = (modeFlags & 0x10) != 0
            let isLocked = (modeFlags & 0x20) != 0
            let isLowBattery = (modeFlags & 0x80) != 0
            
            // Bei aktivem Boost steuert eQ-3 das Ventil mechanisch fest auf 80%,
            // meldet im PI-Regelfeld bytes[3] jedoch herstellerseitig oft 0%.
            let effectiveValve = isBoost ? (valvePct > 0 ? valvePct : 80) : valvePct
            
            AppLogger.shared.log("STATUS", "Empfangen: Soll \(targetTemp)°C, Ventil \(effectiveValve)% (PI: \(valvePct)%), Modus: 0x\(String(format: "%02X", modeFlags)) [Boost=\(isBoost), Manuell=\(isManual)] [\(hex)]")
            
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                var current = (self.thermostat?.id == peripheral.identifier ? self.thermostat : nil)
                    ?? self.loadSavedState(for: peripheral.identifier)
                    ?? Thermostat(id: peripheral.identifier, name: peripheral.name ?? "CC-RT-BLE")
                current.targetTemperature = targetTemp
                current.valvePosition = effectiveValve
                current.isManual = isManual
                current.isHoliday = isHoliday
                current.isBoost = isBoost
                current.isDst = isDst
                current.isWindowOpen = isWindowOpen
                current.isLocked = isLocked
                current.isLowBattery = isLowBattery
                current.lastUpdated = Date()
                current.lastSyncedDate = Date()
                if isHoliday && bytes.count >= 10 && bytes[6] >= 1 && bytes[6] <= 31 && bytes[9] >= 1 && bytes[9] <= 12 {
                    let hDay = Int(bytes[6])
                    let hYear = 2000 + Int(bytes[7])
                    let hHalfHours = Int(bytes[8])
                    let hMonth = Int(bytes[9])
                    var comps = DateComponents()
                    comps.year = hYear
                    comps.month = hMonth
                    comps.day = hDay
                    comps.hour = hHalfHours / 2
                    comps.minute = (hHalfHours % 2) * 30
                    if let parsedDate = Calendar.current.date(from: comps) {
                        current.holidayEndDate = parsedDate
                    }
                } else if !isHoliday {
                    current.holidayEndDate = nil
                }
                if let custom = self.customName(for: peripheral.identifier) {
                    current.customName = custom
                }
                if let room = self.roomName(for: peripheral.identifier) {
                    current.roomName = room
                }
                self.thermostat = current
                self.saveCurrentState()
                
                // Auch in der Geräteliste Zustand & Temperatur aktualisieren
                if let idx = self.discoveredDevices.firstIndex(where: { $0.id == peripheral.identifier }) {
                    self.discoveredDevices[idx].lastTemperature = targetTemp
                    self.discoveredDevices[idx].isManual = isManual
                    self.discoveredDevices[idx].isBoost = isBoost
                    self.discoveredDevices[idx].isHoliday = isHoliday
                    self.discoveredDevices[idx].valvePosition = effectiveValve
                    self.discoveredDevices[idx].isLowBattery = isLowBattery
                    self.discoveredDevices[idx].isLocked = isLocked
                }
                HeatingHistoryStore.shared.recordSample(from: current)
                HeatingHistoryStore.shared.maybeNotifyLowBattery(for: current)
                self.publishWidgetSnapshots()
                
                self.statusMessage = "Verbunden (\(String(format: "%.1f", targetTemp))°C, Ventil \(effectiveValve)%)"
            }
        }
        
        // eQ-3 Zeitplan-Antwort beginnt mit 0x21
        else if bytes.count >= 4 && bytes[0] == 0x21 {
            let eq3DayIndex = bytes[1]
            let uiDayIndex = (Int(eq3DayIndex) + 5) % 7
            let dayName = DaySchedule.dayNames[min(max(0, uiDayIndex), 6)]
            
            var parsedSlots: [ScheduleSlot] = []
            var idx = 2
            while idx + 1 < bytes.count {
                let tempVal = bytes[idx]
                let timeVal = bytes[idx + 1]
                idx += 2
                
                // Gültigkeit prüfen: 4.5°C (9) bis 30.0°C (60)
                guard tempVal >= 9 && tempVal <= 60 else { break }
                
                let temp = Double(tempVal) / 2.0
                let hour = Int(timeVal) / 6
                let minute = (Int(timeVal) % 6) * 10
                
                parsedSlots.append(ScheduleSlot(endHour: min(24, hour), endMinute: minute, temperature: temp))
                
                if timeVal >= 144 {
                    break
                }
            }
            
            AppLogger.shared.log("STATUS", "Empfangen: Zeitplan für \(dayName) (eQ-3 Tag \(eq3DayIndex)) mit \(parsedSlots.count) Intervallen: [\(hex)]")
            
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.isFetchingSchedule = false
                
                if !parsedSlots.isEmpty {
                    var current = (self.thermostat?.id == peripheral.identifier ? self.thermostat : nil)
                        ?? self.loadSavedState(for: peripheral.identifier)
                        ?? Thermostat(id: peripheral.identifier, name: peripheral.name ?? "CC-RT-BLE")
                    if let slotIdx = current.weeklySchedule.firstIndex(where: { $0.dayIndex == uiDayIndex }) {
                        current.weeklySchedule[slotIdx].slots = parsedSlots
                    } else {
                        current.weeklySchedule.append(DaySchedule(dayIndex: uiDayIndex, slots: parsedSlots))
                    }
                    current.syncedScheduleDays.insert(uiDayIndex)
                    current.propagateSyncedSchedulesToDefaultDays()
                    self.thermostat = current
                    self.lastLoadedScheduleDay = uiDayIndex
                    self.saveCurrentState()
                    
                    let isNewDayInSession = self.sessionReceivedScheduleDays.insert(uiDayIndex).inserted
                    if isNewDayInSession && self.sessionReceivedScheduleDays.count == 7 {
                        self.showSyncCompleteBanner = true
                        AppLogger.shared.log("STATUS", "Alle 7 Wochentage vollständig vom Thermostat übertragen")
                        self.syncCompleteHideWorkItem?.cancel()
                        let hideWork = DispatchWorkItem { [weak self] in
                            self?.showSyncCompleteBanner = false
                        }
                        self.syncCompleteHideWorkItem = hideWork
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5, execute: hideWork)
                    }
                }
            }
        }
        // eQ-3 Quittierung für Zeitplan-Speicherung (z.B. [02 02 01])
        else if bytes.count == 3 && bytes[0] == 0x02 && bytes[1] == 0x02 {
            let eq3DayIndex = bytes[2]
            let uiDayIndex = (Int(eq3DayIndex) + 5) % 7
            let dayName = DaySchedule.dayNames[min(max(0, uiDayIndex), 6)]
            AppLogger.shared.log("STATUS", "Thermostat hat Zeitplan für \(dayName) (eQ-3 Tag \(eq3DayIndex)) erfolgreich gespeichert")
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                if self.isSendingScheduleBatch && self.awaitingScheduleAckEq3Day == eq3DayIndex {
                    self.advanceScheduleQueue(acked: true)
                }
            }
        } else {
            AppLogger.shared.log("BLE", "Unbekanntes Paket: [\(hex)]")
        }
    }
    
    public func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if let error = error {
                self.statusMessage = "Fehler: \(error.localizedDescription)"
                AppLogger.shared.log("ERROR", "Befehl nicht übernommen: \(error.localizedDescription)")
            } else {
                // Stabil setzen ohne rekursiven Loop!
                self.statusMessage = "Einstellung übertragen"
                AppLogger.shared.log("CMD", "Befehl vom Thermostat quittiert")
            }
        }
    }
}
