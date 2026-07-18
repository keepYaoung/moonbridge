import AppKit
import Security

/// "Receive a stream" — the client half moonbridge absorbs from Moonlight.
/// Native host list → pick app → pick quality → stream fullscreen, with
/// pairing fully automated (we choose the PIN and submit it to the host's
/// Sunshine API ourselves, so no manual PIN typing).
final class ClientWindowController: NSWindowController {
    private let hostPopup = NSPopUpButton()
    private let manualField = NSTextField()
    private let appPopup = NSPopUpButton()
    private let qualityPopup = NSPopUpButton()
    private let statusLabel = NSTextField(labelWithString: "")
    private let actionButton = NSButton()

    private var hosts: [HostRegistry.Host] = []

    // HEVC(하드웨어) 기준의 넉넉한 비트레이트 — 화질을 우선한다. borderless라
    // Cmd+Tab·Mission Control로 빠져나올 수 있다. 회선이 느리거나 끊기면
    // 맨 아래 저사양 프리셋으로.
    private let qualities: [(String, MoonlightClient.StreamSettings)] = [
        ("1080p 60fps (권장·선명)", .init(resolution: "1920x1080", fps: 60, bitrateKbps: 30_000, displayMode: "borderless")),
        ("1440p 60fps (고화질)", .init(resolution: "2560x1440", fps: 60, bitrateKbps: 50_000, displayMode: "borderless")),
        ("4K 60fps (고해상도 모니터)", .init(resolution: "3840x2160", fps: 60, bitrateKbps: 80_000, displayMode: "borderless")),
        ("원격/불안정망 (720p, 끊김 적음)", .init(resolution: "1280x720", fps: 30, bitrateKbps: 8_000, displayMode: "borderless")),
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
        // LAN direct connect: an IP here overrides the overlay host list,
        // so same-network streaming works without joining the network.
        manualField.placeholderString = "또는 IP 직접 입력 (예: 192.168.0.72)"
        stack.addArrangedSubview(row("직접 입력", manualField))
        stack.addArrangedSubview(row("앱", appPopup))
        stack.addArrangedSubview(row("화질", qualityPopup))
        qualityPopup.addItems(withTitles: qualities.map { $0.0 })

        for control in [hostPopup, manualField, appPopup, qualityPopup] {
            control.widthAnchor.constraint(equalToConstant: 260).isActive = true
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

        let hint = NSTextField(labelWithString: "스트리밍 종료: \(MoonlightClient.quitShortcut) · 빠져나오기: Cmd+Tab")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .tertiaryLabelColor
        stack.addArrangedSubview(hint)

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
        statusLabel.stringValue = "주변 호스트 검색 중…"
        // LAN hosts come from Bonjour with zero setup; overlay peers are
        // appended for machines reachable only through the network.
        HostDiscovery.discover { [weak self] lanHosts in
            DispatchQueue.global().async {
                let selfIP = Diagnostics.localIPAddress()
                var found: [HostRegistry.Host] = []
                for host in lanHosts {
                    if host.overlayIP == selfIP {
                        found.append(.init(name: "이 Mac (자체 테스트)", overlayIP: "127.0.0.1", online: true))
                    } else {
                        found.append(host)
                    }
                }
                let lanIPs = Set(found.map(\.overlayIP))
                found += HostRegistry.hosts().filter { !lanIPs.contains($0.overlayIP) }
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.hosts = found
                    self.hostPopup.removeAllItems()
                    self.hostPopup.addItems(withTitles: found.map {
                        "\($0.name)\($0.online ? "" : " (오프라인)") — \($0.overlayIP)"
                    })
                    self.statusLabel.stringValue = found.isEmpty
                        ? "주변에 호스트가 없습니다 — 상대 Mac에서 스트리밍을 시작했는지 확인하거나 IP를 직접 입력하세요."
                        : "호스트를 선택하고 연결하세요."
                    self.actionButton.isEnabled = true
                    self.hostChanged()
                }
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
            let apps = MoonlightClient.listApps(host: host.moonlightTarget)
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
        let host: HostRegistry.Host
        let manual = manualField.stringValue.trimmingCharacters(in: .whitespaces)
        if !manual.isEmpty {
            host = .init(name: manual, overlayIP: manual, online: true)
        } else {
            let index = hostPopup.indexOfSelectedItem
            guard index >= 0, index < hosts.count else {
                statusLabel.stringValue = "호스트를 선택하거나 IP를 직접 입력하세요."
                return
            }
            host = hosts[index]
        }
        let app = appPopup.titleOfSelectedItem ?? "Desktop"
        let settings = qualities[max(0, qualityPopup.indexOfSelectedItem)].1

        actionButton.isEnabled = false
        statusLabel.stringValue = "연결 중… (필요 시 페어링)"

        DispatchQueue.global().async { [weak self] in
            // If listing apps failed we're likely unpaired — auto-pair first.
            let apps = MoonlightClient.listApps(host: host.moonlightTarget)
            if apps.isEmpty {
                let paired = self?.autoPair(host: host) ?? false
                if !paired {
                    DispatchQueue.main.async {
                        self?.statusLabel.stringValue = "페어링 실패 — 호스트의 Sunshine 실행 상태를 확인하고 다시 시도하세요."
                        self?.actionButton.isEnabled = true
                    }
                    return
                }
            }
            let process = MoonlightClient.stream(host: host.moonlightTarget, app: app, settings: settings)
            DispatchQueue.main.async {
                guard let self else { return }
                if process != nil {
                    self.statusLabel.stringValue = "스트리밍 시작됨 — 종료: \(MoonlightClient.quitShortcut)"
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.window?.close() }
                } else {
                    self.statusLabel.stringValue = "스트리밍 시작 실패."
                    self.actionButton.isEnabled = true
                }
            }
        }
    }

    /// Automated pairing: choose a PIN and tell Moonlight to pair with it.
    /// Against our own Sunshine (self-test) the PIN is also submitted to
    /// the local API, so no typing at all. Against a remote host we can't
    /// reach its API — show the PIN so the user enters it on that host
    /// (its moonbridge PIN dialog or web UI) while Moonlight waits.
    private func autoPair(host: HostRegistry.Host) -> Bool {
        var seed: UInt16 = 0
        _ = withUnsafeMutableBytes(of: &seed) {
            SecRandomCopyBytes(kSecRandomDefault, MemoryLayout<UInt16>.size, $0.baseAddress!)
        }
        let pin = String(format: "%04d", Int(seed) % 10_000)
        guard let pairing = MoonlightClient.startPairing(host: host.moonlightTarget, pin: pin) else { return false }

        let isSelf = host.overlayIP == HostRegistry.selfOverlayIP()
            || host.overlayIP == Diagnostics.localIPAddress()
            || ["localhost", "127.0.0.1"].contains(host.overlayIP)

        if isSelf {
            SunshineAPI.ensureAccount()
            if let username = SunshineService.adminUsername(),
               let password = Keychain.password(account: username) {
                // Submit the same PIN to our Sunshine — but Moonlight must
                // first reach it and register the pending pairing, so retry
                // for a few seconds instead of firing once into a race.
                for _ in 0..<10 {
                    if case .success = SunshineService.submitPin(pin, deviceName: "moonbridge",
                                                                 username: username, password: password) {
                        break
                    }
                    Thread.sleep(forTimeInterval: 0.7)
                    if !pairing.isRunning { break } // moonlight already gave up
                }
            }
        } else {
            // Ask the host's moonbridge to accept with one click; the
            // call returns when the host user decides (or times out).
            DispatchQueue.main.async { [weak self] in
                self?.statusLabel.stringValue = "호스트 화면에서 '허용'을 눌러 주세요 (확인 코드: \(pin))…"
            }
            let deviceName = Host.current().localizedName ?? "moonbridge"
            let payload = (try? JSONSerialization.data(withJSONObject: ["name": deviceName, "pin": pin]))
                .flatMap { String(data: $0, encoding: .utf8) } ?? #"{"name":"moonbridge","pin":"\#(pin)"}"#
            let result = SunshineService.run("/usr/bin/curl", [
                "-s", "-m", "90", "-X", "POST",
                "-H", "Content-Type: application/json",
                "-d", payload,
                "http://\(host.overlayIP):\(PairAcceptService.port)/pair",
            ])
            if !result.stdout.contains("\"status\":true") {
                // Host without moonbridge (bare Sunshine): fall back to
                // the manual path — the user types the PIN over there.
                DispatchQueue.main.async { [weak self] in
                    self?.statusLabel.stringValue =
                        "자동 허용이 안 됐습니다 — 호스트에서 PIN \(pin) 을 직접 입력해 주세요. 대기 중…"
                }
            }
        }
        pairing.waitUntilExit()
        return pairing.terminationStatus == 0
    }
}
