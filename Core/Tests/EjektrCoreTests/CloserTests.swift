import XCTest
@testable import EjektrCore

final class CloserTests: XCTestCase {
    private func proc(_ path: String) -> ProcInfo { ProcInfo(pid: 1, parent: 0, uid: 0, path: path) }

    func testQuitEventAsksToSave() {
        let event = Closer.quitEvent(for: 123)
        XCTAssertEqual(event.eventClass, AEEventClass(kCoreEventClass))
        XCTAssertEqual(event.eventID, AEEventID(kAEQuitApplication))
        XCTAssertEqual(event.paramDescriptor(forKeyword: AEKeyword(keyAESaveOptions))?.enumCodeValue, OSType(kAEYes))
    }
    func testReplies() {
        XCTAssertEqual(Closer.classify(status: 0), .accepted)
        XCTAssertEqual(Closer.classify(status: -128), .cancelled)
        XCTAssertEqual(Closer.classify(status: -1743), .unavailable) // no Automation consent
        XCTAssertEqual(Closer.classify(status: -1708), .unavailable) // not understood
    }
    func testShellsGetAHangup() {
        XCTAssertEqual(Closer.stopSignal(for: proc("/bin/zsh")), SIGHUP)
        XCTAssertEqual(Closer.stopSignal(for: proc("/usr/bin/tail")), SIGTERM)
    }
    func testProtectedIsNeverClosed() async {
        let me = ProcessTable.info(getpid())!
        let blocker = Blocker(kind: .protected(reason: "no"), name: "me", target: me, files: [])
        let closed = await Closer().close(blocker), forced = await Closer().forceQuit(blocker)
        XCTAssertEqual(closed, .failed("no"))
        XCTAssertEqual(forced, .failed("no"))
    }
    func testRecycledPIDCountsAsClosedAndIsNotSignalled() async {
        let me = ProcessTable.info(getpid())!
        let stale = ProcInfo(pid: me.pid, parent: me.parent, uid: me.uid, path: me.path, startTime: me.startTime - 1)
        let result = await Closer().close(Blocker(kind: .process(host: nil), name: "old", target: stale, files: []))
        XCTAssertEqual(result, .closed)
    }
}
