import Darwin
import ReadLockCore

// usage: readlock-watchdog <app pid>
// Started by the app before it locks. Reads one byte a second on stdin. If ten seconds pass without one, force-kills the app.
// Exits when the app does, or closes the pipe. Prints "armed" once it's watching.
let args = CommandLine.arguments
guard args.count == 2, let pid = Int32(args[1]), pid > 1 else {
    fputs("usage: readlock-watchdog <app pid>\n", stderr)
    exit(2)
}
signal(SIGPIPE, SIG_IGN)
func now() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }

var last = now()
print("armed")
fflush(stdout)
var buffer = [UInt8](repeating: 0, count: 64)
while true {
    var p = pollfd(fd: 0, events: Int16(POLLIN), revents: 0)
    let ready = poll(&p, 1, 250)
    if ready > 0 {
        let n = read(0, &buffer, buffer.count)
        if n == 0 || (n < 0 && errno != EINTR) { exit(0) }    // the app closed the pipe, or is gone
        if n > 0 { last = now() }
    }
    if kill(pid, 0) != 0 && errno == ESRCH { exit(0) }
    if isFrozen(lastByte: last, now: now()) {
        kill(pid, SIGKILL)
        exit(0)
    }
}
