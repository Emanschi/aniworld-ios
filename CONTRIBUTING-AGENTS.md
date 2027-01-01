# Build plan & ownership (for the implementing agents)

iOS port of [dxmoc/aniworld-cli](https://github.com/dxmoc/aniworld-cli) (GPL-3.0). SwiftUI, iOS 17+,
Swift 5 language mode, dark UI, **German UI texts**. No Mac is available locally; releases are
built in GitHub Actions (macOS runner, XcodeGen → unsigned IPA). The app target can also be compiled and
clicked through on Linux, see "Local build and test". `AniworldKit` builds and
tests on Linux with `swift build` / `swift test`.

## Layout

| Path | Owner | What |
|---|---|---|
| `Package.swift`, `Sources/AniworldKit/**`, `Tests/**` | A (Core) | Scraping, extractors, resolver |
| `App/Sources/Features/**`, `App/Sources/DesignSystem/**`, `App/Sources/Preview/**`, `App/Sources/App/RootView.swift` | B (UI) | All screens, design system, mock service |
| `App/Sources/Player/**`, `App/Sources/Persistence/**` | C (Player & storage) | Player, playback flow, library, settings |
| `.github/**`, `project.yml`, `App/Resources/**`, `README.md`, `LICENSE`, `altstore-source.json`, `scripts/**` | D (Build & release) | CI, IPA, AltStore source, icon, docs |

Only edit files you own. `App/Sources/App/AniworldApp.swift` belongs to the integrator.

## Contract (do not break)

- `Sources/AniworldKit/Models.swift` + `AniworldService.swift`: shared types/protocol. Adding fields
  with defaults is fine; renaming/removing is not. Need a change? Note it in your final report.
- `App/Sources/Persistence/LibraryStore.swift`, `SettingsStore.swift`, `LibraryModels.swift`:
  public API is fixed; C implements the bodies, B calls them.
- `App/Sources/Player/PlaybackCoordinator.swift`: UI starts playback only via
  `PlaybackCoordinator.play(...)` / `.resume(_:)`. RootView presents `PlayerScreen(session:)`.
- Shared objects reach views via `@Environment(LibraryStore.self)`, `@Environment(SettingsStore.self)`,
  `@Environment(PlaybackCoordinator.self)`, `@Environment(\.aniworld)`.

## Local build and test (Linux)

**Other systems:** On a Mac use Xcode 26.3 and `./scripts/build-ipa.sh` instead of xtool (isim is Linux only, use the
simulator). On Windows run everything below inside WSL2 (Ubuntu, Docker Desktop with WSL integration, x86-64 CPU) and
clone the repo inside WSL, not under `C:\`, otherwise line endings break the scripts. Nobody has tried Windows yet;
please correct this section if something is different.

Do this for every change to `App/`, `Widgets/` or `Shared/`, before the PR. Needs Docker; downloads and builds
go to `$ANIWORLD_LOCAL` (default `~/.cache/aniworld-local`), nothing into the repo.

1. **Logic:** `swift test` (AniworldKit and `Tests/AniworldSyncLogicTests`). New pure logic belongs into a file
   listed in the `AniworldSyncLogic` target, with a test.
2. **Click through (isim):** `scripts/local/isim.sh setup` once, then
   - `scripts/local/isim.sh build` (seconds; working tree including uncommitted changes)
   - `scripts/local/isim.sh ui iphonese "wait 6; taptext Overgeared; wait 5; shot /w/out/a.png"`; commands are
     `wait N`, `taptext <exact text>`, `tap x y` (points; needed for menu items and icons), `drag x1 y1 x2 y2` (points), `shot <file>`, `dump views <file>`. A wrong
     command or missing text stops the script or does nothing, so always look at the screenshots.
     Devices: `iphonese`, `iphone15`, `iphone15promax`, `ipadair11`.
   - `scripts/local/isim.sh preview contM iphonese` for a `#Preview`; the widget previews are in
     `scripts/local/isim/WidgetPreviews.swift.txt`.
   - The tutorial is switched off in the test data (`tutorial.seenRevision` = 999 in the app's preferences plist
     under `~/.cache/aniworld-local/isim/data`); remove the key to test it, or use Einstellungen → Tutorial ansehen.
   - Limits: no HLS (a test video plays instead) and no HLS downloads, toggles inside menus are not drawn, system
     buttons stay English, some SF Symbols are dashed boxes, no real lock screen, cast,
     iCloud or hoster playback. A missing API goes into `scripts/local/isim/IsimShims.swift.txt`; never change
     the app for isim.
3. **Compile with Apple's SDK (xtool):** isim accepts code that Apple's compiler rejects (e.g. "unable to
   type-check this expression in reasonable time"), so run this at least once before the PR.
   - Use the Xcode version of the GitHub build, currently **26.3** with Swift 6.2.4 (`XCODE` and `SWIFT` in the
     script). Newer compilers accept long SwiftUI expressions that 26.3 gives up on. If GitHub moves on, change both
     values and run the setup again.
   - Once: the user downloads `Xcode_26.3_Apple_silicon.xip` with their Apple ID from
     <https://developer.apple.com/download/all/> and accepts the licence (agents never do that), then
     `scripts/local/xtool.sh setup <file.xip>`. The `.xip` can be deleted afterwards.
   - `scripts/local/xtool.sh build` takes about 3 minutes. The IPA is for compile checks and quick tests: the App
     Group is not in its signature, so widgets may stay empty. Releases are only built on GitHub.

Report what was really tested. Chromecast, lock screen, iCloud sync and sideload signature always need a device.

## Announcements

Messages to all users without an app update. Only the repo owner can write them, and only the owner decides to:

1. Create an issue in this repo (author `Emanschi`) with the label `announcement`. The title is the headline, the text
   supports bold, links and lists; pictures and HTML comments are dropped. Everybody can read it, and it is live as soon as
   it has the label, so write it completely first.
2. The app asks at every start and return (at most every 15 minutes, opening the list always asks) and shows it once. Everything up to 30 days old pops
   up, older ones are only listed under Einstellungen → Updates & Neuigkeiten.
3. Close the issue to withdraw it. Later changes to the text only reach the list, they don't pop up again.

Notifications with the app closed are local ones from the background refresh: iOS decides when that runs, often not at all
for sideloaded apps. Real push needs a paid Apple account and a server. Code: `Announcement.swift`, `AnnouncementCenter.swift`.

## Rules

- No third-party dependencies besides SwiftSoup (Core only).
- Write conservative, well-known SwiftUI/AVKit APIs that
  exist in iOS 17 SDK; avoid iOS 18+-only APIs unless guarded with `if #available`.
- Commit your work to your branch with clear messages. Do not push.
