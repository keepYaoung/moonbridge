import AppKit

/// Owns the NSStatusItem and keeps its menu in sync with Sunshine's state.
final class MenuBarController: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let menu = NSMenu()

    private let hostStatus = MenuStatusHeader(title: "내 화면 내보내기")
    private let healthLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let toggleItem = NSMenuItem(title: "내 화면 공유 시작", action: #selector(toggleService), keyEquivalent: "")
    private let restartItem = NSMenuItem(title: "화면 공유 다시 시작", action: #selector(restartService), keyEquivalent: "")

    private let networkStatus = MenuStatusHeader(title: "먼 거리 연결 준비")
    private let networkToggleItem = NSMenuItem(title: "연결 준비 켜기", action: #selector(toggleNetwork), keyEquivalent: "")
    private let pairItem = NSMenuItem(title: "집 밖에서 쓸 기기 등록 (코드 만들기)…", action: #selector(startPairing), keyEquivalent: "n")
    private let externalItem = NSMenuItem(title: "집 밖에서도 이 Mac에 연결되게 하기", action: #selector(toggleExternal), keyEquivalent: "")

    private var pairingWindow: PairingWindowController?
    private var pairingSession: PairingSession?

    private let sleepItem = NSMenuItem(title: "자리 비워도 Mac 안 자게 하기", action: #selector(toggleSleepPrevention), keyEquivalent: "")
    private let watchdogItem = NSMenuItem(title: "문제 생기면 자동으로 되살리기", action: #selector(toggleWatchdog), keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "로그인 시 시작", action: #selector(toggleLoginItem), keyEquivalent: "")
    private static let watchdogKey = "moonbridge.watchdog"

    /// Watchdog state: restart Sunshine if it dies without a manual stop.
    private var lastSeenRunning = false
    private var manualStopUntil = Date.distantPast

    private var refreshTimer: Timer?
    /// External-mapping health check cadence (renew leases, detect
    /// router reboots / WAN IP changes). Verified on the refresh path.
    private var lastExternalVerify = Date.distantPast
    private static let externalVerifyInterval: TimeInterval = 600

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        if let button = statusItem.button {
            button.image = StatusIcon.stopped
        }

        hostStatus.set(.off, text: "확인 중…")
        networkStatus.set(.off, text: "확인 중…")
        healthLine.isEnabled = false
        toggleItem.target = self
        restartItem.target = self

        menu.delegate = self
        statusItem.menu = menu
        buildFullMenu()
        PairAcceptService.shared.start()

        refresh()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            self?.refresh()
        }

        // First run (or missing pieces): show the one-click setup window.
        if let setup = SetupWindowController.makeIfNeeded() {
            setupWindow = setup
            DispatchQueue.main.async {
                setup.showWindow(nil)
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }

    private var setupWindow: SetupWindowController?

    // MARK: - Menu construction

    private func buildFullMenu() {
        // ── 이 Mac 화면을 다른 기기로 보내기 ──
        menu.addItem(headerItem(hostStatus))
        menu.addItem(healthLine)
        menu.addItem(toggleItem)
        menu.addItem(restartItem)
        menu.addItem(makeItem("화면·앱·화질 설정…", #selector(openSunshineWindow)))
        menu.addItem(.separator())

        // ── 먼 거리 연결을 위한 준비(오버레이망 + 외부 개방) ──
        menu.addItem(headerItem(networkStatus))
        menu.addItem(networkToggleItem)
        networkToggleItem.target = self
        externalItem.target = self
        externalItem.state = PortMapper.lastExternalIP != nil ? .on : .off
        menu.addItem(externalItem)
        menu.addItem(.separator())

        // ── 다른 화면을 이 Mac에서 받아 보기 / 기기 등록 ──
        menu.addItem(makeHeader("다른 화면 받아 보기"))
        menu.addItem(makeItem("다른 기기 화면 받기…", #selector(openClientWindow)))
        menu.addItem(makeItem("휴대폰·앱에서 온 연결 허용 (PIN 입력)…", #selector(startPinPairing)))
        menu.addItem(pairItem)
        pairItem.target = self
        menu.addItem(.separator())

        // ── 진단 / 옵션 서브메뉴 ──
        let diagnostics = NSMenuItem(title: "진단", action: nil, keyEquivalent: "")
        let diagMenu = NSMenu()
        diagMenu.addItem(makeItem("연결 상태 점검", #selector(runDiagnostics)))
        diagMenu.addItem(.separator())
        diagMenu.addItem(makeItem("화면 기록 설정 열기", #selector(openScreenSettings)))
        diagMenu.addItem(makeItem("손쉬운 사용 설정 열기", #selector(openAccessibilitySettings)))
        diagMenu.addItem(makeItem("화면 공유 기록(로그) 보기", #selector(openLog)))
        diagMenu.addItem(makeItem("세부 설정 웹페이지 열기 (고급)", #selector(openWebUI)))
        diagMenu.addItem(.separator())
        diagMenu.addItem(makeItem("연결이 자꾸 안 될 때: 연결 정보 초기화", #selector(resetMoonlightCache)))
        diagMenu.addItem(makeItem("등록된 기기 지우기 (다시 허용받기)", #selector(clearTrustedDevices)))
        diagMenu.addItem(makeItem("필요한 프로그램 설치 상태…", #selector(openSetup)))
        diagnostics.submenu = diagMenu
        menu.addItem(diagnostics)

        let options = NSMenuItem(title: "옵션", action: nil, keyEquivalent: "")
        let optionsMenu = NSMenu()
        sleepItem.target = self
        sleepItem.state = PowerManager.shared.isEnabled ? .on : .off
        optionsMenu.addItem(sleepItem)
        watchdogItem.target = self
        watchdogItem.state = UserDefaults.standard.bool(forKey: Self.watchdogKey) ? .on : .off
        optionsMenu.addItem(watchdogItem)
        loginItem.target = self
        loginItem.state = LoginItem.isEnabled ? .on : .off
        loginItem.title = "이 Mac 켤 때 자동으로 실행"
        loginItem.isEnabled = LoginItem.isSupported
        if !LoginItem.isSupported { loginItem.title = "자동 실행 (.app으로 설치해야 가능)" }
        optionsMenu.addItem(loginItem)
        options.submenu = optionsMenu
        menu.addItem(options)

        menu.addItem(.separator())
        menu.addItem(makeItem("moonbridge 종료", #selector(quit), key: "q"))
    }

    @objc private func openSetup() {
        setupWindow = SetupWindowController.make()
        setupWindow?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func makeItem(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    /// Small gray section header (macOS 14+); disabled plain item on 13.
    private func makeHeader(_ title: String) -> NSMenuItem {
        if #available(macOS 14, *) {
            return NSMenuItem.sectionHeader(title: title)
        }
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    /// Wrap a title↔status header view as a non-interactive menu item.
    private func headerItem(_ view: MenuStatusHeader) -> NSMenuItem {
        let item = NSMenuItem()
        item.view = view
        return item
    }

    // MARK: - State refresh

    func menuWillOpen(_ menu: NSMenu) { refresh() }

    /// Gathers state off the main thread (status checks spawn subprocesses
    /// and a curl health probe), then applies UI changes on main.
    private func refresh() {
        // Decide on main (single writer for lastExternalVerify).
        let verifyExternal = PortMapper.lastExternalIP != nil
            && Date().timeIntervalSince(lastExternalVerify) > Self.externalVerifyInterval
        if verifyExternal { lastExternalVerify = Date() }

        DispatchQueue.global().async { [weak self] in
            let status = SunshineService.status()
            // Keep the invisible admin account provisioned so API-backed
            // features (settings, PIN accept) always just work.
            SunshineAPI.ensureAccount()
            var health: LogMonitor.Health?
            if case .running = status { health = LogMonitor.health() }
            let external: PortMapper.RenewOutcome? = verifyExternal ? PortMapper.renew() : nil
            let manager = HeadscaleManager.shared
            let network = (installed: manager.isInstalled,
                           running: manager.isRunning,
                           controlURL: manager.controlURL)
            DispatchQueue.main.async {
                if let external { self?.applyExternalHealth(external) }
                self?.apply(status: status, health: health, network: network)
            }
        }
    }

    /// Reacts to the periodic external-mapping check. `lost` flips the
    /// menu state off (renew already cleared the stored IP) and returns
    /// headscale to its LAN address; an address change rewrites the
    /// control URL so newly paired devices get the working one.
    private func applyExternalHealth(_ outcome: PortMapper.RenewOutcome) {
        switch outcome {
        case .healthy:
            break
        case .ipChanged(let ip):
            DispatchQueue.global().async {
                HeadscaleManager.shared.stop()
                try? HeadscaleManager.shared.start()
            }
            Self.alert(title: "외부 주소가 변경되었습니다",
                       body: "새 외부 주소: \(ip)\n집 밖에서 쓰는 기기는 다시 페어링해야 합니다.")
        case .lost:
            externalItem.state = .off
            DispatchQueue.global().async {
                HeadscaleManager.shared.stop()
                try? HeadscaleManager.shared.start() // back to LAN server_url
            }
            Self.alert(title: "외부 접속이 끊어졌습니다",
                       body: "공유기가 포트 개방을 유지하지 않았습니다 (재부팅/설정 변경 가능성). 메뉴에서 외부 접속을 다시 켜 주세요.")
        }
    }

    private func apply(status: SunshineService.Status,
                       health: LogMonitor.Health?,
                       network: (installed: Bool, running: Bool, controlURL: String)) {
        applyNetworkLine(network)
        // Keep the checkbox truthful — renew()/disable() clear the IP.
        externalItem.state = PortMapper.lastExternalIP != nil ? .on : .off
        runWatchdogIfNeeded(status: status)
        switch status {
        case .running:
            hostStatus.set(.on, text: "공유 중")
            toggleItem.title = "내 화면 공유 멈추기"
            toggleItem.isEnabled = true
            restartItem.isEnabled = true
            healthLine.title = health?.summary ?? ""
            healthLine.isHidden = false
            statusItem.button?.image = StatusIcon.running
        case .stopped:
            hostStatus.set(.off, text: "꺼짐")
            toggleItem.title = "내 화면 공유 시작"
            toggleItem.isEnabled = true
            restartItem.isEnabled = false
            healthLine.isHidden = true
            statusItem.button?.image = StatusIcon.stopped
        case .notInstalled:
            hostStatus.set(.warning, text: "미설치")
            toggleItem.isEnabled = false
            restartItem.isEnabled = false
            healthLine.title = "진단 → 필요한 프로그램 설치 상태에서 설치하세요"
            healthLine.isHidden = false
            statusItem.button?.image = NSImage(systemSymbolName: "exclamationmark.circle",
                                               accessibilityDescription: "moonbridge")
        }
    }

    // MARK: - Actions

    @objc private func toggleService() {
        let running = { if case .running = SunshineService.status() { return true } else { return false } }()
        if running {
            // Manual stop: suppress the watchdog so it doesn't fight the user.
            manualStopUntil = Date().addingTimeInterval(120)
            lastSeenRunning = false
        }
        runInBackground(running ? SunshineService.stop : SunshineService.start,
                        failureTitle: running ? "중지 실패" : "시작 실패")
    }

    @objc private func restartService() {
        runInBackground(SunshineService.restart, failureTitle: "재시작 실패")
    }

    private func runInBackground(_ command: @escaping () -> SunshineService.CommandResult, failureTitle: String) {
        statusLine.title = "명령 실행 중…"
        DispatchQueue.global().async {
            let result = command()
            DispatchQueue.main.async { [weak self] in
                if !result.ok {
                    Self.alert(title: failureTitle, body: result.stderr.isEmpty ? result.stdout : result.stderr)
                }
                self?.refresh()
            }
        }
    }

    @objc private func openWebUI() { NSWorkspace.shared.open(SunshineService.webUI) }

    /// Handle an moonbridge://join?url=<control>&key=<preauth> deep link by
    /// showing the user what it will do and letting them confirm — we
    /// never silently join a network from a link (it could arrive from
    /// anywhere). The actual `tailscale up` needs admin rights, so we
    /// present the command rather than running it unattended.
    func handleJoinURL(_ url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              url.host == "join",
              let controlURL = components.queryItems?.first(where: { $0.name == "url" })?.value,
              let key = components.queryItems?.first(where: { $0.name == "key" })?.value else {
            Self.alert(title: "잘못된 연결 링크", body: "이 moonbridge:// 링크를 해석할 수 없습니다.")
            return
        }
        let alert = NSAlert()
        alert.messageText = "moonbridge 네트워크에 이 기기를 연결할까요?"
        alert.informativeText = "조정 서버: \(controlURL)\n\n연결하면 아래 명령이 실행됩니다 (관리자 권한 필요):\n\nsudo tailscale up --login-server \(controlURL) --authkey <key> --accept-dns=false"
        alert.addButton(withTitle: "명령 복사")
        alert.addButton(withTitle: "취소")
        if alert.runModal() == .alertFirstButtonReturn {
            let command = "sudo tailscale up --login-server \(controlURL) --authkey \(key) --accept-dns=false"
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(command, forType: .string)
        }
    }

    private var settingsWindow: SunshineSettingsWindowController?
    private var pinWindow: PinPairingWindowController?
    private var clientWindow: ClientWindowController?

    @objc private func openClientWindow() {
        guard MoonlightClient.isInstalled else {
            Self.alert(title: "Moonlight 미설치",
                       body: "스트리밍 클라이언트가 필요합니다:\nbrew install --cask moonlight")
            return
        }
        clientWindow = ClientWindowController.make()
        clientWindow?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func startPinPairing() {
        guard SunshineService.webUIReachable() else {
            Self.alert(title: "스트리밍 송출이 꺼져 있습니다", body: "먼저 스트리밍을 시작한 뒤 PIN 페어링을 사용하세요.")
            return
        }
        DispatchQueue.global().async { [weak self] in
            SunshineAPI.ensureAccount() // provisioned silently if missing
            DispatchQueue.main.async {
                guard let controller = PinPairingWindowController.make() else {
                    Self.alert(title: "준비되지 않았습니다",
                               body: "계정 자동 설정에 실패했습니다 — 송출 실행 상태를 확인하세요.")
                    return
                }
                self?.pinWindow = controller
                controller.showWindow(nil)
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }

    @objc private func openSunshineWindow() {
        // Recreated each time: the window shows account creation until an
        // admin account exists, settings afterwards.
        settingsWindow = SunshineSettingsWindowController.make()
        settingsWindow?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - External access (M4)

    @objc private func toggleExternal() {
        if PortMapper.lastExternalIP != nil {
            DispatchQueue.global().async { [weak self] in
                PortMapper.disable()
                HeadscaleManager.shared.stop()
                try? HeadscaleManager.shared.start() // back to LAN server_url
                DispatchQueue.main.async {
                    self?.externalItem.state = .off
                    self?.refresh()
                }
            }
            return
        }
        statusLine.title = "포트 개방 시도 중…"
        DispatchQueue.global().async { [weak self] in
            let outcome = PortMapper.enable()
            DispatchQueue.main.async {
                switch outcome {
                case .mapped(let externalIP):
                    self?.externalItem.state = .on
                    // Re-write config so server_url (and DERP hostname) use the external address.
                    DispatchQueue.global().async {
                        HeadscaleManager.shared.stop()
                        try? HeadscaleManager.shared.start()
                        DispatchQueue.main.async { self?.refresh() }
                    }
                    Self.alert(title: "외부 접속 활성화",
                               body: "외부 주소: \(externalIP)\n이후 페어링하는 기기는 집 밖에서도 연결됩니다.\n(기존 기기는 다시 페어링해 주세요.)")
                case .failed(let reason, let guidance):
                    Self.alert(title: reason, body: guidance)
                }
                self?.refresh()
            }
        }
    }

    // MARK: - Stability (M3)

    @objc private func toggleSleepPrevention() {
        let newState = !PowerManager.shared.isEnabled
        PowerManager.shared.setEnabled(newState)
        sleepItem.state = newState ? .on : .off
    }

    @objc private func toggleWatchdog() {
        let newState = !UserDefaults.standard.bool(forKey: Self.watchdogKey)
        UserDefaults.standard.set(newState, forKey: Self.watchdogKey)
        watchdogItem.state = newState ? .on : .off
    }

    @objc private func toggleLoginItem() {
        do {
            let newState = !LoginItem.isEnabled
            try LoginItem.setEnabled(newState)
            loginItem.state = newState ? .on : .off
        } catch {
            Self.alert(title: "로그인 항목 설정 실패", body: error.localizedDescription)
        }
    }

    /// If Sunshine was running and silently died (crash, killed), restart
    /// it — unless the user stopped it via our menu moments ago.
    private func runWatchdogIfNeeded(status: SunshineService.Status) {
        defer { if case .running = status { lastSeenRunning = true } else if case .notInstalled = status { lastSeenRunning = false } }
        guard UserDefaults.standard.bool(forKey: Self.watchdogKey),
              case .stopped = status, lastSeenRunning,
              Date() > manualStopUntil else { return }
        lastSeenRunning = false
        statusLine.title = "송출 비정상 종료 감지 — 자동 복구 중…"
        DispatchQueue.global().async { [weak self] in
            _ = SunshineService.restart()
            DispatchQueue.main.async { self?.refresh() }
        }
    }

    // MARK: - moonbridge network (embedded headscale)

    @objc private func toggleNetwork() {
        let manager = HeadscaleManager.shared
        if manager.isRunning {
            manager.stop()
            refresh()
        } else {
            DispatchQueue.global().async {
                do {
                    try manager.start()
                } catch {
                    DispatchQueue.main.async {
                        Self.alert(title: "네트워크 시작 실패", body: error.localizedDescription)
                    }
                }
                DispatchQueue.main.async { [weak self] in self?.refresh() }
            }
        }
    }

    @objc private func startPairing() {
        let manager = HeadscaleManager.shared
        DispatchQueue.global().async {
            do {
                if !manager.isRunning { try manager.start() }
                let session = try PairingSession()
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.pairingSession?.close()
                    self.pairingSession = session
                    self.pairingWindow = PairingWindowController(session: session)
                    self.pairingWindow?.showWindow(nil)
                    NSApp.activate(ignoringOtherApps: true)
                    self.refresh()
                }
            } catch {
                DispatchQueue.main.async {
                    Self.alert(title: "페어링 시작 실패", body: error.localizedDescription)
                }
            }
        }
    }

    private func applyNetworkLine(_ network: (installed: Bool, running: Bool, controlURL: String)) {
        if HeadscaleManager.shared.isRemote {
            if network.running { networkStatus.set(.on, text: "어디서나 연결됨") }
            else { networkStatus.set(.warning, text: "원격 응답 없음") }
            networkToggleItem.isHidden = true
            externalItem.isHidden = true // reachability is the VPS's job in remote mode
            pairItem.isEnabled = network.running
            return
        }
        networkToggleItem.isHidden = false
        externalItem.isHidden = false
        if !network.installed {
            networkStatus.set(.warning, text: "미설치")
        } else if network.running {
            networkStatus.set(.on, text: "켜짐")
            networkToggleItem.title = "연결 준비 끄기"
        } else {
            networkStatus.set(.off, text: "꺼짐")
            networkToggleItem.title = "연결 준비 켜기"
        }
        networkToggleItem.isEnabled = network.installed
        pairItem.isEnabled = network.installed
    }

    /// Recovery for the stale-UUID trap: if a host's sunshine_state.json
    /// was ever reset, its identity changes and Moonlight's cached PC
    /// entry silently never matches again ("Found unexpected PC" loop).
    /// Clearing the client-side cache re-discovers hosts cleanly.
    @objc private func resetMoonlightCache() {
        let alert = NSAlert()
        alert.messageText = "Moonlight 연결 정보를 초기화할까요?"
        alert.informativeText = "저장된 호스트 목록과 페어링이 삭제됩니다. 호스트를 재설치/초기화한 뒤 연결이 계속 안 될 때 사용하세요. (다시 연결하면 재페어링됩니다)"
        alert.addButton(withTitle: "초기화")
        alert.addButton(withTitle: "취소")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        DispatchQueue.global().async {
            _ = SunshineService.run("/usr/bin/pkill", ["-x", "Moonlight"])
            _ = SunshineService.run("/usr/bin/defaults", ["delete", "com.moonlight-stream.Moonlight"])
            DispatchQueue.main.async {
                Self.alert(title: "초기화 완료", body: "스트리밍 받을게요…에서 호스트를 다시 선택하면 새로 페어링됩니다.")
            }
        }
    }

    @objc private func clearTrustedDevices() {
        PairAcceptService.clearTrusted()
        Self.alert(title: "신뢰 기기 초기화됨",
                   body: "다음에 연결하는 기기는 다시 한 번 허용을 요청합니다.")
    }

    @objc private func runDiagnostics() {
        DispatchQueue.global().async {
            let report = Diagnostics.report()
            DispatchQueue.main.async { Self.alert(title: "moonbridge 진단", body: report) }
        }
    }

    @objc private func openScreenSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    @objc private func openAccessibilitySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc private func openLog() {
        NSWorkspace.shared.open(URL(fileURLWithPath: SunshineService.logPath))
    }

    @objc private func quit() { NSApp.terminate(nil) }

    private static func alert(title: String, body: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = body
        alert.runModal()
    }
}
