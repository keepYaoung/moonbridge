import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var menuBar: MenuBarController!
    /// URLs that arrived before the menu bar was ready (cold start via link).
    private var pendingURLs: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBar = MenuBarController()
        let queued = pendingURLs
        pendingURLs = []
        queued.forEach { menuBar.handleJoinURL($0) }
    }

    /// Handle moonbridge://join?url=...&key=... deep links (from the pairing
    /// link/QR). On this machine that means: join our own network as a
    /// client. Delegated to the menu bar controller for a unified flow.
    /// May fire before applicationDidFinishLaunching on a cold link launch,
    /// so queue until the menu bar exists.
    func application(_ application: NSApplication, open urls: [URL]) {
        let eclipseURLs = urls.filter { $0.scheme == "moonbridge" }
        guard let menuBar else {
            pendingURLs.append(contentsOf: eclipseURLs)
            return
        }
        eclipseURLs.forEach { menuBar.handleJoinURL($0) }
    }
}
