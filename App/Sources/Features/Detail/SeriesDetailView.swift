import SwiftUI
import AniworldKit

struct SeriesDetailView: View {
    let series: SeriesSummary

    @Environment(\.aniworld) private var service
    @Environment(LibraryStore.self) private var library
    @Environment(SettingsStore.self) private var settings
    @Environment(PlaybackCoordinator.self) private var playback
    @Environment(DownloadManager.self) private var downloads
    @Environment(WatchStatsStore.self) private var stats
    @Environment(NetworkStatus.self) private var network
    @Environment(EpisodeWatcher.self) private var watcher
    /// Episodes of a "laden" tap while asking whether to keep only the next few ready.
    @State private var refillPrompt: RefillPrompt?
    @State private var downloadPrompt: EpisodeRef?
    /// Episodes waiting for the "Über mobile Daten laden?" decision.
    @State private var cellularDownloadEpisodes: [EpisodeRef] = []
    @State private var wifiOnlyHintShown = false
    @State private var deletePrompt: DeletePrompt?
    /// Last choice of the switches next to "laden" and "löschen", the same for all series.
    @AppStorage("downloads.loadWatchedToo") private var loadWatchedToo = false
    @AppStorage("downloads.deleteWatchedOnly") private var deleteWatchedOnly = false
    @State private var resetPrompt: ResetScope?
    @State private var markAllFailed = false

    private struct RefillPrompt {
        var all: [EpisodeRef]
        /// First episode still to be watched.
        var start: EpisodeRef
    }

    /// What "löschen" applies to; `season` nil = the whole series.
    private struct DeletePrompt {
        var season: Int?
        var watchedOnly: Bool
    }

    /// What "Fortschritt zurücksetzen" applies to.
    private enum ResetScope: Equatable {
        case season(Int)
        case series
    }

    private var resetPromptBinding: Binding<Bool> {
        Binding<Bool>(get: { resetPrompt != nil }, set: { if !$0 { resetPrompt = nil } })
    }

    private var resetPromptTitle: String {
        switch resetPrompt {
        case .season(let s): s == 0 ? "Fortschritt aller Filme zurücksetzen?" : "Fortschritt von Staffel \(s) zurücksetzen?"
        case .series, nil: "Gesamten Fortschritt von „\(displaySummary.title)“ zurücksetzen?"
        }
    }
    @Environment(\.scenePhase) private var scenePhase
    @State private var vm = SeriesDetailViewModel()
    @State private var descriptionExpanded = false

    private var displaySummary: SeriesSummary { vm.summary(fallback: series) }
    private var lastWatched: WatchEntry? { library.lastWatched(seriesSlug: series.slug) }

    /// Split into parts: as one expression it is too much for the compiler.
    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                actions
                descriptionBlock
                seasonPicker
                episodeSection
            }
            .padding(.top, 8)
            .padding(.bottom, 40)
            .background(alignment: .top) { backdrop }
        }
        .background(AppBackground())
        .refreshable { await vm.refresh(series: series, service: service, downloaded: downloadedEpisodes) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await vm.refreshIfStale(series: series, service: service) } }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar { languageMenu }
    }

    private var pageWithDialogs: some View {
        page
        .alert("Nicht alle Staffeln konnten geladen werden", isPresented: $markAllFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Die Serie wurde nicht als gesehen markiert. Prüfe deine Verbindung und versuche es erneut.")
        }
        .confirmationDialog(
            deletePromptTitle,
            isPresented: Binding<Bool>(get: { deletePrompt != nil }, set: { if !$0 { deletePrompt = nil } }),
            titleVisibility: .visible,
            presenting: deletePrompt
        ) { prompt in
            Button(prompt.watchedOnly ? "Gesehene löschen" : "Alle löschen", role: .destructive) {
                deleteDownloads(prompt)
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { prompt in
            Text(DownloadFormat.deletion(of: finished(for: prompt)))
        }
        .confirmationDialog(
            resetPromptTitle,
            isPresented: resetPromptBinding,
            titleVisibility: .visible,
            presenting: resetPrompt
        ) { scope in
            Button("Zurücksetzen", role: .destructive) {
                switch scope {
                case .season(let s): library.resetProgress(seriesSlug: displaySummary.slug, season: s)
                case .series: library.resetProgress(seriesSlug: displaySummary.slug)
                }
                Haptics.success()
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { _ in
            Text("Gesehen-Markierungen und Fortschritt werden entfernt, damit du von vorne schauen kannst. Downloads bleiben erhalten.")
        }
    }

    private var pageWithDownloadDialogs: some View {
        pageWithDialogs
        .confirmationDialog(
            downloadPromptTitle,
            isPresented: downloadPromptBinding,
            titleVisibility: .visible,
            presenting: downloadPrompt
        ) { episode in
            if downloads.state(for: episode.id) == .downloaded {
                Button("Download löschen", role: .destructive) { downloads.delete(episode.id) }
            } else {
                Button("Download abbrechen", role: .destructive) { downloads.cancel(episode.id) }
            }
            Button("Zurück", role: .cancel) {}
        }
        .confirmationDialog(
            "Über mobile Daten laden?",
            isPresented: Binding<Bool>(
                get: { !cellularDownloadEpisodes.isEmpty },
                set: { if !$0 { cellularDownloadEpisodes = [] } }),
            titleVisibility: .visible
        ) {
            Button("Jetzt über mobile Daten laden") {
                startDownload(cellularDownloadEpisodes, onlyOnWiFi: false)
                cellularDownloadEpisodes = []
            }
            Button("Später im WLAN laden") {
                startDownload(cellularDownloadEpisodes, onlyOnWiFi: true)
                cellularDownloadEpisodes = []
            }
            Button("Abbrechen", role: .cancel) { cellularDownloadEpisodes = [] }
        } message: {
            Text("Du bist gerade nicht im WLAN. Der Download braucht \(StreamDataFormat.downloadEstimate(episodes: cellularDownloadEpisodes.count)) Datenvolumen. „Später im WLAN laden“ startet ihn automatisch, sobald du wieder im WLAN bist.")
        }
        .confirmationDialog(
            "Automatisch nachladen?",
            isPresented: Binding<Bool>(get: { refillPrompt != nil }, set: { if !$0 { refillPrompt = nil } }),
            titleVisibility: .visible,
            presenting: refillPrompt
        ) { prompt in
            Button("Ja, immer \(settings.refillCount) bereithalten") {
                downloads.refill.activate(displaySummary, from: prompt.start)
                Haptics.success()
            }
            Button("Nein, alle \(prompt.all.count) jetzt laden") {
                // The next question can only appear once this one is gone.
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    requestDownload(prompt.all)
                }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { _ in
            Text("Statt alles auf einmal lädt die App im WLAN nur die nächsten Folgen dieser Serie. Hast du eine gesehen, wird sie gelöscht und die nächste geladen. Ändern kannst du das im Menü oben rechts.")
        }
        .alert("Wartet auf WLAN", isPresented: $wifiOnlyHintShown) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("„Nur im WLAN herunterladen“ ist aktiv. Der Download startet automatisch, sobald du im WLAN bist.")
        }
    }

    var body: some View {
        pageWithDownloadDialogs
        .task(id: series.slug) {
            await vm.load(series: series, preferredSeason: lastWatched?.episode.season, service: service,
                          downloaded: downloadedEpisodes)
            watcher.markSeen(series.slug)
            if let detail = vm.detail, !vm.isOffline {
                stats.noteSeries(detail)
                library.refreshCover(displaySummary)
            }
        }
        .onChange(of: network.isOnline) { _, online in
            // Offline page: load the full page as soon as the connection is back.
            guard online, vm.isOffline else { return }
            Task {
                await vm.load(series: series, preferredSeason: vm.selectedSeason, service: service,
                              downloaded: downloadedEpisodes)
            }
        }
    }

    // MARK: Backdrop

    private var backdrop: some View {
        let url = vm.isOffline
            ? OfflineCoverStore.shared.fileURL(for: series.slug) ?? series.coverURL
            : vm.detail?.backdropURL ?? vm.detail?.coverURL ?? series.coverURL
        return Color.clear
            .frame(height: 440)
            .frame(maxWidth: .infinity)
            .overlay {
                CachedImage(url: url)
                    .blur(radius: 26)
                    .scaleEffect(1.3)
                    .opacity(0.55)
            }
            .overlay {
                LinearGradient(
                    colors: [Theme.background.opacity(0.0), Theme.background],
                    startPoint: .top, endPoint: .bottom
                )
            }
            .clipped()
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .bottom, spacing: 16) {
            SeriesCover(series: displaySummary, cornerRadius: 16)
                .frame(width: 130)
                .cardShadow()
            VStack(alignment: .leading, spacing: 8) {
                Text(displaySummary.title)
                    .font(AppFont.display(24))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                if let meta = metaLine {
                    Text(meta)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
                if let age = vm.detail?.ageRating {
                    FSKBadge(age: age)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.screenPadding)
        .padding(.top, 24)
    }

    private var metaLine: String? {
        var parts: [String] = []
        if let detail = vm.detail {
            if let start = detail.startYear {
                if let end = detail.endYear, end != start {
                    parts.append("\(start)–\(end)")
                } else if detail.endYear == nil {
                    parts.append("seit \(start)")
                } else {
                    parts.append("\(start)")
                }
            }
            let seasonCount = detail.seasons.filter { !$0.isFilms }.count
            if seasonCount > 0 { parts.append(seasonCount == 1 ? "1 Staffel" : "\(seasonCount) Staffeln") }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: Actions

    private var actions: some View {
        VStack(alignment: .leading, spacing: 14) {
            genreChips
            HStack(spacing: 12) {
                primaryButton
                favoriteButton
            }
        }
        .padding(.horizontal, Theme.screenPadding)
    }

    @ViewBuilder
    private var genreChips: some View {
        if let refs = vm.detail?.genreRefs, !refs.isEmpty {
            FlowLayout(spacing: 8) {
                ForEach(refs) { genre in
                    NavigationLink(destination: GenreSeriesView(genre: genre)) {
                        genreChipLabel(genre.name, tappable: true)
                    }
                    .buttonStyle(PressableStyle())
                }
            }
        } else if let genres = vm.detail?.genres, !genres.isEmpty {
            FlowLayout(spacing: 8) {
                ForEach(genres, id: \.self) { genre in
                    genreChipLabel(genre, tappable: false)
                }
            }
        }
    }

    private func genreChipLabel(_ name: String, tappable: Bool) -> some View {
        HStack(spacing: 4) {
            Text(name)
            if tappable {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .opacity(0.6)
            }
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.white.opacity(0.85))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Capsule().fill(Color.white.opacity(0.10)))
    }

    private var primaryButton: some View {
        let target = primaryTarget
        return Button {
            target.action()
        } label: {
            Label(target.title, systemImage: "play.fill")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(AccentButtonStyle())
        .disabled(!target.enabled)
        .opacity(target.enabled ? 1 : 0.55)
    }

    private struct PrimaryTarget {
        var title: String
        var enabled: Bool
        var action: () -> Void
    }

    private var primaryTarget: PrimaryTarget {
        if let entry = lastWatched {
            let title = entry.isFinished ? playback.caughtUp(entry)?.label ?? "Nächste Folge" : "Fortsetzen · \(entry.episode.code)"
            return PrimaryTarget(title: title, enabled: true) { playback.resume(entry) }
        }
        if let first = vm.firstEpisode {
            return PrimaryTarget(title: "Abspielen · \(first.code)", enabled: true) {
                play(first, episodes: vm.episodesBySeason[first.season] ?? [], fromStart: false)
            }
        }
        return PrimaryTarget(title: "Abspielen", enabled: false) {}
    }

    private var favoriteButton: some View {
        let isFavorite = library.isFavorite(series.slug)
        return Button {
            library.toggleFavorite(displaySummary)
            Haptics.impact()
        } label: {
            Image(systemName: isFavorite ? "heart.fill" : "heart")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(isFavorite ? Theme.accentPink : .white)
                .frame(width: 50, height: 50)
                .background(Circle().fill(Theme.surfaceHigh))
                .symbolEffect(.bounce, value: isFavorite)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(isFavorite ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen")
    }

    // MARK: Description

    @ViewBuilder
    private var descriptionBlock: some View {
        let text = displaySummary.description
        if !text.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(descriptionExpanded ? nil : 4)
                    .animation(.easeInOut(duration: 0.2), value: descriptionExpanded)
                Button(descriptionExpanded ? "Weniger" : "Mehr") {
                    descriptionExpanded.toggle()
                }
                .font(.subheadline.weight(.semibold))
                .tint(Theme.accent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.screenPadding)
        }
    }

    // MARK: Seasons & episodes

    @ViewBuilder
    private var seasonPicker: some View {
        if vm.seasons.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(vm.seasons) { season in
                        Button {
                            Task { await vm.selectSeason(season.number, slug: series.slug, service: service) }
                        } label: {
                            Text(season.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .chipBackground(selected: vm.selectedSeason == season.number)
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(.horizontal, Theme.screenPadding)
            }
        }
    }

    @ViewBuilder
    private var episodeSection: some View {
        switch vm.detailPhase {
        case .failed(let error):
            ErrorStateView(error: error) {
                Task {
                    await vm.reload(series: series, preferredSeason: lastWatched?.episode.season, service: service,
                                    downloaded: downloadedEpisodes)
                }
            }
        case .loading:
            episodeSkeleton
        case .loaded:
            switch vm.episodesPhase {
            case .loading:
                episodeSkeleton
            case .failed(let error):
                ErrorStateView(error: error) {
                    Task {
                        await vm.reload(series: series, preferredSeason: lastWatched?.episode.season, service: service,
                                        downloaded: downloadedEpisodes)
                    }
                }
            case .loaded:
                episodeList
            }
        }
    }

    /// Downloaded episodes of this series (for the offline page).
    private var downloadedEpisodes: [EpisodeRef] {
        downloads.records.filter { $0.series.slug == series.slug }.map(\.episode)
    }

    private var offlineBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "wifi.slash")
                .foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 6) {
                Text("Keine Verbindung – hier stehen nur deine heruntergeladenen Folgen.")
                    .font(.system(.footnote, design: .rounded).weight(.semibold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Erneut versuchen") {
                    Task {
                        await vm.load(series: series, preferredSeason: vm.selectedSeason, service: service,
                                      downloaded: downloadedEpisodes)
                    }
                }
                .font(.system(.footnote, design: .rounded).weight(.bold))
                .tint(Theme.accent)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surfaceHigh.opacity(0.7)))
    }

    private var episodeSkeleton: some View {
        VStack(spacing: 10) {
            ForEach(0..<5, id: \.self) { _ in
                SkeletonBox(cornerRadius: 12).frame(height: 62)
            }
        }
        .padding(.horizontal, Theme.screenPadding)
    }

    @ViewBuilder
    private var episodeList: some View {
        let episodes = vm.currentEpisodes
        if episodes.isEmpty {
            Text("Keine Folgen gefunden.")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
        } else {
            VStack(spacing: 10) {
                if vm.isOffline {
                    offlineBanner
                }
                ViewThatFits(in: .horizontal) {
                    downloadActions(episodes, short: false)
                    downloadActions(episodes, short: true)
                }
                LazyVStack(spacing: 10) {
                    ForEach(episodes) { episode in
                        EpisodeRow(
                            episode: episode,
                            progress: library.progress(for: episode),
                            downloadState: downloads.state(for: episode.id),
                            onDownloadTap: { downloadTapped(episode) }
                        ) {
                            play(episode, episodes: episodes, fromStart: false)
                        }
                        .contextMenu {
                            if !episode.isUpcoming { episodeMenu(episode, in: episodes) }
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.screenPadding)
        }
    }

    /// "löschen" and "laden" above the episodes. Where watched and unwatched episodes differ, a switch next to
    /// the button chooses between all and only these.
    private func downloadActions(_ episodes: [EpisodeRef], short: Bool) -> some View {
        HStack(spacing: 8) {
            if downloads.hasDownloads(in: episodes) { deleteButton(short: short) }
            Spacer(minLength: 0)
            // Offline the list holds only downloads, so there is nothing left to load.
            if !vm.isOffline { loadButton(episodes, short: short) }
        }
    }

    private func deleteButton(short: Bool) -> some View {
        let season = vm.selectedSeason
        let all = downloads.finished(seriesSlug: displaySummary.slug, season: season).count
        let watched = downloads.finished(seriesSlug: displaySummary.slug, season: season, watchedOnly: true).count
        let canSwitch = watched > 0 && watched < all
        let watchedOnly = canSwitch && deleteWatchedOnly
        return SwitchableButton(
            title: actionTitle(watchedOnly ? "Gesehene" : "Alle", "löschen", short: short),
            systemImage: "trash", tint: .red,
            options: canSwitch ? ["Alle (\(all))", "Nur gesehene (\(watched))"] : [],
            selection: Binding<Int>(get: { deleteWatchedOnly ? 1 : 0 }, set: { deleteWatchedOnly = $0 == 1 })
        ) {
            deletePrompt = DeletePrompt(season: season, watchedOnly: watchedOnly)
        }
    }

    @ViewBuilder
    private func loadButton(_ episodes: [EpisodeRef], short: Bool) -> some View {
        let released = WatchedDownloads.released(episodes)
        let all = notDownloaded(released)
        let unwatched = notDownloaded(WatchedDownloads.worthLoading(episodes, progress: library.progressByEpisode))
        let canSwitch = !unwatched.isEmpty && unwatched.count < all.count
        let loadAll = unwatched.isEmpty || (canSwitch && loadWatchedToo)
        let isRest = !loadAll && unwatched.count < released.count
        if !all.isEmpty {
            SwitchableButton(
                title: actionTitle(isRest ? "Restliche" : "Alle", "laden", short: short),
                systemImage: "arrow.down.circle", tint: Theme.accent,
                options: canSwitch ? ["Nur ungesehene (\(unwatched.count))", "Alle (\(all.count))"] : [],
                selection: Binding<Int>(get: { loadWatchedToo ? 1 : 0 }, set: { loadWatchedToo = $0 == 1 })
            ) {
                requestSeason(loadAll ? all : unwatched, unwatched: unwatched)
                Haptics.impact()
            }
        }
    }

    /// Where refilling starts when switched on in the menu: the first open episode of the shown season.
    private var refillStart: EpisodeRef? {
        guard !isFilmsSelected else { return nil }
        let episodes = vm.currentEpisodes
        return WatchedDownloads.worthLoading(episodes, progress: library.progressByEpisode).first
            ?? WatchedDownloads.released(episodes).last
    }

    /// "Restliche Folgen laden", or "Restliche laden" where space is short.
    private func actionTitle(_ which: String, _ verb: String, short: Bool) -> String {
        short ? "\(which) \(verb)" : "\(which) \(isFilmsSelected ? "Filme" : "Folgen") \(verb)"
    }

    /// Episodes that are neither downloaded nor waiting.
    private func notDownloaded(_ episodes: [EpisodeRef]) -> [EpisodeRef] {
        episodes.filter {
            switch downloads.state(for: $0.id) {
            case .none, .failed: return true
            default: return false
            }
        }
    }

    private func finished(for prompt: DeletePrompt) -> [DownloadRecord] {
        downloads.finished(seriesSlug: displaySummary.slug, season: prompt.season, watchedOnly: prompt.watchedOnly)
    }

    private var deletePromptTitle: String {
        guard let prompt = deletePrompt else { return "Downloads löschen?" }
        let which = prompt.watchedOnly ? "Gesehene" : "Alle"
        switch prompt.season {
        case .some(0): return "\(which) heruntergeladenen Filme löschen?"
        case .some(let season): return "\(which) Downloads von Staffel \(season) löschen?"
        case .none: return "\(which) Downloads von „\(displaySummary.title)“ löschen?"
        }
    }

    private func deleteDownloads(_ prompt: DeletePrompt) {
        let slug = displaySummary.slug
        if prompt.watchedOnly {
            downloads.deleteWatched(seriesSlug: slug, season: prompt.season)
        } else if let season = prompt.season {
            downloads.deleteSeason(seriesSlug: slug, season: season)
        } else {
            downloads.deleteAll(seriesSlug: slug)
        }
        Haptics.success()
    }

    /// The films pseudo-season is number 0.
    private var isFilmsSelected: Bool { vm.selectedSeason == 0 }

    private var downloadPromptBinding: Binding<Bool> {
        Binding<Bool>(
            get: { downloadPrompt != nil },
            set: { if !$0 { downloadPrompt = nil } }
        )
    }

    @ViewBuilder
    private func episodeMenu(_ episode: EpisodeRef, in episodes: [EpisodeRef]) -> some View {
        let progress = library.progress(for: episode)
        let watched = progress?.watched ?? false
        Button {
            library.setWatched(!watched, episode: episode, series: displaySummary)
        } label: {
            Label(watched ? "Als ungesehen markieren" : "Als gesehen markieren",
                  systemImage: watched ? "eye.slash" : "eye")
        }
        if !watched, (progress?.position ?? 0) > 0 {
            Button {
                library.resetProgress(seriesSlug: displaySummary.slug, episodeID: episode.id)
            } label: {
                Label("Fortschritt zurücksetzen", systemImage: "arrow.counterclockwise")
            }
        }
        Button {
            library.markWatchedUpTo(episode, in: episodes, series: displaySummary)
        } label: {
            Label("Bis hier als gesehen markieren", systemImage: "checkmark.circle")
        }
        Button {
            play(episode, episodes: episodes, fromStart: true)
        } label: {
            Label("Von vorne abspielen", systemImage: "gobackward")
        }
    }

    private var downloadPromptTitle: String {
        guard let episode = downloadPrompt else { return "Download" }
        return downloads.state(for: episode.id) == .downloaded
            ? "Heruntergeladene Folge \(episode.code) löschen?"
            : "Download von \(episode.code) abbrechen?"
    }

    /// Many episodes at once: first offer to keep only the next few ready.
    private func requestSeason(_ episodes: [EpisodeRef], unwatched: [EpisodeRef]) {
        if settings.refillMode == .ask, !downloads.refill.isActive(displaySummary.slug), !isFilmsSelected,
           unwatched.count > settings.refillCount, let start = unwatched.first {
            refillPrompt = RefillPrompt(all: episodes, start: start)
        } else {
            requestDownload(episodes)
        }
    }

    /// Asks before downloading over mobile data; with "Nur im WLAN" the jobs just wait for Wi-Fi.
    private func requestDownload(_ episodes: [EpisodeRef]) {
        let fresh = episodes.filter { episode in
            switch downloads.state(for: episode.id) {
            case .none, .failed: return true
            default: return false
            }
        }
        guard !fresh.isEmpty else { return }
        // Mobile data includes a personal hotspot (Wi-Fi marked as expensive by iOS).
        if network.usesMobileData {
            if settings.downloadOnlyOnWiFi {
                startDownload(fresh, onlyOnWiFi: false)
                wifiOnlyHintShown = true
            } else {
                cellularDownloadEpisodes = fresh
            }
            return
        }
        startDownload(fresh, onlyOnWiFi: false)
    }

    private func startDownload(_ episodes: [EpisodeRef], onlyOnWiFi: Bool) {
        downloads.download(series: displaySummary, episodes: episodes,
                           language: languageBinding.wrappedValue, onlyOnWiFi: onlyOnWiFi)
    }

    private func downloadTapped(_ episode: EpisodeRef) {
        switch downloads.state(for: episode.id) {
        case .none:
            requestDownload([episode])
            Haptics.impact()
        case .failed:
            downloads.retry(episode.id)
        case .queued, .downloading, .downloaded:
            downloadPrompt = episode
        }
    }

    private func play(_ episode: EpisodeRef, episodes: [EpisodeRef], fromStart: Bool) {
        playback.play(series: displaySummary, episode: episode, seasonEpisodes: episodes, fromStart: fromStart)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var languageMenu: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            let slug = displaySummary.slug
            let hasDownloads = downloads.hasDownloads(seriesSlug: slug)
            let hasProgress = library.hasProgress(seriesSlug: slug)
            if hasDownloads || hasProgress || !vm.seasons.isEmpty {
                Menu {
                    let released = vm.currentEpisodes.filter { !$0.isUpcoming }
                    if let season = vm.selectedSeason, !library.allWatched(released) {
                        Button {
                            library.markWatched(released, series: displaySummary)
                            Haptics.success()
                        } label: {
                            Label(season == 0 ? "Alle Filme als gesehen markieren"
                                              : "Staffel \(season) als gesehen markieren",
                                  systemImage: "checkmark.circle")
                        }
                    }
                    if vm.seasons.contains(where: { !$0.isFilms }) {
                        Button {
                            Task {
                                guard let all = try? await vm.allRegularEpisodes(slug: slug, service: service) else {
                                    Haptics.error()
                                    markAllFailed = true
                                    return
                                }
                                library.markWatched(all, series: displaySummary)
                                Haptics.success()
                            }
                        } label: {
                            Label("Ganze Serie als gesehen markieren", systemImage: "checkmark.circle.fill")
                        }
                    }
                    if let season = vm.selectedSeason, library.hasProgress(seriesSlug: slug, season: season) {
                        Button {
                            resetPrompt = .season(season)
                        } label: {
                            Label(season == 0 ? "Fortschritt der Filme zurücksetzen"
                                              : "Fortschritt von Staffel \(season) zurücksetzen",
                                  systemImage: "arrow.counterclockwise")
                        }
                    }
                    if hasProgress {
                        Button {
                            resetPrompt = .series
                        } label: {
                            Label("Gesamten Fortschritt zurücksetzen", systemImage: "arrow.counterclockwise.circle")
                        }
                    }
                    if settings.refillMode != .off, let start = refillStart {
                        Toggle(isOn: Binding<Bool>(
                            get: { downloads.refill.isActive(slug) },
                            set: { on in
                                if on { downloads.refill.activate(displaySummary, from: start) }
                                else { downloads.refill.deactivate(slug) }
                            }
                        )) {
                            Label("Automatisch nachladen", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    if !downloads.finished(seriesSlug: slug, watchedOnly: true).isEmpty {
                        Button(role: .destructive) {
                            deletePrompt = DeletePrompt(season: nil, watchedOnly: true)
                        } label: {
                            Label("Gesehene Downloads dieser Serie löschen", systemImage: "eye")
                        }
                    }
                    if hasDownloads {
                        Button(role: .destructive) {
                            deletePrompt = DeletePrompt(season: nil, watchedOnly: false)
                        } label: {
                            Label("Alle Downloads dieser Serie löschen", systemImage: "trash")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
            Menu {
                Picker("Sprache", selection: languageBinding) {
                    ForEach(StreamLanguage.allCases, id: \.self) { language in
                        Text(language.displayName).tag(language)
                    }
                }
            } label: {
                Image(systemName: "globe")
            }
        }
    }

    private var languageBinding: Binding<StreamLanguage> {
        Binding<StreamLanguage>(
            get: {
                library.preferredLanguage(seriesSlug: series.slug)
                    ?? settings.languagePriority.first
                    ?? .germanDub
            },
            set: { newValue in
                library.setPreferredLanguage(newValue, seriesSlug: series.slug)
            }
        )
    }
}

// MARK: Button with a switch

/// Text button with a small menu beside it that switches what the button does.
struct SwitchableButton: View {
    let title: String
    let systemImage: String
    let tint: Color
    /// Empty = nothing to choose, only the button.
    let options: [String]
    @Binding var selection: Int
    let action: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: action) {
                Label(title, systemImage: systemImage)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .frame(minHeight: 36)
            }
            if !options.isEmpty {
                Menu {
                    Picker("Auswahl", selection: $selection) {
                        ForEach(options.indices, id: \.self) { Text(options[$0]).tag($0) }
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .frame(width: 32, height: 36)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Auswahl ändern: \(title)")
            }
        }
        .tint(tint)
    }
}

// MARK: Episode row

struct EpisodeRow: View {
    let episode: EpisodeRef
    let progress: EpisodeProgress?
    var downloadState: DownloadState = .none
    var onDownloadTap: () -> Void = {}
    let onPlay: () -> Void

    private var watched: Bool { progress?.watched ?? false }
    private var fraction: Double { watched ? 0 : (progress?.fraction ?? 0) }

    private var displayTitle: String {
        let trimmed = episode.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return episode.season == 0 ? "Film \(episode.number)" : "Folge \(episode.number)"
    }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onPlay) {
                HStack(spacing: 14) {
                    numberBadge
                    VStack(alignment: .leading, spacing: 6) {
                        Text(displayTitle)
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .foregroundStyle(watched || episode.isUpcoming ? Theme.textSecondary : .white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if episode.isUpcoming {
                            upcomingLabel
                        } else if fraction > 0.01 {
                            ProgressBar(value: fraction, height: 3)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    trailingIcon
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            // Announced episodes are shown but cannot be played or downloaded yet.
            .disabled(episode.isUpcoming)
            if !episode.isUpcoming {
                DownloadButton(state: downloadState, action: onDownloadTap)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface)
        )
        .opacity(episode.isUpcoming ? 0.55 : 1)
        .accessibilityHint(episode.isUpcoming ? "Noch nicht erschienen" : "")
    }

    /// "DEMNÄCHST" badge plus the release date the site announces, if any.
    private var upcomingLabel: some View {
        HStack(spacing: 6) {
            Text("DEMNÄCHST")
                .font(.system(.caption2, design: .rounded).weight(.heavy))
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Theme.accent.opacity(0.6)))
            if let note = episode.releaseNote, !note.isEmpty {
                Text(note)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
        }
    }

    private var numberBadge: some View {
        Text("\(episode.number)")
            .font(.system(.callout, design: .rounded).weight(.bold))
            .foregroundStyle(watched ? Theme.textSecondary : .white)
            .frame(width: 38, height: 38)
            .background(Circle().fill(Theme.surfaceHigh))
    }

    @ViewBuilder
    private var trailingIcon: some View {
        if episode.isUpcoming {
            Image(systemName: "clock")
                .foregroundStyle(Theme.textTertiary)
        } else if watched {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Theme.success)
        } else {
            Image(systemName: "play.circle")
                .foregroundStyle(Theme.textSecondary)
        }
    }
}

#Preview("Serien-Detail") {
    NavigationStack {
        SeriesDetailView(series: MockAniworldService.sampleSeries[0])
    }
    .previewEnvironment()
}
