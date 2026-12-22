import Foundation

/// Whether two paths reach one file: the same path, a symbolic link to it
/// (or through a linked folder), another hard link, or a name the volume
/// takes for the same one. A copy, a clone included, is another file.
enum SameFile {
    /// `ifUnknown` is the answer when the two can't be compared (one is
    /// missing or can't be reached, or its volume has no file identifiers).
    /// Neither answer is safe for every caller, so each one gives its own.
    static func check(_ first: URL, _ second: URL, ifUnknown: Bool) -> Bool {
        let key: Set<URLResourceKey> = [.fileResourceIdentifierKey]
        guard let one = try? first.resolvingSymlinksInPath().resourceValues(forKeys: key).fileResourceIdentifier,
              let other = try? second.resolvingSymlinksInPath().resourceValues(forKeys: key).fileResourceIdentifier
        else { return ifUnknown }
        return one.isEqual(other)
    }

    /// The mount a file is reached through.
    struct Volume: Sendable, Equatable {
        var mountPath: String
        var isLocal: Bool

        /// Nil when the file, or what its volume says of itself, can't be read.
        static func of(_ url: URL) -> Volume? {
            guard let values = try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.volumeURLKey, .volumeIsLocalKey]),
                  let mount = values.volume, let isLocal = values.volumeIsLocal else { return nil }
            return Volume(mountPath: mount.standardizedFileURL.path, isLocal: isLocal)
        }
    }

    /// Whether deleting one of the two could delete the other: false only when
    /// they are known to be two files.
    ///
    /// A file identifier holds within one mount. A folder reached through two
    /// (two shares of a server, or this Mac's own shared folder and its local
    /// path) gives one file two identifiers, and nothing the volumes say of
    /// themselves rules that out: shares overlap, a server has several names,
    /// and any disk of this Mac, a card too, can be shared from it. So two
    /// volumes count as holding two files only when both are local.
    static func isPossible(_ first: URL, _ second: URL, volumeOf: (URL) -> Volume? = Volume.of) -> Bool {
        guard let one = volumeOf(first), let other = volumeOf(second) else { return true }
        if one.mountPath != other.mountPath, !(one.isLocal && other.isLocal) { return true }
        return check(first, second, ifUnknown: true)
    }
}
