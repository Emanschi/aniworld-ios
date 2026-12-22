# TODO

> Offene Aufgaben müssen laut `AGENTS.md` zuerst vollständig abgearbeitet werden, bevor andere Änderungen vorgenommen werden.

- [x] **1. Review der Gemini-Änderungen & erneute Analyse von `aniworld.to`**
  - Erledigt (2026-12-05): Neue Endpunkte/Parser aus PR #15 sind nötig und gegen die Seite geprüft. Das Gate auf `/r` hängt pro Besucher an `data-redirect-gate-tier` (`none` = direkter 302); laut dxmoc/aniworld-cli#20 entfällt es mit dem Cookie `remember_token` zuverlässig, daher bleibt das optionale Konto. Der Start-Hinweis ist jetzt ein ruhiger Tipp statt „WICHTIGE ÄNDERUNG“.
  - Die Änderungen auf Branch `dev` (PR #15 & PR #16, Commits `095a8b9`..`6b050d4`) durchprüfen: Waren alle Änderungen wirklich nötig? Gegebenenfalls einen Plan für eine optimalere Lösung erstellen.
  - Die Änderungen auf `https://aniworld.to/` selbst noch einmal unabhängig untersuchen.
  - Prüfen, ob die Account-Methode (`remember_token` / optionaler Login gegen das Turnstile-Gate auf `/r`) wirklich notwendig ist oder ob es einen besseren Weg gibt.

- [x] **2. Bugfix: Heruntergeladene Serien offline über die Serienseite ansehen**
  - Erledigt (2026-12-05): Ohne Verbindung baut die Serienseite Staffeln und Folgen aus den Downloads auf (Hinweis „Keine Verbindung“ + „Erneut versuchen“); sobald das Netz zurück ist, lädt sie automatisch die volle Seite.
  - Aktuell zeigt die Serienseite ohne Internetverbindung „Keine Verbindung“ / kein Internet, sodass man heruntergeladene Folgen nur umständlich über die Downloads-Seite starten kann.
  - Heruntergeladene Serien und Episoden sollen auch offline direkt über die Serienseite angezeigt und abgespielt werden können.

- [x] **3. Downloads unabhängig von der App-Instanz in festem lokalem Ordner speichern**
  - Erledigt: Nutzer wählt einmal einen lokalen Ordner (Security-Scoped-Bookmark); Downloads liegen dort unter `AniWorld Downloads/<serie>/<folge>.mp4|.movpkg` samt JSON-Manifest und werden bei jedem Start sowie nach einer Neuinstallation automatisch wieder eingelesen.
  - Aktuell entfernt iOS die im App-Container (`Application Support/Downloads`) gespeicherten Downloads, sobald die Sideload-Signatur abläuft bzw. die App ersetzt wird.
  - Downloads sollen in einem lokalen Ordner auf dem Gerät (nicht iCloud!) immer am selben Ort bzw. mit einer festen, eindeutigen Ordnerstruktur gespeichert werden.
  - Jede App-Instanz soll beim Start / Einrichten aus diesem Ordner lesen und bereits vorhandene Downloads automatisch erkennen und in der App anzeigen.

- [x] **4. Player-Bedienung links auch bei offenem Menü / Intro-&-Outro-Editor ermöglichen**
  - Erledigt (2026-12-05): Links neben jedem Panel Play/Pause, ±10 s und Zeitanzeige; im Intro-/Outro-Editor zusätzlich ±1 s und schwächer abgedunkelt.
  - Wenn im Player das Menü oder speziell das Einstellen von Intro-/Outro-Zeiten geöffnet ist, soll man links weiterhin das Video pausieren/abspielen sowie vor- und zurückspulen können, damit sich Start- und Endzeiten leichter exakt setzen lassen.

- [x] **5. „Fehler melden“ in den Einstellungen**
  - Erledigt (2026-12-05): Eintrag „Fehler melden“ im Abschnitt Info, öffnet die GitHub-Issues-Seite.
  - In den Einstellungen einen Punkt **„Fehler melden“** hinzufügen, der direkt auf die GitHub-Issues-Seite (`https://github.com/Emanschi/aniworld-ios/issues`) verlinkt.

- [x] **6. Bugfix: Unveröffentlichte Folgen (`upcoming` / TBA) sichtbar als „Demnächst“ markieren und sperren (z. B. *Demon's Crest*)**
  - Bei Serien, deren nächste Folgen noch nicht erschienen sind (Testfall: `/anime/demons-crest`), listet das neue AniWorld-Design zukünftige Folgen bereits mit der Klasse `upcoming` (`#episode-nav a.upcoming`, `tr.episode-row.upcoming`, Badge `.badge-upcoming` „DEMNÄCHST“ / `.badge-release` Datum, `— TBA —` statt Hostern).
  - `SeriesParser.parseEpisodes` übernimmt diese Einträge aktuell als normale abspielbare Episoden ohne Namen (nur Folgennummer), was beim Start zu einem Wiedergabefehler führt.
  - Diese unveröffentlichten `.upcoming`-Folgen sollen **nicht ausgeblendet**, sondern sichtbar als **„Demnächst“** (inkl. Erscheinungsdatum, falls vorhanden) markiert, **ausgegraut** und **nicht auswählbar bzw. abspielbar** gemacht werden (auch Autoplay, Downloads und `EpisodeWatcher`/Benachrichtigungen dürfen sie nicht als bereits erschienene Folge werten).
  - Erledigt (2026-12-05): `EpisodeRef.isUpcoming`/`releaseNote` aus `a.upcoming`/`tr.episode-row.upcoming`/`.badge-release`; Folgen ausgegraut mit „DEMNÄCHST“ + Datum, nicht abspiel-/ladbar, von Autoplay, Weiter/Zurück und `EpisodeWatcher` übersprungen.

- [x] **7. Bugfix: Downloads schlagen fehl („Kein abspielbarer Stream“), obwohl Streamen klappt**
  - Erledigt (2026-12-05): Übertragungsfehler werden pro Hoster mit Domain/Code angezeigt, ein Hoster bekommt einen zweiten Versuch (insgesamt bis zu vier), hängende VOE-Spiegel brechen nach 8 s ohne Wiederholung ab. Auf dem Gerät getestet: Downloads laufen wieder. Der eigene Segment-Download als Ausweichweg war nicht nötig.
  - Seit dem aniworld-Update hängt VOE oft an einem nicht erreichbaren Spiegel-Server; übrig bleibt meist nur Vidmoly (HLS). Dessen Download schlägt auf dem Gerät fehl, danach wird Vidmoly für den Job gestrichen und am Ende steht die irreführende Meldung „Kein abspielbarer Stream gefunden“.
  - Den echten Übertragungsfehler pro Hoster sichtbar machen (z. B. „Vidmoly: …“), statt ihn zu überschreiben.
  - Den letzten funktionierenden Hoster bei einem Übertragungsfehler nicht sofort streichen, sondern erneut versuchen.
  - Nicht antwortende Hoster-Spiegel schneller abbrechen, damit der Download-Start nicht eine Minute hängt.
  - Falls der HLS-Download auf dem Gerät grundsätzlich scheitert: eigenen Download der Segmente als Ausweichweg prüfen (erst nach Auswertung des echten Fehlertexts).

- [x] **8. Bugfix: Cover fehlen bei Favoriten und offline bei heruntergeladenen Serien**
  - Erledigt (2026-12-05): Lädt ein gespeichertes Cover nicht, holt die App die aktuelle Adresse und speichert sie im Eintrag (auch beim Öffnen der Serie). Downloads legen das Cover unter `Downloads/Covers` ab (auch nachträglich für vorhandene Downloads); es wird beim Löschen der letzten Folge entfernt. Noch nicht auf dem Gerät getestet.
  - Bei manchen Serien (bei mir die Favoriten) wird auch online kein Cover angezeigt, nur die Anfangsbuchstaben – erst auf der Serienseite erscheint es.
  - Ursache: Favoriten/Weiterschauen speichern noch Cover-Adressen aus dem alten aniworld-Design (`/public/img/cover/…`), die jetzt 404 liefern. Die App holt nur dann eine neue Adresse, wenn gar keine gespeichert ist.
  - Lädt ein gespeichertes Cover nicht, die aktuelle Adresse von der Serienseite holen; beim Öffnen einer Serie die gespeicherten Einträge mit dem neuen Cover aktualisieren.
  - Beim Herunterladen einer Serie das Cover mit speichern, damit es offline (Serienseite, Favoriten, Weiterschauen) angezeigt wird; beim Löschen der letzten Folge wieder entfernen.

- [x] **9. Reste des alten aniworld-Designs (Prüfung vom 2026-12-05)**
  - Erledigt (2026-12-05): Alte Cover-Links werden beim Einlesen gespeicherter Daten (`SeriesSummary`, `WatchSession`, damit auch Downloads und iCloud-Sync) verworfen; `SeriesCover` holt dann das aktuelle Cover und schreibt es zurück. Statistik/Jahresrückblick nutzen `SeriesCover`. Startseiten-Unterzeile liest `.v2-poster__sub`. Core-Tests grün, App nicht auf dem Gerät getestet.
  - Alte Cover-Links (`/public/img/…`, liefern 404) stecken auch in Statistik/Jahresrückblick, Player-Ladebildschirm, Cast-Ansicht, Sperrbildschirm-Cover, Chromecast-Bild und Widget. Beim Start einmal alle gespeicherten alten Cover-Links (Favoriten, Weiterschauen, Downloads, Statistik) entfernen, damit überall das aktuelle Cover geholt wird.
  - Startseite: Die Unterzeile unter den Postern (Genre) bleibt leer, weil die Klasse jetzt `v2-poster__sub` statt `v2-poster__meta` heißt.
  - Geprüft, kein Handlungsbedarf: Konto-Login. Die Login-Seite hat kein „Angemeldet bleiben“ mehr, aber die Anmeldung funktioniert laut Test auf dem Gerät seit Einführung ohne Abmeldungen; der Code ist seitdem unverändert.

- [ ] **10. Downloads: bereits gesehene Folgen nicht laden und geräteübergreifend aufräumen** (enthält Punkt 16)
  - „Ganze Staffel laden“ lädt aktuell auch Folgen, die schon angeschaut wurden. Künftig nur die noch nicht gesehenen Folgen der Staffel laden.
  - Der Button heißt dann „Restliche Folgen laden“ (sobald schon Folgen gesehen sind; sonst weiter „Ganze Staffel laden“) und verschwindet, wenn nichts mehr zu laden ist.
  - Wurden Folgen auf einem anderen Gerät gesehen (per iCloud-Sync), liegen aber auf diesem Gerät noch als Download, sollen sie hier ebenfalls gelöscht werden, wenn „Gesehene Folgen automatisch löschen“ an ist.
  - Ursache (Code geprüft): Gelöscht wird nur im Player beim Verlassen einer Folge. Weder der Sync (`LibraryStore.apply(merged:)`) noch das Markieren als gesehen stößt ein Aufräumen an.
  - Beim Umsetzen beachten: nie die gerade laufende Folge löschen; Folgen, die nach dem Anschauen bewusst neu geladen wurden, behalten (Download-Datum neuer als „gesehen“); laufende/wartende Downloads gesehener Folgen abbrechen; Schwelle vereinheitlichen (gesehen gilt ab 90 % **oder** < 60 s Rest, gelöscht wird bisher nur ab 90 %).

- [ ] **11. Bugfix: Sperrbildschirm-Player wird beim Streamen auf Chromecast nicht aktualisiert**
  - Während auf einen Chromecast gestreamt wird, zeigt der Player auf dem Sperrbildschirm (bzw. im Kontrollzentrum) nicht den aktuellen Zustand des Fernsehers (Position, Play/Pause, Länge).
  - Korrektur zur alten Notiz: Position, Zustand und die Tasten werden im Code **schon** vom Fernseher übernommen (`PlayerViewModel.updateNowPlaying`, seit `94404df`). Die Android-Lösung (`CastAwarePlayer.kt`) behebt ein Problem, das es hier so nicht gibt, und taugt nur als Vergleich.
  - Wahrscheinliche Ursachen, auf dem Gerät zu prüfen: (a) Die lautlose Tonspur, die die App beim Casten wach hält (`SilentAudioKeepAlive`), läuft auch bei Pause weiter bzw. wird von iOS nicht als aktiver Player anerkannt; (b) die App wird im Hintergrund trotzdem angehalten; (c) die Verbindung bleibt auf „verbindet“ stehen, wenn der Fernseher beim Start puffert.
  - Zuerst Zustand/Phase protokollieren und den Fall nachstellen, dann beheben. Zusammen mit Punkt 14 umsetzen.

- [ ] **12. Bugfix: Wechsel von Download auf Streamen findet keinen Hoster**
  - Wechselt man mitten in einer heruntergeladenen Folge auf Streamen, findet die App keinen Hoster. Erst nach Löschen und erneutem Herunterladen der Folge funktioniert es wieder.
  - Ursache (Code geprüft): Der Player nimmt immer zuerst die lokale Datei und leert dabei die Hosterliste. „Erneut versuchen“ und „Anderen Hoster versuchen“ landen deshalb wieder bei derselben Datei; ein defekter Download kann nie auf Streamen ausweichen.
  - Im Optionen-Menü „Online streamen“ / „Download abspielen“ anbieten, Position beibehalten, Hoster frisch laden. Lässt sich die lokale Datei nicht abspielen, bei Verbindung automatisch auf Streamen ausweichen.

- [ ] **13. Bugfix: Heruntergeladene Folge lässt sich nicht auf Chromecast abspielen**
  - Beim Casten einer heruntergeladenen Folge meldet die App, der Stream könne nicht abgespielt werden, weil es den Hoster nicht gibt – obwohl der Hoster existiert.
  - Ursache (Code geprüft): HLS-Downloads (`.movpkg`) sind ein Apple-Format, das der Chromecast nicht versteht. Die App sucht darin eine Playlist und schickt sie an den Fernseher; scheitert der, erscheint die unpassende Hoster-Meldung.
  - MP4-Downloads weiter aus der lokalen Datei streamen; bei HLS-Downloads fürs Casten automatisch den Online-Stream holen (nutzt Punkt 12). Ohne Internet eine verständliche Meldung zeigen.

- [ ] **14. Sperrbildschirm-Anzeige beim Streamen überarbeiten**
  - Die Anzeige auf dem Sperrbildschirm bzw. im Kontrollzentrum beim Streamen (Titel, Cover, Position, Steuerung) prüfen und verbessern. Hängt mit Punkt 11 (Chromecast) zusammen.
  - Gefunden: Beim Puffern gilt die Wiedergabe als laufend, die Zeit läuft also weg; das Cover fehlt offline und wird nach einem fehlgeschlagenen Laden nicht erneut geholt (kein Rückgriff auf das gespeicherte Cover); beim Casten fehlt ein Hinweis auf den Fernseher.

- [ ] **15. Bugfix: Manche Widgets werden nicht richtig angezeigt**
  - Einige Widgets werden falsch oder unvollständig dargestellt. Betroffene Widget-Größen und Inhalte prüfen und korrigieren.
  - Rechnerisch zu hoch für den Platz (Code geprüft, Screenshots vom Gerät fehlen noch): „Weiterschauen“ mittel, sobald ein Eintrag „Nächste Folge“ zeigt (ca. 161 pt bei 158 pt Höhe); „Streak“ klein mit zweizeiligem Hinweis; „Statistik“ groß und „Weiterschauen“ groß auf kleinen iPhones.
  - Getönte/transparente Startbildschirme (ab iOS 18) prüfen: Cover und Farbverläufe sind dafür nicht vorbereitet und können als einfarbige Flächen erscheinen.
  - Cover im Widget werden nie erneuert, wenn sich die Adresse ändert.

- [x] **16. Bugfix: Auf anderem Gerät gesehene Folgen werden nicht gelöscht** – doppelt, vollständig in Punkt 10 enthalten.

- [ ] **17. Bugfix: Helligkeits-/Lautstärke-Wischen löst beim Öffnen von Kontrollzentrum oder Mitteilungen aus**
  - Wischt man vom oberen Bildschirmrand nach unten, um Kontrollzentrum oder Mitteilungen zu öffnen, ändert der Player gleichzeitig Helligkeit bzw. Lautstärke.
  - Zwei Stufen: Wischgesten, die am oberen oder unteren Rand beginnen (Safe Area, mindestens ca. 50 pt), lösen die Steuerung nicht aus. Wird die App während oder kurz nach einer Wischgeste inaktiv (genau das passiert beim Öffnen des Kontrollzentrums), die Geste abbrechen und den Wert von vor der Geste wiederherstellen.
  - Gilt auch für die Fernseher-Lautstärke in der Cast-Ansicht.

- [ ] **18. Player: Bei offenem Seitenmenü den ganzen Player verschieben statt zweiter Steuerung**
  - Öffnet man das Seitenmenü (Optionen, Intro-/Outro-Editor, Folgenliste), erscheint links eine zweite, kleine Steuerung über der normalen (Folge von Punkt 4).
  - Wie auf Android (Commit `24662eb` im Android-Repo) den kompletten Player – Bild, Gesten, Steuerung, Hinweise – in die Fläche links neben dem Menü schieben. Er bleibt dort normal bedienbar, auch während man ein Intro festlegt. Die Zusatzsteuerung und die Abdunklung entfallen.
  - Beachten: Steuerung bleibt bei offenem Menü eingeblendet; die feinen ±1-s-Schritte wandern in den Intro-/Outro-Editor; auf kleinen iPhones (links nur ca. 300 pt) Abstände und obere Leiste verkleinern; im Hochformat das Menü von unten unter dem Bild anzeigen.

- [ ] **19. Player: Intro-Dauer pro Folge bzw. Serie festlegen**
  - Die Länge des manuellen Intro-Sprungs lässt sich nur global in den Einstellungen ändern. Im Intro-/Outro-Menü soll sie zusätzlich für die Folge oder die ganze Serie einstellbar sein. So lassen sich auch Intros überspringen, die in jeder Folge zu einer anderen Zeit starten.
  - Reihenfolge: Folge → Serie → globale Einstellung. Festgelegte Start-/Endzeiten gehen weiter vor.
  - Der Sprung-Button erscheint bisher nur in den ersten 4 Minuten. Ist für die Serie eine eigene Dauer gesetzt, bleibt er mit der Steuerung sichtbar, bis er benutzt wurde.
  - Speicherung mit iCloud-Sync, als eigener optionaler Eintrag. Das Sync-Format wird mit der Android-App geteilt: ältere Versionen müssen die Datei weiter lesen können; Android danach nachziehen. Merge-Tests ergänzen.

- [ ] **20. Datensicherheit: Unlesbare Dateien nicht überschreiben**
  - Kann die App `library.json`, `stats.json` oder die Download-Liste (`index.json`) einmal nicht lesen, startet sie leer und überschreibt die alte Datei beim nächsten Speichern. Favoriten, Verlauf, Statistik bzw. Downloads wären weg.
  - Unlesbare Datei vorher als Kopie sichern, einzelne defekte Einträge überspringen statt alles zu verwerfen und bei der Bibliothek die letzte Sicherung anbieten.

- [ ] **21. Bugfix: Nächste Folge aus der Downloads-Liste überspringt nicht geladene Folgen**
  - Aus „Downloads“ gestartet kennt der Player nur die geladenen Folgen. Sind z. B. Folge 1 und 3 geladen, spielt er nach Folge 1 direkt Folge 3 und behandelt die Liste als ganze Staffel.
  - Online die echte Folgenliste nehmen. Offline zur nächsten geladenen Folge gehen und bei einer Lücke vorher darauf hinweisen.
  - Gleiches Thema: „Nächste Folge“ in „Weiterschauen“ startet offline die bereits gesehene Folge von vorn, statt die nächste geladene Folge zu nehmen.

- [ ] **22. Bugfix: „Ganze Serie als gesehen markieren“ markiert auch noch nicht erschienene Folgen**
  - Beim Markieren der Staffel werden „Demnächst“-Folgen ausgelassen, bei der ganzen Serie nicht. Sie gelten nach Erscheinen als gesehen, und mit Punkt 10 würden sie auch nicht mehr geladen.

- [ ] **23. Player: Unterbrechungen durch Anrufe, Wecker oder Siri behandeln**
  - Die App reagiert nicht auf Audio-Unterbrechungen. Nach einem Anruf bleibt die Folge pausiert, und beim Casten kann die Wachhalte-Tonspur (Punkt 11) stehen bleiben.
  - Nach dem Ende weiterspielen, wenn iOS das vorsieht und vorher abgespielt wurde.

- [ ] **24. Chromecast: Verbindung und Bedienung robuster machen**
  - Kurze WLAN-Aussetzer beenden das Casten nach etwa 20 s; einmal automatisch neu verbinden und an der Position weitermachen.
  - Play/Pause direkt nach dem Start geht verloren, obwohl die Anzeige umschaltet; bis der Fernseher bereit ist, merken und nachholen.
  - Der lokale Streaming-Server wird nie beendet und bleibt nach dem Casten im WLAN erreichbar; beim Beenden schließen. Nach einem WLAN-Wechsel neu starten.
  - Der Server-Start kann die Oberfläche bis zu 2 s blockieren.
  - In der Cast-Ansicht und auf dem Fernseher fehlt teils das Cover (gespeichertes bzw. aktuelles Cover nutzen).

- [ ] **25. Downloads: Löschen und Speicherplatz absichern**
  - Eine Folge, die gerade läuft (auch Bild-in-Bild), lässt sich löschen, was die Wiedergabe abbrechen kann; vorher warnen bzw. erst danach löschen.
  - Ist der Download-Ordner nicht erreichbar, gelten Folgen trotzdem als geladen, und ein Löschen entfernt nur den Listeneintrag (die Datei taucht später wieder auf). Zustand anzeigen und Löschen dann sperren.
  - Vor dem Laden einer Staffel den freien Speicherplatz prüfen.

- [ ] **26. Kleinere Fehler aus der App-Prüfung**
  - „Nächste Folge“ markiert die aktuelle Folge immer als gesehen, auch nach einer Minute. Nur markieren, wenn sie weit genug geschaut wurde.
  - „Erneut versuchen“ im Player benutzt alte Hoster-Links, die abgelaufen sein können; Liste neu laden.
  - Antippen einer Mitteilung öffnet die Serie, ohne auf laufenden Player oder offene Fenster zu achten; wie Widget-Links zurückstellen.
  - Startseite und Serienseite werden nach langer Zeit im Hintergrund nicht aktualisiert; Serienseite hat kein Herunterziehen zum Aktualisieren.
  - Läuft die Anmeldung bei aniworld.to serverseitig ab, zeigen die Einstellungen weiter „Angemeldet“.
  - Während des Pufferns gibt es keine Pause-Taste.
  - Scrubben beim Casten bewegt kurz den lokalen Player mit.

- [ ] **27. App lokal unter Linux bauen (xtool) statt nur auf dem GitHub-Server**
  - Ziel: UI-Code vor dem Release wirklich kompilieren und Test-IPAs ohne GitHub-Minuten bauen. Bisher fällt ein Kompilierfehler in der App erst beim Release-Build auf.
  - Getestet (2026-12-22, xtool 2.0.0-beta.5, Container `swift:6.4`): XcodeGen 2.49.1 lässt sich unter Linux bauen und erzeugt unser Projekt; xtool erkennt Projekt und Schema und löst die Pakete auf. Danach bricht es ab, weil Xcode fehlt. **Ob die App damit wirklich baut, ist noch offen.**
  - Nötig vom User: Xcode 27.1 (`.xip`) mit Apple-ID von developer.apple.com laden und die Lizenz annehmen (geht nicht automatisch). Danach `xtool xcode install --slim <Datei>`. Eine Anmeldung in xtool braucht es nur zum Signieren/Installieren, nicht zum Bauen (noch zu bestätigen).
  - `xtool.yml`: `version: 1`, `project: AniworldIOS.xcodeproj`, `scheme: AniworldIOS`. Bauen mit `xcodegen generate` und `xtool dev build -c release --ipa`. Im Container müssen `USER` und `LOGNAME` gesetzt sein, sonst legt XcodeGen kein Projekt an.
  - Bekanntes Risiko: Release-Builds mit Widget-Erweiterung brechen beim Entfernen der Symbole ab (xtool-Issue 497, offen). Ausweg: Debug-Build oder `STRIP_SWIFT_SYMBOLS=NO` für das Widget. Prüfen: App Group in App **und** Widget-Signatur, App-Icon, Widgets starten auf dem Gerät.
  - Klappt es: Skript für den lokalen Build anlegen und die Schritte in `AGENTS.md` / `CONTRIBUTING-AGENTS.md` festhalten. Der Release-Build bleibt auf GitHub, bis xtool 2.0 stabil ist und eine lokale IPA auf dem Gerät geprüft wurde; Änderungen an der Pipeline nur nach Rückfrage.

- [ ] **28. App lokal testen, bevor sie aufs iPhone kommt (wie bei Android)**
  - Ziel: Agents starten die App selbst, tippen sich durch und prüfen Screenshots, damit kleine Fehler vor dem Test auf dem Gerät auffallen.
  - Apples iOS-Simulator läuft nur auf dem Mac, xtool kann ihn unter Linux nicht starten.
  - Kandidat: [isim](https://github.com/kolabs-dev/isim) 0.36.0 (Apache-2.0), ein Nachbau des Simulators für Linux. Laut Doku baut er Xcode-Projekte ohne Xcode, lässt sich per Skript bedienen, macht Screenshots und zeigt auch Widgets, Mitteilungen und Kontrollzentrum. Junges Projekt von Dritten, daher nur im Container ohne Zugriff auf private Dateien benutzen.
  - Stand: Container und Projektkopie sind vorbereitet, **der Bau unserer App damit ist noch nicht getestet**. SwiftUI ist laut Doku nur zu etwa drei Vierteln abgedeckt. Fehlt etwas in isim, nicht die App dafür umbauen.
  - Geht es: Skript für Bauen, Starten und Screenshots der wichtigsten Seiten (klein, groß, iPad, Widgets) anlegen und in `AGENTS.md` festhalten.
  - Ausweichweg: Test im echten Simulator auf dem GitHub-Mac-Runner. Das Repo ist öffentlich, Standard-Runner sind dafür laut GitHub kostenlos (der Hinweis „privates Repo, 10x“ in `AGENTS.md` ist überholt). Neuer Workflow nur nach Rückfrage.
  - Bleibt immer beim echten Gerät: Chromecast, Sperrbildschirm, iCloud-Sync, Hoster-Wiedergabe, Sideload-Signatur.

## Plan für die nächste Version (0.7.0)

> Aus der Durchsicht der ganzen App vom 2026-12-22. Die Ursachen stammen aus dem Lesen des Codes; was auf dem Gerät geprüft werden muss, steht dabei. Pro Schritt ein eigener Feature-Branch mit PR nach `dev`, Patchnotes im selben Commit.

1. **Lokal bauen und testen (28, 27)** zuerst, damit jeder weitere Schritt vor dem Gerätetest auffällt: erst isim ausprobieren (braucht kein Xcode), dann xtool, sobald die Xcode-Datei da ist. Klappt beides nicht, geht es mit 2 weiter.
2. **Datensicherheit (20)**: klein, verhindert Datenverlust.
3. **Player-Bedienung (17, 18, 19)**: Randgesten, dann Player verschieben, dann Intro-Dauer im selben Menü. 19 ändert das Sync-Format, daher mit Tests in `AniworldSyncLogicTests`.
4. **Download ↔ Streamen ↔ Cast (12, 13)**: 12 zuerst, 13 baut darauf auf.
5. **Downloads aufräumen (22, 10, 21, 25)**: 22 vor 10, damit nicht erschienene Folgen nicht als gesehen gelten; 10 löscht Dateien und braucht Tests für die Auswahl-Logik.
6. **Sperrbildschirm und Cast (11, 14, 23, 24)**: braucht Tests auf iPhone und Chromecast.
7. **Widgets (15)**: am besten mit Screenshots der falsch angezeigten Widgets.
8. **Kleinere Fehler (26)**, danach Test-IPA auf dem Gerät und Release nach Freigabe.
