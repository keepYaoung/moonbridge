import Foundation
import Security

/// Thin client for Sunshine's authenticated REST API — the backend of
/// the native settings window, replacing the wrapped web UI for the
/// common paths. Credentials come from the Keychain (same entry PIN
/// pairing uses); requests go through curl like the rest of the app.
///
/// Endpoint notes (verified against Sunshine 2026.516):
/// - POST /api/password {newUsername,newPassword,confirmNewPassword}
///   creates the first admin account (no auth while none exists).
/// - GET /api/config returns the non-default config plus metadata keys
///   (platform/status/version); POST replaces the whole config file, so
///   always send the full desired set.
/// - GET /api/apps returns apps sorted by name; DELETE /api/apps/<i>
///   removes by position in that sorted order; POST with index:-1 adds.
enum SunshineAPI {
    static let base = "https://localhost:47990"
    /// Config keys the API reports but does not accept back.
    static let metaKeys = ["platform", "status", "version"]

    // MARK: - Account

    /// Serializes provisioning — ensureAccount is called from several
    /// concurrent paths (refresh timer, settings, pairing).
    private static let provisionLock = NSLock()

    /// The admin account is an implementation detail of talking to
    /// Sunshine's API — never a user-facing concept. If none exists,
    /// provision one silently with strong random credentials kept in
    /// the Keychain. Idempotent; safe to call from any refresh path.
    /// Returns true when usable credentials are available.
    @discardableResult
    static func ensureAccount() -> Bool {
        provisionLock.lock()
        defer { provisionLock.unlock() }
        if let username = SunshineService.adminUsername() {
            return Keychain.password(account: username) != nil
        }
        guard SunshineService.webUIReachable() else { return false }
        var bytes = [UInt8](repeating: 0, count: 24)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return false }
        let password = Data(bytes).base64EncodedString()
        let username = "moonbridge"
        guard createAccount(username: username, password: password) else { return false }
        Keychain.setPassword(password, account: username)
        return true
    }

    static func createAccount(username: String, password: String) -> Bool {
        let body: [String: Any] = ["newUsername": username,
                                   "newPassword": password,
                                   "confirmNewPassword": password]
        let result = request("POST", "/api/password", body: body, authenticated: false)
        return result?["status"] as? Bool ?? false
    }

    // MARK: - Config

    /// Editable config values (metadata keys stripped).
    static func config() -> [String: String]? {
        guard let json = request("GET", "/api/config") else { return nil }
        var config: [String: String] = [:]
        for (key, value) in json where !metaKeys.contains(key) {
            config[key] = "\(value)"
        }
        return config
    }

    /// Replaces the config with `values`. Changes need a service restart
    /// to take effect — callers decide when.
    static func saveConfig(_ values: [String: String]) -> Bool {
        let result = request("POST", "/api/config", body: values)
        return result?["status"] as? Bool ?? false
    }

    // MARK: - Apps

    /// Published apps, in the server's (sorted) order — the order DELETE
    /// indexes refer to.
    static func apps() -> [[String: Any]]? {
        request("GET", "/api/apps")?["apps"] as? [[String: Any]]
    }

    static func addApp(name: String, command: String) -> Bool {
        var body: [String: Any] = ["index": -1, "name": name, "image-path": ""]
        if !command.isEmpty { body["cmd"] = command }
        let result = request("POST", "/api/apps", body: body)
        return result?["status"] as? Bool ?? false
    }

    static func deleteApp(at index: Int) -> Bool {
        let result = request("DELETE", "/api/apps/\(index)")
        return result?["status"] as? Bool ?? false
    }

    // MARK: - Transport

    private static func request(_ method: String, _ path: String,
                                body: [String: Any]? = nil,
                                authenticated: Bool = true) -> [String: Any]? {
        var args = ["-s", "-k", "-m", "10", "-X", method]

        if authenticated {
            guard let username = SunshineService.adminUsername(),
                  let password = Keychain.password(account: username) else { return nil }
            // Credentials via a 600-perm config file, not argv (ps-visible).
            // Unique per call — concurrent requests must not share a file.
            let configFile = NSTemporaryDirectory()
                + "moonbridge-api-\(ProcessInfo.processInfo.globallyUniqueString).cfg"
            let escaped = password.replacingOccurrences(of: "\"", with: "\\\"")
            try? "user = \"\(username):\(escaped)\"".write(toFile: configFile, atomically: true, encoding: .utf8)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configFile)
            defer { try? FileManager.default.removeItem(atPath: configFile) }
            args += ["--config", configFile]
            return send(args, path, body)
        }
        return send(args, path, body)
    }

    private static func send(_ args: [String], _ path: String, _ body: [String: Any]?) -> [String: Any]? {
        var args = args
        if let body, let data = try? JSONSerialization.data(withJSONObject: body) {
            args += ["-H", "Content-Type: application/json",
                     "-d", String(data: data, encoding: .utf8) ?? "{}"]
        }
        args.append(base + path)
        let result = SunshineService.run("/usr/bin/curl", args)
        guard result.ok, let data = result.stdout.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return json
    }
}
