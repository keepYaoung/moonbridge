import AppKit

/// Native dialog to submit a Moonlight PIN without opening the web UI.
/// On first use (or after an auth failure) it also collects the Sunshine
/// admin password and stores it in the Keychain.
final class PinPairingWindowController: NSWindowController {
    private let pinField = NSTextField()
    private let nameField = NSTextField()
    private let passwordField = NSSecureTextField()
    private let passwordRow = NSStackView()
    private let statusLabel = NSTextField(labelWithString: "")

    private let username: String

    /// Returns nil if Sunshine has no admin account configured yet.
    static func make() -> PinPairingWindowController? {
        guard let username = SunshineService.adminUsername() else { return nil }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 260),
            styleMask: [.titled, .closable], backing: .buffered, defer: false
        )
        window.title = "기기 페어링 (PIN)"
        window.center()
        let controller = PinPairingWindowController(window: window, username: username)
        controller.buildContent()
        return controller
    }

    private init(window: NSWindow, username: String) {
        self.username = username
        super.init(window: window)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func buildContent() {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 18, right: 20)

        stack.addArrangedSubview(caption("Moonlight에 표시된 PIN을 입력하세요."))
        pinField.placeholderString = "4자리 PIN"
        pinField.widthAnchor.constraint(equalToConstant: 320).isActive = true
        stack.addArrangedSubview(pinField)

        nameField.placeholderString = "기기 이름 (예: 노트북)"
        nameField.stringValue = "Moonlight"
        nameField.widthAnchor.constraint(equalToConstant: 320).isActive = true
        stack.addArrangedSubview(nameField)

        // Password row: shown only when we don't have a stored password.
        passwordRow.orientation = .vertical
        passwordRow.alignment = .leading
        passwordRow.spacing = 4
        passwordRow.addArrangedSubview(caption("Sunshine 관리자 비밀번호 — 'Sunshine 설정…'에서 만든 \(username) 계정 (최초 1회, Keychain 저장)"))
        passwordField.placeholderString = "관리자 비밀번호"
        passwordField.widthAnchor.constraint(equalToConstant: 320).isActive = true
        passwordRow.addArrangedSubview(passwordField)
        passwordRow.isHidden = (Keychain.password(account: username) != nil)
        stack.addArrangedSubview(passwordRow)

        statusLabel.textColor = .systemRed
        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.usesSingleLineMode = false
        statusLabel.maximumNumberOfLines = 3
        statusLabel.preferredMaxLayoutWidth = 320
        stack.addArrangedSubview(statusLabel)

        let submit = NSButton(title: "페어링", target: self, action: #selector(submit))
        submit.keyEquivalent = "\r"
        stack.addArrangedSubview(submit)

        window?.contentView = stack
    }

    private func caption(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: 11)
        field.textColor = .secondaryLabelColor
        return field
    }

    @objc private func submit() {
        let pin = pinField.stringValue.trimmingCharacters(in: .whitespaces)
        guard pin.count == 4, Int(pin) != nil else {
            statusLabel.stringValue = "PIN은 4자리 숫자여야 합니다."
            return
        }
        // Resolve the password: stored, or freshly entered (then store).
        let password: String
        if let stored = Keychain.password(account: username), passwordRow.isHidden {
            password = stored
        } else {
            let entered = passwordField.stringValue
            guard !entered.isEmpty else {
                statusLabel.stringValue = "관리자 비밀번호를 입력하세요."
                return
            }
            password = entered
        }

        statusLabel.textColor = .secondaryLabelColor
        statusLabel.stringValue = "전송 중…"
        let name = nameField.stringValue.isEmpty ? "Moonlight" : nameField.stringValue
        let username = self.username
        DispatchQueue.global().async { [weak self] in
            let result = SunshineService.submitPin(pin, deviceName: name, username: username, password: password)
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success:
                    Keychain.setPassword(password, account: username) // confirm-store on success
                    self.statusLabel.textColor = .systemGreen
                    self.statusLabel.stringValue = "페어링 완료 ✓"
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.close() }
                case .unauthorized:
                    Keychain.deletePassword(account: username)
                    self.passwordRow.isHidden = false
                    self.statusLabel.textColor = .systemRed
                    self.statusLabel.stringValue = "관리자 인증 실패 — 비밀번호를 다시 입력하세요."
                case .failed(let message):
                    // Auth passed (else it'd be .unauthorized) — keep the
                    // password so retries don't ask for it again.
                    Keychain.setPassword(password, account: username)
                    self.passwordRow.isHidden = true
                    self.statusLabel.textColor = .systemRed
                    self.statusLabel.stringValue = "실패: \(message)\n"
                        + "클라이언트 Moonlight에서 이 Mac을 선택해 PIN 화면이 떠 있는 동안 입력해야 합니다."
                }
            }
        }
    }
}
