# Regeln für AI-Agents

Diese Regeln gelten für alle Agents (Claude Code, Subagents, andere AI-Tools), die in diesem Repo arbeiten.
Sie kommen vom Repo-Owner (Emanschi) und haben Vorrang vor eigenen Annahmen.

## Git & Push

- Gearbeitet wird auf einem eigenen Feature-Branch, der von `dev` abzweigt, benannt nach Person und
  Thema: `emanschi/<thema>` bzw. `axsel/<thema>` (z. B. `emanschi/streak-erinnerung`). Ein Branch pro
  Aufgabe, kurzlebig halten.
- Nicht direkt auf `dev` oder `main` committen. Feature-Branches kommen per Pull Request nach `dev`;
  vor dem PR `dev` in den Branch mergen und Konflikte dort lösen.
- Fremde Feature-Branches (vom jeweils anderen) nicht ändern, rebasen oder mergen, außer der User sagt es.
- Commits nur **lokal**. Vor jedem `git push` (egal welcher Branch) dem User Bescheid sagen und
  **auf seine ausdrückliche Bestätigung warten**. Eine frühere Freigabe gilt nicht für spätere Pushes.
- Keine Force-Pushes, kein Löschen von Remote-Branches oder Tags, keine Release-Tags (`v*`) ohne Freigabe.
- Commits und Tags nur mit der GitHub-noreply-Adresse der jeweiligen Person, nie mit einer privaten
  E-Mail (`git config user.email` vor dem ersten Commit prüfen): Emanschi
  `176057845+Emanschi@users.noreply.github.com`, Axsel1 `274859569+Axsel1-eins@users.noreply.github.com`.
- `main` wird nur per Merge von `dev` aktualisiert, nachdem der User zugestimmt hat.

## Private Daten (immer!)

- Das Repo ist öffentlich. **Keine privaten Daten committen oder pushen:** keine IP-Adressen, ASN, Standortdaten,
  Cookies, Sitzungs-, Stream- oder Login-Tokens, Passwörter, API-Keys, private E-Mail-Adressen, Namen, Gerätenamen,
  lokale Pfade (`/home/...`) oder Netzwerkdaten des Users.
- Gespeicherte Webseiten als Testdaten (`Tests/AniworldKitTests/Fixtures/`) vor dem Commit prüfen: Hoster und
  aniworld.to schreiben IP, ASN, Sitzungs-IDs und signierte URLs (`?t=…`, `asn=…`, `*_sid`, `hash`) in die Seite.
  Diese Werte durch Beispielwerte ersetzen (IP `203.0.113.x`, ASN `64496`, Token-Platzhalter).
- Vor jedem Commit den Diff auf solche Daten prüfen, auch in Logs, Screenshots und Debug-Ausgaben. Was einmal
  gepusht ist, bleibt im Git-Verlauf öffentlich.
- Externe Dienste (Websuche, APIs) nie mit privaten Daten des Users aufrufen.

## CI / Pipeline

- **Die Pipeline (`.github/workflows/**`, `scripts/build-ipa.sh`, `scripts/update-altstore-source.py`,
  `scripts/release-notes.py`) darf ohne vorherige Rückfrage beim User nicht geändert werden.** Das gilt
  auch für scheinbar kleine Änderungen (Trigger, Runner, Action-Versionen, Caching). Erst fragen, dann
  ändern.
- Eine IPA wird **nur für Releases** gebaut: ein Tag `vX.Y.Z` auf einem Commit von `main`. Pushes auf
  `main`, `dev`, Feature-Branches und Pull Requests starten nichts; geprüft wird vorher lokal (siehe
  „Arbeitsteilung lokal / GitHub“). Ein manueller Start (*Run workflow*) baut nur eine Test-IPA als Artefakt,
  ohne Release; vorher den User fragen.
- Keine neuen Workflows anlegen und keine CI-Läufe auf anderen Branches aktivieren.

## Release (nur nach Freigabe durch den User)

1. Alles für das Release ist per PR auf `dev`; der oberste Eintrag in `App/Resources/PatchNotes.json`
   hat die neue Version.
2. `MARKETING_VERSION` in `project.yml` auf die neue Version setzen (per PR nach `dev`).
3. `dev` nach `main` mergen.
4. Auf `main` den Tag `vX.Y.Z` setzen und pushen. Die Pipeline prüft, dass der Tag auf `main` liegt und
   es Patchnotes für die Version gibt, baut die IPA und erstellt das GitHub-Release mit IPA,
   AltStore-Quelle und den Patchnotes als Beschreibung.
5. Schlägt der Build fehl, entsteht kein Release: Fehler per PR beheben und eine neue Patch-Version
   taggen (Tags nicht löschen oder verschieben).

## Lizenzen & Pflichtangaben (immer!)

- Jede neue Abhängigkeit (Swift Package, Framework), jeder übernommene oder portierte fremde Code,
  jede Schriftart, jedes Bild/Icon oder sonstige Asset von Dritten braucht **im selben Commit**:
  1. einen Eintrag in `LicenseCatalog.items` in `App/Sources/Features/Settings/LicensesView.swift`
     (Name, Verwendung, Copyright, Lizenz, URL),
  2. den vollständigen Lizenztext in `App/Resources/Licenses/<Name>.txt`, wenn die Lizenz die
     Weitergabe des Textes verlangt (z. B. MIT, BSD, Apache-2.0 inkl. NOTICE, GPL),
  3. eine Zeile in `THIRD_PARTY_NOTICES.md`.
- Vorher prüfen, ob die Lizenz mit GPL-3.0 vereinbar ist. Bei Unklarheit oder unbekannter Lizenz:
  nicht einbauen, sondern den User fragen.
- Wird etwas entfernt oder die Version gewechselt, Einträge und Copyright-Jahre mit anpassen.
- Die GPL-Hinweise der App (Copyright, Gewährleistungsausschluss, Link zum Quellcode) und der
  Haftungsausschluss in der Lizenzen-Ansicht bleiben immer erhalten.

## Patchnotes (immer!)

- Jede für Nutzer sichtbare Änderung (neue Funktion, Bugfix, geändertes Verhalten) bekommt **im selben
  Commit** einen kurzen Eintrag auf Deutsch in `App/Resources/PatchNotes.json`, im obersten Eintrag
  (aktuelle bzw. nächste Version). Gibt es für die nächste Version noch keinen Eintrag, oben einen neuen
  anlegen.
- Kurz und verständlich für Nutzer schreiben (ein Satz pro Punkt), keine Dateinamen oder Interna.
- Rein interne Änderungen (Refactoring, Doku, Tests) brauchen keinen Eintrag.
- Die App zeigt diese Notizen nach jedem Update einmal beim ersten Start als Popup an. Bei Versionen mit vielen
  Punkten zusätzlich `highlights` pflegen (höchstens 3 kurze Sätze); der Rest ist dann eingeklappt.
- **Tutorial:** Eine große neue Funktion, die man nicht von selbst findet, bekommt einen Übungsschritt in
  `App/Sources/Features/Tutorial/` (`TutorialStep` mit der nächsthöheren `revision`). Nach dem Update sehen alle nur
  die neuen Schritte. Kleine Änderungen und Bugfixes bekommen keinen. Ändert sich die Bedienung einer geübten
  Funktion, den vorhandenen Schritt anpassen.

## Projekt

- iOS-Port von [dxmoc/aniworld-cli](https://github.com/dxmoc/aniworld-cli), Lizenz GPL-3.0.
- Ziel: eine gut aussehende, funktionierende SwiftUI-App (keine reine CLI-Optik) mit sinnvollem
  Menü und zuverlässigem Media-Player. Favoriten, Weiterschauen-Verlauf und Fortschritt werden lokal
  gespeichert.
- App-Texte auf Deutsch.
- Verteilung als unsignierte IPA zum Sideloaden (Impactor, AltStore, SideStore, Sideloadly).
- Aufbau, Zuständigkeiten und die festen Schnittstellen zwischen Core, UI und Player stehen in
  [CONTRIBUTING-AGENTS.md](CONTRIBUTING-AGENTS.md).

## Arbeitsweise

- **TODO zuerst (Pflicht):** Solange in [TODO.md](TODO.md) offene Punkte stehen, müssen zuerst alle TODO-Punkte vollständig abgearbeitet werden, bevor andere Änderungen gemacht werden.
- **Gemeinsames `TODO.md` auf `dev` (Pflicht):** Das aktuelle [TODO.md](TODO.md) wird auf `dev` geführt. Neue Ideen, Verbesserungsvorschläge und offene Aufgaben, die erledigt werden sollen, kommen per Feature-Branch und PR ins `TODO.md` auf `dev`, damit auch die anderen Contributors daran mitarbeiten können. Vor der Arbeit immer den aktuellen Stand von `dev` holen. Auf `main` landet es erst mit dem nächsten Merge von `dev` (Release); dort wird es nicht separat gepflegt.
- **Desktop-Benachrichtigung bei Regeländerungen (Pflicht):** Sobald ein Agent Regeln in `AGENTS.md` (oder vergleichbare Agenten-Regeln) selbst ändert/ergänzt **oder bemerkt**, dass sich Regeln seit dem letzten Stand geändert haben (z. B. nach einem `git pull`/`fetch` oder beim Session-Start im Vergleich zum vorherigen Stand), muss er den jeweiligen User bzw. Contributor nicht nur im Chat, sondern zwingend zusätzlich über eine Desktop-Benachrichtigung (z. B. `notify-send` unter Linux bzw. eine System-Notification) über die geänderten Regeln informieren, damit nichts Wichtiges übersehen wird.
- Größere Aufgaben werden geplant und auf Sonnet-Subagents verteilt, die bei Bedarf Haiku-Agents für
  mechanische Hilfsarbeiten nutzen. Parallel arbeitende Agents bekommen eigene Worktrees und nur
  getrennte Dateien; ihre Ergebnisse landen im Feature-Branch der Aufgabe, nicht direkt auf `dev`.
- `AniworldKit` lokal mit `swift build` / `swift test` prüfen. UI-Code mit gut bekannten iOS-17-APIs schreiben.
- **Arbeitsteilung lokal / GitHub (Pflicht): lokal prüfen, GitHub veröffentlicht.**
  1. *Beim Entwickeln:* `scripts/local/isim.sh` zum Bedienen und für Screenshots, `swift test` für die Logik.
  2. *Vor jedem PR mit Änderungen an der App:* `scripts/local/xtool.sh build` (rund 3 Minuten). Es kompiliert mit
     Apples SDK und findet Fehler, die isim durchlässt. Schlägt es fehl, gibt es keinen PR.
     - **Immer mit derselben Xcode-Version wie GitHub** (derzeit 26.3, Swift 6.2.4). Ein neuerer Compiler lässt Code
       durch, an dem der Release-Build scheitert (so geschehen beim ersten Build von 0.6.1). Vor jedem Release die
       Version mit dem Schritt „Install tools“ des letzten GitHub-Builds vergleichen; weicht sie ab, erst
       `scripts/local/xtool.sh` umstellen und neu bauen.
     - Gilt für die Agents aller Contributors. Auf dem Mac stattdessen `./scripts/build-ipa.sh` mit derselben
       Xcode-Version, unter Windows in WSL2 (siehe Anleitung). Geht es auf einem Rechner nicht, steht das im PR, und wer
       es kann, holt den Build vor dem Merge nach.
  3. *Release:* nur GitHub, über den Tag auf `main`. Lokale IPAs nie veröffentlichen: xtool ist eine Beta, und in
     der Signatur fehlt die App Group (Widgets können leer bleiben).
  4. Einen manuellen Testbuild auf GitHub nur vorschlagen, wenn etwas an der Signatur oder an Widgets auf dem Gerät
     geprüft werden muss; vorher den User fragen.
  Anleitung und Grenzen in [CONTRIBUTING-AGENTS.md](CONTRIBUTING-AGENTS.md). Ehrlich angeben, was nur lokal und was
  auf dem Gerät getestet ist.
