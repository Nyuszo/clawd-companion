# Clawd Companion für Windows und Linux

Inoffizielles Fanprojekt, nicht von Anthropic. **Auf echtem Windows und Linux noch nicht getestet** – die Programme wurden auf einem Mac kompiliert.

Funktionsumfang kleiner als am Mac: Figur mit allen Arbeitsanimationen, Augen folgen der Maus, Sprechblase, Ziehen, Dunkelmodus der Sprechblase. Kein Activity Center, keine Einstellungsfenster, keine Schnellleiste. Texte nur Deutsch.

## Starten
- **Windows:** ZIP entpacken, `clawdpet.exe` starten. Rechtsklick auf die Figur: Dunkelmodus, Hook-Datei, Beenden.
- **Linux (X11 oder XWayland):** `tar xzf …`, dann `./clawdpet`. Links ziehen, Rechtsklick wechselt hell/dunkel, Mittelklick beendet. Optionen: `--scale 2`, `--light`.

## Mit Claude Code verbinden
Deine Claude-Einstellungen werden nicht verändert. Das Programm schreibt eine eigene Datei:

```bash
./clawdpet hooks-file
```

Danach Claude Code mit dem angezeigten Befehl `claude --settings "<Pfad>"` starten. Wird das Programm verschoben, die Datei neu erstellen. Unter Windows erledigt das der Menüpunkt „Hook-Datei für Claude Code erstellen“.

## Entfernen
Programm beenden und die entpackten Dateien sowie den Ordner `clawdpet` im Benutzer-Konfigurationsordner (`%AppData%` bzw. `~/.config`) und -Cache löschen.

## Selbst bauen
Go 1.22 oder neuer, keine weiteren Pakete: `./build.sh`
