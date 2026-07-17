import AppKit
import CoreImage

/// Shows the three pairing transports for one session:
/// 6-digit code + copyable join command, QR image, moonbridge:// link.
final class PairingWindowController: NSWindowController {
    private let session: PairingSession

    init(session: PairingSession) {
        self.session = session
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 520),
            styleMask: [.titled, .closable],
            backing: .buffered, defer: false
        )
        window.title = "새 기기 연결"
        window.center()
        super.init(window: window)
        buildContent()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func buildContent() {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)

        stack.addArrangedSubview(label("페어링 코드", size: 13, color: .secondaryLabelColor))
        let codeLabel = label(formattedCode, size: 42, color: .labelColor)
        codeLabel.font = .monospacedDigitSystemFont(ofSize: 42, weight: .bold)
        stack.addArrangedSubview(codeLabel)

        stack.addArrangedSubview(label("클라이언트 컴퓨터 터미널에서:", size: 12, color: .secondaryLabelColor))
        stack.addArrangedSubview(copyRow(text: session.joinCommand))

        if let qr = qrImage(from: session.joinLink) {
            let imageView = NSImageView(image: qr)
            imageView.widthAnchor.constraint(equalToConstant: 180).isActive = true
            imageView.heightAnchor.constraint(equalToConstant: 180).isActive = true
            stack.addArrangedSubview(label("모바일 기기는 QR 스캔:", size: 12, color: .secondaryLabelColor))
            stack.addArrangedSubview(imageView)
        }

        stack.addArrangedSubview(copyRow(text: session.joinLink, buttonTitle: "링크 복사"))

        let expiry = DateFormatter()
        expiry.timeStyle = .short
        stack.addArrangedSubview(label("이 코드는 \(expiry.string(from: session.expiresAt))까지 1회만 사용할 수 있습니다.",
                                       size: 11, color: .tertiaryLabelColor))

        window?.contentView = stack
    }

    private var formattedCode: String {
        let code = session.code
        return code.prefix(3) + "-" + code.suffix(3)
    }

    private func label(_ text: String, size: CGFloat, color: NSColor) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: size)
        field.textColor = color
        return field
    }

    private func copyRow(text: String, buttonTitle: String = "복사") -> NSView {
        let field = NSTextField(string: text)
        field.isEditable = false
        field.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        field.lineBreakMode = .byTruncatingMiddle
        field.widthAnchor.constraint(equalToConstant: 300).isActive = true

        let button = NSButton(title: buttonTitle, target: self, action: #selector(copyText(_:)))
        button.toolTip = text

        let row = NSStackView(views: [field, button])
        row.orientation = .horizontal
        row.spacing = 8
        return row
    }

    @objc private func copyText(_ sender: NSButton) {
        guard let text = sender.toolTip else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        sender.title = "복사됨 ✓"
    }

    private func qrImage(from string: String) -> NSImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(string.data(using: .utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let rep = NSCIImageRep(ciImage: scaled)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }
}
