#if os(macOS)
import Foundation

/// The `--serve` transport: an owner-only Unix domain socket. A client sends
/// command lines and reads one reply line for each. Connections are served one
/// at a time on a background thread, so commands never overlap.
final class HeadlessServer: @unchecked Sendable {
    /// `sockaddr_un.sun_path` holds 104 bytes, so the path stays short.
    static func socketPath(pid: Int32) -> String { "/tmp/noirpx-headless-\(pid).sock" }

    private static let maximumLineBytes = 64 * 1024
    private static let readTimeoutSeconds = 30

    let path: String
    private let descriptor: Int32

    init(path: String) throws {
        self.path = path
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            throw HeadlessError.io("socket path too long: \(path)")
        }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw HeadlessError.io("cannot create a socket") }
        // A file under this process's own pid can only be a dead process's.
        unlink(path)
        let previousMask = umask(0o177)
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        umask(previousMask)
        guard bound == 0, chmod(path, 0o600) == 0, listen(descriptor, 8) == 0 else {
            let reason = String(cString: strerror(errno))
            Darwin.close(descriptor)
            throw HeadlessError.io("cannot listen on \(path): \(reason)")
        }
    }

    func remove() {
        unlink(path)
    }

    /// Accepts connections on a new thread. `handle` returns the reply line and
    /// whether the session ended; `ended` runs after that reply was sent.
    func start(handle: @escaping @MainActor @Sendable (String) async -> (String, Bool),
               ended: @escaping @MainActor @Sendable () -> Void) {
        let thread = Thread { [descriptor] in
            while true {
                let connection = accept(descriptor, nil, nil)
                guard connection >= 0 else {
                    if errno == EINTR || errno == ECONNABORTED { continue }
                    return
                }
                Self.serve(connection, handle: handle, ended: ended)
                Darwin.close(connection)
            }
        }
        thread.name = "noirpx-headless-server"
        thread.start()
    }

    private static func serve(_ connection: Int32,
                              handle: @escaping @MainActor @Sendable (String) async -> (String, Bool),
                              ended: @escaping @MainActor @Sendable () -> Void) {
        var enabled: Int32 = 1
        setsockopt(connection, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size))
        // A client that stops sending must not block the next one forever.
        var timeout = timeval(tv_sec: readTimeoutSeconds, tv_usec: 0)
        setsockopt(connection, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var pending = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while true {
            while let newline = pending.firstIndex(of: 0x0A) {
                let line = String(decoding: pending[pending.startIndex..<newline], as: UTF8.self)
                pending = Data(pending[pending.index(after: newline)...])
                let result = ResultBox()
                let done = DispatchSemaphore(value: 0)
                Task { @MainActor in
                    result.value = await handle(line)
                    done.signal()
                }
                done.wait()
                send(connection, result.value.0 + "\n")
                if result.value.1 {
                    DispatchQueue.main.sync { MainActor.assumeIsolated { ended() } }
                    return
                }
            }
            let count = read(connection, &chunk, chunk.count)
            guard count > 0, pending.count + count <= maximumLineBytes else { return }
            pending.append(contentsOf: chunk[0..<count])
        }
    }

    private static func send(_ connection: Int32, _ text: String) {
        var bytes = Array(text.utf8)[...]
        while !bytes.isEmpty {
            let written = bytes.withUnsafeBytes { write(connection, $0.baseAddress, $0.count) }
            guard written > 0 else { return }
            bytes = bytes.dropFirst(written)
        }
    }

    /// Written on the main actor before the semaphore signals, read after.
    private final class ResultBox: @unchecked Sendable {
        var value: (String, Bool) = ("", false)
    }
}
#endif
