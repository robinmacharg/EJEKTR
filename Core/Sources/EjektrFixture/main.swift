// Test helper that keeps a volume busy in a chosen way until it is told to stop.
import AppKit

setvbuf(stdout, nil, _IONBF, 0)
let mode = CommandLine.arguments[1], path = CommandLine.arguments[2]

func openOrDie(_ flags: Int32) -> Int32 {
    let fd = open(path, flags)
    guard fd >= 0 else { perror("open"); exit(1) }
    return fd
}

switch mode {
case "open": _ = openOrDie(O_RDONLY)
case "evtonly": _ = openOrDie(O_EVTONLY)
case "cwd": guard chdir(path) == 0 else { exit(1) }
case "mmap":
    let fd = openOrDie(O_RDONLY)
    guard mmap(nil, 1, PROT_READ, MAP_SHARED, fd, 0) != MAP_FAILED else { exit(1) }
    close(fd)
case "app", "stubborn-app":
    _ = openOrDie(O_RDONLY)
    final class Delegate: NSObject, NSApplicationDelegate {
        func applicationDidFinishLaunching(_ n: Notification) { print("ready") }
        func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply {
            mode == "app" ? .terminateNow : .terminateCancel
        }
    }
    let delegate = Delegate()
    NSApplication.shared.delegate = delegate
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApplication.shared.run()
default: exit(2)
}
print("ready")
while true { pause() }
