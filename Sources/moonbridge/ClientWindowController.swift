import AppKit

/// "Receive a stream" — the client half moonbridge absorbs from Moonlight.
/// Native host list → pick app → pick quality → stream fullscreen, with
/// pairing fully automated (we choose the PIN and submit it to the host's
/// Sunshine API ourselves, so no manual PIN typing).
final class ClientWindowController: NSWindowController {
    private let hostPopup = NSPopUpButton()
    private let appPopup = NSPopUpButton()
    private let qualityPopup = NSPopUpButton()
    private let statusLabel = NSTextField(labelWithString: "")
    private let actionButton = NSButton()

    private var hosts: [HostRegistry.Host] = []

    private let qualities: [(String, MoonlightClient.StreamSettings)] = [
        ("1080p 60fps (권장)", .balanced),
        ("720p 60fps (가벼움)", .init(resolution: "1280x720", fps: 60, bitrateKbps: 10_000, displayMode: "fullscreen")),
        ("1440p 60fps", .init(resolution: "2560x1440", fps: 60, bitrateKbps: 40_000, displayMode: "fullscreen")),
        ("4K 60fps (고사양)", .init(resolution: "3840x2160", fps: 60, bitrateKbps: 80_000, displayMode: "fullscreen")),
    ]

    static func make() -> ClientWindowController {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 300),
            styleMask: [.titled, .closable], backing: .buffered, defer: false
        )
        window.title = "스트리밍 받기"
        window.center()
        let controller = ClientWindowController(window: window)
        controller.buildContent()
        controller.refreshHosts()
        return controller
    }

    private func buildContent() {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)

        stack.addArrangedSubview(row("호스트", hostPopup))
        hostPopup.target = self
        hostPopup.action = #selector(hostChanged)
        stack.addArrangedSubview(row("앱", appPopup))
        stack.addArrangedSubview(row("화질", qualityPopup))
        qualityPopup.addItems(withTitles: qualities.map { $0.0 })

        for popup in [hostPopup, appPopup, qualityPopup] {
            popup.widthAnchor.constraint(equalToConstant: 260).isActive = true
        }

        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        stack.addArrangedSubview(statusLabel)

        actionButton.title = "연결"
        actionButton.bezelStyle = .rounded
        actionButton.target = self
        actionButton.action = #selector(connect)
        actionButton.keyEquivalent = "\r"
        stack.addArrangedSubview(actionButton)

        window?.contentView = stack
    }

    private func row(_ label: String, _ control: NSView) -> NSView {
        let title = NSTextField(labelWithString: label)
        title.widthAnchor.constraint(equalToConstant: 50).isActive = true
        let row = NSStackView(views: [title, control])
        row.orientation = .horizontal
        row.spacing = 10
        return row
    }

    // MARK: - Data

    private func refreshHosts() {
        guard MoonlightClient.isInstalled else {
            statusLabel.stringValue = "Moonlight이 설치되어 있지 않습니다 (brew install --cask moonlight)."
            actionButton.isEnabled = false
            return
        }
        statusLabel.stringValue = "호스트 검색 중…"
        DispatchQueue.global().async { [weak self] in
            var found = HostRegistry.hosts()
            if let selfIP = HostRegistry.selfOverlayIP() {
                found.insert(.init(name: "이 Mac (자체 테스트)", overlayIP: selfIP, online: true), at: 0)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.hosts = found
                self.hostPopup.removeAllItems()
                self.hostPopup.addItems(withTitles: found.map {
                    "\($0.name)\($0.online ? "" : " (오프라인)") — \($0.overlayIP)"
                })
                self.statusLabel.stringValue = found.isEmpty
                    ? "연결 가능한 호스트가 없습니다. 다른 기기를 페어링하세요."
                    : "호스트를 선택하고 연결하세요."
                self.actionButton.isEnabled = !found.isEmpty
                self.hostChanged()
            }
        }
    }

    @objc private func hostChanged() {
        let index = hostPopup.indexOfSelectedItem
        guard index >= 0, index < hosts.count else { return }
        let host = hosts[index]
        appPopup.removeAllItems()
        appPopup.addItem(withTitle: "불러오는 중…")
        DispatchQueue.global().async { [weak self] in
            let apps = MoonlightClient.listApps(host: host.overlayIP)
            DispatchQueue.main.async {
                guard let self else { return }
                self.appPopup.removeAllItems()
                if apps.isEmpty {
                    // Not paired yet, or host lists nothing — offer Desktop default.
                    self.appPopup.addItem(withTitle: "Desktop")
                    self.statusLabel.stringValue = "연결 시 자동으로 페어링을 시도합니다."
                } else {
                    self.appPopup.addItems(withTitles: apps)
                }
            }
        }
    }

    // MARK: - Connect

    @objc private func connect() {
        let index = hostPopup.indexOfSelectedItem
        guard index >= 0, index < hosts.count else { return }
        let host = hosts[index]
        let app = appPopup.titleOfSelectedItem ?? "Desktop"
        let settings = qualities[max(0, qualityPopup.indexOfSelectedItem)].1

        actionButton.isEnabled = false
        statusLabel.stringValue = "연결 중… (필요 시 페어링)"

        DispatchQueue.global().async { [weak self] in
            // If listing apps failed we're likely unpaired — auto-pair first.
            let apps = MoonlightClient.listApps(host: host.overlayIP)
            if apps.isEmpty {
                let paired = self?.autoPair(host: host) ?? false
                if !paired {
                    DispatchQueue.main.async {
                        // Auto-pairing only works when we hold the host's Sunshine
                        // admin credentials (self-test / same account). For other
                        // hosts the user pairs from that host's moonbridge instead.
                        self?.statusLabel.stringValue = "자동 페어링 실패 — 호스트 쪽 moonbridge에서 이 기기를 페어링하거나, Sunshine 실행 상태를 확인하세요."
                        self?.actionButton.isEnabled = true
                    }
                    return
                }
            }
            let process = MoonlightClient.stream(host: host.overlayIP, app: app, settings: settings)
            DispatchQueue.main.async {
                guard let self else { return }
                if process != nil {
                    self.statusLabel.stringValue = "스트리밍 시작됨."
                    self.window?.close()
                } else {
                    self.statusLabel.stringValue = "스트리밍 시작 실패."
                    self.actionButton.isEnabled = true
                }
            }
        }
    }

    /// Automated pairing: choose a PIN, tell Moonlight to pair with it, and
    /// submit the same PIN to the host's Sunshine API. Only works against a
    /// host whose Sunshine admin credentials we hold (self-test / same user).
    private func autoPair(host: HostRegistry.Host) -> Bool {
        // Deterministic-but-varied PIN without Date/random: derive from IP.
        let pin = String(format: "%04d", abs(host.overlayIP.hashValue) % 10_000)
        guard let pairing = MoonlightClient.startPairing(host: host.overlayIP, pin: pin) else { return false }

        // Submit the same PIN to the host's Sunshine — but Moonlight must
        // first reach Sunshine and register the pending pairing, so retry
        // for a few seconds instead of firing once into a race.
        if let username = SunshineService.adminUsername(),
           let password = Keychain.password(account: username) {
            for _ in 0..<10 {
                if case .success = SunshineService.submitPin(pin, deviceName: "moonbridge",
                                                             username: username, password: password) {
                    break
                }
                Thread.sleep(forTimeInterval: 0.7)
                if !pairing.isRunning { break } // moonlight already gave up
            }
        }
        pairing.waitUntilExit()
        return pairing.terminationStatus == 0
    }
}
