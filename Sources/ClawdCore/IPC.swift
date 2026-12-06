import Foundation
import Darwin

public enum Paths {
    public static var supportDir: String {
        ProcessInfo.processInfo.environment["CLAWD_HOME"]
            ?? NSHomeDirectory() + "/Library/Application Support/ClawdCompanion"
    }
    public static var socket: String { supportDir + "/clawd.sock" }
    public static var hookBinary: String { supportDir + "/bin/clawd-hook" }
    public static var backups: String { supportDir + "/backups" }
    public static var claudeSettings: String { NSHomeDirectory() + "/.claude/settings.json" }

    public static func ensurePrivateDirectory(_ path: String) throws {
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        chmod(path, 0o700)
    }
}

private func makeAddress(_ path: String) -> sockaddr_un? {
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8)
    guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { return nil }
    withUnsafeMutableBytes(of: &addr.sun_path) { buf in
        for (i, b) in bytes.enumerated() { buf[i] = b }
    }
    return addr
}

private func withSockaddr<T>(_ addr: inout sockaddr_un, _ body: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
    withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
}

public enum IPCClient {
    /// Fire-and-forget. Returns false quickly if the companion is not running.
    @discardableResult
    public static func send(_ data: Data, to path: String = Paths.socket) -> Bool {
        guard data.count <= ActivityEvent.maxWireBytes, var addr = makeAddress(path) else { return false }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        var tv = timeval(tv_sec: 0, tv_usec: 200_000)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        let rc = withSockaddr(&addr) { connect(fd, $0, $1) }
        guard rc == 0 else { return false }
        _ = fcntl(fd, F_SETFL, 0)
        return data.withUnsafeBytes { write(fd, $0.baseAddress, data.count) } == data.count
    }
}

/// Local, user-only Unix socket. No network listener exists.
public final class IPCServer {
    private var fd: Int32 = -1
    private let path: String
    private let queue = DispatchQueue(label: "clawd.ipc")
    private var source: DispatchSourceRead?
    private var windowStart = 0.0
    private var windowCount = 0
    public private(set) var accepted = 0
    public private(set) var rejected = 0
    private let onEvent: (ActivityEvent) -> Void

    public init(path: String = Paths.socket, onEvent: @escaping (ActivityEvent) -> Void) {
        self.path = path
        self.onEvent = onEvent
    }

    public func start() -> Bool {
        let dir = (path as NSString).deletingLastPathComponent
        guard (try? Paths.ensurePrivateDirectory(dir)) != nil, var addr = makeAddress(path) else { return false }
        // Refuse to steal the socket from a running instance.
        let probe = socket(AF_UNIX, SOCK_STREAM, 0)
        let alive = withSockaddr(&addr) { connect(probe, $0, $1) } == 0
        close(probe)
        if alive { return false }
        unlink(path)
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        let old = umask(0o177)
        let bound = withSockaddr(&addr) { bind(fd, $0, $1) }
        umask(old)
        guard bound == 0, chmod(path, 0o600) == 0, listen(fd, 64) == 0 else { close(fd); fd = -1; return false }
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        let src = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        src.setEventHandler { [weak self] in self?.acceptAll() }
        src.resume()
        source = src
        return true
    }

    private func acceptAll() {
        while true {
            let client = accept(fd, nil, nil)
            if client < 0 { return }
            handle(client)
            close(client)
        }
    }

    private func handle(_ client: Int32) {
        var uid: uid_t = 0, gid: gid_t = 0
        guard getpeereid(client, &uid, &gid) == 0, uid == getuid() else { rejected += 1; return }
        _ = fcntl(client, F_SETFL, 0)
        var tv = timeval(tv_sec: 0, tv_usec: 200_000)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var data = Data()
        var buf = [UInt8](repeating: 0, count: 4096)
        let deadline = ProcessInfo.processInfo.systemUptime + 0.5
        while data.count <= ActivityEvent.maxWireBytes && ProcessInfo.processInfo.systemUptime < deadline {
            let n = read(client, &buf, buf.count)
            if n <= 0 { break }
            data.append(contentsOf: buf[0..<n])
        }
        let now = ProcessInfo.processInfo.systemUptime
        if now - windowStart > 1 { windowStart = now; windowCount = 0 }
        windowCount += 1
        guard windowCount <= 200, let event = ActivityEvent.decode(data) else { rejected += 1; return }
        accepted += 1
        onEvent(event)
    }

    public func stop() {
        source?.cancel()
        source = nil
        if fd >= 0 { close(fd); fd = -1; unlink(path) }
    }
}
