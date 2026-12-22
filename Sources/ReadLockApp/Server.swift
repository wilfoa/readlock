import Foundation
import ReadLockCore

/// One hook waiting for its verdict. The reply is written once; whichever side closes first wins.
final class Connection: @unchecked Sendable {
    private let fd: Int32
    private let lock = NSLock()
    private var closed = false

    init(fd: Int32) { self.fd = fd }

    func reply(_ response: Response) {
        lock.lock(); defer { lock.unlock() }
        guard !closed, var line = try? JSONEncoder().encode(response) else { return }
        line.append(10)
        line.withUnsafeBytes { _ = write(fd, $0.baseAddress!, $0.count) }
        shutdown(fd, SHUT_RDWR)
    }

    func close() {
        lock.lock(); defer { lock.unlock() }
        if !closed { closed = true; Darwin.close(fd) }
    }
}

enum ServerEvent: Sendable {
    case request(Request, Connection)
    case disconnected(UUID)
}

/// Listens on the Unix socket. Each connection gets a thread that reads one request, then waits for the hook to go away.
final class Server: @unchecked Sendable {
    let path: String
    let handler: @Sendable (ServerEvent) -> Void
    private var listener: Int32 = -1

    init(path: String, handler: @escaping @Sendable (ServerEvent) -> Void) {
        self.path = path
        self.handler = handler
    }

    /// False if another copy of the app already answers on the socket.
    static func isRunning(at path: String) -> Bool {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        defer { close(fd) }
        return connectUnix(fd, path)
    }

    func start() throws {
        unlink(path)
        listener = socket(AF_UNIX, SOCK_STREAM, 0)
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard listener >= 0, bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { throw POSIXError(.ENAMETOOLONG) }
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: bytes) }
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, chmod(path, 0o600) == 0, listen(listener, 16) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let listener = listener
        Thread.detachNewThread { [self] in
            while true {
                let fd = accept(listener, nil, nil)
                if fd < 0 { if errno == EINTR { continue } else { return } }
                var on: Int32 = 1
                setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
                Thread.detachNewThread { self.serve(fd) }
            }
        }
    }

    private func serve(_ fd: Int32) {
        let connection = Connection(fd: fd)
        guard let line = readOneLine(fd), let request = try? JSONDecoder().decode(Request.self, from: line) else { connection.close(); return }
        handler(.request(request, connection))
        var byte: UInt8 = 0
        while true {
            let n = read(fd, &byte, 1)
            if n < 0 && errno == EINTR { continue }
            if n <= 0 { break }
        }
        connection.close()
        handler(.disconnected(request.id))
    }
}

func connectUnix(_ fd: Int32, _ path: String) -> Bool {
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8)
    guard fd >= 0, bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { return false }
    withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: bytes) }
    return withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0 }
    }
}

func readOneLine(_ fd: Int32) -> Data? {
    var out = Data(), byte: UInt8 = 0
    while out.count < 1_000_000 {
        let n = read(fd, &byte, 1)
        if n < 0 && errno == EINTR { continue }
        if n <= 0 { return nil }
        if byte == 10 { return out }
        out.append(byte)
    }
    return nil
}
