import Foundation
import IOKit.pwr_mgt

/// Keeps the host awake so remote clients can always connect.
/// Uses a system power assertion (no child process); the display may
/// still sleep — only system sleep is prevented.
final class PowerManager {
    static let shared = PowerManager()
    private static let defaultsKey = "moonbridge.preventSleep"

    private var assertionID: IOPMAssertionID = 0
    private(set) var isActive = false

    private init() {
        if UserDefaults.standard.bool(forKey: Self.defaultsKey) {
            activate()
        }
    }

    var isEnabled: Bool { UserDefaults.standard.bool(forKey: Self.defaultsKey) }

    func setEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: Self.defaultsKey)
        enabled ? activate() : deactivate()
    }

    private func activate() {
        guard !isActive else { return }
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "moonbridge: 스트리밍 호스트 접속 대기" as CFString,
            &assertionID
        )
        isActive = (result == kIOReturnSuccess)
    }

    private func deactivate() {
        guard isActive else { return }
        IOPMAssertionRelease(assertionID)
        isActive = false
    }

    /// Whether macOS is set to wake on network access (needed so a
    /// sleeping host can still be reached; changed via Energy settings
    /// or `sudo pmset -a womp 1`).
    static func wakeOnLANEnabled() -> Bool {
        let result = SunshineService.run("/usr/bin/pmset", ["-g"])
        for line in result.stdout.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("womp") {
                return trimmed.hasSuffix("1")
            }
        }
        return false
    }
}
