import SwiftUI
import WebKit
import SkydiveCore

struct BrowserView: View {
    @EnvironmentObject private var environment: AppEnvironment

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                urlBar
                Divider().overlay(Palette.stroke)
                ZStack {
                    WebViewContainer(webView: environment.browser.webView)
                    if !environment.browser.hasPage {
                        emptyState
                    }
                }
            }
            .screenBackground()
            .navigationTitle(L10n.t("Браузер агента", "Agent browser"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        Task { _ = await environment.browser.back() }
                    } label: {
                        Image(systemName: "chevron.backward")
                    }
                    .disabled(!environment.browser.webView.canGoBack)
                    Button {
                        environment.browser.webView.reload()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(!environment.browser.hasPage)
                    Button {
                        environment.browser.reset()
                    } label: {
                        Image(systemName: "xmark.circle")
                    }
                }
            }
        }
    }

    private var urlBar: some View {
        HStack(spacing: 10) {
            Image(systemName: environment.browser.isLoading ? "arrow.triangle.2.circlepath" : "lock.fill")
                .font(.system(size: 11))
                .foregroundStyle(Palette.textTertiary)
            Text(environment.browser.currentURL.isEmpty ? L10n.t("Страница не открыта", "No page loaded") : environment.browser.currentURL)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            if let error = environment.browser.lastError {
                Pill(text: L10n.t("ошибка", "error"), color: Palette.danger)
                    .accessibilityLabel(error)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Palette.surface)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "globe")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Palette.accent)
            Text(L10n.t("Агент управляет этим браузером", "The agent drives this browser"))
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(Palette.textPrimary)
            Text(L10n.t("Здесь открываются страницы агента. Он читает DOM и нажимает элементы через JavaScript — поэтому веб-задачи работают без участия Safari.", "Pages the agent opens appear here. It reads the DOM and clicks elements with JavaScript, which is why web tasks work without touching Safari."))
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(Palette.textSecondary)
                .padding(.horizontal, 32)
        }
    }
}

struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
