import AppKit

/// First-run setup: lists missing dependencies and installs them with one
/// click each, so "install moonbridge" is effectively the only step.
final class SetupWindowController: NSWindowController {
    private let stack = NSStackView()
    private var rows: [String: (status: NSTextField, button: NSButton)] = [:]

    static func makeIfNeeded() -> SetupWindowController? {
        DependencyManager.missing.isEmpty ? nil : make()
    }

    static func make() -> SetupWindowController {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 320),
            styleMask: [.titled, .closable], backing: .buffered, defer: false
        )
        window.title = "moonbridge 설정"
        window.center()
        let controller = SetupWindowController(window: window)
        controller.buildContent()
        return controller
    }

    private func buildContent() {
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)

        let title = NSTextField(labelWithString: "필요한 구성요소를 설치하세요")
        title.font = .boldSystemFont(ofSize: 15)
        stack.addArrangedSubview(title)

        if !DependencyManager.brewAvailable {
            stack.addArrangedSubview(caption("⚠️ Homebrew가 필요합니다 — https://brew.sh"))
        }

        for dependency in DependencyManager.all {
            stack.addArrangedSubview(makeRow(for: dependency))
        }

        window?.contentView = stack
    }

    private func makeRow(for dependency: DependencyManager.Dependency) -> NSView {
        let name = NSTextField(labelWithString: dependency.name)
        name.font = .systemFont(ofSize: 13, weight: .medium)
        let note = caption(dependency.note)

        let status = NSTextField(labelWithString: "")
        status.font = .systemFont(ofSize: 12)
        let button = NSButton(title: "설치", target: self, action: #selector(installTapped(_:)))
        button.identifier = NSUserInterfaceItemIdentifier(dependency.name)

        let present = dependency.present()
        status.stringValue = present ? "✅ 설치됨" : "미설치"
        status.textColor = present ? .systemGreen : .secondaryLabelColor
        button.isHidden = present

        rows[dependency.name] = (status, button)

        let header = NSStackView(views: [name, status, button])
        header.orientation = .horizontal
        header.spacing = 10

        let cell = NSStackView(views: [header, note])
        cell.orientation = .vertical
        cell.alignment = .leading
        cell.spacing = 2
        return cell
    }

    private func caption(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: 11)
        field.textColor = .secondaryLabelColor
        return field
    }

    @objc private func installTapped(_ sender: NSButton) {
        guard let name = sender.identifier?.rawValue,
              let dependency = DependencyManager.all.first(where: { $0.name == name }),
              let row = rows[name] else { return }
        row.button.isEnabled = false
        row.status.stringValue = "설치 중…"
        row.status.textColor = .secondaryLabelColor
        DispatchQueue.global().async { [weak self] in
            let result = DependencyManager.install(dependency)
            DispatchQueue.main.async {
                if result.ok {
                    row.status.stringValue = "✅ 설치됨"
                    row.status.textColor = .systemGreen
                    row.button.isHidden = true
                } else {
                    row.status.stringValue = "실패"
                    row.status.textColor = .systemRed
                    row.button.isEnabled = true
                    let alert = NSAlert()
                    alert.messageText = "\(name) 설치 실패"
                    alert.informativeText = String(result.output.prefix(500))
                    alert.runModal()
                }
                self?.window?.title = DependencyManager.missing.isEmpty
                    ? "moonbridge 설정 — 완료" : "moonbridge 설정"
            }
        }
    }
}
