import SwiftUI

/// Vorlagen & Kopiermasken für das Wochen-Heizprogramm
public struct ScheduleTemplateView: View {
    @ObservedObject var manager: ThermostatManager
    let currentDayIndex: Int
    let currentSlots: [ScheduleSlot]
    @Environment(\.presentationMode) var presentationMode
    
    @State private var showSuccessAlert: Bool = false
    @State private var successMessage: String = ""
    
    public init(manager: ThermostatManager, currentDayIndex: Int, currentSlots: [ScheduleSlot]) {
        self.manager = manager
        self.currentDayIndex = currentDayIndex
        self.currentSlots = currentSlots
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
        let wasConnected = manager.isConnected
        for (offset, day) in indices.enumerated() {
            if offset == 0 || !wasConnected {
                manager.sendSchedule(dayIndex: day, slots: currentSlots)
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(offset) * 0.35) {
                    manager.sendSchedule(dayIndex: day, slots: currentSlots)
                }
            }
        }
        if wasConnected {
            successMessage = "Das aktuelle Tagesprogramm wird jetzt auf \(label) an das Thermostat übertragen."
        } else {
            successMessage = "Thermostat aktuell nicht verbunden: Das Tagesprogramm wurde in der App für \(label) vorgemerkt, aber noch nicht per Bluetooth übertragen."
        }
        showSuccessAlert = true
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
        let wasConnected = manager.isConnected
        if allWeek {
            for (offset, day) in (0..<7).enumerated() {
                if offset == 0 || !wasConnected {
                    manager.sendSchedule(dayIndex: day, slots: slots)
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + Double(offset) * 0.35) {
                        manager.sendSchedule(dayIndex: day, slots: slots)
                    }
                }
            }
            successMessage = wasConnected
                ? "Profil wird jetzt für die gesamte Woche (Mo–So) an das Thermostat übertragen."
                : "Thermostat aktuell nicht verbunden: Profil wurde für Mo–So in der App vorgemerkt, aber noch nicht per Bluetooth übertragen."
        } else {
            let sent = manager.sendSchedule(dayIndex: currentDayIndex, slots: slots)
            let dayName = DaySchedule.dayNames[min(max(0, currentDayIndex), 6)]
            successMessage = sent
                ? "Profil wurde erfolgreich für \(dayName) an das Thermostat übertragen."
                : "Thermostat aktuell nicht verbunden: Profil wurde für \(dayName) in der App vorgemerkt, aber noch nicht per Bluetooth übertragen."
        }
        showSuccessAlert = true
    }
}
