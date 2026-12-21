import Foundation
import AppIntents
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Interaktiver Widget-Intent zum Anpassen der Zieltemperatur (±0.5 °C) direkt vom Homescreen (iOS 17+)
@available(iOS 17.0, *)
public struct WidgetAdjustTemperatureIntent: AppIntent {
    public static var title: LocalizedStringResource = "Temperatur im Widget anpassen"
    public static var description = IntentDescription("Erhöht oder senkt die Solltemperatur eines Thermostats um 0,5 °C.")
    /// Öffnet die Haupt-App, damit CoreBluetooth zuverlässig im Hauptprozess ausgeführt wird.
    public static var openAppWhenRun: Bool = true
    
    @Parameter(title: "Geräte-ID")
    public var deviceId: String
    
    @Parameter(title: "Änderung (°C)")
    public var delta: Double
    
    public init() {
        self.deviceId = ""
        self.delta = 0.5
    }
    
    public init(deviceId: String, delta: Double) {
        self.deviceId = deviceId
        self.delta = delta
    }
    
    @MainActor
    public func perform() async throws -> some IntentResult {
        guard let uuid = UUID(uuidString: deviceId) else { return .result() }
        var snapshots = WidgetSnapshotStore.load()
        var targetTemp: Double = 20.0
        
        if let idx = snapshots.firstIndex(where: { $0.id == uuid }) {
            let next = max(4.5, min(30.0, (round((snapshots[idx].temperature + delta) * 2.0) / 2.0)))
            snapshots[idx].temperature = next
            snapshots[idx].modeLabel = "Manuell"
            snapshots[idx].isBoost = false
            snapshots[idx].isHoliday = false
            snapshots[idx].lastUpdated = Date()
            targetTemp = next
            WidgetSnapshotStore.save(snapshots)
            #if canImport(WidgetKit)
            WidgetCenter.shared.reloadAllTimelines()
            #endif
        }
        
        #if !WIDGET_EXTENSION
        let store = StoreManager.shared
        let manager = ThermostatManager.shared
        if store.canAccessDevice(uuid, in: manager.discoveredDevices) {
            _ = await manager.performIntentCommand(deviceId: uuid) { mgr in
                mgr.setTemperature(targetTemp)
            }
        }
        #endif
        
        return .result()
    }
}

/// Interaktiver Widget-Intent zum Umschalten des Boost-Modus direkt vom Homescreen (iOS 17+)
@available(iOS 17.0, *)
public struct WidgetToggleBoostIntent: AppIntent {
    public static var title: LocalizedStringResource = "Boost im Widget umschalten"
    public static var description = IntentDescription("Aktiviert oder beendet den Schnellheiz-Boost an einem Thermostat.")
    public static var openAppWhenRun: Bool = true
    
    @Parameter(title: "Geräte-ID")
    public var deviceId: String
    
    public init() {
        self.deviceId = ""
    }
    
    public init(deviceId: String) {
        self.deviceId = deviceId
    }
    
    @MainActor
    public func perform() async throws -> some IntentResult {
        guard let uuid = UUID(uuidString: deviceId) else { return .result() }
        var snapshots = WidgetSnapshotStore.load()
        var nextBoost = true
        
        if let idx = snapshots.firstIndex(where: { $0.id == uuid }) {
            nextBoost = !snapshots[idx].isBoost
            snapshots[idx].isBoost = nextBoost
            snapshots[idx].modeLabel = nextBoost ? "Boost" : "Auto"
            snapshots[idx].valvePosition = nextBoost ? max(80, snapshots[idx].valvePosition) : snapshots[idx].valvePosition
            snapshots[idx].lastUpdated = Date()
            WidgetSnapshotStore.save(snapshots)
            #if canImport(WidgetKit)
            WidgetCenter.shared.reloadAllTimelines()
            #endif
        }
        
        #if !WIDGET_EXTENSION
        let store = StoreManager.shared
        let manager = ThermostatManager.shared
        if store.canAccessDevice(uuid, in: manager.discoveredDevices) {
            _ = await manager.performIntentCommand(deviceId: uuid) { mgr in
                mgr.setBoost(active: nextBoost)
            }
        }
        #endif
        
        return .result()
    }
}
