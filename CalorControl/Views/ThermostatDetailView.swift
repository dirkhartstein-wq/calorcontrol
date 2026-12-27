import SwiftUI

public struct ThermostatDetailView: View {
    private enum PendingLeaveAction {
        case switchToControlTab
        case dismissView
    }
    
    @ObservedObject var manager: ThermostatManager
    @Environment(\.presentationMode) var presentationMode
    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    
    @State private var currentTemp: Double = 20.0
    @State private var selectedTab: Int = 0 // 0 = Steuerung, 1 = Wochenprogramm
    @State private var isRenaming: Bool = false
    @State private var renameText: String = ""
    @State private var selectedDay: Int = 0 // 0 = Mo, 1 = Di, ... 6 = So
    @State private var editingSlots: [ScheduleSlot] = []
    @State private var draftSchedules: [Int: [ScheduleSlot]] = [:]
    @State private var showUnsavedScheduleAlert: Bool = false
    @State private var pendingLeaveAction: PendingLeaveAction? = nil
    @State private var showDeleteAlert: Bool = false
    @State private var showLogSheet: Bool = false
    @State private var showingAddSlotSheet: Bool = false
    @State private var showingTimeEditSheet: Bool = false
    @State private var activeSlotIndexForTimeEdit: Int = 0
    @State private var showTemplateSheet: Bool = false
    @State private var showHolidaySheet: Bool = false
    @State private var showHistorySheet: Bool = false
    
    // Sicherung & Wiederherstellung
    @State private var showBackupSuccessAlert: Bool = false
    @State private var backupSuccessMessage: String = ""
    @State private var showDeviceRestoreSheet: Bool = false
    @State private var showRestoreSuccessAlert: Bool = false
    @State private var restoreSuccessMessage: String = ""
    
    public init(manager: ThermostatManager) {
        self.manager = manager
    }
    
    public var body: some View {
        GeometryReader { geometry in
            let availableWidth = geometry.size.width
            // Querformat / Breitbild (z.B. iPad mini, Air, Pro 11" & Pro 12,9"/13" im Querformat >= 700 pt): Nebeneinander auf EINER Seite!
            // Hochformat / Kompakt (< 700 pt, z.B. iPad im Hochformat, Split-Screen & alle iPhones inkl. SE/mini/11/Max): Tab-Umschalter
            Group {
                if availableWidth >= 700 {
                    ScrollView {
                        HStack(alignment: .top, spacing: availableWidth >= 900 ? 32 : 20) {
                            // Linke Spalte: Live-Status & Steuerung (inkl. direkter Solltemperatur)
                            VStack(spacing: 20) {
                                controlView
                            }
                            .frame(minWidth: 320, idealWidth: 420, maxWidth: 480)
                            
                            Divider()
                                .padding(.vertical, 8)
                            
                            // Rechte Spalte: Wochenprogramm direkt auf derselben Seite
                            VStack(spacing: 20) {
                                scheduleView
                            }
                            .frame(minWidth: 320, maxWidth: .infinity)
                        }
                        .padding(.horizontal, availableWidth >= 900 ? 28 : 16)
                        .padding(.top, 16)
                        .padding(.bottom, 28)
                    }
                } else {
                    // Hochformat: Kompakte & saubere Ansicht mit Segmented Switcher
                    VStack(spacing: 0) {
                        Picker("", selection: Binding(
                            get: { selectedTab },
                            set: { newTab in
                                if selectedTab == 1 && newTab == 0 && !draftSchedules.isEmpty {
                                    pendingLeaveAction = .switchToControlTab
                                    showUnsavedScheduleAlert = true
                                } else {
                                    selectedTab = newTab
                                }
                            }
                        )) {
                            Text("Steuerung").tag(0)
                            Text("Wochenprogramm").tag(1)
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal)
                        .padding(.top, 8)
                        .padding(.bottom, 12)
                        
                        ScrollView {
                            if selectedTab == 0 {
                                controlView
                            } else {
                                scheduleView
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .refreshable {
            if manager.isConnected {
                manager.syncClockAndQueryStatus()
                manager.querySchedule(dayIndex: selectedDay)
            }
        }
        .navigationTitle(manager.thermostat?.displayName ?? "Thermostat")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(!draftSchedules.isEmpty)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                if !draftSchedules.isEmpty {
                    Button(action: {
                        pendingLeaveAction = .dismissView
                        showUnsavedScheduleAlert = true
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                                .font(.body.weight(.semibold))
                            Text("Zurück")
                        }
                    }
                }
            }
            ToolbarItem(placement: .principal) {
                Button(action: {
                    renameText = manager.thermostat?.displayName ?? ""
                    isRenaming = true
                }) {
                    HStack(spacing: 4) {
                        Text(manager.thermostat?.displayName ?? "Thermostat")
                            .font(.headline)
                            .foregroundColor(.primary)
                        Image(systemName: "pencil.circle")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button(action: {
                        renameText = manager.thermostat?.displayName ?? ""
                        isRenaming = true
                    }) {
                        Label("Umbenennen", systemImage: "pencil")
                    }
                    
                    Section {
                        Button(action: {
                            if let t = manager.thermostat,
                               let item = manager.exportSingleThermostatForBackup(id: t.id) {
                                let backup = BackupManager.shared.createSingleDeviceBackup(item: item)
                                backupSuccessMessage = "Sicherung '\(backup.id)' für '\(item.displayName)' erfolgreich erstellt (Lokal & iCloud)."
                                showBackupSuccessAlert = true
                            }
                        }) {
                            Label("Dieses Gerät sichern", systemImage: "arrow.triangle.2.circlepath.icloud")
                        }
                        
                        Button(action: {
                            showDeviceRestoreSheet = true
                        }) {
                            Label("Aus Sicherung wiederherstellen", systemImage: "arrow.counterclockwise.icloud")
                        }
                    }
                    
                    Button(action: {
                        if let t = manager.thermostat,
                           let dev = manager.discoveredDevices.first(where: { $0.id == t.id }) {
                            manager.identifyDevice(dev)
                        }
                    }) {
                        Label("Thermostat finden", systemImage: "wave.3.right")
                    }
                    .disabled(manager.identifyingDeviceId != nil || manager.isRunningScene)
                    
                    Button(action: {
                        showHistorySheet = true
                    }) {
                        Label("Heizverlauf & CSV", systemImage: "chart.xyaxis.line")
                    }
                    
                    Button(action: {
                        showLogSheet = true
                    }) {
                        Label("Diagnoselog", systemImage: "text.alignleft")
                    }
                    
                    if manager.isConnected {
                        Button(action: {
                            manager.disconnect()
                        }) {
                            Label("Trennen", systemImage: "bolt.slash")
                        }
                    }
                    
                    Button(role: .destructive, action: {
                        showDeleteAlert = true
                    }) {
                        Label("Löschen", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.body)
                }
            }
        }
        .sheet(isPresented: $showDeviceRestoreSheet) {
            if let t = manager.thermostat {
                SingleDeviceRestoreSheet(
                    thermostatId: t.id,
                    thermostatName: t.displayName,
                    manager: manager
                ) { msg in
                    restoreSuccessMessage = msg
                    showRestoreSuccessAlert = true
                }
            }
        }
        .alert("Sicherung gespeichert", isPresented: $showBackupSuccessAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(backupSuccessMessage)
        }
        .alert("Wiederhergestellt", isPresented: $showRestoreSuccessAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(restoreSuccessMessage)
        }
        .sheet(isPresented: $showLogSheet) {
            LogView()
        }
        .sheet(isPresented: $showHistorySheet) {
            HeatingHistoryView(manager: manager, initialDeviceId: manager.thermostat?.id)
        }
        .alert("Thermostat umbenennen", isPresented: $isRenaming) {
            TextField("z.B. Wohnzimmer, Küche...", text: $renameText)
            Button("Abbrechen", role: .cancel) {}
            Button("Speichern") {
                if let id = manager.thermostat?.id {
                    manager.renameThermostat(id: id, newName: renameText)
                }
            }
        } message: {
            Text("Vergib einen eindeutigen Raum- oder Gerätenamen:")
        }
        .alert("Thermostat löschen", isPresented: $showDeleteAlert) {
            Button("Abbrechen", role: .cancel) {}
            Button("Löschen", role: .destructive) {
                if let id = manager.thermostat?.id {
                    manager.deleteDevice(id: id)
                    presentationMode.wrappedValue.dismiss()
                }
            }
        } message: {
            Text("Möchtest du '\(manager.thermostat?.displayName ?? "dieses Thermostat")' wirklich aus der App entfernen?")
        }
        .alert("Ungespeicherte Änderungen", isPresented: $showUnsavedScheduleAlert) {
            if manager.isConnected && !manager.isSendingScheduleBatch {
                Button("Jetzt speichern") {
                    saveDraftSchedules()
                    executePendingLeaveAction()
                }
            }
            Button("Verwerfen", role: .destructive) {
                draftSchedules.removeAll()
                if let sched = manager.thermostat?.weeklySchedule.first(where: { $0.dayIndex == selectedDay }) {
                    editingSlots = sched.slots
                } else {
                    editingSlots = DaySchedule.defaultSchedule(for: selectedDay).slots
                }
                executePendingLeaveAction()
            }
            Button("Abbrechen", role: .cancel) {
                pendingLeaveAction = nil
            }
        } message: {
            if draftSchedules.count > 1 {
                Text("Du hast Änderungen an \(draftSchedules.count) Tagen im Wochenprogramm vorgenommen, die noch nicht auf dem Thermostat gespeichert wurden.")
            } else {
                Text("Du hast Änderungen im Wochenprogramm vorgenommen, die noch nicht auf dem Thermostat gespeichert wurden.")
            }
        }
        .sheet(isPresented: $showingAddSlotSheet) {
            let startH = (editingSlots.count >= 2) ? editingSlots[editingSlots.count - 2].endHour : 8
            let startM = (editingSlots.count >= 2) ? editingSlots[editingSlots.count - 2].endMinute : 0
            AddSlotSheet(
                isPresented: $showingAddSlotSheet,
                startHour: min(23, startH),
                startMinute: startM,
                endHour: min(24, startH + 4),
                endMinute: 0,
                temperature: 20.5
            ) { endH, endM, temp in
                handleAddSlot(endHour: endH, endMinute: endM, temperature: temp)
            }
        }
        .sheet(isPresented: $showingTimeEditSheet) {
            if activeSlotIndexForTimeEdit < editingSlots.count - 1 {
                let slot = editingSlots[activeSlotIndexForTimeEdit]
                let prevEndH = (activeSlotIndexForTimeEdit == 0) ? 0 : editingSlots[activeSlotIndexForTimeEdit - 1].endHour
                let prevEndM = (activeSlotIndexForTimeEdit == 0) ? 0 : editingSlots[activeSlotIndexForTimeEdit - 1].endMinute
                let minH = prevEndM >= 50 ? prevEndH + 1 : prevEndH
                let minM = prevEndM >= 50 ? 0 : (prevEndM + 10)
                
                SlotTimeEditSheet(
                    isPresented: $showingTimeEditSheet,
                    slotIndex: activeSlotIndexForTimeEdit,
                    minHour: min(23, minH),
                    minMinute: minM,
                    maxHour: 23,
                    maxMinute: 50,
                    selectedHour: slot.endHour,
                    selectedMinute: slot.endMinute
                ) { newH, newM in
                    updateSlotTime(index: activeSlotIndexForTimeEdit, newHour: newH, newMinute: newM)
                }
            }
        }
        .sheet(isPresented: $showTemplateSheet) {
            ScheduleTemplateView(
                manager: manager,
                currentDayIndex: selectedDay,
                currentSlots: editingSlots
            )
        }
        .sheet(isPresented: $showHolidaySheet) {
            HolidayModeSheet(manager: manager)
        }
        .onAppear {
            let weekday = Calendar.current.component(.weekday, from: Date())
            let todayUIIndex = (weekday + 5) % 7 // 0=Mo, 1=Di ... 5=Sa, 6=So
            selectedDay = todayUIIndex
            
            if let t = manager.thermostat {
                currentTemp = t.targetTemperature
            }
            loadSchedule(for: todayUIIndex)
            if manager.isConnected {
                manager.syncClockAndQueryStatus()
                manager.querySchedule(dayIndex: todayUIIndex)
            }
        }
        .onChange(of: manager.isConnected) { connected in
            if connected {
                loadSchedule(for: selectedDay)
            }
        }
        .onChange(of: selectedTab) { newTab in
            if newTab == 1 {
                loadSchedule(for: selectedDay)
            }
        }
        .onReceive(manager.$lastLoadedScheduleDay) { day in
            guard let day = day else { return }
            if day == selectedDay && draftSchedules[selectedDay] == nil {
                if let sched = manager.thermostat?.weeklySchedule.first(where: { $0.dayIndex == day }) {
                    editingSlots = sched.slots
                }
            }
        }
        .onChange(of: manager.thermostat?.id) { _ in
            draftSchedules.removeAll()
        }
        .onReceive(manager.$thermostat) { t in
            if let t = t {
                currentTemp = t.targetTemperature
                if editingSlots.isEmpty && draftSchedules[selectedDay] == nil,
                   let sched = t.weeklySchedule.first(where: { $0.dayIndex == selectedDay }) {
                    editingSlots = sched.slots
                }
            }
        }
    }
    
    // MARK: - Tab 1: Steuerung
    
    private var controlView: some View {
        VStack(spacing: 20) {
            // Status-Header
            connectionHeader
            
            // Raum-Zuordnung Chips
            roomChipsSection
            
            // Große Temperatur-Steuerung
            temperatureControl
            
            // Schnellwahltasten (Presets)
            presetButtons
            
            // Betriebsmodus (Auto / Manuell / Boost)
            modeSelector
            
            // Zusätzliche Aktionen & Status
            deviceStatusGrid
            
            // Hardware-Feineinstellungen (Offset, Fenster-Auf, Schwellen)
            hardwareSettingsSection
            
            // Thermostat löschen
            Button(role: .destructive, action: {
                showDeleteAlert = true
            }) {
                HStack(spacing: 8) {
                    Image(systemName: "trash")
                    Text("Thermostat aus App löschen")
                }
                .font(.subheadline.bold())
                .foregroundColor(.red)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.red.opacity(0.1))
                .cornerRadius(12)
            }
            .padding(.top, 8)
        }
        .padding(.horizontal)
        .padding(.bottom, 24)
    }
    
    private var connectionHeader: some View {
        let isThisConnected = manager.isConnected && manager.connectedPeripheral?.identifier == manager.thermostat?.id
        let isThisConnecting = manager.isConnecting && manager.connectedPeripheral?.identifier == manager.thermostat?.id
        let discDevice = manager.discoveredDevices.first(where: { $0.id == manager.thermostat?.id })
        let isWeak = discDevice?.isWeakSignal == true
        let isReachable = discDevice?.isRecentlySeen == true
        let badgeColor: Color = isThisConnected ? .green : ((isThisConnecting || isWeak) ? .orange : (isReachable ? .blue : Color(.systemGray3)))
        let badgeText: String = isThisConnected ? "Online" : (isThisConnecting ? "Verbinde..." : (isWeak ? "Schwaches Signal" : (isReachable ? "Erreichbar" : "Offline")))
        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(badgeColor)
                        .frame(width: 8, height: 8)
                    Text(LocalizedStringKey(badgeText))
                        .font(.caption.bold())
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(isThisConnected ? Color.green.opacity(0.14) : ((isThisConnecting || isWeak) ? Color.orange.opacity(0.14) : (isReachable ? Color.blue.opacity(0.12) : Color(.tertiarySystemFill))))
                .foregroundColor(isThisConnected ? .green : ((isThisConnecting || isWeak) ? .orange : (isReachable ? .blue : .secondary)))
                .cornerRadius(8)
                
                Text(manager.statusMessage)
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                
                Spacer()
                
                VStack(alignment: .trailing, spacing: 2) {
                    if isThisConnected {
                        Button(action: {
                            manager.syncClockAndQueryStatus()
                        }) {
                            Label("Sync", systemImage: "arrow.triangle.2.circlepath")
                                .font(.caption2.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.blue.opacity(0.12))
                                .cornerRadius(8)
                        }
                    } else {
                        Button(action: {
                            if let t = manager.thermostat, let dev = manager.discoveredDevices.first(where: { $0.id == t.id }) {
                                manager.selectAndConnect(to: dev)
                            }
                        }) {
                            Label("Verbinden", systemImage: "antenna.radiowaves.left.and.right")
                                .font(.caption2.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.orange.opacity(0.15))
                                .foregroundColor(.orange)
                                .cornerRadius(8)
                        }
                    }
                    
                    if let syncDate = manager.thermostat?.lastSyncedDate {
                        Text(formatSyncDate(syncDate))
                            .font(.system(size: 9, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding(.horizontal, 4)
            
            if isThisConnected && manager.showSyncCompleteBanner {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                        .font(.subheadline)
                    Text("Übertragung vollständig")
                        .font(.caption.bold())
                        .foregroundColor(.green)
                    Spacer()
                }
                .padding(10)
                .background(Color.green.opacity(0.14))
                .cornerRadius(10)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
            
            if manager.thermostat?.isHoliday == true {
                HStack(spacing: 8) {
                    Image(systemName: "airplane")
                        .foregroundColor(.purple)
                        .font(.subheadline)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Urlaubsmodus aktiv")
                            .font(.caption.bold())
                            .foregroundColor(.purple)
                        if let end = manager.thermostat?.holidayEndDate {
                            Text("Bis \(formatSyncDate(end))")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                    if isThisConnected {
                        Button("Beenden") {
                            manager.cancelHolidayMode()
                        }
                        .font(.caption2.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.purple.opacity(0.18))
                        .foregroundColor(.purple)
                        .cornerRadius(8)
                    }
                }
                .padding(10)
                .background(Color.purple.opacity(0.12))
                .cornerRadius(10)
            }
            
            if !isThisConnected && isWeak, let rssi = discDevice?.rssi {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "wifi.exclamationmark")
                        .foregroundColor(.orange)
                        .font(.subheadline)
                    Text("Schwaches Bluetooth-Signal (\(rssi) dBm). Bitte gehe für eine zuverlässige Verbindung etwas näher an den Heizkörper.")
                        .font(.caption)
                        .foregroundColor(.primary)
                    Spacer()
                }
                .padding(10)
                .background(Color.orange.opacity(0.14))
                .cornerRadius(10)
            }
            
            if isThisConnected && manager.showNoStatusWarning {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                        .font(.subheadline)
                    Text("Keine Status-Rückmeldung vom Thermostat. Halte ggf. das Stellrad am Thermostat 3 Sek. gedrückt bis **PAIR** erscheint und verbinde dich neu.")
                        .font(.caption)
                        .foregroundColor(.primary)
                    Spacer()
                }
                .padding(10)
                .background(Color.orange.opacity(0.14))
                .cornerRadius(10)
            }
        }
    }
    
    private var temperatureControl: some View {
        Group {
            if AppSettingsManager.shared.settings.dialStyle == .circular {
                VStack(spacing: 8) {
                    CircularTemperatureDial(
                        temperature: $currentTemp,
                        isEnabled: manager.isConnected
                    ) { newTemp in
                        manager.setTemperature(newTemp)
                    }
                }
                .padding(.vertical, 16)
                .padding(.horizontal, 16)
                .background(Color(.secondarySystemBackground))
                .cornerRadius(20)
            } else {
                VStack(spacing: 16) {
                    Text("Solltemperatur")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(.secondary)
                    
                    HStack(spacing: 16) {
                        Button(action: {
                            adjustTemperature(by: -0.5)
                        }) {
                            Image(systemName: "minus.circle.fill")
                                .font(.system(size: 44))
                                .foregroundColor(.blue)
                        }
                        
                        VStack(spacing: 4) {
                            HStack(alignment: .firstTextBaseline, spacing: 2) {
                                Text(String(format: "%.1f", currentTemp))
                                    .font(.system(size: 52, weight: .bold, design: .rounded))
                                    .foregroundColor(tempColor)
                                Text("°C")
                                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                                    .foregroundColor(tempColor.opacity(0.85))
                            }
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        }
                        .frame(minWidth: 120, maxWidth: 170)
                        
                        Button(action: {
                            adjustTemperature(by: 0.5)
                        }) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 44))
                                .foregroundColor(.orange)
                        }
                    }
                    
                    Slider(value: $currentTemp, in: 4.5...30.0, step: 0.5) { editing in
                        if !editing {
                            manager.setTemperature(currentTemp)
                        }
                    }
                    .accentColor(tempColor)
                    .padding(.horizontal, 8)
                }
                .padding(.vertical, 20)
                .padding(.horizontal, 16)
                .background(Color(.secondarySystemBackground))
                .cornerRadius(20)
            }
        }
    }
    
    private var presetButtons: some View {
        let comfortVal = manager.thermostat?.comfortTemperature ?? 21.0
        let ecoVal = manager.thermostat?.ecoTemperature ?? 17.0
        return HStack(spacing: 10) {
            PresetButton(title: "Aus (4.5°)", icon: "power", color: .gray) {
                setPreset(4.5)
            }
            PresetButton(title: "Eco (\(String(format: "%.1f", ecoVal))°)", icon: "leaf.fill", color: .green) {
                setPreset(ecoVal)
            }
            PresetButton(title: "Komfort (\(String(format: "%.1f", comfortVal))°)", icon: "flame.fill", color: .orange) {
                setPreset(comfortVal)
            }
            PresetButton(title: "Max (30°)", icon: "sun.max.fill", color: .red) {
                setPreset(30.0)
            }
        }
    }
    
    private var modeSelector: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Betriebsmodus")
                .font(.headline)
            
            HStack(spacing: 10) {
                let isHoliday = (manager.thermostat?.isHoliday ?? false)
                let isAuto = !(manager.thermostat?.isManual ?? true) && !(manager.thermostat?.isBoost ?? false) && !isHoliday
                let isManual = (manager.thermostat?.isManual ?? true) && !(manager.thermostat?.isBoost ?? false) && !isHoliday
                let isBoost = (manager.thermostat?.isBoost ?? false)
                
                Button(action: {
                    manager.setMode(manual: false)
                }) {
                    HStack {
                        Image(systemName: "calendar")
                        Text("Auto")
                    }
                    .font(.subheadline.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(isAuto ? Color.blue : Color(.secondarySystemBackground))
                    .foregroundColor(isAuto ? .white : .primary)
                    .cornerRadius(12)
                }
                
                Button(action: {
                    manager.setMode(manual: true)
                }) {
                    HStack {
                        Image(systemName: "hand.tap")
                        Text("Manuell")
                    }
                    .font(.subheadline.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(isManual ? Color.orange : Color(.secondarySystemBackground))
                    .foregroundColor(isManual ? .white : .primary)
                    .cornerRadius(12)
                }
                
                Button(action: {
                    manager.setBoost(active: !isBoost)
                }) {
                    HStack {
                        Image(systemName: "bolt.fill")
                        Text("Boost")
                    }
                    .font(.subheadline.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(isBoost ? Color.red : Color(.secondarySystemBackground))
                    .foregroundColor(isBoost ? .white : .primary)
                    .cornerRadius(12)
                }
            }
            
            Button(action: {
                showHolidaySheet = true
            }) {
                HStack(spacing: 8) {
                    Image(systemName: "airplane")
                    Text((manager.thermostat?.isHoliday ?? false) ? "Urlaubsmodus aktiv – bearbeiten" : "Urlaubsmodus planen")
                }
                .font(.subheadline.bold())
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background((manager.thermostat?.isHoliday ?? false) ? Color.purple : Color.purple.opacity(0.14))
                .foregroundColor((manager.thermostat?.isHoliday ?? false) ? .white : .purple)
                .cornerRadius(12)
            }
            .disabled(!manager.isConnected)
            .opacity(manager.isConnected ? 1.0 : 0.6)
            
            if let roomName = manager.thermostat?.roomName?.trimmingCharacters(in: .whitespacesAndNewlines),
               !roomName.isEmpty {
                let sameRoomDevices = manager.discoveredDevices.filter {
                    ($0.roomName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? "") == roomName.lowercased()
                        && StoreManager.shared.canAccessDevice($0.id, in: manager.discoveredDevices)
                }
                if sameRoomDevices.count >= 2 {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Auf ganzen Raum „\(roomName)“ anwenden (\(sameRoomDevices.count))", systemImage: "house.fill")
                            .font(.caption.bold())
                            .foregroundColor(.secondary)
                        let roomTemps = sameRoomDevices.compactMap { $0.lastTemperature ?? manager.loadSavedState(for: $0.id)?.targetTemperature }
                        if let minT = roomTemps.min(), let maxT = roomTemps.max(), (maxT - minT) >= 0.5 {
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.caption2)
                                    .foregroundColor(.orange)
                                Text(String(format: NSLocalizedString("Abweichung im Raum (%.1f° – %.1f°)", comment: "Room mismatch in detail"), minT, maxT))
                                    .font(.caption2.bold())
                                    .foregroundColor(.orange)
                                Spacer()
                                Button("Angleichen") {
                                    let target = currentTemp
                                    manager.applyRoomAction(roomName: roomName, label: String(format: "%.1f°C", target), devices: sameRoomDevices) {
                                        $0.setTemperature(target)
                                    }
                                }
                                .font(.caption2.bold())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.orange.opacity(0.18))
                                .foregroundColor(.orange)
                                .cornerRadius(6)
                                .disabled(manager.isRunningScene)
                            }
                            .padding(8)
                            .background(Color.orange.opacity(0.10))
                            .cornerRadius(8)
                        }
                        HStack(spacing: 8) {
                            Button(action: {
                                let target = currentTemp
                                manager.applyRoomAction(roomName: roomName, label: String(format: "%.1f°C", target), devices: sameRoomDevices) {
                                    $0.setTemperature(target)
                                }
                            }) {
                                Text(String(format: "%.1f°C", currentTemp))
                                    .font(.caption.bold())
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(Color.orange.opacity(0.16))
                                    .foregroundColor(.orange)
                                    .cornerRadius(9)
                            }
                            Button(action: {
                                manager.applyRoomAction(roomName: roomName, label: "Boost", devices: sameRoomDevices) { $0.setBoost(active: true) }
                            }) {
                                Text("Boost")
                                    .font(.caption.bold())
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(Color.red.opacity(0.16))
                                    .foregroundColor(.red)
                                    .cornerRadius(9)
                            }
                            Button(action: {
                                manager.applyRoomAction(roomName: roomName, label: "Eco", devices: sameRoomDevices) { $0.setEco() }
                            }) {
                                Text("Eco")
                                    .font(.caption.bold())
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(Color.green.opacity(0.16))
                                    .foregroundColor(.green)
                                    .cornerRadius(9)
                            }
                            Button(action: {
                                manager.applyRoomAction(roomName: roomName, label: "Auto", devices: sameRoomDevices) { $0.setMode(manual: false) }
                            }) {
                                Text("Auto")
                                    .font(.caption.bold())
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(Color.blue.opacity(0.16))
                                    .foregroundColor(.blue)
                                    .cornerRadius(9)
                            }
                        }
                        .disabled(manager.isRunningScene)
                    }
                    .padding(12)
                    .background(Color(.secondarySystemGroupedBackground))
                    .cornerRadius(12)
                }
            }
        }
    }
    
    private var deviceStatusGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Gerätestatus")
                .font(.headline)
            
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                StatusCard(
                    title: "Ventilöffnung",
                    value: "\(manager.thermostat?.effectiveValvePosition ?? 0)%",
                    icon: (manager.thermostat?.isBoost ?? false) ? "flame.fill" : "gauge.with.needle",
                    color: (manager.thermostat?.isBoost ?? false) ? .red : ((manager.thermostat?.effectiveValvePosition ?? 0) > 0 ? .orange : .secondary)
                )
                
                StatusCard(
                    title: "Batterie",
                    value: (manager.thermostat?.isLowBattery ?? false) ? "Schwach" : "Gut",
                    icon: (manager.thermostat?.isLowBattery ?? false) ? "battery.25" : "battery.100",
                    color: (manager.thermostat?.isLowBattery ?? false) ? .red : .green
                )
                
                StatusCard(
                    title: "Tastensperre",
                    value: (manager.thermostat?.isLocked ?? false) ? "Gesperrt" : "Entsperrt",
                    icon: (manager.thermostat?.isLocked ?? false) ? "lock.fill" : "lock.open",
                    color: .blue
                ) {
                    let lockedNow = !(manager.thermostat?.isLocked ?? false)
                    manager.setLock(locked: lockedNow)
                }
                
                StatusCard(
                    title: "Fenster-Offen",
                    value: (manager.thermostat?.isWindowOpen ?? false) ? "Offen" : "Geschlossen",
                    icon: "wind",
                    color: .teal
                )
                
                StatusCard(
                    title: "Urlaubsmodus",
                    value: (manager.thermostat?.isHoliday ?? false) ? "Aktiv" : "Inaktiv",
                    icon: "airplane",
                    color: (manager.thermostat?.isHoliday ?? false) ? .purple : .secondary
                ) {
                    if manager.isConnected {
                        showHolidaySheet = true
                    }
                }
                
                StatusCard(
                    title: "Zeitzone",
                    value: (manager.thermostat?.isSummerTime ?? TimeZone.current.isDaylightSavingTime()) ? "Sommerzeit (MESZ)" : "Winterzeit (MEZ)",
                    icon: (manager.thermostat?.isSummerTime ?? TimeZone.current.isDaylightSavingTime()) ? "sun.max.fill" : "snowflake",
                    color: (manager.thermostat?.isSummerTime ?? TimeZone.current.isDaylightSavingTime()) ? .orange : .blue
                )
                
                StatusCard(
                    title: "Firmware",
                    value: manager.thermostat?.firmwareVersion ?? "v1.20",
                    icon: "cpu",
                    color: .secondary
                )
            }
        }
    }
    
    // MARK: - Raumzuordnung Chips
    
    private var roomChipsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Raumzuordnung")
                .font(.headline)
            
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    let rooms = ["Wohnzimmer", "Schlafzimmer", "Badezimmer", "Küche", "Kinderzimmer", "Büro", "Flur"]
                    let currentRoom = manager.thermostat?.roomName
                    
                    ForEach(rooms, id: \.self) { room in
                        let isSelected = (currentRoom == room)
                        Button(action: {
                            if let id = manager.thermostat?.id {
                                manager.setRoomName(id: id, newRoom: isSelected ? nil : room)
                            }
                        }) {
                            Text(room)
                                .font(.caption.weight(isSelected ? .bold : .medium))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(isSelected ? Color.orange : Color(.secondarySystemBackground))
                                .foregroundColor(isSelected ? .white : .primary)
                                .cornerRadius(16)
                        }
                    }
                }
            }
        }
    }
    
    // MARK: - Hardware Feineinstellungen (Offset, Fenster-Auf, Komfort/Eco)
    
    private var hardwareSettingsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Geräte- & Hardware-Feineinstellungen")
                .font(.headline)
            
            VStack(spacing: 14) {
                // Temperatur-Offset
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("Temperatur-Offset", systemImage: "thermometer.transmission")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(String(format: "%+.1f °C", manager.thermostat?.offsetTemperature ?? 0.0))
                            .font(.subheadline.bold())
                            .foregroundColor(.orange)
                    }
                    
                    Text("Gleicht Abweichungen ab, wenn das Thermostat in einer Nische oder hinter Gardinen montiert ist.")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    
                    HStack(spacing: 12) {
                        Button(action: {
                            let cur = manager.thermostat?.offsetTemperature ?? 0.0
                            manager.setOffsetTemperature(max(-3.5, cur - 0.5))
                        }) {
                            Image(systemName: "minus.circle")
                                .font(.title3)
                        }
                        .disabled(!manager.isConnected || (manager.thermostat?.offsetTemperature ?? 0.0) <= -3.5)
                        
                        Slider(
                            value: Binding(
                                get: { manager.thermostat?.offsetTemperature ?? 0.0 },
                                set: { manager.thermostat?.offsetTemperature = $0 }
                            ),
                            in: -3.5...3.5,
                            step: 0.5
                        ) { editing in
                            if !editing {
                                manager.setOffsetTemperature(manager.thermostat?.offsetTemperature ?? 0.0)
                            }
                        }
                        .accentColor(.orange)
                        .disabled(!manager.isConnected)
                        
                        Button(action: {
                            let cur = manager.thermostat?.offsetTemperature ?? 0.0
                            manager.setOffsetTemperature(min(3.5, cur + 0.5))
                        }) {
                            Image(systemName: "plus.circle")
                                .font(.title3)
                        }
                        .disabled(!manager.isConnected || (manager.thermostat?.offsetTemperature ?? 0.0) >= 3.5)
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemBackground))
                .cornerRadius(14)
                
                // Fenster-Auf-Erkennung
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Fenster-Auf-Erkennung", systemImage: "window.casement")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("\(String(format: "%.1f", manager.thermostat?.windowOpenTemperature ?? 12.0))°C • \(manager.thermostat?.windowOpenDurationMinutes ?? 15) Min")
                            .font(.subheadline.bold())
                            .foregroundColor(.teal)
                    }
                    
                    Text("Regelt das Ventil bei Stoßlüften für die gewählte Dauer ab.")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    
                    HStack(spacing: 12) {
                        Menu {
                            ForEach([5, 10, 15, 20, 25, 30, 45, 60], id: \.self) { min in
                                Button("\(min) Minuten") {
                                    manager.setWindowOpenConfig(
                                        temperature: manager.thermostat?.windowOpenTemperature ?? 12.0,
                                        durationMinutes: min
                                    )
                                }
                            }
                        } label: {
                            HStack {
                                Image(systemName: "clock")
                                Text("\(manager.thermostat?.windowOpenDurationMinutes ?? 15) Min")
                            }
                            .font(.caption.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.teal.opacity(0.12))
                            .foregroundColor(.teal)
                            .cornerRadius(8)
                        }
                        .disabled(!manager.isConnected)
                        
                        Menu {
                            ForEach([8.0, 10.0, 12.0, 14.0, 16.0], id: \.self) { t in
                                Button(String(format: "%.1f °C", t)) {
                                    manager.setWindowOpenConfig(
                                        temperature: t,
                                        durationMinutes: manager.thermostat?.windowOpenDurationMinutes ?? 15
                                    )
                                }
                            }
                        } label: {
                            HStack {
                                Image(systemName: "thermometer.snowflake")
                                Text(String(format: "%.1f °C", manager.thermostat?.windowOpenTemperature ?? 12.0))
                            }
                            .font(.caption.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.teal.opacity(0.12))
                            .foregroundColor(.teal)
                            .cornerRadius(8)
                        }
                        .disabled(!manager.isConnected)
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemBackground))
                .cornerRadius(14)
                
                // Komfort- und Eco-Temperaturen
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Komfort (☀️) & Eco (🌙)", systemImage: "sun.and.horizon")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("☀️ \(String(format: "%.1f", manager.thermostat?.comfortTemperature ?? 21.0))° • 🌙 \(String(format: "%.1f", manager.thermostat?.ecoTemperature ?? 17.0))°")
                            .font(.subheadline.bold())
                            .foregroundColor(.orange)
                    }
                    
                    Text("Individuelle Wohlfühl- und Absenktemperaturen für die Schnellwahltasten.")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    
                    HStack(spacing: 12) {
                        Menu {
                            ForEach([19.0, 20.0, 20.5, 21.0, 21.5, 22.0, 22.5, 23.0, 24.0], id: \.self) { c in
                                Button(String(format: "Komfort: %.1f °C", c)) {
                                    manager.setComfortEcoConfig(
                                        comfort: c,
                                        eco: manager.thermostat?.ecoTemperature ?? 17.0
                                    )
                                }
                            }
                        } label: {
                            HStack {
                                Image(systemName: "flame.fill")
                                Text("Komfort: \(String(format: "%.1f", manager.thermostat?.comfortTemperature ?? 21.0))°")
                            }
                            .font(.caption.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.orange.opacity(0.15))
                            .foregroundColor(.orange)
                            .cornerRadius(8)
                        }
                        .disabled(!manager.isConnected)
                        
                        Menu {
                            ForEach([15.0, 16.0, 16.5, 17.0, 17.5, 18.0, 18.5], id: \.self) { e in
                                Button(String(format: "Eco: %.1f °C", e)) {
                                    manager.setComfortEcoConfig(
                                        comfort: manager.thermostat?.comfortTemperature ?? 21.0,
                                        eco: e
                                    )
                                }
                            }
                        } label: {
                            HStack {
                                Image(systemName: "leaf.fill")
                                Text("Eco: \(String(format: "%.1f", manager.thermostat?.ecoTemperature ?? 17.0))°")
                            }
                            .font(.caption.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.green.opacity(0.15))
                            .foregroundColor(.green)
                            .cornerRadius(8)
                        }
                        .disabled(!manager.isConnected)
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemBackground))
                .cornerRadius(14)
            }
        }
    }
    
    // MARK: - Tab 2: Wochenprogramm (Schedule)
    
    private var scheduleView: some View {
        VStack(spacing: 16) {
            // Vorlagen & Kopiermaske öffnen Button
            Button(action: {
                showTemplateSheet = true
            }) {
                HStack(spacing: 8) {
                    Image(systemName: "wand.and.stars")
                    Text("Vorlagen & Kopiermaske öffnen")
                }
                .font(.subheadline.bold())
                .foregroundColor(.orange)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Color.orange.opacity(0.12))
                .cornerRadius(12)
            }
            
            // Wochentags-Auswahl (Mo..So)
            dayPickerBar
            
            // 24-Stunden Übersichtsgraph (wie in Original-App)
            ScheduleTimelineView(slots: editingSlots)
            
            // Liste der Zeitabschnitte für den gewählten Tag
            slotsSection
            
            // Aktionen zum Kopieren & Übertragen
            scheduleActionsSection
        }
        .padding(.horizontal)
        .padding(.bottom, 24)
    }
    
    private var dayPickerBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(0..<7, id: \.self) { idx in
                    let isSelected = (selectedDay == idx)
                    let hasDraft = (draftSchedules[idx] != nil)
                    Button(action: {
                        selectedDay = idx
                        loadSchedule(for: idx)
                    }) {
                        VStack(spacing: 4) {
                            Text(DaySchedule.dayShortNames[idx])
                                .font(.subheadline.bold())
                            Circle()
                                .fill(hasDraft ? Color.blue : (isSelected ? Color.orange : Color.clear))
                                .frame(width: 5, height: 5)
                        }
                        .frame(minWidth: 42, maxWidth: .infinity, minHeight: 50)
                        .background(isSelected ? Color.orange.opacity(0.18) : (hasDraft ? Color.blue.opacity(0.12) : Color(.secondarySystemBackground)))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(hasDraft && !isSelected ? Color.blue.opacity(0.45) : Color.clear, lineWidth: 1)
                        )
                        .foregroundColor(isSelected ? .orange : (hasDraft ? .blue : .primary))
                        .cornerRadius(12)
                    }
                }
            }
            .padding(.horizontal, 4)
        }
    }
    
    private var slotsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Heizzeiten für \(DaySchedule.dayNames[selectedDay])")
                        .font(.headline)
                    Text("\(editingSlots.count) von max. 7 Abschnitten")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                if manager.isFetchingSchedule {
                    ProgressView()
                        .scaleEffect(0.8)
                        .padding(.trailing, 4)
                } else if manager.isConnected {
                    Button(action: {
                        manager.querySchedule(dayIndex: selectedDay)
                    }) {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline)
                            .foregroundColor(.orange)
                            .padding(6)
                            .background(Color.orange.opacity(0.12))
                            .clipShape(Circle())
                    }
                }
                
                Button(action: {
                    showingAddSlotSheet = true
                }) {
                    Label("Hinzufügen", systemImage: "plus.circle.fill")
                        .font(.subheadline.bold())
                        .foregroundColor(.orange)
                }
                .disabled(editingSlots.count >= 7)
            }
            
            ForEach(editingSlots.indices, id: \.self) { i in
                let startTime = (i == 0) ? "00:00" : editingSlots[i - 1].formattedEndTime
                let endTime = editingSlots[i].formattedEndTime
                let isLast = (i == editingSlots.count - 1)
                
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(i == 0 ? "Start ab 00:00 Uhr" : (isLast ? "Abschluss bis 24:00 Uhr" : "Abschnitt \(i + 1)"))
                                .font(.caption2.bold())
                                .foregroundColor(.secondary)
                            
                            Text("Von \(startTime) bis \(endTime) Uhr")
                                .font(.headline.bold())
                        }
                        
                        Spacer()
                        
                        Text("\(String(format: "%.1f", editingSlots[i].temperature))°C")
                            .font(.title3.bold())
                            .foregroundColor(colorForTemp(editingSlots[i].temperature))
                    }
                    
                    Divider()
                    
                    HStack(spacing: 8) {
                        if !isLast {
                            // Uhrzeit direkt bearbeiten
                            Button(action: {
                                activeSlotIndexForTimeEdit = i
                                showingTimeEditSheet = true
                            }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "clock")
                                    Text("Bis \(endTime)")
                                }
                                .font(.caption.bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(Color.orange.opacity(0.16))
                                .foregroundColor(.orange)
                                .cornerRadius(8)
                            }
                            
                            // Schnelltasten -30 / +30 Min
                            HStack(spacing: 4) {
                                Button(action: { stepSlotTime(index: i, deltaMinutes: -30) }) {
                                    Image(systemName: "minus.circle")
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                }
                                Button(action: { stepSlotTime(index: i, deltaMinutes: 30) }) {
                                    Image(systemName: "plus.circle")
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                }
                            }
                        } else {
                            Text("Endet um 24:00 Uhr")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        
                        Spacer()
                        
                        // Temperatur Stepper
                        Stepper(
                            "",
                            value: Binding(
                                get: {
                                    guard i < editingSlots.count else { return 20.0 }
                                    return editingSlots[i].temperature
                                },
                                set: { newVal in
                                    guard i < editingSlots.count else { return }
                                    editingSlots[i].temperature = newVal
                                    draftSchedules[selectedDay] = editingSlots
                                }
                            ),
                            in: 4.5...30.0,
                            step: 0.5
                        )
                        .labelsHidden()
                        
                        if editingSlots.count > 1 && !isLast {
                            Button(action: {
                                removeSlot(at: i)
                            }) {
                                Image(systemName: "trash")
                                    .foregroundColor(.red.opacity(0.85))
                                    .font(.subheadline)
                                    .padding(.leading, 4)
                            }
                        }
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemBackground))
                .cornerRadius(14)
            }
        }
    }
    
    private var scheduleActionsSection: some View {
        let isBusy = manager.isSendingScheduleBatch
        let canSend = manager.isConnected && !isBusy
        let draftCount = draftSchedules.count
        return VStack(spacing: 12) {
            if !manager.isConnected {
                HStack(spacing: 8) {
                    Image(systemName: "antenna.radiowaves.left.and.right.slash")
                        .foregroundColor(.orange)
                    Text("Thermostat nicht verbunden – bitte zuerst verbinden, um das Wochenprogramm zu übertragen.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .padding(10)
                .background(Color.orange.opacity(0.12))
                .cornerRadius(10)
            }
            
            Button(action: {
                saveDraftSchedules()
            }) {
                HStack(spacing: 8) {
                    if isBusy {
                        ProgressView()
                            .tint(.white)
                        Text("Übertrage \(min(manager.scheduleBatchCompleted + 1, max(1, manager.scheduleBatchTotal)))/\(max(1, manager.scheduleBatchTotal))...")
                    } else if draftCount > 1 {
                        Image(systemName: "arrow.up.circle.fill")
                        Text("Alle \(draftCount) geänderten Tage speichern")
                    } else {
                        Image(systemName: "arrow.up.circle.fill")
                        Text("Auf Thermostat speichern")
                    }
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding()
                .background(canSend ? Color.orange : Color(.systemGray3))
                .foregroundColor(.white)
                .cornerRadius(14)
            }
            .disabled(!canSend)
            
            HStack(spacing: 12) {
                Button(action: copyToWeekdays) {
                    Text("Auf Mo–Fr kopieren")
                        .font(.footnote.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(10)
                        .background(Color(.secondarySystemBackground))
                        .cornerRadius(10)
                }
                .disabled(!canSend)
                
                Button(action: copyToAllDays) {
                    Text("Auf alle Tage kopieren")
                        .font(.footnote.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(10)
                        .background(Color(.secondarySystemBackground))
                        .cornerRadius(10)
                }
                .disabled(!canSend)
            }
            .opacity(canSend ? 1.0 : 0.5)
        }
        .padding(.top, 8)
    }
    
    // MARK: - Schedule Helpers
    
    private func loadSchedule(for day: Int) {
        if let draft = draftSchedules[day] {
            editingSlots = draft
            return
        }
        
        if let schedule = manager.thermostat?.weeklySchedule.first(where: { $0.dayIndex == day }) {
            editingSlots = schedule.slots
        } else {
            editingSlots = DaySchedule.defaultSchedule(for: day).slots
        }
        
        // Fragt das Live-Profil vom Thermostat ab, falls verbunden und gerade keine Mehrtages-Übertragung läuft
        if manager.isConnected && !manager.isSendingScheduleBatch {
            manager.querySchedule(dayIndex: day)
        }
    }
    
    private func updateSlotTime(index: Int, newHour: Int, newMinute: Int) {
        guard index < editingSlots.count - 1 else { return }
        
        let prevEndTotal = (index == 0) ? 0 : (editingSlots[index - 1].endHour * 60 + editingSlots[index - 1].endMinute)
        let newEndTotal = newHour * 60 + newMinute
        
        guard newEndTotal > prevEndTotal && newEndTotal < 1440 else { return }
        
        editingSlots[index].endHour = newHour
        editingSlots[index].endMinute = newMinute
        
        // Nachfolgende Slots prüfen, ob sie hinter der neuen Endzeit liegen
        for nextIdx in (index + 1)..<(editingSlots.count - 1) {
            let nextTotal = editingSlots[nextIdx].endHour * 60 + editingSlots[nextIdx].endMinute
            if nextTotal <= newEndTotal {
                let adjustedTotal = min(1430, newEndTotal + (nextIdx - index) * 30)
                editingSlots[nextIdx].endHour = adjustedTotal / 60
                editingSlots[nextIdx].endMinute = (adjustedTotal % 60) / 10 * 10
            }
        }
        draftSchedules[selectedDay] = editingSlots
    }
    
    private func stepSlotTime(index: Int, deltaMinutes: Int) {
        guard index < editingSlots.count - 1 else { return }
        let currentTotal = editingSlots[index].endHour * 60 + editingSlots[index].endMinute
        let newTotal = currentTotal + deltaMinutes
        guard newTotal > 0 && newTotal < 1440 else { return }
        let newHour = newTotal / 60
        let newMinute = (newTotal % 60) / 10 * 10
        updateSlotTime(index: index, newHour: newHour, newMinute: newMinute)
    }
    
    private func handleAddSlot(endHour: Int, endMinute: Int, temperature: Double) {
        guard editingSlots.count < 7 else { return }
        let targetTotal = endHour * 60 + endMinute
        guard targetTotal > 0 && targetTotal < 1440 else { return }
        
        if let last = editingSlots.last, last.endHour == 24 {
            let prevEnd = (editingSlots.count >= 2) ? (editingSlots[editingSlots.count - 2].endHour * 60 + editingSlots[editingSlots.count - 2].endMinute) : 0
            if targetTotal > prevEnd {
                let newSlot = ScheduleSlot(endHour: endHour, endMinute: endMinute, temperature: temperature)
                editingSlots.insert(newSlot, at: editingSlots.count - 1)
                draftSchedules[selectedDay] = editingSlots
                return
            }
        }
        
        editingSlots.append(ScheduleSlot(endHour: endHour, endMinute: endMinute, temperature: temperature))
        if editingSlots.last?.endHour != 24 {
            let lastTemp = editingSlots.first?.temperature ?? 17.0
            editingSlots.append(ScheduleSlot(endHour: 24, endMinute: 0, temperature: lastTemp))
        }
        draftSchedules[selectedDay] = editingSlots
    }
    
    private func removeSlot(at index: Int) {
        guard editingSlots.count > 1 else { return }
        guard index < editingSlots.count - 1 else { return }
        editingSlots.remove(at: index)
        if editingSlots.last?.endHour != 24 {
            editingSlots[editingSlots.count - 1].endHour = 24
            editingSlots[editingSlots.count - 1].endMinute = 0
        }
        draftSchedules[selectedDay] = editingSlots
    }
    
    private func copyToWeekdays() {
        for day in 0...4 {
            draftSchedules.removeValue(forKey: day)
        }
        manager.sendSchedules((0...4).map { ($0, editingSlots) })
    }
    
    private func copyToAllDays() {
        draftSchedules.removeAll()
        manager.sendSchedules((0...6).map { ($0, editingSlots) })
    }
    
    private func saveDraftSchedules() {
        if !draftSchedules.isEmpty {
            let batch = draftSchedules.keys.sorted().compactMap { key in
                draftSchedules[key].map { (key, $0) }
            }
            draftSchedules.removeAll()
            manager.sendSchedules(batch)
        } else {
            manager.sendSchedules([(selectedDay, editingSlots)])
        }
    }
    
    private func executePendingLeaveAction() {
        let action = pendingLeaveAction
        pendingLeaveAction = nil
        switch action {
        case .switchToControlTab:
            selectedTab = 0
        case .dismissView:
            presentationMode.wrappedValue.dismiss()
        case .none:
            break
        }
    }
    
    // MARK: - Allgemeine Helpers
    
    private func adjustTemperature(by delta: Double) {
        currentTemp = max(4.5, min(30.0, currentTemp + delta))
        manager.setTemperature(currentTemp)
    }
    
    private func setPreset(_ temp: Double) {
        currentTemp = temp
        manager.setTemperature(temp)
    }
    
    private var tempColor: Color {
        colorForTemp(currentTemp)
    }
    
    private func colorForTemp(_ temp: Double) -> Color {
        if temp <= 5.0 { return .gray }
        if temp < 19.0 { return .blue }
        if temp < 23.0 { return .orange }
        return .red
    }
    
    private func formatSyncDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.dateFormat = "dd.MM., HH:mm"
        return formatter.string(from: date)
    }
}

// MARK: - UI Hilfs-Views

struct PresetButton: View {
    let title: String
    let icon: String
    let color: Color
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 16))
                Text(title)
                    .font(.caption2)
                    .fontWeight(.medium)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(color.opacity(0.14))
            .foregroundColor(color)
            .cornerRadius(10)
        }
    }
}

struct StatusCard: View {
    let title: String
    let value: String
    let icon: String
    let color: Color
    var onTap: (() -> Void)? = nil
    
    var body: some View {
        Button(action: {
            onTap?()
        }) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundColor(color)
                    .frame(width: 28)
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    Text(value)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer()
            }
            .padding(12)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Visuelle 24-Stunden Temperaturkurve (wie Original-App)

struct ScheduleTimelineView: View {
    let slots: [ScheduleSlot]
    
    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                let totalMinutes = 1440.0
                HStack(spacing: 1.5) {
                    ForEach(slots.indices, id: \.self) { i in
                        let startMin = (i == 0) ? 0.0 : Double(slots[i - 1].endHour * 60 + slots[i - 1].endMinute)
                        let endMin = Double(slots[i].endHour * 60 + slots[i].endMinute)
                        let duration = max(0.0, endMin - startMin)
                        let widthRatio = duration / totalMinutes
                        let width = max(3.0, (geo.size.width - CGFloat(slots.count - 1) * 1.5) * CGFloat(widthRatio))
                        
                        VStack(spacing: 2) {
                            Text("\(String(format: "%.1f", slots[i].temperature))°")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.white)
                                .minimumScaleFactor(0.7)
                                .lineLimit(1)
                        }
                        .frame(width: width, height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(colorFor(slots[i].temperature))
                        )
                    }
                }
            }
            .frame(height: 32)
            
            // Zeitleiste 00 - 06 - 12 - 18 - 24
            HStack {
                Text("00:00")
                Spacer()
                Text("06:00")
                Spacer()
                Text("12:00")
                Spacer()
                Text("18:00")
                Spacer()
                Text("24:00")
            }
            .font(.caption2)
            .foregroundColor(.secondary)
            .padding(.horizontal, 2)
        }
        .padding(12)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(12)
    }
    
    private func colorFor(_ temp: Double) -> Color {
        if temp <= 17.0 { return Color.blue.opacity(0.85) }
        if temp < 20.0 { return Color.teal }
        if temp < 22.0 { return Color.orange }
        return Color.red.opacity(0.85)
    }
}

// MARK: - Dialog zum Bearbeiten der Endzeit

struct SlotTimeEditSheet: View {
    @Binding var isPresented: Bool
    let slotIndex: Int
    let minHour: Int
    let minMinute: Int
    let maxHour: Int
    let maxMinute: Int
    @State var selectedHour: Int
    @State var selectedMinute: Int
    var onSave: (Int, Int) -> Void
    
    let minuteOptions = [0, 10, 20, 30, 40, 50]
    
    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Endzeit für Abschnitt \(slotIndex + 1)")) {
                    HStack {
                        Picker("Stunde", selection: $selectedHour) {
                            ForEach(minHour...maxHour, id: \.self) { h in
                                Text(String(format: "%02d Uhr", h)).tag(h)
                            }
                        }
                        .pickerStyle(.wheel)
                        
                        Picker("Minute", selection: $selectedMinute) {
                            ForEach(minuteOptions, id: \.self) { m in
                                Text(String(format: "%02d Min", m)).tag(m)
                            }
                        }
                        .pickerStyle(.wheel)
                    }
                    .frame(height: 140)
                }
                
                Section {
                    HStack {
                        Text("Ausgewählte Endzeit:")
                        Spacer()
                        Text(String(format: "%02d:%02d Uhr", selectedHour, selectedMinute))
                            .font(.headline)
                            .foregroundColor(.orange)
                    }
                }
            }
            .navigationTitle("Endzeit anpassen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Abbrechen") {
                        isPresented = false
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Fertig") {
                        onSave(selectedHour, selectedMinute)
                        isPresented = false
                    }
                    .bold()
                }
            }
        }
    }
}

// MARK: - Dialog zum Hinzufügen einer Heizphase

struct AddSlotSheet: View {
    @Binding var isPresented: Bool
    let startHour: Int
    let startMinute: Int
    @State var endHour: Int
    @State var endMinute: Int
    @State var temperature: Double = 20.5
    var onAdd: (Int, Int, Double) -> Void
    
    let minuteOptions = [0, 10, 20, 30, 40, 50]
    
    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Zeitraum der Heizphase")) {
                    HStack {
                        Text("Start ab:")
                        Spacer()
                        Text(String(format: "%02d:%02d Uhr", startHour, startMinute))
                            .font(.subheadline.bold())
                            .foregroundColor(.secondary)
                    }
                    
                    HStack {
                        Picker("Ende Stunde", selection: $endHour) {
                            ForEach(min(24, startHour + 1)...24, id: \.self) { h in
                                Text(String(format: "%02d Uhr", h)).tag(h)
                            }
                        }
                        .pickerStyle(.wheel)
                        
                        Picker("Ende Minute", selection: $endMinute) {
                            ForEach(minuteOptions, id: \.self) { m in
                                Text(String(format: "%02d Min", m)).tag(m)
                            }
                        }
                        .pickerStyle(.wheel)
                    }
                    .frame(height: 140)
                }
                
                Section(header: Text("Zieltemperatur")) {
                    HStack {
                        Text("Temperatur:")
                        Spacer()
                        Text(String(format: "%.1f°C", temperature))
                            .font(.title3.bold())
                            .foregroundColor(.orange)
                        Stepper("", value: $temperature, in: 4.5...30.0, step: 0.5)
                            .labelsHidden()
                    }
                    
                    HStack(spacing: 8) {
                        ForEach([17.0, 19.0, 20.5, 21.0, 22.0], id: \.self) { temp in
                            Button("\(String(format: "%.1f", temp))°") {
                                temperature = temp
                            }
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(temperature == temp ? Color.orange : Color(.secondarySystemBackground))
                            .foregroundColor(temperature == temp ? .white : .primary)
                            .cornerRadius(8)
                        }
                    }
                }
            }
            .navigationTitle("Heizphase hinzufügen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Abbrechen") {
                        isPresented = false
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Hinzufügen") {
                        onAdd(endHour, endMinute, temperature)
                        isPresented = false
                    }
                    .bold()
                }
            }
        }
    }
}

/// Sheet zur Wiederherstellung eines einzelnen Thermostats aus einer vorherigen Sicherung
struct SingleDeviceRestoreSheet: View {
    let thermostatId: UUID
    let thermostatName: String
    let manager: ThermostatManager
    let onRestored: (String) -> Void
    @Environment(\.presentationMode) var presentationMode
    @ObservedObject var backupManager = BackupManager.shared
    
    @State private var candidateToRestore: (backup: AppBackup, item: ThermostatBackupItem)? = nil
    
    var relevantSnapshots: [(backup: AppBackup, item: ThermostatBackupItem)] {
        var list: [(AppBackup, ThermostatBackupItem)] = []
        for b in backupManager.backups {
            if let item = b.items.first(where: { $0.id == thermostatId }) {
                list.append((b, item))
            } else if b.scope == .singleDevice, let item = b.items.first {
                if item.displayName.localizedCaseInsensitiveCompare(thermostatName) == .orderedSame {
                    list.append((b, item))
                }
            } else if let item = b.items.first(where: { $0.displayName.localizedCaseInsensitiveCompare(thermostatName) == .orderedSame }) {
                list.append((b, item))
            }
        }
        return list
    }
    
    var body: some View {
        NavigationView {
            List {
                Section(header: Text("Sicherungsstände für '\(thermostatName)'")) {
                    if relevantSnapshots.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.title2)
                                .foregroundColor(.secondary)
                            Text("Keine vorherigen Sicherungen für dieses Thermostat gefunden")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                    } else {
                        ForEach(relevantSnapshots.indices, id: \.self) { idx in
                            let entry = relevantSnapshots[idx]
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    HStack(spacing: 6) {
                                        Image(systemName: entry.backup.deviceType.iconName)
                                            .foregroundColor(.blue)
                                            .font(.caption)
                                        Text(entry.backup.title)
                                            .font(.headline)
                                    }
                                    Spacer()
                                    Text(String(format: "%.1f°C", entry.item.targetTemperature))
                                        .font(.subheadline.bold())
                                        .foregroundColor(.orange)
                                }
                                
                                HStack(spacing: 8) {
                                    Text(entry.backup.formattedDate)
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                    Text("•")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                    Text(entry.item.isBoost ? "Boost" : (entry.item.isManual ? "Manuell" : "Auto"))
                                        .font(.caption2.bold())
                                        .foregroundColor(.blue)
                                }
                                
                                Button(action: {
                                    candidateToRestore = entry
                                }) {
                                    Label("Diesen Stand wiederherstellen", systemImage: "arrow.counterclockwise")
                                        .font(.caption.bold())
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7)
                                        .background(Color.orange.opacity(0.12))
                                        .foregroundColor(.orange)
                                        .cornerRadius(8)
                                }
                                .padding(.top, 4)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Sicherung einspielen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Schließen") {
                        presentationMode.wrappedValue.dismiss()
                    }
                }
            }
            .alert("Stand wiederherstellen?", isPresented: Binding(
                get: { candidateToRestore != nil },
                set: { if !$0 { candidateToRestore = nil } }
            )) {
                Button("Abbrechen", role: .cancel) { candidateToRestore = nil }
                Button("Wiederherstellen") {
                    if let entry = candidateToRestore {
                        manager.restoreSingleThermostat(from: entry.item)
                        presentationMode.wrappedValue.dismiss()
                        onRestored("'\(entry.item.displayName)' wurde auf den Stand vom \(entry.backup.formattedDate) zurückgesetzt!")
                    }
                    candidateToRestore = nil
                }
            } message: {
                if let entry = candidateToRestore {
                    Text("Möchtest du das Wochenprogramm und die Einstellungen vom \(entry.backup.formattedDate) für '\(entry.item.displayName)' übernehmen?")
                } else {
                    Text("Möchtest du diese Sicherung einspielen?")
                }
            }
        }
    }
}

/// Konfigurations-Sheet für den eQ-3 Urlaubs- & Abwesenheitsmodus (0x40)
struct HolidayModeSheet: View {
    @ObservedObject var manager: ThermostatManager
    @Environment(\.presentationMode) var presentationMode
    
    @State private var temperature: Double = 16.0
    @State private var planForLater: Bool = false
    @State private var startDate: Date = Calendar.current.date(byAdding: .day, value: 3, to: Date()) ?? Date().addingTimeInterval(259200)
    @State private var endDate: Date = Calendar.current.date(byAdding: .day, value: 2, to: Date()) ?? Date().addingTimeInterval(172800)
    
    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Zieltemperatur")) {
                    HStack {
                        Text("\(String(format: "%.1f", temperature)) °C")
                            .font(.title2.bold())
                            .foregroundColor(.purple)
                        Spacer()
                        Stepper("", value: $temperature, in: 4.5...30.0, step: 0.5)
                            .labelsHidden()
                    }
                }
                
                Section(
                    header: Text("Rückkehrdatum & Uhrzeit"),
                    footer: Text("Nach Ablauf wechselt das Thermostat automatisch zurück in das Wochenprogramm (Auto).")
                ) {
                    HStack(spacing: 8) {
                        presetChip("+2 Tage", days: 2)
                        presetChip("+7 Tage", days: 7)
                        presetChip("+14 Tage", days: 14)
                    }
                    .padding(.vertical, 4)
                    
                    DatePicker(
                        "Bis",
                        selection: $endDate,
                        in: Date()...(Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date().addingTimeInterval(31536000)),
                        displayedComponents: [.date, .hourAndMinute]
                    )
                }
                
                Section(header: Text("Später vormerken (Erinnerung)")) {
                    Toggle("Für später vormerken (mit Erinnerung)", isOn: $planForLater)
                    if planForLater {
                        DatePicker(
                            "Start",
                            selection: $startDate,
                            in: Date()...(Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date().addingTimeInterval(31536000)),
                            displayedComponents: [.date, .hourAndMinute]
                        )
                        .onChange(of: startDate) { newStart in
                            if endDate <= newStart {
                                endDate = newStart.addingTimeInterval(86400)
                            }
                        }
                    }
                }
                
                Section {
                    if planForLater {
                        Button(action: {
                            let targetIds = manager.thermostat.map { [$0.id] } ?? []
                            let title = manager.thermostat?.displayName ?? "Urlaub"
                            let planned = PlannedHoliday(
                                title: title,
                                startDate: startDate,
                                endDate: endDate,
                                temperature: temperature,
                                deviceIds: targetIds,
                                reminderScheduled: true
                            )
                            HeatingHistoryStore.shared.savePlannedHoliday(planned)
                            presentationMode.wrappedValue.dismiss()
                        }) {
                            HStack {
                                Spacer()
                                Image(systemName: "bell.badge.fill")
                                Text("Urlaub mit Erinnerung vormerken")
                                    .fontWeight(.bold)
                                Spacer()
                            }
                            .foregroundColor(.white)
                        }
                        .listRowBackground(Color.orange)
                    } else {
                        Button(action: {
                            manager.setHolidayMode(temperature: temperature, until: endDate)
                            presentationMode.wrappedValue.dismiss()
                        }) {
                            HStack {
                                Spacer()
                                Image(systemName: "airplane")
                                Text("Urlaubsmodus aktivieren")
                                    .fontWeight(.bold)
                                Spacer()
                            }
                            .foregroundColor(.white)
                        }
                        .listRowBackground(Color.purple)
                        .disabled(!manager.isConnected)
                    }
                    
                    if manager.thermostat?.isHoliday == true {
                        Button(role: .destructive, action: {
                            manager.cancelHolidayMode()
                            presentationMode.wrappedValue.dismiss()
                        }) {
                            HStack {
                                Spacer()
                                Text("Urlaubsmodus beenden")
                                Spacer()
                            }
                        }
                        .disabled(!manager.isConnected)
                    }
                }
            }
            .navigationTitle("Urlaubsmodus")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Abbrechen") {
                        presentationMode.wrappedValue.dismiss()
                    }
                }
            }
            .onAppear {
                if let t = manager.thermostat, t.isHoliday {
                    temperature = t.targetTemperature
                    if let d = t.holidayEndDate, d > Date() {
                        endDate = d
                    }
                } else if let eco = manager.thermostat?.ecoTemperature {
                    temperature = min(eco, 17.0)
                }
            }
        }
    }
    
    private func presetChip(_ label: LocalizedStringKey, days: Int) -> some View {
        Button(action: {
            if let d = Calendar.current.date(byAdding: .day, value: days, to: Date()) {
                endDate = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: d) ?? d
            }
        }) {
            Text(label)
                .font(.caption.bold())
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.purple.opacity(0.14))
                .foregroundColor(.purple)
                .cornerRadius(8)
        }
        .buttonStyle(.borderless)
    }
}
