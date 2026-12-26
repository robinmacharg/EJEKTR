import AppKit
import DiskArbitration

/// Decides when macOS has failed to eject a disk. Pure: feed it events and the time.
///
/// Someone tries to unmount a volume; if, a moment later, the volume is still mounted and macOS
/// is showing its eject dialog, that eject failed.
public struct EjectFailureDetector {
    /// Ignore the first moments of an attempt, when a dialog left over from an earlier one may still be up.
    static let settle: TimeInterval = 1
    static let window: TimeInterval = 15

    private var attempts: [String: TimeInterval] = [:]
    private var ownEjects: Set<String> = []

    public init() {}

    public var isWatching: Bool { !attempts.isEmpty }

    public mutating func unmountAttempted(_ path: String, at now: TimeInterval) {
        if !ownEjects.contains(path) { attempts[path] = now }
    }

    public mutating func beginOwnEject(_ paths: [String]) {
        ownEjects.formUnion(paths)
        paths.forEach { attempts[$0] = nil }
    }

    public mutating func endOwnEject(_ paths: [String]) { ownEjects.subtract(paths) }

    /// Returns volumes whose eject just failed, each at most once per attempt.
    public mutating func tick(at now: TimeInterval, dialogVisible: Bool, isMounted: (String) -> Bool) -> [String] {
        var failed: [String] = []
        for (path, start) in attempts {
            let age = now - start
            if age < Self.settle { continue }
            if !isMounted(path) || age > Self.window {
                attempts[path] = nil
            } else if dialogVisible {
                attempts[path] = nil
                failed.append(path)
            }
        }
        return failed.sorted()
    }
}

/// Feeds the detector from the live system. Needs no permissions: DiskArbitration announces
/// unmount attempts, and window owners (unlike titles) are readable by anyone.
public final class EjectFailureWatcher {
    public static let dialogOwner = "com.apple.UnmountAssistantAgent"

    private var detector = EjectFailureDetector()
    private var session: DASession?
    private var timer: Timer?
    private let onFailure: ([String]) -> Void
    // Off the main thread: macOS holds every unmount until this answers.
    private let approvals = DispatchQueue(label: "EJEKTR.unmount-approval", qos: .userInitiated)

    /// `onFailure` is called on the main thread. Use from the main thread.
    public init(onFailure: @escaping ([String]) -> Void) { self.onFailure = onFailure }

    public func start() {
        guard session == nil, let session = DASessionCreate(nil) else { return }
        self.session = session
        DARegisterDiskUnmountApprovalCallback(session, nil, { disk, context in
            let info = DADiskCopyDescription(disk) as? [String: Any]
            if let context, let url = info?[kDADiskDescriptionVolumePathKey as String] as? URL {
                let watcher = Unmanaged<EjectFailureWatcher>.fromOpaque(context).takeUnretainedValue()
                DispatchQueue.main.async { watcher.attempted(url.path) }
            }
            return nil // approve: only watching
        }, Unmanaged.passUnretained(self).toOpaque())
        DASessionSetDispatchQueue(session, approvals)
    }

    deinit {
        timer?.invalidate()
        if let session { DASessionSetDispatchQueue(session, nil) }
    }

    public func beginOwnEject(_ volumes: [Volume]) { detector.beginOwnEject(volumes.map(\.url.path)) }
    public func endOwnEject(_ volumes: [Volume]) { detector.endOwnEject(volumes.map(\.url.path)) }

    private func attempted(_ path: String) {
        detector.unmountAttempted(path, at: ProcessInfo.processInfo.systemUptime)
        guard detector.isWatching, timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in self?.poll() }
    }

    private func poll() {
        let failed = detector.tick(at: ProcessInfo.processInfo.systemUptime,
                                   dialogVisible: Self.isDialogVisible(), isMounted: VolumeLister.isMounted)
        if !detector.isWatching {
            timer?.invalidate()
            timer = nil
        }
        if !failed.isEmpty { onFailure(failed) }
    }

    /// The agent process outlives its dialog, so look for the window rather than the process.
    public static func isDialogVisible() -> Bool {
        let owners = Set(NSRunningApplication.runningApplications(withBundleIdentifier: dialogOwner).map(\.processIdentifier))
        guard !owners.isEmpty,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]
        else { return false }
        return windows.contains { ($0[kCGWindowOwnerPID as String] as? pid_t).map(owners.contains) ?? false }
    }
}
