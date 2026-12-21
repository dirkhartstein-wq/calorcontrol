import SwiftUI

/// Moderne Smart-Home Kachel für das Dashboard
public struct ThermostatCardView: View {
    @ObservedObject var manager: ThermostatManager
    let device: DiscoveredDevice
    let isLockedByPro: Bool
    var onSelect: () -> Void
    var onRename: () -> Void
    
    @ObservedObject private var settingsManager = AppSettingsManager.shared
    @Environment(\.editMode) private var editMode
    
    private var isConnected: Bool {
        manager.isConnected && manager.connectedPeripheral?.identifier == device.id
    }
    
    private var isConnecting: Bool {
        manager.isConnecting && manager.connectedPeripheral?.identifier == device.id
    }
    
    private var tempColor: Color {
        let theme = settingsManager.settings.themeColor
        if theme != .dynamicTemp {
            return theme.accentColor
        }
        let temp = device.lastTemperature ?? 20.0
        if temp <= 12.0 { return .teal }
        if temp < 19.0 { return .blue }
        if temp <= 22.5 { return .orange }
        return .red
    }
    
    public var body: some View {
        Button(action: {
            if editMode?.wrappedValue != .active {
                onSelect()
            }
        }) {
            VStack(alignment: .leading, spacing: 14) {
                // Obere Leiste: Raum & Status-Indikator
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            if let room = device.roomName, !room.isEmpty {
                                Text(room.uppercased())
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(.secondary)
                                    .tracking(0.8)
                            }
                            if manager.closestReachableDeviceId == device.id {
                                Text("★ Am nächsten")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(Color.green.opacity(0.16))
                                    .foregroundColor(.green)
                                    .cornerRadius(4)
                            }
                        }
                        
                        Text(device.displayName)
                            .font(.headline.weight(.semibold))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                    }
                    
                    Spacer()
                    
                    if editMode?.wrappedValue == .active {
                        Image(systemName: "line.3.horizontal")
                            .font(.title3.bold())
                            .foregroundColor(.secondary)
                            .padding(.trailing, 4)
                    } else {
                        // Verbindungs- & Signal-Pille
                        let isWeak = device.isWeakSignal
                        let pillColor: Color = isConnected ? .green : (isConnecting ? .orange : (isWeak ? .orange : (device.isRecentlySeen ? .blue : Color(.systemGray3))))
                        let pillText: String = isConnected ? "Online" : (isConnecting ? "Verbinde..." : (isWeak ? "Schwaches Signal" : (device.isRecentlySeen ? "Erreichbar" : (manager.isScanning ? "Suche..." : "Kein Signal"))))
                        HStack(spacing: 5) {
                            Circle()
                                .fill(pillColor)
                                .frame(width: 7, height: 7)
                            Text(LocalizedStringKey(pillText))
                                .font(.caption2.weight(.medium))
                                .foregroundColor(isConnected ? .green : (isConnecting || isWeak ? .orange : (device.isRecentlySeen ? .blue : .secondary)))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(isConnected ? Color.green.opacity(0.14) : ((isConnecting || isWeak) ? Color.orange.opacity(0.14) : (device.isRecentlySeen ? Color.blue.opacity(0.12) : Color(.tertiarySystemFill))))
                        .cornerRadius(8)
                    }
                }
                
                // Mittlerer Bereich: Große Temperatur & Quick-Wippe
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let temp = device.lastTemperature {
                            HStack(alignment: .firstTextBaseline, spacing: 2) {
                                Text(String(format: "%.1f", temp))
                                    .font(.system(size: 34, weight: .bold, design: .rounded))
                                    .foregroundColor(tempColor)
                                Text("°C")
                                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                                    .foregroundColor(tempColor.opacity(0.8))
                            }
                        } else {
                            Text("--.- °C")
                                .font(.system(size: 34, weight: .bold, design: .rounded))
                                .foregroundColor(.secondary)
                        }
                        
                        if let mode = device.modeDescription {
                            let modeColor: Color = (device.isHoliday == true) ? .purple : tempColor
                            Text(LocalizedStringKey(mode))
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(modeColor.opacity(0.15))
                                .foregroundColor(modeColor)
                                .cornerRadius(6)
                        }
                    }
                    
                    Spacer()
                    
                    // Quick-Action Temperatur-Wippe (– / +) direkt auf der Kachel!
                    if settingsManager.settings.showQuickButtonsOnCard && !isLockedByPro && editMode?.wrappedValue != .active {
                        HStack(spacing: 8) {
                            Button(action: {
                                manager.adjustTemperature(for: device.id, by: -0.5)
                            }) {
                                Image(systemName: "minus")
                                    .font(.subheadline.bold())
                                    .foregroundColor(.primary)
                                    .frame(width: 36, height: 36)
                                    .background(Color(.tertiarySystemFill))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.borderless)
                            
                            Button(action: {
                                manager.adjustTemperature(for: device.id, by: 0.5)
                            }) {
                                Image(systemName: "plus")
                                    .font(.subheadline.bold())
                                    .foregroundColor(.primary)
                                    .frame(width: 36, height: 36)
                                    .background(Color(.tertiarySystemFill))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
                
                Divider()
                    .opacity(0.5)
                
                // Untere Statuszeile: Ventilöffnung, Batterie, Aktionen
                HStack(spacing: 12) {
                    if settingsManager.settings.showValvePercentageOnCard {
                        HStack(spacing: 4) {
                            Image(systemName: (device.isBoost == true) ? "flame.fill" : "gauge.with.needle")
                                .font(.caption2)
                            Text("Ventil: \(device.effectiveValvePosition)%")
                                .font(.caption2.weight(.medium))
                        }
                        .foregroundColor((device.isBoost == true) ? .red : .secondary)
                    }
                    
                    if device.isLocked == true {
                        HStack(spacing: 3) {
                            Image(systemName: "lock.fill")
                                .font(.caption2)
                            Text("Tastensperre")
                                .font(.caption2.bold())
                        }
                        .foregroundColor(.blue)
                    }
                    
                    if settingsManager.settings.showBatteryStatusOnCard && (device.isLowBattery == true) {
                        HStack(spacing: 3) {
                            Image(systemName: "battery.25")
                                .font(.caption2)
                            Text("Batterie schwach")
                                .font(.caption2.bold())
                        }
                        .foregroundColor(.red)
                    }
                    
                    Spacer()
                    
                    // Schnell-Umbenennen Stift
                    Button(action: onRename) {
                        Image(systemName: "pencil")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .padding(6)
                            .background(Color(.tertiarySystemFill))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color(.secondarySystemBackground))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color.white.opacity(0.08), lineWidth: 1)
                    )
            )
            .shadow(color: Color.black.opacity(0.04), radius: 6, x: 0, y: 3)
        }
        .buttonStyle(.plain)
    }
}
