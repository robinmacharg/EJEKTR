import XCTest
@testable import EjektrCore

final class LsofParserTests: XCTestCase {
    func testGroupsFilesByProcessWithoutDuplicates() {
        let out = "p10\nfcwd\nn/Volumes/D\nf3\nn/Volumes/D/a b.txt\nf4\nn/Volumes/D/a b.txt\np20\nf5\nn/Volumes/D/c\n"
        XCTAssertEqual(LsofParser.files(from: out), [10: ["/Volumes/D", "/Volumes/D/a b.txt"], 20: ["/Volumes/D/c"]])
    }
    func testIgnoresJunk() {
        XCTAssertEqual(LsofParser.files(from: ""), [:])
        XCTAssertEqual(LsofParser.files(from: "n/orphan\npxyz\nn/also\n"), [:])
    }
}
