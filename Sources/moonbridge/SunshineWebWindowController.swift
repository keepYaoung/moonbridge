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
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           challenge.protectionSpace.host == "localhost",
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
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
