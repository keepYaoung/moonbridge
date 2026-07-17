import Foundation

/// Finds Sunshine hosts on the LAN via Bonjour (_nvstream._tcp) and
/// resolves them to IPv4 — so the receive window lists nearby machines
/// with zero configuration, no overlay network required.
final class HostDiscovery: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    private let browser = NetServiceBrowser()
    private var services: [NetService] = []
    private var completion: (([HostRegistry.Host]) -> Void)?
    /// Retains the in-flight discovery (browser + delegates) until done.
    private static var active: HostDiscovery?

    /// Must be called from the main thread (runloop-scheduled APIs).
    static func discover(timeout: TimeInterval = 2.5,
                         completion: @escaping ([HostRegistry.Host]) -> Void) {
        let discovery = HostDiscovery()
        active = discovery
        discovery.completion = completion
        discovery.browser.delegate = discovery
        discovery.browser.searchForServices(ofType: "_nvstream._tcp.", inDomain: "local.")
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { discovery.finish() }
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        services.append(service)
        service.delegate = self
        service.resolve(withTimeout: 2.0)
    }

    private func finish() {
        browser.stop()
        let hosts = services.compactMap { service -> HostRegistry.Host? in
            guard let ip = service.addresses?.compactMap(Self.ipv4).first else { return nil }
            // Moonlight matches reliably by ADDRESS (uniqueAddresses);
            // service names miss when sunshine_name ≠ hostname, so the
            // IP stays the pairing target and the name is display-only.
            return HostRegistry.Host(name: service.name, overlayIP: ip, online: true)
        }
        completion?(hosts)
        completion = nil
        Self.active = nil
    }

    private static func ipv4(_ data: Data) -> String? {
        data.withUnsafeBytes { raw -> String? in
            guard let base = raw.baseAddress,
                  base.assumingMemoryBound(to: sockaddr.self).pointee.sa_family == sa_family_t(AF_INET)
            else { return nil }
            var addr = base.assumingMemoryBound(to: sockaddr_in.self).pointee.sin_addr
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            inet_ntop(AF_INET, &addr, &buffer, socklen_t(INET_ADDRSTRLEN))
            return String(cString: buffer)
        }
    }
}
