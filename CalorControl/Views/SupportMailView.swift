import SwiftUI
#if canImport(MessageUI) && canImport(UIKit)
import MessageUI
import UIKit

/// Öffnet das native iOS/iPadOS Mail-Fenster an calorcontrol@posteo.de und hängt das Diagnoselog als .txt-Datei an
public struct SupportMailComposerView: UIViewControllerRepresentable {
    @Environment(\.presentationMode) var presentationMode
    
    public static let supportEmail = "calorcontrol@posteo.de"
    
    public static var canSendMail: Bool {
        MFMailComposeViewController.canSendMail()
    }
    
    public init() {}
    
    public func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    public func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let vc = MFMailComposeViewController()
        vc.mailComposeDelegate = context.coordinator
        vc.setToRecipients([Self.supportEmail])
        vc.setSubject("CalorControl Support-Anfrage (\(AppVersion.fullString))")
        
        let deviceModel = UIDevice.current.model
        let osVersion = "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
        
        let body = """
        Hallo CalorControl-Support,
        
        bitte beschreibe hier kurz dein Anliegen oder das beobachtete Verhalten:
        
        
        
        -----------------------------------------
        Technische Diagnosedaten (automatisch):
        • App-Version: \(AppVersion.fullString)
        • Gerät: \(deviceModel) (\(osVersion))
        • Das aktuelle Verbindungs- und Übertragungsprotokoll ist als Textdatei angehängt.
        """
        vc.setMessageBody(body, isHTML: false)
        
        // Log-Datei als Anhang beifügen
        let logText = AppLogger.shared.exportText()
        if let logData = logText.data(using: .utf8) {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd_HH-mm"
            let fileName = "CalorControl_Diagnoselog_\(formatter.string(from: Date())).txt"
            vc.addAttachmentData(logData, mimeType: "text/plain", fileName: fileName)
        }
        
        return vc
    }
    
    public func updateUIViewController(_ uiViewController: MFMailComposeViewController, context: Context) {}
    
    public class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        var parent: SupportMailComposerView
        
        init(_ parent: SupportMailComposerView) {
            self.parent = parent
        }
        
        public func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
            parent.presentationMode.wrappedValue.dismiss()
        }
    }
}
#endif

/// Hilfsfunktion zum Auslösen einer Support-Mail (entweder via MFMailComposeViewController mit Datei-Anhang oder via mailto-Link / Share-Sheet)
public enum SupportMailHelper {
    public static let supportEmail = "calorcontrol@posteo.de"
    
    public static func openFallbackMailLink() {
        #if canImport(UIKit)
        let subject = "CalorControl Support-Anfrage (\(AppVersion.fullString))"
        let deviceInfo = "\(UIDevice.current.model) (\(UIDevice.current.systemName) \(UIDevice.current.systemVersion))"
        let body = """
        Hallo CalorControl-Support,
        
        mein Anliegen:
        
        
        --- Diagnoselog (\(deviceInfo)) ---
        \(AppLogger.shared.exportText())
        """
        
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = supportEmail
        components.queryItems = [
            URLQueryItem(name: "subject", value: subject),
            URLQueryItem(name: "body", value: body)
        ]
        if let url = components.url {
            UIApplication.shared.open(url)
        }
        #endif
    }
}
