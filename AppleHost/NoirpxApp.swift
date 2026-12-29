import SwiftUI

/// Process entry: `Noirpx --headless ...` (macOS) runs the game with no
/// window on screen (see `HeadlessHost`); every other launch is the app.
@main
enum NoirpxMain {
    @MainActor
    static func main() {
        #if os(macOS)
        if HeadlessOptions.isRequested(by: CommandLine.arguments) {
            HeadlessHost.run(arguments: CommandLine.arguments)
        }
        // A test run must not take the focus from whoever is working: the test
        // host opens its window without activating, and has no Dock icon.
        if HostView.isXCTestHost {
            NSApplication.shared.setActivationPolicy(.accessory)
        }
        #endif
        NoirpxApp.main()
    }
}

struct NoirpxApp: App {
    /// Resolved once at launch; see `InstanceLabel` for the sources.
    private let windowTitle = InstanceLabel.currentWindowTitle()

    var body: some Scene {
        WindowGroup(windowTitle) {
            HostView()
        }
    }
}
