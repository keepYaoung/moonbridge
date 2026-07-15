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
