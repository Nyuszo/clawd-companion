# Testbericht, Version 3.1.0 (6. Dezember 2026)

Testsystem: ein Mac mit Apple Silicon, macOS 27.2, nur Command Line Tools.

## Ausgeführt und bestanden
| Prüfung | Ergebnis |
|---|---|
| macOS-Tests (`clawd-tests`: Ereignisse, Zustände, Datenschutzfilter, Socket, Konfiguration, Choreografie) | 66 von 66 |
| Go-Tests für Windows/Linux (Datenschutzfilter, Befehlserkennung, Zustände, Bildstreifen, Socket und Hook-Datei, X11-Protokoll gegen einen nachgebildeten Server) | bestanden |
| `go vet` für macOS, Windows und Linux | ohne Befund |
| Echte Claude-Code-Sitzung mit Hooks aus einer temporären `--settings`-Datei (macOS) | Start, Prompt, Read erfolgreich und fehlgeschlagen, Antwort, Ende kamen an; keine Dateiinhalte oder vollen Pfade |
| Hooks in einer Kopie der echten `settings.json` eintragen und entfernen | übrige Einträge unverändert, nach dem Entfernen byte-identisch |
| Suche nach Benutzername, lokalen Pfaden und E-Mail in den ausgelieferten Programmen | keine Treffer |
| Darstellung der Szenen und Fenster hell/dunkel | als offline gerenderte Bilder angesehen |

## Leistung (Leerlauf, 5 Minuten, vor der letzten Optimierung)
1,84 % CPU (Ziel unter 1 %, **nicht erreicht**), 59 bis 74 MB RSS.

## Nicht getestet
- Windows und Linux auf echten Systemen
- Bedienung am Bildschirm (Hover, Ziehen, Klick-Durchlässigkeit, Menüs) durch eine automatisierte oder dokumentierte Prüfung
- vollständiger Durchlauf von `uninstall.sh`
- dauerhaft aktivierte Hooks in den echten Claude-Einstellungen
- VoiceOver, mehrere Monitore, Intel-Macs, andere macOS-Versionen
