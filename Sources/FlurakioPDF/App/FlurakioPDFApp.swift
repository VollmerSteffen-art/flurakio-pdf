import AppKit
import SwiftUI

@main
struct FlurakioPDFApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("Flurakio PDF", id: "main") {
            ContentView()
                .environmentObject(appDelegate.workspace)
                .environmentObject(appDelegate.signatures)
                .frame(minWidth: 960, minHeight: 620)
        }
        .defaultSize(width: 1320, height: 860)
        .commands { AppCommands(workspace: appDelegate.workspace) }
    }
}

/// Receives files opened from the Finder or dropped on the Dock icon.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let workspace = Workspace()
    let signatures = SignatureStore()

    func application(_ application: NSApplication, open urls: [URL]) {
        workspace.open(urls: urls)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
