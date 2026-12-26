import XCTest
@testable import EjektrCore

final class BlockerResolverTests: XCTestCase {
    private let me: uid_t = 501
    private let chrome = "/Applications/Google Chrome.app"

    private func resolve(_ pids: Set<pid_t>, _ processes: [ProcInfo], apps: [AppInfo] = [],
                         files: [pid_t: [String]] = [:]) -> [Blocker] {
        let table = Dictionary(uniqueKeysWithValues: processes.map { ($0.pid, $0) })
        return BlockerResolver(apps: apps, ownPID: 999, ownUID: me) { table[$0] }.resolve(pids: pids, files: files)
    }
    private func proc(_ pid: pid_t, _ path: String, parent: pid_t = 1, uid: uid_t = 501) -> ProcInfo {
        ProcInfo(pid: pid, parent: parent, uid: uid, path: path)
    }
    private func assertProtected(_ b: Blocker?, line: UInt = #line) {
        guard case .protected = b?.kind else { return XCTFail("expected protected, got \(String(describing: b))", line: line) }
    }

    func testHelpersMergeIntoTheirApp() {
        let helper = "\(chrome)/Contents/Frameworks/Helper.app/Contents/MacOS/Helper"
        let result = resolve([10, 11, 12],
                             [proc(10, "\(chrome)/Contents/MacOS/Google Chrome"), proc(11, helper, parent: 10), proc(12, helper, parent: 10)],
                             apps: [AppInfo(pid: 10, bundleID: "com.google.Chrome", name: "Google Chrome", bundlePath: chrome)],
                             files: [11: ["/a"], 12: ["/a", "/b"]])
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].kind, .app)
        XCTAssertEqual(result[0].target.pid, 10)
        XCTAssertEqual(result[0].files, ["/a", "/b"])
    }

    func testShellTargetsTheShellNotTheTerminal() {
        let term = "/System/Applications/Utilities/Terminal.app"
        let result = resolve([21], [proc(20, "\(term)/Contents/MacOS/Terminal"), proc(22, "/usr/bin/login", parent: 20, uid: 0),
                                    proc(21, "/bin/zsh", parent: 22)],
                             apps: [AppInfo(pid: 20, bundleID: "com.apple.Terminal", name: "Terminal", bundlePath: term)])
        XCTAssertEqual(result.map(\.target.pid), [21])
        XCTAssertEqual(result[0].kind, .process(host: "Terminal"))
    }

    func testAppleAppsCanBeClosed() {
        let path = "/System/Applications/Preview.app"
        let result = resolve([30], [proc(30, "\(path)/Contents/MacOS/Preview")],
                             apps: [AppInfo(pid: 30, bundleID: "com.apple.Preview", name: "Preview", bundlePath: path)])
        XCTAssertEqual(result.first?.kind, .app)
    }

    func testSystemThingsAreProtected() {
        let finder = "/System/Library/CoreServices/Finder.app"
        assertProtected(resolve([40], [proc(40, "\(finder)/Contents/MacOS/Finder")],
                                apps: [AppInfo(pid: 40, bundleID: "com.apple.finder", name: "Finder", bundlePath: finder)]).first)
        assertProtected(resolve([41], [proc(41, "/usr/libexec/something")]).first)
        assertProtected(resolve([42], [proc(42, "/opt/tool", uid: 0)]).first)
        assertProtected(resolve([43], [proc(43, "/opt/tool", uid: 502)]).first)
        let mds = resolve([44], [proc(44, "/x/mds", uid: 0)]).first
        guard case .protected(let reason)? = mds?.kind else { return XCTFail() }
        XCTAssertTrue(reason.contains("Spotlight"))
    }

    func testOwnAndVanishedProcessesAreLeftOut() {
        XCTAssertEqual(resolve([999, 50], [proc(999, "/Applications/EJEKTR.app/Contents/MacOS/EJEKTR")]), [])
    }

    func testAppsComeFirstAndProtectedLast() {
        let result = resolve([1000, 60, 61], [proc(1000, "/usr/libexec/a"), proc(60, "/usr/bin/tail"),
                                               proc(61, "/Applications/Z.app/Contents/MacOS/Z")],
                             apps: [AppInfo(pid: 61, bundleID: "z", name: "Z", bundlePath: "/Applications/Z.app")])
        XCTAssertEqual(result.map(\.name), ["Z", "tail", "a"])
    }

    func testOutermostApp() {
        XCTAssertEqual(BlockerResolver.outermostApp(in: "/A/X.app/Contents/Y.app/Z"), "/A/X.app")
        XCTAssertNil(BlockerResolver.outermostApp(in: "/usr/bin/tail"))
    }
}
