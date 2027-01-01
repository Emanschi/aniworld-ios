import SwiftUI

/// Login for the user's own online storage. It is only saved after a successful test.
struct WebDavSetupView: View {
    @Environment(LibrarySyncService.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var user = ""
    @State private var password = ""
    @State private var folder = "AniWorld"
    @State private var isConnecting = false
    @State private var error: String?

    private var isReady: Bool {
        !address.trimmingCharacters(in: .whitespaces).isEmpty && !user.trimmingCharacters(in: .whitespaces).isEmpty
            && !password.isEmpty && !isConnecting
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    field("Adresse", prompt: "cloud.beispiel.de", text: $address).keyboardType(.URL)
                    field("Benutzername", prompt: "Benutzername", text: $user).keyboardType(.emailAddress)
                    labeled("App-Passwort") {
                        SecureField("App-Passwort", text: $password).multilineTextAlignment(.trailing)
                    }
                    field("Ordner", prompt: "AniWorld", text: $folder)
                } footer: {
                    Text("Bei Nextcloud reicht die Adresse, die du auch im Browser öffnest. Lege dort unter Einstellungen → Sicherheit ein eigenes App-Passwort an, statt dein normales zu verwenden. Auf jedem Gerät trägst du denselben Ordner ein.")
                }
                Section {
                    Button(action: connect) {
                        HStack {
                            Text("Verbinden")
                            if isConnecting { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(!isReady)
                    if let error {
                        Text(error).font(.footnote).foregroundStyle(Color.red)
                    }
                } footer: {
                    Text("Das Passwort liegt nur im Schlüsselbund dieses Geräts und geht nur an deinen Speicher.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle("Online-Speicher")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }.disabled(isConnecting)
                }
            }
        }
        .interactiveDismissDisabled(isConnecting)
        .preferredColorScheme(.dark)
    }

    private func field(_ title: String, prompt: String, text: Binding<String>) -> some View {
        labeled(title) {
            TextField(prompt, text: text)
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        }
    }

    private func labeled<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            Text(title)
            Spacer(minLength: 8)
            content()
        }
    }

    private func connect() {
        isConnecting = true
        error = nil
        let account = WebDavAccount(url: address.trimmingCharacters(in: .whitespaces),
                                    user: user.trimmingCharacters(in: .whitespaces),
                                    password: password, folder: folder.trimmingCharacters(in: .whitespaces))
        Task {
            error = await sync.connect(webDav: account)
            isConnecting = false
            if error == nil { dismiss() }
        }
    }
}

#Preview("WebDAV") {
    WebDavSetupView().previewEnvironment()
}
