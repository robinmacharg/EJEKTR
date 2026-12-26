import AppKit

public enum CloseResult: Equatable, Sendable {
    case closed
    /// Still running when time ran out, probably showing a save prompt.
    case waiting
    /// The person pressed Cancel in the app.
    case cancelled
    case failed(String)
}

public struct Closer {
    public enum QuitReply: Equatable { case accepted, cancelled, unavailable }

    /// Asks an app to save its documents and quit. Replaceable, because the real one can prompt for consent.
    var saveAndQuit: (pid_t, TimeInterval) -> QuitReply

    public init(saveAndQuit: @escaping (pid_t, TimeInterval) -> QuitReply = Closer.sendSaveAndQuit) {
        self.saveAndQuit = saveAndQuit
    }

    /// Never force-quits. Protected blockers are refused.
    public func close(_ blocker: Blocker, timeout: TimeInterval = 60) async -> CloseResult {
        let target = blocker.target
        guard ProcessTable.isRunning(target) else { return .closed }
        switch blocker.kind {
        case .protected(let reason):
            return .failed(reason)
        case .process:
            guard kill(target.pid, Self.stopSignal(for: target)) == 0 || errno == ESRCH else {
                return .failed(String(cString: strerror(errno)))
            }
            return await waitForExit(target, timeout: timeout) ? .closed : .waiting
        case .app:
            let deadline = Date().addingTimeInterval(timeout)
            let send = saveAndQuit
            // Blocks until the app answers, which may be after the person deals with a save prompt.
            let reply = await Task.detached { send(target.pid, timeout) }.value
            switch reply {
            case .accepted: break
            case .cancelled: return .cancelled
            case .unavailable:
                // No consent, or the app doesn't understand: a normal quit, where the app asks about unsaved work.
                NSRunningApplication(processIdentifier: target.pid)?.terminate()
            }
            return await waitForExit(target, timeout: deadline.timeIntervalSinceNow) ? .closed : .waiting
        }
    }

    /// Discards unsaved work. Only call after the person has explicitly confirmed it.
    public func forceQuit(_ blocker: Blocker) async -> CloseResult {
        if case .protected(let reason) = blocker.kind { return .failed(reason) }
        guard ProcessTable.isRunning(blocker.target) else { return .closed }
        guard kill(blocker.target.pid, SIGKILL) == 0 || errno == ESRCH else {
            return .failed(String(cString: strerror(errno)))
        }
        return await waitForExit(blocker.target, timeout: 5) ? .closed : .waiting
    }

    /// Interactive shells ignore SIGTERM; a hangup is what closing the terminal window sends.
    static func stopSignal(for process: ProcInfo) -> Int32 {
        let shells: Set<String> = ["zsh", "bash", "sh", "fish", "tcsh", "csh", "ksh", "dash"]
        return shells.contains(process.name) ? SIGHUP : SIGTERM
    }

    private func waitForExit(_ process: ProcInfo, timeout: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while ProcessTable.isRunning(process) {
            if Date() > deadline || Task.isCancelled { return false }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return true
    }

    /// `quit saving yes`, as AppleScript would send it.
    public static func quitEvent(for pid: pid_t) -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEQuitApplication),
            targetDescriptor: NSAppleEventDescriptor(processIdentifier: pid),
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(NSAppleEventDescriptor(enumCode: OSType(kAEYes)), forKeyword: AEKeyword(keyAESaveOptions))
        return event
    }

    public static func sendSaveAndQuit(_ pid: pid_t, timeout: TimeInterval) -> QuitReply {
        do {
            let reply = try quitEvent(for: pid).sendEvent(options: [.waitForReply, .canInteract], timeout: timeout)
            let code = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber))?.int32Value ?? 0
            return classify(status: code)
        } catch {
            return classify(status: Int32((error as NSError).code))
        }
    }

    static func classify(status: Int32) -> QuitReply {
        switch status {
        case 0, Int32(errAETimeout), Int32(connectionInvalid): return .accepted
        case Int32(userCanceledErr): return .cancelled
        default: return .unavailable
        }
    }
}
