import AppKit

/// A section-header row that reads as a header (dim, semibold title on the
/// left) with a glanceable on/off status on the right: a filled green dot
/// when on, a hollow gray ring when off, an orange dot on warning. Used for
/// the host and network sections so their state is obvious at a glance.
final class MenuStatusHeader: NSView {
    private let titleLabel = NSTextField(labelWithString: "")
    private let dot = NSImageView()
    private let stateLabel = NSTextField(labelWithString: "")

    init(title: String) {
        super.init(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        autoresizingMask = [.width] // stretch to the menu's actual width

        titleLabel.stringValue = title
        titleLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        titleLabel.textColor = .secondaryLabelColor
        stateLabel.font = .systemFont(ofSize: 11, weight: .medium)

        for v in [titleLabel, dot, stateLabel] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            stateLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            stateLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            dot.trailingAnchor.constraint(equalTo: stateLabel.leadingAnchor, constant: -5),
            dot.centerYAnchor.constraint(equalTo: centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: 9),
            dot.heightAnchor.constraint(equalToConstant: 9),
        ])
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    enum State { case on, off, warning }

    func set(_ state: State, text: String) {
        stateLabel.stringValue = text
        let color: NSColor
        switch state {
        case .on: color = .systemGreen
        case .warning: color = .systemOrange
        case .off: color = .tertiaryLabelColor
        }
        stateLabel.textColor = state == .off ? .tertiaryLabelColor : color
        dot.image = Self.circle(color: color, filled: state != .off)
    }

    /// Filled disc (on/warning) or hollow ring (off), drawn as a template-
    /// free colored image so light/dark menus both render it faithfully.
    private static func circle(color: NSColor, filled: Bool) -> NSImage {
        let size = NSSize(width: 9, height: 9)
        return NSImage(size: size, flipped: false) { _ in
            let inset = NSRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)
            let path = NSBezierPath(ovalIn: inset)
            if filled {
                color.setFill(); path.fill()
            } else {
                color.setStroke(); path.lineWidth = 1.4; path.stroke()
            }
            return true
        }
    }
}
