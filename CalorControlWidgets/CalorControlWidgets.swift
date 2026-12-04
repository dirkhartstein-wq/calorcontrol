import WidgetKit
import SwiftUI

struct ThermostatTimelineEntry: TimelineEntry {
    let date: Date
    let snapshots: [WidgetThermostatSnapshot]
}

struct ThermostatTimelineProvider: TimelineProvider {
    private static let sampleSnapshots: [WidgetThermostatSnapshot] = [
        WidgetThermostatSnapshot(id: UUID(), name: "Wohnzimmer", temperature: 21.5, valvePosition: 38, modeLabel: "Auto", isBoost: false, isHoliday: false, isLowBattery: false, lastUpdated: Date()),
        WidgetThermostatSnapshot(id: UUID(), name: "Bad", temperature: 23.0, valvePosition: 80, modeLabel: "Boost", isBoost: true, isHoliday: false, isLowBattery: false, lastUpdated: Date()),
        WidgetThermostatSnapshot(id: UUID(), name: "Küche", temperature: 19.5, valvePosition: 15, modeLabel: "Auto", isBoost: false, isHoliday: false, isLowBattery: false, lastUpdated: Date()),
        WidgetThermostatSnapshot(id: UUID(), name: "Schlafzimmer", temperature: 17.0, valvePosition: 0, modeLabel: "Manuell", isBoost: false, isHoliday: false, isLowBattery: false, lastUpdated: Date())
    ]
    
    func placeholder(in context: Context) -> ThermostatTimelineEntry {
        ThermostatTimelineEntry(date: Date(), snapshots: Self.sampleSnapshots)
    }
    
    func getSnapshot(in context: Context, completion: @escaping (ThermostatTimelineEntry) -> Void) {
        let loaded = WidgetSnapshotStore.load()
        completion(ThermostatTimelineEntry(date: Date(), snapshots: loaded.isEmpty ? Self.sampleSnapshots : loaded))
    }
    
    func getTimeline(in context: Context, completion: @escaping (Timeline<ThermostatTimelineEntry>) -> Void) {
        let loaded = WidgetSnapshotStore.load()
        let entry = ThermostatTimelineEntry(date: Date(), snapshots: loaded)
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date().addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
    }
}

struct CalorControlWidgetEntryView: View {
    var entry: ThermostatTimelineEntry
    @Environment(\.widgetFamily) var family
    
    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                smallWidget
            case .systemMedium:
                mediumWidget
            case .accessoryCircular:
                accessoryCircularWidget
            case .accessoryRectangular:
                accessoryRectangularWidget
            default:
                smallWidget
            }
        }
        .widgetBackgroundCompat()
    }
    
    @ViewBuilder
    private var smallWidget: some View {
        if let first = entry.snapshots.first {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: "flame.fill")
                        .foregroundColor(.orange)
                        .font(.caption.bold())
                    Spacer()
                    if first.isLowBattery {
                        Image(systemName: "battery.25")
                            .foregroundColor(.red)
                            .font(.caption2)
                    }
                    Text(LocalizedStringKey(first.modeLabel))
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(colorForSnapshot(first).opacity(0.18))
                        .foregroundColor(colorForSnapshot(first))
                        .cornerRadius(5)
                }
                
                Spacer(minLength: 2)
                
                Text(first.name)
                    .font(.subheadline.bold())
                    .lineLimit(1)
                
                Text(String(format: "%.1f °C", first.temperature))
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundColor(colorForSnapshot(first))
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)
                
                HStack(spacing: 4) {
                    Image(systemName: "gauge.with.needle")
                        .font(.caption2)
                    Text("Ventil: \(first.valvePosition)%")
                        .font(.caption2)
                }
                .foregroundColor(.secondary)
            }
            .padding(14)
        } else {
            emptyStateView
        }
    }
    
    @ViewBuilder
    private var mediumWidget: some View {
        if entry.snapshots.isEmpty {
            emptyStateView
        } else {
            let items = Array(entry.snapshots.prefix(4))
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "flame.fill")
                        .foregroundColor(.orange)
                        .font(.caption.bold())
                    Text("CalorControl")
                        .font(.caption.bold())
                        .foregroundColor(.secondary)
                    Spacer()
                    Text("\(entry.snapshots.count) \(entry.snapshots.count == 1 ? "Thermostat" : "Thermostate")")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(items) { item in
                        HStack(spacing: 6) {
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 3) {
                                    Text(item.name)
                                        .font(.caption.bold())
                                        .lineLimit(1)
                                    if item.isLowBattery {
                                        Image(systemName: "battery.25")
                                            .font(.system(size: 9))
                                            .foregroundColor(.red)
                                    }
                                }
                                HStack(spacing: 4) {
                                    Text(LocalizedStringKey(item.modeLabel))
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundColor(colorForSnapshot(item))
                                    Text("• \(item.valvePosition)%")
                                        .font(.system(size: 9))
                                        .foregroundColor(.secondary)
                                }
                            }
                            Spacer(minLength: 2)
                            Text(String(format: "%.1f°", item.temperature))
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .foregroundColor(colorForSnapshot(item))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(Color.primary.opacity(0.06))
                        .cornerRadius(9)
                    }
                }
            }
            .padding(14)
        }
    }
    
    @ViewBuilder
    private var accessoryCircularWidget: some View {
        if let first = entry.snapshots.first {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 1) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 10))
                    Text(String(format: "%.1f°", first.temperature))
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .minimumScaleFactor(0.75)
                    Text(first.name)
                        .font(.system(size: 7, weight: .medium))
                        .lineLimit(1)
                }
                .padding(4)
            }
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "flame.fill")
            }
        }
    }
    
    @ViewBuilder
    private var accessoryRectangularWidget: some View {
        if let first = entry.snapshots.first {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill")
                        .font(.caption2)
                    Text(first.name)
                        .font(.caption.bold())
                        .lineLimit(1)
                }
                Text(String(format: "%.1f °C • %d%%", first.temperature, first.valvePosition))
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                Text(LocalizedStringKey(first.modeLabel))
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text("CalorControl")
                    .font(.caption.bold())
                Text("App öffnen zum Sync")
                    .font(.caption2)
            }
        }
    }
    
    private var emptyStateView: some View {
        VStack(spacing: 6) {
            Image(systemName: "flame.fill")
                .font(.title2)
                .foregroundColor(.orange)
            Text("CalorControl")
                .font(.caption.bold())
            Text("App öffnen zum Verbinden")
                .font(.caption2)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(12)
    }
    
    private func colorForSnapshot(_ s: WidgetThermostatSnapshot) -> Color {
        if s.isHoliday { return .purple }
        if s.isBoost || s.temperature >= 23.0 { return .red }
        if s.temperature < 19.0 { return .blue }
        return .orange
    }
}

private extension View {
    @ViewBuilder
    func widgetBackgroundCompat() -> some View {
        if #available(iOS 17.0, *) {
            self.containerBackground(.fill.tertiary, for: .widget)
        } else {
            self.background(Color(.systemBackground))
        }
    }
}

@main
struct CalorControlStatusWidget: Widget {
    let kind: String = "CalorControlStatusWidget"
    
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ThermostatTimelineProvider()) { entry in
            CalorControlWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("Heizungsstatus")
        .description("Zeigt die zuletzt gespeicherte Solltemperatur, Ventilstellung und den Modus deiner Thermostate.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
        .contentMarginsDisabledIfAvailable()
    }
}

private extension WidgetConfiguration {
    func contentMarginsDisabledIfAvailable() -> some WidgetConfiguration {
        if #available(iOS 17.0, *) {
            return self.contentMarginsDisabled()
        } else {
            return self
        }
    }
}
