import XCTest
@testable import EjektrCore

final class EjectFailureDetectorTests: XCTestCase {
    private var d = EjectFailureDetector()
    private func tick(_ t: TimeInterval, dialog: Bool = true, mounted: Set<String> = ["/Volumes/A", "/Volumes/B"]) -> [String] {
        d.tick(at: t, dialogVisible: dialog, isMounted: mounted.contains)
    }

    func testFiresOnceWhenDialogAppears() {
        d.unmountAttempted("/Volumes/A", at: 0)
        XCTAssertEqual(tick(2, dialog: false), [])
        XCTAssertEqual(tick(3.5), ["/Volumes/A"])
        XCTAssertEqual(tick(4), [])
        XCTAssertFalse(d.isWatching)
    }
    func testFiresAgainForASecondAttempt() {
        d.unmountAttempted("/Volumes/A", at: 0)
        XCTAssertEqual(tick(3), ["/Volumes/A"])
        d.unmountAttempted("/Volumes/A", at: 10)
        XCTAssertEqual(tick(13), ["/Volumes/A"])
    }
    func testSuccessfulEjectIsSilentEvenWithAnOldDialogShowing() {
        d.unmountAttempted("/Volumes/A", at: 0)
        XCTAssertEqual(tick(0.3), [])
        XCTAssertEqual(tick(1.5, mounted: []), [])
        XCTAssertFalse(d.isWatching)
    }
    func testDialogWithoutAnAttemptIsIgnored() { XCTAssertEqual(tick(5), []) }
    func testGivesUpAfterTheWindow() {
        d.unmountAttempted("/Volumes/A", at: 0)
        XCTAssertEqual(tick(EjectFailureDetector.window + 1), [])
        XCTAssertFalse(d.isWatching)
    }
    func testOwnEjectsAreIgnoredOnlyWhileRunning() {
        d.beginOwnEject(["/Volumes/A"])
        d.unmountAttempted("/Volumes/A", at: 0)
        XCTAssertFalse(d.isWatching)
        d.endOwnEject(["/Volumes/A"])
        d.unmountAttempted("/Volumes/A", at: 5)
        XCTAssertTrue(d.isWatching)
    }
    func testTwoVolumesOnlyTheOneStillMounted() {
        d.unmountAttempted("/Volumes/A", at: 0)
        d.unmountAttempted("/Volumes/B", at: 0)
        XCTAssertEqual(tick(3, mounted: ["/Volumes/B"]), ["/Volumes/B"])
    }
}
