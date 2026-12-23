import SwiftUI
import UIKit
import AniworldKit

/// "Fehler melden": shows the whole report. Nothing leaves the device until the user sends it themself.
struct ErrorReportView: View {
    @Environment(NetworkStatus.self) private var network
    @Environment(\.openURL) private var openURL
    @State private var report: ErrorReport?
    @State private var copied = false
    @State private var confirmClear = false

    var body: some View {
        Form {
            Section {
                Button {
                    if let report { openURL(report.issueURL) }
                } label: {
                    Label("Auf GitHub melden", systemImage: "paperplane")
                }
                Button {
                    UIPasteboard.general.string = report?.text
                    copied = true
                } label: {
                    Label(copied ? "Kopiert" : "Bericht kopieren", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
            } footer: {
                Text("GitHub öffnet sich mit dem Bericht im Textfeld. Schreib kurz dazu, was passiert ist, und schicke ihn ab. Dafür brauchst du ein GitHub-Konto, und die Meldung ist öffentlich. Bleibt das Textfeld leer, kopiere den Bericht hier und füge ihn dort ein.")
            }
            Section {
                Text(report?.text ?? "")
                    .font(.caption.monospaced())
                    .foregroundStyle(Theme.textSecondary)
                    .textSelection(.enabled)
            } header: {
                Text("Das steht im Bericht")
            } footer: {
                Text("Die App merkt sich die letzten Schritte und Fehler bis zu 7 Tage, nur auf diesem Gerät. Serien, Suchbegriffe, Konto und IP-Adresse sind nicht dabei. Von selbst sendet sie nichts.")
            }
            Section {
                Button("Aufzeichnung löschen", role: .destructive) { confirmClear = true }
                    .confirmationDialog("Aufzeichnung löschen?", isPresented: $confirmClear, titleVisibility: .visible) {
                        Button("Löschen", role: .destructive) {
                            EventLog.shared.clear()
                            refresh()
                        }
                        Button("Abbrechen", role: .cancel) {}
                    }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle("Fehler melden")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { refresh() }
    }

    private func refresh() {
        let device = UIDevice.current
        let connection = !network.isOnline ? "offline" : network.usesMobileData ? "mobile Daten" : "WLAN"
        report = ErrorReport(events: EventLog.shared.events, environment: [
            "App \(AppVersion.version)",
            "\(device.systemName) \(device.systemVersion), \(device.userInterfaceIdiom == .pad ? "iPad" : "iPhone"), \(connection)",
        ])
        copied = false
    }
}

/// The report as a sheet, for the button next to an error.
struct ErrorReportSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ErrorReportView()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Schließen") { dismiss() }
                    }
                }
        }
        .preferredColorScheme(.dark)
    }
}

/// Small "Fehler melden" below an error message.
struct ReportErrorButton: View {
    @State private var showReport = false

    var body: some View {
        Button { showReport = true } label: {
            Label("Fehler melden", systemImage: "ladybug")
                .font(.footnote.weight(.semibold))
        }
        .tint(Theme.textSecondary)
        .sheet(isPresented: $showReport) { ErrorReportSheet() }
    }
}

#Preview("Fehler melden") {
    NavigationStack { ErrorReportView() }.previewEnvironment()
}
