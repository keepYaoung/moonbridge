import Foundation

/// Wraps the Moonlight client binary so moonbridge can drive the
/// "receive a stream" side without the user ever opening Moonlight's own
/// UI. Moonlight ships a full CLI: pair (with a caller-chosen PIN),
/// list apps, and stream directly into fullscreen.
enum MoonlightClient {
    static let appPath = "/Applications/Moonlight.app"
    static let binaryPath = "/Applications/Moonlight.app/Contents/MacOS/Moonlight"

    static var isInstalled: Bool { FileManager.default.isExecutableFile(atPath: binaryPath) }

    struct StreamSettings {
        var resolution: String   // "1280x720", "1920x1080", "2560x1440", "3840x2160"
        var fps: Int
        var bitrateKbps: Int
        var displayMode: String  // fullscreen / borderless / windowed

        static let balanced = StreamSettings(resolution: "1920x1080", fps: 60,
                                             bitrateKbps: 30_000, displayMode: "borderless")
    }

    /// Pair with a host using a PIN we choose, so the same PIN can be
    /// submitted to Sunshine's API in parallel — fully unattended pairing.
    /// Runs in the background; returns the launched process so the caller
    /// can wait for exit.
    static func startPairing(host: String, pin: String) -> Process? {
        run(["pair", host, "--pin", pin])
    }

    /// List apps published by a host (CSV for stable parsing).
    /// `moonlight list` blocks indefinitely against an unpaired or
    /// unreachable host, so cap it — the caller falls back to a Desktop
    /// default when this returns empty, rather than hanging the UI.
    static func listApps(host: String, timeout: TimeInterval = 8) -> [String] {
        guard let result = runWithTimeout(["list", host, "--csv"], timeout: timeout),
              result.exitCode == 0 else { return [] }
        // CSV: first column is the app name; skip a header row if present.
        var apps: [String] = []
        for line in result.stdout.split(separator: "\n") {
            let name = line.split(separator: ",").first.map(String.init) ?? ""
            let trimmed = name.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty, trimmed.lowercased() != "name" { apps.append(trimmed) }
        }
        return apps
    }

    /// Start streaming an app fullscreen. Returns the Moonlight process
    /// (the video window lives here); nil if launch failed.
    @discardableResult
    static func stream(host: String, app: String, settings: StreamSettings) -> Process? {
        run([
            "stream", host, app,
            "--resolution", settings.resolution,
            "--fps", "\(settings.fps)",
            "--bitrate", "\(settings.bitrateKbps)",
            "--display-mode", settings.displayMode,
            // Remote-desktop ergonomics (moonbridge is remote access, not
            // a game console): absolute mouse so the cursor tracks and can
            // leave the window; never capture system-key combos so Cmd+Tab
            // / Mission Control always escape locally; frame pacing to
            // smooth delivery over variable/WAN links (reduces mid-stream
            // stalls). Quit combo stays Ctrl+Alt+Shift+Q.
            "--absolute-mouse",
            "--capture-system-keys", "never",
            "--frame-pacing",
            // HEVC: far better quality per bit than H.264 for the same
            // bitrate (sharper desktop text) — the host encodes it in
            // hardware (hevc_videotoolbox). AV1 encode isn't available on
            // macOS videotoolbox, so HEVC is the ceiling here.
            "--video-codec", "HEVC",
        ])
    }

    /// The keystroke that ends a Moonlight session (there is no on-screen
    /// quit button); surfaced in the UI so users aren't trapped.
    static let quitShortcut = "⌃⌥⇧Q (Ctrl+Alt+Shift+Q)"

    private static func run(_ arguments: [String]) -> Process? {
        guard isInstalled else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binaryPath)
        process.arguments = arguments
        do {
            try process.run()
            return process
        } catch {
            return nil
        }
    }

    /// Run a Moonlight subcommand capturing stdout, killing it if it
    /// exceeds `timeout` (moonlight list/pair can block forever against an
    /// unreachable host). Returns nil on launch failure or timeout.
    private static func runWithTimeout(_ arguments: [String], timeout: TimeInterval)
        -> (stdout: String, exitCode: Int32)? {
        guard isInstalled else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binaryPath)
        process.arguments = arguments
        let outPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = Pipe()
        do { try process.run() } catch { return nil }

        let deadline = DispatchTime.now() + timeout
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async { process.waitUntilExit(); group.leave() }
        if group.wait(timeout: deadline) == .timedOut {
            process.terminate()
            return nil
        }
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        let stdout = String(data: data, encoding: .utf8) ?? ""
        return (stdout, process.terminationStatus)
    }
}
