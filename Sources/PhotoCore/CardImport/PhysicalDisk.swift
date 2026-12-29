import Darwin
import Foundation
import IOKit

/// Whether two folders are on one physical drive, where the system can tell:
/// two volumes of one drive fail, and can be erased, together.
enum PhysicalDisk {
    /// Two folders whose drives aren't known count as on one disk only when
    /// they are on one volume, so two shares of a server say nothing.
    static func isShared(_ first: String, _ second: String) -> Bool {
        guard let one = volume(of: first), let other = volume(of: second) else { return false }
        if one.id == other.id { return true }
        let drives = (drives(ofDevice: one.device), drives(ofDevice: other.device))
        return !drives.0.isDisjoint(with: drives.1)
    }

    private static func volume(of path: String) -> (id: [Int32], device: String)? {
        var info = statfs()
        guard statfs(path, &info) == 0 else { return nil }
        let device = withUnsafeBytes(of: info.f_mntfromname) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
        return ([info.f_fsid.val.0, info.f_fsid.val.1], device)
    }

    /// The registry's identifiers of the drives under a volume's device
    /// ("/dev/disk3s1"): more than one for a Fusion Drive or a RAID set, none
    /// for a network volume. An APFS volume's device is a disk made up by the
    /// container, so the drive is looked for above it.
    static func drives(ofDevice device: String) -> Set<UInt64> {
        let prefix = "/dev/"
        guard device.hasPrefix(prefix),
              let matching = IOBSDNameMatching(kIOMainPortDefault, 0, String(device.dropFirst(prefix.count))) else { return [] }
        let media = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard media != IO_OBJECT_NULL else { return [] }
        defer { IOObjectRelease(media) }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryCreateIterator(media, kIOServicePlane,
                                            IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents),
                                            &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var found: Set<UInt64> = []
        while case let entry = IOIteratorNext(iterator), entry != IO_OBJECT_NULL {
            defer { IOObjectRelease(entry) }
            guard IOObjectConformsTo(entry, "IOBlockStorageDevice") != 0 else { continue }
            var id: UInt64 = 0
            if IORegistryEntryGetRegistryEntryID(entry, &id) == KERN_SUCCESS { found.insert(id) }
        }
        return found
    }
}
