// Test helper that keeps a volume busy in a chosen way until it is told to stop.
import AppKit
import EjektrCore

setvbuf(stdout, nil, _IOLBF, 0) // whole lines, so "ready" arrives in one piece
let mode = CommandLine.arguments[1], path = CommandLine.arguments[2]

/// A plain old document that has to be saved explicitly.
final class TextDocument: NSDocument {
    override class var autosavesInPlace: Bool { false }
    override class var writableTypes: [String] { ["public.plain-text"] }
    override func data(ofType typeName: String) throws -> Data { Data("edited".utf8) }
    override func makeWindowControllers() {}
}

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
case "document":
    // An unsaved document in an app that sends itself the event EJEKTR sends other apps.
    // Talking to yourself needs no Automation consent, so this can run unattended.
    final class Delegate: NSObject, NSApplicationDelegate {
        func applicationDidFinishLaunching(_ n: Notification) {
            let document = TextDocument()
            document.fileURL = URL(fileURLWithPath: path)
            document.fileType = "public.plain-text"
            NSDocumentController.shared.addDocument(document)
            document.updateChangeCount(.changeDone)
            print("ready")
            DispatchQueue.main.async {
                _ = try? Closer.quitEvent(for: getpid()).sendEvent(options: .noReply, timeout: 5)
            }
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
