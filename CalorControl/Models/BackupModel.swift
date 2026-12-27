import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// Art des Quellgeräts für die Sicherung
public enum BackupDeviceType: String, Codable, CaseIterable {
    case iPhone = "iPhone"
    case iPad = "iPad"
    
    public var iconName: String {
        switch self {
        case .iPhone: return "iphone"
        case .iPad: return "ipad"
        }
    }
}

/// Umfang der Sicherung (Einzelgerät vs. alle Geräte)
public enum BackupScope: String, Codable {
    case singleDevice = "single"
    case allDevices = "all"
}

/// Einzelner gesicherter Thermostat-Datensatz
public struct ThermostatBackupItem: Codable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var customName: String?
    public var targetTemperature: Double
    public var valvePosition: Int
    public var isManual: Bool
    public var isBoost: Bool
    public var weeklySchedule: [DaySchedule]
    public var lastSyncedDate: Date?
    public var roomName: String?
    public var offsetTemperature: Double?
    public var windowOpenTemperature: Double?
    public var windowOpenDurationMinutes: Int?
    public var comfortTemperature: Double?
    public var ecoTemperature: Double?
    public var firmwareVersion: String?
    
    public var displayName: String {
        if let custom = customName, !custom.trimmingCharacters(in: .whitespaces).isEmpty {
            return custom
        }
        return name
    }
    
    public init(
        id: UUID,
        name: String,
        customName: String?,
        targetTemperature: Double = 20.0,
        valvePosition: Int = 0,
        isManual: Bool = true,
        isBoost: Bool = false,
        weeklySchedule: [DaySchedule] = DaySchedule.defaultWeek(),
        lastSyncedDate: Date? = nil,
        roomName: String? = nil,
        offsetTemperature: Double? = 0.0,
        windowOpenTemperature: Double? = 12.0,
        windowOpenDurationMinutes: Int? = 15,
        comfortTemperature: Double? = 21.0,
        ecoTemperature: Double? = 17.0,
        firmwareVersion: String? = nil
    ) {
        self.id = id
        self.name = name
        self.customName = customName
        self.targetTemperature = targetTemperature
        self.valvePosition = valvePosition
        self.isManual = isManual
        self.isBoost = isBoost
        self.weeklySchedule = weeklySchedule
        self.lastSyncedDate = lastSyncedDate
        self.roomName = roomName
        self.offsetTemperature = offsetTemperature
        self.windowOpenTemperature = windowOpenTemperature
        self.windowOpenDurationMinutes = windowOpenDurationMinutes
        self.comfortTemperature = comfortTemperature
        self.ecoTemperature = ecoTemperature
        self.firmwareVersion = firmwareVersion
    }
}

/// Vollständiges Sicherungspaket (Lokal und iCloud)
public struct AppBackup: Codable, Identifiable, Equatable {
    public var id: String // z.B. "iPhone_2026-10-25_16-45-12" oder "iPad_..."
    public var deviceType: BackupDeviceType
    public var deviceName: String
    public var createdAt: Date
    public var scope: BackupScope
    public var targetDeviceName: String?
    public var targetDeviceId: UUID?
    public var items: [ThermostatBackupItem]
    public var appSettings: AppSettings?
    public var customTemplates: [CustomScheduleTemplate]?
    public var heatingHistory: [HeatingHistoryEntry]?
    public var customScenes: [CustomHeatingScene]?
    public var plannedHolidays: [PlannedHoliday]?
    public var appVersion: String
    public var isStoredInICloud: Bool
    
    public var title: String {
        if scope == .allDevices {
            return "\(deviceType.rawValue) Komplettsicherung (\(items.count) \(items.count == 1 ? "Gerät" : "Geräte"))"
        } else {
            return "\(deviceType.rawValue) – \(targetDeviceName ?? "Einzelgerät")"
        }
    }
    
    public var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.locale = Locale(identifier: "de_DE")
        return formatter.string(from: createdAt)
    }
    
    public init(
        id: String,
        deviceType: BackupDeviceType,
        deviceName: String,
        createdAt: Date = Date(),
        scope: BackupScope,
        targetDeviceName: String? = nil,
        targetDeviceId: UUID? = nil,
        items: [ThermostatBackupItem],
        appSettings: AppSettings? = nil,
        customTemplates: [CustomScheduleTemplate]? = nil,
        heatingHistory: [HeatingHistoryEntry]? = nil,
        customScenes: [CustomHeatingScene]? = nil,
        plannedHolidays: [PlannedHoliday]? = nil,
        appVersion: String = AppVersion.fullString,
        isStoredInICloud: Bool = true
    ) {
        self.id = id
        self.deviceType = deviceType
        self.deviceName = deviceName
        self.createdAt = createdAt
        self.scope = scope
        self.targetDeviceName = targetDeviceName
        self.targetDeviceId = targetDeviceId
        self.items = items
        self.appSettings = appSettings
        self.customTemplates = customTemplates
        self.heatingHistory = heatingHistory
        self.customScenes = customScenes
        self.plannedHolidays = plannedHolidays
        self.appVersion = appVersion
        self.isStoredInICloud = isStoredInICloud
    }
}
