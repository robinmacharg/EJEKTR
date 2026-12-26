import Foundation

public enum EjectResult: Equatable, Sendable {
    case ejected
    case refused(message: String, dissenter: pid_t?)
}

public enum Ejector {
    /// Ejects the whole disk, without macOS showing its own failure dialog.
    public static func eject(_ volume: Volume) async -> EjectResult {
        await withCheckedContinuation { done in
            FileManager.default.unmountVolume(
                at: volume.url, options: [.allPartitionsAndEjectDisk, .withoutUI]
            ) { error in
                guard let error = error as NSError? else { return done.resume(returning: .ejected) }
                let pid = (error.userInfo[NSFileManagerUnmountDissentingProcessIdentifierErrorKey] as? NSNumber)?.int32Value
                done.resume(returning: .refused(message: error.localizedDescription, dissenter: pid))
            }
        }
    }
}
