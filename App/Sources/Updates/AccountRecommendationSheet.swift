import SwiftUI

/// Dedicated one-time popup shown after updating (or on first launch if not signed in)
/// to highlight the optional AniWorld account recommendation in case stream checks occur.
struct AccountRecommendationSheet: View {
    let onSignIn: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 20) {
                Spacer(minLength: 8)

                VStack(spacing: 12) {
                    Label("WICHTIGE ÄNDERUNG", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(.caption, design: .rounded).weight(.heavy))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.red))

                    Text("AniWorld-Konto empfohlen")
                        .font(AppFont.display(26))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                }

                VStack(alignment: .leading, spacing: 14) {
                    Text("aniworld.to verlangt nach dem Website-Update bei manchen Verbindungen eine Sicherheitsprüfung, bevor Streams oder Downloads starten.")
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(.white.opacity(0.92))
                        .fixedSize(horizontal: false, vertical: true)

                    bulletRow(
                        icon: "checkmark.circle.fill",
                        color: Theme.success,
                        text: "Funktioniert bei dir ohne Konto alles wie gewohnt, brauchst du dich solange nicht anzumelden."
                    )
                    bulletRow(
                        icon: "person.crop.circle.badge.checkmark",
                        color: Theme.accent,
                        text: "Kannst du nichts mehr schauen oder laden, melde dich einmal mit einem kostenlosen aniworld.to-Konto in den Einstellungen (oder direkt hier) an – dann laufen Streams und Downloads wieder ohne Prüfung."
                    )
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.surface))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.cardRadius)
                        .strokeBorder(Color.red.opacity(0.45), lineWidth: 1)
                )

                Spacer(minLength: 8)

                VStack(spacing: 10) {
                    Button(action: onSignIn) {
                        Label("Jetzt anmelden (optional)", systemImage: "person.crop.circle.badge.checkmark")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(AccentButtonStyle())

                    Button(action: onDismiss) {
                        Text("Verstanden")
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
