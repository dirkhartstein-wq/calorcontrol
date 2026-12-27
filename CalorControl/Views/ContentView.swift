import SwiftUI
import CoreBluetooth

public struct ContentView: View {
    @ObservedObject private var manager = ThermostatManager.shared
    @StateObject private var store = StoreManager.shared
    @ObservedObject private var settingsManager = AppSettingsManager.shared
    @ObservedObject private var historyStore = HeatingHistoryStore.shared
    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    
    @State private var showingDetail = false
    @State private var renamingDevice: DiscoveredDevice? = nil
    @State private var renameInput: String = ""
    @State private var deviceToDelete: DiscoveredDevice? = nil
    @State private var showLogSheet = false
    @State private var showBackupSheet = false
    @State private var showSettingsSheet = false
    @State private var showHistorySheet = false
    @State private var showMaintenanceSheet = false
    @State private var showTimelineSheet = false
    @State private var showCustomScenesSheet = false
    @State private var showFAQSheet = false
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
                        demoModeBanner
                        scenesBar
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
                                    Button(action: { showTimelineSheet = true }) {
                                        Label("24h-Tagesübersicht", systemImage: "calendar.day.timeline.left")
                                    }
                                    Button(action: { showCustomScenesSheet = true }) {
                                        Label("Szenen & Urlaubs-Planer", systemImage: "sparkles.rectangle.stack")
                                    }
                                    Button(action: { showSettingsSheet = true }) {
                                        Label("Einstellungen & Design", systemImage: "gearshape")
                                    }
                                    Button(action: { showHistorySheet = true }) {
                                        Label("Heizverlauf & CSV", systemImage: "chart.xyaxis.line")
                                    }
                                    Button(action: { showMaintenanceSheet = true }) {
                                        Label("Batterie & Signal", systemImage: "battery.100")
                                    }
                                    Button(action: { showBackupSheet = true }) {
                                        Label("Sicherungen & Synchronisation", systemImage: "arrow.triangle.2.circlepath.icloud")
                                    }
                                    Button(action: { showFAQSheet = true }) {
                                        Label("Hilfe & FAQ", systemImage: "questionmark.circle")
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
                        demoModeBanner
                        scenesBar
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
                                Button(action: { showTimelineSheet = true }) {
                                    Label("24h-Tagesübersicht", systemImage: "calendar.day.timeline.left")
                                }
                                Button(action: { showCustomScenesSheet = true }) {
                                    Label("Szenen & Urlaubs-Planer", systemImage: "sparkles.rectangle.stack")
                                }
                                Button(action: { showSettingsSheet = true }) {
                                    Label("Design & Einstellungen", systemImage: "gearshape")
                                }
                                Button(action: { showHistorySheet = true }) {
                                    Label("Heizverlauf & CSV", systemImage: "chart.xyaxis.line")
                                }
                                Button(action: { showMaintenanceSheet = true }) {
                                    Label("Batterie & Signal", systemImage: "battery.100")
                                }
                                Button(action: { showBackupSheet = true }) {
                                    Label("Sicherungen & iCloud", systemImage: "arrow.triangle.2.circlepath.icloud")
                                }
                                Button(action: { showFAQSheet = true }) {
                                    Label("Hilfe & FAQ", systemImage: "questionmark.circle")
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
        .sheet(isPresented: $showHistorySheet) {
            HeatingHistoryView(manager: manager)
        }
        .sheet(isPresented: $showMaintenanceSheet) {
            MaintenanceView(manager: manager)
        }
        .sheet(isPresented: $showTimelineSheet) {
            DayTimelineView(manager: manager)
        }
        .sheet(isPresented: $showCustomScenesSheet) {
            CustomScenesView(manager: manager)
        }
        .sheet(isPresented: $showFAQSheet) {
            FAQView()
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
    
    @ViewBuilder
    private func deviceItemView(device: DiscoveredDevice, index: Int) -> some View {
        let isLockedByPro = !manager.isDemoMode && !store.isProUnlocked && index >= StoreManager.freeDeviceLimit
        if settingsManager.settings.dashboardLayout == .cards {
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
            .contextMenu {
                if !isLockedByPro {
                    Button(action: { manager.identifyDevice(device) }) {
                        Label("Thermostat finden", systemImage: "wave.3.right")
                    }
                    Button(action: {
                        renameInput = device.customName ?? ""
                        renamingDevice = device
                    }) {
                        Label("Umbenennen", systemImage: "pencil")
                    }
                }
                Button(role: .destructive) { deviceToDelete = device } label: {
                    Label("Löschen", systemImage: "trash")
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(role: .destructive) { deviceToDelete = device } label: { Label("Löschen", systemImage: "trash") }
            }
        } else {
            let isSelected = (manager.thermostat?.id == device.id)
            let isDeviceConnected = manager.isConnected && manager.connectedPeripheral?.identifier == device.id
            let isDeviceConnecting = manager.isConnecting && manager.connectedPeripheral?.identifier == device.id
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
                            Image(systemName: "pencil").font(.caption).foregroundColor(.secondary).padding(4)
                        }
                        .buttonStyle(.borderless)
                        
                        if isLockedByPro {
                            HStack(spacing: 3) {
                                Image(systemName: "lock.fill").font(.system(size: 9))
                                Text("PRO").font(.caption2.bold())
                            }
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.orange.opacity(0.18)).foregroundColor(.orange).cornerRadius(6)
                        } else {
                            let isReachable = device.isRecentlySeen
                            let isWeak = device.isWeakSignal
                            let pillColor: Color = isDeviceConnected ? .green : (isDeviceConnecting ? .orange : (isWeak ? .orange : (isReachable ? .blue : Color(.systemGray3))))
                            let pillText: String = isDeviceConnected ? "Online" : (isDeviceConnecting ? "Verbinde..." : (isWeak ? "Schwaches Signal" : (isReachable ? "Erreichbar" : (manager.isScanning ? "Suche..." : "Kein Signal"))))
                            let pillBg: Color = isDeviceConnected ? Color.green.opacity(0.14) : ((isDeviceConnecting || isWeak) ? Color.orange.opacity(0.14) : (isReachable ? Color.blue.opacity(0.12) : Color(.tertiarySystemFill)))
                            HStack(spacing: 4) {
                                Circle().fill(pillColor).frame(width: 7, height: 7)
                                Text(LocalizedStringKey(pillText)).font(.caption2.weight(.semibold))
                            }
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(pillBg)
                            .foregroundColor(isDeviceConnected ? .green : ((isDeviceConnecting || isWeak) ? .orange : (isReachable ? .blue : .secondary)))
                            .cornerRadius(6)
                            
                            if manager.closestReachableDeviceId == device.id {
                                Text("★ Am nächsten")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .padding(.horizontal, 5).padding(.vertical, 2)
                                    .background(Color.green.opacity(0.16)).foregroundColor(.green).cornerRadius(5)
                            }
                        }
                        
                        if device.isPairingCandidate {
                            Text("PAIRING").font(.caption2.bold())
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.orange.opacity(0.18)).foregroundColor(.orange).cornerRadius(6)
                        }
                    }
                    
                    HStack(spacing: 8) {
                        if let temp = device.lastTemperature {
                            Text(String(format: "%.1f°C", temp)).font(.subheadline.bold()).foregroundColor(.orange)
                        }
                        if let mode = device.modeDescription {
                            Text(LocalizedStringKey(mode)).font(.caption2.bold())
                                .padding(.horizontal, 7).padding(.vertical, 2.5)
                                .background(modeBackgroundColor(for: mode)).foregroundColor(modeForegroundColor(for: mode)).cornerRadius(6)
                        }
                        HStack(spacing: 3) {
                            if device.isBoost == true { Image(systemName: "flame.fill").font(.caption2) }
                            Text("Ventil: \(device.effectiveValvePosition)%").font(.caption2.weight(device.isBoost == true ? .bold : .regular))
                        }
                        .foregroundColor(device.isBoost == true ? .red : .secondary)
                        
                        if device.isLocked == true {
                            Image(systemName: "lock.fill").font(.caption2).foregroundColor(.blue)
                        }
                        if device.isLowBattery == true {
                            Label("Batterie", systemImage: "battery.25").font(.caption2.bold()).foregroundColor(.red)
                        }
                    }
                }
                .opacity(isLockedByPro ? 0.65 : 1.0)
                Spacer()
                if isLockedByPro {
                    Image(systemName: "lock.circle.fill").font(.title3).foregroundColor(.orange)
                } else if manager.isConnecting && manager.connectedPeripheral?.identifier == device.id {
                    ProgressView().scaleEffect(0.85)
                } else {
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundColor(Color(.tertiaryLabel))
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
            .onTapGesture {
                if editMode != .active {
                    if isLockedByPro { showProUpgradeSheet = true } else { manager.selectAndConnect(to: device); showingDetail = true }
                }
            }
            .contextMenu {
                if !isLockedByPro {
                    Button(action: { manager.identifyDevice(device) }) {
                        Label("Thermostat finden", systemImage: "wave.3.right")
                    }
                }
                Button(role: .destructive) { deviceToDelete = device } label: {
                    Label("Löschen", systemImage: "trash")
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(role: .destructive) { deviceToDelete = device } label: { Label("Löschen", systemImage: "trash") }
            }
        }
    }
    
    @ViewBuilder
    private var demoModeBanner: some View {
        if manager.isDemoMode {
            HStack(spacing: 8) {
                Image(systemName: "play.rectangle.fill")
                    .foregroundColor(.purple)
                Text("Demo-Modus aktiv – Beispieldaten (keine echte Steuerung)")
                    .font(.caption.bold())
                    .foregroundColor(.purple)
                    .lineLimit(2)
                Spacer()
                Button("Beenden") {
                    manager.exitDemoMode()
                }
                .font(.caption.bold())
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.purple.opacity(0.18))
                .foregroundColor(.purple)
                .cornerRadius(8)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.purple.opacity(0.10))
        }
    }
    
    private func roomMiniButton(title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(LocalizedStringKey(title))
                .font(.system(size: 10.5, weight: .bold))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(color.opacity(0.14))
                .foregroundColor(color)
                .cornerRadius(6)
        }
        .buttonStyle(.plain)
        .disabled(manager.isRunningScene)
    }
    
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
    
    @ViewBuilder
    private var scenesBar: some View {
        if !manager.discoveredDevices.isEmpty {
            let accessibleDevices = manager.discoveredDevices.filter {
                store.canAccessDevice($0.id, in: manager.discoveredDevices)
            }
            VStack(spacing: 6) {
                if manager.isRunningScene {
                    HStack(spacing: 10) {
                        ProgressView()
                            .scaleEffect(0.8)
                        Text(manager.sceneProgressText)
                            .font(.caption.bold())
                            .lineLimit(1)
                        Spacer()
                        Button("Stopp") {
                            manager.cancelScene()
                        }
                        .font(.caption.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.red.opacity(0.16))
                        .foregroundColor(.red)
                        .cornerRadius(8)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(.secondarySystemGroupedBackground))
                    .cornerRadius(12)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(HeatingScene.allCases) { scene in
                                let tint: Color = {
                                    switch scene {
                                    case .syncAll: return .indigo
                                    case .eco: return .green
                                    case .auto: return .blue
                                    case .comfort: return .orange
                                    case .summerOff: return .teal
                                    }
                                }()
                                Button(action: {
                                    manager.runScene(scene, devices: accessibleDevices)
                                }) {
                                    HStack(spacing: 5) {
                                        Image(systemName: scene.iconName)
                                            .font(.caption2.bold())
                                        Text(LocalizedStringKey(scene.title))
                                            .font(.caption.bold())
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(tint.opacity(0.14))
                                    .foregroundColor(tint)
                                    .cornerRadius(10)
                                }
                                .buttonStyle(.plain)
                            }
                            
                            ForEach(historyStore.customScenes) { customScene in
                                let customTint = CustomScenesView.color(for: customScene.colorName)
                                Button(action: {
                                    manager.runCustomScene(customScene, accessibleDevices: accessibleDevices)
                                }) {
                                    HStack(spacing: 5) {
                                        Image(systemName: customScene.iconName)
                                            .font(.caption2.bold())
                                        Text(customScene.name)
                                            .font(.caption.bold())
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(customTint.opacity(0.16))
                                    .foregroundColor(customTint)
                                    .cornerRadius(10)
                                }
                                .buttonStyle(.plain)
                            }
                            
                            Button(action: { showCustomScenesSheet = true }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "plus")
                                        .font(.caption2.bold())
                                    Text("Szene")
                                        .font(.caption.bold())
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(Color.primary.opacity(0.08))
                                .foregroundColor(.primary)
                                .cornerRadius(10)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                
                if let banner = manager.sceneResultBanner {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                            .font(.caption)
                        Text(banner)
                            .font(.caption.bold())
                            .foregroundColor(.green)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.green.opacity(0.14))
                    .cornerRadius(8)
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
            .background(Color(.systemGroupedBackground))
        }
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
            // Live Pairing Card wenn ein Thermostat im Nahbereich oder auf PAIR erkannt wurde
            if let candidate = manager.pairingDetectedThermostat, !manager.isConnected {
                let unlinkedRooms = manager.discoveredDevices.filter { $0.peripheral == nil }
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle()
                                    .fill(Color.green.opacity(0.18))
                                    .frame(width: 44, height: 44)
                                Image(systemName: "radiowaves.left.and.right")
                                    .foregroundColor(.green)
                                    .font(.title3)
                            }
                            
                            VStack(alignment: .leading, spacing: 2) {
                                Text(unlinkedRooms.isEmpty ? "Thermostat im Anlernmodus!" : "Thermostat direkt vor dir erkannt!")
                                    .font(.headline)
                                    .foregroundColor(.primary)
                                Text("\(candidate.displayName) • \(proximityDescription(for: candidate.rssi)) (\(candidate.rssi) dBm)")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }
                            
                            Spacer()
                        }
                        
                        HStack {
                            Text(unlinkedRooms.isEmpty
                                 ? "Stellrad wurde gedrückt. Jetzt mit diesem Thermostat verbinden:"
                                 : "Welcher Raum befindet sich direkt vor dir?")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            
                            Spacer()
                            
                            if manager.isConnecting && manager.connectedPeripheral?.identifier == candidate.id {
                                ProgressView()
                            } else if !unlinkedRooms.isEmpty {
                                Menu {
                                    Section("Noch nicht verknüpfte Räume") {
                                        ForEach(unlinkedRooms) { room in
                                            Button("Mit '\(room.displayName)' verknüpfen") {
                                                let idx = manager.discoveredDevices.firstIndex(where: { $0.id == room.id }) ?? 0
                                                if !store.isProUnlocked && idx >= StoreManager.freeDeviceLimit {
                                                    showProUpgradeSheet = true
                                                } else {
                                                    manager.assignPeripheral(unassigned: candidate, toRoom: room)
                                                    showingDetail = true
                                                }
                                            }
                                        }
                                    }
                                    Section {
                                        Button("Als neuen Raum koppeln") {
                                            if !store.canAddAnotherDevice(currentCount: manager.discoveredDevices.count) {
                                                showProUpgradeSheet = true
                                            } else {
                                                manager.selectAndConnect(to: candidate)
                                                showingDetail = true
                                            }
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Text("Raum zuweisen")
                                        Image(systemName: "chevron.down")
                                    }
                                    .font(.subheadline.bold())
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(Color.orange)
                                    .foregroundColor(.white)
                                    .cornerRadius(9)
                                }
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
                    Label("Nahbereichs-Erkennung", systemImage: "sparkles")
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
                        
                        if !manager.isDemoMode {
                            Button(action: { manager.enterDemoMode() }) {
                                Label("Ohne Thermostat ausprobieren (Demo)", systemImage: "play.circle.fill")
                                    .font(.subheadline.bold())
                                    .foregroundColor(.purple)
                            }
                            .padding(.top, 4)
                        }
                    }
                    .padding(.vertical, 12)
                } else if settingsManager.settings.groupDevicesByRoom {
                    let grouped = Dictionary(grouping: manager.discoveredDevices) { dev -> String in
                        let r = dev.roomName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        return r.isEmpty ? "Ohne Raum" : r
                    }
                    let sortedRoomKeys = grouped.keys.sorted()
                    ForEach(sortedRoomKeys, id: \.self) { roomKey in
                        let roomDevices = grouped[roomKey] ?? []
                        let accessibleInRoom = roomDevices.filter { store.canAccessDevice($0.id, in: manager.discoveredDevices) }
                        if accessibleInRoom.count >= 2 && roomKey != "Ohne Raum" {
                            HStack(spacing: 6) {
                                Text(roomKey.uppercased())
                                    .font(.caption.bold())
                                    .foregroundColor(.secondary)
                                Spacer()
                                roomMiniButton(title: "Eco", color: .green) {
                                    manager.applyRoomAction(roomName: roomKey, label: "Eco", devices: accessibleInRoom) { $0.setEco() }
                                }
                                roomMiniButton(title: "Auto", color: .blue) {
                                    manager.applyRoomAction(roomName: roomKey, label: "Auto", devices: accessibleInRoom) { $0.setMode(manual: false) }
                                }
                                roomMiniButton(title: "Komfort", color: .orange) {
                                    manager.applyRoomAction(roomName: roomKey, label: "Komfort", devices: accessibleInRoom) { $0.setComfort() }
                                }
                                roomMiniButton(title: "Boost", color: .red) {
                                    manager.applyRoomAction(roomName: roomKey, label: "Boost", devices: accessibleInRoom) { $0.setBoost(active: true) }
                                }
                            }
                            .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 2, trailing: 16))
                            .listRowBackground(Color.clear)
                            
                            let roomTemps = accessibleInRoom.compactMap { $0.lastTemperature ?? manager.loadSavedState(for: $0.id)?.targetTemperature }
                            if let minT = roomTemps.min(), let maxT = roomTemps.max(), (maxT - minT) >= 0.5 {
                                let syncTemp = accessibleInRoom.first(where: { $0.id == manager.connectedPeripheral?.identifier })?.lastTemperature ?? roomTemps.first ?? maxT
                                HStack(spacing: 6) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.caption2)
                                        .foregroundColor(.orange)
                                    Text(String(format: NSLocalizedString("Abweichung (%.1f° – %.1f°)", comment: "Room temperature mismatch"), minT, maxT))
                                        .font(.caption2.bold())
                                        .foregroundColor(.orange)
                                    Spacer()
                                    Button(String(format: NSLocalizedString("Alle auf %.1f°", comment: "Sync room to temperature"), syncTemp)) {
                                        manager.applyRoomAction(roomName: roomKey, label: String(format: "%.1f°C", syncTemp), devices: accessibleInRoom) {
                                            $0.setTemperature(syncTemp)
                                        }
                                    }
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.orange.opacity(0.18))
                                    .foregroundColor(.orange)
                                    .cornerRadius(6)
                                    .buttonStyle(.borderless)
                                    .disabled(manager.isRunningScene)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.orange.opacity(0.10))
                                .cornerRadius(8)
                                .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
                                .listRowBackground(Color.clear)
                            }
                        } else {
                            Text(LocalizedStringKey(roomKey))
                                .font(.caption.bold())
                                .foregroundColor(.secondary)
                                .textCase(.uppercase)
                                .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 2, trailing: 16))
                                .listRowBackground(Color.clear)
                        }
                        ForEach(roomDevices) { device in
                            let index = manager.discoveredDevices.firstIndex(where: { $0.id == device.id }) ?? 0
                            deviceItemView(device: device, index: index)
                        }
                    }
                } else {
                    ForEach(manager.discoveredDevices) { device in
                        let index = manager.discoveredDevices.firstIndex(where: { $0.id == device.id }) ?? 0
                        deviceItemView(device: device, index: index)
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
            
            // Nicht zugeordnete Geräte in Reichweite (nach Signalstärke sortiert – das nächste zuerst!)
            if !manager.unassignedDevices.isEmpty {
                let sortedUnassigned = manager.unassignedDevices.sorted { $0.rssi > $1.rssi }
                let closestId = sortedUnassigned.first?.id
                let unlinkedRooms = manager.discoveredDevices.filter { $0.peripheral == nil }
                let linkedRooms = manager.discoveredDevices.filter { $0.peripheral != nil }
                
                Section {
                    ForEach(sortedUnassigned) { dev in
                        let isClosest = (dev.id == closestId)
                        let proxColor = proximityColor(for: dev.rssi)
                        HStack(spacing: 10) {
                            Image(systemName: signalIconName(for: dev.rssi))
                                .foregroundColor(proxColor)
                                .font(.body.bold())
                                .frame(width: 24)
                            
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(dev.name)
                                        .font(.subheadline.bold())
                                    
                                    if isClosest {
                                        Text("★ Am nächsten")
                                            .font(.system(size: 10, weight: .bold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(proxColor.opacity(0.16))
                                            .foregroundColor(proxColor)
                                            .cornerRadius(5)
                                    }
                                }
                                
                                Text("\(proximityDescription(for: dev.rssi)) • \(dev.rssi) dBm")
                                    .font(.caption2.weight(isClosest ? .medium : .regular))
                                    .foregroundColor(isClosest ? .primary : .secondary)
                            }
                            
                            Spacer()
                            
                            Menu {
                                if !unlinkedRooms.isEmpty {
                                    Section("Noch nicht verknüpfte Räume") {
                                        ForEach(unlinkedRooms) { room in
                                            Button("Mit '\(room.displayName)' verknüpfen") {
                                                let idx = manager.discoveredDevices.firstIndex(where: { $0.id == room.id }) ?? 0
                                                if !store.isProUnlocked && idx >= StoreManager.freeDeviceLimit {
                                                    showProUpgradeSheet = true
                                                } else {
                                                    manager.assignPeripheral(unassigned: dev, toRoom: room)
                                                    showingDetail = true
                                                }
                                            }
                                        }
                                    }
                                }
                                
                                if !linkedRooms.isEmpty {
                                    Section(unlinkedRooms.isEmpty ? "Einem vorhandenen Raum zuweisen" : "Bereits verknüpfte Räume") {
                                        ForEach(linkedRooms) { room in
                                            Button("Mit '\(room.displayName)' verknüpfen") {
                                                let idx = manager.discoveredDevices.firstIndex(where: { $0.id == room.id }) ?? 0
                                                if !store.isProUnlocked && idx >= StoreManager.freeDeviceLimit {
                                                    showProUpgradeSheet = true
                                                } else {
                                                    manager.assignPeripheral(unassigned: dev, toRoom: room)
                                                    showingDetail = true
                                                }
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
                                .background(isClosest ? Color.orange : Color.orange.opacity(0.15))
                                .foregroundColor(isClosest ? .white : .orange)
                                .cornerRadius(8)
                            }
                        }
                        .padding(.vertical, 3)
                    }
                } header: {
                    HStack {
                        Text("Nicht zugeordnete Geräte (\(manager.unassignedDevices.count))")
                        Spacer()
                        Button(action: {
                            manager.startScan()
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.clockwise")
                                Text("Neu messen")
                            }
                            .font(.caption.bold())
                            .foregroundColor(.orange)
                        }
                        .buttonStyle(.borderless)
                    }
                } footer: {
                    Text("Tipp: Halte dein iPad oder iPhone ca. 30–50 cm vor den gewünschten Heizkörper und tippe auf „Neu messen“. Das nächste Thermostat steht mit „★ Am nächsten“ immer ganz oben.")
                        .font(.caption2)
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
    
    // MARK: - Helpers für Signalstärke & Betriebsmodus
    
    private func proximityDescription(for rssi: Int) -> String {
        if rssi >= -60 { return "Direkt vor dir (< 1 m)" }
        if rssi >= -72 { return "Ganz nah (~1–2 m)" }
        if rssi >= -84 { return "Mittlere Entfernung (~3–6 m)" }
        return "Weiter entfernt (anderer Raum)"
    }
    
    private func proximityColor(for rssi: Int) -> Color {
        if rssi >= -68 { return .green }
        if rssi >= -82 { return .blue }
        return .secondary
    }
    
    private func signalIconName(for rssi: Int) -> String {
        if rssi >= -60 { return "wifi" }
        if rssi >= -75 { return "wifi" }
        return "wifi.exclamationmark"
    }
    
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
