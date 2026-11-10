import SwiftUI
import StoreKit

/// Zentrales Einstellungsmenü für Darstellung, Usability & System
public struct AppSettingsView: View {
    @ObservedObject private var settingsManager = AppSettingsManager.shared
    @ObservedObject private var store = StoreManager.shared
    @Environment(\.presentationMode) var presentationMode
    
    @State private var showOfferCodeRedemption: Bool = false
    @State private var showRedeemOptionsDialog: Bool = false
    @State private var showRedeemInfoAlert: Bool = false
    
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
                }
                
                // MARK: - Kachel-Details & Haptik
                Section(header: Text("Bedienkomfort & Details")) {
                    Toggle("Haptisches Klick-Feedback", isOn: $settingsManager.settings.hapticFeedbackEnabled)
                    Toggle("Schnellwahl-Wippe (– / +) auf Kachel", isOn: $settingsManager.settings.showQuickButtonsOnCard)
                    Toggle("Ventilöffnung in % anzeigen", isOn: $settingsManager.settings.showValvePercentageOnCard)
                    Toggle("Batteriezustand einblenden", isOn: $settingsManager.settings.showBatteryStatusOnCard)
                    Toggle("Auf Homescreen nach Räumen gruppieren", isOn: $settingsManager.settings.groupDevicesByRoom)
                }
                
                // MARK: - Gutscheincodes & Familienfreigabe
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
                    }
                    
                    Button(action: redeemOfferCode) {
                        HStack {
                            Image(systemName: "giftcard.fill")
                                .foregroundColor(.orange)
                            Text("Gutscheincode einlösen")
                                .foregroundColor(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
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
        .confirmationDialog(
            "Gutscheincode einlösen",
            isPresented: $showRedeemOptionsDialog,
            titleVisibility: .visible
        ) {
            Button("Eingabefeld in App öffnen") {
                showOfferCodeRedemption = true
                #if canImport(UIKit)
                SKPaymentQueue.default().presentCodeRedemptionSheet()
                #endif
            }
            Button("Im App Store einlösen") {
                openAppStoreRedeem()
            }
            Button("Wie funktionieren Promo-Codes?", role: .none) {
                showRedeemInfoAlert = true
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Löse einen von Apple bereitgestellten Aktions- oder Promo-Code für CalorControl Pro ein.")
        }
        .alert("Information zu Gutscheincodes", isPresented: $showRedeemInfoAlert) {
            Button("Verstanden", role: .cancel) {}
            Button("Im App Store öffnen") {
                openAppStoreRedeem()
            }
        } message: {
            Text("Entwickler können in App Store Connect bis zu 100 kostenlose Promo-Codes pro Version für Freunde, Familie und Tester generieren.\n\nDu kannst einen solchen Code entweder direkt hier über das iOS-Systemfenster oder im App Store (unter deinem Profil ➔ 'Code einlösen') eingeben.")
        }
    }
    
    private func redeemOfferCode() {
        showRedeemOptionsDialog = true
    }
    
    private func openAppStoreRedeem() {
        if let url = URL(string: "https://apps.apple.com/redeem?ctx=offercodes&id=6828769525") {
            #if canImport(UIKit)
            UIApplication.shared.open(url)
            #endif
        }
    }
}
