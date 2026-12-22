import Foundation

/// One JSON line each way over a Unix socket. Returns nil if the app isn't there or goes away.
public func askApp(_ request: Request, socketPath: String) -> Verdict? {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { return nil }
    defer { close(fd) }
    var on: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    guard connect(fd, socketPath) else { return nil }
    guard var line = try? JSONEncoder().encode(request) else { return nil }
    line.append(10)
    guard writeAll(fd, line), let reply = readLine(fd) else { return nil }
    guard let response = try? JSONDecoder().decode(Response.self, from: reply), response.id == request.id else { return nil }
    return response.verdict
}

/// The socket address for a path, or nil if the path is too long for one (104 bytes).
public func unixAddress(_ path: String) -> sockaddr_un? {
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8)
    guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { return nil }
    withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: bytes) }
    return addr
}

/// Calls connect or bind with the address for a path.
public func withAddress(_ path: String, _ call: (UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Bool {
    guard var addr = unixAddress(path) else { return false }
    return withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { call($0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0 }
    }
}

public func connect(_ fd: Int32, _ path: String) -> Bool {
    fd >= 0 && withAddress(path) { Darwin.connect(fd, $0, $1) }
}

public func writeAll(_ fd: Int32, _ data: Data) -> Bool {
    data.withUnsafeBytes { buffer in
        var sent = 0
        while sent < buffer.count {
            let n = write(fd, buffer.baseAddress! + sent, buffer.count - sent)
            if n < 0 && errno == EINTR { continue }
            if n <= 0 { return false }
            sent += n
        }
        return true
    }
}

/// Reads up to the first newline. Nil on end of file before one, or past `limit` bytes.
public func readLine(_ fd: Int32, limit: Int = 1_000_000) -> Data? {
    var out = Data(), byte: UInt8 = 0
    while out.count < limit {
        let n = read(fd, &byte, 1)
        if n < 0 && errno == EINTR { continue }
        if n <= 0 { return nil }
        if byte == 10 { return out }
        out.append(byte)
    }
    return nil
}
