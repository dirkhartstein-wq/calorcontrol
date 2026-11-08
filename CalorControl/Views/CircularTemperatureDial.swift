import SwiftUI

/// Modernes kreisförmiges Stellrad (Circular Dial) für die Temperatur-Regelung
public struct CircularTemperatureDial: View {
    @Binding var temperature: Double
    var isEnabled: Bool = true
    var onEditingChanged: ((Double) -> Void)? = nil
    
    // Minimal- und Maximal-Werte des eQ-3 Thermostats
    private let minTemp: Double = 4.5
    private let maxTemp: Double = 30.0
    private let arcStartAngle: Double = 140.0
    private let arcEndAngle: Double = 400.0 // 260 Grad Bogen
    
    @State private var dragAngle: Double = 0.0
    @State private var isDragging: Bool = false
    @State private var lastHapticTemp: Double = 20.0
    
    public init(
        temperature: Binding<Double>,
        isEnabled: Bool = true,
        onEditingChanged: ((Double) -> Void)? = nil
    ) {
        self._temperature = temperature
        self.isEnabled = isEnabled
        self.onEditingChanged = onEditingChanged
    }
    
    /// Dynamische Wärmefarbe
    private var dialColor: Color {
        let theme = AppSettingsManager.shared.settings.themeColor
        if theme != .dynamicTemp {
            return theme.accentColor
        }
        if temperature <= 12.0 {
            return .teal
        } else if temperature < 19.0 {
            return .blue
        } else if temperature <= 22.5 {
            return .orange
        } else {
            return .red
        }
    }
    
    /// Prozentualer Fortschritt (0.0 bis 1.0)
    private var progress: Double {
        let clamped = max(minTemp, min(maxTemp, temperature))
        return (clamped - minTemp) / (maxTemp - minTemp)
    }
    
    public var body: some View {
        VStack(spacing: 12) {
            ZStack {
                // Hintergrund-Bogen (Schienenführung)
                Circle()
                    .trim(from: arcStartAngle / 360.0, to: arcEndAngle / 360.0)
                    .stroke(
                        Color(.tertiarySystemFill),
                        style: StrokeStyle(lineWidth: 22, lineCap: .round)
                    )
                    .rotationEffect(.degrees(90))
                    .frame(width: 230, height: 230)
                
                // Farbiger Temperatur-Bogen
                Circle()
                    .trim(from: arcStartAngle / 360.0, to: (arcStartAngle + progress * (arcEndAngle - arcStartAngle)) / 360.0)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: [dialColor.opacity(0.85), dialColor]),
                            center: .center,
                            startAngle: .degrees(arcStartAngle),
                            endAngle: .degrees(arcEndAngle)
                        ),
                        style: StrokeStyle(lineWidth: 22, lineCap: .round)
                    )
                    .rotationEffect(.degrees(90))
                    .frame(width: 230, height: 230)
                    .shadow(color: dialColor.opacity(0.35), radius: 10, x: 0, y: 4)
                
                // Zentrum: Temperatur-Anzeige
                VStack(spacing: 2) {
                    Text(temperature <= 4.5 ? "AUS" : (temperature >= 30.0 ? "MAX" : String(format: "%.1f", temperature)))
                        .font(.system(size: 46, weight: .bold, design: .rounded))
                        .foregroundColor(dialColor)
                        .contentTransition(.numericText())
                    
                    if temperature > 4.5 && temperature < 30.0 {
                        Text("°C Solltemperatur")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.secondary)
                    } else {
                        Text(temperature <= 4.5 ? "Ventil geschlossen" : "Dauerbetrieb")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.secondary)
                    }
                }
                
                // Taktiler Anfasser-Punkt (Knob)
                GeometryReader { geo in
                    let size = geo.size
                    let radius: CGFloat = 115
                    let angleInDegrees = arcStartAngle + progress * (arcEndAngle - arcStartAngle)
                    let rad = angleInDegrees * .pi / 180.0
                    let x = size.width / 2.0 + radius * CGFloat(cos(rad))
                    let y = size.height / 2.0 + radius * CGFloat(sin(rad))
                    
                    Circle()
                        .fill(Color.white)
                        .frame(width: 28, height: 28)
                        .shadow(color: Color.black.opacity(0.25), radius: 4, x: 0, y: 2)
                        .overlay(
                            Circle()
                                .stroke(dialColor, lineWidth: 4)
                        )
                        .position(x: x, y: y)
                }
                .frame(width: 230, height: 230)
            }
            .frame(width: 250, height: 250)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard isEnabled else { return }
                        isDragging = true
                        let center = CGPoint(x: 125, y: 125)
                        let vector = CGVector(dx: value.location.x - center.x, dy: value.location.y - center.y)
                        var angle = atan2(vector.dy, vector.dx) * 180.0 / .pi
                        if angle < 0 { angle += 360.0 }
                        
                        // Auf Bogen begrenzen
                        let normalizedAngle = angle >= 90 ? angle : angle + 360.0
                        if normalizedAngle >= arcStartAngle && normalizedAngle <= arcEndAngle {
                            let newProgress = (normalizedAngle - arcStartAngle) / (arcEndAngle - arcStartAngle)
                            let rawTemp = minTemp + newProgress * (maxTemp - minTemp)
                            let stepped = min(maxTemp, max(minTemp, (round(rawTemp * 2.0) / 2.0)))
                            
                            if stepped != temperature {
                                temperature = stepped
                                if abs(stepped - lastHapticTemp) >= 0.5 {
                                    AppSettingsManager.shared.triggerHapticFeedback()
                                    lastHapticTemp = stepped
                                }
                            }
                        }
                    }
                    .onEnded { _ in
                        isDragging = false
                        onEditingChanged?(temperature)
                    }
            )
            
            // Komfortable Plus/Minus Stepper-Leiste
            HStack(spacing: 24) {
                Button(action: {
                    adjustTemp(by: -0.5)
                }) {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 38))
                        .foregroundColor(temperature > minTemp ? dialColor : Color(.systemGray4))
                }
                .disabled(temperature <= minTemp || !isEnabled)
                
                Text("0,5°C Schritte")
                    .font(.caption2.weight(.medium))
                    .foregroundColor(.secondary)
                
                Button(action: {
                    adjustTemp(by: 0.5)
                }) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 38))
                        .foregroundColor(temperature < maxTemp ? dialColor : Color(.systemGray4))
                }
                .disabled(temperature >= maxTemp || !isEnabled)
            }
            .padding(.top, 4)
        }
    }
    
    private func adjustTemp(by delta: Double) {
        let newTemp = min(maxTemp, max(minTemp, (round((temperature + delta) * 2.0) / 2.0)))
        temperature = newTemp
        AppSettingsManager.shared.triggerHapticFeedback()
        onEditingChanged?(newTemp)
    }
}
