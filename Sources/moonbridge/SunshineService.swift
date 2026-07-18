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
        // deviceName is untrusted (it can arrive from a pairing request) —
        // serialize, never interpolate, so quotes can't break the JSON.
        guard let data = try? JSONSerialization.data(withJSONObject: ["pin": pin, "name": deviceName]),
              let body = String(data: data, encoding: .utf8) else {
            return .failed("요청 인코딩 실패")
        }
        // Pass credentials via a 600-perm --config file, not argv, so the
        // password isn't visible to `ps` while curl runs. Unique name per
        // call: concurrent API calls must not clobber each other's file.
        let configFile = NSTemporaryDirectory()
            + "moonbridge-pin-\(ProcessInfo.processInfo.globallyUniqueString).cfg"
        let escaped = password.replacingOccurrences(of: "\"", with: "\\\"")
        try? "user = \"\(username):\(escaped)\"".write(toFile: configFile, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configFile)
        defer { try? FileManager.default.removeItem(atPath: configFile) }
        let result = run("/usr/bin/curl", [
            "-s", "-k", "-m", "10", "-w", "\n%{http_code}",
            "--config", configFile,
            "-H", "Content-Type: application/json",
            "-X", "POST", "https://localhost:47990/api/pin", "-d", body,
        ])
        guard result.ok else {
            return .failed("연결 실패: \(result.stderr.isEmpty ? "curl \(result.exitCode)" : result.stderr)")
        }
        var lines = result.stdout.split(separator: "\n", omittingEmptySubsequences: false)
        let code = lines.popLast().map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        let responseBody = lines.joined(separator: " ")
        switch code {
        case "200":
            // Sunshine can answer 200 with status:false when no pairing
            // handshake is waiting — only status:true means paired.
            return responseBody.contains("\"status\":true")
                ? .success
                : .failed("이 Mac으로 들어온 페어링 요청이 없습니다")
        case "401", "403":
            return .unauthorized
        case let code:
            return .failed("HTTP \(code): \(String(responseBody.prefix(160)))")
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
        } catch {
            return CommandResult(stdout: "", stderr: error.localizedDescription, exitCode: -1)
        }
        // Drain both pipes concurrently BEFORE waiting: a subprocess that
        // writes more than the ~64KB pipe buffer (tailscale status --json,
        // headscale nodes list) would otherwise block on write while we
        // block in waitUntilExit — a deadlock.
        var outData = Data(), errData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async { outData = outPipe.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        group.enter()
        DispatchQueue.global().async { errData = errPipe.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        process.waitUntilExit()
        group.wait()
        let stdout = String(data: outData, encoding: .utf8) ?? ""
        let stderr = String(data: errData, encoding: .utf8) ?? ""
        return CommandResult(
            stdout: stdout.trimmingCharacters(in: .whitespacesAndNewlines),
            stderr: stderr.trimmingCharacters(in: .whitespacesAndNewlines),
            exitCode: process.terminationStatus
        )
    }
}
