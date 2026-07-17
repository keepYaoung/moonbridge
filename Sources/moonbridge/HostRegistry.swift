import Foundation

/// Lists the machines available to stream from on the moonbridge network.
/// Sources them from the local tailscale status (overlay peers) so the
/// "receive a stream" UI can show real, reachable hosts.
enum HostRegistry {
    struct Host: Equatable {
        let name: String
        let overlayIP: String
        let online: Bool
        /// mDNS service name when known. Moonlight matches hosts by
        /// their announced name — pairing by address hangs forever if
        /// sunshine_name differs from the machine hostname.
        let serviceName: String?

        var moonlightTarget: String { serviceName ?? overlayIP }

        init(name: String, overlayIP: String, online: Bool, serviceName: String? = nil) {
            self.name = name
            self.overlayIP = overlayIP
            self.online = online
            self.serviceName = serviceName
        }
    }

    /// Peers on the moonbridge overlay, plus this machine if it hosts.
    static func hosts() -> [Host] {
        let result = SunshineService.run("/opt/homebrew/bin/tailscale", ["status", "--json"])
        guard result.ok, let data = result.stdout.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }

        var hosts: [Host] = []

        // Peers (other machines on the network).
        if let peers = json["Peer"] as? [String: Any] {
            for (_, value) in peers {
                guard let peer = value as? [String: Any] else { continue }
                let dns = (peer["DNSName"] as? String) ?? ""
                let name = dns.split(separator: ".").first.map(String.init)
                    ?? (peer["HostName"] as? String) ?? "unknown"
                let ip = (peer["TailscaleIPs"] as? [String])?.first ?? ""
                let online = (peer["Online"] as? Bool) ?? false
                if !ip.isEmpty { hosts.append(Host(name: name, overlayIP: ip, online: online)) }
            }
        }

        return hosts.sorted { ($0.online ? 0 : 1, $0.name) < ($1.online ? 0 : 1, $1.name) }
    }

    /// This machine's own overlay IP (for local self-test streaming).
    static func selfOverlayIP() -> String? {
        let ip = HeadscaleManager.shared.hostOverlayIP
        return ip.isEmpty ? nil : ip
    }
}
