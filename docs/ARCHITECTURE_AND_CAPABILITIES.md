# Architektur und Capability Matrix

## Datenweg
Claude Code → Command-Hook (`clawd-hook observe`, Exec-Form, `async`) → Normalisierung und Redaction **im Hook-Prozess** → Unix-Socket (0600, Verzeichnis 0700, UID-Prüfung) → `SessionStore` → `Narrator` / `Director` → `PetRenderer`.

| Baustein | Datei |
|---|---|
| Ereignisformat, Redaction, Klassifikation | `Sources/ClawdCore/Events.swift`, `Normalizer.swift` |
| Reducer (Reihenfolge, Duplikate, Tombstones, Stale) | `SessionStore.swift` |
| Sprechblasentexte DE/EN/HU | `Narrator.swift` |
| IPC | `IPC.swift` |
| Hook-Eintragung (ordnungserhaltendes JSON) | `HookConfig.swift`, `OrderedJSON.swift` |
| Animationsregie und Blick | `Director.swift` |
| Pixel-Renderer (Ebenen, 2×-Raster, Hit-Maske) | `Renderer.swift` |
| Overlay, Hover, Drag, Takt | `Sources/ClawdCompanion/PetController.swift` |
| UI | `Views.swift`, `SettingsView.swift` |

## Entscheidungen
- AppKit + SwiftUI, keine Browser-Engine, keine Fremdbibliotheken.
- Keine GIFs oder Sprite-Frames zur Laufzeit: die Figur wird aus Ebenen gezeichnet; neu gerendert wird nur bei geänderter Pose.
- Ein Wert `presence` steuert jede Requisite. Dadurch ist jedes Öffnen/Schließen an jeder Stelle umkehrbar.
- Takt: 30 Hz bei Aktivität/Nähe, 10 Hz im Leerlauf, 5 Hz im Schlaf, aus bei verborgenem Pet, Sperre oder Ruhezustand.
- Hooks sind `async` (außer `SessionEnd`), geben nichts aus und enden immer mit 0: keine Entscheidung, kein Zusatzkontext.
- `PermissionRequest` trägt keine `tool_use_id`; Zuordnung über Werkzeugname und Zeitstempel.

## Abweichungen vom Paket
- Internes Ereignisformat in camelCase mit Unix-Zeit statt `schemas/activity-event.schema.json` (dort als Vorschlag bezeichnet); zusätzlich `reply_failed`, `question`, `taskTitle`, `redacted`.
- Code-Dateien zeigen standardmäßig das Buch; das Blatt (`read_code`) ist eine Einstellung.
- Das Quellraster ist 97 × 80 statt 96 × 80, damit die Figur exakt achsensymmetrisch ist.

## Capability Matrix (Stand 06.12.2026, Claude Code 2.1.326, Claude Desktop 18.35363.2, macOS 27.2.1 arm64)
| Oberfläche | Status | Nachweis / Einschränkung |
|---|---|---|
| Claude Code, nicht-interaktiv (`claude -p`) | dokumentiert und lokal getestet | echter Lauf, siehe TEST_REPORT |
| Claude Code Terminal interaktiv | dokumentiert, ungetestet | gleiche Hooks |
| Desktop-App, Code-Tab | dokumentiert, ungetestet | laut Hook-Referenz gleiche Ereignisse; erst nach Aktivierung prüfbar |
| IDE-Erweiterungen | dokumentiert, ungetestet | |
| PermissionRequest/-Denied, Subagenten, Tasks | dokumentiert; nur mit Testdaten geprüft | |
| Normaler Chat | nicht unterstützt | nur `claude://claude.ai/new` zum Öffnen |
| Cloud-/Remote-Sitzungen | nicht unterstützt | Hooks dort erreichen diesen Mac nicht |
| Computer-Use-Ziele | nicht verfügbar | Anzeige „unbekannt“ |
| Voice, Quick-Chat in der App | nicht unterstützt | kein Button vorhanden |
| Nutzungslimits | nicht verfügbar | Anzeige „nicht verfügbar“ |
| Konkrete Sitzung per Doppelklick öffnen | nicht unterstützt | öffnet die Claude-App |

## Quellen
- https://code.claude.com/docs/en/hooks
- https://support.claude.com/en/articles/14729294-open-claude-in-your-app-with-a-link
