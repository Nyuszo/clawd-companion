# Clawd Companion 3.1

Ein kleines Desktop-Pet, das zeigt, was Claude Code gerade tut. **Inoffizielles Fanprojekt, nicht von Anthropic** und nicht von Anthropic geprüft oder unterstützt. „Claude“ ist eine Marke von Anthropic.

## Downloads
| System | Datei | Stand |
|---|---|---|
| macOS 14+ (Apple Silicon) | `Clawd-Companion-3.1.0.dmg` | auf einem Mac getestet |
| Windows 10/11 (x86-64) | `ClawdCompanion-windows-amd64.zip` | **ungetestet**, weniger Funktionen |
| Linux X11/XWayland | `ClawdCompanion-linux-amd64.tar.gz` / `-arm64` | **ungetestet**, weniger Funktionen |

Anleitung und Unterschiede für Windows und Linux: [ports/README.md](ports/README.md). Die Anleitung unten gilt für macOS.

## Warum Windows, macOS oder Virenscanner warnen können
Die Downloads sind **nicht mit einem kostenpflichtigen Entwicklerzertifikat signiert** und nicht von Apple notarisiert. Windows SmartScreen („Der Computer wurde durch Windows geschützt“), macOS Gatekeeper („kann nicht geöffnet werden“) und manche Virenscanner warnen deshalb vor unbekannten, unsignierten Programmen. Die Warnung bedeutet: Der Herausgeber ist nicht bestätigt. Sie ist kein Fund einer Schadsoftware, aber auch kein Freispruch. Niemand Unabhängiges hat dieses Projekt geprüft, deshalb versprechen wir keine Sicherheit, sondern zeigen, wie du selbst nachsehen kannst:

- **Quellcode lesen.** Er ist vollständig hier. Keine Fremdbibliotheken, keine Netzwerkverbindungen im Code, nur ein lokaler Socket. Details: [docs/SECURITY_PRIVACY.md](docs/SECURITY_PRIVACY.md).
- **Prüfsumme vergleichen** mit `SHA256SUMS.txt` aus dem Release: `shasum -a 256 <Datei>` (macOS), `sha256sum <Datei>` (Linux), `Get-FileHash <Datei>` (Windows). Das zeigt nur, dass die Datei unverändert ist.
- **Selbst bauen:** `scripts/build.sh` (macOS) bzw. `ports/build.sh` (Windows/Linux).

Wenn du den Download trotzdem starten willst: macOS unter Systemeinstellungen → Datenschutz & Sicherheit → „Dennoch öffnen“, Windows über „Weitere Informationen“ → „Trotzdem ausführen“. Schalte dafür weder Virenscanner noch Gatekeeper ab. Meldet ein Scanner einen konkreten Schädling, führe die Datei nicht aus und eröffne ein Issue.

## Erste Schritte
1. App starten (`~/Applications/Clawd Companion.app`). Das Pet erscheint unten rechts, in der Menüleiste eine Pfote.
2. **Ereignisse aktivieren:** Einstellungen → Integration → *Aktivieren …* (zeigt vorher die genaue Änderung). Ohne diesen Schritt zeigt das Pet keine Claude-Aktivität.
3. Claude Code normal benutzen. Bereits offene Sitzungen übernehmen die Änderung in der Regel automatisch.

## Bedienung
| Aktion | Wirkung |
|---|---|
| Maus in die Nähe | Augen folgen dem Zeiger |
| Hover | kleiner Hüpfer, Schnellleiste |
| Ziehen | verschieben, rastet am Rand ein, Position wird gespeichert |
| Doppelklick | Claude öffnen |
| Rechtsklick / Menüleiste | Menü |
| ⌃⌥⌘C | Pet ein-/ausblenden |

Aussehen: Dunkelmodus (Standard), hell oder System, in den Einstellungen, im Activity Center oder in der Menüleiste. Die schwarze Umrandung der Figur ist abschaltbar.

Schnellleiste: neuer Chat (`claude://claude.ai/new`), Activity Center, Claude öffnen, mehr (neue Code-Sitzung, Ruhemodus, Mini-Modus, Einstellungen).

## Befehle
Deinstallieren (entfernt nur eigene Hooks und Dateien, beliebig oft ausführbar):

```bash
"$HOME/Library/Application Support/ClawdCompanion/uninstall.sh"
```

Mit `--purge` werden auch Einstellungen und Sicherungen entfernt.

Hooks ansehen, prüfen, entfernen:

```bash
"$HOME/Library/Application Support/ClawdCompanion/bin/clawd-hook" config preview
```

```bash
"$HOME/Library/Application Support/ClawdCompanion/bin/clawd-hook" config status
```

```bash
"$HOME/Library/Application Support/ClawdCompanion/bin/clawd-hook" config uninstall
```

Aus dem Quellcode: `scripts/build.sh`, `scripts/install.sh`, `scripts/reset.sh`.

Demo mit klar markierten Beispieldaten (vorher die laufende App beenden):

```bash
open -n -a "Clawd Companion" --args --demo
```

## Grenzen
- Nur lokale Claude-Code-Sitzungen (Terminal, Desktop-Code-Tab, IDE). Normaler Chat, Cloud-Sitzungen, Computer-Use-Ziele, Voice und Nutzungslimits sind nicht angebunden.
- Die Animationen sind Symbole. Das Pet weiß nicht, welche Zeile Claude liest oder wohin Claude „schaut“.
- Ad-hoc signiert, nicht notarisiert (siehe oben zu Warnmeldungen).
