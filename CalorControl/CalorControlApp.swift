import SwiftUI

@main
struct CalorControlApp: App {
    init() {
        CalorControlShortcuts.updateAppShortcutParameters()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .onOpenURL { url in
                    _ = url.startAccessingSecurityScopedResource()
                    BackupManager.shared.importBackup(from: url)
                    url.stopAccessingSecurityScopedResource()
                }
        }
    }
}
