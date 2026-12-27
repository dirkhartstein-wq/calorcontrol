import Foundation
import AppIntents

/// Löst gesprochene deutsche Raumnamen tolerant auf bekannte Thermostate auf
private enum ThermostatNameResolver {
    @MainActor
    static func allRooms() -> [(id: UUID, name: String)] {
        let manager = ThermostatManager.shared
        if !manager.discoveredDevices.isEmpty {
            return manager.discoveredDevices.map { ($0.id, $0.displayName) }
        }
        return WidgetSnapshotStore.load().map { ($0.id, $0.name) }
    }

    @MainActor
    static func resolve(_ spoken: String) -> (id: UUID, name: String)? {
        let rooms = allRooms()
        let normQuery = normalize(spoken)
        guard !normQuery.isEmpty else { return nil }

        // 1. Exakter Treffer nach Normalisierung bevorzugt
        if let exact = rooms.first(where: { normalize($0.name) == normQuery }) {
            return exact
        }
        // 2. Teilstring-Abgleich in beide Richtungen (z. B. "im Wohnzimmer" oder "Badezimmer" -> "Bad")
        return rooms.first(where: { room in
            let normName = normalize(room.name)
            return !normName.isEmpty && (normName.contains(normQuery) || normQuery.contains(normName))
        })
    }

    @MainActor
    static func availableRoomListText() -> String {
        let names = allRooms().map(\.name)
        return names.isEmpty ? "keine" : names.joined(separator: ", ")
    }

    private static func normalize(_ text: String) -> String {
        let folded = text
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "ae", with: "a")
            .replacingOccurrences(of: "oe", with: "o")
            .replacingOccurrences(of: "ue", with: "u")
            .replacingOccurrences(of: "ß", with: "ss")
        let cleaned = folded.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0) || CharacterSet.whitespaces.contains($0)
        }
        return String(String.UnicodeScalarView(cleaned)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @MainActor
    static func executeRoomCommand(
        roomName: String,
        action: @escaping (ThermostatManager) -> Void
    ) async -> (roomName: String, success: Bool, errorDialog: String?) {
        guard let target = resolve(roomName) else {
            return (roomName, false, "Ich habe den Raum \(roomName) nicht gefunden. Verfügbare Räume sind: \(availableRoomListText()).")
        }
        let manager = ThermostatManager.shared
        let store = StoreManager.shared
        guard store.canAccessDevice(target.id, in: manager.discoveredDevices) else {
            return (target.name, false, "Für mehrere Thermostate ist CalorControl Pro erforderlich.")
        }
        let ok = await manager.performIntentCommand(deviceId: target.id, action: action)
        return (target.name, ok, nil)
    }
}

public enum HeatingSceneAppEnum: String, AppEnum {
    case syncAll
    case eco
    case auto
    case comfort
    case summerOff

    public static var typeDisplayRepresentation: TypeDisplayRepresentation = "Heizszene"

    public static var caseDisplayRepresentations: [HeatingSceneAppEnum: DisplayRepresentation] = [
        .syncAll: "Alle synchronisieren",
        .eco: "Eco (Alle Räume)",
        .auto: "Auto (Alle Räume)",
        .comfort: "Komfort (Alle Räume)",
        .summerOff: "Sommerpause (Alle Aus)"
    ]

    var heatingScene: HeatingScene {
        switch self {
        case .syncAll: return .syncAll
        case .eco: return .eco
        case .auto: return .auto
        case .comfort: return .comfort
        case .summerOff: return .summerOff
        }
    }
}

/// Kurzbefehl: Zieltemperatur für einen Raum setzen
public struct SetThermostatTemperatureIntent: AppIntent {
    public static var title: LocalizedStringResource = "Temperatur einstellen"
    public static var description = IntentDescription("Stellt die Solltemperatur eines eQ-3 Bluetooth-Thermostats direkt per Bluetooth ein.")
    public static var openAppWhenRun: Bool = false

    @Parameter(title: "Raum", requestValueDialog: "Für welchen Raum?")
    public var roomName: String

    @Parameter(title: "Zieltemperatur (°C)", inclusiveRange: (4.5, 30.0), requestValueDialog: "Auf welche Temperatur soll ich stellen?")
    public var temperature: Double

    public static var parameterSummary: some ParameterSummary {
        Summary("\(\.$roomName) auf \(\.$temperature) °C stellen")
    }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        AppLogger.shared.log("SIRI", "SetThermostatTemperatureIntent: room='\(roomName)', temp=\(temperature)")
        let clamped = max(4.5, min(30.0, (round(temperature * 2.0) / 2.0)))
        let outcome = await ThermostatNameResolver.executeRoomCommand(roomName: roomName) { mgr in
            mgr.setTemperature(clamped)
        }
        if let errorDialog = outcome.errorDialog {
            return .result(dialog: "\(errorDialog)")
        }
        let tempStr = String(format: "%.1f", clamped)
        if outcome.success {
            return .result(dialog: "\(outcome.roomName) wurde auf \(tempStr) Grad eingestellt.")
        }
        return .result(dialog: "\(outcome.roomName) konnte per Bluetooth nicht erreicht werden.")
    }
}

/// Kurzbefehl: Boost-Modus aktivieren oder beenden
public struct ToggleBoostIntent: AppIntent {
    public static var title: LocalizedStringResource = "Boost-Modus umschalten"
    public static var description = IntentDescription("Aktiviert oder beendet den Schnellheiz-Boost (80% Ventilöffnung) an einem Thermostat.")
    public static var openAppWhenRun: Bool = false

    @Parameter(title: "Raum", requestValueDialog: "Für welchen Raum?")
    public var roomName: String

    @Parameter(title: "Boost aktivieren", default: true)
    public var enable: Bool

    public static var parameterSummary: some ParameterSummary {
        When(\.$enable, .equalTo, true) {
            Summary("Boost für \(\.$roomName) einschalten")
        } otherwise: {
            Summary("Boost für \(\.$roomName) beenden")
        }
    }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        AppLogger.shared.log("SIRI", "ToggleBoostIntent: room='\(roomName)', enable=\(enable)")
        let turnOn = enable
        let outcome = await ThermostatNameResolver.executeRoomCommand(roomName: roomName) { mgr in
            mgr.setBoost(active: turnOn)
        }
        if let errorDialog = outcome.errorDialog {
            return .result(dialog: "\(errorDialog)")
        }
        if outcome.success {
            return .result(dialog: turnOn ? "Boost für \(outcome.roomName) aktiviert." : "Boost für \(outcome.roomName) beendet.")
        }
        return .result(dialog: "\(outcome.roomName) konnte per Bluetooth nicht erreicht werden.")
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

/// Kurzbefehl: Kindersicherung / Tastensperre am Thermostat umschalten
public struct ToggleChildLockIntent: AppIntent {
    public static var title: LocalizedStringResource = "Kindersicherung umschalten"
    public static var description = IntentDescription("Sperrt oder entsperrt die Hardware-Tasten direkt am Heizkörperthermostat.")
    public static var openAppWhenRun: Bool = false

    @Parameter(title: "Raum", requestValueDialog: "Für welchen Raum?")
    public var roomName: String

    @Parameter(title: "Tastensperre aktivieren", default: true)
    public var enable: Bool

    public static var parameterSummary: some ParameterSummary {
        When(\.$enable, .equalTo, true) {
            Summary("Kindersicherung für \(\.$roomName) einschalten")
        } otherwise: {
            Summary("Kindersicherung für \(\.$roomName) ausschalten")
        }
    }

    public init() {}

    @MainActor
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        AppLogger.shared.log("SIRI", "ToggleChildLockIntent: room='\(roomName)', enable=\(enable)")
        let lock = enable
        let outcome = await ThermostatNameResolver.executeRoomCommand(roomName: roomName) { mgr in
            mgr.setLock(locked: lock)
        }
        if let errorDialog = outcome.errorDialog {
            return .result(dialog: "\(errorDialog)")
        }
        if outcome.success {
            return .result(dialog: lock ? "Kindersicherung für \(outcome.roomName) aktiviert." : "Kindersicherung für \(outcome.roomName) deaktiviert.")
        }
        return .result(dialog: "\(outcome.roomName) konnte per Bluetooth nicht erreicht werden.")
    }
}

/// Kurzbefehl: Eigene Heizszene per Namen starten
public struct RunCustomSceneIntent: AppIntent {
    public static var title: LocalizedStringResource = "Eigene Heizszene starten"
    public static var description = IntentDescription("Führt eine selbst angelegte CalorControl-Szene für ausgewählte Räume aus.")
    public static var openAppWhenRun: Bool = false

    @Parameter(title: "Szene", requestValueDialog: "Welche eigene Szene soll gestartet werden?")
    public var sceneName: String

    public static var parameterSummary: some ParameterSummary {
        Summary("Eigene Szene \(\.$sceneName) starten")
    }

    public init() {}

    private static func normalize(_ text: String) -> String {
        let folded = text
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "ae", with: "a")
            .replacingOccurrences(of: "oe", with: "o")
            .replacingOccurrences(of: "ue", with: "u")
            .replacingOccurrences(of: "ß", with: "ss")
        let cleaned = folded.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0) || CharacterSet.whitespaces.contains($0)
        }
        return String(String.UnicodeScalarView(cleaned)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @MainActor
    public func perform() async throws -> some IntentResult & ProvidesDialog {
        let scenes = HeatingHistoryStore.shared.customScenes
        guard !scenes.isEmpty else {
            return .result(dialog: "Es sind noch keine eigenen Szenen in CalorControl gespeichert.")
        }
        let query = Self.normalize(sceneName)
        let matched = scenes.first(where: { Self.normalize($0.name) == query })
            ?? scenes.first(where: {
                let n = Self.normalize($0.name)
                return !n.isEmpty && (n.contains(query) || query.contains(n))
            })
        guard let targetScene = matched else {
            let names = scenes.map(\.name).joined(separator: ", ")
            return .result(dialog: "Szene „\(sceneName)“ nicht gefunden. Verfügbare Szenen: \(names).")
        }

        let manager = ThermostatManager.shared
        let store = StoreManager.shared
        if !manager.isDemoMode {
            for _ in 0..<10 {
                if manager.bluetoothState == .poweredOn { break }
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            guard manager.bluetoothState == .poweredOn else {
                return .result(dialog: "Bluetooth ist derzeit nicht eingeschaltet.")
            }
        }

        let accessible = manager.discoveredDevices.filter {
            store.canAccessDevice($0.id, in: manager.discoveredDevices)
        }
        guard !accessible.isEmpty else {
            return .result(dialog: "Keine konfigurierten Thermostate gefunden.")
        }

        manager.runCustomScene(targetScene, accessibleDevices: accessible)
        for _ in 0..<125 {
            if !manager.isRunningScene { break }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        if let result = manager.sceneResultBanner {
            return .result(dialog: "\(result)")
        }
        return .result(dialog: "\(targetScene.name) wurde ausgeführt.")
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
                "Heizung mit \(.applicationName) boosten"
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
        AppShortcut(
            intent: RunCustomSceneIntent(),
            phrases: [
                "Eigene Szene mit \(.applicationName) starten",
                "Szene in \(.applicationName) ausführen"
            ],
            shortTitle: "Eigene Szene",
            systemImageName: "sparkles"
        )
    }
}
