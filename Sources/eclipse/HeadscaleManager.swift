import Foundation

/// Runs the embedded Headscale coordination server (installed via
/// `brew install headscale-cli`) as a child process, with config and
/// state under ~/Library/Application Support/eclipse/headscale/.
final class HeadscaleManager {
    static let shared = HeadscaleManager()

    static let binaryPath = "/opt/homebrew/bin/headscale"
    static let controlPort = 8383
    static let stunPort = 3478
    static let userName = "eclipse"

    let stateDir: String
    let configPath: String
    /// macOS limits unix socket paths to ~104 bytes — keep this short.
    let socketPath = "/tmp/eclipse-headscale.sock"

    private var process: Process?

    var isInstalled: Bool { FileManager.default.isExecutableFile(atPath: Self.binaryPath) }
    /// True if a headscale we manage OR an external one (e.g. started by a
    /// previous app run or the CLI) is serving on the control port.
    var isRunning: Bool { (process?.isRunning ?? false) || healthCheck() }

    /// External IP once M4 port mapping succeeds; LAN IP otherwise.
    /// Written into the headscale config as server_url, so toggling
    /// external mode requires a headscale restart.
    var controlURL: String {
        let host = PortMapper.lastExternalIP ?? Diagnostics.localIPAddress() ?? "localhost"
        return "http://\(host):\(Self.controlPort)"
    }

    private init() {
        let appSupport = NSString(string: "~/Library/Application Support/eclipse/headscale").expandingTildeInPath
        stateDir = appSupport
        configPath = appSupport + "/config.yaml"
    }

    // MARK: - Lifecycle

    func start() throws {
        if healthCheck() { ensureUserExists(); return } // adopt external instance
        guard !(process?.isRunning ?? false) else { return }
        guard isInstalled else {
            throw EclipseError("headscale이 설치되어 있지 않습니다: brew install headscale-cli")
        }
        try FileManager.default.createDirectory(atPath: stateDir, withIntermediateDirectories: true)
        try writeConfig()

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: Self.binaryPath)
        proc.arguments = ["-c", configPath, "serve"]
        if !FileManager.default.fileExists(atPath: logPath) {
            FileManager.default.createFile(atPath: logPath, contents: nil)
        }
        guard let log = FileHandle(forWritingAtPath: logPath) else {
            throw EclipseError("headscale 로그 파일을 열 수 없습니다: \(logPath)")
        }
        log.seekToEndOfFile()
        proc.standardOutput = log
        proc.standardError = log
        try proc.run()
        process = proc

        // Wait for /health to pass (up to 5s).
        for _ in 0..<25 {
            if healthCheck() {
                ensureUserExists()
                return
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
        throw EclipseError("headscale이 5초 안에 준비되지 않았습니다. 로그: \(logPath)")
    }

    func stop() {
        process?.terminate()
        process = nil
        // Also stop an adopted external instance, but only one using our config.
        _ = SunshineService.run("/usr/bin/pkill", ["-f", "headscale.*eclipse/headscale/config.yaml"])
    }

    /// Overlay IP of this host on the eclipse network (empty if not joined).
    var hostOverlayIP: String {
        let result = SunshineService.run("/opt/homebrew/bin/tailscale", ["ip", "-4"])
        return result.ok ? result.stdout : ""
    }

    var logPath: String { stateDir + "/headscale.log" }

    func healthCheck() -> Bool {
        let result = SunshineService.run("/usr/bin/curl", [
            "-s", "-m", "1", "http://localhost:\(Self.controlPort)/health",
        ])
        return result.stdout.contains("pass")
    }

    // MARK: - Pairing keys

    /// Creates a single-use pre-auth key that expires shortly.
    /// This is the secret behind the pairing code / QR / link.
    func createPreauthKey(expirationMinutes: Int = 15) throws -> String {
        let result = cli(["preauthkeys", "create", "--user", "1",
                          "--expiration", "\(expirationMinutes)m"])
        guard result.ok, let key = result.stdout.split(separator: "\n").last,
              key.hasPrefix("hskey-auth-") else {
            throw EclipseError("페어링 키 생성 실패: \(result.stderr.isEmpty ? result.stdout : result.stderr)")
        }
        return String(key)
    }

    func nodeList() -> String {
        let result = cli(["nodes", "list"])
        return result.ok ? result.stdout : result.stderr
    }

    private func ensureUserExists() {
        let users = cli(["users", "list"])
        if !users.stdout.contains(Self.userName) {
            _ = cli(["users", "create", Self.userName])
        }
    }

    private func cli(_ args: [String]) -> SunshineService.CommandResult {
        SunshineService.run(Self.binaryPath, ["-c", configPath] + args)
    }

    // MARK: - Config

    /// Minimal working config, discovered empirically against headscale 0.29:
    /// dns.override_local_dns defaults to true (requires nameservers) → off;
    /// a DERP map entry is mandatory → embedded DERP doubles as our own relay;
    /// unix_socket defaults to /var/run (root) → app dir, but mind the
    /// macOS 104-byte socket path limit.
    private func writeConfig() throws {
        let config = """
        server_url: \(controlURL)
        listen_addr: 0.0.0.0:\(Self.controlPort)
        metrics_listen_addr: 127.0.0.1:9090
        private_key_path: \(stateDir)/private.key
        noise:
          private_key_path: \(stateDir)/noise_private.key
        prefixes:
          v4: 100.64.0.0/10
          v6: fd7a:115c:a1e0::/48
        database:
          type: sqlite
          sqlite:
            path: \(stateDir)/db.sqlite
        derp:
          server:
            enabled: true
            region_id: 999
            region_code: eclipse
            region_name: eclipse-embedded
            stun_listen_addr: "0.0.0.0:\(Self.stunPort)"
            private_key_path: \(stateDir)/derp_private.key
            automatically_add_embedded_derp_region: true
          urls: []
          paths: []
        disable_check_updates: true
        dns:
          magic_dns: false
          override_local_dns: false
        unix_socket: \(socketPath)
        unix_socket_permission: "0700"
        """
        try config.write(toFile: configPath, atomically: true, encoding: .utf8)
    }
}

struct EclipseError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
