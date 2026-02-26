import SwiftUI

@main
struct scrnrApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // Settings window is managed manually by AppDelegate.openSettings()
        // with proper NSWindow lifecycle (isReleasedWhenClosed, delegate, nil-on-close).
        // Using SettingsView here would create a second, unmanaged NSWindow that
        // stays in AppKit's display-cycle observer list after closing, causing
        // _postWindowNeedsLayout SIGABRT on the next CA transaction.
        Settings { EmptyView() }
    }
}
