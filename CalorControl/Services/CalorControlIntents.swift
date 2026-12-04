import Foundation
import AppIntents

/// AppEntity für einen bekannten eQ-3 Heizkörper / Raum in Siri & Apple Kurzbefehlen
public struct ThermostatAppEntity: AppEntity {
    public static var typeDisplayRepresentation: TypeDisplayRepresentation = "Thermostat"
    public static var defaultQuery = ThermostatEntityQuery()
    
    public var id: String
    public var name: String
    
    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(stringLiteral: name)
    }
    
    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct ThermostatEntityQuery: EnumerableEntityQuery, EntityStringQuery {
    public init() {}
    
    @MainActor
    private func loadAllEntities() -> [ThermostatAppEntity] {
        let manager = ThermostatManager.shared
        if !manager.discoveredDevices.isEmpty {
            return manager.discoveredDevices.map {
                ThermostatAppEntity(id: $0.id.uuidString, name: $0.displayName)
            }
        }
        return WidgetSnapshotStore.load().map {
            ThermostatAppEntity(id: $0.id.uuidString, name: $0.name)
        }
    }
    
    @MainActor
    public func allEntities() async throws -> [ThermostatAppEntity] {
        loadAllEntities()
    }
    
    @MainActor
    public func entities(for identifiers: [String]) async throws -> [ThermostatAppEntity] {
        let all = loadAllEntities()
        return identifiers.compactMap { id in all.first(where: { $0.id == id }) }
    }
    
    @MainActor
    public func entities(matching string: String) async throws -> [ThermostatAppEntity] {
        let all = loadAllEntities()
        let normalizedQuery = Self.normalize(string)
        guard !normalizedQuery.isEmpty else { return all }
        let matches = all.filter { entity in
            let normalizedName = Self.normalize(entity.name)
            return normalizedName.contains(normalizedQuery) || normalizedQuery.contains(normalizedName)
        }
        return matches
    }
    
    @MainActor
    public func suggestedEntities() async throws -> [ThermostatAppEntity] {
        loadAllEntities()
    }

    private static func normalize(_ text: String) -> String {
        let folded = text
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "ae", with: "a")
            .replacingOccurrences(of: "oe", with: "o")
            .replacingOccurrences(of: "ue", with: "u")
            .replacingOccurrences(of: "ß", with: "ss")
        let cleaned = folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || CharacterSet.whitespaces.contains($0) }
        return String(String.UnicodeScalarView(cleaned)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public enum HeatingSceneAppEnum: String, AppEnum {
    case eco
    case auto
    case comfort
    
    public static var typeDisplayRepresentation: TypeDisplayRepresentation = "Heizszene"
    
    public static var caseDisplayRepresentations: [HeatingSceneAppEnum: DisplayRepresentation] = [
        .eco: "Eco (Alle Räume)",
        .auto: "Auto (Alle Räume)",
        .comfort: "Komfort (Alle Räume)"
    ]
    
    var heatingScene: HeatingScene {
        switch self {
        case .eco: return .eco
        case .auto: return .auto
        case .comfort: return .comfort
        }
    }
}

/// Kurzbefehl: Zieltemperatur für einen Raum setzen
public struct SetThermostatTemperatureIntent: AppIntent {
    public static var title: LocalizedStringResource = "Temperatur einstellen"
    public static var description = IntentDescription("Stellt die Solltemperatur eines eQ-3 Bluetooth-Thermostats direkt per Bluetooth ein.")
    public static var openAppWhenRun: Bool = false
    
    @Parameter(title: "Thermostat", requestValueDialog: "Für welchen Raum?")
    public var thermostat: ThermostatAppEntity
    
    @Parameter(title: "Zieltemperatur (°C)", inclusiveRange: (4.5, 30.0), requestValueDialog: "Auf welche Temperatur soll ich stellen?")
    public var temperature: Double
    
    public static var parameterSummary: some ParameterSummary {
        Summary("\(\.$thermostat) auf \(\.$temperature) °C stellen")
    }
    
    public init() {}
    
    @MainActor
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let uuid = UUID(uuidString: thermostat.id) else {
            return .result(dialog: "Thermostat wurde nicht gefunden.")
        }
        let manager = ThermostatManager.shared
        let store = StoreManager.shared
        guard store.canAccessDevice(uuid, in: manager.discoveredDevices) else {
            return .result(dialog: "Für mehrere Thermostate ist CalorControl Pro erforderlich.")
        }
        
        let clamped = max(4.5, min(30.0, (round(temperature * 2.0) / 2.0)))
        let ok = await manager.performIntentCommand(deviceId: uuid) { mgr in
            mgr.setTemperature(clamped)
        }
        
        let tempStr = String(format: "%.1f", clamped)
        if ok {
            return .result(dialog: "\(thermostat.name) wurde auf \(tempStr) Grad eingestellt.")
        } else {
            return .result(dialog: "\(thermostat.name) konnte per Bluetooth nicht erreicht werden.")
        }
    }
}

/// Kurzbefehl: Boost-Modus aktivieren oder beenden
public struct ToggleBoostIntent: AppIntent {
    public static var title: LocalizedStringResource = "Boost-Modus umschalten"
    public static var description = IntentDescription("Aktiviert oder beendet den Schnellheiz-Boost (80% Ventilöffnung) an einem Thermostat.")
    public static var openAppWhenRun: Bool = false
    
    @Parameter(title: "Thermostat", requestValueDialog: "Für welchen Raum?")
    public var thermostat: ThermostatAppEntity
    
    @Parameter(title: "Boost aktivieren", default: true)
    public var enable: Bool
    
    public static var parameterSummary: some ParameterSummary {
        When(\.$enable, .equalTo, true) {
            Summary("Boost für \(\.$thermostat) einschalten")
        } otherwise: {
            Summary("Boost für \(\.$thermostat) beenden")
        }
    }
    
    public init() {}
    
    @MainActor
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let uuid = UUID(uuidString: thermostat.id) else {
            return .result(dialog: "Thermostat wurde nicht gefunden.")
        }
        let manager = ThermostatManager.shared
        let store = StoreManager.shared
        guard store.canAccessDevice(uuid, in: manager.discoveredDevices) else {
            return .result(dialog: "Für mehrere Thermostate ist CalorControl Pro erforderlich.")
        }
        
        let turnOn = enable
        let ok = await manager.performIntentCommand(deviceId: uuid) { mgr in
            mgr.setBoost(active: turnOn)
        }
        
        if ok {
            return .result(dialog: turnOn ? "Boost für \(thermostat.name) aktiviert." : "Boost für \(thermostat.name) beendet.")
        } else {
            return .result(dialog: "\(thermostat.name) konnte per Bluetooth nicht erreicht werden.")
        }
    }
}

/// Kurzbefehl: Heizszene auf alle erreichbaren Räume anwenden
public struct RunHeatingSceneIntent: AppIntent {
    public static var title: LocalizedStringResource = "Heizszene starten"
    public static var description = IntentDescription("Schaltet alle erreichbaren Thermostate nacheinander in Eco, Auto oder Komfort.")
    public static var openAppWhenRun: Bool = false
    
    @Parameter(title: "Szene", requestValueDialog: "Welche Heizszene soll gestartet werden?")
    public var scene: HeatingSceneAppEnum
    
    public static var parameterSummary: some ParameterSummary {
        Summary("Heizszene \(\.$scene) starten")
    }
    
    public init() {}
    
    @MainActor
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        let manager = ThermostatManager.shared
        let store = StoreManager.shared
        
        for _ in 0..<10 {
            if manager.bluetoothState == .poweredOn { break }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        guard manager.bluetoothState == .poweredOn else {
            return .result(dialog: "Bluetooth ist derzeit nicht eingeschaltet.")
        }
        
        let accessible = manager.discoveredDevices.filter {
            store.canAccessDevice($0.id, in: manager.discoveredDevices)
        }
        guard !accessible.isEmpty else {
            return .result(dialog: "Keine konfigurierten Thermostate gefunden.")
        }
        
        let chosenScene = scene.heatingScene
        manager.runScene(chosenScene, devices: accessible)
        
        // Auf Abschluss der sequenziellen Ausführung warten (max. 25s)
        for _ in 0..<125 {
            if !manager.isRunningScene { break }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        
        if let result = manager.sceneResultBanner {
            return .result(dialog: "\(result)")
        }
        return .result(dialog: "\(chosenScene.title) wurde ausgeführt.")
    }
}

/// Registriert die Standard-Siri-Kurzbefehle automatisch beim iOS-System
public struct CalorControlShortcuts: AppShortcutsProvider {
    public static var shortcutTileColor: ShortcutTileColor = .orange
    
    public static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SetThermostatTemperatureIntent(),
            phrases: [
                "Temperatur mit \(.applicationName) einstellen",
                "Heizung mit \(.applicationName) einstellen",
                "\(\.$thermostat) mit \(.applicationName) einstellen",
                "Temperatur in \(.applicationName) ändern"
            ],
            shortTitle: "Temperatur einstellen",
            systemImageName: "thermometer.medium"
        )
        AppShortcut(
            intent: ToggleBoostIntent(),
            phrases: [
                "Boost mit \(.applicationName) einschalten",
                "Boost in \(.applicationName) starten",
                "\(\.$thermostat) mit \(.applicationName) boosten"
            ],
            shortTitle: "Boost einschalten",
            systemImageName: "flame.fill"
        )
        AppShortcut(
            intent: RunHeatingSceneIntent(),
            phrases: [
                "Heizszene mit \(.applicationName) starten",
                "\(\.$scene) mit \(.applicationName) starten",
                "\(\.$scene) in \(.applicationName) aktivieren"
            ],
            shortTitle: "Heizszene starten",
            systemImageName: "house.fill"
        )
    }
}
