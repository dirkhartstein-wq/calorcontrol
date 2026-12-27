import SwiftUI

/// Verwaltung eigener Heizszenen & vorgemerkter Urlaube inkl. iOS-Erinnerung
public struct CustomScenesView: View {
    @ObservedObject var manager: ThermostatManager
    @ObservedObject private var historyStore = HeatingHistoryStore.shared
    @StateObject private var store = StoreManager.shared
    @Environment(\.presentationMode) var presentationMode
    
    @State private var editingScene: CustomHeatingScene? = nil
    @State private var showNewSceneEditor = false
    @State private var showHolidayEditor = false
    
    public init(manager: ThermostatManager) {
        self.manager = manager
    }
    
    private var accessibleDevices: [DiscoveredDevice] {
        manager.discoveredDevices.filter {
            store.canAccessDevice($0.id, in: manager.discoveredDevices)
        }
    }
    
    public static func color(for name: String) -> Color {
        switch name {
        case "green": return .green
        case "blue": return .blue
        case "purple": return .purple
        case "red": return .red
        case "teal": return .teal
        case "pink": return .pink
        case "indigo": return .indigo
        default: return .orange
        }
    }
    
    public var body: some View {
        NavigationView {
            List {
                // MARK: - Eigene Szenen
                Section(
                    header: Text("Eigene Szenen"),
                    footer: Text("Eigene Szenen erscheinen oben in der Szenen-Leiste und lassen sich auch per Siri („Eigene Szene mit CalorControl starten“) auslösen.")
                ) {
                    if historyStore.customScenes.isEmpty {
                        Text("Noch keine eigenen Szenen angelegt.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(historyStore.customScenes) { scene in
                            let tint = Self.color(for: scene.colorName)
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle()
                                        .fill(tint.opacity(0.16))
                                        .frame(width: 36, height: 36)
                                    Image(systemName: scene.iconName)
                                        .foregroundColor(tint)
                                        .font(.subheadline.bold())
                                }
                                
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(scene.name)
                                        .font(.subheadline.bold())
                                    Text("\(scene.rules.count) \(scene.rules.count == 1 ? "Raum" : "Räume")")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    editingScene = scene
                                }
                                
                                Spacer()
                                
                                Button(action: {
                                    manager.runCustomScene(scene, accessibleDevices: accessibleDevices)
                                    presentationMode.wrappedValue.dismiss()
                                }) {
                                    Label("Start", systemImage: "play.fill")
                                        .font(.caption.bold())
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(tint.opacity(0.16))
                                        .foregroundColor(tint)
                                        .cornerRadius(8)
                                }
                                .buttonStyle(.borderless)
                                .disabled(manager.isRunningScene || accessibleDevices.isEmpty)
                            }
                            .padding(.vertical, 2)
                        }
                        .onDelete { offsets in
                            for idx in offsets {
                                historyStore.deleteCustomScene(id: historyStore.customScenes[idx].id)
                            }
                        }
                    }
                    
                    Button(action: { showNewSceneEditor = true }) {
                        Label("Neue Szene erstellen", systemImage: "plus.circle.fill")
                            .foregroundColor(.orange)
                            .font(.subheadline.bold())
                    }
                    .disabled(accessibleDevices.isEmpty)
                }
                
                // MARK: - Urlaubs-Planer
                Section(
                    header: Text("Urlaubs-Planer"),
                    footer: Text("Vorgemerkte Urlaube erinnern dich pünktlich zum Abreisetag per iOS-Mitteilung, damit du sie zu Hause per Bluetooth übertragen kannst.")
                ) {
                    if historyStore.plannedHolidays.isEmpty {
                        Text("Keine Urlaube vorgemerkt.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(historyStore.plannedHolidays) { holiday in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Image(systemName: "airplane")
                                        .foregroundColor(.purple)
                                    Text(holiday.title)
                                        .font(.subheadline.bold())
                                    Spacer()
                                    if holiday.reminderScheduled {
                                        Image(systemName: "bell.fill")
                                            .font(.caption)
                                            .foregroundColor(.orange)
                                    }
                                    Text(String(format: "%.1f °C", holiday.temperature))
                                        .font(.caption.bold())
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Color.purple.opacity(0.15))
                                        .foregroundColor(.purple)
                                        .cornerRadius(6)
                                }
                                
                                Text("\(formattedDate(holiday.startDate)) – \(formattedDate(holiday.endDate))")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                
                                HStack {
                                    Text(holiday.deviceIds.isEmpty ? "Alle Thermostate" : "\(holiday.deviceIds.count) \(holiday.deviceIds.count == 1 ? "Thermostat" : "Thermostate")")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                    Spacer()
                                    Button(action: {
                                        manager.activatePlannedHoliday(holiday, accessibleDevices: accessibleDevices)
                                        presentationMode.wrappedValue.dismiss()
                                    }) {
                                        Label("Jetzt übertragen", systemImage: "arrow.up.circle.fill")
                                            .font(.caption.bold())
                                            .foregroundColor(.purple)
                                    }
                                    .buttonStyle(.borderless)
                                    .disabled(manager.isRunningScene || accessibleDevices.isEmpty)
                                }
                            }
                            .padding(.vertical, 3)
                        }
                        .onDelete { offsets in
                            for idx in offsets {
                                historyStore.deletePlannedHoliday(id: historyStore.plannedHolidays[idx].id)
                            }
                        }
                    }
                    
                    Button(action: { showHolidayEditor = true }) {
                        Label("Urlaub vormerken", systemImage: "calendar.badge.plus")
                            .foregroundColor(.purple)
                            .font(.subheadline.bold())
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Szenen & Urlaubs-Planer")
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
        .sheet(isPresented: $showNewSceneEditor) {
            CustomSceneEditorSheet(devices: accessibleDevices, existingScene: nil) { newScene in
                historyStore.saveCustomScene(newScene)
            }
        }
        .sheet(item: $editingScene) { scene in
            CustomSceneEditorSheet(devices: accessibleDevices, existingScene: scene) { updated in
                historyStore.saveCustomScene(updated)
            }
        }
        .sheet(isPresented: $showHolidayEditor) {
            PlannedHolidayEditorSheet(devices: accessibleDevices) { holiday in
                historyStore.savePlannedHoliday(holiday)
            }
        }
    }
    
    private func formattedDate(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "dd.MM. HH:mm"
        return fmt.string(from: date)
    }
}

private struct CustomSceneEditorSheet: View {
    let devices: [DiscoveredDevice]
    let existingScene: CustomHeatingScene?
    let onSave: (CustomHeatingScene) -> Void
    
    @Environment(\.presentationMode) var presentationMode
    
    @State private var name: String = ""
    @State private var selectedIcon: String = "sparkles"
    @State private var selectedColor: String = "orange"
    @State private var enabledIds: Set<UUID> = []
    @State private var actionByDevice: [UUID: CustomSceneActionType] = [:]
    @State private var tempByDevice: [UUID: Double] = [:]
    
    private let icons = ["sparkles", "tv.fill", "person.2.fill", "bed.double.fill", "house.fill", "moon.stars.fill", "sun.max.fill", "cup.and.saucer.fill"]
    private let colors = ["orange", "green", "blue", "purple", "red", "teal", "pink", "indigo"]
    
    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Name & Symbol")) {
                    TextField("z. B. Filmabend, Gäste, Büro", text: $name)
                    
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(icons, id: \.self) { icon in
                                let active = (icon == selectedIcon)
                                Button(action: { selectedIcon = icon }) {
                                    Image(systemName: icon)
                                        .font(.body.bold())
                                        .frame(width: 36, height: 36)
                                        .background(active ? CustomScenesView.color(for: selectedColor) : Color.primary.opacity(0.08))
                                        .foregroundColor(active ? .white : .primary)
                                        .cornerRadius(9)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    
                    HStack(spacing: 12) {
                        ForEach(colors, id: \.self) { cname in
                            let c = CustomScenesView.color(for: cname)
                            Button(action: { selectedColor = cname }) {
                                Circle()
                                    .fill(c)
                                    .frame(width: 26, height: 26)
                                    .overlay(
                                        Circle()
                                            .stroke(Color.primary, lineWidth: cname == selectedColor ? 2.5 : 0)
                                            .padding(-3)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
                
                Section(header: Text("Räume & Aktionen")) {
                    ForEach(devices) { dev in
                        let isOn = enabledIds.contains(dev.id)
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle(isOn: Binding(
                                get: { isOn },
                                set: { val in
                                    if val {
                                        enabledIds.insert(dev.id)
                                        if actionByDevice[dev.id] == nil {
                                            actionByDevice[dev.id] = .setTemperature
                                        }
                                        if tempByDevice[dev.id] == nil {
                                            tempByDevice[dev.id] = dev.lastTemperature ?? 21.0
                                        }
                                    } else {
                                        enabledIds.remove(dev.id)
                                    }
                                }
                            )) {
                                Text(dev.displayName)
                                    .font(.subheadline.bold())
                            }
                            
                            if isOn {
                                Picker("Aktion", selection: Binding(
                                    get: { actionByDevice[dev.id] ?? .setTemperature },
                                    set: { actionByDevice[dev.id] = $0 }
                                )) {
                                    ForEach(CustomSceneActionType.allCases) { act in
                                        Text(LocalizedStringKey(act.title)).tag(act)
                                    }
                                }
                                .pickerStyle(.menu)
                                
                                if (actionByDevice[dev.id] ?? .setTemperature) == .setTemperature {
                                    let temp = tempByDevice[dev.id] ?? 21.0
                                    HStack {
                                        Text(String(format: "%.1f °C", temp))
                                            .font(.headline.bold())
                                            .foregroundColor(.orange)
                                        Spacer()
                                        Stepper("", value: Binding(
                                            get: { tempByDevice[dev.id] ?? 21.0 },
                                            set: { tempByDevice[dev.id] = $0 }
                                        ), in: 4.5...30.0, step: 0.5)
                                        .labelsHidden()
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .navigationTitle(existingScene == nil ? "Neue Szene" : "Szene bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Abbrechen") {
                        presentationMode.wrappedValue.dismiss()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Speichern") {
                        let rules = devices.filter { enabledIds.contains($0.id) }.map { dev in
                            CustomSceneRoomRule(
                                deviceId: dev.id,
                                actionType: actionByDevice[dev.id] ?? .setTemperature,
                                temperature: tempByDevice[dev.id] ?? 21.0
                            )
                        }
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        let scene = CustomHeatingScene(
                            id: existingScene?.id ?? UUID(),
                            name: trimmed,
                            iconName: selectedIcon,
                            colorName: selectedColor,
                            rules: rules,
                            createdAt: existingScene?.createdAt ?? Date()
                        )
                        onSave(scene)
                        presentationMode.wrappedValue.dismiss()
                    }
                    .font(.body.bold())
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || enabledIds.isEmpty)
                }
            }
            .onAppear {
                if let existing = existingScene {
                    name = existing.name
                    selectedIcon = existing.iconName
                    selectedColor = existing.colorName
                    for r in existing.rules {
                        enabledIds.insert(r.deviceId)
                        actionByDevice[r.deviceId] = r.actionType
                        tempByDevice[r.deviceId] = r.temperature
                    }
                } else {
                    for dev in devices {
                        enabledIds.insert(dev.id)
                        actionByDevice[dev.id] = .setTemperature
                        tempByDevice[dev.id] = dev.lastTemperature ?? 21.0
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}

private struct PlannedHolidayEditorSheet: View {
    let devices: [DiscoveredDevice]
    let onSave: (PlannedHoliday) -> Void
    
    @Environment(\.presentationMode) var presentationMode
    
    @State private var title: String = ""
    @State private var startDate: Date = Calendar.current.date(byAdding: .day, value: 3, to: Date()) ?? Date().addingTimeInterval(259200)
    @State private var endDate: Date = Calendar.current.date(byAdding: .day, value: 10, to: Date()) ?? Date().addingTimeInterval(864000)
    @State private var temperature: Double = 16.0
    @State private var allDevices: Bool = true
    @State private var selectedDeviceIds: Set<UUID> = []
    @State private var scheduleReminder: Bool = true
    
    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Bezeichnung & Temperatur")) {
                    TextField("z. B. Skiurlaub, Wochenende", text: $title)
                    HStack {
                        Text(String(format: "%.1f °C", temperature))
                            .font(.title3.bold())
                            .foregroundColor(.purple)
                        Spacer()
                        Stepper("", value: $temperature, in: 4.5...30.0, step: 0.5)
                            .labelsHidden()
                    }
                }
                
                Section(header: Text("Zeitraum")) {
                    DatePicker("Start", selection: $startDate, displayedComponents: [.date, .hourAndMinute])
                        .onChange(of: startDate) { newStart in
                            if endDate <= newStart {
                                endDate = newStart.addingTimeInterval(86400)
                            }
                        }
                    DatePicker("Rückkehr", selection: $endDate, in: startDate..., displayedComponents: [.date, .hourAndMinute])
                }
                
                Section(header: Text("Erinnerung")) {
                    Toggle("Erinnerung zum Start (iOS-Mitteilung)", isOn: $scheduleReminder)
                }
                
                Section(header: Text("Thermostate")) {
                    Toggle("Alle Thermostate", isOn: $allDevices)
                    if !allDevices {
                        ForEach(devices) { dev in
                            Toggle(dev.displayName, isOn: Binding(
                                get: { selectedDeviceIds.contains(dev.id) },
                                set: { on in
                                    if on { selectedDeviceIds.insert(dev.id) } else { selectedDeviceIds.remove(dev.id) }
                                }
                            ))
                        }
                    }
                }
            }
            .navigationTitle("Urlaub vormerken")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Abbrechen") {
                        presentationMode.wrappedValue.dismiss()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Speichern") {
                        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        let holiday = PlannedHoliday(
                            title: trimmed.isEmpty ? "Urlaub" : trimmed,
                            startDate: startDate,
                            endDate: endDate,
                            temperature: temperature,
                            deviceIds: allDevices ? [] : Array(selectedDeviceIds),
                            reminderScheduled: scheduleReminder
                        )
                        onSave(holiday)
                        presentationMode.wrappedValue.dismiss()
                    }
                    .font(.body.bold())
                    .disabled(!allDevices && selectedDeviceIds.isEmpty)
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}
