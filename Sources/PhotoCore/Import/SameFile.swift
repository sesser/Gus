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
}
