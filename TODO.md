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

- [ ] **10. Downloads: bereits gesehene Folgen nicht laden und geräteübergreifend aufräumen**
  - „Ganze Staffel laden“ lädt aktuell auch Folgen, die schon angeschaut wurden. Künftig nur die noch nicht gesehenen Folgen der Staffel laden.
  - Der Button heißt dann z. B. „Restliche Folgen laden“ bzw. „Rest der Staffel laden“ (sobald schon Folgen gesehen sind; sonst weiter „Ganze Staffel laden“).
  - Wurden Folgen auf einem anderen Gerät gesehen (per iCloud-Sync), liegen aber auf diesem Gerät noch als Download, sollen sie hier ebenfalls gelöscht werden (wie bei „Gesehene Folgen automatisch löschen“).

- [ ] **11. Bugfix: Sperrbildschirm-Player wird beim Streamen auf Chromecast nicht aktualisiert**
  - Während auf einen Chromecast gestreamt wird, zeigt der Player auf dem Sperrbildschirm (bzw. im Kontrollzentrum) nicht den aktuellen Zustand des Fernsehers (Position, Play/Pause, Länge).
  - Beim Casten soll die Now-Playing-Anzeige (`NowPlayingController`) Zustand, Position und Länge vom Fernseher übernehmen, und Play/Pause/Spulen vom Sperrbildschirm sollen an den Fernseher gehen.
  - Im Android-Repo bereits behoben (Commit `5dee777`, `CastAwarePlayer.kt`) – als Vorlage nutzen.

- [ ] **12. Bugfix: Wechsel von Download auf Streamen findet keinen Hoster**
  - Wechselt man mitten in einer heruntergeladenen Folge auf Streamen, findet die App keinen Hoster. Erst nach Löschen und erneutem Herunterladen der Folge funktioniert es wieder.
  - Streamen soll auch für heruntergeladene Folgen jederzeit die Hoster neu laden können, ohne dass der Download gelöscht werden muss.

- [ ] **13. Bugfix: Heruntergeladene Folge lässt sich nicht auf Chromecast abspielen**
  - Beim Casten einer heruntergeladenen Folge meldet die App, der Stream könne nicht abgespielt werden, weil es den Hoster nicht gibt – obwohl der Hoster existiert.
  - Heruntergeladene Folgen sollen sich auf den Chromecast streamen lassen (aus der lokalen Datei oder notfalls über den Hoster).

- [ ] **14. Sperrbildschirm-Anzeige beim Streamen überarbeiten**
  - Die Anzeige auf dem Sperrbildschirm bzw. im Kontrollzentrum beim Streamen (Titel, Cover, Position, Steuerung) prüfen und verbessern. Hängt mit Punkt 11 (Chromecast) zusammen.

- [ ] **15. Bugfix: Manche Widgets werden nicht richtig angezeigt**
  - Einige Widgets werden falsch oder unvollständig dargestellt. Betroffene Widget-Größen und Inhalte prüfen und korrigieren.

- [ ] **16. Bugfix: Auf anderem Gerät gesehene Folgen werden nicht gelöscht**
  - Ist eine Folge auf mehreren Geräten heruntergeladen und wird auf einem Gerät angeschaut, bleibt der Download auf den anderen Geräten liegen, obwohl „Gesehene Folgen automatisch löschen“ an ist. Gehört zum dritten Teil von Punkt 10.

- [ ] **17. Bugfix: Helligkeits-/Lautstärke-Wischen löst beim Öffnen von Kontrollzentrum oder Mitteilungen aus**
  - Wischt man vom oberen Bildschirmrand nach unten, um Kontrollzentrum oder Mitteilungen zu öffnen, ändert der Player gleichzeitig Helligkeit bzw. Lautstärke.
  - Wischgesten, die am oberen (und unteren) Bildschirmrand beginnen, sollen die Helligkeits-/Lautstärke-Steuerung nicht auslösen.
