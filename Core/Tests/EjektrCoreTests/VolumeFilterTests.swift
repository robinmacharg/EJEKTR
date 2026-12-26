import XCTest
@testable import EjektrCore

final class VolumeFilterTests: XCTestCase {
    private func facts(_ path: String, disk: String? = "disk4", _ change: (inout VolumeFacts) -> Void = { _ in }) -> VolumeFacts {
        var v = VolumeFacts(path: path, name: "x", physicalDisk: disk)
        change(&v)
        return v
    }
    private func offered(_ v: VolumeFacts) -> Bool { VolumeFilter.isOffered(v, bootDisk: "disk0") }

    func testExternalDiskThatReportsNothingUsefulIsOffered() {
        XCTAssertTrue(offered(facts("/Volumes/SSD")))
    }
    func testInternalButRemovableCardIsOffered() {
        XCTAssertTrue(offered(facts("/Volumes/SD") { $0.isInternal = true; $0.isRemovable = true }))
    }
    func testInternalFixedDiskIsNotOffered() {
        XCTAssertFalse(offered(facts("/Volumes/Data2") { $0.isInternal = true }))
    }
    func testBootDiskVolumesAreNeverOffered() {
        XCTAssertFalse(offered(facts("/")))
        XCTAssertFalse(offered(facts("/Volumes/Recovery", disk: "disk0") { $0.isEjectable = true }))
        XCTAssertFalse(offered(facts("/System/Volumes/Data")))
    }
    func testHiddenVolumesAreNotOffered() {
        XCTAssertFalse(offered(facts("/Volumes/hidden") { $0.isBrowsable = false }))
    }
    func testNetworkVolumeIsOffered() {
        XCTAssertTrue(offered(facts("/Volumes/share", disk: nil)))
    }
}
