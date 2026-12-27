import SwiftUI
import StoreKit
import AppIntents

/// Zentrales Einstellungsmenü für Darstellung, Usability & System
public struct AppSettingsView: View {
    @ObservedObject private var settingsManager = AppSettingsManager.shared
    @ObservedObject private var store = StoreManager.shared
    @ObservedObject private var manager = ThermostatManager.shared
    @Environment(\.presentationMode) var presentationMode
    
    @State private var showOfferCodeRedemption: Bool = false
    @State private var showFAQSheet: Bool = false
    @State private var showMaintenanceSheet: Bool = false
    @State private var showTimelineSheet: Bool = false
    @State private var showCustomScenesSheet: Bool = false
    
    public init() {}
    
    public var body: some View {
        NavigationView {
            Form {
                // MARK: - Dashboard & Layout
                Section(header: Text("Dashboard & Darstellung")) {
                    Picker("Layout-Stil", selection: $settingsManager.settings.dashboardLayout) {
                        ForEach(DashboardLayout.allCases, id: \.self) { layout in
                            Label(layout.title, systemImage: layout.iconName).tag(layout)
                        }
                    }
                    
                    Picker("Temperatur-Regler", selection: $settingsManager.settings.dialStyle) {
                        ForEach(DialStyle.allCases, id: \.self) { style in
                            Label(style.title, systemImage: style.iconName).tag(style)
                        }
                    }
                    
                    Picker("Farbschema", selection: $settingsManager.settings.themeColor) {
                        ForEach(ThemeColor.allCases, id: \.self) { color in
                            Text(color.title).tag(color)
                        }
                    }
                    
                    Picker("Sortierung der Thermostate", selection: $settingsManager.settings.sortOption) {
                        ForEach(SortOption.allCases, id: \.self) { opt in
                            Text(opt.title).tag(opt)
                        }
                    }
                    
                    Picker("App-Icon", selection: $settingsManager.settings.appIcon) {
                        ForEach(AppIconOption.allCases, id: \.self) { icon in
                            Text(LocalizedStringKey(icon.title)).tag(icon)
                        }
                    }
                    .onChange(of: settingsManager.settings.appIcon) { newIcon in
                        settingsManager.setAppIcon(newIcon)
                    }
                }
                
                // MARK: - Kachel-Details & Haptik
                Section(header: Text("Bedienkomfort & Details")) {
                    Toggle("Haptisches Klick-Feedback", isOn: $settingsManager.settings.hapticFeedbackEnabled)
                    Toggle("Schnellwahl-Wippe (– / +) auf Kachel", isOn: $settingsManager.settings.showQuickButtonsOnCard)
                    Toggle("Ventilöffnung in % anzeigen", isOn: $settingsManager.settings.showValvePercentageOnCard)
                    Toggle("Batteriezustand einblenden", isOn: $settingsManager.settings.showBatteryStatusOnCard)
                    Toggle("Auf Homescreen nach Räumen gruppieren", isOn: $settingsManager.settings.groupDevicesByRoom)
                    Toggle("Batterie-Warnung (iOS-Mitteilung)", isOn: $settingsManager.settings.lowBatteryNotificationsEnabled)
                        .onChange(of: settingsManager.settings.lowBatteryNotificationsEnabled) { enabled in
                            if enabled {
                                HeatingHistoryStore.shared.requestNotificationPermissionIfNeeded()
                            }
                        }
                }
                
                // MARK: - Wartung & Hilfe
                Section(header: Text("Wartung & Hilfe")) {
                    Button(action: { showTimelineSheet = true }) {
                        Label("24h-Tagesübersicht", systemImage: "calendar.day.timeline.left")
                            .foregroundColor(.primary)
                    }
                    Button(action: { showCustomScenesSheet = true }) {
                        Label("Eigene Szenen & Urlaubs-Planer", systemImage: "sparkles.rectangle.stack")
                            .foregroundColor(.primary)
                    }
                    Button(action: { showMaintenanceSheet = true }) {
                        Label("Batterie & Signal", systemImage: "battery.100")
                            .foregroundColor(.primary)
                    }
                    Button(action: { showFAQSheet = true }) {
                        Label("Hilfe & FAQ", systemImage: "questionmark.circle")
                            .foregroundColor(.primary)
                    }
                    Button(action: {
                        if manager.isDemoMode {
                            manager.exitDemoMode()
                        } else {
                            manager.enterDemoMode()
                            presentationMode.wrappedValue.dismiss()
                        }
                    }) {
                        Label(
                            manager.isDemoMode ? "Demo-Modus beenden" : "Demo-Modus ausprobieren",
                            systemImage: manager.isDemoMode ? "stop.circle.fill" : "play.circle.fill"
                        )
                        .foregroundColor(.purple)
                    }
                }
                
                // MARK: - Siri & Kurzbefehle
                Section(header: Text("Siri & Kurzbefehle"), footer: Text("Alle registrierten Siri-Sprachbefehle für CalorControl anzeigen. Tipp: In der Kurzbefehle-App kannst du eigene Ein-Satz-Befehle für feste Räume & Temperaturen anlegen (z. B. „Wohnzimmer auf 21 Grad“).")) {
                    ShortcutsLink()
                }
                
                // MARK: - Lizenz & Familienfreigabe
                Section(header: Text("CalorControl Pro & Lizenzen"), footer: Text("CalorControl Pro unterstützt die offizielle Apple-Familienfreigabe für bis zu 6 Personen im Haushalt.")) {
                    if store.isProUnlocked {
                        HStack {
                            Image(systemName: "checkmark.seal.fill")
                                .foregroundColor(.green)
                            Text("CalorControl Pro aktiv")
                                .font(.headline)
                            Spacer()
                            Text("Unbegrenzt")
                                .font(.caption.bold())
                                .foregroundColor(.secondary)
                        }
                    } else {
                        Button(action: presentOfferCodeSheet) {
                            Text("Code einlösen")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                
                // MARK: - Über die App
                Section(header: Text("Über CalorControl")) {
                    HStack {
                        Text("App-Version")
                        Spacer()
                        Text(AppVersion.fullString)
                            .foregroundColor(.secondary)
                    }
                    
                    HStack {
                        Text("Kompatibilität")
                        Spacer()
                        Text("Eqiva / eQ-3 CC-RT-BLE")
                            .foregroundColor(.secondary)
                    }
                    
                    HStack {
                        Text("Datenschutz")
                        Spacer()
                        Text("100% lokal & privat")
                            .foregroundColor(.secondary)
                    }
                    
                    if let reviewURL = URL(string: "https://apps.apple.com/app/id6828769525?action=write-review") {
                        Link(destination: reviewURL) {
                            HStack {
                                Image(systemName: "star.fill")
                                    .foregroundColor(.orange)
                                Text("Im App Store bewerten")
                                    .foregroundColor(.primary)
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Einstellungen")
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
        .offerCodeRedemption(isPresented: $showOfferCodeRedemption) { result in
            Task {
                await store.updatePurchasedStatus()
            }
        }
        .sheet(isPresented: $showFAQSheet) {
            FAQView()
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
    }
    
    private func presentOfferCodeSheet() {
        showOfferCodeRedemption = true
        #if canImport(UIKit)
        SKPaymentQueue.default().presentCodeRedemptionSheet()
        #endif
    }
}
