<div align="center">
  <img src="Assets/Brand/app-icon-1024.png" width="132" alt="Fensterbank-Icon: ein Fenster auf einer Fensterbank">
  <h1>Fensterbank</h1>
  <p><strong>Finder-Fenster samt Tabs ablegen und mit einem Klick zurückholen – über einen Knopf direkt in der Finder-Symbolleiste.</strong></p>

  <p>
    <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-111827?logo=apple&logoColor=white">
    <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white">
    <a href="LICENSE"><img alt="MIT-Lizenz" src="https://img.shields.io/badge/Lizenz-MIT-5B7CFF.svg"></a>
  </p>

  <p><a href="#english">English below</a></p>
</div>

Manche Termine brauchen immer dieselben Ordner: die Unterlagen für eine Verhandlung,
die Folien für eine Präsentation, das Projekt für den Montag. Fensterbank legt ein
Finder-Fenster mit all seinen Tabs als **Arbeitsbereich** ab und stellt es später genau so
wieder her, mit derselben Tab-Reihenfolge, demselben aktiven Tab und auf demselben
Bildschirm.

Bedient wird Fensterbank über einen Knopf in der Symbolleiste jedes Finder-Fensters:

```text
 ┌───────────────┐
 │ Fensterbank ▾ │
 └───────────────┘
   Dieses Fenster sichern
   ───────────────────────
   Wiederherstellen
      Verhandlung Dienstag
      Projekt Muster Pharma
   ───────────────────────
   Arbeitsbereich umbenennen ▸
   Arbeitsbereich löschen ▸
   ───────────────────────
   Fensterbank öffnen …
```

- **Dieses Fenster sichern** legt das Fenster, in dem du klickst, samt Tabs ab. Der
  Arbeitsbereich heißt wie der Ordner, der alle Tabs enthält. Sicherst du denselben Ordner
  noch einmal, ersetzt der neue Stand den alten.
- **Wiederherstellen** öffnet den Arbeitsbereich neben den Fenstern, die schon offen sind.
  Fehlt der Bildschirm, auf dem er gesichert wurde, landet das Fenster auf dem
  Hauptbildschirm. Ein kurzer Hinweis oben rechts sagt das.
- **Arbeitsbereich umbenennen** fragt in einem kleinen Fenster nach dem neuen Namen.
  Dasselbe steht auch im Menü des Fensterbank-Symbols in der Menüleiste.
- **Arbeitsbereich löschen** fragt nach und entfernt dann nur den gespeicherten Eintrag.
  Deine Ordner und Dateien bleiben unberührt.

Dazu gibt es ein Symbol in der Menüleiste und ein Fenster. Dort kannst du Arbeitsbereiche
umbenennen, ansehen und aktualisieren und mehrere Fenster auf einmal sichern.

## Installation

**Mit Homebrew:**

```sh
brew tap 7hdmm9pp2w-code/tap && brew trust 7hdmm9pp2w-code/tap
brew install --cask fensterbank
open -a Fensterbank
```

**Von Hand:**

1. Lade `Fensterbank-<Version>.zip` von den
   [Releases](https://github.com/7hdmm9pp2w-code/fensterbank/releases) und ziehe
   `Fensterbank.app` in den Ordner **Programme**.
2. Fensterbank ist ad hoc signiert und nicht von Apple notarisiert. Die Signatur nennt
   deshalb keine Person, aber macOS blockiert die App beim ersten Öffnen. Öffne dann
   **Systemeinstellungen › Datenschutz & Sicherheit**, scrolle nach unten und wähle bei
   Fensterbank **Dennoch öffnen**. Alternativ hebst du die Sperre im Terminal auf:
   `xattr -dr com.apple.quarantine /Applications/Fensterbank.app`

Dann, gleich ob mit Homebrew oder von Hand:

3. **Finder-Knopf einschalten.** Solange er aus ist, zeigt Fensterbank links unten im
   Fenster „Finder-Knopf ist ausgeschaltet“ mit **Einschalten …**. Das öffnet die Stelle
   in den Systemeinstellungen, an der Finder-Erweiterungen eingeschaltet werden
   (**Allgemein › Anmeldeobjekte & Erweiterungen**). Dort schaltest du Fensterbank ein.
4. Steht der Knopf danach nicht in der Finder-Symbolleiste, wähle im Finder
   **Darstellung › Symbolleiste anpassen …** und ziehe „Fensterbank“ hinein.
5. Beim ersten Sichern fragt macOS, ob Fensterbank den Finder steuern darf
   (**Automation**). Für Fenster mit mehreren Tabs braucht Fensterbank außerdem die
   **Bedienungshilfen** (Systemeinstellungen › Datenschutz & Sicherheit ›
   Bedienungshilfen). Ohne sie lassen sich nur Fenster mit einem Tab sichern.

Weil die Signatur ad hoc ist, erkennt macOS eine neue Version nicht als dieselbe App.
Nach einem Update fragt es deshalb Automation und Bedienungshilfen noch einmal ab. Der
Eintrag der Vorversion unter Bedienungshilfen sähe weiter eingeschaltet aus, gälte aber
nicht mehr, und macOS fragte bei jedem Klick. Deshalb entfernt Fensterbank beim ersten
Start einer neuen Version diesen einen eigenen Eintrag, wenn er nicht mehr gilt. macOS
fragt dann einmal. Andere Einträge fasst Fensterbank nicht an.

Damit der Knopf auch nach einem Neustart sofort reagiert, schalte in den Einstellungen
**Beim Anmelden öffnen** ein. Nötig ist das nicht, denn der Knopf startet Fensterbank bei
Bedarf selbst.

## Was Fensterbank tut und was nicht

- **Alles bleibt auf deinem Mac.** Fensterbank kommt ohne Konto, Cloud, Statistik und
  Netz aus. Die Arbeitsbereiche liegen als JSON unter
  `~/Library/Application Support/Fensterbank/`.
- **Die Finder-Erweiterung ist eingesperrt.** Sie läuft in der Sandbox, beobachtet keine
  Ordner und darf genau eine Datei lesen: die Liste mit Namen und Kennungen der
  Arbeitsbereiche, die die App für sie schreibt (`finder-button.json`). An die
  gespeicherten Arbeitsbereiche mit ihren Pfaden kommt sie nicht heran. Jeder Klick
  wird als `fensterbank://`-Befehl an die App weitergereicht. Nur die App steuert den
  Finder.
- **Tastendrücke gehen nur an den Finder.** Neue Tabs entstehen nur, solange der Finder
  vorne ist. Kein anderes Programm erhält Tastendrücke.
- **Fenster werden nur per Kennung geschlossen**, und zwar nur solche, die gerade gesichert
  wurden. Einen Befehl wie „alle Fenster schließen“ gibt es nicht.
- **Das Protokoll enthält keine Pfade oder Namen**, nur Zahlen und Rollen:

  ```sh
  /usr/bin/log show --last 10m --info --predicate 'subsystem == "io.github.7hdmm9pp2w-code.fensterbank"'
  ```

Wer vorher aswas benutzt hat, bekommt beim ersten Start eine **Kopie** der
aswas-Arbeitsbereiche. Der aswas-Ordner bleibt unverändert.

## Selbst bauen

Du brauchst macOS 14 oder neuer und Xcode 16 oder neuer.

```sh
git clone https://github.com/7hdmm9pp2w-code/fensterbank.git
cd fensterbank
swift test
./Scripts/build-app.sh
open build/Release/Fensterbank.app
```

Das Skript signiert mit dem ersten installierten Zertifikat, ohne Zertifikat ad hoc.
Ein kostenloses „Apple Development“-Zertifikat aus Xcode hat den Vorteil, dass macOS die
Berechtigungen über Neubauten hinweg behält. `Scripts/package-release.sh` baut das
Release universell und ad hoc signiert.

SwiftPM kann keine App-Erweiterung bauen. Deshalb übersetzt das Skript die Erweiterung in
[`FinderSync/`](FinderSync) selbst mit `swiftc`, legt sie nach
`Contents/PlugIns/FensterbankFinderSync.appex` und signiert sie vor der App. Den Ablauf
für ein Release beschreibt [Docs/Release.md](Docs/Release.md).

## Dank

Fensterbank beruht auf **[aswas](https://github.com/x1phyr/aswas)** von
[x1phyr](https://github.com/x1phyr), veröffentlicht unter der MIT-Lizenz. Danke für die
solide Grundlage! Erfassung, Wiederherstellung und Bildschirm-Platzierung stammen von
dort, ebenso die Sorgfalt beim Schließen von Fenstern. Fensterbank ergänzt den
Finder-Knopf, das `fensterbank://`-Schema, das Sichern des vordersten Fensters und eine
robustere Tab-Erfassung unter neueren macOS-Versionen. Was davon allgemein nützt, geht als
Pull Request an aswas zurück.

Die Dokumente unter [Docs/](Docs) stammen größtenteils aus aswas und beschreiben den
gemeinsamen Kern (`AswasCore`).

## Lizenz

[MIT](LICENSE). Der Copyright-Vermerk von aswas bleibt erhalten und reist mit jeder Kopie
der App mit (`Contents/Resources/LICENSE.txt`).

---

<a id="english"></a>

## English

**Fensterbank** (German for *windowsill*) puts a button into the toolbar of every Finder
window. **Save This Window** stores the window and all its tabs as a workspace.
**Restore** brings it back with the same tab order, selected tab and display,
**Rename Workspace** asks for a new name, and **Delete Workspace** removes a saved
entry after asking (your folders are never touched).
A menu bar icon and a library window offer the rest: rename, preview, update, save
several windows at once.

**Install:** download `Fensterbank-<version>.zip` from the
[releases](https://github.com/7hdmm9pp2w-code/fensterbank/releases), move the app to
Applications, and allow it once under *System Settings › Privacy & Security › Open
Anyway* (the build is signed ad hoc and not notarized), or install it with Homebrew:
`brew tap 7hdmm9pp2w-code/tap && brew trust 7hdmm9pp2w-code/tap && brew install --cask fensterbank`. Then click **Turn On…** next to “Finder button
is off” in the app's window. It opens the place in System Settings where Finder
extensions are switched on (*General › Login Items & Extensions*). If the button does
not show up, use Finder's *View › Customize Toolbar…*. Finder Automation is required;
Accessibility is required for windows with several tabs. Because of the ad hoc
signature, macOS asks for both again after each update; on the first launch of a new
version Fensterbank removes its own outdated Accessibility entry, so macOS asks once
instead of on every click.

**Privacy:** everything stays on your Mac. The sandboxed Finder extension watches no
folders and may read exactly one file, the list of workspace names and IDs the app
writes for it; the app does all Finder automation.
Logs contain counts and roles, never paths or names.

**Build:** `swift test && ./Scripts/build-app.sh` (macOS 14+, Xcode 16+). SwiftPM cannot
build app extensions, so the script compiles [`FinderSync/`](FinderSync) with `swiftc`
and embeds and signs it before the app.

**Thanks** to [x1phyr](https://github.com/x1phyr) for
**[aswas](https://github.com/x1phyr/aswas)** (MIT), on which Fensterbank is built.
Generally useful changes go back to aswas as pull requests.

**License:** [MIT](LICENSE).
