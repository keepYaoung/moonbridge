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
