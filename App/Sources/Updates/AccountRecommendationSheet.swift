import SwiftUI

/// One-time tip shown after updating (or on first launch if not signed in): an optional
/// AniWorld account skips the security check that aniworld.to shows on some connections.
struct AccountRecommendationSheet: View {
    let onSignIn: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 20) {
                Spacer(minLength: 8)

                VStack(spacing: 12) {
                    Label("TIPP", systemImage: "lightbulb.fill")
                        .font(.system(.caption, design: .rounded).weight(.heavy))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Theme.accent))

                    Text("Mit AniWorld-Konto ohne Prüfung")
                        .font(AppFont.display(26))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                }

                VStack(alignment: .leading, spacing: 14) {
                    Text("aniworld.to zeigt bei manchen Verbindungen vor Streams und Downloads eine kurze Sicherheitsprüfung. Mit einem kostenlosen Konto entfällt sie.")
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(.white.opacity(0.92))
                        .fixedSize(horizontal: false, vertical: true)

                    bulletRow(
                        icon: "checkmark.circle.fill",
                        color: Theme.success,
                        text: "Läuft bei dir alles ohne Konto, musst du dich nicht anmelden."
                    )
                    bulletRow(
                        icon: "person.crop.circle.badge.checkmark",
                        color: Theme.accent,
                        text: "Kommt die Prüfung bei dir öfter, melde dich einmal an – hier oder später in den Einstellungen. Dein Login bleibt nur auf diesem Gerät."
                    )
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.surface))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.cardRadius)
                        .strokeBorder(Theme.accent.opacity(0.35), lineWidth: 1)
                )

                Spacer(minLength: 8)

                VStack(spacing: 10) {
                    Button(action: onSignIn) {
                        Label("Anmelden", systemImage: "person.crop.circle.badge.checkmark")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(AccentButtonStyle())

                    Button(action: onDismiss) {
                        Text("Nicht jetzt")
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(Theme.surfaceHigh))
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .padding(.horizontal, Theme.screenPadding)
            .padding(.vertical, 24)
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }

    private func bulletRow(icon: String, color: Color, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .font(.system(size: 16, weight: .semibold))
                .padding(.top, 2)
            Text(text)
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
