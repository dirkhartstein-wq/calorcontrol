import SwiftUI
import CoreBluetooth

public struct ContentView: View {
    @StateObject private var manager = ThermostatManager()
    @StateObject private var store = StoreManager.shared
    @ObservedObject private var settingsManager = AppSettingsManager.shared
    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    
    @State private var showingDetail = false
    @State private var renamingDevice: DiscoveredDevice? = nil
    @State private var renameInput: String = ""
    @State private var deviceToDelete: DiscoveredDevice? = nil
    @State private var showLogSheet = false
    @State private var showBackupSheet = false
    @State private var showSettingsSheet = false
    @State private var showSupportedDevicesSheet = false
    @State private var showProUpgradeSheet = false
    @State private var showSupportMailSheet = false
    @State private var columnVisibility: NavigationSplitViewVisibility = .automatic
    @State private var editMode: EditMode = .inactive
    
    // Erststart-Prüfung auf iCloud-Sicherung
    @State private var initialCloudBackup: AppBackup? = nil
    @State private var showInitialCloudBackupAlert = false
    
    public init() {}
    
    public var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                // iPad / Großes Display: NavigationSplitView
                NavigationSplitView(columnVisibility: $columnVisibility) {
                    VStack(spacing: 0) {
                        statusBanner
                        scanAndDeviceList
                    }
                    .navigationTitle("CalorControl")
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            HStack(spacing: 12) {
                                if manager.isScanning {
                                    ProgressView().scaleEffect(0.85)
                                }
                                
                                Menu {
                                    if manager.isScanning {
                                        Button("Suchlauf stoppen") { manager.stopScan() }
                                    } else {
                                        Button("Nach Thermostaten suchen") { manager.startScan() }
                                    }
                                    Divider()
                                    Button(action: {
                                        settingsManager.settings.dashboardLayout = (settingsManager.settings.dashboardLayout == .cards ? .list : .cards)
                                        settingsManager.saveSettings()
                                    }) {
                                        Label(
                                            settingsManager.settings.dashboardLayout == .cards ? "Zu kompakter Liste wechseln" : "Zu Kacheln wechseln",
                                            systemImage: settingsManager.settings.dashboardLayout == .cards ? "list.bullet" : "square.grid.2x2"
                                        )
                                    }
                                    Button(action: { showSettingsSheet = true }) {
                                        Label("Einstellungen & Design", systemImage: "gearshape")
                                    }
                                    Button(action: { showBackupSheet = true }) {
                                        Label("Sicherungen & Synchronisation", systemImage: "arrow.triangle.2.circlepath.icloud")
                                    }
                                    Button(action: { showLogSheet = true }) {
                                        Label("Diagnoselog", systemImage: "text.alignleft")
                                    }
                                } label: {
                                    Image(systemName: "ellipsis.circle")
                                        .font(.body)
                                }
                            }
                        }
                    }
                } detail: {
                    if manager.thermostat != nil {
                        ThermostatDetailView(manager: manager)
                    } else {
                        iPadPlaceholderView
                    }
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                // iPhone: Bewährte kompakte Stack-Navigation
                NavigationView {
                    VStack(spacing: 0) {
                        statusBanner
                        scanAndDeviceList
                    }
                    .navigationTitle("CalorControl")
                    .background(
                        NavigationLink(
                            destination: ThermostatDetailView(manager: manager),
                            isActive: $showingDetail
                        ) {
                            EmptyView()
                        }
                        .hidden()
                    )
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) {
                            Menu {
                                Button(action: { showSettingsSheet = true }) {
                                    Label("Design & Einstellungen", systemImage: "gearshape")
                                }
                                Button(action: { showBackupSheet = true }) {
                                    Label("Sicherungen & iCloud", systemImage: "arrow.triangle.2.circlepath.icloud")
                                }
                                Button(action: { showLogSheet = true }) {
                                    Label("Diagnoselog", systemImage: "text.alignleft")
                                }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                            }
                        }
                        ToolbarItemGroup(placement: .navigationBarTrailing) {
                            Button(action: {
                                settingsManager.settings.dashboardLayout = (settingsManager.settings.dashboardLayout == .cards ? .list : .cards)
                                settingsManager.saveSettings()
                            }) {
                                Image(systemName: settingsManager.settings.dashboardLayout == .cards ? "list.bullet" : "square.grid.2x2")
                            }
                            if manager.isScanning {
                                ProgressView().scaleEffect(0.9)
                            } else {
                                Button("Suchen") { manager.startScan() }
                            }
                        }
                    }
                }
                .navigationViewStyle(.stack)
            }
        }
        .sheet(isPresented: $showLogSheet) {
            LogView()
        }
        .sheet(isPresented: $showBackupSheet) {
            BackupView(manager: manager)
        }
        .sheet(isPresented: $showSettingsSheet) {
            AppSettingsView()
        }
        .sheet(isPresented: $showSupportedDevicesSheet) {
            SupportedDevicesView()
        }
        .sheet(isPresented: $showProUpgradeSheet) {
            ProUpgradeView()
        }
        #if canImport(MessageUI) && canImport(UIKit)
        .sheet(isPresented: $showSupportMailSheet) {
            SupportMailComposerView()
        }
        #endif
        .alert("Thermostat umbenennen", isPresented: Binding(
            get: { renamingDevice != nil },
            set: { if !$0 { renamingDevice = nil } }
        )) {
            TextField("z.B. Wohnzimmer, Küche...", text: $renameInput)
            Button("Abbrechen", role: .cancel) {
                renamingDevice = nil
            }
            Button("Speichern") {
                if let dev = renamingDevice {
                    manager.renameThermostat(id: dev.id, newName: renameInput)
                }
                renamingDevice = nil
            }
        } message: {
            Text("Gib dem Thermostat einen eindeutigen Raum- oder Gerätenamen:")
        }
        .alert("Thermostat löschen", isPresented: Binding(
            get: { deviceToDelete != nil },
            set: { if !$0 { deviceToDelete = nil } }
        )) {
            Button("Abbrechen", role: .cancel) {
                deviceToDelete = nil
            }
            Button("Löschen", role: .destructive) {
                if let dev = deviceToDelete {
                    manager.deleteDevice(id: dev.id)
                }
                deviceToDelete = nil
            }
        } message: {
            Text("Möchtest du '\(deviceToDelete?.displayName ?? "dieses Thermostat")' wirklich aus der App löschen?")
        }
        .alert("iCloud-Sicherung gefunden", isPresented: $showInitialCloudBackupAlert) {
            Button("Vorhandene löschen & einspielen", role: .destructive) {
                if let b = initialCloudBackup {
                    manager.restoreFromBackup(b, clearExisting: true)
                }
                BackupManager.shared.markInitialSetupCompleted()
                initialCloudBackup = nil
            }
            Button("Als neues Gerät einrichten", role: .cancel) {
                BackupManager.shared.markInitialSetupCompleted()
                initialCloudBackup = nil
            }
        } message: {
            if let b = initialCloudBackup {
                Text("Es wurde eine Sicherung (\(b.title) vom \(b.formattedDate)) gefunden. Möchtest du diese Konfiguration jetzt auf diesem \(BackupManager.shared.currentDeviceType.rawValue) übernehmen?\n\nHinweis: Vorhandene Einträge werden dabei gelöscht.")
            } else {
                Text("Möchtest du die Konfiguration aus der Sicherung übernehmen?")
            }
        }
        .onAppear {
            if manager.bluetoothState == .poweredOn && !manager.isConnected {
                manager.startScan()
            }
            
            // Erststart-Prüfung auf iCloud-Sicherung (z.B. beim ersten Start der iPad-App)
            if BackupManager.shared.isFirstLaunch {
                if let cloudBackup = BackupManager.shared.checkForICloudBackupOnFirstLaunch() {
                    initialCloudBackup = cloudBackup
                    showInitialCloudBackupAlert = true
                } else {
                    BackupManager.shared.markInitialSetupCompleted()
                }
            }
        }
    }
    
    // MARK: - Banner
    
    private var statusBanner: some View {
        HStack {
            Image(systemName: "sparkle.magnifyingglass")
                .foregroundColor(.blue)
            
            Text(manager.statusMessage)
                .font(.footnote)
                .foregroundColor(.secondary)
                .lineLimit(1)
            
            Spacer()
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color(.systemGroupedBackground))
    }
    
    // MARK: - iPad Platzhalter wenn kein Gerät gewählt
    
    private var iPadPlaceholderView: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(Color.orange.opacity(0.12))
                    .frame(width: 100, height: 100)
                Image(systemName: "radiowaves.right")
                    .font(.system(size: 44))
                    .foregroundColor(.orange)
            }
            
            Text("Thermostat auswählen")
                .font(.title2.bold())
            
            Text("Wähle ein Thermostat in der linken Leiste aus, um den aktuellen Status, die Solltemperatur und das Wochenprogramm direkt auf einer Seite zu sehen.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 400)
            
            HStack(spacing: 12) {
                Button(action: {
                    manager.startScan()
                }) {
                    Label("Suchlauf starten", systemImage: "arrow.clockwise")
                        .font(.subheadline.bold())
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                
                Button(action: {
                    showBackupSheet = true
                }) {
                    Label("Sicherungen & iCloud", systemImage: "arrow.triangle.2.circlepath.icloud")
                        .font(.subheadline.bold())
                }
                .buttonStyle(.bordered)
            }
            .padding(.top, 12)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }
    
    // MARK: - Scan- und Geräteliste
    
    private var scanAndDeviceList: some View {
        List {
            // Live Pairing Card wenn ein Thermostat auf PAIR geschaltet wurde
            if let candidate = manager.pairingDetectedThermostat, !manager.isConnected {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle()
                                    .fill(Color.orange.opacity(0.2))
                                    .frame(width: 44, height: 44)
                                Image(systemName: "radiowaves.left.and.right")
                                    .foregroundColor(.orange)
                                    .font(.title3)
                            }
                            
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Thermostat im Anlernmodus!")
                                    .font(.headline)
                                    .foregroundColor(.primary)
                                Text("\(candidate.displayName) • Signal: \(candidate.rssi) dBm")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }
                            
                            Spacer()
                        }
                        
                        HStack {
                            Text("Stellrad wurde gedrückt. Jetzt mit diesem Thermostat verbinden:")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            
                            Spacer()
                            
                            if manager.isConnecting && manager.connectedPeripheral?.identifier == candidate.id {
                                ProgressView()
                            } else {
                                Button("Koppeln") {
                                    let isAlreadyFirst = manager.discoveredDevices.first?.id == candidate.id
                                    if !store.isProUnlocked && manager.discoveredDevices.count >= StoreManager.freeDeviceLimit && !isAlreadyFirst {
                                        showProUpgradeSheet = true
                                    } else {
                                        manager.selectAndConnect(to: candidate)
                                        showingDetail = true
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.orange)
                                .font(.subheadline.bold())
                            }
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Label("Aktives Anlernen", systemImage: "sparkles")
                        .foregroundColor(.orange)
                }
            }
            
            Section {
                if manager.discoveredDevices.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(manager.isScanning ? "Suche nach eQ-3 Thermostaten..." : "Keine Thermostate eingerichtet")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        
                        if !manager.isScanning {
                            Button("Suchlauf starten") {
                                manager.startScan()
                            }
                            .font(.subheadline)
                            .padding(.top, 4)
                        }
                    }
                    .padding(.vertical, 12)
                } else if settingsManager.settings.dashboardLayout == .cards {
                    ForEach(manager.discoveredDevices) { device in
                        let index = manager.discoveredDevices.firstIndex(where: { $0.id == device.id }) ?? 0
                        let isLockedByPro = !store.isProUnlocked && index >= StoreManager.freeDeviceLimit
                        ThermostatCardView(
                            manager: manager,
                            device: device,
                            isLockedByPro: isLockedByPro,
                            onSelect: {
                                if editMode != .active {
                                    if isLockedByPro {
                                        showProUpgradeSheet = true
                                    } else {
                                        manager.selectAndConnect(to: device)
                                        showingDetail = true
                                    }
                                }
                            },
                            onRename: {
                                if isLockedByPro {
                                    showProUpgradeSheet = true
                                } else {
                                    renameInput = device.customName ?? ""
                                    renamingDevice = device
                                }
                            }
                        )
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        .listRowBackground(Color.clear)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                deviceToDelete = device
                            } label: {
                                Label("Löschen", systemImage: "trash")
                            }
                        }
                    }
                    .onDelete { indexSet in
                        for idx in indexSet {
                            deviceToDelete = manager.discoveredDevices[idx]
                        }
                    }
                    .onMove { indices, newOffset in
                        moveDevices(from: indices, to: newOffset)
                    }
                } else {
                    ForEach(manager.discoveredDevices) { device in
                        let index = manager.discoveredDevices.firstIndex(where: { $0.id == device.id }) ?? 0
                        let isSelected = (manager.thermostat?.id == device.id)
                        let isDeviceConnected = manager.isConnected && manager.connectedPeripheral?.identifier == device.id
                        let isDeviceConnecting = manager.isConnecting && manager.connectedPeripheral?.identifier == device.id
                        let isLockedByPro = !store.isProUnlocked && index >= StoreManager.freeDeviceLimit
                        HStack {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 6) {
                                    Text(device.displayName)
                                        .font(.headline)
                                        .foregroundColor(isSelected && horizontalSizeClass == .regular ? .orange : .primary)
                                    
                                    Button(action: {
                                        if isLockedByPro {
                                            showProUpgradeSheet = true
                                        } else {
                                            renameInput = device.customName ?? ""
                                            renamingDevice = device
                                        }
                                    }) {
                                        Image(systemName: "pencil")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                            .padding(4)
                                    }
                                    .buttonStyle(.borderless)
                                    
                                    if isLockedByPro {
                                        HStack(spacing: 3) {
                                            Image(systemName: "lock.fill")
                                                .font(.system(size: 9))
                                            Text("PRO")
                                                .font(.caption2.bold())
                                        }
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.orange.opacity(0.18))
                                        .foregroundColor(.orange)
                                        .cornerRadius(6)
                                    } else {
                                        // Online / Erreichbar / Kein Signal Status pro Gerät
                                        let isReachable = device.isRecentlySeen
                                        let pillColor: Color = isDeviceConnected ? .green : (isDeviceConnecting ? .orange : (isReachable ? .blue : Color(.systemGray3)))
                                        let pillText: String = isDeviceConnected ? "Online" : (isDeviceConnecting ? "Verbinde..." : (isReachable ? "Erreichbar" : (manager.isScanning ? "Suche..." : "Kein Signal")))
                                        let pillBg: Color = isDeviceConnected ? Color.green.opacity(0.14) : (isDeviceConnecting ? Color.orange.opacity(0.14) : (isReachable ? Color.blue.opacity(0.12) : Color(.tertiarySystemFill)))
                                        HStack(spacing: 4) {
                                            Circle()
                                                .fill(pillColor)
                                                .frame(width: 7, height: 7)
                                            Text(pillText)
                                                .font(.caption2.weight(.semibold))
                                        }
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(pillBg)
                                        .foregroundColor(isDeviceConnected ? .green : (isDeviceConnecting ? .orange : (isReachable ? .blue : .secondary)))
                                        .cornerRadius(6)
                                    }
                                    
                                    if device.isPairingCandidate {
                                        Text("PAIRING")
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.orange.opacity(0.18))
                                            .foregroundColor(.orange)
                                            .cornerRadius(6)
                                    }
                                }
                                
                                HStack(spacing: 8) {
                                    if let temp = device.lastTemperature {
                                        Text(String(format: "%.1f°C", temp))
                                            .font(.subheadline.bold())
                                            .foregroundColor(.orange)
                                    }
                                    
                                    if let mode = device.modeDescription {
                                        Text(mode)
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2.5)
                                            .background(modeBackgroundColor(for: mode))
                                            .foregroundColor(modeForegroundColor(for: mode))
                                            .cornerRadius(6)
                                    }
                                    
                                    // Ventilinformation DAUERHAFT anzeigen (im Boost 80%)
                                    HStack(spacing: 3) {
                                        if device.isBoost == true {
                                            Image(systemName: "flame.fill")
                                                .font(.caption2)
                                        }
                                        Text("Ventil: \(device.effectiveValvePosition)%")
                                            .font(.caption2.weight(device.isBoost == true ? .bold : .regular))
                                    }
                                    .foregroundColor(device.isBoost == true ? .red : .secondary)
                                    
                                    if device.isLowBattery == true {
                                        Label("Batterie", systemImage: "battery.25")
                                            .font(.caption2.bold())
                                            .foregroundColor(.red)
                                    }
                                }
                            }
                            .opacity(isLockedByPro ? 0.65 : 1.0)
                            
                            Spacer()
                            
                            if isLockedByPro {
                                Image(systemName: "lock.circle.fill")
                                    .font(.title3)
                                    .foregroundColor(.orange)
                            } else if manager.isConnecting && manager.connectedPeripheral?.identifier == device.id {
                                ProgressView()
                                    .scaleEffect(0.85)
                            } else {
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundColor(Color(.tertiaryLabel))
                            }
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if editMode != .active {
                                if isLockedByPro {
                                    showProUpgradeSheet = true
                                } else {
                                    manager.selectAndConnect(to: device)
                                    showingDetail = true
                                }
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                deviceToDelete = device
                            } label: {
                                Label("Löschen", systemImage: "trash")
                            }
                        }
                    }
                    .onDelete { indexSet in
                        for idx in indexSet {
                            deviceToDelete = manager.discoveredDevices[idx]
                        }
                    }
                    .onMove { indices, newOffset in
                        moveDevices(from: indices, to: newOffset)
                    }
                }
            } header: {
                HStack {
                    Text("Meine Thermostate (\(manager.discoveredDevices.count))")
                    Spacer()
                    if manager.discoveredDevices.count > 1 {
                        Button(action: {
                            withAnimation {
                                editMode = (editMode == .active ? .inactive : .active)
                            }
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: editMode == .active ? "checkmark.circle.fill" : "arrow.up.arrow.down")
                                Text(editMode == .active ? "Fertig" : "Anordnen")
                            }
                            .font(.caption.bold())
                            .foregroundColor(.orange)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            
            // Nicht zugeordnete Geräte in Reichweite (falls iPad neue Signale empfängt)
            if !manager.unassignedDevices.isEmpty {
                Section(header: Text("Nicht zugeordnete Geräte in Reichweite (\(manager.unassignedDevices.count))")) {
                    ForEach(manager.unassignedDevices) { dev in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(dev.name)
                                    .font(.subheadline.bold())
                                Text("Signal: \(dev.rssi) dBm • Noch keinem Raum zugeordnet")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            
                            Spacer()
                            
                            Menu {
                                Section("Einem vorhandenen Raum zuweisen") {
                                    ForEach(Array(manager.discoveredDevices.enumerated()), id: \.element.id) { idx, room in
                                        Button("Mit '\(room.displayName)' verknüpfen") {
                                            if !store.isProUnlocked && idx >= StoreManager.freeDeviceLimit {
                                                showProUpgradeSheet = true
                                            } else {
                                                manager.assignPeripheral(unassigned: dev, toRoom: room)
                                                showingDetail = true
                                            }
                                        }
                                    }
                                }
                                
                                Section {
                                    Button("Als neuen Raum anlernen...") {
                                        if !store.canAddAnotherDevice(currentCount: manager.discoveredDevices.count) {
                                            showProUpgradeSheet = true
                                        } else {
                                            renameInput = ""
                                            renamingDevice = dev
                                        }
                                    }
                                    Button("Ignorieren", role: .destructive) {
                                        manager.unassignedDevices.removeAll { $0.id == dev.id }
                                    }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text("Zuweisen")
                                    Image(systemName: "link")
                                }
                                .font(.caption.bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.orange.opacity(0.15))
                                .foregroundColor(.orange)
                                .cornerRadius(8)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            
            // Darstellung & Personalisierung
            Section(header: Text("Darstellung & Personalisierung")) {
                Button(action: {
                    showSettingsSheet = true
                }) {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(Color.purple.opacity(0.14))
                                .frame(width: 30, height: 30)
                            Image(systemName: "slider.horizontal.3")
                                .foregroundColor(.purple)
                                .font(.caption)
                        }
                        
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Design & Einstellungen")
                                .font(.subheadline)
                                .foregroundColor(.primary)
                            Text("\(settingsManager.settings.dashboardLayout.title) • \(settingsManager.settings.dialStyle.title) • \(settingsManager.settings.themeColor.title)")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        
                        Spacer()
                        
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(Color(.tertiaryLabel))
                    }
                }
            }
            
            // Vollversion / Pro Sektion (1 Thermostat gratis, ab 2. Gerät einmalig 3,99 €)
            Section(header: Text("Lizenz & Vollversion")) {
                Button(action: {
                    showProUpgradeSheet = true
                }) {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(store.isProUnlocked ? Color.green.opacity(0.15) : Color.orange.opacity(0.15))
                                .frame(width: 30, height: 30)
                            Image(systemName: store.isProUnlocked ? "checkmark.seal.fill" : "crown.fill")
                                .foregroundColor(store.isProUnlocked ? .green : .orange)
                                .font(.caption)
                        }
                        
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(store.isProUnlocked ? "CalorControl Pro aktiv" : "CalorControl Pro freischalten")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundColor(.primary)
                                if !store.isProUnlocked {
                                    Text(store.displayPrice)
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .background(Color.orange.opacity(0.18))
                                        .foregroundColor(.orange)
                                        .cornerRadius(5)
                                }
                            }
                            Text(store.isProUnlocked
                                 ? "Unbegrenzt viele Raumthermostate freigeschaltet"
                                 : "1 Thermostat kostenlos • Ab 2 Geräten einmalig \(store.displayPrice)")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        
                        Spacer()
                        
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(Color(.tertiaryLabel))
                    }
                }
            }
            
            // Sicherung & iCloud Sektion
            Section(header: Text("Sicherung & Wiederherstellung")) {
                Button(action: {
                    showBackupSheet = true
                }) {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(Color.blue.opacity(0.12))
                                .frame(width: 30, height: 30)
                            Image(systemName: "arrow.triangle.2.circlepath.icloud.fill")
                                .foregroundColor(.blue)
                                .font(.caption)
                        }
                        
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Sicherungen & iCloud")
                                .font(.subheadline)
                                .foregroundColor(.primary)
                            Text("10 rollierende Stände • iPad-Übernahme")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        
                        Spacer()
                        
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(Color(.tertiaryLabel))
                    }
                }
            }
            
            if !manager.deletedDeviceIds.isEmpty {
                Section {
                    Button(action: {
                        manager.restoreDeletedDevices()
                    }) {
                        HStack {
                            Image(systemName: "arrow.counterclockwise")
                            Text("Gelöschte Geräte wiederherstellen (\(manager.deletedDeviceIds.count))")
                        }
                        .font(.footnote)
                        .foregroundColor(.blue)
                    }
                }
            }
            
            Section(header: Text("Kopplungs-Optionen")) {
                Toggle(isOn: $manager.autoConnectOnPair) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Auto-Verbinden bei PAIR")
                            .font(.subheadline)
                        Text("Verbindet sich sofort automatisch, sobald ein Thermostat auf 'PAIR' geschaltet wird (wie in der Original-App)")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            }
            
            Section(header: Text("Anleitung: Thermostat koppeln")) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "1.circle.fill")
                            .foregroundColor(.orange)
                        Text("Drehrad am Thermostat ca. 3 Sekunden gedrückt halten, bis **PAIR** auf dem Display steht.")
                    }
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "2.circle.fill")
                            .foregroundColor(.orange)
                        Text("Die App erkennt das Signal sofort automatisch und initiiert die Verbindung.")
                    }
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "3.circle.fill")
                            .foregroundColor(.orange)
                        Text("Den 6-stelligen Code vom Display merken und in das erscheinende iOS-Pairing-Fenster eingeben.")
                    }
                }
                .font(.footnote)
                .foregroundColor(.secondary)
                .padding(.vertical, 4)
            }
            
            Section(header: Text("Kompatibilität & Support")) {
                Button(action: {
                    showSupportedDevicesSheet = true
                }) {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(Color.green.opacity(0.12))
                                .frame(width: 30, height: 30)
                            Image(systemName: "ipad.and.iphone")
                                .foregroundColor(.green)
                                .font(.caption)
                        }
                        
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Unterstützte Geräte & Systemübersicht")
                                .font(.subheadline)
                                .foregroundColor(.primary)
                            Text("Thermostate, iPhone (inkl. mini/11), iPad mini & Pro 12,9\"")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        
                        Spacer()
                        
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(Color(.tertiaryLabel))
                    }
                }
                
                Button(action: {
                    #if canImport(MessageUI) && canImport(UIKit)
                    if SupportMailComposerView.canSendMail {
                        showSupportMailSheet = true
                    } else {
                        SupportMailHelper.openFallbackMailLink()
                    }
                    #else
                    SupportMailHelper.openFallbackMailLink()
                    #endif
                }) {
                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(Color.orange.opacity(0.14))
                                .frame(width: 30, height: 30)
                            Image(systemName: "envelope.fill")
                                .foregroundColor(.orange)
                                .font(.caption)
                        }
                        
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Support kontaktieren (Log senden)")
                                .font(.subheadline)
                                .foregroundColor(.primary)
                            Text("calorcontrol@posteo.de • Diagnoselog als Datei-Anhang")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        
                        Spacer()
                        
                        Image(systemName: "paperplane.fill")
                            .font(.caption)
                            .foregroundColor(.orange)
                    }
                }
            }
            
            Section {
                VStack(spacing: 6) {
                    HStack {
                        Spacer()
                        Text("CalorControl • \(AppVersion.fullString)")
                            .font(.caption2.weight(.medium))
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                    
                    Button(action: {
                        showLogSheet = true
                    }) {
                        Label("Diagnose- & Übertragungsprotokoll", systemImage: "doc.text.magnifyingglass")
                            .font(.caption2)
                            .foregroundColor(.blue)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
        .environment(\.editMode, $editMode)
        .refreshable {
            manager.startScan()
        }
    }
    
    // MARK: - Reordering
    
    private func moveDevices(from source: IndexSet, to destination: Int) {
        manager.discoveredDevices.move(fromOffsets: source, toOffset: destination)
        let newOrder = manager.discoveredDevices.map { $0.id.uuidString }
        settingsManager.settings.sortOption = .custom
        settingsManager.settings.customSortOrder = newOrder
        settingsManager.saveSettings()
        settingsManager.triggerHapticFeedback()
    }
    
    // MARK: - Helpers für Betriebsmodus
    
    private func modeBackgroundColor(for mode: String) -> Color {
        switch mode {
        case "Boost":
            return Color.red.opacity(0.18)
        case "Auto":
            return Color.blue.opacity(0.14)
        case "Manuell":
            return Color.green.opacity(0.14)
        default:
            return Color.secondary.opacity(0.14)
        }
    }
    
    private func modeForegroundColor(for mode: String) -> Color {
        switch mode {
        case "Boost":
            return .red
        case "Auto":
            return .blue
        case "Manuell":
            return .green
        default:
            return .secondary
        }
    }
}

/// Übersicht aller unterstützten Thermostate sowie iPhone-, iPad- und Mac-Geräteklassen direkt in der App
public struct SupportedDevicesView: View {
    @Environment(\.presentationMode) var presentationMode
    
    public var body: some View {
        NavigationView {
            List {
                Section(header: Text("Kompatible Bluetooth-Thermostate")) {
                    deviceRow(
                        icon: "dial.medium.fill",
                        color: .orange,
                        title: "eQ-3 / Eqiva CC-RT-BLE-EQ",
                        subtitle: "Bluetooth Smart Heizkörperthermostat (Modell N & bauähnliche eQ-3 BLE-Serien, inkl. Firmware 1.20–1.48+ mit 6-stelliger PIN-Kopplung)"
                    )
                }
                
                Section(header: Text("Unterstützte iPhone-Modelle (ab iOS 16)")) {
                    deviceRow(
                        icon: "iphone",
                        color: .blue,
                        title: "Kompakte iPhones (375–414 pt)",
                        subtitle: "iPhone SE (2. & 3. Gen), iPhone 12 mini, iPhone 13 mini, iPhone 11, iPhone XR / XS, iPhone 8"
                    )
                    deviceRow(
                        icon: "iphone.gen3",
                        color: .blue,
                        title: "Aktuelle iPhone-Generationen",
                        subtitle: "iPhone 11 Pro / Max, iPhone 12 / 13 / 14 / 15 / 16 / 17 (Standard, Plus, Pro & Pro Max)"
                    )
                }
                
                Section(header: Text("Unterstützte iPad-Modelle (ab iPadOS 16)")) {
                    deviceRow(
                        icon: "ipad",
                        color: .indigo,
                        title: "iPad mini (5., 6. & 7. Generation)",
                        subtitle: "Optimiertes 2-Spalten-Dashboard im Querformat (ab 700 pt) sowie Kompaktansicht im Hochformat"
                    )
                    deviceRow(
                        icon: "ipad.landscape",
                        color: .indigo,
                        title: "iPad & iPad Air (10,9\" / 11\" / 13\")",
                        subtitle: "Native Split-View-Seitenleiste, Steuerung & 24h-Wochenprogramm auf einer Seite"
                    )
                    deviceRow(
                        icon: "ipad.gen2.landscape",
                        color: .indigo,
                        title: "iPad Pro 11\" & iPad Pro 12,9\" / 13\"",
                        subtitle: "Vollständiges 3-Spalten-Dashboard im Querformat (Raumliste + Live-Steuerung + Wochenprogramm gleichzeitig geöffnet)"
                    )
                    deviceRow(
                        icon: "rectangle.split.2x1",
                        color: .teal,
                        title: "Multitasking, Split View, Slide Over & Duo-Ansicht",
                        subtitle: "Stufenlose Anpassung bei geteiltem Bildschirm (50/50 oder 1/3 Ansicht neben anderen Apps) sowie Stage Manager"
                    )
                }
                
                Section(header: Text("Mac & Datenschutz")) {
                    deviceRow(
                        icon: "laptopcomputer",
                        color: .purple,
                        title: "Mac mit Apple Silicon (M1 / M2 / M3 / M4)",
                        subtitle: "Nativ ausführbar unter macOS zur direkten Steuerung der Raumthermostate vom Schreibtisch"
                    )
                    
                    if let url = URL(string: "https://dirkhartstein-wq.github.io/calorcontrol/") {
                        Link(destination: url) {
                            HStack(spacing: 12) {
                                Image(systemName: "hand.raised.shield.fill")
                                    .foregroundColor(.green)
                                    .font(.title3)
                                    .frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Datenschutzerklärung & Support")
                                        .font(.subheadline.bold())
                                        .foregroundColor(.primary)
                                    Text("calorcontrol@posteo.de • dirkhartstein-wq.github.io/calorcontrol")
                                        .font(.caption2)
                                        .foregroundColor(.blue)
                                }
                                Spacer()
                                Image(systemName: "arrow.up.right.square")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Unterstützte Geräte")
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
    }
    
    private func deviceRow(icon: String, color: Color, title: String, subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .foregroundColor(color)
                .font(.title3)
                .frame(width: 28)
                .padding(.top, 2)
            
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.bold())
                    .foregroundColor(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
