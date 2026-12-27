import SwiftUI

/// Visuelle 24h-Tagesübersicht über alle Räume untereinander
public struct DayTimelineView: View {
    @ObservedObject var manager: ThermostatManager
    @Environment(\.presentationMode) var presentationMode
    
    @State private var selectedDay: Int = {
        let weekday = Calendar.current.component(.weekday, from: Date())
        return (weekday + 5) % 7 // 0=Mo .. 6=So
    }()
    @State private var expandedDeviceIds: Set<UUID> = []
    
    public init(manager: ThermostatManager) {
        self.manager = manager
    }
    
    private var todayIndex: Int {
        let weekday = Calendar.current.component(.weekday, from: Date())
        return (weekday + 5) % 7
    }
    
    private var currentMinuteOfDay: CGFloat {
        let cal = Calendar.current
        let h = cal.component(.hour, from: Date())
        let m = cal.component(.minute, from: Date())
        return CGFloat(h * 60 + m)
    }
    
    public var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    weekdayStrip
                    legendBar
                    
                    if manager.discoveredDevices.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "calendar.day.timeline.left")
                                .font(.system(size: 36))
                                .foregroundColor(.secondary)
                            Text("Noch keine Thermostate eingerichtet.")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                    } else {
                        timeAxisHeader
                        
                        ForEach(manager.discoveredDevices) { dev in
                            timelineCard(for: dev)
                        }
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("24h-Tagesübersicht")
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
        .navigationViewStyle(.stack)
    }
    
    private var weekdayStrip: some View {
        HStack(spacing: 6) {
            ForEach(0..<7, id: \.self) { dayIdx in
                let isSelected = (dayIdx == selectedDay)
                let isToday = (dayIdx == todayIndex)
                Button(action: { selectedDay = dayIdx }) {
                    VStack(spacing: 2) {
                        Text(LocalizedStringKey(DaySchedule.dayShortNames[dayIdx]))
                            .font(.subheadline.bold())
                        if isToday {
                            Circle()
                                .fill(isSelected ? Color.white : Color.orange)
                                .frame(width: 4.5, height: 4.5)
                        } else {
                            Spacer().frame(height: 4.5)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(isSelected ? Color.orange : Color(.secondarySystemGroupedBackground))
                    .foregroundColor(isSelected ? .white : .primary)
                    .cornerRadius(10)
                }
                .buttonStyle(.plain)
            }
        }
    }
    
    private var legendBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                legendChip("Frost ≤12°", color: .blue)
                legendChip("Eco ≤17,5°", color: .teal)
                legendChip("Normal", color: .green)
                legendChip("Komfort ≥21°", color: .orange)
                legendChip("Warm ≥23°", color: .red)
            }
        }
    }
    
    private func legendChip(_ label: String, color: Color) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3)
                .fill(color)
                .frame(width: 11, height: 11)
            Text(LocalizedStringKey(label))
                .font(.caption2.weight(.semibold))
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(8)
    }
    
    private var timeAxisHeader: some View {
        HStack {
            Text("00:00")
            Spacer()
            Text("06:00")
            Spacer()
            Text("12:00")
            Spacer()
            Text("18:00")
            Spacer()
            Text("24:00")
        }
        .font(.system(size: 10, weight: .semibold, design: .monospaced))
        .foregroundColor(.secondary)
        .padding(.horizontal, 14)
        .padding(.bottom, -6)
    }
    
    private func timelineCard(for dev: DiscoveredDevice) -> some View {
        let saved = manager.loadSavedState(for: dev.id)
        let week = saved?.weeklySchedule ?? DaySchedule.defaultWeek()
        let daySlots = (week.first(where: { $0.dayIndex == selectedDay })?.slots ?? DaySchedule.defaultSchedule(for: selectedDay).slots)
            .sorted { ($0.endHour * 60 + $0.endMinute) < ($1.endHour * 60 + $1.endMinute) }
        let segments = buildSegments(from: daySlots)
        let isExpanded = expandedDeviceIds.contains(dev.id)
        
        let badgeInfo: (text: String, color: Color) = {
            if dev.isHoliday ?? saved?.isHoliday ?? false {
                return ("Urlaub", .purple)
            } else if dev.isBoost ?? saved?.isBoost ?? false {
                return ("Boost", .red)
            } else if dev.isManual ?? saved?.isManual ?? false {
                return ("Manuell", .orange)
            } else {
                return ("Auto", .blue)
            }
        }()
        
        let scheduledNow: Double? = (selectedDay == todayIndex) ? saved?.scheduledTemperature(at: Date()) : nil
        
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    if let room = dev.roomName, !room.isEmpty {
                        Text(room.uppercased())
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.secondary)
                    }
                    HStack(spacing: 6) {
                        Text(dev.displayName)
                            .font(.subheadline.bold())
                            .lineLimit(1)
                        if dev.isLocked ?? saved?.isLocked ?? false {
                            Image(systemName: "lock.fill")
                                .font(.caption2)
                                .foregroundColor(.blue)
                        }
                    }
                }
                Spacer()
                if let nowTemp = scheduledNow {
                    Text(String(format: "%.1f°", nowTemp))
                        .font(.subheadline.bold())
                        .foregroundColor(color(for: nowTemp))
                }
                Text(LocalizedStringKey(badgeInfo.text))
                    .font(.caption2.bold())
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(badgeInfo.color.opacity(0.16))
                    .foregroundColor(badgeInfo.color)
                    .cornerRadius(6)
            }
            
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.primary.opacity(0.06))
                    
                    HStack(spacing: 1) {
                        ForEach(segments) { seg in
                            let fraction = CGFloat(seg.endMin - seg.startMin) / 1440.0
                            let segW = max(2, geo.size.width * fraction - 1)
                            ZStack {
                                Rectangle()
                                    .fill(color(for: seg.temperature).opacity(0.88))
                                if segW >= 26 {
                                    Text(String(format: "%.0f°", seg.temperature))
                                        .font(.system(size: 10, weight: .bold, design: .rounded))
                                        .foregroundColor(.white)
                                        .shadow(color: .black.opacity(0.28), radius: 1, x: 0, y: 1)
                                }
                            }
                            .frame(width: segW, height: 28)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    
                    if selectedDay == todayIndex {
                        let x = geo.size.width * (currentMinuteOfDay / 1440.0)
                        Rectangle()
                            .fill(Color.white)
                            .frame(width: 2.5, height: 34)
                            .shadow(color: .red.opacity(0.8), radius: 2)
                            .overlay(
                                Circle()
                                    .fill(Color.red)
                                    .frame(width: 7, height: 7)
                                    .offset(y: -17)
                            )
                            .offset(x: max(0, min(geo.size.width - 2.5, x - 1.25)), y: -3)
                    }
                }
            }
            .frame(height: 28)
            
            if isExpanded {
                VStack(spacing: 5) {
                    ForEach(segments) { seg in
                        HStack {
                            Text("\(formatMinutes(seg.startMin)) – \(formatMinutes(seg.endMin))")
                                .font(.caption.monospacedDigit())
                                .foregroundColor(.secondary)
                            Spacer()
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(color(for: seg.temperature))
                                    .frame(width: 8, height: 8)
                                Text(String(format: "%.1f °C", seg.temperature))
                                    .font(.caption.bold())
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.04))
                        .cornerRadius(6)
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(14)
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.2)) {
                if isExpanded {
                    expandedDeviceIds.remove(dev.id)
                } else {
                    expandedDeviceIds.insert(dev.id)
                }
            }
        }
    }
    
    private struct TimelineSegment: Identifiable {
        let id = UUID()
        let startMin: Int
        let endMin: Int
        let temperature: Double
    }
    
    private func buildSegments(from slots: [ScheduleSlot]) -> [TimelineSegment] {
        var result: [TimelineSegment] = []
        var cursor = 0
        for slot in slots {
            let end = min(1440, max(cursor, slot.endHour * 60 + slot.endMinute))
            if end > cursor {
                result.append(TimelineSegment(startMin: cursor, endMin: end, temperature: slot.temperature))
                cursor = end
            }
        }
        if cursor < 1440 {
            let lastTemp = slots.last?.temperature ?? 17.0
            result.append(TimelineSegment(startMin: cursor, endMin: 1440, temperature: lastTemp))
        }
        return result
    }
    
    private func formatMinutes(_ minutes: Int) -> String {
        let h = minutes / 60
        let m = minutes % 60
        return String(format: "%02d:%02d", h, m)
    }
    
    private func color(for temperature: Double) -> Color {
        if temperature <= 12.0 { return .blue }
        if temperature <= 17.5 { return .teal }
        if temperature < 21.0 { return .green }
        if temperature < 23.0 { return .orange }
        return .red
    }
}
