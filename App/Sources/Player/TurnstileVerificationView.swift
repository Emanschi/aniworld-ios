import SwiftUI
import WebKit
import AniworldKit

/// Parameters passed to the visible Turnstile / Cloudflare verification sheet.
struct VerificationRequest: Identifiable, Equatable {
    let id = UUID()
    let episodeURL: URL
    let preferredHoster: String?
    let preferredLanguage: StreamLanguage?
}

/// Outcome returned when the user completes verification or taps "Fertig".
struct VerificationResult: Equatable {
    let embedURL: URL?
    let hoster: String?
    let language: StreamLanguage?
}

/// Shared host allow-list for AniWorld pages and verification widgets inside `WKWebView`.
enum TurnstileHostPolicy {
    static func isSiteOrChallengeHost(_ host: String) -> Bool {
        let allowedSuffixes = [
            "aniworld.to",
            "cloudflare.com",
            "cloudflareinsights.com",
            "hcaptcha.com",
            "altcha.org",
            "google.com",
            "gstatic.com",
            "googleapis.com",
            "jsdelivr.net"
        ]
        return allowedSuffixes.contains { host == $0 || host.hasSuffix(".\($0)") }
    }
}

/// Synchronizes aniworld.to / Cloudflare cookies from `HTTPCookieStorage.shared` into `WKHTTPCookieStore`.
@MainActor
enum VerificationCookieSync {
    static func syncFromSharedStorage(to store: WKHTTPCookieStore) async {
        let cookies = (HTTPCookieStorage.shared.cookies ?? []).filter {
            AniworldAuthStore.isSiteOrChallengeDomain($0.domain)
        }
        for cookie in cookies {
            await store.setCookie(cookie)
        }
    }
}

/// Presents the real aniworld.to episode page in a visible `WKWebView` so the user can
/// complete the Turnstile / Altcha verification themselves. As soon as the redirect frame
/// forwards to a supported hoster embed, cookies are synced and playback resumes natively.
struct TurnstileVerificationSheet: View {
    let request: VerificationRequest
    let onComplete: (VerificationResult) -> Void
    let onCancel: () -> Void

    @Environment(AniworldAuthStore.self) private var auth
    @State private var isLoading = true
    @State private var reloadToken = 0
    @State private var showLogin = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                banner
                ZStack {
                    TurnstileWebView(
                        request: request,
                        reloadToken: reloadToken,
                        auth: auth,
                        onLoadingChange: { isLoading = $0 },
                        onFinished: { result in
                            onComplete(result)
                        }
                    )
                    if isLoading {
                        ProgressView("Lade Prüfung…")
                            .padding(16)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            .background(Color.black)
            .navigationTitle("Sicherheitsprüfung")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen", action: onCancel)
                }
                ToolbarItemGroup(placement: .confirmationAction) {
                    Button {
                        reloadToken += 1
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Seite neu laden")
                    Button("Fertig") {
                        Task {
                            await auth.syncAndCaptureLogin(from: WKWebsiteDataStore.default().httpCookieStore)
                            onComplete(VerificationResult(
                                embedURL: nil,
                                hoster: request.preferredHoster,
                                language: request.preferredLanguage
                            ))
                        }
                    }
                }
            }
            .sheet(isPresented: $showLogin) {
                AniworldLoginSheet {
                    onComplete(VerificationResult(
                        embedURL: nil,
                        hoster: request.preferredHoster,
                        language: request.preferredLanguage
                    ))
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var banner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "shield.lefthalf.filled")
                    .foregroundStyle(Theme.accent)
                Text("Bestätige kurz die Prüfung von aniworld.to und tippe auf „Weiter“ – die Wiedergabe startet danach automatisch.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !auth.isSignedIn {
                Button {
                    showLogin = true
                } label: {
                    Label("Tipp: Mit AniWorld-Konto anmelden (keine Prüfung mehr)", systemImage: "person.crop.circle.badge.checkmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Theme.surface)
    }
}

private struct TurnstileWebView: UIViewRepresentable {
    let request: VerificationRequest
    let reloadToken: Int
    let auth: AniworldAuthStore
    let onLoadingChange: (Bool) -> Void
    let onFinished: (VerificationResult) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(request: request, auth: auth, onLoadingChange: onLoadingChange, onFinished: onFinished)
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

        context.coordinator.start(in: webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if context.coordinator.lastReloadToken != reloadToken {
            context.coordinator.lastReloadToken = reloadToken
            context.coordinator.start(in: webView)
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let request: VerificationRequest
        let auth: AniworldAuthStore
        let onLoadingChange: (Bool) -> Void
        let onFinished: (VerificationResult) -> Void

        var lastReloadToken = 0
        private var hasFinished = false
        private var initialLoadDone = false
        private var activeHoster: String?
        private var activeLanguage: StreamLanguage?

        init(request: VerificationRequest, auth: AniworldAuthStore,
             onLoadingChange: @escaping (Bool) -> Void,
             onFinished: @escaping (VerificationResult) -> Void) {
            self.request = request
            self.auth = auth
            self.onLoadingChange = onLoadingChange
            self.onFinished = onFinished
            self.activeHoster = request.preferredHoster
            self.activeLanguage = request.preferredLanguage
        }

        func start(in webView: WKWebView) {
            hasFinished = false
            initialLoadDone = false
            onLoadingChange(true)
            let targetURL = request.episodeURL
            Task {
                await VerificationCookieSync.syncFromSharedStorage(
                    to: webView.configuration.websiteDataStore.httpCookieStore
                )
                guard !hasFinished else { return }
                webView.load(URLRequest(url: targetURL))
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if !initialLoadDone, webView.url?.path.hasPrefix("/anime/") == true {
                initialLoadDone = true
                onLoadingChange(false)
            }
            selectPreferredHosterIfNeeded(in: webView)
            Task {
                await auth.syncAndCaptureLogin(from: webView.configuration.websiteDataStore.httpCookieStore)
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if !initialLoadDone {
                initialLoadDone = true
                onLoadingChange(false)
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) {
            if !initialLoadDone {
                initialLoadDone = true
                onLoadingChange(false)
            }
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            // Suppress external popups inside the verification sheet.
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
                return
            }

            // Capture when aniworld's player iframe redirects to a video hoster embed.
            let isSubframe = navigationAction.targetFrame?.isMainFrame == false
            let fromAniworld = navigationAction.sourceFrame.securityOrigin.host.lowercased().hasSuffix("aniworld.to")
            if isSubframe && fromAniworld && Self.looksLikeHosterEmbed(url: url, host: host) {
                decisionHandler(.cancel)
                guard !hasFinished else { return }
                hasFinished = true
                let detectedHoster = Self.detectHoster(host: host, fallback: activeHoster)
                let detectedLanguage = activeLanguage
                Task {
                    await auth.syncAndCaptureLogin(from: webView.configuration.websiteDataStore.httpCookieStore)
                    onFinished(VerificationResult(
                        embedURL: url,
                        hoster: detectedHoster,
                        language: detectedLanguage
                    ))
                }
                return
            }

            decisionHandler(.cancel)
        }

        private func selectPreferredHosterIfNeeded(in webView: WKWebView) {
            let desiredTrack: String
            switch request.preferredLanguage {
            case .germanDub: desiredTrack = "de"
            case .germanSub: desiredTrack = "ja+de"
            case .englishSub: desiredTrack = "ja+en"
            case nil: desiredTrack = ""
            }
            let desiredHoster = (request.preferredHoster ?? "").lowercased()
            let js = """
            (() => {
              const boxes = Array.from(document.querySelectorAll('#episode-links .link-box[data-play-url]'));
              if (!boxes.length) return null;
              const desiredTrack = \(Self.jsString(desiredTrack));
              const desiredHoster = \(Self.jsString(desiredHoster));
              const supported = ['voe', 'vidmoly'];
              const matchesTrack = (b) => !desiredTrack || (b.dataset.trackKey || '').toLowerCase() === desiredTrack;
              const nameOf = (b) => (b.dataset.providerName || '').toLowerCase();
              const active = boxes.find(b => b.classList.contains('active'));
              if (active && matchesTrack(active) && supported.includes(nameOf(active))
                  && (!desiredHoster || nameOf(active) === desiredHoster)) {
                return { hoster: active.dataset.providerName || '', track: active.dataset.trackKey || '' };
              }
              const pick =
                (desiredHoster ? boxes.find(b => matchesTrack(b) && nameOf(b) === desiredHoster) : null)
                || boxes.find(b => matchesTrack(b) && supported.includes(nameOf(b)))
                || boxes.find(b => supported.includes(nameOf(b)))
                || boxes[0];
              if (pick && pick !== active) { pick.click(); }
              return pick ? { hoster: pick.dataset.providerName || '', track: pick.dataset.trackKey || '' } : null;
            })();
            """
            webView.evaluateJavaScript(js) { [weak self] value, _ in
                guard let self, let dict = value as? [String: String] else { return }
                if let hoster = dict["hoster"], !hoster.isEmpty { self.activeHoster = hoster }
                if let track = dict["track"], !track.isEmpty {
                    switch track.lowercased() {
                    case "de": self.activeLanguage = .germanDub
                    case "ja+de": self.activeLanguage = .germanSub
                    case "ja+en": self.activeLanguage = .englishSub
                    default: break
                    }
                }
            }
        }

        private static func jsString(_ value: String) -> String {
            let escaped = value
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "\n", with: "\\n")
            return "\"\(escaped)\""
        }

        private static func looksLikeHosterEmbed(url: URL, host: String) -> Bool {
            if host.contains("voe") || host.contains("vidmoly") { return true }
            let path = url.path.lowercased()
            return path.hasPrefix("/e/") || path.contains("/embed")
        }

        private static func detectHoster(host: String, fallback: String?) -> String? {
            if host.contains("vidmoly") { return "Vidmoly" }
            if host.contains("voe") { return "VOE" }
            if let fallback, !fallback.isEmpty { return fallback }
            return nil
        }
    }
}
