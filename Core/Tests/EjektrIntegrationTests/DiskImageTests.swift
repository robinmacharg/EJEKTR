import XCTest
@testable import EjektrCore

/// Real disk images and real processes. Each test gets its own uniquely named image, so they can run in parallel.
final class DiskImageTests: XCTestCase {
    private var folder: URL!
    private var volume: Volume!
    private var processes: [Process] = []
    private var file: String { volume.url.path + "/a.txt" }

    override func setUpWithError() throws {
        let tmp = ProcessInfo.processInfo.environment["TMPDIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.temporaryDirectory
        let name = "EJT" + UUID().uuidString.prefix(8)
        folder = tmp.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let image = folder.appendingPathComponent("d.dmg").path
        try run("/usr/bin/hdiutil", "create", "-size", "10m", "-fs", "HFS+", "-volname", name, "-attach", "-quiet", image)
        volume = try XCTUnwrap(VolumeLister.current().first { $0.name == name })
        try "hi".write(toFile: file, atomically: false, encoding: .utf8)
    }

    override func tearDown() {
        for p in processes where p.isRunning { kill(p.processIdentifier, SIGKILL); p.waitUntilExit() }
        if let volume, VolumeLister.isMounted(volume.url.path) {
            try? run("/usr/bin/hdiutil", "detach", "-force", "-quiet", volume.url.path)
        }
        try? FileManager.default.removeItem(at: folder)
    }

    private func run(_ tool: String, _ args: String...) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw NSError(domain: tool, code: Int(p.terminationStatus)) }
    }

    /// Starts a process and waits for it to say it's ready.
    @discardableResult
    private func hold(_ mode: String, _ path: String? = nil, executable: URL? = nil) throws -> pid_t {
        let p = Process()
        p.executableURL = executable ?? Self.fixture
        p.arguments = [mode, path ?? file]
        let out = Pipe()
        p.standardOutput = out
        try p.run()
        processes.append(p)
        XCTAssertEqual(String(decoding: out.fileHandleForReading.availableData, as: UTF8.self), "ready\n")
        return p.processIdentifier
    }

    private static let fixture = Bundle(for: DiskImageTests.self).bundleURL
        .deletingLastPathComponent().appendingPathComponent("EjektrFixture")

    private func scan() -> [Blocker] { BlockerScanner.scan([volume]) }

    private func assertRefused(by pid: pid_t, line: UInt = #line) async {
        guard case .refused(_, let dissenter) = await Ejector.eject(volume) else { return XCTFail("ejected", line: line) }
        XCTAssertEqual(dissenter, pid, line: line)
    }

    func testStopProcessThenEject() async throws {
        let pid = try hold("open")
        let blocker = try XCTUnwrap(scan().first { $0.id == pid })
        XCTAssertEqual(blocker.files.map { ($0 as NSString).lastPathComponent }, ["a.txt"])
        await assertRefused(by: pid)
        let closed = await Closer().close(blocker, timeout: 5)
        XCTAssertEqual(closed, .closed)
        let result = await Ejector.eject(volume)
        XCTAssertEqual(result, .ejected)
        XCTAssertFalse(VolumeLister.isMounted(volume.url.path))
    }

    func testFindsWorkingDirectoryAndMappedFileAndRunningProgram() async throws {
        let cwd = try hold("cwd", volume.url.path)
        let mapped = try hold("mmap")
        let copy = volume.url.appendingPathComponent("tool")
        try FileManager.default.copyItem(at: Self.fixture, to: copy)
        let program = try hold("cwd", "/", executable: copy)
        XCTAssertTrue(Set(scan().map(\.id)).isSuperset(of: [cwd, mapped, program]))
    }

    func testEventOnlyWatcherNeitherReportedNorBlocks() async throws {
        let pid = try hold("evtonly")
        XCTAssertFalse(scan().contains { $0.id == pid })
        let result = await Ejector.eject(volume)
        XCTAssertEqual(result, .ejected)
    }

    func testAppQuitsNormallyWhenSaveRequestIsUnavailable() async throws {
        let pid = try hold("app")
        let blocker = try XCTUnwrap(scan().first { $0.id == pid })
        XCTAssertEqual(blocker.kind, .app)
        let closed = await Closer(saveAndQuit: { _, _ in .unavailable }).close(blocker, timeout: 10)
        XCTAssertEqual(closed, .closed)
        let result = await Ejector.eject(volume)
        XCTAssertEqual(result, .ejected)
    }

    func testAppThatRefusesIsNeverForcedUntilAsked() async throws {
        let pid = try hold("stubborn-app")
        let blocker = try XCTUnwrap(scan().first { $0.id == pid })
        let closer = Closer(saveAndQuit: { _, _ in .unavailable })
        let closed = await closer.close(blocker, timeout: 2)
        XCTAssertEqual(closed, .waiting)
        XCTAssertTrue(ProcessTable.isRunning(blocker.target))
        let forced = await closer.forceQuit(blocker)
        XCTAssertEqual(forced, .closed)
    }

    func testCancelledQuitLeavesAppRunning() async throws {
        let pid = try hold("app")
        let blocker = try XCTUnwrap(scan().first { $0.id == pid })
        let result = await Closer(saveAndQuit: { _, _ in .cancelled }).close(blocker, timeout: 2)
        XCTAssertEqual(result, .cancelled)
        XCTAssertTrue(ProcessTable.isRunning(blocker.target))
    }

    func testIdleInteractiveShellCanBeStopped() async throws {
        // `script` gives zsh a terminal, so it behaves as it does in a Terminal window.
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/script")
        p.arguments = ["-q", "/dev/null", "/bin/zsh", "-f", "-i"]
        p.currentDirectoryURL = volume.url
        p.standardInput = Pipe()
        p.standardOutput = FileHandle.nullDevice
        try p.run()
        processes.append(p)
        var shell: Blocker?
        for _ in 0..<50 where shell == nil {
            try await Task.sleep(for: .milliseconds(100))
            shell = scan().first { $0.name == "zsh" }
        }
        try await Task.sleep(for: .milliseconds(500)) // let it install its signal handlers
        let result = await Closer().close(try XCTUnwrap(shell), timeout: 5)
        XCTAssertEqual(result, .closed)
    }

    func testQuitEventSavesAnEditedDocument() async throws {
        let app = folder.appendingPathComponent("Doc.app/Contents")
        let binary = app.appendingPathComponent("MacOS/Doc")
        try FileManager.default.createDirectory(at: binary.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: Self.fixture, to: binary)
        let plist: [String: Any] = ["CFBundleIdentifier": "com.local.EJEKTR.doc-fixture", "CFBundleExecutable": "Doc",
                                    "CFBundlePackageType": "APPL", "CFBundleName": "Doc"]
        try (plist as NSDictionary).write(to: app.appendingPathComponent("Info.plist"))
        let pid = try hold("document", executable: binary)
        for _ in 0..<80 where processes.last!.isRunning { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertFalse(processes.last!.isRunning, "\(pid) didn't quit; probably asking whether to save")
        XCTAssertEqual(try String(contentsOfFile: file, encoding: .utf8), "edited")
    }

    func testBootVolumesAreNotListed() {
        XCTAssertFalse(VolumeLister.current().contains { ["/", "/Volumes/Recovery"].contains($0.url.path) })
    }
}
