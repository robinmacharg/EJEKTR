import DiskArbitration
import Foundation
import IOKit

public struct Volume: Identifiable, Hashable, Sendable {
    public let url: URL
    public let name: String
    /// BSD name of the physical disk ("disk4"), shared by every volume that ejects together.
    /// Nil for network volumes.
    public let physicalDisk: String?

    public var id: String { url.path }

    public init(url: URL, name: String, physicalDisk: String?) {
        self.url = url
        self.name = name
        self.physicalDisk = physicalDisk
    }
}

/// What the system says about a mounted volume, before deciding whether to offer it.
public struct VolumeFacts {
    public var path: String
    public var name: String
    public var physicalDisk: String?
    public var isEjectable = false
    public var isRemovable = false
    public var isInternal = false
    public var isBrowsable = true

    public init(path: String, name: String, physicalDisk: String?) {
        self.path = path
        self.name = name
        self.physicalDisk = physicalDisk
    }
}

public enum VolumeFilter {
    /// External SSDs often report neither ejectable nor removable, so "not internal" counts too.
    public static func isOffered(_ v: VolumeFacts, bootDisk: String?) -> Bool {
        guard v.path != "/", v.isBrowsable, !v.path.hasPrefix("/System/") else { return false }
        if let disk = v.physicalDisk, disk == bootDisk { return false }
        return v.isEjectable || v.isRemovable || !v.isInternal
    }
}

public enum VolumeLister {
    public static func current() -> [Volume] {
        guard let session = DASessionCreate(nil) else { return [] }
        let bootDisk = physicalDisk(of: URL(fileURLWithPath: "/"), session: session)
        let keys: Set<URLResourceKey> = [
            .volumeLocalizedNameKey, .volumeIsEjectableKey, .volumeIsRemovableKey,
            .volumeIsInternalKey, .volumeIsBrowsableKey,
        ]
        let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: Array(keys), options: .skipHiddenVolumes) ?? []
        return urls.compactMap { url in
            guard let r = try? url.resourceValues(forKeys: keys) else { return nil }
            var facts = VolumeFacts(path: url.path, name: r.volumeLocalizedName ?? url.lastPathComponent,
                                    physicalDisk: physicalDisk(of: url, session: session))
            facts.isEjectable = r.volumeIsEjectable ?? false
            facts.isRemovable = r.volumeIsRemovable ?? false
            facts.isInternal = r.volumeIsInternal ?? false
            facts.isBrowsable = r.volumeIsBrowsable ?? true
            guard VolumeFilter.isOffered(facts, bootDisk: bootDisk) else { return nil }
            return Volume(url: url, name: facts.name, physicalDisk: facts.physicalDisk)
        }
    }

    public static func isMounted(_ path: String) -> Bool {
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil) ?? []
        return urls.contains { $0.path == path }
    }

    /// Walks up from the volume to the outermost whole disk. An APFS volume lives on a
    /// synthesised disk, so its own "whole disk" is not the one that gets ejected.
    static func physicalDisk(of url: URL, session: DASession) -> String? {
        guard let disk = DADiskCreateFromVolumePath(nil, session, url as CFURL) else { return nil }
        var entry = DADiskCopyIOMedia(disk)
        var result: String?
        while entry != 0 {
            if IOObjectConformsTo(entry, "IOMedia") != 0,
               property("Whole", of: entry) as? Bool == true,
               let name = property("BSD Name", of: entry) as? String {
                result = name
            }
            var parent: io_registry_entry_t = 0
            let status = IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent)
            IOObjectRelease(entry)
            entry = status == KERN_SUCCESS ? parent : 0
        }
        return result
    }

    private static func property(_ key: String, of entry: io_registry_entry_t) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, nil, 0)?.takeRetainedValue()
    }
}
