import AppKit
import WebKit

/// Native window wrapping Sunshine's web UI (https://localhost:47990).
/// Absorbs the self-signed-certificate friction: we trust the cert for
/// localhost only, so users never see the browser scare page.
final class SunshineWebWindowController: NSWindowController, WKNavigationDelegate {
    /// Test hook: receives one line describing the navigation outcome.
    var onNavigationResult: ((String) -> Void)?

    private var webView: WKWebView!

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 760),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false
        )
        window.title = "Sunshine 설정"
        window.center()
        super.init(window: window)

        webView = WKWebView(frame: window.contentView!.bounds)
        webView.autoresizingMask = [.width, .height]
        webView.navigationDelegate = self
        window.contentView?.addSubview(webView)
        webView.load(URLRequest(url: SunshineService.webUI))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func reload() { webView.load(URLRequest(url: SunshineService.webUI)) }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge,
                 completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        // Sunshine's cert is self-signed; accept it for localhost ONLY.
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust {
            if challenge.protectionSpace.host == "localhost",
               let trust = challenge.protectionSpace.serverTrust {
                completionHandler(.useCredential, URLCredential(trust: trust))
            } else {
                completionHandler(.performDefaultHandling, nil)
            }
            return
        }
        // Once an admin account exists, Sunshine gates the whole UI behind
        // HTTP Basic auth — unanswered, WKWebView just renders the raw 401
        // JSON. Answer with the stored password, or ask natively once.
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodHTTPBasic {
            if challenge.previousFailureCount == 0,
               let username = SunshineService.adminUsername(),
               let password = Keychain.password(account: username) {
                completionHandler(.useCredential,
                                  URLCredential(user: username, password: password, persistence: .forSession))
            } else {
                DispatchQueue.main.async { [weak self] in
                    self?.askCredentials(completionHandler: completionHandler)
                }
            }
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }

    /// Native Basic-auth prompt; a good password is kept in the Keychain
    /// so the window opens straight in from then on.
    private func askCredentials(completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard let username = SunshineService.adminUsername() else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        let alert = NSAlert()
        alert.messageText = "Sunshine 관리자 로그인"
        alert.informativeText = "관리자 계정 \(username)의 비밀번호를 입력하세요 (Keychain에 저장됩니다)."
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "로그인")
        alert.addButton(withTitle: "취소")
        if alert.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty {
            Keychain.setPassword(field.stringValue, account: username)
            completionHandler(.useCredential,
                              URLCredential(user: username, password: field.stringValue, persistence: .forSession))
        } else {
            completionHandler(.cancelAuthenticationChallenge, nil)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        onNavigationResult?("loaded: \(webView.url?.absoluteString ?? "?")")
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        onNavigationResult?("fail: \(error.localizedDescription)")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        onNavigationResult?("provisional-fail: \(error.localizedDescription)")
    }
}
