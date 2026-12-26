import Foundation

/// Something that is keeping a disk busy.
public struct Blocker: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// A real app: ask it to save and quit.
        case app
        /// A command-line process: can be stopped, but has no notion of "save".
        case process(host: String?)
        /// Shown for information only, with a reason.
        case protected(reason: String)
    }

    public let kind: Kind
    public let name: String
    /// The process to act on. For an app this is the app, not the helper holding the file.
    public let target: ProcInfo
    public let files: [String]

    public var id: pid_t { target.pid }

    public init(kind: Kind, name: String, target: ProcInfo, files: [String]) {
        self.kind = kind
        self.name = name
        self.target = target
        self.files = files
    }

    public var isApp: Bool { kind == .app }
}

/// Turns raw PIDs into things a person would recognise. Pure, so it can be tested without real processes.
public struct BlockerResolver {
    let processes: (pid_t) -> ProcInfo?
    let apps: [AppInfo]
    let ownPID: pid_t
    let ownUID: uid_t

    static let protectedApps: [String: String] = [
        "com.apple.finder": "The Finder is copying or previewing something. Stop that and try again.",
        "com.apple.dock": "Part of macOS.",
        "com.apple.loginwindow": "Part of macOS.",
        "com.apple.systemuiserver": "Part of macOS.",
        "com.apple.WindowManager": "Part of macOS.",
        "com.apple.controlcenter": "Part of macOS.",
        "com.apple.notificationcenterui": "Part of macOS.",
        "com.apple.UnmountAssistantAgent": "Part of macOS.",
    ]
    static let spotlight: Set<String> = ["mds", "mds_stores", "mdworker", "mdworker_shared", "mdsync"]

    public init(apps: [AppInfo], ownPID: pid_t = getpid(), ownUID: uid_t = getuid(),
                processes: @escaping (pid_t) -> ProcInfo?) {
        self.apps = apps
        self.ownPID = ownPID
        self.ownUID = ownUID
        self.processes = processes
    }

    public func resolve(pids: Set<pid_t>, files: [pid_t: [String]]) -> [Blocker] {
        var found: [pid_t: Blocker] = [:]
        for pid in pids.sorted() {
            guard let process = processes(pid), let blocker = classify(process) else { continue }
            let merged = (found[blocker.id]?.files ?? []) + (files[pid] ?? [])
            var seen = Set<String>()
            found[blocker.id] = Blocker(kind: blocker.kind, name: blocker.name, target: blocker.target,
                                        files: merged.filter { seen.insert($0).inserted })
        }
        return found.values.sorted { (rank($0), $0.name.lowercased(), $0.id) < (rank($1), $1.name.lowercased(), $1.id) }
    }

    private func rank(_ b: Blocker) -> Int {
        switch b.kind {
        case .app: return 0
        case .process: return 1
        case .protected: return 2
        }
    }

    private func classify(_ process: ProcInfo) -> Blocker? {
        func protected(_ reason: String) -> Blocker {
            Blocker(kind: .protected(reason: reason), name: process.name, target: process, files: [])
        }
        if process.pid == ownPID { return nil }
        if Self.spotlight.contains(process.name) {
            return protected("Spotlight is indexing the disk. It usually finishes by itself.")
        }
        if process.uid != ownUID {
            return protected(process.uid == 0 ? "A system process." : "Belongs to another user.")
        }
        if let app = owningApp(of: process), let target = processes(app.pid) {
            if let id = app.bundleID, let reason = Self.protectedApps[id] {
                return Blocker(kind: .protected(reason: reason), name: app.name, target: target, files: [])
            }
            // Agents inside /System that aren't real apps are managed by launchd.
            if !Self.isSystemSupport(app.bundlePath ?? process.path) {
                return Blocker(kind: .app, name: app.name, target: target, files: [])
            }
        }
        if Self.isSystemSupport(process.path) { return protected("Part of macOS.") }
        return Blocker(kind: .process(host: hostApp(of: process)?.name), name: process.name,
                       target: process, files: [])
    }

    /// The app a process *is*, or is a bundled helper of. Not merely one it was started from.
    private func owningApp(of process: ProcInfo) -> AppInfo? {
        if let bundle = Self.outermostApp(in: process.path),
           let app = apps.first(where: { $0.bundlePath == bundle }) { return app }
        return apps.first { $0.pid == process.pid }
    }

    /// The app a command was started from, e.g. Terminal for a shell.
    private func hostApp(of process: ProcInfo) -> AppInfo? {
        var parent = process.parent
        for _ in 0..<32 where parent > 1 {
            guard let p = processes(parent) else { return nil }
            if let app = owningApp(of: p) { return app }
            parent = p.parent
        }
        return nil
    }

    public static func outermostApp(in path: String) -> String? {
        var result = ""
        for part in path.split(separator: "/") {
            result += "/" + part
            if part.hasSuffix(".app") { return result }
        }
        return nil
    }

    static func isSystemSupport(_ path: String) -> Bool {
        if path.contains("/System/Applications/") { return false } // Preview, TextEdit, Safari…
        return ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/"].contains { path.hasPrefix($0) }
    }
}
