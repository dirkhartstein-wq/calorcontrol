import SwiftUI

/// Vorlagen, eigene 7-Tage-Profile & Klonen auf andere Thermostate
public struct ScheduleTemplateView: View {
    @ObservedObject var manager: ThermostatManager
    @ObservedObject private var historyStore = HeatingHistoryStore.shared
    let currentDayIndex: Int
    let currentSlots: [ScheduleSlot]
    @Environment(\.presentationMode) var presentationMode
    
    @State private var showSuccessAlert: Bool = false
    @State private var successMessage: String = ""
    @State private var showSaveTemplateAlert: Bool = false
    @State private var newTemplateName: String = ""
    @State private var isCloning: Bool = false
    
    public init(manager: ThermostatManager, currentDayIndex: Int, currentSlots: [ScheduleSlot]) {
        self.manager = manager
        self.currentDayIndex = currentDayIndex
        self.currentSlots = currentSlots
    }
    
    private var otherAccessibleDevices: [DiscoveredDevice] {
        let currentId = manager.thermostat?.id
        return manager.discoveredDevices.filter {
            $0.id != currentId && StoreManager.shared.canAccessDevice($0.id, in: manager.discoveredDevices)
        }
    }
    
    public var body: some View {
        NavigationView {
            List {
                Section(header: Text("Tag kopieren"), footer: Text("Überträgt die Schaltzeiten des aktuellen Tags mit einem Klick auf weitere Tage.")) {
                    Button(action: {
                        copyToDays(indices: [0, 1, 2, 3, 4], label: "Werktage (Montag bis Freitag)")
                    }) {
                        Label("Auf Werktage kopieren (Mo–Fr)", systemImage: "briefcase")
                            .foregroundColor(.primary)
                    }
                    
                    Button(action: {
                        copyToDays(indices: [5, 6], label: "Wochenende (Samstag & Sonntag)")
                    }) {
                        Label("Auf Wochenende kopieren (Sa–So)", systemImage: "sun.max")
                            .foregroundColor(.primary)
                    }
                    
                    Button(action: {
                        copyToDays(indices: [0, 1, 2, 3, 4, 5, 6], label: "die gesamte Woche (Mo–So)")
                    }) {
                        Label("Auf ganze Woche kopieren (Mo–So)", systemImage: "calendar")
                            .foregroundColor(.primary)
                    }
                }
                
                // MARK: - Eigene gespeicherte Vorlagen (v1.6.0)
                Section(header: Text("Eigene Vorlagen"), footer: Text("Speichert das komplette 7-Tage-Profil dieses Thermostats lokal und in iCloud.")) {
                    Button(action: {
                        newTemplateName = manager.thermostat?.displayName ?? ""
                        showSaveTemplateAlert = true
                    }) {
                        Label("Aktuelle Woche als Vorlage speichern", systemImage: "plus.circle.fill")
                            .foregroundColor(.orange)
                    }
                    .disabled(manager.thermostat == nil)
                    
                    ForEach(historyStore.customTemplates) { tpl in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tpl.name)
                                    .font(.subheadline.bold())
                                Text("\(tpl.days.count) Tage gespeichert")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Button("Anwenden") {
                                applyCustomTemplate(tpl)
                            }
                            .font(.caption.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.orange.opacity(0.14))
                            .foregroundColor(.orange)
                            .cornerRadius(8)
                            .buttonStyle(.borderless)
                        }
                    }
                    .onDelete { indexSet in
                        for idx in indexSet {
                            let tpl = historyStore.customTemplates[idx]
                            historyStore.deleteCustomTemplate(id: tpl.id)
                        }
                    }
                }
                
                // MARK: - Auf anderes Thermostat klonen (v1.6.0)
                if !otherAccessibleDevices.isEmpty, let currentWeek = manager.thermostat?.weeklySchedule {
                    Section(header: Text("Auf anderes Thermostat kopieren"), footer: Text("Verbindet sich automatisch mit dem Ziel-Thermostat und überträgt alle 7 Wochentage.")) {
                        ForEach(otherAccessibleDevices) { target in
                            Button(action: {
                                cloneWeek(currentWeek, to: target)
                            }) {
                                HStack {
                                    Label(target.displayName, systemImage: "arrow.right.doc.on.clipboard")
                                        .foregroundColor(.primary)
                                    Spacer()
                                    if isCloning {
                                        ProgressView().scaleEffect(0.8)
                                    } else {
                                        Image(systemName: "arrow.right.circle")
                                            .foregroundColor(.blue)
                                    }
                                }
                            }
                            .disabled(isCloning)
                        }
                    }
                }
                
                Section(header: Text("Fertige Lebensstil-Profile"), footer: Text("Wähle ein vorgefertigtes Profil, um für den aktuellen Tag oder die ganze Woche ideale Heizzeiten einzustellen.")) {
                    profileRow(
                        title: "Berufstätig",
                        subtitle: "Morgens 06:00-07:30 21°C, tagsüber 17°C, abends 16:30-22:30 21°C",
                        icon: "building.2.crop.rotation",
                        color: .blue,
                        slots: [
                            ScheduleSlot(endHour: 6, endMinute: 0, temperature: 17.0),
                            ScheduleSlot(endHour: 7, endMinute: 30, temperature: 21.0),
                            ScheduleSlot(endHour: 16, endMinute: 30, temperature: 17.0),
                            ScheduleSlot(endHour: 22, endMinute: 30, temperature: 21.0),
                            ScheduleSlot(endHour: 24, endMinute: 0, temperature: 17.0)
                        ]
                    )
                    
                    profileRow(
                        title: "Home-Office",
                        subtitle: "Morgens 08:00-18:00 durchgehend 21.5°C, abends 21°C, nachts 17°C",
                        icon: "laptopcomputer",
                        color: .orange,
                        slots: [
                            ScheduleSlot(endHour: 8, endMinute: 0, temperature: 17.0),
                            ScheduleSlot(endHour: 18, endMinute: 0, temperature: 21.5),
                            ScheduleSlot(endHour: 23, endMinute: 0, temperature: 21.0),
                            ScheduleSlot(endHour: 24, endMinute: 0, temperature: 17.0)
                        ]
                    )
                    
                    profileRow(
                        title: "Wochenende / Langschläfer",
                        subtitle: "Ab 08:30 bis 23:30 durchgehend gemütliche 21.5°C",
                        icon: "cup.and.saucer.fill",
                        color: .purple,
                        slots: [
                            ScheduleSlot(endHour: 8, endMinute: 30, temperature: 17.0),
                            ScheduleSlot(endHour: 23, endMinute: 30, temperature: 21.5),
                            ScheduleSlot(endHour: 24, endMinute: 0, temperature: 17.0)
                        ]
                    )
                    
                    profileRow(
                        title: "Sparsam / Eco-Fokus",
                        subtitle: "Nachts 16°C, gezieltes Heizen nur abends (17:30-22:00 auf 20°C)",
                        icon: "leaf.fill",
                        color: .green,
                        slots: [
                            ScheduleSlot(endHour: 17, endMinute: 30, temperature: 16.0),
                            ScheduleSlot(endHour: 22, endMinute: 0, temperature: 20.0),
                            ScheduleSlot(endHour: 24, endMinute: 0, temperature: 16.0)
                        ]
                    )
                }
            }
            .navigationTitle("Heizprofil-Vorlagen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Schließen") {
                        presentationMode.wrappedValue.dismiss()
                    }
                }
            }
            .alert("Vorlage speichern", isPresented: $showSaveTemplateAlert) {
                TextField("z. B. Schichtdienst", text: $newTemplateName)
                Button("Abbrechen", role: .cancel) {}
                Button("Speichern") {
                    if let week = manager.thermostat?.weeklySchedule {
                        _ = historyStore.addCustomTemplate(name: newTemplateName, days: week)
                    }
                }
            } message: {
                Text("Vergib einen Namen für diese 7-Tage-Heizplan-Vorlage:")
            }
            .alert("Erfolgreich übertragen", isPresented: $showSuccessAlert) {
                Button("OK") {
                    presentationMode.wrappedValue.dismiss()
                }
            } message: {
                Text(successMessage)
            }
        }
    }
    
    private func copyToDays(indices: [Int], label: String) {
        AppSettingsManager.shared.triggerHapticFeedback()
        let sent = manager.sendSchedules(indices.map { ($0, currentSlots) })
        if sent {
            successMessage = "Das aktuelle Tagesprogramm wird jetzt auf \(label) an das Thermostat übertragen."
        } else {
            successMessage = "Thermostat aktuell nicht verbunden: Das Tagesprogramm wurde nicht per Bluetooth übertragen."
        }
        showSuccessAlert = true
    }
    
    private func applyCustomTemplate(_ tpl: CustomScheduleTemplate) {
        AppSettingsManager.shared.triggerHapticFeedback()
        let payloads = tpl.days.map { ($0.dayIndex, $0.slots) }
        let sent = manager.sendSchedules(payloads)
        successMessage = sent
            ? "Eigene Vorlage „\(tpl.name)“ wird auf das Thermostat übertragen."
            : "Thermostat aktuell nicht verbunden: Vorlage wurde nicht per Bluetooth übertragen."
        showSuccessAlert = true
    }
    
    private func cloneWeek(_ days: [DaySchedule], to target: DiscoveredDevice) {
        isCloning = true
        Task { @MainActor in
            let ok = await manager.cloneWeeklySchedule(days, to: target)
            isCloning = false
            successMessage = ok
                ? "Wochenplan wurde erfolgreich auf „\(target.displayName)“ übertragen."
                : "„\(target.displayName)“ konnte per Bluetooth nicht erreicht werden."
            showSuccessAlert = true
        }
    }
    
    private func profileRow(title: String, subtitle: String, icon: String, color: Color, slots: [ScheduleSlot]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundColor(color)
                    .frame(width: 32)
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            
            HStack(spacing: 10) {
                Button(action: {
                    applyProfile(slots: slots, allWeek: false)
                }) {
                    Text("Für heutigen Tag")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(color.opacity(0.12))
                        .foregroundColor(color)
                        .cornerRadius(8)
                }
                .buttonStyle(.borderless)
                
                Button(action: {
                    applyProfile(slots: slots, allWeek: true)
                }) {
                    Text("Auf ganze Woche anwenden")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color(.tertiarySystemFill))
                        .foregroundColor(.primary)
                        .cornerRadius(8)
                }
                .buttonStyle(.borderless)
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 6)
    }
    
    private func applyProfile(slots: [ScheduleSlot], allWeek: Bool) {
        AppSettingsManager.shared.triggerHapticFeedback()
        if allWeek {
            let sent = manager.sendSchedules((0..<7).map { ($0, slots) })
            successMessage = sent
                ? "Profil wird jetzt für die gesamte Woche (Mo–So) an das Thermostat übertragen."
                : "Thermostat aktuell nicht verbunden: Profil wurde nicht per Bluetooth übertragen."
        } else {
            let sent = manager.sendSchedule(dayIndex: currentDayIndex, slots: slots)
            let dayName = DaySchedule.dayNames[min(max(0, currentDayIndex), 6)]
            successMessage = sent
                ? "Profil wurde erfolgreich für \(dayName) an das Thermostat übertragen."
                : "Thermostat aktuell nicht verbunden: Profil wurde nicht per Bluetooth übertragen."
        }
        showSuccessAlert = true
    }
}
