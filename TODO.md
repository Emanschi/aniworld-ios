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

- [x] **10. Downloads: bereits gesehene Folgen nicht laden und geräteübergreifend aufräumen** (enthält Punkt 16)
  - Erledigt (2026-12-22), Auswahl-Logik mit Tests, noch nicht auf dem Gerät getestet: Nur ungesehene, nicht geladene Folgen; aufgeräumt wird nach dem Sync, beim Start und beim Einschalten der Option.
  - „Ganze Staffel laden“ lädt aktuell auch Folgen, die schon angeschaut wurden. Künftig nur die noch nicht gesehenen Folgen der Staffel laden.
  - Der Button heißt dann „Restliche Folgen laden“ (sobald schon Folgen gesehen sind; sonst weiter „Ganze Staffel laden“) und verschwindet, wenn nichts mehr zu laden ist.
  - Wurden Folgen auf einem anderen Gerät gesehen (per iCloud-Sync), liegen aber auf diesem Gerät noch als Download, sollen sie hier ebenfalls gelöscht werden, wenn „Gesehene Folgen automatisch löschen“ an ist.
  - Ursache (Code geprüft): Gelöscht wird nur im Player beim Verlassen einer Folge. Weder der Sync (`LibraryStore.apply(merged:)`) noch das Markieren als gesehen stößt ein Aufräumen an.
  - Beim Umsetzen beachten: nie die gerade laufende Folge löschen; Folgen, die nach dem Anschauen bewusst neu geladen wurden, behalten (Download-Datum neuer als „gesehen“); laufende/wartende Downloads gesehener Folgen abbrechen; Schwelle vereinheitlichen (gesehen gilt ab 90 % **oder** < 60 s Rest, gelöscht wird bisher nur ab 90 %).

- [x] **11. Bugfix: Sperrbildschirm-Player wird beim Streamen auf Chromecast nicht aktualisiert**
  - Umgesetzt (2026-12-22), **auf iPhone und Chromecast zu prüfen**: Stille Tonspur läuft mit voller Lautstärke (bei 0 erkennt iOS sie evtl. nicht als Player), „verbindet“ endet auch beim Puffern, jede Statusmeldung des Fernsehers aktualisiert die Anzeige. Die eigentliche Ursache ist ohne Gerät nicht bewiesen; bleibt der Fehler, zuerst protokollieren.
  - Während auf einen Chromecast gestreamt wird, zeigt der Player auf dem Sperrbildschirm (bzw. im Kontrollzentrum) nicht den aktuellen Zustand des Fernsehers (Position, Play/Pause, Länge).
  - Korrektur zur alten Notiz: Position, Zustand und die Tasten werden im Code **schon** vom Fernseher übernommen (`PlayerViewModel.updateNowPlaying`, seit `94404df`). Die Android-Lösung (`CastAwarePlayer.kt`) behebt ein Problem, das es hier so nicht gibt, und taugt nur als Vergleich.
  - Wahrscheinliche Ursachen, auf dem Gerät zu prüfen: (a) Die lautlose Tonspur, die die App beim Casten wach hält (`SilentAudioKeepAlive`), läuft auch bei Pause weiter bzw. wird von iOS nicht als aktiver Player anerkannt; (b) die App wird im Hintergrund trotzdem angehalten; (c) die Verbindung bleibt auf „verbindet“ stehen, wenn der Fernseher beim Start puffert.
  - Zuerst Zustand/Phase protokollieren und den Fall nachstellen, dann beheben. Zusammen mit Punkt 14 umsetzen.

- [x] **12. Bugfix: Wechsel von Download auf Streamen findet keinen Hoster**
  - Erledigt (2026-12-22), noch nicht auf dem Gerät getestet: „Quelle“ im Optionen-Menü und automatischer Wechsel auf den Online-Stream bei defektem Download.
  - Wechselt man mitten in einer heruntergeladenen Folge auf Streamen, findet die App keinen Hoster. Erst nach Löschen und erneutem Herunterladen der Folge funktioniert es wieder.
  - Ursache (Code geprüft): Der Player nimmt immer zuerst die lokale Datei und leert dabei die Hosterliste. „Erneut versuchen“ und „Anderen Hoster versuchen“ landen deshalb wieder bei derselben Datei; ein defekter Download kann nie auf Streamen ausweichen.
  - Im Optionen-Menü „Online streamen“ / „Download abspielen“ anbieten, Position beibehalten, Hoster frisch laden. Lässt sich die lokale Datei nicht abspielen, bei Verbindung automatisch auf Streamen ausweichen.

- [x] **13. Bugfix: Heruntergeladene Folge lässt sich nicht auf Chromecast abspielen**
  - Erledigt (2026-12-22), noch nicht mit einem Chromecast getestet: HLS-Downloads werden fürs Casten online geladen.
  - Beim Casten einer heruntergeladenen Folge meldet die App, der Stream könne nicht abgespielt werden, weil es den Hoster nicht gibt – obwohl der Hoster existiert.
  - Ursache (Code geprüft): HLS-Downloads (`.movpkg`) sind ein Apple-Format, das der Chromecast nicht versteht. Die App sucht darin eine Playlist und schickt sie an den Fernseher; scheitert der, erscheint die unpassende Hoster-Meldung.
  - MP4-Downloads weiter aus der lokalen Datei streamen; bei HLS-Downloads fürs Casten automatisch den Online-Stream holen (nutzt Punkt 12). Ohne Internet eine verständliche Meldung zeigen.

- [x] **14. Sperrbildschirm-Anzeige beim Streamen überarbeiten**
  - Umgesetzt (2026-12-22), noch nicht auf dem Gerät getestet: Zeit steht beim Puffern, gespeichertes Cover, erneuter Versuch nach Fehlern, Gerätename beim Casten.
  - Die Anzeige auf dem Sperrbildschirm bzw. im Kontrollzentrum beim Streamen (Titel, Cover, Position, Steuerung) prüfen und verbessern. Hängt mit Punkt 11 (Chromecast) zusammen.
  - Gefunden: Beim Puffern gilt die Wiedergabe als laufend, die Zeit läuft also weg; das Cover fehlt offline und wird nach einem fehlgeschlagenen Laden nicht erneut geholt (kein Rückgriff auf das gespeicherte Cover); beim Casten fehlt ein Hinweis auf den Fernseher.

- [x] **15. Bugfix: Manche Widgets werden nicht richtig angezeigt**
  - Erledigt (2026-12-22), in isim auf dem kleinen iPhone geprüft; der getönte Stil ist nur auf dem Gerät prüfbar.
  - Einige Widgets werden falsch oder unvollständig dargestellt. Betroffene Widget-Größen und Inhalte prüfen und korrigieren.
  - Rechnerisch zu hoch für den Platz (Code geprüft, Screenshots vom Gerät fehlen noch): „Weiterschauen“ mittel, sobald ein Eintrag „Nächste Folge“ zeigt (ca. 161 pt bei 158 pt Höhe); „Streak“ klein mit zweizeiligem Hinweis; „Statistik“ groß und „Weiterschauen“ groß auf kleinen iPhones.
  - Getönte/transparente Startbildschirme (ab iOS 18) prüfen: Cover und Farbverläufe sind dafür nicht vorbereitet und können als einfarbige Flächen erscheinen.
  - Cover im Widget werden nie erneuert, wenn sich die Adresse ändert.

- [x] **16. Bugfix: Auf anderem Gerät gesehene Folgen werden nicht gelöscht** – doppelt, vollständig in Punkt 10 enthalten.

- [x] **17. Bugfix: Helligkeits-/Lautstärke-Wischen löst beim Öffnen von Kontrollzentrum oder Mitteilungen aus**
  - Erledigt (2026-12-22), noch nicht auf dem Gerät getestet.
  - Wischt man vom oberen Bildschirmrand nach unten, um Kontrollzentrum oder Mitteilungen zu öffnen, ändert der Player gleichzeitig Helligkeit bzw. Lautstärke.
  - Zwei Stufen: Wischgesten, die am oberen oder unteren Rand beginnen (Safe Area, mindestens ca. 50 pt), lösen die Steuerung nicht aus. Wird die App während oder kurz nach einer Wischgeste inaktiv (genau das passiert beim Öffnen des Kontrollzentrums), die Geste abbrechen und den Wert von vor der Geste wiederherstellen.
  - Gilt auch für die Fernseher-Lautstärke in der Cast-Ansicht.

- [x] **18. Player: Bei offenem Seitenmenü den ganzen Player verschieben statt zweiter Steuerung**
  - Erledigt (2026-12-22), in isim im Querformat geprüft.
  - Öffnet man das Seitenmenü (Optionen, Intro-/Outro-Editor, Folgenliste), erscheint links eine zweite, kleine Steuerung über der normalen (Folge von Punkt 4).
  - Wie auf Android (Commit `24662eb` im Android-Repo) den kompletten Player – Bild, Gesten, Steuerung, Hinweise – in die Fläche links neben dem Menü schieben. Er bleibt dort normal bedienbar, auch während man ein Intro festlegt. Die Zusatzsteuerung und die Abdunklung entfallen.
  - Beachten: Steuerung bleibt bei offenem Menü eingeblendet; die feinen ±1-s-Schritte wandern in den Intro-/Outro-Editor; auf kleinen iPhones (links nur ca. 300 pt) Abstände und obere Leiste verkleinern; im Hochformat das Menü von unten unter dem Bild anzeigen.

- [x] **19. Player: Intro-Dauer pro Folge bzw. Serie festlegen**
  - Erledigt (2026-12-22) samt Merge-Tests. **Android muss das neue, optionale Feld `introLengths` noch nachziehen.**
  - Die Länge des manuellen Intro-Sprungs lässt sich nur global in den Einstellungen ändern. Im Intro-/Outro-Menü soll sie zusätzlich für die Folge oder die ganze Serie einstellbar sein. So lassen sich auch Intros überspringen, die in jeder Folge zu einer anderen Zeit starten.
  - Reihenfolge: Folge → Serie → globale Einstellung. Festgelegte Start-/Endzeiten gehen weiter vor.
  - Der Sprung-Button erscheint bisher nur in den ersten 4 Minuten. Ist für die Serie eine eigene Dauer gesetzt, bleibt er mit der Steuerung sichtbar, bis er benutzt wurde.
  - Speicherung mit iCloud-Sync, als eigener optionaler Eintrag. Das Sync-Format wird mit der Android-App geteilt: ältere Versionen müssen die Datei weiter lesen können; Android danach nachziehen. Merge-Tests ergänzen.

- [x] **20. Datensicherheit: Unlesbare Dateien nicht überschreiben**
  - Erledigt (2026-12-22) mit Tests.
  - Kann die App `library.json`, `stats.json` oder die Download-Liste (`index.json`) einmal nicht lesen, startet sie leer und überschreibt die alte Datei beim nächsten Speichern. Favoriten, Verlauf, Statistik bzw. Downloads wären weg.
  - Unlesbare Datei vorher als Kopie sichern, einzelne defekte Einträge überspringen statt alles zu verwerfen und bei der Bibliothek die letzte Sicherung anbieten.

- [x] **21. Bugfix: Nächste Folge aus der Downloads-Liste überspringt nicht geladene Folgen**
  - Erledigt (2026-12-22) mit Tests: Online die echte Folgenliste, offline nur die direkt folgende geladene Folge, bei einer Lücke ein Hinweis.
  - Aus „Downloads“ gestartet kennt der Player nur die geladenen Folgen. Sind z. B. Folge 1 und 3 geladen, spielt er nach Folge 1 direkt Folge 3 und behandelt die Liste als ganze Staffel.
  - Online die echte Folgenliste nehmen. Offline zur nächsten geladenen Folge gehen und bei einer Lücke vorher darauf hinweisen.
  - Gleiches Thema: „Nächste Folge“ in „Weiterschauen“ startet offline die bereits gesehene Folge von vorn, statt die nächste geladene Folge zu nehmen.

- [x] **22. Bugfix: „Ganze Serie als gesehen markieren“ markiert auch noch nicht erschienene Folgen**
  - Erledigt (2026-12-22).
  - Beim Markieren der Staffel werden „Demnächst“-Folgen ausgelassen, bei der ganzen Serie nicht. Sie gelten nach Erscheinen als gesehen, und mit Punkt 10 würden sie auch nicht mehr geladen.

- [x] **23. Player: Unterbrechungen durch Anrufe, Wecker oder Siri behandeln**
  - Umgesetzt (2026-12-22), noch nicht auf dem Gerät getestet.
  - Die App reagiert nicht auf Audio-Unterbrechungen. Nach einem Anruf bleibt die Folge pausiert, und beim Casten kann die Wachhalte-Tonspur (Punkt 11) stehen bleiben.
  - Nach dem Ende weiterspielen, wenn iOS das vorsieht und vorher abgespielt wurde.

- [x] **24. Chromecast: Verbindung und Bedienung robuster machen**
  - Umgesetzt (2026-12-22), noch nicht mit einem Chromecast getestet: bis zu vier neue Verbindungsversuche, Befehle werden nachgeholt, Server startet im Hintergrund und endet mit dem Casten, neue Adresse nach WLAN-Wechsel.
  - Kurze WLAN-Aussetzer beenden das Casten nach etwa 20 s; einmal automatisch neu verbinden und an der Position weitermachen.
  - Play/Pause direkt nach dem Start geht verloren, obwohl die Anzeige umschaltet; bis der Fernseher bereit ist, merken und nachholen.
  - Der lokale Streaming-Server wird nie beendet und bleibt nach dem Casten im WLAN erreichbar; beim Beenden schließen. Nach einem WLAN-Wechsel neu starten.
  - Der Server-Start kann die Oberfläche bis zu 2 s blockieren.
  - In der Cast-Ansicht und auf dem Fernseher fehlt teils das Cover (gespeichertes bzw. aktuelles Cover nutzen).

- [x] **25. Downloads: Löschen und Speicherplatz absichern**
  - Erledigt (2026-12-22), noch nicht auf dem Gerät getestet: Laufende Folge wird erst nach dem Schließen gelöscht, ohne erreichbaren Ordner wird nichts gelöscht, unter 500 MB frei startet kein Download.
  - Eine Folge, die gerade läuft (auch Bild-in-Bild), lässt sich löschen, was die Wiedergabe abbrechen kann; vorher warnen bzw. erst danach löschen.
  - Ist der Download-Ordner nicht erreichbar, gelten Folgen trotzdem als geladen, und ein Löschen entfernt nur den Listeneintrag (die Datei taucht später wieder auf). Zustand anzeigen und Löschen dann sperren.
  - Vor dem Laden einer Staffel den freien Speicherplatz prüfen.

- [x] **26. Kleinere Fehler aus der App-Prüfung**
  - Erledigt (2026-12-22) bis auf einen Rest: „Angemeldet“ verschwindet nur, wenn das Anmelde-Cookie abgelaufen ist. Beendet der Server die Sitzung vorher, merkt die App es nicht.
  - „Nächste Folge“ markiert die aktuelle Folge immer als gesehen, auch nach einer Minute. Nur markieren, wenn sie weit genug geschaut wurde.
  - „Erneut versuchen“ im Player benutzt alte Hoster-Links, die abgelaufen sein können; Liste neu laden.
  - Antippen einer Mitteilung öffnet die Serie, ohne auf laufenden Player oder offene Fenster zu achten; wie Widget-Links zurückstellen.
  - Startseite und Serienseite werden nach langer Zeit im Hintergrund nicht aktualisiert; Serienseite hat kein Herunterziehen zum Aktualisieren.
  - Läuft die Anmeldung bei aniworld.to serverseitig ab, zeigen die Einstellungen weiter „Angemeldet“.
  - Während des Pufferns gibt es keine Pause-Taste.
  - Scrubben beim Casten bewegt kurz den lokalen Player mit.

- [x] **27. App lokal unter Linux bauen (xtool) statt nur auf dem GitHub-Server**
  - Erledigt (2026-12-22): `scripts/local/xtool.sh` baut die ganze App samt Widgets mit Xcode 27.1 und xtool 2.0.0-beta.5 in rund 3 Minuten. Anleitung in `CONTRIBUTING-AGENTS.md`. Er hat gleich einen Fehler gefunden, an dem sonst erst der Release-Build gescheitert wäre.
  - Nachtrag (2026-12-23): Der erste Release-Build von 0.6.1 scheiterte trotzdem, weil lokal Xcode 27.1 lief und auf GitHub 26.3. xtool nutzt jetzt 26.3 und stellt den Fehler nach; `RootView` ist in Abschnitte aufgeteilt.
  - Ohne unsere beiden Wrapper-Skripte klappt es mit der Beta nicht (leere Dateiliste bei `libtool`, Absturz von `strip` beim Widget, xtool-Issue 497). Bei einer neuen xtool-Version prüfen, ob sie noch nötig sind.
  - Offen: Die App Group fehlt in der Signatur der lokalen IPA, Widgets bleiben damit evtl. leer; und die IPA lief noch auf keinem Gerät. Releases baut deshalb weiter GitHub.

- [x] **28. App lokal testen, bevor sie aufs iPhone kommt (wie bei Android)**
  - Erledigt (2026-12-22) mit [isim](https://github.com/kolabs-dev/isim) 0.36.0 im Container: `scripts/local/isim.sh` baut die App, bedient sie per Skript und macht Screenshots, auch von Widgets. Anleitung in `CONTRIBUTING-AGENTS.md`.
  - Grenzen: HLS-Streams laufen nicht (Testvideo), einige Symbole fehlen, und isim übersieht Fehler, die Apples Compiler meldet. Fehlt etwas in isim, nicht die App dafür umbauen.
  - Bleibt immer beim echten Gerät: Chromecast, Sperrbildschirm, iCloud-Sync, Hoster-Wiedergabe, Sideload-Signatur.

- [x] **29. Erinnerung vor dem Ablauf der Sideload-Signatur**
  - Erledigt (2026-12-22) mit Tests, Mitteilung noch nicht auf dem Gerät getestet: optional, 1 Tag vorher (bis zu 7 einstellbar), nicht nachts.
  - Das Datum steht im Profil der installierten App. Beim Erneuern in AltStore/SideStore ohne Neuinstallation bleibt dort vermutlich das alte stehen, dafür gibt es einen Knopf in den Einstellungen.

- [x] **31. Laden und Löschen umschaltbar: alle Folgen oder nur restliche bzw. gesehene**
  - Erledigt (2026-12-22): Ein kleiner Pfeil neben „laden“ und „löschen“ schaltet um, die Wahl wird gemerkt. Serienmenü und Downloads-Liste können ebenfalls nur Gesehenes löschen.

- [x] **32. Bedienung aus Nutzersicht: Nachladen, neue Folgen, Einstellungen, Tutorial**
  - Automatisch nachladen (Einstellungen → Downloads: pro Serie fragen / immer / aus, 1–10 Folgen): Gesehene werden gelöscht, die nächsten im WLAN geladen. Frage beim Laden mehrerer Folgen, Schalter im Menü der Serie.
  - Markierung „Neue Folge“ am Cover der Favoriten, auch ohne Mitteilungen.
  - „Nächste Folge“ am Ende einer Serie startet nicht mehr die letzte Folge neu.
  - Downloads auf der Startseite, „i“ zur Serie in „Weiterschauen“, Haken in der Folgenliste des Players, deutsche Systemknöpfe.
  - Einstellungen in Bereiche aufgeteilt, „Was ist neu“ mit Kurzfassung.
  - „Outro überspringen“ samt Einstellungen und der globale Intro-Sprung sind entfallen; in den letzten 10 % einer Folge (höchstens 5 Minuten) bietet eine Karte die nächste an. Die Outro-Felder bleiben im Sync-Format, weil Android sie nutzt.
  - Tutorial mit Übungsserie, überspringbar; nach späteren Updates nur neue Schritte.
  - Auf dem Gerät noch prüfen: Nachladen im Hintergrund, Schalter im Serienmenü, deutsche Systemknöpfe.

- [x] **33. Intro-Dauer messen, Einstellungen im Sync, Erinnerung rückt nach**
  - Intro-Dauer: Start und Ende antippen, die Sekunden werden eingetragen.
  - Sync: Optionales Feld `settings` in der Gerätedatei (`Schlüssel → {value, updatedAt}`, letzte Änderung gewinnt, `SettingsMerge.swift`). Neue Einstellungen in `SettingsStore.synced` eintragen. Android gleicht das Feld seit 0.2.0 ebenfalls ab.
  - Nicht im Sync, weil gerätebezogen: Anmeldung, Download-Ordner, Nachladen einzelner Serien.
  - Neuer Sideload: Die App erkennt das neue Ablaufdatum beim ersten Öffnen. Ohne Öffnen kommt die alte Erinnerung noch einmal.

- [x] **34. Widgets nach dem Installieren mit iloader leer, Startseite ohne Hinweis bei gestörtem aniworld.to**
  - Ursache Widgets: iloader benennt die App Group in `group.<Bundle-ID>.<Team>` um und schreibt den neuen Namen nicht in die Info.plist. Die App liest ihn jetzt aus `embedded.mobileprovision` (`ProvisionedAppGroups.swift`).
  - Startseite ohne Reihen gilt als Fehler, mit neuem Versuch beim nächsten Öffnen der App.
  - Am 2026-12-23 vom Nutzer auf dem iPhone geprüft (nach iloader), ebenso der Streak aus Punkt 35.

- [x] **35. Streak nur für wirklich geschaute Folgen**
  - Eine Folge zählt ab 90 % Position, wenn mindestens 70 % (ohne übersprungenes Intro) wirklich gelaufen sind (`EpisodeWatchProgress.swift`). Jede Stelle zählt einmal, frühere Sitzungen der letzten 30 Tage zählen mit. Gilt auch für „beendete Folgen“ in der Statistik. Android nutzt dieselbe Regel seit 0.2.0.

- [ ] **36. Beobachten: Startseite leer, Suche mit Fehler 404 (offizielles 0.6.1, 2026-12-23)**
  - Trat mehrmals auf und verschwand von selbst: Dieselbe IPA lief kurz danach wieder, im Log des iPhones waren alle 31 Antworten 200. Es liegt also nicht am Build und nicht an SwiftSoup (trotzdem jetzt fest auf 2.15.1, damit Test und Release gleich sind).
  - Vermutung: aniworld.to bzw. dessen Schutz (DDoS-Guard) antwortet zeitweise anders. Nicht belegt.
  - Beim nächsten Mal: Bild der Fehlermeldung mit der kleinen Zeile darunter machen, dann prüfen, ob es nach dem Beenden und Neustarten der App weg ist. Zeigt sich ein Muster, kann die App von selbst mit einer neuen Verbindung nachfragen.

- [x] **37. „Fehler melden“ mit Bericht der App**
  - Letzte 100 Schritte und Fehler, höchstens 7 Tage, nur auf dem Gerät (`EventLog.swift`). Der Nutzer sieht den Bericht und schickt ihn selbst als GitHub-Issue ab. Bewusst kein automatisches Senden: Das bräuchte eine Zustimmung und einen Schlüssel in der App.
  - Neue Schritte mit `EventLog.shared.add("…")` eintragen. Der Text ist ein `StaticString`, damit keine Titel oder Suchbegriffe hineinkommen.

- [ ] **38. Sync zwischen iPhone/iPad und Android**
  - Stand: Android 0.2.0 gleicht über WebDAV (z. B. Nextcloud), einen Ordner oder eine Datei ab und schreibt dasselbe Format wie iOS (`.aniworld-sync/devices/<deviceID>.json`, Schema 1). iOS kann nur einen Ordner wählen, gedacht für iCloud Drive. Es fehlt also der gemeinsame Speicher, nicht das Format.
  - WebDAV in iOS: Adresse, Benutzername, App-Passwort und Ordner eingeben, Verbindung prüfen, Nextcloud-Adresse selbst finden. Vorlage ist `WebDavStore.kt` im Android-Repo. Nur https, Weiterleitungen nicht folgen, Passwort nur im Schlüsselbund, nie im Sync und nie in „Fehler melden“.
  - Dafür `LibrarySyncService` vom Ordner lösen: ein Protokoll für Lesen und Schreiben, dahinter Ordner oder WebDAV.
  - Sicherung als Datei exportieren und importieren, im selben Format wie Android. Hilft ohne eigenen Speicher, beim Umzug auf ein neues Gerät und vor einer Neuinstallation.
  - iOS liest strenger als Android: Ein unlesbarer Eintrag, z. B. in den Favoriten, verwirft die ganze Datei des anderen Geräts ohne Meldung. Einzelne Einträge überspringen (`lossyArray`/`lossyDictionary`) und unlesbare Dateien anzeigen.
  - Texte anpassen, die nur iCloud nennen: Einrichtung, Einstellungen, Rückfrage bei unterschiedlichen Ständen, README.
  - Tests: bereinigte Beispieldateien von iOS und Android in beiden Apps einlesen, WebDAV gegen einen Testserver. Danach auf echten Geräten in beide Richtungen prüfen: Favoriten, Fortschritt, Löschen, Einstellungen, Statistik.

- [ ] **30. Idee für viel später (unwichtig): Englische Übersetzung der App**
  - Inhalte gäbe es: In einer Stichprobe vom 2026-12-22 (24 Serien von der Startseite, jeweils Staffel 1) hatten 21 englische Untertitel. Das sind bekannte und neue Serien, bei älteren kann es weniger sein.
  - Dagegen spricht: Die Beschreibungen auf aniworld.to sind deutsch, die Seite richtet sich an deutsche Nutzer. Erst angehen, wenn jemand danach fragt.
  - Umfang: alle App-Texte in einen String-Katalog, Widgets und Mitteilungen, Patchnotes zweisprachig, dazu README und Anleitungen im Repo.

## Version 0.6.1

> Fertig: Punkte 10–29 und 31–33. Test-IPA am 2026-12-23 vom Nutzer auf dem iPhone getestet und freigegeben. Offen nach dem Release: Widgets aus der Release-IPA ansehen (die lokale Test-IPA kann sie nicht zuverlässig zeigen).

## Version 0.6.2

> Fertig und auf dem iPhone geprüft: Punkte 34, 35 und 37. Offen zum Beobachten: 36. Dazu der Neuigkeiten-Text für AltStore/SideStore.
