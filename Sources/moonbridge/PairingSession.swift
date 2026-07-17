import Foundation
import Network

/// A pairing session maps a human-friendly 6-digit code to the real
/// preauth key, served over a tiny LAN-only HTTP endpoint while the
/// session is open. All three transports (code / QR / link) carry the
/// same single-use, short-TTL key.
final class PairingSession {
    static let httpPort: UInt16 = 47999
    static let ttlMinutes = 15

    let code: String
    let preauthKey: String
    let controlURL: String
    let expiresAt: Date

    private var listener: NWListener?
    /// Brute-force guard: a 6-digit code space is small, so the session
    /// self-destructs after a few wrong guesses — and after the first
    /// successful fetch, making the transport single-use like the key.
    private var wrongGuesses = 0
    private var served = false
    private let stateLock = NSLock()
    private static let maxWrongGuesses = 5

    var joinLink: String {
        "moonbridge://join?url=\(controlURL)&key=\(preauthKey)"
    }

    var joinCommand: String {
        let host = Diagnostics.localIPAddress() ?? "localhost"
        return "curl -fsSL http://\(host):\(Self.httpPort)/join/\(code) | sh"
    }

    init() throws {
        preauthKey = try HeadscaleManager.shared.createPreauthKey(expirationMinutes: Self.ttlMinutes)
        controlURL = HeadscaleManager.shared.controlURL
        code = String(format: "%06d", Int.random(in: 0...999_999))
        expiresAt = Date().addingTimeInterval(TimeInterval(Self.ttlMinutes * 60))
        try startHTTPListener()
    }

    func close() {
        listener?.cancel()
        listener = nil
    }

    deinit { close() }

    // MARK: - Minimal HTTP server (GET /join/<code> only)

    private func startHTTPListener() throws {
        let listener = try NWListener(using: .tcp, on: NWEndpoint.Port(rawValue: Self.httpPort)!)
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, _, _ in
                guard let self, let data, let request = String(data: data, encoding: .utf8) else {
                    connection.cancel()
                    return
                }
                let response = self.respond(to: request)
                connection.send(content: response.data(using: .utf8), completion: .contentProcessed { _ in
                    connection.cancel()
                })
            }
        }
        listener.start(queue: .global())
        self.listener = listener
    }

    private func respond(to request: String) -> String {
        let requestLine = request.split(separator: "\r\n").first ?? ""

        stateLock.lock()
        defer { stateLock.unlock() }

        guard !served, wrongGuesses < Self.maxWrongGuesses, Date() <= expiresAt else {
            return httpResponse(status: "410 Gone", body: "session closed\n")
        }
        guard requestLine.hasPrefix("GET /join/\(code) ") else {
            wrongGuesses += 1
            if wrongGuesses >= Self.maxWrongGuesses {
                // Too many guesses: kill the session entirely.
                DispatchQueue.global().async { [weak self] in self?.close() }
            }
            return httpResponse(status: "404 Not Found", body: "not found\n")
        }
        served = true
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) { [weak self] in self?.close() }
        return httpResponse(status: "200 OK", body: joinScript)
    }

    private func httpResponse(status: String, body: String) -> String {
        "HTTP/1.1 \(status)\r\nContent-Type: text/plain; charset=utf-8\r\n"
        + "Content-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
    }

    /// Shell script returned to `curl | sh` on the client machine.
    private var joinScript: String {
        """
        #!/bin/sh
        # moonbridge join — connects this machine to the moonbridge network
        set -e
        if ! command -v tailscale >/dev/null 2>&1; then
          echo "tailscale 클라이언트가 필요합니다."
          echo "  macOS: brew install tailscale && sudo brew services start tailscale"
          echo "  기타: https://tailscale.com/download"
          exit 1
        fi
        # Installed but the daemon may never have been started — `tailscale up`
        # can't reach the local service then. Start it before joining.
        if ! pgrep -x tailscaled >/dev/null 2>&1; then
          echo "tailscale 데몬이 꺼져 있어 시작합니다 (관리자 권한 필요)..."
          if command -v brew >/dev/null 2>&1; then
            sudo brew services start tailscale
          elif command -v systemctl >/dev/null 2>&1; then
            sudo systemctl enable --now tailscaled
          else
            echo "tailscale 데몬을 시작할 방법을 찾지 못했습니다. 수동으로 시작한 뒤 다시 시도하세요."
            exit 1
          fi
          # Wait for the daemon socket ("logged out" also means it's up).
          i=0; while [ $i -lt 10 ] && tailscale status 2>&1 | grep -q "failed to connect"; do i=$((i+1)); sleep 1; done
        fi
        echo "moonbridge 네트워크에 연결하는 중..."
        sudo tailscale up --login-server \(controlURL) --authkey \(preauthKey) --accept-dns=false
        echo "완료. 'tailscale status'로 확인하세요."
        \(moonlightHint)
        """
    }

    private var moonlightHint: String {
        let hostIP = HeadscaleManager.shared.hostOverlayIP
        guard !hostIP.isEmpty else { return "" }
        return """
        echo ""
        echo "Moonlight에 이 호스트 추가: \(hostIP)"
        command -v moonlight >/dev/null 2>&1 && moonlight pair \(hostIP) || true
        """
    }
}
