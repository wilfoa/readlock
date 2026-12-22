import Foundation

/// The watchdog process for one lock. The app writes it a byte every second from the main thread, and ten seconds
/// without one makes it kill the app. stop() closes the pipe's only write end, so the watchdog sees the end and exits.
@MainActor final class Watchdog {
    private var process: Process?
    private var pipe: Int32 = -1
    private var beat: Timer?
    private(set) var pid: Int32 = 0

    /// Starts the watchdog and waits until it says "armed". `stopped` runs if it exits while still in use.
    func start(path: String, stopped: @escaping @MainActor () -> Void) -> Bool {
        var ends: [Int32] = [-1, -1]
        guard Darwin.pipe(&ends) == 0 else { return false }
        _ = fcntl(ends[1], F_SETFD, FD_CLOEXEC)       // the write end stays with this process only
        let p = Process(), output = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = [String(getpid())]
        p.standardInput = FileHandle(fileDescriptor: ends[0], closeOnDealloc: true)
        p.standardOutput = output
        p.terminationHandler = { [weak self] ended in
            let id = ObjectIdentifier(ended)
            Task { @MainActor in
                guard let self, let current = self.process, ObjectIdentifier(current) == id else { return }   // not an old watchdog
                self.stop()
                stopped()
            }
        }
        // The read end belongs to the FileHandle above, which closes it: closing it here too could close another thread's file.
        guard (try? p.run()) != nil else { close(ends[1]); return false }
        var ready = pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
        let armed = poll(&ready, 1, 3000) > 0 && String(decoding: output.fileHandleForReading.availableData, as: UTF8.self).hasPrefix("armed")
        guard armed else { p.terminate(); close(ends[1]); return false }
        process = p
        pid = p.processIdentifier
        pipe = ends[1]
        beat = mainTimer(every: 1) {
            guard self.pipe >= 0 else { return }
            var dot: UInt8 = 46
            _ = write(self.pipe, &dot, 1)
        }
        return true
    }

    /// Ends the watchdog outright, and closes the pipe in case the signal doesn't arrive.
    func stop() {
        beat?.invalidate()
        beat = nil
        let ending = process
        process = nil                   // so its exit isn't taken for a failure
        ending?.terminate()
        if pipe >= 0 { close(pipe); pipe = -1 }
    }
}
