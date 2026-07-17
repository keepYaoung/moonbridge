import AppKit
import Network

/// One-click pairing between two moonbridges. The receiving side picks
/// a PIN, starts Moonlight pairing, and POSTs {name, pin} here; we show
/// a confirm dialog — the user compares the code shown on both screens
/// and clicks 허용 — then submit the PIN to our own Sunshine. No typing
/// on the host, no account anywhere.
///
/// Trust model: the PIN travels over plain LAN HTTP; what authenticates
/// the request is the human comparing the code on both screens before
/// approving — the same job the PIN itself does in Moonlight's design.
final class PairAcceptService {
    static let shared = PairAcceptService()
    static let port: UInt16 = 47711

    private var listener: NWListener?

    func start() {
        guard listener == nil else { return }
        guard let listener = try? NWListener(using: .tcp, on: NWEndpoint.Port(rawValue: Self.port)!) else { return }
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
                guard let self, let data, let request = String(data: data, encoding: .utf8) else {
                    connection.cancel()
                    return
                }
                self.handle(request: request, connection: connection)
            }
        }
        listener.start(queue: .global())
        self.listener = listener
    }

    private func handle(request: String, connection: NWConnection) {
        guard request.hasPrefix("POST /pair"),
              let bodyStart = request.range(of: "\r\n\r\n")?.upperBound,
              let json = try? JSONSerialization.jsonObject(with: Data(request[bodyStart...].utf8)) as? [String: Any],
              let name = json["name"] as? String,
              let pin = json["pin"] as? String, pin.count == 4, Int(pin) != nil else {
            respond(connection, ok: false, message: "bad request")
            return
        }
        // Sanitize the display name (it's untrusted input going into a dialog).
        let safeName = String(name.prefix(40)).replacingOccurrences(of: "\n", with: " ")

        DispatchQueue.main.async { [weak self] in
            let allowed = self?.confirm(name: safeName, pin: pin) ?? false
            DispatchQueue.global().async {
                guard allowed else {
                    self?.respond(connection, ok: false, message: "denied")
                    return
                }
                let submitted = self?.submitToSunshine(pin: pin, deviceName: safeName) ?? false
                self?.respond(connection, ok: submitted, message: submitted ? "paired" : "submit failed")
            }
        }
    }

    /// Modal confirm on the host. MOONBRIDGE_AUTOACCEPT=1 bypasses it so
    /// the headless test can exercise the full path.
    private func confirm(name: String, pin: String) -> Bool {
        if ProcessInfo.processInfo.environment["MOONBRIDGE_AUTOACCEPT"] == "1" { return true }
        let alert = NSAlert()
        alert.messageText = "'\(name)' 이(가) 이 화면에 연결하려고 합니다"
        alert.informativeText = "상대 화면에 표시된 코드가 \(pin) 이 맞는지 확인한 뒤 허용하세요."
        alert.addButton(withTitle: "허용")
        alert.addButton(withTitle: "거부")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func submitToSunshine(pin: String, deviceName: String) -> Bool {
        SunshineAPI.ensureAccount()
        guard let username = SunshineService.adminUsername(),
              let password = Keychain.password(account: username) else { return false }
        // Moonlight's pair request can take >10s to reach Sunshine (mDNS
        // name resolution detours), and once it arrives it only stays
        // pending ~10s — so retry frequently over a generous window.
        for _ in 0..<40 {
            if case .success = SunshineService.submitPin(pin, deviceName: deviceName,
                                                         username: username, password: password) {
                return true
            }
            Thread.sleep(forTimeInterval: 0.75)
        }
        return false
    }

    private func respond(_ connection: NWConnection, ok: Bool, message: String) {
        let body = "{\"status\":\(ok),\"message\":\"\(message)\"}"
        let response = "HTTP/1.1 \(ok ? "200 OK" : "403 Forbidden")\r\n"
            + "Content-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
        connection.send(content: response.data(using: .utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}
