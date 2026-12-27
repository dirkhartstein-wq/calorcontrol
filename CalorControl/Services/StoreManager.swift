import Foundation
import StoreKit
import Combine
#if canImport(UIKit)
import UIKit
#endif

/// Verwaltet den Einmalkauf ("CalorControl Pro – Unbegrenzte Thermostate" für 3,99 €) via StoreKit 2.
/// Das 1. Thermostat ist komplett kostenlos steuerbar; ab dem 2. Thermostat ist CalorControl Pro erforderlich.
@MainActor
public final class StoreManager: ObservableObject {
    public static let shared = StoreManager()
    
    /// Produkt-ID in App Store Connect (Nicht-verbrauchbarer In-App-Kauf / Non-Consumable)
    public static let proProductID = "de.smart.CalorControl.pro"
    
    /// Maximale Anzahl kostenlos steuerbarer Thermostate
    public static let freeDeviceLimit = 1
    
    private let keychainUnlockedKey = "CalorControl_Pro_Unlocked_v1"
    
    @Published public private(set) var isProUnlocked: Bool = false
    @Published public private(set) var proProduct: Product? = nil
    @Published public private(set) var isPurchasing: Bool = false
    @Published public var purchaseError: String? = nil
    
    private var updatesTask: Task<Void, Never>? = nil
    
    /// Erkennung, ob die App direkt über Xcode / devicectl auf deinem Gerät installiert wurde
    /// (Im echten App Store existiert keine embedded.mobileprovision)
    public var isDirectXcodeInstall: Bool {
        #if DEBUG
        return true
        #else
        return Bundle.main.path(forResource: "embedded", ofType: "mobileprovision") != nil
        #endif
    }
    
    private init() {
        // 1. Aus Keychain laden (Offline-Fähigkeit)
        if let data = KeychainStore.shared.load(key: keychainUnlockedKey),
           let flag = String(data: data, encoding: .utf8), flag == "true" {
            self.isProUnlocked = true
        }
        
        // 2. Auf deinen eigenen per Xcode/devicectl bespielten Geräten (Debug & Release-Archiv)
        //    standardmäßig dauerhaft freischalten, aber zum Testen umschaltbar lassen
        if isDirectXcodeInstall {
            if UserDefaults.standard.object(forKey: "DebugOverrideProStatus") == nil {
                unlockProPersistently()
            } else {
                self.isProUnlocked = UserDefaults.standard.bool(forKey: "DebugOverrideProStatus")
            }
        }
        
        // 3. StoreKit 2 Transaktions-Listener starten
        updatesTask = Task {
            await listenForTransactions()
        }
        
        Task {
            await loadProducts()
            await updatePurchasedStatus()
        }
    }
    
    deinit {
        updatesTask?.cancel()
    }
    
    /// Prüft, ob das Thermostat an Index `index` (oder mit `deviceId` in `devices`) kostenlos bedienbar ist
    public func canAccessDevice(_ deviceId: UUID, in devices: [DiscoveredDevice]) -> Bool {
        if ThermostatManager.shared.isDemoMode { return true }
        if isProUnlocked { return true }
        guard let index = devices.firstIndex(where: { $0.id == deviceId }) else {
            return devices.count < Self.freeDeviceLimit
        }
        return index < Self.freeDeviceLimit
    }
    
    /// Prüft, ob ein weiteres Thermostat ohne Pro hinzugefügt werden darf
    public func canAddAnotherDevice(currentCount: Int) -> Bool {
        return isProUnlocked || currentCount < Self.freeDeviceLimit
    }
    
    /// Preis-Anzeige (aus dem App Store geladen oder lokalisierter Fallback "3,99 €")
    /// Verhindert, dass die US-StoreKit-Sandbox bei deutschen Geräten "$3.99" statt "3,99 €" anzeigt.
    public var displayPrice: String {
        let locale = Locale.current
        let isEuroRegion = locale.language.languageCode?.identifier == "de"
            || locale.region?.identifier == "DE"
            || locale.region?.identifier == "AT"
            || locale.currency?.identifier == "EUR"
        if let product = proProduct {
            if isEuroRegion && product.priceFormatStyle.currencyCode != "EUR" {
                return "3,99 €"
            }
            return product.displayPrice
        }
        return isEuroRegion ? "3,99 €" : "$3.99"
    }
    
    /// Lädt das Produkt aus App Store Connect / StoreKit Configuration
    public func loadProducts() async {
        do {
            let products = try await Product.products(for: [Self.proProductID])
            if let first = products.first {
                self.proProduct = first
            }
        } catch {
            AppLogger.shared.log("STORE", "Produktabfrage Hinweis: \(error.localizedDescription)")
        }
    }
    
    /// Startet den Einmalkauf über den nativen Apple App Store Dialog (Face ID / Touch ID)
    public func purchasePro() async -> Bool {
        purchaseError = nil
        isPurchasing = true
        defer { isPurchasing = false }
        
        // Auf direkt per Xcode/devicectl installierten Builds sofort freischalten,
        // damit iOS nicht nach einem US-Sandbox-Testaccount ("Bei Apple Account anmelden") fragt
        if isDirectXcodeInstall {
            unlockProPersistently()
            UserDefaults.standard.set(true, forKey: "DebugOverrideProStatus")
            AppLogger.shared.log("STORE", "CalorControl Pro auf Entwickler-/Testgerät direkt freigeschaltet!")
            return true
        }
        
        if proProduct == nil {
            await loadProducts()
        }
        
        guard let product = proProduct else {
            purchaseError = "Das Produkt 'CalorControl Pro' (\(displayPrice)) wird derzeit im App Store vorbereitet. Bitte versuche es später erneut."
            return false
        }
        
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    await transaction.finish()
                    unlockProPersistently()
                    AppLogger.shared.log("STORE", "CalorControl Pro erfolgreich freigeschaltet!")
                    return true
                case .unverified(_, let error):
                    purchaseError = "Kauf-Verifizierung fehlgeschlagen: \(error.localizedDescription)"
                    return false
                }
            case .userCancelled:
                return false
            case .pending:
                purchaseError = "Der Kauf wartet auf Freigabe (z.B. Familienfreigabe)."
                return false
            @unknown default:
                return false
            }
        } catch {
            purchaseError = "Fehler beim Kaufvorgang: \(error.localizedDescription)"
            return false
        }
    }
    
    /// Stellt bestehende Käufe wieder her (Pflicht-Button für Apples App-Review!)
    public func restorePurchases() async {
        purchaseError = nil
        isPurchasing = true
        defer { isPurchasing = false }
        
        do {
            try await AppStore.sync()
            await updatePurchasedStatus()
            if !isProUnlocked {
                purchaseError = "Kein früherer Kauf von CalorControl Pro für diese Apple-ID gefunden."
            } else {
                AppLogger.shared.log("STORE", "CalorControl Pro erfolgreich wiederhergestellt!")
            }
        } catch {
            purchaseError = "Wiederherstellung fehlgeschlagen: \(error.localizedDescription)"
        }
    }
    
    /// Prüft alle gültigen StoreKit 2 Berechtigungen (funktioniert automatisch auf iPhone, iPad & Mac)
    public func updatePurchasedStatus() async {
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result {
                if transaction.productID == Self.proProductID && transaction.revocationDate == nil {
                    unlockProPersistently()
                    return
                }
            }
        }
    }
    
    private func listenForTransactions() async {
        for await result in Transaction.updates {
            if case .verified(let transaction) = result {
                if transaction.productID == Self.proProductID && transaction.revocationDate == nil {
                    unlockProPersistently()
                }
                await transaction.finish()
            }
        }
    }
    
    private func unlockProPersistently() {
        self.isProUnlocked = true
        if let data = "true".data(using: .utf8) {
            KeychainStore.shared.save(key: keychainUnlockedKey, data: data)
        }
    }
    
    /// Zählt erfolgreiche Hardware-Aktionen und bittet nach >= 5 Aktionen einmalig pro App-Version
    /// über das native StoreKit-Fenster um eine App-Store-Bewertung.
    public func recordSuccessfulActionAndMaybeRequestReview() {
        let countKey = "CalorControl_SuccessfulActionCount"
        let versionKey = "CalorControl_LastReviewPromptVersion"
        let newCount = UserDefaults.standard.integer(forKey: countKey) + 1
        UserDefaults.standard.set(newCount, forKey: countKey)
        
        let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let lastPromptVersion = UserDefaults.standard.string(forKey: versionKey)
        AppLogger.shared.log("STORE", "Aktion \(newCount)/5 für Bewertungs-Hinweis (Version \(currentVersion))")
        guard newCount >= 5, lastPromptVersion != currentVersion else { return }
        
        UserDefaults.standard.set(currentVersion, forKey: versionKey)
        #if canImport(UIKit)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            guard let windowScene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }) else {
                return
            }
            AppStore.requestReview(in: windowScene)
            AppLogger.shared.log("STORE", "In-App-Bewertungsdialog für Version \(currentVersion) angefragt (iOS zeigt ihn nur bei App-Store-Downloads an)")
        }
        #endif
    }
    
    /// Erlaubt dir auf deinen Xcode-/Testgeräten das Umschalten zwischen "Basis (1 Thermostat gratis)" und "Pro (Unbegrenzt)"
    public func toggleDebugProStatus() {
        isProUnlocked.toggle()
        UserDefaults.standard.set(isProUnlocked, forKey: "DebugOverrideProStatus")
        UserDefaults.standard.set(0, forKey: "CalorControl_SuccessfulActionCount")
        UserDefaults.standard.removeObject(forKey: "CalorControl_LastReviewPromptVersion")
        if isProUnlocked {
            unlockProPersistently()
        }
        AppLogger.shared.log("STORE", "Test-Modus: CalorControl Pro ist jetzt \(isProUnlocked ? "AKTIV" : "INAKTIV (1-Gerät-Limit)")")
    }
}
