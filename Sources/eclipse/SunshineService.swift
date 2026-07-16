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

    static func start() -> CommandResult { run(brewPath, ["services", "start", serviceName]) }
    static func stop() -> CommandResult { run(brewPath, ["services", "stop", serviceName]) }
    static func restart() -> CommandResult { run(brewPath, ["services", "restart", serviceName]) }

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
        let result = run("/usr/bin/curl", [
            "-s", "-k", "-m", "10", "-o", "/dev/null", "-w", "%{http_code}",
            "-u", "\(username):\(password)",
            "-X", "POST", "https://localhost:47990/api/pin", "-d", body,
        ])
        switch result.stdout.trimmingCharacters(in: .whitespaces) {
        case "200": return .success
        case "401", "403": return .unauthorized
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
