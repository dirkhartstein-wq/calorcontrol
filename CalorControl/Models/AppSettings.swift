import Foundation
import SwiftUI
import Combine

/// Wählbares Dashboard-Layout
public enum DashboardLayout: String, Codable, CaseIterable {
    case cards = "cards"
    case list = "list"
    
    public var title: String {
        switch self {
        case .cards: return "Smart-Home Kacheln"
        case .list: return "Kompakte Liste"
        }
    }
    
    public var iconName: String {
        switch self {
        case .cards: return "square.grid.2x2"
        case .list: return "list.bullet"
        }
    }
}

/// Wählbarer Regler-Stil in der Detailansicht
public enum DialStyle: String, Codable, CaseIterable {
    case circular = "circular"
    case slider = "slider"
    
    public var title: String {
        switch self {
        case .circular: return "Kreisförmiges Stellrad"
        case .slider: return "Klassischer Schieberegler"
        }
    }
    
    public var iconName: String {
        switch self {
        case .circular: return "circle.dashed"
        case .slider: return "slider.horizontal.3"
        }
    }
}

/// Farbschema / Akzentfarbe
public enum ThemeColor: String, Codable, CaseIterable {
    case dynamicTemp = "dynamic"
    case calorOrange = "orange"
    case oceanBlue = "blue"
    case emeraldGreen = "green"
    case graphite = "graphite"
    
    public var title: String {
        switch self {
        case .dynamicTemp: return "Wärmegesteuert (Dynamisch)"
        case .calorOrange: return "Calor Bernstein"
        case .oceanBlue: return "Ozeanblau"
        case .emeraldGreen: return "Smaragdgrün"
        case .graphite: return "Graphit / Monochrom"
        }
    }
    
    public var accentColor: Color {
        switch self {
        case .dynamicTemp, .calorOrange: return .orange
        case .oceanBlue: return .blue
        case .emeraldGreen: return .green
        case .graphite: return Color(.systemGray)
        }
    }
}

/// Sortier-Optionen für die Thermostat-Liste
public enum SortOption: String, Codable, CaseIterable {
    case custom = "custom"
    case nameAsc = "nameAsc"
    case nameDesc = "nameDesc"
    case room = "room"
    
    public var title: String {
        switch self {
        case .custom: return "Eigene Reihenfolge"
        case .nameAsc: return "Name (A ➔ Z)"
        case .nameDesc: return "Name (Z ➔ A)"
        case .room: return "Nach Räumen gruppiert"
        }
    }
}

/// Datenmodell für alle speicherbaren App- und Darstellungs-Einstellungen
public struct AppSettings: Codable, Equatable {
    public var dashboardLayout: DashboardLayout
    public var dialStyle: DialStyle
    public var themeColor: ThemeColor
    public var sortOption: SortOption
    public var customSortOrder: [String] // Array von Thermostat-UUIDs als String
    public var hapticFeedbackEnabled: Bool
    public var showQuickButtonsOnCard: Bool
    public var showValvePercentageOnCard: Bool
    public var showBatteryStatusOnCard: Bool
    public var groupDevicesByRoom: Bool
    
    public init(
        dashboardLayout: DashboardLayout = .cards,
        dialStyle: DialStyle = .circular,
        themeColor: ThemeColor = .dynamicTemp,
        sortOption: SortOption = .custom,
        customSortOrder: [String] = [],
        hapticFeedbackEnabled: Bool = true,
        showQuickButtonsOnCard: Bool = true,
        showValvePercentageOnCard: Bool = true,
        showBatteryStatusOnCard: Bool = true,
        groupDevicesByRoom: Bool = false
    ) {
        self.dashboardLayout = dashboardLayout
        self.dialStyle = dialStyle
        self.themeColor = themeColor
        self.sortOption = sortOption
        self.customSortOrder = customSortOrder
        self.hapticFeedbackEnabled = hapticFeedbackEnabled
        self.showQuickButtonsOnCard = showQuickButtonsOnCard
        self.showValvePercentageOnCard = showValvePercentageOnCard
        self.showBatteryStatusOnCard = showBatteryStatusOnCard
        self.groupDevicesByRoom = groupDevicesByRoom
    }
}

/// Zentraler Verwalter für Einstellungen mit automatischer Synchronisation (UserDefaults + iCloud KVS)
public final class AppSettingsManager: ObservableObject {
    public static let shared = AppSettingsManager()
    
    private let userDefaultsKey = "CalorControl_AppSettings_v1_2"
    private let iCloudKVSKey = "CalorControl_AppSettings_KVS"
    
    @Published public var settings: AppSettings {
        didSet {
            saveSettings()
        }
    }
    
    private init() {
        // 1. Aus lokalem Speicher laden
        if let data = UserDefaults.standard.data(forKey: userDefaultsKey),
           let loaded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            self.settings = loaded
        } else {
            self.settings = AppSettings()
        }
        
        // 2. Aus iCloud KVS aktualisieren (falls neuer vorhanden)
        syncFromICloudKVS()
        
        // 3. Auf externe KVS-Änderungen hören (z.B. vom iPad)
        NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: NSUbiquitousKeyValueStore.default,
            queue: .main
        ) { [weak self] _ in
            self?.syncFromICloudKVS()
        }
    }
    
    public func saveSettings() {
        if let encoded = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(encoded, forKey: userDefaultsKey)
            
            // In iCloud KVS synchronisieren
            let kvs = NSUbiquitousKeyValueStore.default
            kvs.set(encoded, forKey: iCloudKVSKey)
            kvs.synchronize()
        }
    }
    
    public func syncFromICloudKVS() {
        let kvs = NSUbiquitousKeyValueStore.default
        if let data = kvs.data(forKey: iCloudKVSKey),
           let fromCloud = try? JSONDecoder().decode(AppSettings.self, from: data) {
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                if fromCloud != self.settings {
                    self.settings = fromCloud
                }
            }
        }
    }
    
    /// Haptischer Klick bei Wertänderungen (z.B. 0.5°C)
    public func triggerHapticFeedback() {
        guard settings.hapticFeedbackEnabled else { return }
        DispatchQueue.main.async {
            #if canImport(UIKit)
            let generator = UIImpactFeedbackGenerator(style: .light)
            generator.prepare()
            generator.impactOccurred()
            #endif
        }
    }
}
