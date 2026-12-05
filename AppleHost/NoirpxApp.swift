import SwiftUI

@main
struct NoirpxApp: App {
    /// Resolved once at launch; see `InstanceLabel` for the sources.
    private let windowTitle = InstanceLabel.currentWindowTitle()

    var body: some Scene {
        WindowGroup(windowTitle) {
            HostView()
        }
    }
}
