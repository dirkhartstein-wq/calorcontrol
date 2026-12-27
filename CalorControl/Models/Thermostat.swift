import Foundation
import CoreBluetooth

/// Einzelnes Zeitfenster im Heizprofil (z.B. bis 06:00 Uhr auf 17.0°C)
public struct ScheduleSlot: Identifiable, Codable, Equatable {
    public var id: UUID
    public var endHour: Int      // 0..24
    public var endMinute: Int    // 0..59 (typisch 0, 10, 20, 30, 40, 50)
    public var temperature: Double // 4.5..30.0
    
    public init(id: UUID = UUID(), endHour: Int, endMinute: Int = 0, temperature: Double) {
        self.id = id
        self.endHour = endHour
        self.endMinute = endMinute
        self.temperature = temperature
    }
    
    /// Kodiert den Endzeitpunkt im 10-Minuten-Raster für das eQ-3 Protokoll (0..144 = 24:00)
    public var timeValue: UInt8 {
        let val = (endHour * 6) + (endMinute / 10)
        return UInt8(min(144, max(0, val)))
    }
    
    /// Kodiert die Zieltemperatur in 0.5°C Schritten (Temp * 2)
    public var tempValue: UInt8 {
        return UInt8(round(max(4.5, min(30.0, temperature)) * 2.0))
    }
    
    public var formattedEndTime: String {
        String(format: "%02d:%02d", endHour, endMinute)
    }
}

/// Tagesprofil für einen Wochentag
public struct DaySchedule: Identifiable, Codable, Equatable {
    public var id: Int { dayIndex }
    public var dayIndex: Int // 0=Mo, 1=Di, 2=Mi, 3=Do, 4=Fr, 5=Sa, 6=So
    public var slots: [ScheduleSlot]
    
    public static let dayNames = ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]
    public static let dayShortNames = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
    
    public var dayName: String {
        guard dayIndex >= 0 && dayIndex < Self.dayNames.count else { return "Tag \(dayIndex)" }
        return Self.dayNames[dayIndex]
    }
    
    public var shortName: String {
        guard dayIndex >= 0 && dayIndex < Self.dayShortNames.count else { return "\(dayIndex)" }
        return Self.dayShortNames[dayIndex]
    }
    
    public static func defaultSchedule(for dayIndex: Int) -> DaySchedule {
        let isWeekend = (dayIndex == 5 || dayIndex == 6)
        let morningHour = isWeekend ? 8 : 6
        return DaySchedule(
            dayIndex: dayIndex,
            slots: [
                ScheduleSlot(endHour: morningHour, endMinute: 0, temperature: 17.0),
                ScheduleSlot(endHour: 22, endMinute: 0, temperature: 21.0),
                ScheduleSlot(endHour: 24, endMinute: 0, temperature: 17.0)
            ]
        )
    }
    
    public static func defaultWeek() -> [DaySchedule] {
        (0..<7).map { defaultSchedule(for: $0) }
    }
    
    /// Prüft, ob die Zeitfenster eines Tages noch exakt der ungeladenen Standard-Vorlage entsprechen
    public static func isFactoryDefault(_ slots: [ScheduleSlot], for dayIndex: Int) -> Bool {
        let def = defaultSchedule(for: dayIndex).slots
        guard slots.count == def.count else { return false }
        for (a, b) in zip(slots, def) {
            if a.endHour != b.endHour || a.endMinute != b.endMinute || abs(a.temperature - b.temperature) > 0.01 {
                return false
            }
        }
        return true
    }
}

/// Modelliert den aktuellen Zustand eines eQ-3 / Eqiva CC-RT-BLE Thermostats
public struct Thermostat: Identifiable, Codable, Equatable {
    public let id: UUID
    public var name: String
    public var customName: String?
    public var rssi: Int
    
    // Steuerbare Parameter
    public var targetTemperature: Double
    public var valvePosition: Int // 0 bis 100%
    
    // Betriebsmodi & Status-Flags
    public var isManual: Bool
    public var isBoost: Bool
    public var isHoliday: Bool
    public var isLowBattery: Bool
    public var isWindowOpen: Bool
    public var isLocked: Bool
    public var isDst: Bool // Sommerzeit
    
    // Hardware-Feineinstellungen & Raumzuordnung (Version 1.2)
    public var roomName: String?
    public var offsetTemperature: Double = 0.0 // -3.5°C .. +3.5°C
    public var windowOpenTemperature: Double = 12.0 // 5.0°C .. 30.0°C
    public var windowOpenDurationMinutes: Int = 15 // 5 .. 60 Min.
    public var comfortTemperature: Double = 21.0 // Sonne ☀️
    public var ecoTemperature: Double = 17.0 // Mond 🌙
    public var firmwareVersion: String?
    
    public var lastUpdated: Date?
    public var lastSyncedDate: Date?
    public var holidayEndDate: Date? = nil
    public var weeklySchedule: [DaySchedule]
    public var syncedScheduleDays: Set<Int> = []
    
    /// Ermittelt Sommerzeit vs. Winterzeit anhand der Zeitzone des Thermostats
    public var isSummerTime: Bool {
        TimeZone.current.isDaylightSavingTime(for: lastSyncedDate ?? Date())
    }
    
    public var displayName: String {
        if let custom = customName, !custom.trimmingCharacters(in: .whitespaces).isEmpty {
            return custom
        }
        return name
    }
    
    /// Gibt den tatsächlichen Ventilöffnungsgrad zurück (im Boost immer mindestens 80%)
    public var effectiveValvePosition: Int {
        if isBoost {
            return valvePosition > 0 ? valvePosition : 80
        }
        return valvePosition
    }
    
    /// Berechnet die laut Wochenprogramm aktuell erwartete Temperatur für ein Datum
    public func scheduledTemperature(at date: Date = Date()) -> Double? {
        let cal = Calendar.current
        let weekday = cal.component(.weekday, from: date)
        let uiDayIndex = (weekday + 5) % 7 // 0=Mo .. 6=So
        guard let daySchedule = weeklySchedule.first(where: { $0.dayIndex == uiDayIndex }),
              !daySchedule.slots.isEmpty else {
            return nil
        }
        let hour = cal.component(.hour, from: date)
        let minute = cal.component(.minute, from: date)
        let currentMinutes = hour * 60 + minute
        
        for slot in daySchedule.slots {
            let slotEndMinutes = slot.endHour * 60 + slot.endMinute
            if currentMinutes < slotEndMinutes {
                return slot.temperature
            }
        }
        return daySchedule.slots.last?.temperature
    }
    
    /// Gibt immer die zuletzt online vom Thermostat gemeldete (oder gesetzte) Solltemperatur zurück
    public var currentEffectiveTemperature: Double {
        return targetTemperature
    }
    
    /// Überträgt bereits vom Thermostat geladene Tagesprofile auf noch ungeladene Standard-Tage,
    /// damit offline niemals die Werks-Standardwerte (17°/21°/17°) statt des letzten Online-Profils erscheinen.
    public mutating func propagateSyncedSchedulesToDefaultDays() {
        // Erkenne Tage, die bereits echte Daten vom Thermostat haben (nicht mehr Factory-Default)
        for day in weeklySchedule {
            if !DaySchedule.isFactoryDefault(day.slots, for: day.dayIndex) {
                syncedScheduleDays.insert(day.dayIndex)
            }
        }
        guard !syncedScheduleDays.isEmpty else { return }
        
        let syncedWeekdaySlots = weeklySchedule.first(where: { $0.dayIndex < 5 && syncedScheduleDays.contains($0.dayIndex) })?.slots
        let syncedWeekendSlots = weeklySchedule.first(where: { $0.dayIndex >= 5 && syncedScheduleDays.contains($0.dayIndex) })?.slots
        let anySyncedSlots = syncedWeekdaySlots ?? syncedWeekendSlots
        
        for idx in weeklySchedule.indices {
            let d = weeklySchedule[idx].dayIndex
            if !syncedScheduleDays.contains(d) && DaySchedule.isFactoryDefault(weeklySchedule[idx].slots, for: d) {
                if d < 5, let slots = syncedWeekdaySlots ?? anySyncedSlots {
                    weeklySchedule[idx].slots = slots
                } else if d >= 5, let slots = syncedWeekendSlots ?? anySyncedSlots {
                    weeklySchedule[idx].slots = slots
                }
            }
        }
    }
    
    public init(
        id: UUID,
        name: String = "eQ-3 Thermostat",
        customName: String? = nil,
        rssi: Int = -70,
        targetTemperature: Double = 20.0,
        valvePosition: Int = 0,
        isManual: Bool = true,
        isBoost: Bool = false,
        isHoliday: Bool = false,
        isLowBattery: Bool = false,
        isWindowOpen: Bool = false,
        isLocked: Bool = false,
        isDst: Bool = false,
        roomName: String? = nil,
        offsetTemperature: Double = 0.0,
        windowOpenTemperature: Double = 12.0,
        windowOpenDurationMinutes: Int = 15,
        comfortTemperature: Double = 21.0,
        ecoTemperature: Double = 17.0,
        firmwareVersion: String? = nil,
        lastUpdated: Date? = nil,
        lastSyncedDate: Date? = nil,
        holidayEndDate: Date? = nil,
        weeklySchedule: [DaySchedule] = DaySchedule.defaultWeek(),
        syncedScheduleDays: Set<Int> = []
    ) {
        self.id = id
        self.name = name
        self.customName = customName
        self.rssi = rssi
        self.targetTemperature = targetTemperature
        self.valvePosition = valvePosition
        self.isManual = isManual
        self.isBoost = isBoost
        self.isHoliday = isHoliday
        self.isLowBattery = isLowBattery
        self.isWindowOpen = isWindowOpen
        self.isLocked = isLocked
        self.isDst = isDst
        self.roomName = roomName
        self.offsetTemperature = offsetTemperature
        self.windowOpenTemperature = windowOpenTemperature
        self.windowOpenDurationMinutes = windowOpenDurationMinutes
        self.comfortTemperature = comfortTemperature
        self.ecoTemperature = ecoTemperature
        self.firmwareVersion = firmwareVersion
        self.lastUpdated = lastUpdated
        self.lastSyncedDate = lastSyncedDate
        self.holidayEndDate = holidayEndDate
        self.weeklySchedule = weeklySchedule
        self.syncedScheduleDays = syncedScheduleDays
        self.propagateSyncedSchedulesToDefaultDays()
    }
    
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        customName = try container.decodeIfPresent(String.self, forKey: .customName)
        rssi = try container.decodeIfPresent(Int.self, forKey: .rssi) ?? -70
        targetTemperature = try container.decode(Double.self, forKey: .targetTemperature)
        valvePosition = try container.decode(Int.self, forKey: .valvePosition)
        isManual = try container.decode(Bool.self, forKey: .isManual)
        isBoost = try container.decode(Bool.self, forKey: .isBoost)
        isHoliday = try container.decode(Bool.self, forKey: .isHoliday)
        isLowBattery = try container.decode(Bool.self, forKey: .isLowBattery)
        isWindowOpen = try container.decode(Bool.self, forKey: .isWindowOpen)
        isLocked = try container.decode(Bool.self, forKey: .isLocked)
        isDst = try container.decode(Bool.self, forKey: .isDst)
        roomName = try container.decodeIfPresent(String.self, forKey: .roomName)
        offsetTemperature = try container.decodeIfPresent(Double.self, forKey: .offsetTemperature) ?? 0.0
        windowOpenTemperature = try container.decodeIfPresent(Double.self, forKey: .windowOpenTemperature) ?? 12.0
        windowOpenDurationMinutes = try container.decodeIfPresent(Int.self, forKey: .windowOpenDurationMinutes) ?? 15
        comfortTemperature = try container.decodeIfPresent(Double.self, forKey: .comfortTemperature) ?? 21.0
        ecoTemperature = try container.decodeIfPresent(Double.self, forKey: .ecoTemperature) ?? 17.0
        firmwareVersion = try container.decodeIfPresent(String.self, forKey: .firmwareVersion)
        lastUpdated = try container.decodeIfPresent(Date.self, forKey: .lastUpdated)
        lastSyncedDate = try container.decodeIfPresent(Date.self, forKey: .lastSyncedDate)
        holidayEndDate = try container.decodeIfPresent(Date.self, forKey: .holidayEndDate)
        weeklySchedule = try container.decodeIfPresent([DaySchedule].self, forKey: .weeklySchedule) ?? DaySchedule.defaultWeek()
        syncedScheduleDays = try container.decodeIfPresent(Set<Int>.self, forKey: .syncedScheduleDays) ?? []
        propagateSyncedSchedulesToDefaultDays()
    }
}

/// Eigene gespeicherte 7-Tage-Heizplan-Vorlage
public struct CustomScheduleTemplate: Identifiable, Codable, Equatable {
    public var id: UUID
    public var name: String
    public var days: [DaySchedule]
    public var createdAt: Date
    
    public init(id: UUID = UUID(), name: String, days: [DaySchedule], createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.days = days
        self.createdAt = createdAt
    }
}

/// Einzelner Messpunkt für den Heizaktivitäts- & Ventil-Verlauf
public struct HeatingHistoryEntry: Identifiable, Codable, Equatable {
    public var id: UUID
    public var timestamp: Date
    public var deviceId: UUID
    public var deviceName: String
    public var roomName: String?
    public var targetTemperature: Double
    public var valvePosition: Int
    public var modeLabel: String
    public var isBoost: Bool
    public var isHoliday: Bool
    
    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        deviceId: UUID,
        deviceName: String,
        roomName: String? = nil,
        targetTemperature: Double,
        valvePosition: Int,
        modeLabel: String,
        isBoost: Bool = false,
        isHoliday: Bool = false
    ) {
        self.id = id
        self.timestamp = timestamp
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.roomName = roomName
        self.targetTemperature = targetTemperature
        self.valvePosition = valvePosition
        self.modeLabel = modeLabel
        self.isBoost = isBoost
        self.isHoliday = isHoliday
    }
}

/// Aktionsart für eine Raumregel innerhalb einer eigenen Heizszene
public enum CustomSceneActionType: String, Codable, CaseIterable, Identifiable {
    case setTemperature
    case eco
    case auto
    case comfort
    case boost
    case off
    
    public var id: String { rawValue }
    
    public var title: String {
        switch self {
        case .setTemperature: return "Feste Temperatur"
        case .eco: return "Eco"
        case .auto: return "Auto"
        case .comfort: return "Komfort"
        case .boost: return "Boost (80%)"
        case .off: return "Aus (4,5 °C)"
        }
    }
    
    public var iconName: String {
        switch self {
        case .setTemperature: return "thermometer.medium"
        case .eco: return "leaf.fill"
        case .auto: return "calendar"
        case .comfort: return "sun.max.fill"
        case .boost: return "flame.fill"
        case .off: return "snowflake"
        }
    }
}

/// Einzelne Raumregel innerhalb einer eigenen Heizszene
public struct CustomSceneRoomRule: Identifiable, Codable, Equatable {
    public var id: UUID
    public var deviceId: UUID
    public var actionType: CustomSceneActionType
    public var temperature: Double
    
    public init(
        id: UUID = UUID(),
        deviceId: UUID,
        actionType: CustomSceneActionType = .setTemperature,
        temperature: Double = 20.0
    ) {
        self.id = id
        self.deviceId = deviceId
        self.actionType = actionType
        self.temperature = temperature
    }
}

/// Selbst definierte Sammel-Szene für ausgewählte Räume
public struct CustomHeatingScene: Identifiable, Codable, Equatable {
    public var id: UUID
    public var name: String
    public var iconName: String
    public var colorName: String
    public var rules: [CustomSceneRoomRule]
    public var createdAt: Date
    
    public init(
        id: UUID = UUID(),
        name: String,
        iconName: String = "sparkles",
        colorName: String = "orange",
        rules: [CustomSceneRoomRule],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.colorName = colorName
        self.rules = rules
        self.createdAt = createdAt
    }
}

/// Vorgemerkter Urlaub mit optionaler lokaler Start-Erinnerung
public struct PlannedHoliday: Identifiable, Codable, Equatable {
    public var id: UUID
    public var title: String
    public var startDate: Date
    public var endDate: Date
    public var temperature: Double
    public var deviceIds: [UUID]
    public var reminderScheduled: Bool
    public var createdAt: Date
    
    public init(
        id: UUID = UUID(),
        title: String,
        startDate: Date,
        endDate: Date,
        temperature: Double = 16.0,
        deviceIds: [UUID] = [],
        reminderScheduled: Bool = true,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.temperature = temperature
        self.deviceIds = deviceIds
        self.reminderScheduled = reminderScheduled
        self.createdAt = createdAt
    }
}

/// Kompakter Snapshot für Homescreen- & Sperrbildschirm-Widgets über die gemeinsame App Group
public struct WidgetThermostatSnapshot: Identifiable, Codable, Equatable {
    public let id: UUID
    public var name: String
    public var temperature: Double
    public var valvePosition: Int
    public var modeLabel: String
    public var isBoost: Bool
    public var isHoliday: Bool
    public var isLowBattery: Bool
    public var isLocked: Bool
    public var lastUpdated: Date?
    
    public init(
        id: UUID,
        name: String,
        temperature: Double,
        valvePosition: Int,
        modeLabel: String,
        isBoost: Bool = false,
        isHoliday: Bool = false,
        isLowBattery: Bool = false,
        isLocked: Bool = false,
        lastUpdated: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.temperature = temperature
        self.valvePosition = valvePosition
        self.modeLabel = modeLabel
        self.isBoost = isBoost
        self.isHoliday = isHoliday
        self.isLowBattery = isLowBattery
        self.isLocked = isLocked
        self.lastUpdated = lastUpdated
    }
    
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        temperature = try c.decode(Double.self, forKey: .temperature)
        valvePosition = try c.decode(Int.self, forKey: .valvePosition)
        modeLabel = try c.decode(String.self, forKey: .modeLabel)
        isBoost = try c.decodeIfPresent(Bool.self, forKey: .isBoost) ?? false
        isHoliday = try c.decodeIfPresent(Bool.self, forKey: .isHoliday) ?? false
        isLowBattery = try c.decodeIfPresent(Bool.self, forKey: .isLowBattery) ?? false
        isLocked = try c.decodeIfPresent(Bool.self, forKey: .isLocked) ?? false
        lastUpdated = try c.decodeIfPresent(Date.self, forKey: .lastUpdated)
    }
}

public enum WidgetSnapshotStore {
    public static let appGroupId = "group.de.smart.CalorControl"
    public static let storageKey = "CalorControl_WidgetSnapshots_v1"
    
    public static func save(_ snapshots: [WidgetThermostatSnapshot]) {
        guard let defaults = UserDefaults(suiteName: appGroupId),
              let data = try? JSONEncoder().encode(snapshots) else { return }
        defaults.set(data, forKey: storageKey)
    }
    
    public static func load() -> [WidgetThermostatSnapshot] {
        guard let defaults = UserDefaults(suiteName: appGroupId),
              let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([WidgetThermostatSnapshot].self, from: data) else {
            return []
        }
        return decoded
    }
}
