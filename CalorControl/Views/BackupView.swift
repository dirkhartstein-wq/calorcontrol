import SwiftUI
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#endif

public struct BackupView: View {
    @ObservedObject var manager: ThermostatManager
    @StateObject private var backupManager = BackupManager.shared
    @StateObject private var multipeer = MultipeerSyncManager.shared
    
    @Environment(\.presentationMode) var presentationMode
    @State private var backupToRestore: AppBackup? = nil
    @State private var backupToDelete: AppBackup? = nil
    @State private var showRestoreSuccessAlert: Bool = false
    @State private var showCreateSuccessAlert: Bool = false
    @State private var successMessage: String = ""
    @State private var selectedBackupForDetails: AppBackup? = nil
    
    // AirDrop & Share
    @State private var urlToShare: URL? = nil
    @State private var showShareSheet: Bool = false
    
    // Dateiexport & Dateiimport
    @State private var showFileImporter: Bool = false
    
    public init(manager: ThermostatManager) {
        self.manager = manager
    }
    
    public var body: some View {
        NavigationView {
            List {
                headerSection
                peerToPeerSyncSection
                actionSection
                backupListSection
                cloudInfoSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Sicherung & Synchronisation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Fertig") {
                        presentationMode.wrappedValue.dismiss()
                    }
                }
            }
            .refreshable {
                backupManager.loadAllBackups()
            }
            .alert("Sicherung wiederherstellen?", isPresented: Binding(
                get: { backupToRestore != nil },
                set: { if !$0 { backupToRestore = nil } }
            )) {
                Button("Vorhandene löschen & einspielen", role: .destructive) {
                    if let backup = backupToRestore {
                        manager.restoreFromBackup(backup, clearExisting: true)
                        successMessage = "Vorhandene Einträge wurden entfernt und die \(backup.items.count) Geräte aus '\(backup.title)' eingespielt!"
                        showRestoreSuccessAlert = true
                    }
                    backupToRestore = nil
                }
                Button("Vorhandene behalten (Zusammenführen)") {
                    if let backup = backupToRestore {
                        manager.restoreFromBackup(backup, clearExisting: false)
                        successMessage = "'\(backup.title)' wurde zusammengeführt!"
                        showRestoreSuccessAlert = true
                    }
                    backupToRestore = nil
                }
                Button("Abbrechen", role: .cancel) {
                    backupToRestore = nil
                }
            } message: {
                if let b = backupToRestore {
                    Text("Möchtest du den Sicherungsstand vom \(b.formattedDate) (\(b.items.count) Geräte) einspielen?\n\nHinweis: Bei 'Vorhandene löschen & einspielen' werden alle aktuellen Thermostate auf diesem Gerät entfernt und exakt durch die gesicherten Geräte ersetzt.")
                } else {
                    Text("Möchtest du diesen Sicherungsstand einspielen?")
                }
            }
            .alert("Sicherung löschen?", isPresented: Binding(
                get: { backupToDelete != nil },
                set: { if !$0 { backupToDelete = nil } }
            )) {
                Button("Abbrechen", role: .cancel) {
                    backupToDelete = nil
                }
                Button("Löschen", role: .destructive) {
                    if let b = backupToDelete {
                        backupManager.deleteBackup(id: b.id)
                    }
                    backupToDelete = nil
                }
            } message: {
                Text("Diese Sicherung wird dauerhaft gelöscht.")
            }
            .alert("Neue Sicherung empfangen!", isPresented: Binding(
                get: { multipeer.receivedBackupToPrompt != nil },
                set: { if !$0 { multipeer.receivedBackupToPrompt = nil } }
            )) {
                Button("Vorhandene löschen & einspielen", role: .destructive) {
                    if let b = multipeer.receivedBackupToPrompt {
                        manager.restoreFromBackup(b, clearExisting: true)
                        successMessage = "Bestehende Einträge wurden gelöscht und \(b.items.count) Geräte erfolgreich übernommen!"
                        showRestoreSuccessAlert = true
                    }
                    multipeer.receivedBackupToPrompt = nil
                }
                Button("Vorhandene behalten (Zusammenführen)") {
                    if let b = multipeer.receivedBackupToPrompt {
                        manager.restoreFromBackup(b, clearExisting: false)
                        successMessage = "\(b.items.count) Geräte erfolgreich zusammengeführt!"
                        showRestoreSuccessAlert = true
                    }
                    multipeer.receivedBackupToPrompt = nil
                }
                Button("Nur speichern", role: .cancel) {
                    multipeer.receivedBackupToPrompt = nil
                }
            } message: {
                if let b = multipeer.receivedBackupToPrompt {
                    Text("Es wurde eine Sicherung (\(b.title) mit \(b.items.count) Geräten) empfangen.\n\nMöchtest du die vorhandenen Einträge auf diesem Gerät löschen und durch die übertragenen Geräte ersetzen?")
                } else {
                    Text("Möchtest du die empfangene Sicherung einspielen?")
                }
            }
            .alert("Erfolgreich", isPresented: $showRestoreSuccessAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(successMessage)
            }
            .alert("Sicherung gespeichert", isPresented: $showCreateSuccessAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(successMessage)
            }
            .sheet(item: $selectedBackupForDetails) { backup in
                BackupDetailSheet(backup: backup) {
                    backupToRestore = backup
                }
            }
            .sheet(isPresented: $showShareSheet) {
                if let url = urlToShare {
                    ShareSheetView(activityItems: [url])
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.json, UTType(filenameExtension: "calorbt") ?? .data],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first {
                        _ = url.startAccessingSecurityScopedResource()
                        if let imported = backupManager.importBackup(from: url, into: manager) {
                            successMessage = "Sicherung '\(imported.title)' erfolgreich aus Datei importiert und angewendet!"
                            showRestoreSuccessAlert = true
                        }
                        url.stopAccessingSecurityScopedResource()
                    }
                case .failure(let err):
                    successMessage = "Import-Fehler: \(err.localizedDescription)"
                    showRestoreSuccessAlert = true
                }
            }
        }
        .navigationViewStyle(.stack)
        .onAppear {
            backupManager.loadAllBackups()
            multipeer.startAdvertisingAndBrowsing()
        }
        .onDisappear {
            multipeer.stopAdvertisingAndBrowsing()
        }
    }
    
    // MARK: - Sections
    
    private var headerSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: backupManager.currentDeviceType.iconName)
                        .font(.title2)
                        .foregroundColor(.blue)
                        .frame(width: 32)
                    
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Dieses Gerät: \(backupManager.currentDeviceType.rawValue)")
                            .font(.headline)
                        Text(backupManager.currentDeviceName)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    
                    Spacer()
                    
                    Text("\(backupManager.backups.count)/\(BackupManager.maxBackupCount) Stände")
                        .font(.caption2.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.blue.opacity(0.12))
                        .foregroundColor(.blue)
                        .cornerRadius(8)
                }
                
                Divider()
                
                Text("Sicherungen beginnen mit **iPhone_** oder **iPad_** zur klaren Trennung. Es werden maximal 10 Stände rollierend aufbewahrt. Ältere Stände werden automatisch verworfen.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.vertical, 4)
        }
    }
    
    // MARK: - Direkt-Übertragung zwischen iPhone & iPad (Multipeer)
    
    private var peerToPeerSyncSection: some View {
        Section(header: Text("Direkt-Übertragung (iPhone ↔ iPad)")) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "wave.3.right")
                        .foregroundColor(.orange)
                        .font(.title3)
                    
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Geräte in Reichweite")
                            .font(.subheadline.bold())
                        Text("Überträgt Sicherungen direkt über lokales WLAN & Bluetooth")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    
                    if multipeer.isSyncing {
                        ProgressView().scaleEffect(0.8)
                    }
                }
                
                if let msg = multipeer.lastSyncMessage {
                    Text(msg)
                        .font(.caption2.bold())
                        .foregroundColor(.orange)
                        .padding(.vertical, 2)
                }
                
                if !multipeer.connectedPeers.isEmpty {
                    ForEach(multipeer.connectedPeers, id: \.self) { peer in
                        HStack {
                            Circle().fill(Color.green).frame(width: 8, height: 8)
                            Text("Verbunden mit \(peer.displayName)")
                                .font(.footnote.bold())
                            Spacer()
                            Button("Sicherungen senden") {
                                multipeer.sendBackupsPayload(backups: backupManager.backups, to: [peer])
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.orange)
                            .font(.caption2.bold())
                        }
                    }
                } else if !multipeer.availablePeers.isEmpty {
                    ForEach(multipeer.availablePeers, id: \.self) { peer in
                        HStack {
                            Circle().fill(Color.blue).frame(width: 8, height: 8)
                            Text(peer.displayName)
                                .font(.footnote)
                            Spacer()
                            Button("Verbinden & Senden") {
                                multipeer.connectAndSendBackups(to: peer, backups: backupManager.backups)
                            }
                            .buttonStyle(.bordered)
                            .tint(.orange)
                            .font(.caption2.bold())
                        }
                    }
                } else {
                    HStack {
                        ProgressView()
                            .scaleEffect(0.7)
                            .padding(.trailing, 4)
                        Text("Suche nach anderem Gerät mit geöffneter App...")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            }
            .padding(.vertical, 4)
        }
    }
    
    // MARK: - Aktionen
    
    private var actionSection: some View {
        Section(header: Text("Sicherung erstellen & teilen")) {
            Button(action: {
                let items = manager.exportAllThermostatsForBackup()
                guard !items.isEmpty else {
                    successMessage = "Es sind aktuell keine Thermostate zum Sichern vorhanden."
                    showCreateSuccessAlert = true
                    return
                }
                let backup = backupManager.createAllDevicesBackup(items: items)
                successMessage = "Komplettsicherung '\(backup.id)' für \(items.count) Gerät(e) wurde erfolgreich erstellt!"
                showCreateSuccessAlert = true
                
                // Falls ein Peer verbunden ist, direkt übermitteln
                if !multipeer.connectedPeers.isEmpty {
                    multipeer.sendBackupsPayload(backups: [backup], to: multipeer.connectedPeers)
                }
            }) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(Color.orange.opacity(0.15))
                            .frame(width: 36, height: 36)
                        Image(systemName: "plus.circle.fill")
                            .foregroundColor(.orange)
                            .font(.body)
                    }
                    
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Jetzt alle Geräte sichern")
                            .font(.subheadline.bold())
                            .foregroundColor(.primary)
                        Text("Komplettsicherung aller Raumthermostate")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    
                    Spacer()
                    
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundColor(Color(.tertiaryLabel))
                }
                .padding(.vertical, 4)
            }
            
            Button(action: {
                showFileImporter = true
            }) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(Color.blue.opacity(0.15))
                            .frame(width: 36, height: 36)
                        Image(systemName: "folder.badge.gearshape")
                            .foregroundColor(.blue)
                            .font(.body)
                    }
                    
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Aus Datei / iCloud Drive importieren...")
                            .font(.subheadline.bold())
                            .foregroundColor(.primary)
                        Text("Sicherungsdatei aus Dateien-App auswählen")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    
                    Spacer()
                    
                    Image(systemName: "square.and.arrow.down")
                        .foregroundColor(.blue)
                        .font(.footnote)
                }
                .padding(.vertical, 4)
            }
            
            Button(action: {
                guard !HeatingHistoryStore.shared.entries.isEmpty else {
                    successMessage = "Noch keine Verlaufsdaten für den CSV-Export vorhanden."
                    showCreateSuccessAlert = true
                    return
                }
                if let url = HeatingHistoryStore.shared.exportCSVFileURL() {
                    urlToShare = url
                    showShareSheet = true
                }
            }) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(Color.green.opacity(0.15))
                            .frame(width: 36, height: 36)
                        Image(systemName: "tablecells")
                            .foregroundColor(.green)
                            .font(.body)
                    }
                    
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Heizverlauf als CSV teilen")
                            .font(.subheadline.bold())
                            .foregroundColor(.primary)
                        Text("Per AirDrop, Dateien oder Mail ans Notebook senden")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    
                    Spacer()
                    
                    Image(systemName: "square.and.arrow.up")
                        .foregroundColor(.green)
                        .font(.footnote)
                }
                .padding(.vertical, 4)
            }
        }
    }
    
    // MARK: - Liste der Sicherungen
    
    private var backupListSection: some View {
        Section(header: Text("Gespeicherte Sicherungen (\(backupManager.backups.count))")) {
            if backupManager.backups.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "archivebox")
                        .font(.title2)
                        .foregroundColor(.secondary)
                    Text("Noch keine Sicherungen vorhanden")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    Text("Tippe oben auf 'Jetzt alle Geräte sichern' oder verbinde dein anderes Gerät.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            } else {
                ForEach(backupManager.backups) { backup in
                    HStack(spacing: 12) {
                        // Badge Icon
                        ZStack {
                            Circle()
                                .fill(backup.deviceType == .iPad ? Color.indigo.opacity(0.15) : Color.blue.opacity(0.15))
                                .frame(width: 40, height: 40)
                            Image(systemName: backup.deviceType.iconName)
                                .foregroundColor(backup.deviceType == .iPad ? .indigo : .blue)
                                .font(.body)
                        }
                        
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(backup.title)
                                    .font(.subheadline.bold())
                                    .foregroundColor(.primary)
                                
                                Text(backup.deviceType.rawValue)
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(backup.deviceType == .iPad ? Color.indigo.opacity(0.15) : Color.blue.opacity(0.15))
                                    .foregroundColor(backup.deviceType == .iPad ? .indigo : .blue)
                                    .cornerRadius(6)
                            }
                            
                            HStack(spacing: 6) {
                                Text(backup.formattedDate)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                
                                Text("•")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                
                                Text("\(backup.items.count) Gerät(e)")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                        
                        Spacer()
                        
                        // AirDrop / Teilen Button
                        Button(action: {
                            if let url = backupManager.exportBackupFileURL(backup: backup) {
                                urlToShare = url
                                showShareSheet = true
                            }
                        }) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.subheadline)
                                .foregroundColor(.blue)
                                .padding(8)
                                .background(Color.blue.opacity(0.1))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.borderless)
                        
                        Button("Einspielen") {
                            backupToRestore = backup
                        }
                        .buttonStyle(.bordered)
                        .tint(.orange)
                        .font(.caption.bold())
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        selectedBackupForDetails = backup
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            backupToDelete = backup
                        } label: {
                            Label("Löschen", systemImage: "trash")
                        }
                    }
                }
            }
        }
    }
    
    private var cloudInfoSection: some View {
        Section(header: Text("Übertragung & AirDrop")) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "airdrop")
                        .foregroundColor(.blue)
                        .font(.title3)
                    
                    VStack(alignment: .leading, spacing: 3) {
                        Text("AirDrop & Teilen")
                            .font(.footnote.bold())
                        Text("Tippe neben einer Sicherung auf das Teilen-Symbol, um sie per AirDrop direkt an dein iPad oder iPhone zu senden oder in iCloud Drive abzulegen.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                
                Divider()
                
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "externaldrive.badge.icloud")
                        .foregroundColor(.green)
                        .font(.title3)
                    
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Globales Apple Geräte-Backup")
                            .font(.footnote.bold())
                        Text("Alle Sicherungen liegen im geschützten App-Speicher und werden bei jedem automatischen iOS/iPadOS Backup gesichert.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }
}

/// Share Sheet für AirDrop und Dateien
struct ShareSheetView: UIViewControllerRepresentable {
    let activityItems: [Any]
    
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
        return controller
    }
    
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// Detailansicht eines Sicherungspakets mit Inhaltsübersicht
public struct BackupDetailSheet: View {
    public let backup: AppBackup
    public let onRestore: () -> Void
    @Environment(\.presentationMode) var presentationMode
    
    public var body: some View {
        NavigationView {
            List {
                Section(header: Text("Sicherungsdetails")) {
                    HStack {
                        Text("Sicherungs-ID")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        Spacer()
                        Text(backup.id)
                            .font(.subheadline.bold())
                    }
                    HStack {
                        Text("Erstellt am")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        Spacer()
                        Text(backup.formattedDate)
                            .font(.subheadline)
                    }
                    HStack {
                        Text("Quellgerät")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("\(backup.deviceType.rawValue) (\(backup.deviceName))")
                            .font(.subheadline)
                    }
                    HStack {
                        Text("App-Version")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        Spacer()
                        Text(backup.appVersion)
                            .font(.subheadline)
                    }
                }
                
                Section(header: Text("Enthaltene Geräte (\(backup.items.count))")) {
                    ForEach(backup.items) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(item.displayName)
                                    .font(.headline)
                                Spacer()
                                Text(String(format: "%.1f°C", item.targetTemperature))
                                    .font(.subheadline.bold())
                                    .foregroundColor(.orange)
                            }
                            
                            HStack(spacing: 8) {
                                Text(item.isBoost ? "Boost" : (item.isManual ? "Manuell" : "Auto"))
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.blue.opacity(0.12))
                                    .foregroundColor(.blue)
                                    .cornerRadius(6)
                                
                                Text("Ventil: \(item.valvePosition)%")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                
                                Text("\(item.weeklySchedule.count) Wochentage konfiguriert")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                
                Section {
                    Button(action: {
                        presentationMode.wrappedValue.dismiss()
                        onRestore()
                    }) {
                        HStack {
                            Spacer()
                            Label("Diese Sicherung wiederherstellen", systemImage: "arrow.counterclockwise")
                                .font(.headline)
                                .foregroundColor(.orange)
                            Spacer()
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Sicherungsstand")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Schließen") {
                        presentationMode.wrappedValue.dismiss()
                    }
                }
            }
        }
    }
}
