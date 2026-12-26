import AppKit
import CProc

/// One running process. `startTime` guards against signalling a recycled PID.
public struct ProcInfo: Equatable, Sendable {
    public let pid: pid_t
    public let parent: pid_t
    public let uid: uid_t
    public let path: String
    public let name: String
    public let startTime: UInt64

    public init(pid: pid_t, parent: pid_t, uid: uid_t, path: String, name: String? = nil, startTime: UInt64 = 0) {
        self.pid = pid
        self.parent = parent
        self.uid = uid
        self.path = path
        self.name = name ?? (path as NSString).lastPathComponent
        self.startTime = startTime
    }
}

public struct AppInfo: Equatable, Sendable {
    public let pid: pid_t
    public let bundleID: String?
    public let name: String
    public let bundlePath: String?

    public init(pid: pid_t, bundleID: String?, name: String, bundlePath: String?) {
        self.pid = pid
        self.bundleID = bundleID
        self.name = name
        self.bundlePath = bundlePath
    }
}

public enum ProcessTable {
    public static func info(_ pid: pid_t) -> ProcInfo? {
        // The short form is readable for other users' processes; the full form is not.
        var short = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &short, size) == size else { return nil }

        var full = proc_bsdinfo()
        let fullSize = Int32(MemoryLayout<proc_bsdinfo>.size)
        var start: UInt64 = 0
        if proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &full, fullSize) == fullSize {
            start = full.pbi_start_tvsec * 1_000_000 + full.pbi_start_tvusec
        }

        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let path = proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : ""
        let comm = withUnsafeBytes(of: short.pbsi_comm) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        return ProcInfo(pid: pid, parent: pid_t(short.pbsi_ppid), uid: short.pbsi_uid, path: path,
                        name: path.isEmpty ? comm : nil, startTime: start)
    }

    /// Zombies have exited and hold nothing open, but still answer `kill(pid, 0)`.
    public static func isRunning(_ process: ProcInfo) -> Bool {
        var short = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        guard proc_pidinfo(process.pid, PROC_PIDT_SHORTBSDINFO, 0, &short, size) == size,
              short.pbsi_status != UInt32(SZOMB) else { return false }
        return info(process.pid)?.startTime == process.startTime
    }

    public static func runningApps() -> [AppInfo] {
        NSWorkspace.shared.runningApplications.map {
            AppInfo(pid: $0.processIdentifier, bundleID: $0.bundleIdentifier,
                    name: $0.localizedName ?? "Unknown", bundlePath: $0.bundleURL?.path)
        }
    }
}
