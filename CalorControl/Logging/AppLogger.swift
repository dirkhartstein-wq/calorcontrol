import Foundation
import Combine
#if canImport(UIKit)
import UIKit
#endif

/// Versionsverwaltung der CalorControl App
public enum AppVersion {
    public static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }
    
    public static var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }
    
    public static var fullString: String {
        "v\(version) (Build \(build))"
    }
}

/// Globaler Logger für CoreBluetooth-Ereignisse und App-Zustände mit Export
public final class AppLogger: ObservableObject {
    public static let shared = AppLogger()
    
    public struct LogEntry: Identifiable, Equatable {
        public let id = UUID()
        public let timestamp: Date
        public let category: String
        public let message: String
        
        public var timeString: String {
            let f = DateFormatter()
            f.dateFormat = "HH:mm:ss.SSS"
            return f.string(from: timestamp)
        }
        
        public var fullLine: String {
            "[\(timeString)] [\(category)] \(message)"
        }
    }
    
    @Published public private(set) var entries: [LogEntry] = []
    private let maxEntries = 400
    
    private init() {
        log("SYSTEM", "CalorControl gestartet • Version \(AppVersion.fullString)")
    }
    
    public func log(_ category: String, _ message: String) {
        let entry = LogEntry(timestamp: Date(), category: category, message: message)
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.entries.append(entry)
            if self.entries.count > self.maxEntries {
                self.entries.removeFirst(self.entries.count - self.maxEntries)
            }
        }
    }
    
    public func exportText() -> String {
        #if canImport(UIKit)
        let deviceInfo = "\(UIDevice.current.model) (\(UIDevice.current.systemName) \(UIDevice.current.systemVersion))"
        #else
        let deviceInfo = "Apple Device"
        #endif
        let header = "--- CalorControl Diagnoselog (\(AppVersion.fullString)) ---\nGerät: \(deviceInfo)\nErstellt: \(Date().formatted())\nSupport: calorcontrol@posteo.de\n\n"
        let logs = entries.map { $0.fullLine }.joined(separator: "\n")
        return header + logs
    }
    
    /// Erzeugt eine temporäre .txt-Datei mit dem kompletten Diagnoselog für den E-Mail-Anhang
    public func exportLogFileURL() -> URL? {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm"
        let filename = "CalorControl_Log_\(formatter.string(from: Date())).txt"
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        if let data = exportText().data(using: .utf8) {
            try? data.write(to: fileURL, options: .atomic)
            return fileURL
        }
        return nil
    }
    
    public func copyToClipboard() {
        #if canImport(UIKit)
        UIPasteboard.general.string = exportText()
        #endif
    }
    
    public func clear() {
        entries.removeAll()
        log("SYSTEM", "Log geleert")
    }
}
