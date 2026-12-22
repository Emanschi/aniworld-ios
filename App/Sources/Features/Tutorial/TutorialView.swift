import SwiftUI

/// Hands-on introduction with a made-up series. Nothing here touches the library, the downloads or the network.
struct TutorialView: View {
    let onClose: () -> Void
    // Fixed at the start: closing marks everything as done while the view is still sliding away.
    @State private var steps: [TutorialStep]
    @State private var isFirstTime: Bool

    init(steps: [TutorialStep], isFirstTime: Bool, onClose: @escaping () -> Void) {
        _steps = State(initialValue: steps)
        _isFirstTime = State(initialValue: isFirstTime)
        self.onClose = onClose
    }

    private enum Phase: Equatable {
        case welcome, step(Int), end
    }

    @State private var phase: Phase = .welcome
    @State private var practice = TutorialPractice()

    var body: some View {
        ZStack {
            switch phase {
            case .welcome: welcome
            case .step(let index): exercise(index)
            case .end: end
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppBackground())
        .overlay(alignment: .topTrailing) {
            if phase != .end {
                Button("Überspringen", action: onClose)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, Theme.screenPadding)
                    .frame(minHeight: 44)
            }
        }
        .accessibilityAddTraits(.isModal)
    }

    // MARK: Start and end

    private var welcome: some View {
        page(icon: isFirstTime ? "hand.wave.fill" : "sparkles",
             title: isFirstTime ? "Willkommen bei AniWorld" : "Neu in AniWorld",
             text: isFirstTime
                ? "Probiere die wichtigsten Funktionen kurz an einer erfundenen Serie aus. Es dauert etwa eine Minute, und nichts davon landet in deinen Daten."
                : "Probiere die neuen Funktionen kurz an einer erfundenen Serie aus.",
             button: "Los geht’s") {
            go(to: steps.isEmpty ? .end : .step(0))
        } content: {
            EmptyView()
        }
    }

    private var end: some View {
        page(icon: "checkmark.seal.fill", title: "Geschafft!",
             text: isFirstTime ? "So findest du dich zurecht:" : "Viel Spaß damit!", button: "Zur App", action: onClose) {
            if isFirstTime {
                VStack(alignment: .leading, spacing: 14) {
                    hint("house.fill", "Start", "Weiterschauen, Downloads und Neues")
                    hint("magnifyingglass", "Suche", "Nach Titel, Genre oder A–Z")
                    hint("heart.fill", "Favoriten", "Mit Markierung bei neuen Folgen")
                    hint("gearshape.fill", "Einstellungen", "Sprache, Synchronisierung und dieses Tutorial")
                }
                .padding(16)
                .frame(maxWidth: 440, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.surface))
            }
        }
    }

    private func page<Content: View>(icon: String, title: String, text: String, button: String,
                                     action: @escaping () -> Void,
                                     @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 18) {
                    Image(systemName: icon)
                        .font(.system(size: 54, weight: .bold))
                        .foregroundStyle(Theme.accentGradient)
                    Text(title)
                        .font(AppFont.display(30))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    Text(text)
                        .font(.body)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                    content()
                }
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Theme.screenPadding)
                .padding(.top, 72)
                .padding(.bottom, 20)
            }
            Button(action: action) {
                Text(button).frame(maxWidth: 440)
            }
            .buttonStyle(AccentButtonStyle())
            .padding(.horizontal, Theme.screenPadding)
            .padding(.vertical, 16)
        }
    }

    private func hint(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(.headline, design: .rounded)).foregroundStyle(.white)
                Text(text).font(.footnote).foregroundStyle(Theme.textSecondary)
            }
        }
    }

    // MARK: Exercises

    private func exercise(_ index: Int) -> some View {
        let step = steps[index]
        return GeometryReader { geo in
            if geo.size.width > geo.size.height {
                HStack(spacing: 0) {
                    stage(step)
                    coach(step, index: index)
                        .frame(width: min(geo.size.width * 0.42, 380))
                        .padding(.top, 44)
                }
            } else {
                VStack(spacing: 0) {
                    stage(step)
                    coach(step, index: index)
                }
            }
        }
    }

    private func stage(_ step: TutorialStep) -> some View {
        ScrollView {
            Group {
                // After "Abspielen" the player opens right away, like in the real app.
                if step.isInPlayer || (step == .play && practice.isDone(.play)) {
                    TutorialPlayerPage(practice: practice, step: step)
                } else {
                    TutorialSeriesPage(practice: practice, step: step)
                }
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Theme.screenPadding)
            .padding(.top, 52)
            .padding(.bottom, 20)
        }
    }

    private func coach(_ step: TutorialStep, index: Int) -> some View {
        let done = practice.isDone(step)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                ForEach(steps.indices, id: \.self) { i in
                    Capsule()
                        .fill(i <= index ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Color.white.opacity(0.18)))
                        .frame(height: 4)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Schritt \(index + 1) von \(steps.count)")
            HStack(spacing: 8) {
                if done {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success)
                }
                Text(step.title)
                    .font(AppFont.sectionTitle)
                    .foregroundStyle(.white)
            }
            Text(done ? step.doneText : step.task)
                .font(.subheadline)
                .foregroundStyle(done ? Theme.textSecondary : .white)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                go(to: index + 1 < steps.count ? .step(index + 1) : .end)
            } label: {
                Text("Weiter").frame(maxWidth: .infinity)
            }
            .buttonStyle(AccentButtonStyle())
            .disabled(!done)
            .opacity(done ? 1 : 0.35)
            .padding(.top, 4)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.surfaceHigh))
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }

    private func go(to next: Phase) {
        withAnimation(.easeInOut(duration: 0.25)) { phase = next }
    }
}

// MARK: Texts

private extension TutorialStep {
    var title: String {
        switch self {
        case .favorite: "Favoriten"
        case .download: "Offline schauen"
        case .refill: "Automatisch nachladen"
        case .play: "Folge starten"
        case .intro: "Kein Intro mehr"
        }
    }

    /// What to do; the control in question glows.
    var task: String {
        switch self {
        case .favorite: "Tippe auf das Herz, um dir die Serie zu merken."
        case .download: "Tippe bei Folge 1 auf den Pfeil, um sie herunterzuladen."
        case .refill: "Schalte das Nachladen ein. Du findest es sonst im Menü der Serie, oder die App fragt dich beim Laden einer Staffel."
        case .play: "Tippe auf „Abspielen“."
        case .intro: "Das Intro läuft gerade. Tippe auf den weißen Knopf im Bild."
        }
    }

    var doneText: String {
        switch self {
        case .favorite: "Die Serie steht jetzt in deinen Favoriten. Kommt eine neue Folge heraus, siehst du es am Cover."
        case .download: "Der grüne Pfeil heißt: Die Folge läuft auch ohne Internet."
        case .refill: "Jetzt liegen immer die nächsten Folgen bereit. Gesehene werden gelöscht, neue im WLAN geladen."
        case .play: "Beim nächsten Mal geht es unter „Weiterschauen“ genau dort weiter, wo du aufgehört hast."
        case .intro: "Passt der Sprung bei einer Serie nicht? Im Player legst du unter „Optionen“ eigene Zeiten fest."
        }
    }
}

// MARK: Practice state

/// What was tapped in the practice series. Lives only as long as the tutorial.
@MainActor
@Observable
final class TutorialPractice {
    var isFavorite = false
    /// Progress of the practice download, nil = not started.
    var download: Double?
    var refill = false
    var playing = false
    var introSkipped = false

    func isDone(_ step: TutorialStep) -> Bool {
        switch step {
        case .favorite: isFavorite
        case .download: (download ?? 0) >= 1
        case .refill: refill
        case .play: playing
        case .intro: introSkipped
        }
    }

    func startDownload() {
        guard download == nil else { return }
        download = 0
        Task {
            for part in 1...10 {
                try? await Task.sleep(for: .milliseconds(120))
                download = Double(part) / 10
            }
            Haptics.success()
        }
    }
}

// MARK: Practice series page

private struct TutorialSeriesPage: View {
    @Bindable var practice: TutorialPractice
    let step: TutorialStep

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .bottom, spacing: 16) {
                TutorialCover()
                    .frame(width: 96, height: 144)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Sternenreise")
                        .font(AppFont.display(24))
                        .foregroundStyle(.white)
                    Text("Übungsserie, gibt es nicht wirklich")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            HStack(spacing: 12) {
                Button {
                    practice.playing = true
                    Haptics.impact()
                } label: {
                    Label("Abspielen · S01E01", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(AccentButtonStyle())
                .tutorialTarget(step == .play, radius: 26)
                Button {
                    practice.isFavorite = true
                    Haptics.impact()
                } label: {
                    Image(systemName: practice.isFavorite ? "heart.fill" : "heart")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(practice.isFavorite ? Theme.accentPink : .white)
                        .frame(width: 50, height: 50)
                        .background(Circle().fill(Theme.surfaceHigh))
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("Zu Favoriten hinzufügen")
                .tutorialTarget(step == .favorite && !practice.isFavorite, radius: 25, enabled: step == .favorite)
            }
            if step == .refill {
                Toggle(isOn: $practice.refill) {
                    Label("Automatisch nachladen", systemImage: "arrow.triangle.2.circlepath")
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(.white)
                }
                .tint(Theme.accent)
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface))
                .tutorialTarget(!practice.refill, radius: 14, enabled: true)
            }
            VStack(spacing: 10) {
                episode(1, "Der Aufbruch")
                episode(2, "Ein fremder Mond")
                episode(3, "Der Weg nach Hause")
            }
        }
    }

    private func episode(_ number: Int, _ title: String) -> some View {
        HStack(spacing: 14) {
            Text("\(number)")
                .font(.system(.callout, design: .rounded).weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(Circle().fill(Theme.surfaceHigh))
            Text(title)
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
            DownloadButton(state: state(number)) { practice.startDownload() }
                .tutorialTarget(number == 1 && step == .download && practice.download == nil, radius: 19,
                                enabled: number == 1 && step == .download)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface))
    }

    private func state(_ number: Int) -> DownloadState {
        if number == 1, let progress = practice.download {
            return progress >= 1 ? .downloaded : .downloading(progress)
        }
        return number > 1 && practice.refill ? .downloaded : .none
    }
}

/// Drawn cover, no picture of a real series.
private struct TutorialCover: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(LinearGradient(colors: [Color(red: 0.13, green: 0.12, blue: 0.38), Theme.accent, Theme.accentPink],
                                 startPoint: .top, endPoint: .bottom))
            .overlay {
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: 38, weight: .bold))
                    .foregroundStyle(.white.opacity(0.9))
            }
            .cardShadow()
            .accessibilityHidden(true)
    }
}

// MARK: Practice player

private struct TutorialPlayerPage: View {
    let practice: TutorialPractice
    let step: TutorialStep

    var body: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(LinearGradient(colors: [.black, Color(red: 0.10, green: 0.08, blue: 0.30)],
                                 startPoint: .top, endPoint: .bottom))
            .aspectRatio(16.0 / 10.0, contentMode: .fit)
            .overlay {
                Image(systemName: practice.introSkipped ? "globe.europe.africa.fill" : "moon.stars.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(Theme.accentGradient)
            }
            .overlay(alignment: .topLeading) {
                Text("Sternenreise · S01E01")
                    .font(.system(.caption, design: .rounded).weight(.bold))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(14)
            }
            .overlay(alignment: .bottom) {
                VStack(alignment: .trailing, spacing: 12) {
                    if step == .intro && !practice.introSkipped {
                        Button {
                            withAnimation(.easeInOut(duration: 0.3)) { practice.introSkipped = true }
                            Haptics.impact()
                        } label: {
                            Label("Intro überspringen", systemImage: "forward.fill")
                                .font(.system(.subheadline, design: .rounded).weight(.bold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(Capsule().fill(.white))
                        }
                        .buttonStyle(PressableStyle())
                        .tutorialTarget(true, radius: 20)
                    }
                    ProgressBar(value: practice.introSkipped ? 0.12 : 0.03, height: 4)
                }
                .padding(14)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.12))
            }
    }
}

// MARK: Highlight

private struct TutorialTarget: ViewModifier {
    let active: Bool
    let radius: CGFloat
    let enabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    func body(content: Content) -> some View {
        content
            // Only the control of the current exercise reacts.
            .allowsHitTesting(enabled)
            .overlay {
                if active {
                    RoundedRectangle(cornerRadius: radius + 4, style: .continuous)
                        .strokeBorder(Color.white, lineWidth: 3)
                        .padding(-5)
                        .opacity(pulse ? 0.35 : 1)
                        .allowsHitTesting(false)
                        .onAppear {
                            guard !reduceMotion else { return }
                            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { pulse = true }
                        }
                }
            }
    }
}

private extension View {
    func tutorialTarget(_ active: Bool, radius: CGFloat, enabled: Bool? = nil) -> some View {
        modifier(TutorialTarget(active: active, radius: radius, enabled: enabled ?? active))
    }
}

#Preview("Tutorial") {
    TutorialView(steps: TutorialStep.allCases, isFirstTime: true) {}
        .preferredColorScheme(.dark)
}
