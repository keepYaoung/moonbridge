import AppKit

// Headless smoke test: --test-pairing boots headscale, opens a pairing
// session, and prints what a client would need. Used by CI/agents;
// the GUI path exercises the same code.
if CommandLine.arguments.contains("--test-diagnostics") {
    setvbuf(stdout, nil, _IONBF, 0)
    print(Diagnostics.report())
    exit(0)
}

if CommandLine.arguments.contains("--test-client") {
    setvbuf(stdout, nil, _IONBF, 0)
    print("moonlight installed: \(MoonlightClient.isInstalled)")
    print("self overlay IP: \(HostRegistry.selfOverlayIP() ?? "none")")
    let hosts = HostRegistry.hosts()
    print("network hosts: \(hosts.count)")
    for host in hosts { print("  - \(host.name) \(host.overlayIP) online=\(host.online)") }
    if let selfIP = HostRegistry.selfOverlayIP() {
        let apps = MoonlightClient.listApps(host: selfIP)
        print("apps on self (\(selfIP)): \(apps.isEmpty ? "none/unpaired" : apps.joined(separator: ", "))")
    }
    exit(0)
}

if CommandLine.arguments.contains("--test-loginitem") {
    setvbuf(stdout, nil, _IONBF, 0)
    print("supported: \(LoginItem.isSupported)")
    guard LoginItem.isSupported else { print("SKIP: not a bundle"); exit(0) }
    do {
        try LoginItem.setEnabled(true)
        print("after register: enabled=\(LoginItem.isEnabled)")
        try LoginItem.setEnabled(false)
        print("after unregister: enabled=\(LoginItem.isEnabled)")
        print("OK")
        exit(0)
    } catch {
        print("FAIL: \(error.localizedDescription)")
        exit(1)
    }
}

if CommandLine.arguments.contains("--test-webui") {
    setvbuf(stdout, nil, _IONBF, 0)
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let controller = SunshineWebWindowController()
    controller.onNavigationResult = { result in
        print(result)
        exit(result.hasPrefix("loaded") ? 0 : 1)
    }
    controller.showWindow(nil)
    RunLoop.main.run(until: Date().addingTimeInterval(15))
    print("timeout: no navigation callback in 15s")
    exit(1)
}

if CommandLine.arguments.contains("--test-sunshine-api") {
    setvbuf(stdout, nil, _IONBF, 0)
    // Test creds: MOONBRIDGE_TEST_PASSWORD seeds the Keychain entry for
    // the current admin user so the API client can authenticate.
    if let password = ProcessInfo.processInfo.environment["MOONBRIDGE_TEST_PASSWORD"],
       let username = SunshineService.adminUsername() {
        Keychain.setPassword(password, account: username)
    }
    print("admin: \(SunshineService.adminUsername() ?? "none")")
    print("config: \(SunshineAPI.config()?.sorted { $0.key < $1.key } ?? [])")
    print("apps: \((SunshineAPI.apps() ?? []).compactMap { $0["name"] as? String })")
    exit(0)
}

if CommandLine.arguments.contains("--test-portmap") {
    setvbuf(stdout, nil, _IONBF, 0)
    switch PortMapper.enable() {
    case .mapped(let ip):
        print("MAPPED external=\(ip)")
    case .failed(let reason, let guidance):
        print("FAILED: \(reason)\n\(guidance)")
    }
    exit(0)
}

if CommandLine.arguments.contains("--test-pairing") {
    setvbuf(stdout, nil, _IONBF, 0) // unbuffered so agents/CI can poll the log
    do {
        try HeadscaleManager.shared.start()
        print("headscale: healthy=\(HeadscaleManager.shared.healthCheck())")
        let session = try PairingSession()
        print("code: \(session.code)")
        print("joinCommand: \(session.joinCommand)")
        print("joinLink: \(session.joinLink)")
        print("expires: \(session.expiresAt)")
        // Keep the HTTP listener alive long enough for an external curl check.
        RunLoop.main.run(until: Date().addingTimeInterval(20))
        HeadscaleManager.shared.stop()
        exit(0)
    } catch {
        print("FAIL: \(error.localizedDescription)")
        exit(1)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory) // menu bar only, no Dock icon

let delegate = AppDelegate()
app.delegate = delegate
app.run()
