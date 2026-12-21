import SwiftUI
import Charts

/// Heizaktivitäts- & Ventil-Verlauf mit Swift Charts und CSV-Export über das iOS Teilen-Menü
public struct HeatingHistoryView: View {
    @ObservedObject var manager: ThermostatManager
    @ObservedObject private var historyStore = HeatingHistoryStore.shared
    @Environment(\.presentationMode) var presentationMode
    
    @State private var selectedDeviceId: UUID? = nil
    @State private var selectedRange: HistoryRange = .week
    @State private var csvURLToShare: URL? = nil
    @State private var showShareSheet: Bool = false
    @State private var showClearAlert: Bool = false
    
    public enum HistoryRange: String, CaseIterable, Identifiable {
        case day = "24 Std."
        case week = "7 Tage"
        case month = "30 Tage"
        
        public var id: String { rawValue }
        
        var seconds: TimeInterval {
            switch self {
            case .day: return 24 * 60 * 60
            case .week: return 7 * 24 * 60 * 60
            case .month: return 30 * 24 * 60 * 60
            }
        }
    }
    
    public init(manager: ThermostatManager, initialDeviceId: UUID? = nil) {
        self.manager = manager
        self._selectedDeviceId = State(initialValue: initialDeviceId)
    }
    
    private var filteredEntries: [HeatingHistoryEntry] {
        let cutoff = Date().addingTimeInterval(-selectedRange.seconds)
        return historyStore.entries.filter { entry in
            entry.timestamp >= cutoff && (selectedDeviceId == nil || entry.deviceId == selectedDeviceId)
        }.sorted { $0.timestamp < $1.timestamp }
    }
    
    private var avgTemperature: Double {
        guard !filteredEntries.isEmpty else { return 0 }
        return filteredEntries.map(\.targetTemperature).reduce(0, +) / Double(filteredEntries.count)
    }
    
    private var avgValve: Int {
        guard !filteredEntries.isEmpty else { return 0 }
        let sum = filteredEntries.map(\.valvePosition).reduce(0, +)
        return Int(round(Double(sum) / Double(filteredEntries.count)))
    }
    
    public var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    filterControls
                    kpiRow
                    
                    if filteredEntries.isEmpty {
                        emptyStateCard
                    } else {
                        valveChartCard
                        temperatureChartCard
                    }
                    
                    exportSectionCard
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Heizverlauf & CSV")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(action: exportCSV) {
                        Label("CSV", systemImage: "square.and.arrow.up")
                    }
                    .disabled(filteredEntries.isEmpty)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Fertig") {
                        presentationMode.wrappedValue.dismiss()
                    }
                    .font(.body.bold())
                }
            }
            .sheet(isPresented: $showShareSheet) {
                if let url = csvURLToShare {
                    ShareSheetView(activityItems: [url])
                }
            }
            .alert("Heizverlauf löschen?", isPresented: $showClearAlert) {
                Button("Abbrechen", role: .cancel) {}
                Button("Löschen", role: .destructive) {
                    historyStore.clearHistory()
                }
            } message: {
                Text("Alle lokal und in iCloud gespeicherten Verlaufswerte werden unwiderruflich entfernt.")
            }
        }
        .navigationViewStyle(.stack)
    }
    
    private var filterControls: some View {
        VStack(spacing: 10) {
            Picker("Zeitraum", selection: $selectedRange) {
                ForEach(HistoryRange.allCases) { range in
                    Text(LocalizedStringKey(range.rawValue)).tag(range)
                }
            }
            .pickerStyle(.segmented)
            
            HStack {
                Text("Thermostat")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                Spacer()
                Picker("Thermostat", selection: $selectedDeviceId) {
                    Text("Alle Räume").tag(UUID?.none)
                    ForEach(manager.discoveredDevices) { dev in
                        Text(dev.displayName).tag(UUID?.some(dev.id))
                    }
                }
                .pickerStyle(.menu)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(.secondarySystemGroupedBackground))
            .cornerRadius(12)
        }
    }
    
    private var kpiRow: some View {
        HStack(spacing: 10) {
            kpiCard(title: "Ø Solltemp", value: filteredEntries.isEmpty ? "–" : String(format: "%.1f°C", avgTemperature), color: .orange)
            kpiCard(title: "Ø Ventil", value: filteredEntries.isEmpty ? "–" : "\(avgValve)%", color: .red)
            kpiCard(title: "Messpunkte", value: "\(filteredEntries.count)", color: .blue)
        }
    }
    
    private func kpiCard(title: String, value: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.headline.bold())
                .foregroundColor(color)
            Text(LocalizedStringKey(title))
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(14)
    }
    
    private var valveChartCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Ventilöffnung (%)", systemImage: "gauge.with.needle")
                .font(.subheadline.bold())
                .foregroundColor(.orange)
            
            Chart(filteredEntries) { entry in
                AreaMark(
                    x: .value("Zeit", entry.timestamp),
                    y: .value("Ventil", entry.valvePosition)
                )
                .foregroundStyle(Color.orange.opacity(0.18).gradient)
                .interpolationMethod(.catmullRom)
                
                LineMark(
                    x: .value("Zeit", entry.timestamp),
                    y: .value("Ventil", entry.valvePosition)
                )
                .foregroundStyle(by: .value("Raum", entry.deviceName))
                .lineStyle(StrokeStyle(lineWidth: 2))
            }
            .chartYScale(domain: 0...100)
            .frame(height: 190)
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(16)
    }
    
    private var temperatureChartCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Solltemperatur (°C)", systemImage: "thermometer.medium")
                .font(.subheadline.bold())
                .foregroundColor(.red)
            
            Chart(filteredEntries) { entry in
                LineMark(
                    x: .value("Zeit", entry.timestamp),
                    y: .value("Temp", entry.targetTemperature)
                )
                .foregroundStyle(by: .value("Raum", entry.deviceName))
                .lineStyle(StrokeStyle(lineWidth: 2.2))
                .interpolationMethod(.stepEnd)
            }
            .chartYScale(domain: 4...30)
            .frame(height: 190)
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(16)
    }
    
    private var emptyStateCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "chart.xyaxis.line")
                .font(.largeTitle)
                .foregroundColor(.secondary)
            Text("Noch keine Verlaufswerte vorhanden")
                .font(.headline)
            Text("Bei jeder Verbindung oder Statusänderung zeichnet CalorControl automatisch Solltemperatur und Ventilöffnung lokal und in iCloud auf.")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(16)
    }
    
    private var exportSectionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: exportCSV) {
                HStack {
                    Image(systemName: "square.and.arrow.up")
                    Text("Als CSV-Datei teilen (Notebook / Excel)")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(filteredEntries.isEmpty ? Color(.tertiarySystemFill) : Color.orange)
                .foregroundColor(filteredEntries.isEmpty ? .secondary : .white)
                .cornerRadius(12)
            }
            .disabled(filteredEntries.isEmpty)
            
            HStack {
                Image(systemName: "icloud.fill")
                    .foregroundColor(.blue)
                    .font(.caption)
                Text("Verlauf wird automatisch in iCloud gesichert (bis zu 500 Einträge).")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            
            if !historyStore.entries.isEmpty {
                Button(role: .destructive) {
                    showClearAlert = true
                } label: {
                    Text("Verlauf zurücksetzen")
                        .font(.caption)
                        .foregroundColor(.red)
                }
                .padding(.top, 2)
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(16)
    }
    
    private func exportCSV() {
        if let url = historyStore.exportCSVFileURL(deviceId: selectedDeviceId) {
            csvURLToShare = url
            showShareSheet = true
        }
    }
}
