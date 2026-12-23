import SwiftUI
import Observation
import AniworldKit

@MainActor
@Observable
final class HomeViewModel {
    var sections: [HomeSection] = []
    var phase: LoadPhase = .loading
    private var hasLoaded = false
    private var loadedAt = Date.distantPast

    func load(service: AniworldService, force: Bool = false) async {
        if hasLoaded && !force { return }
        if !hasLoaded { phase = .loading }
        do {
            let result = try await service.homeSections()
            sections = result
            phase = .loaded
            hasLoaded = true
            loadedAt = Date()
        } catch {
            if Task.isCancelled { return }
            EventLog.shared.add("Startseite fehlgeschlagen", error: error)
            if sections.isEmpty { phase = .failed(error) }
        }
    }

    /// Back after a long time in the background: the lists are old by then. After an error, try again right away.
    func refreshIfStale(service: AniworldService) async {
        if case .failed = phase {
            await load(service: service, force: true)
            return
        }
        guard hasLoaded, Date().timeIntervalSince(loadedAt) > 30 * 60 else { return }
        await load(service: service, force: true)
    }
}

struct HomeView: View {
    @Environment(\.aniworld) private var service
    @Environment(LibraryStore.self) private var library
    @Environment(PlaybackCoordinator.self) private var playback
    @Environment(WatchStatsStore.self) private var stats
    @Environment(DownloadManager.self) private var downloads
    @Environment(\.scenePhase) private var scenePhase
    @State private var vm = HomeViewModel()
    @State private var recapCandidate: StatsPeriod?
    @State private var recapPeriod: StatsPeriod?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 28) {
                    greeting
                    errorBanner
                    recapBanner
                    continueSection
                    downloadsCard
                    favoritesSection
                    remoteSections
                }
                .padding(.bottom, 32)
            }
            .background(AppBackground())
            .refreshable { await vm.load(service: service, force: true) }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: SeriesSummary.self) { series in
                SeriesDetailView(series: series)
            }
        }
        .task { await vm.load(service: service) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await vm.refreshIfStale(service: service) } }
        }
        .onAppear { recapCandidate = RecapPrompt.candidate(store: stats) }
        .fullScreenCover(item: $recapPeriod) { (period: StatsPeriod) in
            RecapStoryView(period: period, stats: stats.stats(for: period)) { recapPeriod = nil }
        }
    }

    // MARK: Monthly recap

    @ViewBuilder
    private var recapBanner: some View {
        if let period = recapCandidate {
            RecapBanner(period: period, onOpen: {
                RecapPrompt.markSeen(period)
                recapCandidate = nil
                recapPeriod = period
            }, onDismiss: {
                RecapPrompt.markSeen(period)
                withAnimation(.easeInOut(duration: 0.25)) { recapCandidate = nil }
            })
        }
    }

    // MARK: Greeting

    private var greeting: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(greetingText)
                    .font(AppFont.display(32))
                    .foregroundStyle(.white)
                Text("Was schauen wir heute?")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 0)
            NavigationLink(destination: ReleaseCalendarView()) {
                Image(systemName: "calendar")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Theme.surfaceHigh))
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Veröffentlichungskalender")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.screenPadding)
        .padding(.top, 12)
    }

    private var greetingText: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<11: return "Guten Morgen"
        case 11..<18: return "Hallo"
        case 18..<23: return "Guten Abend"
        default: return "Gute Nacht"
        }
    }

    // MARK: Library rows

    @ViewBuilder
    private var continueSection: some View {
        if library.history.isEmpty {
            emptyHistoryCard
        } else {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Weiterschauen")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 14) {
                        ForEach(library.history) { entry in
                            Button {
                                playback.resume(entry)
                            } label: {
                                ContinueCard(entry: entry, caughtUp: playback.caughtUp(entry))
                            }
                            .buttonStyle(PressableStyle())
                            .contextMenu { continueMenu(entry) }
                            .overlay(alignment: .topLeading) {
                                NavigationLink(value: entry.series) {
                                    Image(systemName: "info")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(.white)
                                        .frame(width: 30, height: 30)
                                        .background(Circle().fill(.ultraThinMaterial))
                                        .padding(10)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(PressableStyle())
                                .accessibilityLabel("Zur Serie \(entry.series.title)")
                            }
                        }
                    }
                    .padding(.horizontal, Theme.screenPadding)
                    .padding(.vertical, 4)
                }
            }
        }
    }

    @ViewBuilder
    private func continueMenu(_ entry: WatchEntry) -> some View {
        NavigationLink(value: entry.series) {
            Label("Zur Serie", systemImage: "rectangle.stack")
        }
        Button(role: .destructive) {
            library.removeFromHistory(entry.series.slug)
        } label: {
            Label("Aus Verlauf entfernen", systemImage: "trash")
        }
    }

    private var emptyHistoryCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "play.circle.fill")
                .font(.system(size: 34))
                .foregroundStyle(Theme.accentGradient)
            VStack(alignment: .leading, spacing: 3) {
                Text("Noch nichts angeschaut")
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(.white)
                Text("Starte eine Serie – hier findest du sie zum Weiterschauen wieder.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.surface)
        )
        .padding(.horizontal, Theme.screenPadding)
    }

    /// Way to the downloads, only when there are any.
    @ViewBuilder
    private var downloadsCard: some View {
        if !downloads.records.isEmpty || !downloads.jobs.isEmpty {
            NavigationLink(destination: DownloadsView()) {
                HStack(spacing: 14) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(Theme.accentGradient)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Downloads")
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(.white)
                        Text(downloadsText)
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.textTertiary)
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surface))
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .padding(.horizontal, Theme.screenPadding)
        }
    }

    private var downloadsText: String {
        let done = downloads.records.count
        var parts: [String] = []
        if done > 0 {
            parts.append(done == 1 ? "1 Folge" : "\(done) Folgen")
            parts.append(DownloadFormat.bytes(downloads.totalBytes))
        }
        let waiting = downloads.jobs.values.filter { $0.status != .failed }.count
        if waiting > 0 { parts.append("\(waiting) in Arbeit") }
        let failed = downloads.jobs.count - waiting
        if failed > 0 { parts.append("\(failed) fehlgeschlagen") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var favoritesSection: some View {
        if !library.favorites.isEmpty {
            PosterRow(title: "Deine Favoriten", items: library.favorites.map { $0.series })
        }
    }

    /// Why the rows of aniworld.to are missing. Compact, so saved things and downloads stay in view.
    @ViewBuilder
    private var errorBanner: some View {
        if case .failed(let error) = vm.phase {
            let info = ErrorInfo(error)
            VStack(alignment: .leading, spacing: 10) {
                Label(info.title, systemImage: info.icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Text(info.message)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                ErrorDetail(info: info)
                HStack(spacing: 20) {
                    Button {
                        Task { await vm.load(service: service, force: true) }
                    } label: {
                        Label("Erneut versuchen", systemImage: "arrow.clockwise")
                            .font(.footnote.weight(.semibold))
                    }
                    .tint(Theme.accent)
                    ReportErrorButton()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surface))
            .padding(.horizontal, Theme.screenPadding)
        }
    }

    // MARK: Remote rows

    @ViewBuilder
    private var remoteSections: some View {
        switch vm.phase {
        case .loading:
            PosterRowSkeleton()
            PosterRowSkeleton()
        case .failed:
            EmptyView()  // `errorBanner` at the top; down here it would be out of sight.
        case .loaded:
            ForEach(vm.sections) { section in
                PosterRow(title: section.title, items: section.items)
            }
        }
    }
}

#Preview("Start") {
    HomeView().previewEnvironment()
}
