import Foundation

/// Controls the Sunshine host installed via the LizardByte Homebrew tap.
enum SunshineService {
    static let brewPath = "/opt/homebrew/bin/brew"
    static let serviceName = "lizardbyte/homebrew/sunshine"
    static let binaryPath = "/opt/homebrew/opt/sunshine/bin/sunshine"
    static let webUI = URL(string: "https://localhost:47990")!
    static let logPath = NSString(string: "~/.config/sunshine/sunshine.log").expandingTildeInPath

    enum Status: Equatable {
        case running(pid: Int)
        case stopped
        case notInstalled
    }

    static func status() -> Status {
        guard FileManager.default.isExecutableFile(atPath: binaryPath) else { return .notInstalled }
        let out = run("/usr/bin/pgrep", ["-f", "opt/sunshine/bin/sunshine"]).stdout
        if let pid = Int(out.split(separator: "\n").first ?? "") {
            return .running(pid: pid)
        }
        return .stopped
    }

    static func start() -> CommandResult {
        ensureTrayDisabled()
        return run(brewPath, ["services", "start", serviceName])
    }
    static func stop() -> CommandResult { run(brewPath, ["services", "stop", serviceName]) }
    static func restart() -> CommandResult {
        ensureTrayDisabled()
        return run(brewPath, ["services", "restart", serviceName])
    }

    static let confPath = NSString(string: "~/.config/sunshine/sunshine.conf").expandingTildeInPath

    /// moonbridge's menu bar item replaces Sunshine's own tray icon, so
    /// default it off to avoid two icons. Respects an explicit user
    /// setting: only appends when the conf has no system_tray line.
    static func ensureTrayDisabled() {
        let existing = (try? String(contentsOfFile: confPath, encoding: .utf8)) ?? ""
        guard !existing.contains("system_tray") else { return }
        let line = "system_tray = disabled\n"
        let updated = existing.isEmpty || existing.hasSuffix("\n")
            ? existing + line
            : existing + "\n" + line
        try? FileManager.default.createDirectory(
            atPath: (confPath as NSString).deletingLastPathComponent,
            withIntermediateDirectories: true)
        try? updated.write(toFile: confPath, atomically: true, encoding: .utf8)
    }

    /// True if something is listening on the Sunshine web UI port.
    static func webUIReachable() -> Bool {
        let out = run("/usr/sbin/lsof", ["-iTCP:47990", "-sTCP:LISTEN", "-P", "-n"]).stdout
        return out.contains("LISTEN")
    }

    static let statePath = NSString(string: "~/.config/sunshine/sunshine_state.json").expandingTildeInPath

    /// Admin username Sunshine stores in plaintext in its state file.
    static func adminUsername() -> String? {
        guard let data = FileManager.default.contents(atPath: statePath),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let username = json["username"] as? String, !username.isEmpty else { return nil }
        return username
    }

    enum PinResult { case success, unauthorized, failed(String) }

    /// Submit a Moonlight PIN to Sunshine's authenticated API so the user
    /// never has to open the web UI. Needs the admin password (Keychain).
    static func submitPin(_ pin: String, deviceName: String, username: String, password: String) -> PinResult {
        let body = "{\"pin\":\"\(pin)\",\"name\":\"\(deviceName)\"}"
        // Pass credentials via a 600-perm --config file, not argv, so the
        // password isn't visible to `ps` while curl runs.
        let configFile = NSTemporaryDirectory() + "moonbridge-pin-auth.cfg"
        let escaped = password.replacingOccurrences(of: "\"", with: "\\\"")
        try? "user = \"\(username):\(escaped)\"".write(toFile: configFile, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configFile)
        defer { try? FileManager.default.removeItem(atPath: configFile) }
        let result = run("/usr/bin/curl", [
            "-s", "-k", "-m", "10", "-o", "/dev/null", "-w", "%{http_code}",
            "--config", configFile,
            "-X", "POST", "https://localhost:47990/api/pin", "-d", body,
        ])
        switch result.stdout.trimmingCharacters(in: .whitespaces) {
        case "200": return .success
        case "401", "403": return .unauthorized
        // 400 = no pairing handshake waiting for this PIN on this host
        // (client aimed at another host, gave up, or the PIN expired).
        case "400": return .failed("이 Mac으로 들어온 페어링 요청이 없습니다")
        case let code: return .failed("HTTP \(code)")
        }
    }

    struct CommandResult {
        let stdout: String
        let stderr: String
        let exitCode: Int32
        var ok: Bool { exitCode == 0 }
    }

    @discardableResult
    static func run(_ launchPath: String, _ arguments: [String]) -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        let outPipe = Pipe(), errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return CommandResult(stdout: "", stderr: error.localizedDescription, exitCode: -1)
        }
        let stdout = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let stderr = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return CommandResult(
            stdout: stdout.trimmingCharacters(in: .whitespacesAndNewlines),
            stderr: stderr.trimmingCharacters(in: .whitespacesAndNewlines),
            exitCode: process.terminationStatus
        )
    }
}
