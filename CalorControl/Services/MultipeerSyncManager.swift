import Foundation
import MultipeerConnectivity
import Combine

/// Ermöglicht die blitzschnelle, direkte Direktübertragung von Sicherungen
/// zwischen iPhone und iPad über lokales WLAN / Bluetooth (Peer-to-Peer)
public final class MultipeerSyncManager: NSObject, ObservableObject {
    public static let shared = MultipeerSyncManager()
    
    private let serviceType = "calorbt-sync"
    
    private var myPeerId: MCPeerID!
    private var session: MCSession!
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    
    @Published public var connectedPeers: [MCPeerID] = []
    @Published public var availablePeers: [MCPeerID] = []
    @Published public var isSyncing: Bool = false
    @Published public var lastSyncMessage: String? = nil
    @Published public var receivedBackupToPrompt: AppBackup? = nil
    
    public override init() {
        super.init()
        setupPeer()
    }
    
    private func setupPeer() {
        #if canImport(UIKit)
        let deviceName = UIDevice.current.name
        #else
        let deviceName = "Apple Device"
        #endif
        myPeerId = MCPeerID(displayName: deviceName)
        session = MCSession(peer: myPeerId, securityIdentity: nil, encryptionPreference: .required)
        session.delegate = self
    }
    
    public func startAdvertisingAndBrowsing() {
        stopAdvertisingAndBrowsing()
        
        advertiser = MCNearbyServiceAdvertiser(peer: myPeerId, discoveryInfo: nil, serviceType: serviceType)
        advertiser?.delegate = self
        advertiser?.startAdvertisingPeer()
        
        browser = MCNearbyServiceBrowser(peer: myPeerId, serviceType: serviceType)
        browser?.delegate = self
        browser?.startBrowsingForPeers()
        
        AppLogger.shared.log("SYNC", "Multipeer-Direktsuche gestartet als '\(myPeerId.displayName)'")
    }
    
    public func stopAdvertisingAndBrowsing() {
        advertiser?.stopAdvertisingPeer()
        advertiser = nil
        browser?.stopBrowsingForPeers()
        browser = nil
        availablePeers.removeAll()
    }
    
    /// Verbindet sich mit einem gefundenen Gerät und sendet Sicherungen
    public func connectAndSendBackups(to peer: MCPeerID, backups: [AppBackup]) {
        guard let browser = browser else { return }
        isSyncing = true
        lastSyncMessage = "Verbinde mit \(peer.displayName)..."
        browser.invitePeer(peer, to: session, withContext: nil, timeout: 15)
        
        // Nach Verbindungsaufbau senden
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.sendBackupsPayload(backups: backups, to: [peer])
        }
    }
    
    public func sendBackupsPayload(backups: [AppBackup], to peers: [MCPeerID]) {
        guard !peers.isEmpty else { return }
        do {
            let data = try JSONEncoder().encode(backups)
            try session.send(data, toPeers: peers, with: .reliable)
            DispatchQueue.main.async {
                self.isSyncing = false
                self.lastSyncMessage = "\(backups.count) Sicherung(en) erfolgreich an \(peers.first?.displayName ?? "Gerät") übertragen!"
                AppLogger.shared.log("SYNC", "Sicherungen direkt an \(peers.first?.displayName ?? "") gesendet")
            }
        } catch {
            DispatchQueue.main.async {
                self.isSyncing = false
                self.lastSyncMessage = "Übertragungsfehler: \(error.localizedDescription)"
                AppLogger.shared.log("ERROR", "Multipeer Sende-Fehler: \(error.localizedDescription)")
            }
        }
    }
}

// MARK: - MCSessionDelegate
extension MultipeerSyncManager: MCSessionDelegate {
    public func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        DispatchQueue.main.async {
            self.connectedPeers = session.connectedPeers
            switch state {
            case .connected:
                AppLogger.shared.log("SYNC", "Direkt verbunden mit '\(peerID.displayName)'")
                // Wenn wir Backups haben, automatisch synchronisieren
                let current = BackupManager.shared.backups
                if !current.isEmpty {
                    self.sendBackupsPayload(backups: current, to: [peerID])
                }
            case .connecting:
                self.lastSyncMessage = "Verbindung mit \(peerID.displayName) wird aufgebaut..."
            case .notConnected:
                AppLogger.shared.log("SYNC", "Getrennt von '\(peerID.displayName)'")
            @unknown default:
                break
            }
        }
    }
    
    public func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        if let backups = try? JSONDecoder().decode([AppBackup].self, from: data) {
            DispatchQueue.main.async {
                AppLogger.shared.log("SYNC", "\(backups.count) Sicherung(en) direkt von '\(peerID.displayName)' empfangen!")
                for b in backups {
                    BackupManager.shared.importReceivedBackup(b)
                }
                self.lastSyncMessage = "\(backups.count) Sicherung(en) von '\(peerID.displayName)' empfangen!"
                if let newest = backups.first {
                    self.receivedBackupToPrompt = newest
                }
            }
        }
    }
    
    public func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    public func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    public func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

// MARK: - MCNearbyServiceAdvertiserDelegate
extension MultipeerSyncManager: MCNearbyServiceAdvertiserDelegate {
    public func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID, withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        // Einladung automatisch annehmen, um nahtlos zu synchronisieren
        invitationHandler(true, session)
        AppLogger.shared.log("SYNC", "Verbindungsanfrage von '\(peerID.displayName)' akzeptiert")
    }
}

// MARK: - MCNearbyServiceBrowserDelegate
extension MultipeerSyncManager: MCNearbyServiceBrowserDelegate {
    public func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String : String]?) {
        DispatchQueue.main.async {
            if !self.availablePeers.contains(peerID) {
                self.availablePeers.append(peerID)
                AppLogger.shared.log("SYNC", "Gerät in Reichweite gefunden: '\(peerID.displayName)'")
                // Automatisch verbinden
                browser.invitePeer(peerID, to: self.session, withContext: nil, timeout: 10)
            }
        }
    }
    
    public func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        DispatchQueue.main.async {
            self.availablePeers.removeAll { $0 == peerID }
        }
    }
}
