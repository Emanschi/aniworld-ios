import SwiftUI

/// Side panel to define or correct intro times while the video keeps playing.
struct PlayerIntroEditorPanel: View {
    let vm: PlayerViewModel
    let onClose: () -> Void

    @State private var introStart: Double?
    @State private var introEnd: Double?
    @State private var wholeSeason = true
    @State private var loaded = false
    @State private var lengthSeconds = 85
    @State private var lengthForSeries = true
    /// Video position at the first tap of the measurement, nil while nothing is measured.
    @State private var measureStart: Double?
    @State private var measureNote: String?

    private var duration: Double { vm.duration }

    private var introTouched: Bool { introStart != nil || introEnd != nil }

    /// Returns a German error text, or nil when the input can be saved.
    private var validationError: String? {
        guard let s = introStart, let e = introEnd else { return "Anfang und Ende werden benötigt." }
        if e <= s { return "Das Ende muss nach dem Anfang liegen." }
        if duration > 0 && e > duration { return "Das Ende liegt hinter der Folgenlänge." }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            PlayerPanelHeader(title: "Intro bearbeiten",
                              subtitle: "\(vm.series.title) · \(vm.episode.code)",
                              onClose: onClose)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !vm.hasKnownIntro && vm.customSkip == nil {
                        Text("Für diese Folge ist noch kein Intro hinterlegt. Spiele bis zum Intro-Anfang und übernimm die Position.")
                            .font(.system(.footnote, design: .rounded))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    PlayerTimeAdjustRow(title: "Intro-Anfang", value: $introStart, vm: vm)
                    PlayerTimeAdjustRow(title: "Intro-Ende", value: $introEnd, vm: vm)

                    Text("GELTUNGSBEREICH")
                        .font(.system(.caption, design: .rounded).weight(.bold))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.top, 4)
                    Picker("Geltungsbereich", selection: $wholeSeason) {
                        Text("Ganze Staffel").tag(true)
                        Text("Nur diese Folge").tag(false)
                    }
                    .pickerStyle(.segmented)

                    if let error = validationError, introTouched {
                        Text(error)
                            .font(.system(.footnote, design: .rounded))
                            .foregroundStyle(Color.red)
                    }

                    Button {
                        save()
                    } label: {
                        Text("Speichern")
                            .font(.system(.body, design: .rounded).weight(.bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Theme.accent.opacity(validationError == nil ? 1 : 0.35))
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(validationError != nil)

                    if vm.customSkip != nil {
                        Button {
                            vm.deleteCustomSkip()
                            onClose()
                        } label: {
                            Text("Löschen")
                                .font(.system(.body, design: .rounded).weight(.bold))
                                .foregroundStyle(Color.red)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(Theme.surfaceHigh.opacity(0.6))
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressableStyle())
                    }

                    Text("ODER NUR DIE INTRO-DAUER")
                        .font(.system(.caption, design: .rounded).weight(.bold))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.top, 8)
                    lengthCard
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 20)
            }
        }
        .onAppear { loadInitialValues() }
        .onChange(of: vm.episode.id) { _, _ in
            measureStart = nil
            measureNote = nil
        }
    }

    /// For series whose intro starts at a different time in every episode: only the length is fixed.
    private var lengthCard: some View {
        let own = vm.ownIntroLength
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Intro-Dauer")
                    .font(.system(.subheadline, design: .rounded).weight(.bold))
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
                Text("\(lengthSeconds) s")
                    .font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                    .foregroundStyle(own == nil ? Theme.textTertiary : Theme.accent)
            }
            Text(own == nil
                 ? "Ohne genaue Zeiten springt „Intro überspringen“ um diese Dauer weiter. Standard sind \(IntroLength.standard) Sekunden."
                 : (own?.episode == nil ? "Gilt für die ganze Serie." : "Gilt nur für diese Folge."))
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            measureButton
            if let measureNote {
                Text(measureNote)
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) {
                lengthStep("−10", -10)
                lengthStep("−1", -1)
                Spacer(minLength: 0)
                lengthStep("+1", 1)
                lengthStep("+10", 10)
            }
            Picker("Dauer gilt für", selection: $lengthForSeries) {
                Text("Ganze Serie").tag(true)
                Text("Nur diese Folge").tag(false)
            }
            .pickerStyle(.segmented)
            HStack(spacing: 10) {
                Button("Dauer speichern") {
                    vm.saveIntroLength(lengthSeconds, wholeSeries: lengthForSeries)
                    measureNote = nil
                    Haptics.success()
                }
                .tint(Theme.accent)
                Spacer(minLength: 0)
                if own != nil {
                    Button("Zurücksetzen", role: .destructive) {
                        vm.removeIntroLength()
                        lengthSeconds = vm.introSkipSeconds
                    }
                }
            }
            .font(.system(.subheadline, design: .rounded).weight(.bold))
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.surfaceHigh.opacity(0.6))
        )
    }

    /// Two taps while the video plays: start and end of the intro. Uses the video position, so pausing or
    /// seeking in between is fine.
    private var measureButton: some View {
        HStack(spacing: 8) {
            Button {
                measure()
            } label: {
                Label(measureStart.map { "Intro-Ende (\(max(Int((vm.position - $0).rounded()), 0)) s)" } ?? "Intro-Start",
                      systemImage: measureStart == nil ? "stopwatch" : "stop.fill")
                    .font(.system(.subheadline, design: .rounded).weight(.bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(Capsule().fill(measureStart == nil ? Theme.accent.opacity(0.8) : Color.red.opacity(0.8)))
                    .contentShape(Capsule())
            }
            .buttonStyle(PressableStyle())
            .accessibilityHint("Misst die Intro-Dauer")
            if measureStart != nil {
                Button("Abbrechen") {
                    measureStart = nil
                    measureNote = nil
                }
                .font(.system(.footnote, design: .rounded).weight(.bold))
                .tint(Theme.textSecondary)
            }
        }
    }

    private func measure() {
        guard let start = measureStart else {
            measureStart = vm.position
            measureNote = "Messung läuft. Tippe noch einmal, sobald das Intro vorbei ist."
            return
        }
        measureStart = nil
        guard let seconds = IntroLength.measured(from: start, to: vm.position) else {
            measureNote = "Das passt nicht: Ein Intro dauert \(IntroLength.range.lowerBound) bis \(IntroLength.range.upperBound) Sekunden. Miss noch einmal."
            return
        }
        lengthSeconds = seconds
        measureNote = "\(seconds) Sekunden gemessen. Passt es, tippe auf „Dauer speichern“."
        Haptics.success()
    }

    private func lengthStep(_ label: String, _ delta: Int) -> some View {
        Button {
            lengthSeconds = min(max(lengthSeconds + delta, IntroLength.range.lowerBound), IntroLength.range.upperBound)
        } label: {
            Text(label)
                .font(.system(.caption, design: .rounded).weight(.bold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 44)
                .padding(.vertical, 9)
                .background(Capsule().fill(Color.white.opacity(0.12)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Intro-Dauer \(delta) Sekunden")
    }

    private func loadInitialValues() {
        guard !loaded else { return }
        loaded = true
        lengthSeconds = vm.introSkipSeconds
        lengthForSeries = vm.ownIntroLength?.episode == nil
        let d = vm.editorDefaults
        introStart = d.introStart
        introEnd = d.introEnd
        if let existing = vm.customSkip {
            wholeSeason = existing.episode == nil
        } else {
            wholeSeason = true
        }
    }

    private func save() {
        guard validationError == nil else { return }
        vm.saveCustomSkip(
            wholeSeason: wholeSeason,
            introStart: introStart,
            introEnd: introEnd
        )
        onClose()
    }
}

/// One time value (mm:ss) with "Aktuelle Position" and ±1 s / ±5 s buttons.
struct PlayerTimeAdjustRow: View {
    let title: String
    @Binding var value: Double?
    let vm: PlayerViewModel

    private func clampedValue(_ seconds: Double) -> Double {
        var t = max(seconds, 0)
        if vm.duration > 0 { t = min(t, vm.duration) }
        return (t * 10).rounded() / 10
    }

    private func shift(_ delta: Double) {
        let base = value ?? vm.position
        value = clampedValue(base + delta)
    }

    private var valueText: String {
        guard let value else { return "–:––" }
        return PlayerFormat.time(value)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.system(.subheadline, design: .rounded).weight(.bold))
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
                Text(valueText)
                    .font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                    .foregroundStyle(value == nil ? Theme.textTertiary : Theme.accent)
            }
            HStack(spacing: 6) {
                stepButton("−5", -5)
                stepButton("−1", -1)
                Button {
                    value = clampedValue(vm.position)
                } label: {
                    Text("Aktuelle Position")
                        .font(.system(.caption, design: .rounded).weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(Theme.accent.opacity(0.8)))
                        .contentShape(Capsule())
                }
                .buttonStyle(PressableStyle())
                stepButton("+1", 1)
                stepButton("+5", 5)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.surfaceHigh.opacity(0.6))
        )
    }

    private func stepButton(_ label: String, _ delta: Double) -> some View {
        Button {
            shift(delta)
        } label: {
            Text(label)
                .font(.system(.caption, design: .rounded).weight(.bold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 34)
                .padding(.vertical, 9)
                .background(Capsule().fill(Color.white.opacity(0.12)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("\(Int(delta)) Sekunden")
    }
}
