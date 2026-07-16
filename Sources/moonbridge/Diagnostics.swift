import Foundation

/// One-shot health report covering the failure modes users actually hit:
/// service not running, web UI port closed, encoder/permission failures.
enum Diagnostics {

    static func report() -> String {
        var lines: [String] = []

        switch SunshineService.status() {
        case .running(let pid):
            lines.append("✅ Sunshine 서비스: 실행 중 (pid \(pid))")
        case .stopped:
            lines.append("❌ Sunshine 서비스: 중지됨 — 메뉴에서 '시작'을 눌러 주세요")
        case .notInstalled:
            lines.append("❌ Sunshine 미설치 — brew install lizardbyte/homebrew/sunshine")
            return lines.joined(separator: "\n")
        }

        lines.append(SunshineService.webUIReachable()
            ? "✅ 웹 UI 포트(47990): 열림"
            : "❌ 웹 UI 포트(47990): 닫힘 — 서비스가 완전히 뜨지 않았습니다")

        let health = LogMonitor.health()
        switch health {
        case .healthy:
            lines.append("✅ 인코더: \(health.summary)")
        default:
            lines.append("⚠️ \(health.summary)")
            if let advice = health.advice { lines.append("   → \(advice)") }
        }

        lines.append(MoonlightClient.isInstalled
            ? "✅ Moonlight 클라이언트: 설치됨"
            : "⚪️ Moonlight 클라이언트: 미설치 (brew install --cask moonlight)")

        lines.append("")
        lines.append(HeadscaleManager.shared.isRunning
            ? "✅ moonbridge 네트워크: 켜짐 (\(HeadscaleManager.shared.controlURL))"
            : "⚪️ moonbridge 네트워크: 꺼짐")
        let overlayIP = HeadscaleManager.shared.hostOverlayIP
        lines.append(overlayIP.isEmpty
            ? "⚪️ 호스트 네트워크 합류: 안 됨 (tailscale up 필요)"
            : "✅ 호스트 오버레이 주소: \(overlayIP)")

        lines.append(PowerManager.shared.isActive
            ? "✅ 잠자기 방지: 켜짐"
            : "⚪️ 잠자기 방지: 꺼짐 — Mac이 잠들면 원격 접속이 끊깁니다")
        lines.append(PowerManager.wakeOnLANEnabled()
            ? "✅ 네트워크 접근 시 깨우기(WoL): 켜짐"
            : "⚠️ 네트워크 접근 시 깨우기: 꺼짐 — sudo pmset -a womp 1")

        lines.append("")
        lines.append("호스트 주소: \(localIPAddress() ?? "확인 불가") (\(localHostName()).local)")
        return lines.joined(separator: "\n")
    }

    static func localIPAddress() -> String? {
        let result = SunshineService.run("/usr/sbin/ipconfig", ["getifaddr", "en0"])
        if result.ok, !result.stdout.isEmpty { return result.stdout }
        let en1 = SunshineService.run("/usr/sbin/ipconfig", ["getifaddr", "en1"])
        return en1.ok && !en1.stdout.isEmpty ? en1.stdout : nil
    }

    static func localHostName() -> String {
        SunshineService.run("/usr/sbin/scutil", ["--get", "LocalHostName"]).stdout
    }
}
