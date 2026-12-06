# Sicherheit und Datenschutz

## Was übertragen wird
Ereignisart, Sitzungs-/Aufruf-/Agenten-/Task-ID, Werkzeugname, Dateiname ohne Pfad, Web-Domain, Ordnername des Projekts, Aufgabentitel, Dauer, Fehlerkategorie.

## Was nie den Hook-Prozess verlässt
Prompts, Antworten, Dateiinhalte, Befehle, Suchmuster, Suchanfragen, Fehlertexte, Transkriptpfade, vollständige Pfade, URL-Pfade und -Parameter.

Befehle werden im Hook nur kurz gelesen, um Test/Build zu vermuten, und dann verworfen. Auffällige Dateinamen (`.env`, key, token, secret, credential …) und Dateien in `.ssh`, `.aws`, `.gnupg`, `secrets` werden als „geschützte Datei“ gemeldet. Das ist eine Musterliste, keine Garantie: ein harmlos benannter geheimer Dateiname würde angezeigt. Aufgabentitel mit `/` oder Schlüsselwörtern werden verworfen, sonst unverändert übernommen.

## Schutzmaßnahmen
- Nur Unix-Socket, kein Netzwerk-Listener, keine ausgehenden Verbindungen im Code.
- Größenlimit 4 KB pro Nachricht, höchstens 200 Nachrichten pro Sekunde, Steuer- und Bidi-Zeichen entfernt.
- Empfangene Texte werden nur angezeigt (`Text(verbatim:)`), nie ausgeführt.
- Keine TCC-Rechte, kein sudo, keine Änderung an Claude.app, MCP-Einträgen oder Berechtigungsmodi.
- Verlauf nur im Arbeitsspeicher (max. 100 Einträge je Sitzung).
- Autostart ist aus, bis du ihn aktivierst.

## Hook-Konfiguration
Nur auf ausdrückliche Aktion. Sicherung (0600) vor jeder Änderung unter `~/Library/Application Support/ClawdCompanion/backups`, atomarer Austausch, Abbruch bei gleichzeitiger Änderung oder ungültigem JSON. Die Sicherungen enthalten den vollen Inhalt deiner `settings.json`. Entfernt werden ausschließlich Handler, deren Programm `clawd-hook` des Companion ist.

## Restrisiken
- Jeder Prozess unter deinem Benutzerkonto kann Ereignisse an den Socket schicken und so eine falsche Anzeige erzeugen. Er kann darüber nichts ausführen.
- Das Hook-Programm liegt in einem vom Benutzer beschreibbaren Ordner; wer ihn ändern kann, kann auch deine Claude-Einstellungen ändern.

## Signierung
Ad-hoc signiert. Keine Developer ID, **nicht notarisiert**; `spctl` lehnt die App ab. Sie wurde lokal gebaut und startet deshalb ohne Eingriff in Gatekeeper.

## Lizenz und Marken
Inoffizielles Fanprojekt. Keine Fremdbibliotheken: unter macOS nur Apple-Frameworks, unter Windows und Linux nur die Go-Standardbibliothek. Die Grafiken werden vom eigenen Code gezeichnet, nach den Proportionen des bereitgestellten Designpakets. „Claude“ ist eine Marke von Anthropic. Name und Figur wurden nicht markenrechtlich geprüft; eine Lizenz ist noch nicht festgelegt.

## Windows und Linux
Eigene Umsetzung in `ports/` (Go, nur Standardbibliothek). Sie überträgt noch weniger: keinen Projektordner und keine Aufgabentitel. Die Claude-Einstellungen werden nicht verändert; das Programm schreibt nur eine eigene Hook-Datei, die du mit `claude --settings` lädst. Der Socket liegt in einem Ordner nur für dein Benutzerkonto; unter Windows regeln die Rechte deines Benutzerprofils den Zugriff. Die Gegenstelle am Socket wird dort nicht geprüft. Diese Programme sind auf den Zielsystemen noch nicht getestet.
