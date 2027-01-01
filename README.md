<div align="center">

<img src="App/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png" width="120" alt="AniWorld-App-Icon">

# AniWorld für iOS

**Anime von aniworld.to als native iPhone- und iPad-App, mit eigenem Player, Downloads und Chromecast. Kein Account nötig.**

[![Release](https://img.shields.io/github/v/release/Emanschi/aniworld-ios?label=Version&color=8B5CF6)](https://github.com/Emanschi/aniworld-ios/releases/latest)
[![Build](https://img.shields.io/github/actions/workflow/status/Emanschi/aniworld-ios/build.yml?branch=main&label=Build)](https://github.com/Emanschi/aniworld-ios/actions/workflows/build.yml)
![iOS 17+](https://img.shields.io/badge/iOS-17%2B-black?logo=apple)
![Swift](https://img.shields.io/badge/SwiftUI-Swift%205-F05138?logo=swift&logoColor=white)
[![Lizenz: GPL-3.0](https://img.shields.io/badge/Lizenz-GPL--3.0-blue)](LICENSE)

[**Herunterladen**](https://github.com/Emanschi/aniworld-ios/releases/latest) · [Installation](#installation) · [Funktionen](#funktionen) · [FAQ](#faq) · [Selbst bauen](#selbst-bauen)

</div>

> [!NOTE]
> Inoffizielles Fan-Projekt, nicht mit aniworld.to verbunden. Port des Python-Tools
> [dxmoc/aniworld-cli](https://github.com/dxmoc/aniworld-cli). Danke an die Autoren des Originals.

## Funktionen

| | |
|---|---|
| 🔎 **Entdecken** | Suche mit Genre-Filter, alle Animes von A–Z, Startseite mit neuen und beliebten Serien, Kalender für neue Folgen, Altersfreigabe (FSK) |
| 🎬 **Eigener Player** | Scrubber, Geschwindigkeit, Doppeltipp zum Spulen, Wischen für Helligkeit und Lautstärke, Bild-in-Bild, Hintergrundwiedergabe |
| 📺 **Auf dem Fernseher** | Chromecast und Google TV (auch heruntergeladene Folgen) mit Steuerung am Sperrbildschirm, dazu AirPlay |
| 🌙 **Schlaf-Timer** | Stoppt nach dieser Folge oder nach einer festen Zeit, auch auf dem Fernseher; Standardzeit in den Einstellungen wählbar |
| ⏭️ **Intro überspringen** | Intro-Zeiten pro Folge oder Staffel festlegen oder nur die Intro-Dauer messen, auf Wunsch automatisch überspringen; gegen Ende bietet der Player die nächste Folge an |
| 🌐 **Sprachen & Hoster** | GerDub, GerSub, EngSub; VOE und Vidmoly mit automatischem Fallback und Stream-Prüfung |
| ⬇️ **Downloads** | Folgen oder ganze Staffeln offline speichern, nur im WLAN, die nächsten Folgen automatisch nachladen, gesehene automatisch löschen, optional platzsparend komprimiert |
| ❤️ **Bibliothek** | Favoriten, Weiterschauen-Verlauf mit Fortschritt, Markierung am Cover und auf Wunsch Mitteilung bei neuen Folgen |
| 🧩 **Widgets** | Weiterschauen, Streak und Statistik für den Home-Bildschirm |
| ☁️ **Sync (optional)** | Favoriten, Verlauf, Fortschritt und Einstellungen zwischen iPhone, iPad und [Android](https://github.com/Emanschi/aniworld-android) abgleichen, über iCloud Drive oder deinen eigenen Online-Speicher (WebDAV), oder als Datei übertragen |
| 📊 **Statistiken** | Watchtime, täglicher Streak mit Flammen, Top-Serien und -Genres, Sprachen, Lieblingstage und Fun Facts pro Monat, dazu ein Monatsrückblick zum Durchwischen (wird mit synchronisiert) |
| 🔔 **Updates** | Hinweis auf neue Versionen und „Was ist neu“ nach jedem Update, Ankündigungen bei Störungen, Erinnerung vor dem Ablauf der Signatur |

**Datenschutz:** Kein Account nötig (ein kostenloses aniworld.to-Konto ist optional), keine eigenen Server, kein Tracking. Alles bleibt auf deinem Gerät
bzw. in deinem eigenen Speicher (iCloud Drive oder WebDAV, wenn du das einrichtest). Die App spricht nur mit
aniworld.to, den Hostern, deinem Online-Speicher und für Update-Hinweis und Ankündigungen mit der GitHub-API. Für „Fehler melden“ merkt sie sich die letzten Schritte und Fehler bis zu
7 Tage auf dem Gerät, ohne Serien, Suchbegriffe oder Konto. Gesendet wird davon nur, was du selbst abschickst.

## Installation

Die App ist nicht im App Store. Du lädst eine **IPA** herunter und installierst sie mit einem
Sideloading-Werkzeug, das sie mit deiner (kostenlosen) Apple-ID signiert.

**1. IPA herunterladen:** `AniWorld.ipa` aus dem [neuesten Release](https://github.com/Emanschi/aniworld-ios/releases/latest).

**2. Installieren**, je nach Gerät:

| Werkzeug | Läuft auf | So geht's |
|---|---|---|
| [AltStore](https://altstore.io) / [SideStore](https://sidestore.io) | iPhone (+ einmalig PC) | Quelle hinzufügen, AniWorld installieren. Updates und Signatur-Erneuerung laufen danach in der App. |
| [iloader](https://github.com/nab138/iloader) | Linux, Windows, macOS | iPhone per USB anschließen, mit Apple-ID anmelden, IPA auswählen. Unter Linux muss `usbmuxd` laufen. |
| [Impactor](https://github.com/claration/impactor) | Linux, Windows, macOS | iPhone per USB anschließen, IPA hineinziehen, mit Apple-ID anmelden. Unter Linux muss `usbmuxd` laufen. |
| [Sideloadly](https://sideloadly.io) | Windows, macOS | IPA hineinziehen, Apple-ID eingeben, *Start*. |
| [TrollStore](https://github.com/opa334/TrollStore) | iPhone | IPA öffnen und installieren (nur auf unterstützten iOS-Versionen, keine 7-Tage-Grenze). |

> [!TIP]
> Meldet ein Werkzeug beim Anmelden „HTTP 503“, liegt das nicht an deiner Apple-ID: Apple lehnt seit November
> 2026 einige Werkzeuge ab, u. a. Impactor 2.7.3 und SideStore ([Hintergrund](https://github.com/SideStore/SideStore/issues/1745)).
> Nimm dann iloader ab Version 2.4.5 oder eine neuere Version deines Werkzeugs.

AltStore/SideStore-Quelle:

```
https://github.com/Emanschi/aniworld-ios/releases/latest/download/altstore-source.json
```

<details>
<summary><b>Schritt für Schritt mit iloader</b></summary>

1. Auf der [Release-Seite von iloader](https://github.com/nab138/iloader/releases/latest) die Datei
   für dein System laden: Windows `iloader-windows-x64.exe` (dazu muss iTunes installiert sein), macOS
   `iloader-darwin-universal.dmg`, Linux `iloader-linux-amd64.AppImage` (dazu muss `usbmuxd` laufen).
2. `AniWorld.ipa` aus dem [neuesten Release](https://github.com/Emanschi/aniworld-ios/releases/latest) laden.
3. iPhone per USB anschließen, entsperren und „Diesem Computer vertrauen“ bestätigen.
4. iloader öffnen, mit deiner Apple-ID anmelden (kostenlos reicht), eine eigene IPA importieren und
   `AniWorld.ipa` auswählen.
5. Beim ersten Mal noch Schritt 3 unten erledigen. Updates: einfach die neue IPA genauso installieren.

</details>

**3. Auf dem iPhone freigeben:**
*Einstellungen → Allgemein → VPN & Geräteverwaltung* → deiner Apple-ID vertrauen. Ab iOS 16
zusätzlich *Einstellungen → Datenschutz & Sicherheit → Entwicklermodus* einschalten (Neustart).

**Update:** Die neue IPA einfach über die alte installieren (gleiches Werkzeug, gleiche Apple-ID).
Favoriten, Verlauf und Downloads bleiben erhalten. Die App weist dich auf neue Versionen hin.

<details>
<summary><b>Synchronisierung einrichten (optional)</b></summary>

Die App fragt beim ersten Start danach. Später findest du alles unter *Einstellungen → Synchronisierung*.

**iPhone und iPad über iCloud Drive:** Lege im Dialog in iCloud Drive einen Ordner an
(z. B. „AniWorld“), öffne ihn und tippe auf „Öffnen“. Auf iPad und weiteren Geräten denselben Ordner
wählen. Der oberste iCloud-Drive-Ordner selbst lässt sich nicht auswählen. Die Daten liegen in einem
versteckten Unterordner und werden automatisch abgeglichen.

**Auch mit Android über WebDAV:** Du brauchst einen Online-Speicher, der WebDAV kann, z. B. Nextcloud. Trage auf allen
Geräten dieselbe Adresse, denselben Benutzernamen und denselben Ordner ein, dazu am besten ein eigenes App-Passwort
(Nextcloud: *Einstellungen → Sicherheit*). Das Passwort bleibt im Schlüsselbund des Geräts. Google Drive kann kein WebDAV.

**Von iCloud auf WebDAV umsteigen:** Einfach unter *Speicher wechseln* verbinden. Deine Daten ziehen mit um; stell danach
auch die anderen Geräte um, sonst gleichen sie weiter nur über iCloud ab.

**Ohne gemeinsamen Speicher:** „Daten in Datei speichern“, die Datei aufs andere Gerät schicken und dort „Daten aus
Datei übernehmen“. Das geht auch zwischen iPhone und Android.

Pro Gerät bleiben die Anmeldung, der Download-Ordner und die Downloads.

</details>

## FAQ

<details>
<summary><b>Die App startet nach einer Woche nicht mehr.</b></summary>

Mit einer kostenlosen Apple-ID ist die Signatur nur 7 Tage gültig. Installiere die IPA einfach neu
(deine Daten bleiben erhalten) oder nutze AltStore/SideStore, die die Signatur automatisch erneuern.
Die App erinnert dich auf Wunsch vorher: *Einstellungen → Mitteilungen → Vorher erinnern*.

</details>

<details>
<summary><b>„Nicht vertrauenswürdiger Entwickler“ beim Öffnen</b></summary>

*Einstellungen → Allgemein → VPN & Geräteverwaltung* → deine Apple-ID → *Vertrauen*.

</details>

<details>
<summary><b>Kann ich die IPA direkt mit der GitHub-App installieren?</b></summary>

Nein. iOS installiert nur signierte Apps, dafür brauchst du eines der Werkzeuge oben.

</details>

<details>
<summary><b>Eine Folge lädt nicht oder bricht ab.</b></summary>

Im Player über das Menü einen anderen Hoster oder eine andere Sprache wählen. Die App probiert
Hoster automatisch der Reihe nach durch; manchmal ist ein Hoster vorübergehend nicht erreichbar.

</details>

<details>
<summary><b>Wie bekomme ich „Intro überspringen“?</b></summary>

Im Player unter *Optionen → Intro bearbeiten*:

- **Genaue Zeiten:** Anfang und Ende für eine Folge oder die ganze Staffel festlegen. Der Button erscheint
  dann genau zum Intro (auf Wunsch wird automatisch übersprungen).
- **Nur die Dauer:** Praktisch, wenn das Intro in jeder Folge woanders beginnt. Einmal am Anfang und einmal am
  Ende des Intros tippen, dann für die Folge oder die ganze Serie speichern.

Ohne eigene Angaben springt der Button 85 Sekunden weiter.

</details>

<details>
<summary><b>Kommen Benachrichtigungen zuverlässig?</b></summary>

Die App prüft beim Öffnen und, wenn iOS es zulässt, im Hintergrund. Sideloadete Apps bekommen von
iOS nur selten Hintergrundzeit, daher kommen Benachrichtigungen teils erst beim nächsten Öffnen.

</details>

## Selbst bauen

**Ohne Mac (GitHub Actions):** Die IPA wird nur für Releases gebaut. Ein Tag `vX.Y.Z` auf `main`
baut eine unsignierte IPA und erstellt das Release mit IPA, AltStore-Quelle und den Patchnotes der
Version als Beschreibung. Ein manueller Start über *Run workflow* baut eine Test-IPA (Artefakt
`AniWorld-ipa`) ohne Release. Entwickelt wird auf Feature-Branches (`name/thema`), die per Pull
Request nach `dev` gehen; `dev`, `main`-Pushes, Feature-Branches und Pull Requests starten keine
Pipeline. Der genaue Release-Ablauf steht in [AGENTS.md](AGENTS.md#release-nur-nach-freigabe-durch-den-user).

**Auf dem Mac:** Xcode und [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
./scripts/build-ipa.sh                              # build/AniWorld.ipa (unsigniert)
xcodegen generate && open AniworldIOS.xcodeproj     # zum Entwickeln in Xcode
```

**Unter Linux:** `scripts/local/xtool.sh` baut die App mit Apples SDK, `scripts/local/isim.sh` zeigt sie zum
Durchklicken an. Einrichtung und Grenzen stehen in [CONTRIBUTING-AGENTS.md](CONTRIBUTING-AGENTS.md#local-build-and-test-linux).

**Kern testen (Linux/macOS):** Die Scraping-Logik `AniworldKit` ist ein plattformunabhängiges
Swift-Package.

```sh
swift build && swift test
```

<details>
<summary><b>Projektstruktur</b></summary>

```
Package.swift            Swift-Package AniworldKit (Scraping, Extraktoren, Resolver, Skip-Zeiten)
Sources/AniworldKit/     Kernlogik, plattformunabhängig
Tests/                   Tests mit HTML-/JSON-Fixtures
App/Sources/             SwiftUI-App (Features, Player, Downloads, Sync, Benachrichtigungen, Updates)
Widgets/, Shared/        Widgets und die mit der App geteilten Daten
receiver/                Optionaler eigener Chromecast-Empfänger
App/Resources/           Assets, Patchnotes, Lizenztexte
project.yml              XcodeGen-Spezifikation
altstore-source.json     Vorlage der AltStore/SideStore-Quelle
scripts/                 IPA-Build, Icon, AltStore-Quelle, lokale Test-Werkzeuge (local/)
.github/workflows/       CI: Tests, IPA-Build, Release
```

</details>

## Mitmachen

Fehler und Ideen gerne als [Issue](https://github.com/Emanschi/aniworld-ios/issues). Pull Requests
bitte gegen `dev`.

**Welcher Branch ist was?**

| Branch | Inhalt |
| --- | --- |
| `main` | Der Code des **neuesten öffentlichen Releases**. Wird nur bei einem Release aktualisiert (Merge von `dev`). |
| `dev` | Der **aktuelle Entwicklungsstand**. Hier landen alle fertigen Änderungen vor dem nächsten Release. Er ist nicht als Release geprüft: Er kann zwischendurch nicht kompilieren oder Fehler enthalten. |
| `name/thema` | Feature-Branches für einzelne Aufgaben, kommen per Pull Request nach `dev`. |

Wer die App nur bauen und nutzen will, nimmt `main` bzw. das Release. Wer mitentwickeln will,
zweigt von `dev` ab. Offene Aufgaben stehen im [TODO.md auf `dev`](https://github.com/Emanschi/aniworld-ios/blob/dev/TODO.md). Für Beiträge mit KI-Agents gelten die Regeln in [AGENTS.md](AGENTS.md)
(u. a. Lizenzhinweise und Patchnotes bei jeder sichtbaren Änderung).

## Haftungsausschluss

Dieses Projekt hostet, speichert und verbreitet keine Inhalte. Es ruft ausschließlich öffentlich
erreichbare Seiten von aniworld.to und den dort eingebundenen Hostern auf; für die Inhalte sind deren
Betreiber verantwortlich. Keine Verbindung zu aniworld.to, den Hostern oder Apple. Beachte das in
deinem Land geltende Recht, insbesondere das Urheberrecht. Die Nutzung erfolgt auf eigene
Verantwortung.

## Lizenz

[GPL-3.0](LICENSE), wie das Original [aniworld-cli](https://github.com/dxmoc/aniworld-cli).
Verwendete Fremdsoftware (u. a. SwiftSoup):
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
