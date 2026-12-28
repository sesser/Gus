import Darwin
import Foundation

/// A folder as the file system knows it, whatever path leads to it: symbolic
/// links, letter case and firmlinks (`/System/Volumes/Data/Users`) all give
/// the same one. The backup checks compare folders by this, never by path.
struct RealFolder: Hashable, Sendable {
    /// Without symbolic links.
    var path: String
    var device: Int32
    var inode: UInt64
    /// On a disk of this Mac rather than a server's.
    var isLocal: Bool

    /// Nil when there is no folder at `path`, or it can't be reached.
    init?(path: String) {
        var info = stat()
        guard stat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR, let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        var volume = statfs()
        guard statfs(path, &volume) == 0 else { return nil }
        self.path = String(cString: resolved)
        device = info.st_dev
        inode = info.st_ino
        isLocal = volume.f_flags & UInt32(MNT_LOCAL) != 0
    }

    init?(_ url: URL) { self.init(path: url.path) }

    /// The folder at `path`, or the nearest one above it that exists.
    static func nearest(to path: String) -> RealFolder? {
        var path = path
        while true {
            if let folder = RealFolder(path: path) { return folder }
            let parent = (path as NSString).deletingLastPathComponent
            guard parent != path, !parent.isEmpty else { return nil }
            path = parent
        }
    }

    /// `path` and every folder above it, nearest first.
    static func upward(from path: String) -> [String] {
        var result = [path], path = path
        while path != "/", !path.isEmpty {
            path = (path as NSString).deletingLastPathComponent
            result.append(path)
        }
        return result
    }

    static func == (one: Self, other: Self) -> Bool { one.device == other.device && one.inode == other.inode }

    func hash(into hasher: inout Hasher) {
        hasher.combine(device)
        hasher.combine(inode)
    }
}

/// Finds one folder again among others. Within one mount a folder's identifier
/// tells; a folder of a server can be reached through two mounts, which give it
/// two identifiers (`SameFile`), so there a file put into the folder tells: if
/// it shows up under the other path too, the two are one.
struct FolderProbe {
    let folder: RealFolder
    /// The name of a file now lying in `folder`; nil compares identifiers only.
    var file: String?

    enum Relation: Equatable {
        case same
        /// The probed folder lies in the other one.
        case inside
        /// The other folder lies in the probed one.
        case contains
        case separate
    }

    /// Whether `other` is the probed folder.
    func isFolder(_ other: RealFolder) -> Bool {
        if other == folder { return true }
        guard let file, mayBeOneThroughTwoMounts(other) else { return false }
        return Self.exists(other.path + "/" + file)
    }

    /// How the probed folder lies to the one at `url`, which need not exist yet.
    func relation(to url: URL) -> Relation {
        guard let nearest = RealFolder.nearest(to: url.path) else { return .separate }
        let exists = RealFolder(url) != nil
        if exists, isFolder(nearest) { return .same }
        for path in RealFolder.upward(from: nearest.path) {
            if let above = RealFolder(path: path), isFolder(above) { return .contains }
        }
        guard exists else { return .separate }
        var below = ""
        for path in RealFolder.upward(from: folder.path) {
            if let above = RealFolder(path: path), above == nearest { return .inside }
            // Through another mount the folder keeps its place below the other one.
            if let file, mayBeOneThroughTwoMounts(nearest), Self.exists(nearest.path + below + "/" + file) { return .inside }
            below = "/" + (path as NSString).lastPathComponent + below
        }
        return .separate
    }

    private func mayBeOneThroughTwoMounts(_ other: RealFolder) -> Bool {
        other.device != folder.device && !(other.isLocal && folder.isLocal)
    }

    private static func exists(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0
    }
}
