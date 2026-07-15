import Foundation

/// Reads the tail of Sunshine's log and translates known failure
/// signatures into human-readable health states.
enum LogMonitor {

    enum Health: Equatable {
        case healthy(encoders: [String])
        case screenPermissionMissing
        case fatal(String)
        case unknown
        case noLog

        var summary: String {
            switch self {
            case .healthy(let encoders):
                return "정상 (인코더: \(encoders.joined(separator: ", ")))"
            case .screenPermissionMissing:
                return "화면 기록 권한 없음 — 인코더 초기화 실패"
            case .fatal(let message):
                return "오류: \(message)"
            case .unknown:
                return "상태 판단 불가 (로그에 최근 기록 없음)"
            case .noLog:
                return "로그 파일 없음 (Sunshine이 아직 실행된 적 없음)"
            }
        }

        var advice: String? {
            switch self {
            case .screenPermissionMissing:
                return "시스템 설정 > 개인정보 보호 및 보안 > 화면 기록에 sunshine 바이너리를 추가한 뒤 재시작하세요."
            case .fatal:
                return "로그 전체를 확인해 주세요. 권한 문제라면 화면 기록/손쉬운 사용 항목을 점검하세요."
            default:
                return nil
            }
        }
    }

    /// Inspect the last startup block of the log.
    static func health() -> Health {
        guard let data = FileManager.default.contents(atPath: SunshineService.logPath),
              let text = String(data: data, encoding: .utf8) else {
            return .noLog
        }
        // Only look at the most recent startup: split on the version banner.
        let lastBlock = text.components(separatedBy: "Sunshine version:").last ?? text
        let tail = String(lastBlock.suffix(20_000))

        var encoders: [String] = []
        for line in tail.split(separator: "\n") {
            if let range = line.range(of: "Found H.264 encoder: ") {
                encoders.append("H.264 (" + hwName(String(line[range.upperBound...])) + ")")
            } else if let range = line.range(of: "Found HEVC encoder: ") {
                encoders.append("HEVC (" + hwName(String(line[range.upperBound...])) + ")")
            } else if let range = line.range(of: "Found AV1 encoder: ") {
                encoders.append("AV1 (" + hwName(String(line[range.upperBound...])) + ")")
            }
        }
        if !encoders.isEmpty { return .healthy(encoders: encoders) }

        // The signature we saw in the field: every encoder (including software)
        // fails when macOS denies screen capture to the sunshine binary.
        if tail.contains("Unable to find display or encoder during startup") {
            return .screenPermissionMissing
        }
        if let fatalLine = tail.split(separator: "\n").last(where: { $0.contains("Fatal:") }) {
            let message = fatalLine
                .replacingOccurrences(of: #"^\[[^\]]*\]: Fatal: "#, with: "", options: .regularExpression)
            return .fatal(message)
        }
        return .unknown
    }

    private static func hwName(_ raw: String) -> String {
        raw.contains("videotoolbox") ? "하드웨어" : "소프트웨어"
    }
}
