import Foundation

public enum Language: String, CaseIterable, Codable {
    case de, en, hu
    public func pick(_ de: String, _ en: String, _ hu: String) -> String {
        switch self {
        case .de: return de
        case .en: return en
        case .hu: return hu
        }
    }
}

public struct Narration: Equatable {
    public var title: String
    public var detail: String?
    public var important: Bool
    public var isWork: Bool
}

/// Deterministic local templates. No model call, no raw content.
public struct Narrator {
    public var language: Language
    public var showTargets: Bool

    public init(language: Language = .de, showTargets: Bool = true) {
        self.language = language
        self.showTargets = showTargets
    }

    private func t(_ de: String, _ en: String, _ hu: String) -> String { language.pick(de, en, hu) }

    public func target(_ c: ToolCall) -> String? {
        if c.redacted { return t("geschützte Datei", "protected file", "védett fájl") }
        return showTargets ? c.target : nil
    }

    public func requested(_ c: ToolCall) -> String {
        switch c.classification {
        case .read: return t("Dateilesen angefordert", "File read requested", "Fájlolvasás kérve")
        case .write: return t("Bearbeitung angefordert", "Edit requested", "Szerkesztés kérve")
        case .search: return t("Projektsuche angefordert", "Project search requested", "Projektkeresés kérve")
        case .terminal: return t("Terminalbefehl angefordert", "Terminal command requested", "Terminálparancs kérve")
        case .test: return t("Vermutlich Testlauf angefordert", "Probable test run requested", "Valószínűleg tesztfutás kérve")
        case .build: return t("Vermutlich Build angefordert", "Probable build requested", "Valószínűleg build kérve")
        case .browser: return t("Recherche angefordert", "Web research requested", "Webes keresés kérve")
        case .mcp: return t("Verbundenes Werkzeug angefordert", "Connected tool requested", "Csatlakoztatott eszköz kérve")
        case .agent: return t("Agentenaktion angefordert", "Agent action requested", "Ügynökművelet kérve")
        case .question: return t("Claude wartet auf dich", "Claude is waiting for you", "Claude rád vár")
        case .unknown: return t("Werkzeug angefordert", "Tool requested", "Eszköz kérve")
        }
    }

    public func returned(_ c: ToolCall) -> String {
        switch c.classification {
        case .read: return t("Datei gelesen", "File read", "Fájl beolvasva")
        case .write: return t("Bearbeitung zurückgemeldet", "Edit returned", "Szerkesztés visszajelezve")
        case .search: return t("Suchergebnis erhalten", "Search result received", "Keresési eredmény megérkezett")
        case .terminal: return t("Terminalergebnis erhalten", "Terminal result received", "Terminál eredménye megérkezett")
        case .test: return t("Ergebnis des Testlaufs erhalten", "Test run returned", "Tesztfutás visszatért")
        case .build: return t("Ergebnis des Builds erhalten", "Build returned", "Build visszatért")
        case .browser: return t("Rechercheergebnis erhalten", "Research result received", "Kutatási eredmény megérkezett")
        default: return t("Werkzeugergebnis erhalten", "Tool result received", "Eszköz eredménye megérkezett")
        }
    }

    private func line(_ c: ToolCall?, _ session: SessionState, project: Bool) -> String? {
        var parts: [String] = []
        if project, let p = session.projectAlias { parts.append(p) }
        if let c = c {
            if let tg = target(c) { parts.append(tg) } else if c.tool != "?" { parts.append(Classifier.displayTool(c.tool)) }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    public func narrate(_ status: SessionStatus, session: SessionState, showProject: Bool) -> Narration {
        switch status {
        case .permission(let c):
            let title = c.classification == .question
                ? t("Claude wartet auf deine Antwort", "Claude is waiting for your answer", "Claude a válaszodra vár")
                : t("Genehmigung erforderlich", "Permission required", "Engedély szükséges")
            let hint = t("Originaldialog öffnen", "Open the original dialog", "Nyisd meg az eredeti ablakot")
            return Narration(title: title, detail: [line(c, session, project: showProject), hint].compactMap { $0 }.joined(separator: " · "), important: true, isWork: true)
        case .failed(let c):
            let title = c == nil ? t("Antwort abgebrochen (API-Fehler)", "Reply stopped (API error)", "A válasz megszakadt (API-hiba)")
                : t("Werkzeugfehler", "Tool error", "Eszközhiba")
            return Narration(title: title, detail: line(c, session, project: showProject), important: true, isWork: true)
        case .working(let c):
            var detail = line(c, session, project: showProject)
            let others = session.activeCalls.count - 1
            if others > 0 { detail = (detail.map { $0 + " " } ?? "") + "+\(others)" }
            return Narration(title: requested(c), detail: detail, important: false, isWork: true)
        case .thinking:
            if let r = session.lastResult, !session.lastResultFailed {
                let title = session.lastResultDenied ? t("Aktion abgelehnt", "Action denied", "Művelet elutasítva") : returned(r)
                return Narration(title: title, detail: line(r, session, project: showProject), important: false, isWork: true)
            }
            return Narration(title: t("Anfrage in Arbeit (abgeleitet)", "Working on request (inferred)", "Kérés feldolgozása (következtetett)"),
                             detail: showProject ? session.projectAlias : nil, important: false, isWork: true)
        case .replyReady:
            return Narration(title: t("Antwort fertig", "Reply ready", "Kész a válasz"),
                             detail: showProject ? session.projectAlias : nil, important: true, isWork: false)
        case .stale(let c):
            return Narration(title: t("Status veraltet", "Status is stale", "Az állapot elavult"),
                             detail: t("Letzte bekannte Aktivität", "Last known activity", "Utolsó ismert tevékenység")
                                + (line(c, session, project: showProject).map { ": " + $0 } ?? ""),
                             important: false, isWork: true)
        case .idle:
            return Narration(title: t("Bereit", "Ready", "Készen áll"), detail: showProject ? session.projectAlias : nil, important: false, isWork: false)
        case .ended:
            return Narration(title: t("Sitzung beendet", "Session ended", "Munkamenet vége"), detail: nil, important: false, isWork: false)
        }
    }

    public func timelineText(_ e: ActivityEvent) -> String {
        let c = ToolCall(key: "", tool: e.tool ?? "?", classification: e.classification ?? .unknown, target: e.targetSafe,
                         redacted: e.redacted ?? false, confidence: e.confidence, requestedAt: 0, timestamp: e.timestamp)
        let what: String
        switch e.kind {
        case .sessionStart: what = t("Sitzung gestartet", "Session started", "Munkamenet elindult")
        case .promptSubmitted: what = t("Anfrage gesendet", "Request submitted", "Kérés elküldve")
        case .toolRequested: what = requested(c)
        case .permissionRequired: what = t("Genehmigung erforderlich", "Permission required", "Engedély szükséges")
        case .permissionDenied: what = t("Abgelehnt", "Denied", "Elutasítva")
        case .toolReturned: what = returned(c)
        case .toolFailed: what = e.errorCategory == "interrupted" ? t("Abgebrochen", "Interrupted", "Megszakítva") : t("Werkzeugfehler", "Tool error", "Eszközhiba")
        case .agentStarted: what = t("Teilagent gestartet", "Subagent started", "Alügynök elindult")
        case .agentStopped: what = t("Teilagent beendet", "Subagent finished", "Alügynök befejezte")
        case .taskCreated: what = t("Teilaufgabe angelegt", "Task created", "Részfeladat létrehozva")
        case .taskCompleted: what = t("Teilaufgabe abgeschlossen", "Task completed", "Részfeladat kész")
        case .replyReady: what = t("Antwort fertig", "Reply ready", "Kész a válasz")
        case .replyFailed: what = t("API-Fehler", "API error", "API-hiba")
        case .sessionEnd: what = t("Sitzung beendet", "Session ended", "Munkamenet vége")
        }
        var extra: [String] = []
        if let tool = e.tool { extra.append(Classifier.displayTool(tool)) }
        if let tg = target(c) { extra.append(tg) }
        if let title = e.taskTitle, showTargets { extra.append(title) }
        if let d = e.durationMS { extra.append(d >= 1000 ? String(format: "%.1f s", Double(d) / 1000) : "\(d) ms") }
        return extra.isEmpty ? what : "\(what) — \(extra.joined(separator: " · "))"
    }

    public func age(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        let v = s < 60 ? "\(s) s" : s < 3600 ? "\(s / 60) min" : "\(s / 3600) h"
        return t("vor \(v)", "\(v) ago", "\(v) ezelőtt")
    }
}
