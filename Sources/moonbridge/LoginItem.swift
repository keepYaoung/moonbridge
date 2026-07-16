import Foundation
import ServiceManagement

/// Start-at-login toggle via SMAppService (macOS 13+). Only meaningful
/// for the .app bundle — a bare SwiftPM binary has no registerable app
/// identity, so we report unavailable there rather than erroring.
enum LoginItem {
    /// True when running from a real .app bundle (SMAppService requirement).
    static var isSupported: Bool {
        Bundle.main.bundleIdentifier != nil
            && Bundle.main.bundlePath.hasSuffix(".app")
    }

    static var isEnabled: Bool {
        guard isSupported else { return false }
        return SMAppService.mainApp.status == .enabled
    }

    static func setEnabled(_ enabled: Bool) throws {
        guard isSupported else {
            throw MoonbridgeError(".app 번들로 실행할 때만 로그인 항목을 설정할 수 있습니다 (scripts/bundle.sh).")
        }
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}
