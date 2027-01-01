import SwiftUI

/// First-launch sheet that explains the sync and starts the folder picker or the WebDAV login.
struct SyncOnboardingView: View {
    @Environment(LibrarySyncService.self) private var sync
    @State private var showPicker = false
    @State private var showWebDav = false

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 14) {
                ScrollView { explanation }
                    .scrollBounceBehavior(.basedOnSize)
                Button {
                    showPicker = true
                } label: {
                    Text("iCloud Drive wählen").frame(maxWidth: .infinity)
                }
                .buttonStyle(AccentButtonStyle())

                Button {
                    showWebDav = true
                } label: {
                    Text("Online-Speicher (WebDAV)")
                        .font(.system(.headline, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(Theme.surfaceHigh))
                }
                .buttonStyle(PressableStyle())

                Button("Später") { sync.skipOnboarding() }
                    .font(.system(.body, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.bottom, 8)
            }
            .padding(.horizontal, Theme.screenPadding)
        }
        .sheet(isPresented: $showWebDav) { WebDavSetupView() }
        .sheet(isPresented: $showPicker) {
            FolderPicker(onPick: { url in
                showPicker = false
                sync.configure(pickedFolder: url)
            }, onCancel: {
                showPicker = false
            })
            .ignoresSafeArea()
        }
    }

    private var explanation: some View {
        VStack(spacing: 22) {
            Image(systemName: "icloud.and.arrow.up.fill")
                .font(.system(size: 64))
                .foregroundStyle(Theme.accentGradient)
            Text("Geräte synchronisieren")
                .font(AppFont.display(28))
                .multilineTextAlignment(.center)
            Text("Favoriten, Verlauf, Fortschritt und Einstellungen bleiben auf all deinen Geräten gleich. Die Daten liegen nur in deinem eigenen Speicher.")
                .font(.body)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)

            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "info.circle.fill").foregroundStyle(Theme.accent)
                Text("**iPhone und iPad:** Lege in iCloud Drive einen Ordner an (z. B. „AniWorld“), öffne ihn und tippe auf „Öffnen“. Auf weiteren Geräten wählst du denselben.\n\n**Auch Android:** Nimm einen Online-Speicher mit WebDAV, z. B. Nextcloud.")
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.surface))
        }
        .padding(.top, 36)
    }
}

#Preview("Sync-Onboarding") {
    SyncOnboardingView().previewEnvironment()
}
