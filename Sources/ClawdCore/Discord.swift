import Foundation

/// "claude-sonnet-5-5-20260101[1m]" → "Sonnet 5.5". Unknown shapes are returned unchanged.
public enum ModelName {
    public static func pretty(_ id: String) -> String {
        guard let start = id.range(of: "claude-") else { return id }
        let rest = id[start.upperBound...].prefix { $0 != "[" && $0 != ":" && $0 != "@" }
        var words: [String] = [], numbers: [String] = []
        for part in rest.split(separator: "-") {
            if part.allSatisfy(\.isNumber) { if part.count <= 2 { numbers.append(String(part)) } }
            else if part.first?.isLetter == true && !part.hasPrefix("v") { words.append(part.capitalized) }
        }
        guard !words.isEmpty else { return id }
        return (words + (numbers.isEmpty ? [] : [numbers.joined(separator: ".")])).joined(separator: " ")
    }

    /// "Sonnet 5.5-medium"
    public static func label(model: String?, effort: String?) -> String? {
        let parts = [model.map(pretty), effort].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "-")
    }
}

/// What others on Discord may see: the kind of work, the model and the effort. Never names of files or projects.
public struct DiscordActivity: Equatable, Sendable {
    public var details: String
    public var state: String
    public var start: Int

    public static let image = "https://raw.githubusercontent.com/Nyuszo/clawd-companion/main/docs/icon.png"

    public init(details: String, state: String, start: Int) {
        self.details = details; self.state = state; self.start = start
    }

    public static func text(for status: SessionStatus) -> String? {
        switch status {
        case .working(let c): return Narrator(showTargets: false).requested(c)
        case .thinking: return "Thinking"
        case .compacting: return "Compacting context"
        case .asking: return "Waiting for an answer"
        case .permission: return "Waiting for approval"
        case .failed: return "Fixing an error"
        case .replyReady, .idle: return "Waiting for the next task"
        case .stale, .ended: return nil
        }
    }

    /// What to show, or nil to show nothing. While Claude is open the status stays up,
    /// also when no answer has arrived for a while. `quietFor` is the time since the session's last event.
    public static func details(status: SessionStatus?, claudeOpen: Bool, quietFor: Double) -> String? {
        let open = claudeOpen ? "Claude is open" : nil
        switch status {
        case nil, .ended: return open
        case .stale: return claudeOpen && quietFor < 1800 ? "Waiting for a reply" : open
        case .idle, .replyReady: return claudeOpen || quietFor < 300 ? "Waiting for the next task" : nil
        case .some(let s): return text(for: s)
        }
    }

    public var json: [String: Any] {
        ["details": details, "state": state, "timestamps": ["start": start],
         "assets": ["large_image": Self.image, "large_text": "Clawd Companion (unofficial)"]]
    }
}

/// Recognises the command line version of Claude Code among running programs.
public enum ClaudeProgram {
    public static func isCommandLine(_ path: String) -> Bool {
        (path as NSString).lastPathComponent == "claude" || path.contains("/claude/versions/")
    }
}

/// Minimal client for Discord's documented local IPC: 4 byte opcode, 4 byte length, JSON.
/// It talks only to the Discord app on this computer. Not thread safe; use from one queue.
public final class DiscordClient: @unchecked Sendable {
    public enum Failure: Error, Equatable {
        case notRunning
        case rejected(String)
        case broken
    }

    private let directory: String
    private var fd: Int32 = -1
    private var appID = ""

    public init(directory: String = NSTemporaryDirectory()) { self.directory = directory }
    deinit { close() }

    public static func validAppID(_ id: String) -> Bool {
        (15...22).contains(id.count) && id.allSatisfy { $0.isASCII && $0.isNumber }
    }

    public static func frame(_ opcode: UInt32, _ payload: [String: Any]) -> Data {
        let body = (try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])) ?? Data()
        var out = Data()
        for v in [opcode, UInt32(body.count)] { withUnsafeBytes(of: v.littleEndian) { out.append(contentsOf: $0) } }
        out.append(body)
        return out
    }

    public func close() {
        if fd >= 0 { Darwin.close(fd); fd = -1 }
    }

    private func connect(appID: String) throws {
        if fd >= 0 && self.appID == appID { return }
        close()
        for i in 0..<10 {
            let path = (directory as NSString).appendingPathComponent("discord-ipc-\(i)")
            var address = sockaddr_un()
            address.sun_family = sa_family_t(AF_UNIX)
            let bytes = Array(path.utf8)
            guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { continue }
            withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
            let s = socket(AF_UNIX, SOCK_STREAM, 0)
            guard s >= 0 else { continue }
            var on: Int32 = 1
            setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
            var timeout = timeval(tv_sec: 2, tv_usec: 0)
            setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            setsockopt(s, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            let ok = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
            }
            if ok == 0 { fd = s; break }
            Darwin.close(s)
        }
        guard fd >= 0 else { throw Failure.notRunning }
        try send(0, ["v": 1, "client_id": appID])
        let (opcode, reply) = try receive()
        guard opcode == 1, reply["evt"] as? String == "READY" else {
            close()
            throw Failure.rejected(Redactor.clean(reply["message"] as? String ?? "handshake refused", max: 80))
        }
        self.appID = appID
    }

    private func send(_ opcode: UInt32, _ payload: [String: Any]) throws {
        let data = Self.frame(opcode, payload)
        let written = data.withUnsafeBytes { write(fd, $0.baseAddress, data.count) }
        guard written == data.count else { close(); throw Failure.broken }
    }

    private func read(_ count: Int) throws -> Data {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while data.count < count {
            let n = Darwin.read(fd, &buffer, min(buffer.count, count - data.count))
            guard n > 0 else { close(); throw Failure.broken }
            data.append(contentsOf: buffer[0..<n])
        }
        return data
    }

    private func receive() throws -> (UInt32, [String: Any]) {
        let head = [UInt8](try read(8))
        func word(_ at: Int) -> UInt32 { (0..<4).reduce(0) { $0 | UInt32(head[at + $1]) << (8 * $1) } }
        let length = Int(word(4))
        guard length <= 1 << 16 else { close(); throw Failure.broken }
        let body = try read(length)
        return (word(0), (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:])
    }

    /// Sets the presence, or clears it when `activity` is nil.
    public func set(_ activity: DiscordActivity?, appID: String, pid: Int32 = getpid()) throws {
        try connect(appID: appID)
        var args: [String: Any] = ["pid": Int(pid)]
        if let a = activity { args["activity"] = a.json }
        try send(1, ["cmd": "SET_ACTIVITY", "args": args, "nonce": UUID().uuidString])
        let (opcode, reply) = try receive()
        if opcode == 2 || reply["evt"] as? String == "ERROR" {
            let message = (reply["data"] as? [String: Any])?["message"] as? String ?? reply["message"] as? String ?? "refused"
            throw Failure.rejected(Redactor.clean(message, max: 80))
        }
    }
}
