# Übergabe

## Aufbau
- `Sources/`: macOS-App (Swift). `ClawdCore` Logik und Renderer, `ClawdCompanion` Oberfläche, `clawd-hook` Beobachter, `clawd-tests` Tests.
- `ports/`: Windows- und Linux-Version (Go). `ports/assets` wird aus dem macOS-Renderer erzeugt: `ClawdCompanion --sprites ports/assets`.
- `scripts/build.sh` (löscht `dist/` und baut die Mac-Dateien), danach `ports/build.sh`.

## Offen
- Windows und Linux auf echter Hardware prüfen.
- Leerlauf-CPU der Mac-App senken beziehungsweise neu messen.
- Signierung und Notarisierung (benötigt ein Apple-Entwicklerkonto; für Windows ein Codesignatur-Zertifikat).
- Lizenz festlegen. Ohne Lizenzdatei dürfen andere den Code nicht weiterverwenden.
- Name und Figur vor breiter Verbreitung markenrechtlich prüfen.
