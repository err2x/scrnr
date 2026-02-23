import SwiftUI

@main
struct scrnrApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            SettingsView()
                .frame(width: 420, height: 480)
        }
    }
}
