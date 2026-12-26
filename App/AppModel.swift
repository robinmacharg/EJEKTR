import AppKit
import EjektrCore

/// A physical disk and every volume that leaves with it.
struct Disk: Identifiable, Equatable {
    let volumes: [Volume]
    var id: String { volumes[0].physicalDisk ?? volumes[0].id }
    var name: String { volumes.map(\.name).joined(separator: ", ") }

    static func group(_ volumes: [Volume]) -> [Disk] {
        Dictionary(grouping: volumes) { $0.physicalDisk ?? $0.id }.values
            .map { Disk(volumes: $0.sorted { $0.id < $1.id }) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

struct DiskStatus: Equatable {
    var blockers: [Blocker] = []
    /// What is happening now, e.g. "Ejecting…". Buttons are disabled while set.
    var busy: String?
    var message: String?
    /// Per-blocker progress or outcome.
    var notes: [pid_t: String] = [:]
    /// Blockers that didn't close when asked, so force quitting is offered.
    var stuck: Set<pid_t> = []
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var disks: [Disk] = []
    @Published private(set) var status: [Disk.ID: DiskStatus] = [:]
    /// Set when macOS has just refused to eject this disk.
    @Published var alertedDisk: Disk.ID?

    var onEjectFailure: (() -> Void)?
    private var watcher: EjectFailureWatcher!
    private let closer = Closer()

    init() {
        watcher = EjectFailureWatcher { [weak self] paths in
            MainActor.assumeIsolated { self?.ejectFailed(paths) }
        }
        watcher.start()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reloadDisks() }
            }
        }
        reloadDisks()
    }

    func reloadDisks() {
        disks = Disk.group(VolumeLister.current())
        let ids = Set(disks.map(\.id))
        status = status.filter { ids.contains($0.key) }
        if let id = alertedDisk, !ids.contains(id) { alertedDisk = nil }
    }

    func refresh() {
        reloadDisks()
        for disk in disks where status[disk.id]?.busy == nil {
            Task { await scan(disk) }
        }
    }

    private func ejectFailed(_ paths: [String]) {
        reloadDisks()
        guard let disk = disks.first(where: { $0.volumes.contains { paths.contains($0.url.path) } }) else { return }
        alertedDisk = disk.id
        Task {
            await scan(disk)
            onEjectFailure?()
        }
    }

    @discardableResult
    func scan(_ disk: Disk, alsoSuspect: pid_t? = nil) async -> [Blocker] {
        let blockers = await Task.detached { BlockerScanner.scan(disk.volumes, alsoSuspect: alsoSuspect) }.value
        update(disk) { s in
            s.blockers = blockers
            let pids = Set(blockers.map(\.id))
            s.notes = s.notes.filter { pids.contains($0.key) }
            s.stuck.formIntersection(pids)
        }
        return blockers
    }

    func eject(_ disk: Disk) {
        run(disk) { await self.ejectNow(disk) }
    }

    /// Closes every app using the disk, then ejects if nothing is left in the way.
    func closeAppsAndEject(_ disk: Disk) {
        run(disk) {
            let apps = await self.scan(disk).filter(\.isApp)
            self.update(disk) { $0.busy = "Saving and closing…" }
            await withTaskGroup(of: Void.self) { group in
                for app in apps { group.addTask { await self.closeOne(app, on: disk) } }
            }
            let left = await self.scan(disk)
            if left.contains(where: \.isApp) {
                self.update(disk) { $0.message = "Not ejected: something is still open." }
            } else {
                await self.ejectNow(disk)
            }
        }
    }

    func close(_ blocker: Blocker, on disk: Disk) {
        run(disk) {
            await self.closeOne(blocker, on: disk)
            await self.scan(disk)
        }
    }

    func forceQuit(_ blocker: Blocker, on disk: Disk) {
        run(disk) {
            if case .failed(let why) = await self.closer.forceQuit(blocker) {
                self.update(disk) { $0.notes[blocker.id] = why }
            }
            await self.scan(disk)
        }
    }

    private func closeOne(_ blocker: Blocker, on disk: Disk) async {
        update(disk) { $0.notes[blocker.id] = blocker.isApp ? "Closing… it may ask you about unsaved work" : "Stopping…" }
        let result = await closer.close(blocker)
        update(disk) { s in
            switch result {
            case .closed: s.notes[blocker.id] = nil
            case .cancelled: s.notes[blocker.id] = "You cancelled closing this app"
            case .waiting:
                s.notes[blocker.id] = "Still running"
                s.stuck.insert(blocker.id)
            case .failed(let why): s.notes[blocker.id] = why
            }
        }
    }

    private func ejectNow(_ disk: Disk) async {
        update(disk) { $0.busy = "Ejecting…" }
        watcher.beginOwnEject(disk.volumes)
        let result = await Ejector.eject(disk.volumes[0])
        // The approval callback hops through the main queue; let it land before listening again.
        try? await Task.sleep(for: .milliseconds(200))
        watcher.endOwnEject(disk.volumes)
        switch result {
        case .ejected: reloadDisks()
        case .refused(let message, let dissenter):
            let blockers = await scan(disk, alsoSuspect: dissenter)
            update(disk) {
                $0.message = blockers.isEmpty ? message : "Still in use by \(blockers.map(\.name).joined(separator: ", "))."
            }
        }
    }

    private func run(_ disk: Disk, _ work: @escaping () async -> Void) {
        guard status[disk.id]?.busy == nil else { return }
        update(disk) { $0.busy = "Checking…"; $0.message = nil }
        Task {
            await work()
            update(disk) { $0.busy = nil }
        }
    }

    private func update(_ disk: Disk, _ change: (inout DiskStatus) -> Void) {
        guard disks.contains(where: { $0.id == disk.id }) else { return }
        change(&status[disk.id, default: DiskStatus()])
    }
}
