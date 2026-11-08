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
    
    private init() {
        // 1. Aus Keychain laden (Offline-Fähigkeit)
        if let data = KeychainStore.shared.load(key: keychainUnlockedKey),
           let flag = String(data: data, encoding: .utf8), flag == "true" {
            self.isProUnlocked = true
        }
        
        // 2. Auf deinen eigenen Entwicklungsgeräten (Debug-Build / RLV-iPhone & RLV-iPad)
        //    standardmäßig freigeschaltet lassen, aber zum Testen umschaltbar machen
        #if DEBUG
        if UserDefaults.standard.object(forKey: "DebugOverrideProStatus") == nil {
            self.isProUnlocked = true
        } else {
            self.isProUnlocked = UserDefaults.standard.bool(forKey: "DebugOverrideProStatus")
        }
        #endif
        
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
    
    /// Preis-Anzeige (aus dem App Store geladen oder Fallback "3,99 €")
    public var displayPrice: String {
        proProduct?.displayPrice ?? "3,99 €"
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
    
    /// Startet den Einmalkauf über den nativen Apple App Store Dialog
    public func purchasePro() async -> Bool {
        purchaseError = nil
        isPurchasing = true
        defer { isPurchasing = false }
        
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
    
    #if DEBUG
    /// Erlaubt dir im Debug-Modus das Umschalten zwischen "Basis (1 Thermostat gratis)" und "Pro (Unbegrenzt)"
    public func toggleDebugProStatus() {
        isProUnlocked.toggle()
        UserDefaults.standard.set(isProUnlocked, forKey: "DebugOverrideProStatus")
        AppLogger.shared.log("STORE", "Test-Modus: CalorControl Pro ist jetzt \(isProUnlocked ? "AKTIV" : "INAKTIV (1-Gerät-Limit)")")
    }
    #endif
}
