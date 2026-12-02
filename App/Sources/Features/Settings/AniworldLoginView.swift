import SwiftUI
import WebKit
import AniworldKit

/// In-app login sheet on `https://aniworld.to/login`. Once Laravel sets the `remember_token`
/// cookie, it is saved in `AniworldAuthStore` (Keychain + `HTTPCookieStorage.shared`) and
/// the sheet closes automatically.
struct AniworldLoginSheet: View {
    @Environment(AniworldAuthStore.self) private var auth
    @Environment(\.dismiss) private var dismiss

    var onSignedIn: (() -> Void)?

    @State private var isLoading = true
    @State private var reloadToken = 0
    @State private var showMissingCookieHint = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                banner
                ZStack {
                    AniworldLoginWebView(
                        reloadToken: reloadToken,
                        onLoadingChange: { isLoading = $0 },
                        onNavigationFinished: {
                            Task { await checkLoginCookies(closeIfMissing: false) }
                        }
                    )
                    if isLoading {
                        ProgressView("Lade Anmeldung…")
                            .padding(16)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            .background(Color.black)
            .navigationTitle("AniWorld-Konto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItemGroup(placement: .confirmationAction) {
                    Button {
                        reloadToken += 1
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Seite neu laden")
                    Button("Fertig") {
                        Task { await checkLoginCookies(closeIfMissing: true) }
                    }
                }
            }
            .alert("Anmeldung noch nicht abgeschlossen", isPresented: $showMissingCookieHint) {
                Button("Weiter anmelden", role: .cancel) {}
                Button("Schließen") { dismiss() }
            } message: {
                Text("Es wurde noch kein Login-Cookie gefunden. Melde dich zuerst auf der Seite an oder tippe auf „Schließen“.")
            }
        }
        .preferredColorScheme(.dark)
    }

    private var banner: some View {
        HStack(spacing: 10) {
            Image(systemName: "person.crop.circle.badge.checkmark")
                .foregroundStyle(Theme.accent)
            Text("Melde dich einmal bei aniworld.to an. Dein Login-Token bleibt lokal im Schlüsselbund und verhindert die Sicherheitsprüfung bei Streams und Downloads.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.9))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Theme.surface)
    }

    @MainActor
    private func checkLoginCookies(closeIfMissing: Bool) async {
        let captured = await auth.syncAndCaptureLogin(from: WKWebsiteDataStore.default().httpCookieStore)
        if captured {
            onSignedIn?()
            dismiss()
        } else if closeIfMissing {
            showMissingCookieHint = true
        }
    }
}

private struct AniworldLoginWebView: UIViewRepresentable {
    let reloadToken: Int
    let onLoadingChange: (Bool) -> Void
    let onNavigationFinished: () -> Void

    private static let loginURL = URL(string: "https://aniworld.to/login")!

    func makeCoordinator() -> Coordinator {
        Coordinator(onLoadingChange: onLoadingChange, onNavigationFinished: onNavigationFinished)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = AniworldClient.userAgent
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .black

        webView.load(URLRequest(url: Self.loginURL))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if context.coordinator.lastReloadToken != reloadToken {
            context.coordinator.lastReloadToken = reloadToken
            onLoadingChange(true)
            webView.load(URLRequest(url: Self.loginURL))
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let onLoadingChange: (Bool) -> Void
        let onNavigationFinished: () -> Void
        var lastReloadToken = 0

        init(onLoadingChange: @escaping (Bool) -> Void, onNavigationFinished: @escaping () -> Void) {
            self.onLoadingChange = onLoadingChange
            self.onNavigationFinished = onNavigationFinished
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            onLoadingChange(true)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            onLoadingChange(false)
            onNavigationFinished()
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            onLoadingChange(false)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) {
            onLoadingChange(false)
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            nil
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            let scheme = (url.scheme ?? "").lowercased()
            guard scheme == "http" || scheme == "https" else {
                decisionHandler(.allow)
                return
            }
            let host = (url.host ?? "").lowercased()
            if TurnstileHostPolicy.isSiteOrChallengeHost(host) {
                decisionHandler(.allow)
            } else {
                decisionHandler(.cancel)
            }
        }
    }
}
