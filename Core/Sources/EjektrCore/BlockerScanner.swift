import CProc
import Foundation

public enum LsofParser {
    /// Parses `lsof -F pfn` output: a `p` line per process, then `f`/`n` lines per open file.
    public static func files(from output: String) -> [pid_t: [String]] {
        var result: [pid_t: [String]] = [:]
        var pid: pid_t?
        for line in output.split(separator: "\n") {
            let value = String(line.dropFirst())
            switch line.first {
            case "p": pid = pid_t(value)
            case "n":
                if let pid, !(result[pid]?.contains(value) ?? false) { result[pid, default: []].append(value) }
            default: break
            }
        }
        return result
    }
}

public enum BlockerScanner {
    /// Everything keeping any of `volumes` busy. `alsoSuspect` adds the PID macOS named when it
    /// refused an eject, which an unprivileged scan can miss.
    public static func scan(_ volumes: [Volume], alsoSuspect: pid_t? = nil) -> [Blocker] {
        var pids = Set<pid_t>()
        for volume in volumes { pids.formUnion(pidsUsing(volume.url.path)) }
        if let alsoSuspect { pids.insert(alsoSuspect) }
        guard !pids.isEmpty else { return [] }
        let resolver = BlockerResolver(apps: ProcessTable.runningApps(), processes: ProcessTable.info)
        return resolver.resolve(pids: pids, files: openFiles(on: volumes))
    }

    static func pidsUsing(_ path: String) -> Set<pid_t> {
        var buffer = [pid_t](repeating: 0, count: 4096)
        let count = cproc_pids_using_volume(path, &buffer, Int32(buffer.count))
        return count > 0 ? Set(buffer.prefix(Int(count)).filter { $0 > 0 }) : []
    }

    /// Only used for file names, so a timeout or failure costs detail rather than results.
    static func openFiles(on volumes: [Volume], timeout: TimeInterval = 5) -> [pid_t: [String]] {
        let lsof = Process()
        lsof.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        lsof.arguments = ["-w", "-nP", "-F", "pfn", "+f", "--"] + volumes.map(\.url.path)
        let pipe = Pipe()
        lsof.standardOutput = pipe
        lsof.standardError = FileHandle.nullDevice
        guard (try? lsof.run()) != nil else { return [:] }
        let killer = DispatchWorkItem { lsof.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        lsof.waitUntilExit()
        killer.cancel()
        return LsofParser.files(from: String(decoding: data, as: UTF8.self))
    }
}
