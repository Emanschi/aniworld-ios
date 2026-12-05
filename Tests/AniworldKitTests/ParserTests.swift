import XCTest
@testable import AniworldKit

final class SearchParserTests: XCTestCase {
    func testKeepsOnlySeriesRoots() throws {
        let series = SearchParser.parse(try Fixture.data("search_naruto.json"))
        XCTAssertFalse(series.isEmpty)
        for s in series {
            XCTAssertTrue(s.url.absoluteString.hasPrefix("https://aniworld.to/anime/"))
            XCTAssertFalse(s.url.absoluteString.contains("/staffel-"))
            XCTAssertFalse(s.url.absoluteString.contains("/episode-"))
        }
    }

    func testParsesNewSuggestAPIFormat() throws {
        let json = """
        {
          "counts": {"shows": "2", "episodes": "1"},
          "shows": [
            {"name": "Naruto", "url": "/anime/naruto", "poster": "naruto-dlge0igr", "year": 2002},
            {"name": "Naruto Shippuden", "url": "/anime/naruto-shippuden", "poster": "", "year": 2007}
          ],
          "episodes": [
            {"name": "Ep 1", "url": "/anime/naruto/staffel-1/episode-1"}
          ]
        }
        """
        let series = SearchParser.parse(Data(json.utf8), query: "naruto")
        XCTAssertEqual(series.map(\.slug), ["naruto", "naruto-shippuden"])
        XCTAssertEqual(series[0].url.absoluteString, "https://aniworld.to/anime/naruto")
        XCTAssertEqual(series[0].description, "2002")
        XCTAssertEqual(series[0].coverURL?.absoluteString,
                       "https://aniworld.to/media/images/channel/desktop/naruto-dlge0igr?format=jpg")
        XCTAssertNil(series[1].coverURL)
    }

    func testStripsMarkupAndDedupes() throws {
        let series = SearchParser.parse(try Fixture.data("search_naruto.json"))
        XCTAssertEqual(Set(series.map(\.slug)).count, series.count)
        let naruto = try XCTUnwrap(series.first { $0.slug == "naruto" })
        XCTAssertEqual(naruto.title, "Naruto")
        XCTAssertFalse(naruto.description.contains("<em>"))
        XCTAssertFalse(naruto.description.contains("&#"))
    }

    func testDecodesEntitiesInTitle() throws {
        let series = SearchParser.parse(try Fixture.data("search_naruto.json"))
        let spinoff = try XCTUnwrap(series.first { $0.slug == "naruto-spin-off-rock-lee-his-ninja-pals" })
        XCTAssertEqual(spinoff.title, "Naruto Spin-Off: Rock Lee & His Ninja Pals")
    }

    func testHandlesGarbage() {
        XCTAssertEqual(SearchParser.parse(Data("[]".utf8)), [])
        XCTAssertEqual(SearchParser.parse(Data("not json".utf8)), [])
        XCTAssertEqual(SearchParser.parse([["link": "/support/frage/x", "title": "x"]]), [])
        XCTAssertEqual(SearchParser.parse([["foo": "bar"]]), [])
    }

    func testTitleMatchesFirstKeepingSiteOrder() {
        let payload: [[String: Any]] = [
            ["link": "/anime/stream/toradora", "title": "Toradora!"],
            ["link": "/anime/stream/frieren", "title": "<em>Frieren</em>: Beyond"],
            ["link": "/anime/stream/berghof", "title": "Die Kinder vom Berghof"],
            ["link": "/anime/stream/frieren-2", "title": "Frieren 2"],
        ]
        XCTAssertEqual(SearchParser.parse(payload, query: "frieren").map(\.slug),
                       ["frieren", "frieren-2", "toradora", "berghof"])
        XCTAssertEqual(SearchParser.parse(payload).first?.slug, "toradora")
    }
}

final class SeriesParserTests: XCTestCase {
    func testSeasonsIncludeFilmsLast() throws {
        let seasons = SeriesParser.parseSeasons(try Fixture.text("series_naruto.html"), slug: "naruto")
        XCTAssertEqual(seasons.map(\.number), [1, 2, 3, 4, 0])
        XCTAssertTrue(seasons.last?.isFilms ?? false)
    }

    func testEpisodesSeasonOne() throws {
        let eps = SeriesParser.parseEpisodes(try Fixture.text("series_naruto.html"), slug: "naruto", season: 1)
        XCTAssertEqual(eps.first?.number, 1)
        XCTAssertEqual(eps.first?.season, 1)
        XCTAssertEqual(eps.first?.url.absoluteString, "https://aniworld.to/anime/stream/naruto/staffel-1/episode-1")
        XCTAssertEqual(eps.first?.code, "S01E01")
        XCTAssertEqual(eps.first?.title, "Wer ist Naruto?")
        let nums = eps.map(\.number)
        XCTAssertEqual(nums, Array(Set(nums)).sorted())
    }

    func testEpisodesUpcomingAreMarked() throws {
        // Markup of the redesigned site for announced, unreleased episodes (/anime/demons-crest).
        let html = """
        <nav id="episode-nav">
          <a href="/anime/demons-crest/staffel-1/episode-6" class=" alphabet-link nav-link   ">6</a>
          <a href="/anime/demons-crest/staffel-1/episode-7" class=" alphabet-link nav-link   upcoming">7</a>
        </nav>
        <table><tbody>
          <tr class="episode-row  " onclick="window.location='/anime/demons-crest/staffel-1/episode-6'">
            <td class="episode-title-cell"><strong class="episode-title-ger">Sechs</strong></td>
          </tr>
          <tr class="episode-row upcoming " onclick="window.location='/anime/demons-crest/staffel-1/episode-7'">
            <td class="episode-title-cell">
              <strong class="d-block episode-title-ger" title=""></strong>
              <span class="text-white-50 episode-title-eng" title="Episode 7"> Episode 7 </span>
              <span class="badge badge-upcoming mt-1"> DEMNÄCHST </span>
              <span class="badge badge-release mt-1"> Freitag, 11.12.2026 ~13:10&nbsp;Uhr </span>
            </td>
            <td class="episode-watch-cell"><span>— TBA —</span></td>
          </tr>
        </tbody></table>
        """
        let eps = SeriesParser.parseEpisodes(html, slug: "demons-crest", season: 1)
        XCTAssertEqual(eps.map(\.number), [6, 7])
        XCTAssertFalse(eps[0].isUpcoming)
        XCTAssertNil(eps[0].releaseNote)
        XCTAssertTrue(eps[1].isUpcoming)
        XCTAssertEqual(eps[1].title, "Episode 7")
        XCTAssertEqual(eps[1].releaseNote, "Freitag, 11.12.2026 ~13:10 Uhr")
    }

    func testEpisodeRefDecodesOldDataAsReleased() throws {
        let json = #"{"seriesSlug":"x","season":1,"number":2,"title":"T","url":"https://aniworld.to/anime/x/staffel-1/episode-2"}"#
        let ep = try JSONDecoder().decode(EpisodeRef.self, from: Data(json.utf8))
        XCTAssertFalse(ep.isUpcoming)
        XCTAssertNil(ep.releaseNote)
        var upcoming = ep
        upcoming.isUpcoming = true
        XCTAssertEqual(ep, upcoming)
    }

    func testEpisodesFilms() throws {
        let eps = SeriesParser.parseEpisodes(try Fixture.text("films_naruto.html"), slug: "naruto", season: 0)
        XCTAssertFalse(eps.isEmpty)
        XCTAssertTrue(eps.allSatisfy { $0.season == 0 })
        XCTAssertEqual(eps.first?.url.absoluteString, "https://aniworld.to/anime/stream/naruto/filme/film-1")
        XCTAssertEqual(eps.first?.code, "Film 1")
        XCTAssertEqual(eps.first?.title, "Hidden Leaf Village Grand Sports Festival! [OVA]")
    }

    func testDetail() throws {
        let d = try SeriesParser.parseDetail(try Fixture.text("series_naruto.html"), slug: "naruto")
        XCTAssertEqual(d.summary.title, "Naruto")
        XCTAssertEqual(d.startYear, 2002)
        XCTAssertEqual(d.endYear, 2007)
        XCTAssertTrue(d.description.hasPrefix("Ein riesiges neunschwänziges Fuchsmonster"))
        XCTAssertGreaterThan(d.description.count, 300)
        XCTAssertEqual(d.coverURL?.absoluteString.hasPrefix("https://aniworld.to/public/img/cover/naruto-stream-cover"), true)
        XCTAssertEqual(d.backdropURL?.host, "aniworld.to")
        XCTAssertTrue(d.genres.contains("Action"))
        XCTAssertFalse(d.genres.contains("GerSub"))
        XCTAssertEqual(d.seasons.map(\.number), [1, 2, 3, 4, 0])
        XCTAssertEqual(d.ageRating, 12)
        XCTAssertTrue(d.genreRefs.contains(GenreRef(slug: "action", name: "Action")))
        XCTAssertEqual(d.genreRefs.map(\.name), d.genres)
    }

    func testAgeRatingFallbackAndOldJSONDecoding() throws {
        let html = "<div class=\"series-title\"><h1><span>X</span></h1></div><div class=\"fsk fsk16\">Ab: <span>16</span></div>"
        XCTAssertEqual(try SeriesParser.parseDetail(html, slug: "x").ageRating, 16)
        XCTAssertNil(try SeriesParser.parseDetail("<div class=\"series-title\"><h1><span>X</span></h1></div>", slug: "x").ageRating)

        // JSON stored by an older version has no ageRating/genreRefs keys.
        let old = """
        {"summary":{"slug":"x","title":"X","url":"https://aniworld.to/anime/stream/x","description":""},
         "description":"d","genres":["Action"],"seasons":[{"number":1}]}
        """
        let decoded = try JSONDecoder().decode(SeriesDetail.self, from: Data(old.utf8))
        XCTAssertNil(decoded.ageRating)
        XCTAssertEqual(decoded.genreRefs, [])
        XCTAssertEqual(decoded.genres, ["Action"])
    }

    func testDetailWithoutTitleThrows() {
        XCTAssertThrowsError(try SeriesParser.parseDetail("<html></html>", slug: "x"))
    }

    func testNewSiteSeriesAndFilmsAndLegacyURLNormalization() throws {
        let html = """
        <div class="backdrop-picture"><picture><img data-src="/media/images/backdrop/desktop/test-bd" src="data:image/gif;base64,R0lGOD"></picture></div>
        <div class="series-hero">
          <div class="series-hero__poster"><picture><img data-src="/media/images/channel/desktop/test-p?format=jpg" src="data:image/gif;base64,R0lGOD"></picture></div>
          <h1 class="series-hero__title">Test Anime</h1>
          <p class="series-hero__meta">
            <a href="/jahr/2020">2020</a> – <a href="/jahr/2024">2024</a> · FSK 16
          </p>
          <div class="series-hero__genres">
            <a href="/genre/action">Action</a>
            <a href="/genre/fantasy" hidden>Fantasy</a>
          </div>
        </div>
        <div class="series-details"><p class="series-desc"><span data-desc-body>Eine Beschreibung.</span></p></div>
        <nav id="season-nav">
          <a href="/anime/test-anime/staffel-0" data-season-pill="0">Filme</a>
          <a href="/anime/test-anime/staffel-1" data-season-pill="1">1</a>
        </nav>
        <table><tbody>
          <tr class="episode-row" onclick="window.location='/anime/test-anime/staffel-0/episode-1'">
            <td><strong class="episode-title-ger"></strong><span class="episode-title-eng">Film Eins</span></td>
          </tr>
        </tbody></table>
        """
        let detail = try SeriesParser.parseDetail(html, slug: "test-anime")
        XCTAssertEqual(detail.summary.title, "Test Anime")
        XCTAssertEqual(detail.summary.url.absoluteString, "https://aniworld.to/anime/test-anime")
        XCTAssertEqual(detail.description, "Eine Beschreibung.")
        XCTAssertEqual(detail.coverURL?.absoluteString, "https://aniworld.to/media/images/channel/desktop/test-p?format=jpg")
        XCTAssertEqual(detail.backdropURL?.absoluteString, "https://aniworld.to/media/images/backdrop/desktop/test-bd?format=jpg")
        XCTAssertEqual(detail.startYear, 2020)
        XCTAssertEqual(detail.endYear, 2024)
        XCTAssertEqual(detail.ageRating, 16)
        XCTAssertEqual(detail.genres, ["Action", "Fantasy"])
        XCTAssertEqual(detail.seasons.map(\.number), [1, 0])

        let films = SeriesParser.parseEpisodes(html, slug: "test-anime", season: 0)
        XCTAssertEqual(films.count, 1)
        XCTAssertEqual(films[0].url.absoluteString, "https://aniworld.to/anime/test-anime/staffel-0/episode-1")
        XCTAssertEqual(films[0].title, "Film Eins")

        let base = AniworldClient.defaultBaseURL
        XCTAssertEqual(
            Support.normalizeLegacyURL(URL(string: "https://aniworld.to/anime/stream/naruto/filme/film-2")!, baseURL: base).absoluteString,
            "https://aniworld.to/anime/naruto/staffel-0/episode-2"
        )
        XCTAssertEqual(
            Support.normalizeLegacyURL(URL(string: "https://aniworld.to/anime/stream/naruto/staffel-1/episode-3")!, baseURL: base).absoluteString,
            "https://aniworld.to/anime/naruto/staffel-1/episode-3"
        )
    }
}

final class EpisodeParserTests: XCTestCase {
    func testLanguageMapCoversAllThree() throws {
        let map = EpisodeParser.parseLanguageMap(try Fixture.text("episode_naruto_s1e1.html"))
        XCTAssertEqual(Set(map.values.compactMap { $0 }), [.germanDub, .germanSub, .englishSub])
        XCTAssertEqual(map[1] ?? nil, .germanDub)
        XCTAssertEqual(map[3] ?? nil, .germanSub)
        XCTAssertEqual(map[2] ?? nil, .englishSub)
    }

    func testClassificationOrder() {
        XCTAssertEqual(EpisodeParser.classifyLanguage("/img/japanese-german.svg", "Deutsch"), .germanSub)
        XCTAssertEqual(EpisodeParser.classifyLanguage("", "", "mit Untertitel Deutsch"), .germanSub)
        XCTAssertEqual(EpisodeParser.classifyLanguage("/img/japanese-english.svg"), .englishSub)
        XCTAssertEqual(EpisodeParser.classifyLanguage("Englische Sprache"), .englishSub)
        XCTAssertEqual(EpisodeParser.classifyLanguage("/img/german.svg", "Deutsch"), .germanDub)
        XCTAssertNil(EpisodeParser.classifyLanguage("/img/french.svg", "Français"))
    }

    func testHosters() throws {
        let hosters = EpisodeParser.parseHosters(try Fixture.text("episode_naruto_s1e1.html"))
        XCTAssertTrue(Set(hosters.map(\.name)).contains("VOE"))
        for h in hosters {
            XCTAssertTrue(h.redirectURL.absoluteString.hasPrefix("https://aniworld.to/redirect/"))
            XCTAssertNotNil(h.language)
        }
        let voeDub = try XCTUnwrap(hosters.first { $0.name == "VOE" && $0.language == .germanDub })
        XCTAssertEqual(voeDub.languageKey, 1)
    }

    func testUnknownLanguageKeyYieldsNilLanguage() {
        let html = """
        <div class="changeLanguageBox"><img src="/german.svg" data-lang-key="1" alt="Deutsch"></div>
        <ul><li data-lang-key="9" data-link-target="/redirect/5"><h4>VOE</h4></li></ul>
        """
        let hosters = EpisodeParser.parseHosters(html)
        XCTAssertEqual(hosters.count, 1)
        XCTAssertNil(hosters[0].language)
        XCTAssertEqual(hosters[0].languageKey, 9)
    }

    func testNewSiteEpisodeHostersAndLanguages() throws {
        let html = """
        <div id="episode-links" class="host-bar">
          <div class="hb-langs">
            <button class="hb-lang" data-track-key="de" title="Synchronisation Deutsch">Audio Deutsch</button>
            <button class="hb-lang" data-track-key="ja+de" title="Audio Japanisch · Untertitel Deutsch">Untertitel Deutsch</button>
            <button class="hb-lang" data-track-key="ja+en" title="Audio Japanisch · Untertitel Englisch">Untertitel Englisch</button>
          </div>
          <ul>
            <li class="hb-host-li"><button class="hb-host-item" data-play-url="/r?t=abc" data-provider-name="VOE" data-language-label="Deutsch · Synchron" data-track-key="de" data-language-id="1">VOE</button></li>
            <li class="hb-host-li"><button class="hb-host-item" data-play-url="/r?t=def" data-provider-name="Vidmoly" data-language-label="Deutsch · Untertitel" data-track-key="ja+de" data-language-id="3">Vidmoly</button></li>
            <li class="hb-host-li"><button class="hb-host-item" data-play-url="/r?t=ghi" data-provider-name="VOE" data-language-label="Englisch · Untertitel" data-track-key="ja+en" data-language-id="2">VOE</button></li>
          </ul>
        </div>
        """
        let hosters = EpisodeParser.parseHosters(html)
        XCTAssertEqual(hosters.count, 3)
        XCTAssertEqual(hosters[0].name, "VOE")
        XCTAssertEqual(hosters[0].language, .germanDub)
        XCTAssertEqual(hosters[0].languageKey, 1)
        XCTAssertEqual(hosters[0].redirectURL.absoluteString, "https://aniworld.to/r?t=abc")
        XCTAssertEqual(hosters[1].name, "Vidmoly")
        XCTAssertEqual(hosters[1].language, .germanSub)
        XCTAssertEqual(hosters[2].language, .englishSub)
        XCTAssertEqual(EpisodeParser.classifyLanguage("Deutsch · Untertitel"), .germanSub)
    }
}

final class HomeParserTests: XCTestCase {
    func testParsesRows() {
        let html = """
        <div class="pageTitle15 controls"><h2>Beliebt</h2></div>
        <div class="previews"><div class="preview rows">
          <div class="coverListItem"><a href="/anime/stream/foo"><div><img data-src="/public/img/cover/foo.png" src="data:image/png;base64,AAAA"></div><h3> Foo </h3><small>Action</small></a></div>
          <div class="coverListItem"><a href="/anime/stream/foo"><h3>Foo again</h3></a></div>
          <div class="coverListItem"><a href="/anime/stream/bar"><h3>Bar</h3></a></div>
        </div></div>
        <div class="pageTitle15"><h2>Leer</h2></div><div class="previews"></div>
        <div class="pageTitle15"><h2>Genres</h2></div><div>no previews</div>
        """
        let sections = HomeParser.parse(html)
        XCTAssertEqual(sections.map(\.title), ["Beliebt"])
        XCTAssertEqual(sections[0].items.map(\.slug), ["foo", "bar"])
        XCTAssertEqual(sections[0].items[0].title, "Foo")
        XCTAssertEqual(sections[0].items[0].description, "Action")
        XCTAssertEqual(sections[0].items[0].coverURL?.absoluteString, "https://aniworld.to/public/img/cover/foo.png")
        XCTAssertNil(sections[0].items[1].coverURL)
    }

    func testGarbageYieldsEmpty() {
        XCTAssertEqual(HomeParser.parse("<html><body>hi</body></html>"), [])
        XCTAssertEqual(HomeParser.parse(""), [])
    }

    func testParsesV2Sections() {
        let html = """
        <div class="v2">
          <section class="v2-section">
            <h2 class="v2-head__title">Angesagt</h2>
            <div class="tab-content">
              <div class="tab-pane active" id="v2-rank-now">
                <a href="/anime/overgeared" class="v2-poster">
                  <img src="/media/images/channel/mobile/overgeared?format=jpg" alt="">
                  <span class="v2-poster__title" title="Overgeared"><span class="visually-hidden">1. </span>Overgeared</span>
                  <span class="v2-poster__sub">Fighting-Shounen</span>
                </a>
                <a href="/anime/overgeared/staffel-1/episode-1" class="v2-poster">
                  <span class="v2-poster__title" title="Skip Episode">Skip Episode</span>
                </a>
              </div>
              <div class="tab-pane" id="v2-rank-today">
                <a href="/anime/ignored-tab" class="v2-poster"><span class="v2-poster__title" title="Ignored">Ignored</span></a>
              </div>
            </div>
          </section>
          <section class="v2-section">
            <h2 class="v2-head__title">Entdecken</h2>
            <div class="v2-listcard">
              <h3 class="v2-listcard__title">Die Beliebtesten</h3>
              <ol><li>
                <a href="/anime/one-piece" class="v2-row">
                  <img src="/media/images/channel/thumb/one-piece?format=jpg" alt="">
                  <span class="v2-row__title">One Piece</span>
                  <span class="v2-row__meta">Fighting-Shounen</span>
                </a>
              </li></ol>
            </div>
          </section>
        </div>
        """
        let sections = HomeParser.parse(html)
        XCTAssertEqual(sections.map(\.title), ["Angesagt", "Die Beliebtesten"])
        XCTAssertEqual(sections[0].items.map(\.slug), ["overgeared"])
        XCTAssertEqual(sections[0].items[0].title, "Overgeared")
        XCTAssertEqual(sections[0].items[0].description, "Fighting-Shounen")
        XCTAssertEqual(sections[1].items.map(\.slug), ["one-piece"])
        XCTAssertEqual(sections[1].items[0].description, "Fighting-Shounen")
    }
}

final class GenreParserTests: XCTestCase {
    func testGenresFromHomePage() throws {
        let genres = GenreParser.parseGenres(try Fixture.text("home_genres.html"))
        XCTAssertGreaterThan(genres.count, 20)
        XCTAssertTrue(genres.contains(GenreRef(slug: "action", name: "Action")))
        XCTAssertTrue(genres.contains(GenreRef(slug: "actionkomoedie", name: "Actionkomödie")))
        XCTAssertFalse(genres.contains { ["ger", "gersub", "engsub", "eng", "gerdub"].contains($0.slug) })
        XCTAssertEqual(Set(genres.map(\.slug)).count, genres.count)
    }

    func testGenreRefRejectsPaginationAndLanguages() {
        XCTAssertNil(GenreParser.genreRef(href: "https://aniworld.to/genre/action/2", name: "2"))
        XCTAssertNil(GenreParser.genreRef(href: "/genre/gersub", name: "GerSub"))
        XCTAssertNil(GenreParser.genreRef(href: "/anime/stream/x", name: "x"))
        XCTAssertEqual(GenreParser.genreRef(href: "/genre/boys-love", name: " Boys Love ")?.name, "Boys Love")
    }

    func testGenrePage() throws {
        let html = try Fixture.text("genre_action.html")
        let items = GenreParser.parseGenrePage(html)
        XCTAssertEqual(items.count, 3)
        XCTAssertEqual(items[0].slug, "compass-20-animation-project")
        XCTAssertEqual(items[0].title, "#Compass 2.0 Animation Project")
        XCTAssertEqual(items[0].url.absoluteString, "https://aniworld.to/anime/stream/compass-20-animation-project")
        XCTAssertEqual(items[0].coverURL?.absoluteString.hasPrefix("https://aniworld.to/public/img/cover/compass-20"), true)
        XCTAssertEqual(GenreParser.lastPage(html, slug: "action"), 37)
        XCTAssertEqual(GenreParser.lastPage("<html></html>", slug: "action"), 1)
    }

    func testSeriesLists() throws {
        for name in ["animes.html", "animes_alphabet.html"] {
            let items = GenreParser.parseSeriesList(try Fixture.text(name))
            XCTAssertFalse(items.isEmpty, name)
            XCTAssertEqual(Set(items.map(\.slug)).count, items.count)
            XCTAssertTrue(items.allSatisfy { $0.url.absoluteString.hasPrefix("https://aniworld.to/anime/stream/") })
            XCTAssertTrue(items.allSatisfy { !$0.title.isEmpty })
        }
        let first = try XCTUnwrap(GenreParser.parseSeriesList(try Fixture.text("animes.html")).first)
        XCTAssertEqual(first.slug, "demons-ascension")
        XCTAssertEqual(first.title, "Demon's Ascension")
    }

    func testGarbageYieldsEmpty() {
        XCTAssertEqual(GenreParser.parseGenres(""), [])
        XCTAssertEqual(GenreParser.parseGenrePage("<html></html>"), [])
        XCTAssertEqual(GenreParser.parseSeriesList("<html></html>"), [])
    }

    func testNewSiteGenrePageAndSeriesList() {
        let genreHTML = """
        <ul class="pager-list">
          <li><a class="pager-btn" href="https://aniworld.to/genre/action?page=2">2</a></li>
          <li><a class="pager-btn" href="https://aniworld.to/genre/action?page=37">37</a></li>
        </ul>
        <a href="/anime/solo-leveling" class="show-card">
          <img src="/media/images/channel/desktop/solo-leveling?format=jpg" alt="Solo Leveling">
        </a>
        """
        XCTAssertEqual(GenreParser.lastPage(genreHTML, slug: "action"), 37)
        let items = GenreParser.parseGenrePage(genreHTML)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].slug, "solo-leveling")
        XCTAssertEqual(items[0].title, "Solo Leveling")
        XCTAssertEqual(items[0].url.absoluteString, "https://aniworld.to/anime/solo-leveling")
        XCTAssertEqual(items[0].coverURL?.absoluteString,
                       "https://aniworld.to/media/images/channel/desktop/solo-leveling?format=jpg")

        let listHTML = """
        <ul>
          <li class="series-item"><a href="/anime/naruto">Naruto</a></li>
          <li class="series-item"><a href="/anime/one-piece">One Piece</a></li>
        </ul>
        """
        let list = GenreParser.parseSeriesList(listHTML)
        XCTAssertEqual(list.map(\.slug), ["naruto", "one-piece"])
        XCTAssertEqual(list.map(\.url.absoluteString), ["https://aniworld.to/anime/naruto", "https://aniworld.to/anime/one-piece"])
    }
}

final class CalendarParserTests: XCTestCase {
    func testParsesDays() throws {
        let days = CalendarParser.parse(try Fixture.text("animekalender.html"))
        XCTAssertEqual(days.count, 2)
        XCTAssertEqual(days[0].title, "Donnerstag, 05.11.2026 (heute)")
        let first = try XCTUnwrap(days[0].entries.first)
        XCTAssertEqual(first.series.slug, "fx-fighter-kurumichan")
        XCTAssertEqual(first.series.title, "FX Fighter KURUMICHAN")
        XCTAssertEqual(first.series.url.absoluteString, "https://aniworld.to/anime/stream/fx-fighter-kurumichan")
        // The fixture lists this series twice (German sub and English sub); they are merged into one
        // entry and the languages are now part of `info` (previously only the first item was kept).
        XCTAssertEqual(first.info, "S01E06 GerSub/EngSub · 13:40")
        XCTAssertEqual(first.releases, [CalendarRelease(code: "S01E06", language: .germanSub, time: "13:40"),
                                        CalendarRelease(code: "S01E06", language: .englishSub, time: "13:40")])
        XCTAssertNotNil(first.series.coverURL)
        XCTAssertEqual(Set(days.flatMap(\.entries).map(\.id)).count, days.flatMap(\.entries).count)
    }

    func testDayTitles() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Vienna")!
        let date = try XCTUnwrap(CalendarParser.date(in: "Donnerstag, 05.11.2026 (heute)", calendar: cal))
        let day = CalendarDay(title: "x", entries: [], date: date)
        let noon = { (d: Int) in cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: 12))! }
        XCTAssertEqual(day.displayTitle(now: noon(5), calendar: cal), "Heute")
        XCTAssertEqual(day.displayTitle(now: noon(4), calendar: cal), "Morgen")
        XCTAssertEqual(day.displayTitle(now: noon(6), calendar: cal), "Gestern")
        XCTAssertEqual(day.displayTitle(now: noon(1), calendar: cal), "Donnerstag, 05.11.")
        XCTAssertEqual(CalendarDay(title: "roh", entries: []).displayTitle(), "roh")
        XCTAssertNil(CalendarParser.date(in: "ohne Datum"))
    }

    private static func item(_ slug: String, _ code: String, _ flag: String, _ time: String) -> String {
        """
        <div class="col-md-15"><a href="/anime/stream/\(slug)" target="_blank">
        <img src="data:image/png;base64,AAAA" data-src="/public/img/cover/\(slug).png" alt="\(slug) Cover">
        <h3 class="seriesTitle">Firefly Wedding</h3>
        <small>\(code) <img src="data:image/png;base64,AAAA" class="flag" data-src="/public/img/\(flag).svg" alt="" title=""></small>
        <small>~ \(time) Uhr</small></a></div>
        """
    }

    func testGroupsLanguagesPerSeriesAndDay() throws {
        let f = "firefly-wedding"
        let day1 = [
            Self.item(f, "S01E05", "japanese-english", "17:10"),
            Self.item("other", "S02E01", "japanese-german", "10:00"),
            Self.item(f, "S01E05", "japanese-german", "17:10"),
            Self.item(f, "S01E05", "japanese-german", "17:10"), // exact duplicate
            Self.item(f, "S01E02", "german", "18:30"),
        ].joined()
        let day2 = Self.item(f, "S01E06", "japanese-german", "17:10")
        let html = """
        <section class="calendarList"><h3>Donnerstag, 05.11.2026 (heute)</h3><div class="seriesListContainer">\(day1)</div></section>
        <section class="calendarList"><h3>Freitag, 06.11.2026</h3><div class="seriesListContainer">\(day2)</div></section>
        """
        let days = CalendarParser.parse(html)
        XCTAssertEqual(days.count, 2)
        XCTAssertEqual(days[0].entries.map(\.series.slug), [f, "other"])
        let entry = days[0].entries[0]
        XCTAssertEqual(entry.id, "Donnerstag, 05.11.2026 (heute)|/anime/stream/firefly-wedding")
        XCTAssertEqual(entry.releases.map(\.language), [.germanDub, .germanSub, .englishSub])
        XCTAssertEqual(entry.releases.map(\.code), ["S01E02", "S01E05", "S01E05"])
        XCTAssertEqual(entry.releases.map(\.time), ["18:30", "17:10", "17:10"])
        XCTAssertEqual(entry.info, "S01E02 GerDub 18:30 · S01E05 GerSub/EngSub 17:10")
        XCTAssertEqual(days[0].entries[1].info, "S02E01 GerSub · 10:00")
        XCTAssertEqual(days[1].entries.count, 1)
        XCTAssertEqual(days[1].entries[0].id, "Freitag, 06.11.2026|/anime/stream/firefly-wedding")
        XCTAssertEqual(days[1].entries[0].releases.map(\.code), ["S01E06"])
    }

    func testInfoSharedTimeAndMissingLanguage() {
        let rel = { (c: String, l: StreamLanguage?, t: String) in CalendarRelease(code: c, language: l, time: t) }
        XCTAssertEqual(CalendarParser.info(for: [rel("S01E02", .germanDub, "17:10"), rel("S01E05", .germanSub, "17:10"),
                                                 rel("S01E05", .englishSub, "17:10")]),
                       "S01E02 GerDub · S01E05 GerSub/EngSub · 17:10")
        XCTAssertEqual(CalendarParser.info(for: [rel("S03E03", .germanDub, "16:10"), rel("S03E06", .germanSub, "16:40"),
                                                 rel("S03E06", .englishSub, "16:40")]),
                       "S03E03 GerDub 16:10 · S03E06 GerSub/EngSub 16:40")
        XCTAssertEqual(CalendarParser.info(for: [rel("S01E06", nil, "13:40")]), "S01E06 · 13:40")
        XCTAssertEqual(CalendarParser.info(for: [rel("", nil, "")]), "")
    }

    func testInfoNeverMergesDubWithSub() {
        let rel = { (c: String, l: StreamLanguage?, t: String) in CalendarRelease(code: c, language: l, time: t) }
        XCTAssertEqual(CalendarParser.info(for: [rel("S01E01", .germanDub, "23:59"), rel("S01E01", .germanSub, "23:59"),
                                                 rel("S01E01", .englishSub, "23:59")]),
                       "S01E01 GerDub · S01E01 GerSub/EngSub · 23:59")
    }

    func testSortsEpisodesWithinLanguage() throws {
        let f = "demons-crest"
        let html = """
        <section class="calendarList"><h3>Donnerstag, 05.11.2026 (heute)</h3><div class="seriesListContainer">\([
            Self.item(f, "S01E02", "japanese-german", "17:10"),
            Self.item(f, "S01E01", "japanese-german", "17:10"),
            Self.item(f, "S01E02", "german", "18:00"),
            Self.item(f, "S01E01", "german", "18:00"),
        ].joined())</div></section>
        """
        let entry = try XCTUnwrap(CalendarParser.parse(html).first?.entries.first)
        XCTAssertEqual(entry.releases.map(\.code), ["S01E01", "S01E02", "S01E01", "S01E02"])
        XCTAssertEqual(entry.releases.map(\.language), [.germanDub, .germanDub, .germanSub, .germanSub])
    }

    func testGarbageYieldsEmpty() {
        XCTAssertEqual(CalendarParser.parse(""), [])
        XCTAssertEqual(CalendarParser.parse("<section class=\"calendarList\"><h3>Montag</h3></section>"), [])
        XCTAssertEqual(CalendarParser.parseJSON(Data("{}".utf8)), [])
    }

    func testParsesCalendarJSON() throws {
        let json = """
        {
          "2026-12-02": [
            {
              "date": "2026-12-02",
              "time": "17:10",
              "title": "Sasaki and Peeps",
              "language": "Deutsch · Untertitel",
              "language_id": 3,
              "track": {"key": "ja+de"},
              "season": 2,
              "episode": 8,
              "url": "/anime/sasaki-and-peeps/staffel-2/episode-8",
              "cover_url": "/media/images/channel/desktop/sasaki-and-peeps-rxtmftk5"
            },
            {
              "date": "2026-12-02",
              "time": "17:10",
              "title": "Sasaki and Peeps",
              "language": "Deutsch · Synchron",
              "language_id": 1,
              "track": {"key": "de"},
              "season": 1,
              "episode": 4,
              "url": "/anime/sasaki-and-peeps/staffel-1/episode-4",
              "cover_url": "/media/images/channel/desktop/sasaki-and-peeps-rxtmftk5"
            }
          ]
        }
        """
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let days = CalendarParser.parseJSON(Data(json.utf8), calendar: cal)
        XCTAssertEqual(days.count, 1)
        XCTAssertEqual(days[0].title, "Mittwoch, 02.12.2026")
        let entry = try XCTUnwrap(days[0].entries.first)
        XCTAssertEqual(entry.series.slug, "sasaki-and-peeps")
        XCTAssertEqual(entry.series.url.absoluteString, "https://aniworld.to/anime/sasaki-and-peeps")
        XCTAssertEqual(entry.series.coverURL?.absoluteString,
                       "https://aniworld.to/media/images/channel/desktop/sasaki-and-peeps-rxtmftk5?format=jpg")
        XCTAssertEqual(entry.releases.map(\.language), [.germanDub, .germanSub])
        XCTAssertEqual(entry.info, "S01E04 GerDub · S02E08 GerSub · 17:10")
    }
}
final class LegacyCoverTests: XCTestCase {
    func testOldDesignCoverIsDroppedWhenDecoding() throws {
        let json = #"""
        [{"slug":"one-piece","title":"One Piece","url":"https://aniworld.to/anime/stream/one-piece","description":"",
          "coverURL":"https://aniworld.to/public/img/cover/one-piece-stream-cover.jpg"},
         {"slug":"naruto","title":"Naruto","url":"https://aniworld.to/anime/naruto",
          "coverURL":"https://aniworld.to/media/images/channel/desktop/naruto?format=jpg"}]
        """#
        let items = try JSONDecoder().decode([SeriesSummary].self, from: Data(json.utf8))
        XCTAssertNil(items[0].coverURL)
        XCTAssertEqual(items[1].coverURL?.path, "/media/images/channel/desktop/naruto")
        XCTAssertEqual(items[1].description, "")
        // Round trip keeps current covers.
        let again = try JSONDecoder().decode([SeriesSummary].self, from: JSONEncoder().encode(items))
        XCTAssertEqual(again, items)
    }
}
