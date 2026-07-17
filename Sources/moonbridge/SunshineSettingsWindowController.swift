import AppKit

/// Native streaming-host settings — replaces the wrapped web UI for the
/// everyday paths. First run shows account creation (the web "welcome"
/// step, absorbed); afterwards two tabs: general config and the app
/// list. The full web UI stays reachable for the long tail of options.
final class SunshineSettingsWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {

    // Account creation
    private let usernameField = NSTextField()
    private let passwordField = NSSecureTextField()
    private let confirmField = NSSecureTextField()

    // General tab
    private let hostNameField = NSTextField()

    // Apps tab
    private let appsTable = NSTableView()
    private let newAppName = NSTextField()
    private let newAppCommand = NSTextField()
    private var apps: [[String: Any]] = []

    private let statusLabel = NSTextField(labelWithString: "")
    private var webWindow: SunshineWebWindowController?

    static func make() -> SunshineSettingsWindowController {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 440),
            styleMask: [.titled, .closable], backing: .buffered, defer: false
        )
        window.title = "스트리밍 설정"
        window.center()
        let controller = SunshineSettingsWindowController(window: window)
        if SunshineService.adminUsername() == nil {
            controller.buildAccountCreation()
        } else {
            controller.buildSettings()
        }
        return controller
    }

    // MARK: - First run: create the admin account natively

    private func buildAccountCreation() {
        let stack = baseStack()
        stack.addArrangedSubview(label("스트리밍 설정을 보호할 관리자 계정을 만들어 주세요 (최초 1회)."))

        usernameField.placeholderString = "아이디"
        usernameField.stringValue = NSUserName()
        passwordField.placeholderString = "비밀번호"
        confirmField.placeholderString = "비밀번호 확인"
        for field in [usernameField, passwordField, confirmField] {
            field.widthAnchor.constraint(equalToConstant: 440).isActive = true
            stack.addArrangedSubview(field)
        }

        statusLabel.textColor = .systemRed
        stack.addArrangedSubview(statusLabel)

        let create = NSButton(title: "계정 만들기", target: self, action: #selector(createAccount))
        create.keyEquivalent = "\r"
        stack.addArrangedSubview(create)
        window?.contentView = stack
    }

    @objc private func createAccount() {
        let username = usernameField.stringValue.trimmingCharacters(in: .whitespaces)
        let password = passwordField.stringValue
        guard !username.isEmpty, !password.isEmpty else {
            statusLabel.stringValue = "아이디와 비밀번호를 입력하세요."
            return
        }
        guard password == confirmField.stringValue else {
            statusLabel.stringValue = "비밀번호 확인이 일치하지 않습니다."
            return
        }
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.stringValue = "계정 생성 중…"
        DispatchQueue.global().async { [weak self] in
            let ok = SunshineAPI.createAccount(username: username, password: password)
            DispatchQueue.main.async {
                guard let self else { return }
                if ok {
                    Keychain.setPassword(password, account: username)
                    self.statusLabel.stringValue = ""
                    self.buildSettings()
                } else {
                    self.statusLabel.textColor = .systemRed
                    self.statusLabel.stringValue = "계정 생성 실패 — 스트리밍 송출이 실행 중인지 확인하세요."
                }
            }
        }
    }

    // MARK: - Settings (general + apps)

    private func buildSettings() {
        let tabs = NSTabView()
        tabs.translatesAutoresizingMaskIntoConstraints = false

        let general = NSTabViewItem(identifier: "general")
        general.label = "일반"
        general.view = buildGeneralTab()
        tabs.addTabViewItem(general)

        let apps = NSTabViewItem(identifier: "apps")
        apps.label = "앱 목록"
        apps.view = buildAppsTab()
        tabs.addTabViewItem(apps)

        let stack = baseStack()
        stack.addArrangedSubview(tabs)
        tabs.widthAnchor.constraint(equalToConstant: 460).isActive = true
        tabs.heightAnchor.constraint(equalToConstant: 300).isActive = true

        statusLabel.textColor = .secondaryLabelColor
        statusLabel.stringValue = ""
        stack.addArrangedSubview(statusLabel)

        let advanced = NSButton(title: "고급 설정 (웹)…", target: self, action: #selector(openAdvanced))
        advanced.bezelStyle = .rounded
        stack.addArrangedSubview(advanced)

        window?.contentView = stack
        loadGeneral()
        loadApps()
    }

    private func buildGeneralTab() -> NSView {
        let stack = baseStack()
        stack.addArrangedSubview(label("다른 기기의 목록에 표시될 이 Mac의 이름입니다."))
        hostNameField.placeholderString = "호스트 이름 (기본: Mac 이름)"
        hostNameField.widthAnchor.constraint(equalToConstant: 420).isActive = true
        stack.addArrangedSubview(hostNameField)
        let save = NSButton(title: "저장 후 적용 (송출 재시작)", target: self, action: #selector(saveGeneral))
        stack.addArrangedSubview(save)
        return stack
    }

    private func buildAppsTab() -> NSView {
        let stack = baseStack()
        stack.addArrangedSubview(label("클라이언트에 보이는 앱 목록입니다. 명령 없는 앱은 전체 화면을 스트리밍합니다."))

        let column = NSTableColumn(identifier: .init("name"))
        column.title = "앱"
        column.width = 400
        appsTable.addTableColumn(column)
        appsTable.dataSource = self
        appsTable.delegate = self
        appsTable.headerView = nil
        let scroll = NSScrollView()
        scroll.documentView = appsTable
        scroll.hasVerticalScroller = true
        scroll.widthAnchor.constraint(equalToConstant: 420).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 120).isActive = true
        stack.addArrangedSubview(scroll)

        newAppName.placeholderString = "앱 이름"
        newAppCommand.placeholderString = "실행 명령 (선택, 예: open -a Safari)"
        for field in [newAppName, newAppCommand] {
            field.widthAnchor.constraint(equalToConstant: 420).isActive = true
            stack.addArrangedSubview(field)
        }

        let buttons = NSStackView(views: [
            NSButton(title: "추가", target: self, action: #selector(addApp)),
            NSButton(title: "선택 항목 삭제", target: self, action: #selector(deleteApp)),
        ])
        buttons.orientation = .horizontal
        stack.addArrangedSubview(buttons)
        return stack
    }

    // MARK: - Data

    private func loadGeneral() {
        DispatchQueue.global().async { [weak self] in
            let config = SunshineAPI.config()
            DispatchQueue.main.async {
                self?.hostNameField.stringValue = config?["sunshine_name"] ?? ""
                if config == nil { self?.showStatus("설정을 불러오지 못했습니다 — 송출 실행 상태를 확인하세요.", error: true) }
            }
        }
    }

    @objc private func saveGeneral() {
        let name = hostNameField.stringValue.trimmingCharacters(in: .whitespaces)
        showStatus("저장 중…")
        DispatchQueue.global().async { [weak self] in
            // POST replaces the whole config: start from the live one.
            var config = SunshineAPI.config() ?? [:]
            if name.isEmpty { config.removeValue(forKey: "sunshine_name") } else { config["sunshine_name"] = name }
            let saved = SunshineAPI.saveConfig(config)
            if saved { _ = SunshineService.restart() }
            DispatchQueue.main.async {
                self?.showStatus(saved ? "저장됨 — 송출을 재시작했습니다." : "저장 실패", error: !saved)
            }
        }
    }

    private func loadApps() {
        DispatchQueue.global().async { [weak self] in
            let apps = SunshineAPI.apps() ?? []
            DispatchQueue.main.async {
                self?.apps = apps
                self?.appsTable.reloadData()
            }
        }
    }

    @objc private func addApp() {
        let name = newAppName.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return showStatus("앱 이름을 입력하세요.", error: true) }
        let command = newAppCommand.stringValue.trimmingCharacters(in: .whitespaces)
        showStatus("추가 중…")
        DispatchQueue.global().async { [weak self] in
            let ok = SunshineAPI.addApp(name: name, command: command)
            DispatchQueue.main.async {
                self?.showStatus(ok ? "추가됨" : "추가 실패", error: !ok)
                if ok {
                    self?.newAppName.stringValue = ""
                    self?.newAppCommand.stringValue = ""
                }
                self?.loadApps()
            }
        }
    }

    @objc private func deleteApp() {
        let row = appsTable.selectedRow
        guard row >= 0, row < apps.count else { return showStatus("삭제할 앱을 선택하세요.", error: true) }
        showStatus("삭제 중…")
        DispatchQueue.global().async { [weak self] in
            let ok = SunshineAPI.deleteApp(at: row)
            DispatchQueue.main.async {
                self?.showStatus(ok ? "삭제됨" : "삭제 실패", error: !ok)
                self?.loadApps()
            }
        }
    }

    @objc private func openAdvanced() {
        if webWindow == nil { webWindow = SunshineWebWindowController() }
        webWindow?.showWindow(nil)
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int { apps.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let name = apps[row]["name"] as? String ?? "?"
        let command = (apps[row]["cmd"] as? String) ?? ""
        let text = command.isEmpty ? name : "\(name) — \(command)"
        let cell = NSTextField(labelWithString: text)
        cell.lineBreakMode = .byTruncatingTail
        return cell
    }

    // MARK: - Helpers

    private func baseStack() -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 18, right: 20)
        return stack
    }

    private func label(_ text: String) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = .systemFont(ofSize: 11)
        field.textColor = .secondaryLabelColor
        field.preferredMaxLayoutWidth = 440
        return field
    }

    private func showStatus(_ text: String, error: Bool = false) {
        statusLabel.textColor = error ? .systemRed : .secondaryLabelColor
        statusLabel.stringValue = text
    }
}
