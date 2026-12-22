import SwiftUI

/// Large play/pause button with ±10 s buttons; a ring around play/pause turns while buffering.
struct PlayerCenterControls: View {
    let vm: PlayerViewModel
    /// Smaller spacing for the narrow player next to an open side panel.
    var compact = false
    /// Extra ±1 s buttons, to set intro and outro times exactly.
    var fineSteps = false
    let onActivity: () -> Void

    private var skipSize: CGFloat { compact ? 48 : 64 }
    private var playSize: CGFloat { compact ? 66 : 84 }

    var body: some View {
        HStack(spacing: compact ? (fineSteps ? 8 : 26) : 56) {
            if fineSteps { fineButton("−1", label: "1 Sekunde zurück", delta: -1) }
            skipButton(systemName: "gobackward.10", label: "10 Sekunden zurück", delta: -10)
            centerButton
            skipButton(systemName: "goforward.10", label: "10 Sekunden vor", delta: 10)
            if fineSteps { fineButton("+1", label: "1 Sekunde vor", delta: 1) }
        }
        .foregroundStyle(.white)
    }

    private func skipButton(systemName: String, label: String, delta: Double) -> some View {
        Button {
            vm.seek(by: delta)
            onActivity()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: compact ? 26 : 34, weight: .regular))
                .frame(width: skipSize, height: skipSize)
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
    }

    private func fineButton(_ text: String, label: String, delta: Double) -> some View {
        Button {
            vm.seek(by: delta)
            onActivity()
        } label: {
            Text(text)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
    }

    private var centerButton: some View {
        Button {
            vm.togglePlayPause()
            onActivity()
        } label: {
            Image(systemName: vm.isPaused ? "play.fill" : "pause.fill")
                .font(.system(size: compact ? 28 : 38, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
                .animation(.default, value: vm.isPaused)
                .frame(width: playSize, height: playSize)
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
                .overlay { if vm.isBuffering { PlayerSpinnerRing() } }
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(vm.isPaused ? "Abspielen" : "Pause")
        .accessibilityValue(vm.isBuffering ? "Lädt" : "")
    }
}

/// Turning arc around the play/pause button, so pausing stays possible while the stream loads.
struct PlayerSpinnerRing: View {
    @State private var turning = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.28)
            .stroke(Color.white, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
            .rotationEffect(.degrees(turning ? 360 : 0))
            .animation(.linear(duration: 0.9).repeatForever(autoreverses: false), value: turning)
            .onAppear { turning = true }
            .allowsHitTesting(false)
    }
}
