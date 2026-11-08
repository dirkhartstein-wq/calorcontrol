import SwiftUI

public struct LogView: View {
    @ObservedObject private var logger = AppLogger.shared
    @Environment(\.presentationMode) var presentationMode
    @State private var copied: Bool = false
    @State private var searchText: String = ""
    @State private var showSupportMail: Bool = false
    @State private var showShareLogSheet: Bool = false
    @State private var logFileURLToShare: URL? = nil
    
    public init() {}
    
    private var filteredEntries: [AppLogger.LogEntry] {
        if searchText.trimmingCharacters(in: .whitespaces).isEmpty {
            return logger.entries
        }
        return logger.entries.filter {
            $0.message.localizedCaseInsensitiveContains(searchText) ||
            $0.category.localizedCaseInsensitiveContains(searchText)
        }
    }
    
    public var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                // Info-Banner & Quick Actions
                VStack(spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("CalorControl Diagnoselog")
                                .font(.headline)
                            Text("\(AppVersion.fullString) • \(logger.entries.count) Einträge")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        
                        // Button: Support-Mail mit Log-Datei senden
                        Button(action: {
                            #if canImport(MessageUI) && canImport(UIKit)
                            if SupportMailComposerView.canSendMail {
                                showSupportMail = true
                            } else {
                                SupportMailHelper.openFallbackMailLink()
                            }
                            #else
                            SupportMailHelper.openFallbackMailLink()
                            #endif
                        }) {
                            HStack(spacing: 6) {
                                Image(systemName: "envelope.fill")
                                Text("Support-Mail")
                            }
                            .font(.subheadline.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color.orange)
                            .foregroundColor(.white)
                            .cornerRadius(10)
                        }
                        
                        // Button: In Zwischenablage kopieren
                        Button(action: {
                            logger.copyToClipboard()
                            copied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                                copied = false
                            }
                        }) {
                            HStack(spacing: 6) {
                                Image(systemName: copied ? "checkmark.circle.fill" : "doc.on.doc")
                                Text(copied ? "Kopiert!" : "Kopieren")
                            }
                            .font(.subheadline.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(copied ? Color.green : Color.blue)
                            .foregroundColor(.white)
                            .cornerRadius(10)
                        }
                    }
                    
                    // Suche
                    HStack {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(.secondary)
                        TextField("Protokoll durchsuchen...", text: $searchText)
                            .font(.subheadline)
                        if !searchText.isEmpty {
                            Button(action: { searchText = "" }) {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .padding(8)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(8)
                }
                .padding()
                .background(Color(.systemGroupedBackground))
                
                Divider()
                
                // Logliste in Monospace
                if filteredEntries.isEmpty {
                    VStack(spacing: 8) {
                        Spacer()
                        Image(systemName: "text.alignleft")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text(searchText.isEmpty ? "Keine Logeinträge vorhanden" : "Keine Treffer für '\(searchText)'")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(filteredEntries) { entry in
                                    HStack(alignment: .top, spacing: 6) {
                                        Text(entry.timeString)
                                            .font(.system(size: 11, weight: .regular, design: .monospaced))
                                            .foregroundColor(.secondary)
                                        
                                        Text("[\(entry.category)]")
                                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                                            .foregroundColor(categoryColor(for: entry.category))
                                        
                                        Text(entry.message)
                                            .font(.system(size: 11, weight: .regular, design: .monospaced))
                                            .foregroundColor(.primary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 2)
                                    .id(entry.id)
                                }
                            }
                            .padding(.vertical, 8)
                        }
                    }
                }
            }
            .navigationTitle("Diagnose & Log")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(action: {
                        logger.clear()
                    }) {
                        Label("Leeren", systemImage: "trash")
                            .foregroundColor(.red)
                    }
                }
                
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Fertig") {
                        presentationMode.wrappedValue.dismiss()
                    }
                    .font(.body.bold())
                }
            }
            #if canImport(MessageUI) && canImport(UIKit)
            .sheet(isPresented: $showSupportMail) {
                SupportMailComposerView()
            }
            #endif
        }
    }
    
    private func categoryColor(for category: String) -> Color {
        switch category {
        case "BLE":
            return .blue
        case "CMD":
            return .orange
        case "STATUS":
            return .green
        case "SYSTEM":
            return .purple
        case "ERROR":
            return .red
        default:
            return .primary
        }
    }
}
