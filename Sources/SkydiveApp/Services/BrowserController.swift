import Foundation
import WebKit
import SkydiveCore

/// Owns the WKWebView the agent drives. Because the app owns this web view, the agent can read the
/// DOM and click elements with JavaScript — something it can never do inside Safari.
@MainActor
final class BrowserController: NSObject, ObservableObject, WKNavigationDelegate {
    @Published private(set) var currentURL: String = ""
    @Published private(set) var pageTitle: String = ""
    @Published private(set) var isLoading = false
    @Published private(set) var lastError: String?
    @Published private(set) var hasPage = false

    private final class LoadWaiter {
        var continuation: CheckedContinuation<Bool, Never>?
        func finish(_ value: Bool) {
            continuation?.resume(returning: value)
            continuation = nil
        }
    }

    private var waiter = LoadWaiter()

    lazy var webView: WKWebView = {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = false
        webView.customUserAgent = nil
        return webView
    }()

    override init() {
        super.init()
        _ = webView
    }

    func load(_ url: URL, timeout: TimeInterval = 25) async -> Bool {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            lastError = L10n.t("В браузере агента можно открывать только http(s) страницы.", "Only http(s) pages can be opened in the agent browser.")
            return false
        }
        isLoading = true
        lastError = nil
        let success = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            waiter.finish(false)
            waiter = LoadWaiter()
            waiter.continuation = continuation
            webView.load(URLRequest(url: url))
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
                guard let self, self.isLoading else { return }
                self.lastError = L10n.t("Истекло время загрузки \(url.host ?? url.absoluteString)", "Timed out loading \(url.host ?? url.absoluteString)")
                self.isLoading = false
                self.waiter.finish(false)
            }
        }
        if success {
            _ = await waitForReady()
        }
        currentURL = webView.url?.absoluteString ?? url.absoluteString
        pageTitle = webView.title ?? ""
        hasPage = success
        return success
    }

    func search(_ query: String, engine: AgentSettings.SearchEngine) async -> Bool {
        guard let url = engine.searchURL(query: query) else {
            lastError = L10n.t("Не удалось построить адрес поиска.", "Could not build a search URL.")
            return false
        }
        return await load(url)
    }

    func back() async -> Bool {
        guard webView.canGoBack else { return false }
        webView.goBack()
        _ = await waitForReady()
        currentURL = webView.url?.absoluteString ?? currentURL
        pageTitle = webView.title ?? pageTitle
        return true
    }

    func evaluate(_ script: String) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            webView.evaluateJavaScript(script) { result, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let string = result as? String {
                    continuation.resume(returning: string)
                } else if let result {
                    continuation.resume(returning: String(describing: result))
                } else {
                    continuation.resume(returning: "")
                }
            }
        }
    }

    func extract() async throws -> BrowserPageParser.Page {
        let json = try await evaluate(BrowserScript.extract())
        guard let page = BrowserPageParser.parse(json: json) else {
            throw ExecutorError.failed(L10n.t("Страница вернула нечитаемый снимок DOM.", "The page returned an unreadable DOM snapshot."))
        }
        currentURL = page.url
        pageTitle = page.title
        hasPage = true
        return page
    }

    func click(text: String) async throws -> (Bool, String) {
        let json = try await evaluate(BrowserScript.click(text: text))
        let result = BrowserActionResult.parse(json)
        if result.ok {
            _ = await waitForReady()
        }
        return result
    }

    func click(selector: String) async throws -> (Bool, String) {
        let json = try await evaluate(BrowserScript.clickSelector(selector))
        let result = BrowserActionResult.parse(json)
        if result.ok {
            _ = await waitForReady()
        }
        return result
    }

    func fill(selector: String, value: String) async throws -> (Bool, String) {
        let json = try await evaluate(BrowserScript.fillSelector(selector, value: value))
        return BrowserActionResult.parse(json)
    }

    func fill(field: String, value: String) async throws -> (Bool, String) {
        let json = try await evaluate(BrowserScript.fill(field: field, value: value))
        return BrowserActionResult.parse(json)
    }

    func scroll(direction: String) async throws -> (Bool, String) {
        let json = try await evaluate(BrowserScript.scroll(direction: direction))
        return BrowserActionResult.parse(json)
    }

    func reset() {
        webView.stopLoading()
        webView.loadHTMLString("", baseURL: nil)
        currentURL = ""
        pageTitle = ""
        hasPage = false
        lastError = nil
    }

    private func waitForReady(timeout: TimeInterval = 12) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let json = try? await evaluate(BrowserScript.pageReady()),
               let object = JSONObject(try? JSONSerialization.jsonObject(with: Data(json.utf8))),
               object.string("state") == "complete" {
                return true
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        return false
    }

    // MARK: - WKNavigationDelegate

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            self.isLoading = false
            self.lastError = nil
            self.currentURL = webView.url?.absoluteString ?? self.currentURL
            self.pageTitle = webView.title ?? ""
            self.hasPage = true
            self.waiter.finish(true)
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in
            self.isLoading = false
            self.lastError = error.localizedDescription
            self.waiter.finish(false)
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in
            self.isLoading = false
            self.lastError = error.localizedDescription
            self.waiter.finish(false)
        }
    }

    nonisolated func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let scheme = navigationAction.request.url?.scheme?.lowercased() ?? ""
        if scheme.isEmpty || ["http", "https", "about", "data", "blob"].contains(scheme) {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
        }
    }
}
