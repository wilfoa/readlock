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
        _ = writeAll(fd, line)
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
        return connect(fd, path)
    }

    func start() throws {
        unlink(path)
        listener = socket(AF_UNIX, SOCK_STREAM, 0)
        guard listener >= 0, unixAddress(path) != nil else { throw POSIXError(.ENAMETOOLONG) }
        let fd = listener
        guard withAddress(path, { bind(fd, $0, $1) }), chmod(path, 0o600) == 0, listen(listener, 16) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let listener = listener
        Thread.detachNewThread { [self] in
            while true {
                let fd = accept(listener, nil, nil)
                if fd < 0 {
                    // Only a listener that's gone ends this. Anything else, such as running out of descriptors,
                    // passes, or hooks would connect and wait for an answer that never comes.
                    if errno == EBADF || errno == EINVAL { return }
                    if errno != EINTR { usleep(100_000) }
                    continue
                }
                var on: Int32 = 1
                setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
                Thread.detachNewThread { self.serve(fd) }
            }
        }
    }

    private func serve(_ fd: Int32) {
        let connection = Connection(fd: fd)
        guard let line = readLine(fd), let request = try? JSONDecoder().decode(Request.self, from: line) else { connection.close(); return }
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
