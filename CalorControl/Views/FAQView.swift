import SwiftUI

/// Zweisprachige In-App Hilfe & FAQ für CalorControl (DE + EN via Localizable.xcstrings)
public struct FAQView: View {
    @Environment(\.presentationMode) var presentationMode
    @State private var expandedIds: Set<String> = ["offline"]
    
    public init() {}
    
    private struct FAQItem: Identifiable {
        let id: String
        let icon: String
        let color: Color
        let questionKey: String
        let answerKey: String
    }
    
    private let troubleshootingItems: [FAQItem] = [
        FAQItem(
            id: "offline",
            icon: "wifi.exclamationmark",
            color: .orange,
            questionKey: "Thermostat wird als „Offline / Kein Signal“ angezeigt, obwohl das Display funktioniert",
            answerKey: "Beim eQ-3 CC-RT-BLE laufen Heizregelung/Display und der Bluetooth-Chip getrennt. Zwei häufige Ursachen:\n• Eingefrorenes Funkmodul: Eine Batterie für 5–10 Sekunden kurz herausnehmen und wieder einsetzen (Pairing und Wochenpläne bleiben erhalten).\n• Blockiert durch Zweitgerät: Das Thermostat akzeptiert immer nur eine Bluetooth-Verbindung gleichzeitig. Prüfe, ob iPad, ein anderes Smartphone oder die alte Calor-BT-App im Hintergrund verbunden ist."
        ),
        FAQItem(
            id: "batteries",
            icon: "battery.50",
            color: .red,
            questionKey: "Welche Batterien oder Akkus funktionieren am besten? (1,2-V vs. 1,5-V)",
            answerKey: "Zwei 1,5-V-Alkaline-Batterien (LR6/AA) liefern 3,0 V. Handelsübliche 1,2-V-NiMH-Akkus liefern nur 2,4 V – unter Last (Motor dreht + Bluetooth funkt) sinkt die Spannung oft ab, ohne dass eine Batterie-Warnung erscheint.\n\nEmpfehlung:\n• Frische 1,5-V-Alkaline-Batterien (halten meist 1–2 Heizperioden).\n• Oder echte 1,5-V-Lithium-Ionen-AA-Akkus (am besten mit „1,1-V-Warnstufe“, damit rechtzeitig „Batterie schwach“ gemeldet wird)."
        ),
        FAQItem(
            id: "errors",
            icon: "wrench.and.screwdriver",
            color: .purple,
            questionKey: "Fehlercodes bei Einrichtung & Montage (F1, F2, F3, F5, InS / AdA)",
            answerKey: "• InS / AdA: Nach Batteriewechsel einmal kurz auf das Stellrad drücken, um die Adaptierfahrt zu starten.\n• F1 (Ventil schwergängig): Ventilstift am Heizkörper vorsichtig mehrmals eindrücken und gangbar machen.\n• F2 (Stellbereich zu groß): Überwurfmutter am Ventil fester anziehen bzw. Adapterring prüfen.\n• F3 (Stellbereich zu klein): Ventilstift hängt oder Ventilhub ist zu kurz.\n• F5 (Adaptier-/Lastfehler): Tritt oft bei klemmendem Stift oder spannungsschwachen Akkus auf. Batterie 5–10 Sek. herausnehmen, ggf. 1,5-V-Batterien einsetzen und Adaptierfahrt wiederholen."
        )
    ]
    
    private let usageItems: [FAQItem] = [
        FAQItem(
            id: "widgets",
            icon: "square.grid.2x2.fill",
            color: .indigo,
            questionKey: "Wie richte ich Homescreen-Widgets & Widget-Buttons ein?",
            answerKey: "1. Lange auf eine freie Stelle auf dem Homescreen tippen, oben auf „+“ (bzw. „Bearbeiten → Widget hinzufügen“) tippen und nach „CalorControl“ suchen.\n2. Kleines Widget (1 Raum) oder mittleres Widget (bis zu 4 Räume) auswählen und hinzufügen.\n\nInteraktive Buttons (ab iOS 17):\n• Kleines Widget: „–“ (−0,5 °C), 🔥 (Boost ein/aus) und „+“ (+0,5 °C) direkt unter der Temperatur.\n• Mittleres Widget: „–“ und „+“ (±0,5 °C) rechts unter jeder Raum-Temperatur.\n\nBeim Tippen aktualisiert das Widget den Wert sofort und öffnet kurz CalorControl, damit der Bluetooth-Befehl im Hauptprozess zuverlässig ans Thermostat gesendet wird.\n\nTipp nach einem App-Update: Falls neue Buttons nicht sofort erscheinen, das Widget einmal kurz entfernen und neu hinzufügen."
        ),
        FAQItem(
            id: "siri",
            icon: "waveform",
            color: .pink,
            questionKey: "Wie sage ich Siri direkt „Wohnzimmer auf 21 Grad“?",
            answerKey: "Apples Standard-Sprachbefehle verlangen den App-Namen („Temperatur mit CalorControl einstellen“).\n\nTipp für Ein-Satz-Befehle:\n1. Apple Kurzbefehle-App öffnen und auf „+“ tippen.\n2. Aktion „CalorControl → Temperatur einstellen“ hinzufügen.\n3. Raum und Zieltemperatur fest eintragen.\n4. Den Kurzbefehl z. B. „Wohnzimmer auf 21 Grad“ nennen.\nDanach reicht „Hey Siri, Wohnzimmer auf 21 Grad“ – ganz ohne App-Namen!"
        ),
        FAQItem(
            id: "backup",
            icon: "icloud",
            color: .blue,
            questionKey: "Was wird in iCloud gesichert & wie exportiere ich eine CSV?",
            answerKey: "Alle Räume, Einstellungen, Wochenpläne, eigenen Vorlagen sowie dein Heiz-/Ventilverlauf werden automatisch lokal und in deinem privaten iCloud-Konto gesichert.\n\nUnter „Sicherungen & iCloud“ oder direkt in „Heizverlauf & CSV“ kannst du deine Verlaufsdaten als Excel-/Numbers-kompatible CSV-Datei über das Teilen-Menü (AirDrop, Dateien, E-Mail) an dein Notebook senden."
        ),
        FAQItem(
            id: "actualTemp",
            icon: "thermometer.medium",
            color: .teal,
            questionKey: "Warum wird keine gemessene Raumtemperatur (IST) angezeigt?",
            answerKey: "Das Eqiva / eQ-3 CC-RT-BLE Thermostat übermittelt per Bluetooth technisch nur die eingestellte Solltemperatur, Ventilöffnung (%) und Status-Flags – jedoch keine gemessene Raumtemperatur. Bei künftigen Multi-Brand-Thermostaten (z. B. Eurotronic Comet Blue) ist die IST-Temperatur-Anzeige eingeplant."
        )
    ]
    
    public var body: some View {
        NavigationView {
            List {
                Section(header: Text("Fehlerbehebung & Batterien")) {
                    ForEach(troubleshootingItems) { item in
                        faqRow(item)
                    }
                }
                
                Section(header: Text("Widgets, Siri & Sicherung")) {
                    ForEach(usageItems) { item in
                        faqRow(item)
                    }
                }
                
                Section(header: Text("Weitere Bluetooth-Thermostate (Beta)")) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: "testtube.2")
                                .foregroundColor(.orange)
                            Text("Beta-Tester gesucht!")
                                .font(.subheadline.bold())
                        }
                        Text("Nutzt du Eurotronic Comet Blue, SilverCrest (Lidl), Sygonix, Xavax oder Aldi-Bluetooth-Thermostate? Melde dich unverbindlich für den kostenlosen TestFlight-Beta-Test!")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        
                        if let mailURL = URL(string: "mailto:calorcontrol@posteo.de?subject=CalorControl%20Beta-Test%20weitere%20Thermostate") {
                            Link(destination: mailURL) {
                                Label("Per E-Mail melden (calorcontrol@posteo.de)", systemImage: "envelope.fill")
                                    .font(.caption.bold())
                                    .foregroundColor(.orange)
                            }
                            .padding(.top, 2)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Hilfe & FAQ")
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
    
    private func faqRow(_ item: FAQItem) -> some View {
        DisclosureGroup(
            isExpanded: Binding(
                get: { expandedIds.contains(item.id) },
                set: { isOpen in
                    if isOpen { expandedIds.insert(item.id) } else { expandedIds.remove(item.id) }
                }
            )
        ) {
            Text(LocalizedStringKey(item.answerKey))
                .font(.footnote)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
                .padding(.bottom, 4)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: item.icon)
                    .foregroundColor(item.color)
                    .frame(width: 22)
                Text(LocalizedStringKey(item.questionKey))
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 2)
        }
    }
}
