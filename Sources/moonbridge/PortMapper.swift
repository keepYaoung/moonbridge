import Foundation

/// M4: try to open the control/relay ports on the home router so remote
/// clients can reach the embedded headscale (and its DERP relay) with no
/// external server. UPnP first, NAT-PMP fallback; if both fail we return
/// a precise, router-specific instruction instead of a vague error.
enum PortMapper {
    static let upnpcPath = "/opt/homebrew/bin/upnpc"
    static let natpmpcPath = "/opt/homebrew/bin/natpmpc"
    static let externalIPKey = "moonbridge.externalIP"

    /// Ports remote clients need: headscale control+DERP (TCP), STUN (UDP).
    static let mappings: [(port: Int, proto: String)] = [
        (HeadscaleManager.controlPort, "TCP"),
        (HeadscaleManager.stunPort, "UDP"),
    ]

    enum Outcome {
        case mapped(externalIP: String)
        case failed(reason: String, guidance: String)
    }

    static var lastExternalIP: String? {
        UserDefaults.standard.string(forKey: externalIPKey)
    }

    static func enable() -> Outcome {
        guard let lanIP = Diagnostics.localIPAddress() else {
            return .failed(reason: "LAN IP를 확인할 수 없습니다", guidance: "네트워크 연결을 확인하세요.")
        }

        if FileManager.default.isExecutableFile(atPath: upnpcPath) {
            var externalIP: String?
            var allMapped = true
            for mapping in mappings {
                let result = SunshineService.run(upnpcPath, [
                    "-e", "moonbridge", "-a", lanIP,
                    "\(mapping.port)", "\(mapping.port)", mapping.proto,
                ])
                if let ipLine = result.stdout.split(separator: "\n")
                    .first(where: { $0.contains("ExternalIPAddress") }),
                   let ip = ipLine.split(separator: "=").last?.trimmingCharacters(in: .whitespaces) {
                    externalIP = ip
                }
                if !result.stdout.contains("is redirected to") { allMapped = false }
            }
            if allMapped, let ip = externalIP {
                UserDefaults.standard.set(ip, forKey: externalIPKey)
                return .mapped(externalIP: ip)
            }
        }

        // NAT-PMP fallback (Apple routers, some others).
        if FileManager.default.isExecutableFile(atPath: natpmpcPath) {
            var allMapped = true
            for mapping in mappings {
                let result = SunshineService.run(natpmpcPath, [
                    "-a", "\(mapping.port)", "\(mapping.port)",
                    mapping.proto.lowercased(), "0",
                ])
                if !result.stdout.contains("Mapped public port") { allMapped = false }
            }
            if allMapped {
                let ip = publicIPViaProbe() ?? "unknown"
                UserDefaults.standard.set(ip, forKey: externalIPKey)
                return .mapped(externalIP: ip)
            }
        }

        let gateway = defaultGateway() ?? "192.168.0.1"
        return .failed(
            reason: "공유기가 UPnP/NAT-PMP 자동 포트 개방에 응답하지 않습니다",
            guidance: """
            두 가지 방법이 있습니다:

            1) 공유기 관리 페이지(http://\(gateway))에서 UPnP를 켠 뒤 다시 시도

            2) 수동 포트포워딩: 같은 페이지에서 아래 규칙 추가
               · TCP \(HeadscaleManager.controlPort) → \(Diagnostics.localIPAddress() ?? "이 Mac") (제어+중계)
               · UDP \(HeadscaleManager.stunPort) → 같은 주소 (STUN)

            카페 등 UDP가 막힌 네트워크에서는 TCP \(HeadscaleManager.controlPort) 하나만으로도
            내장 DERP 중계를 통해 연결됩니다 (지연은 다소 증가).
            """
        )
    }

    static func disable() {
        guard FileManager.default.isExecutableFile(atPath: upnpcPath) else { return }
        for mapping in mappings {
            _ = SunshineService.run(upnpcPath, ["-d", "\(mapping.port)", mapping.proto])
        }
        UserDefaults.standard.removeObject(forKey: externalIPKey)
    }

    static func publicIPViaProbe() -> String? {
        let result = SunshineService.run("/usr/bin/curl", ["-s", "-m", "5", "https://ifconfig.me"])
        let ip = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.ok && !ip.isEmpty ? ip : nil
    }

    static func defaultGateway() -> String? {
        let result = SunshineService.run("/sbin/route", ["-n", "get", "default"])
        for line in result.stdout.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("gateway:") {
                return trimmed.replacingOccurrences(of: "gateway: ", with: "")
            }
        }
        return nil
    }
}
