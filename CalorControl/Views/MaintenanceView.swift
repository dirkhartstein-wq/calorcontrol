import SwiftUI

/// Zentrale Wartungs-, Batterie- und Signalübersicht aller bekannten Thermostate
public struct MaintenanceView: View {
    @ObservedObject var manager: ThermostatManager
    @ObservedObject private var settingsManager = AppSettingsManager.shared
    @StateObject private var store = StoreManager.shared
    @Environment(\.presentationMode) var presentationMode
    
    public init(manager: ThermostatManager) {
        self.manager = manager
    }
    
    private var reachableCount: Int {
        manager.discoveredDevices.filter { $0.isRecentlySeen }.count
    }
    
    private var lowBatteryCount: Int {
        manager.discoveredDevices.filter { $0.isLowBattery == true }.count
    }
    
    private var lockedCount: Int {
        manager.discoveredDevices.filter { $0.isLocked == true }.count
    }
    
    public var body: some View {
        NavigationView {
            List {
                Section {
                    HStack(spacing: 12) {
                        summaryPill(title: "Erreichbar", value: "\(reachableCount)/\(manager.discoveredDevices.count)", color: .blue)
                        summaryPill(title: "Batterie schwach", value: "\(lowBatteryCount)", color: lowBatteryCount > 0 ? .red : .green)
                        summaryPill(title: "Gesperrt", value: "\(lockedCount)", color: lockedCount > 0 ? .blue : .secondary)
                    }
                    .padding(.vertical, 4)
                    
                    Button(action: {
                        let accessible = manager.discoveredDevices.filter {
                            store.canAccessDevice($0.id, in: manager.discoveredDevices)
                        }
                        manager.runScene(.syncAll, devices: accessible)
                    }) {
                        HStack {
                            Image(systemName: "arrow.triangle.2.circlepath")
                            Text(manager.isRunningScene ? manager.sceneProgressText : "Alle jetzt synchronisieren")
                                .fontWeight(.semibold)
                            Spacer()
                            if manager.isRunningScene {
                                ProgressView().scaleEffect(0.8)
                            }
                        }
                        .foregroundColor(.orange)
                    }
                    .disabled(manager.isRunningScene || manager.discoveredDevices.isEmpty)
                }
                
                Section(header: Text("Benachrichtigungen")) {
                    Toggle("Batterie-Warnung (iOS-Mitteilung)", isOn: $settingsManager.settings.lowBatteryNotificationsEnabled)
                        .onChange(of: settingsManager.settings.lowBatteryNotificationsEnabled) { enabled in
                            if enabled {
                                HeatingHistoryStore.shared.requestNotificationPermissionIfNeeded()
                            }
                        }
                }
                
                Section(header: Text("Geräteübersicht")) {
                    if manager.discoveredDevices.isEmpty {
                        Text("Noch keine Thermostate eingerichtet.")
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(manager.discoveredDevices) { dev in
                            deviceRow(dev)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Batterie & Signal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Fertig") {
                        presentationMode.wrappedValue.dismiss()
                    }
                    .font(.body.bold())
                }
            }
        }
        .navigationViewStyle(.stack)
    }
    
    private func summaryPill(title: String, value: String, color: Color) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.headline.bold())
                .foregroundColor(color)
            Text(LocalizedStringKey(title))
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(color.opacity(0.10))
        .cornerRadius(10)
    }
    
    private func deviceRow(_ dev: DiscoveredDevice) -> some View {
        let saved = manager.loadSavedState(for: dev.id)
        let isLow = dev.isLowBattery ?? saved?.isLowBattery ?? false
        let isLocked = dev.isLocked ?? saved?.isLocked ?? false
        let signalColor: Color = dev.isRecentlySeen ? (dev.isWeakSignal ? .orange : .green) : .secondary
        
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    if let room = dev.roomName, !room.isEmpty {
                        Text(room.uppercased())
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.secondary)
                    }
                    Text(dev.displayName)
                        .font(.subheadline.bold())
                }
                Spacer()
                if isLocked {
                    Label("Tastensperre", systemImage: "lock.fill")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.blue.opacity(0.14))
                        .foregroundColor(.blue)
                        .cornerRadius(6)
                }
                Label(isLow ? "Schwach" : "Gut", systemImage: isLow ? "battery.25" : "battery.100")
                    .font(.caption2.bold())
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background((isLow ? Color.red : Color.green).opacity(0.14))
                    .foregroundColor(isLow ? .red : .green)
                    .cornerRadius(6)
            }
            
            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    Image(systemName: dev.isRecentlySeen ? "antenna.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right.slash")
                    Text(dev.isRecentlySeen ? "\(dev.rssi) dBm" : "Kein Signal")
                }
                .font(.caption)
                .foregroundColor(signalColor)
                
                Spacer()
                
                Button(action: {
                    manager.identifyDevice(dev)
                }) {
                    HStack(spacing: 4) {
                        if manager.identifyingDeviceId == dev.id {
                            ProgressView().scaleEffect(0.7)
                        } else {
                            Image(systemName: "wave.3.right")
                        }
                        Text("Finden")
                    }
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.orange.opacity(0.14))
                    .foregroundColor(.orange)
                    .cornerRadius(6)
                }
                .buttonStyle(.borderless)
                .disabled(manager.identifyingDeviceId != nil || manager.isRunningScene)
                
                if let synced = saved?.lastSyncedDate ?? saved?.lastUpdated {
                    Text(synced, style: .relative)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(.vertical, 3)
    }
}
