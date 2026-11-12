import SwiftUI
import StoreKit

/// Paywall / Vollversions-Ansicht für CalorControl Pro (Einmalkauf 3,99 € ab dem 2. Thermostat)
public struct ProUpgradeView: View {
    @ObservedObject var store = StoreManager.shared
    @Environment(\.presentationMode) var presentationMode
    
    @State private var showOfferCodeRedemption: Bool = false
    @State private var showRedeemOptionsDialog: Bool = false
    @State private var showRedeemInfoAlert: Bool = false
    
    public init() {}
    
    public var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 24) {
                    // Header Icon & Titel
                    VStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [.orange, .red],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 84, height: 84)
                                .shadow(color: .orange.opacity(0.35), radius: 12, x: 0, y: 6)
                            
                            Image(systemName: store.isProUnlocked ? "checkmark.seal.fill" : "crown.fill")
                                .font(.system(size: 38))
                                .foregroundColor(.white)
                        }
                        .padding(.top, 12)
                        
                        Text("CalorControl Pro")
                            .font(.title.bold())
                        
                        Text(store.isProUnlocked
                             ? "Vielen Dank! Die Vollversion für unbegrenzt viele Thermostate ist auf diesem Gerät aktiviert."
                             : "Steuere das 1. Thermostat dauerhaft kostenlos – oder schalte mit einem fairen Einmalkauf unbegrenzt viele Thermostate im ganzen Haus frei.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                    }
                    
                    // Vergleichs- / Feature-Karten
                    VStack(alignment: .leading, spacing: 16) {
                        featureRow(
                            icon: "infinity.circle.fill",
                            color: .orange,
                            title: "Unbegrenzt viele Raumthermostate",
                            subtitle: "Verwalte ab dem 2. Thermostat alle Heizkörper in Wohnung & Haus (Wohnzimmer, Bad, Küche, Schlafzimmer u.v.m.)."
                        )
                        
                        featureRow(
                            icon: "ipad.and.iphone",
                            color: .blue,
                            title: "Einmal zahlen – auf iPhone, iPad & Mac nutzen",
                            subtitle: "Ein einziger Kauf über deine Apple-ID schaltet CalorControl Pro automatisch auf all deinen Geräten frei."
                        )
                        
                        featureRow(
                            icon: "arrow.triangle.2.circlepath.icloud.fill",
                            color: .green,
                            title: "Komplettsicherung & iPad-Synchronisation",
                            subtitle: "Sichere und übertrage alle Räume inklusive ihrer 7-Tage-Wochenprogramme mit einem Fingertipp."
                        )
                        
                        featureRow(
                            icon: "hand.thumbsup.fill",
                            color: .purple,
                            title: "Kein Abo • Keine Folgekosten",
                            subtitle: "Einmaliger Festpreis von \(store.displayPrice) – dauerhafte Freischaltung inklusive zukünftiger Updates."
                        )
                        
                        featureRow(
                            icon: "person.2.fill",
                            color: .pink,
                            title: "Inklusive Apple-Familienfreigabe",
                            subtitle: "Einmal kaufen – automatisch mit bis zu 5 weiteren Familienmitgliedern in deinem Haushalt teilen."
                        )
                    }
                    .padding(20)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(18)
                    .padding(.horizontal)
                    
                    // Fehlermeldung / Hinweis falls vorhanden
                    if let error = store.purchaseError {
                        Text(error)
                            .font(.caption)
                            .foregroundColor(.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                    
                    // Kauf-Button oder Status
                    if store.isProUnlocked {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.green)
                            Text("CalorControl Pro ist aktiv")
                                .font(.headline)
                                .foregroundColor(.green)
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.green.opacity(0.14))
                        .cornerRadius(14)
                        .padding(.horizontal)
                    } else {
                        VStack(spacing: 12) {
                            Button(action: {
                                Task {
                                    let success = await store.purchasePro()
                                    if success {
                                        presentationMode.wrappedValue.dismiss()
                                    }
                                }
                            }) {
                                HStack {
                                    if store.isPurchasing {
                                        ProgressView()
                                            .tint(.white)
                                            .padding(.trailing, 6)
                                    }
                                    Text("Vollversion freischalten • \(store.displayPrice) (Einmalig)")
                                        .font(.headline.bold())
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                                .background(
                                    LinearGradient(
                                        colors: [.orange, .red],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .foregroundColor(.white)
                                .cornerRadius(14)
                                .shadow(color: .orange.opacity(0.3), radius: 8, x: 0, y: 4)
                            }
                            .disabled(store.isPurchasing)
                            
                            Button(action: {
                                Task {
                                    await store.restorePurchases()
                                }
                            }) {
                                Text("Bereits gekauft? Einkauf wiederherstellen")
                                    .font(.footnote.weight(.medium))
                                    .foregroundColor(.blue)
                                    .padding(.vertical, 4)
                            }
                            .disabled(store.isPurchasing)
                            
                            Button(action: redeemOfferCode) {
                                HStack(spacing: 6) {
                                    Image(systemName: "giftcard")
                                    Text("Gutscheincode einlösen")
                                }
                                .font(.footnote.weight(.medium))
                                .foregroundColor(.orange)
                                .padding(.vertical, 2)
                            }
                        }
                        .padding(.horizontal)
                    }
                    
                    // Rechtliche Links (Pflicht für App Store Review)
                    HStack(spacing: 16) {
                        if let privacyURL = URL(string: "https://dirkhartstein-wq.github.io/calorcontrol/") {
                            Link("Datenschutzerklärung", destination: privacyURL)
                        }
                        Text("•").foregroundColor(.secondary)
                        if let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/") {
                            Link("Nutzungsbedingungen (EULA)", destination: termsURL)
                        }
                    }
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .padding(.top, 4)
                    
                    if store.isDirectXcodeInstall {
                        Divider().padding(.horizontal)
                        VStack(spacing: 6) {
                            Text("Entwickler-Vorschau (nur auf Xcode-Testgeräten sichtbar)")
                                .font(.caption2.bold())
                                .foregroundColor(.secondary)
                            Button(action: {
                                store.toggleDebugProStatus()
                            }) {
                                Label(
                                    store.isProUnlocked ? "Zum Testen auf 'Basis (1 Gerät gratis)' umschalten" : "Zum Testen auf 'Pro (Unbegrenzt)' umschalten",
                                    systemImage: "wrench.and.screwdriver"
                                )
                                .font(.caption.bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Color(.tertiarySystemFill))
                                .cornerRadius(8)
                            }
                        }
                        .padding(.bottom, 16)
                    }
                }
                .padding(.bottom, 24)
            }
            .navigationTitle("Vollversion")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Schließen") {
                        presentationMode.wrappedValue.dismiss()
                    }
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
    
    private func featureRow(icon: String, color: Color, title: String, subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundColor(color)
                .frame(width: 30)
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
