import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var menuBar: MenuBarController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBar = MenuBarController()
    }

    /// Handle eclipse://join?url=...&key=... deep links (from the pairing
    /// link/QR). On this machine that means: join our own network as a
    /// client. Delegated to the menu bar controller for a unified flow.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "eclipse" {
            menuBar.handleJoinURL(url)
        }
    }
}
