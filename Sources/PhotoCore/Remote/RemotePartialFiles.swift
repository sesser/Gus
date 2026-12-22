import Darwin
import Foundation
import os

/// The hidden files a server import downloads into, in the destination folder
/// itself so that a verified photo is moved, not copied: `.download-<UUID>.<extension>`.
///
/// Every ending of a photo removes its file. Only a crash or a power cut
/// leaves one, which nothing used to remove (issue #401). `sweep` does, at the
/// start of the next server import into that folder, for files that are
/// certainly this kind and certainly left over; everything else in the
/// folder belongs to the person.
enum RemotePartialFiles {
    static let prefix = ".download-"
    /// A download is given up after 30 s without a byte, and moved or removed
    /// right after its last one, so a day without a change is far past any run
    /// still going, in this copy of the app or another.
    static let staleAge: TimeInterval = 24 * 60 * 60
    private static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "remote-import")

    /// A new name in `folder` for a photo called `fileName` on the server.
    static func make(in folder: URL, for fileName: String) -> URL {
        let ext = (fileName as NSString).pathExtension
        return folder.appending(path: prefix + UUID().uuidString + (ext.isEmpty ? "" : "." + ext), directoryHint: .notDirectory)
    }

    /// Whether `make` could have made this name for a photo a server lists:
    /// the prefix, a UUID written as Foundation writes it, and a photo's
    /// extension.
    static func isName(_ name: String) -> Bool {
        guard name.hasPrefix(prefix) else { return false }
        let rest = name.dropFirst(prefix.count)
        let uuid = String(rest.prefix(36))
        guard UUID(uuidString: uuid)?.uuidString == uuid else { return false }
        let ending = rest.dropFirst(36)
        guard ending.first == "." else { return false }
        return SupportedFormats.photoExtensions.contains(ending.dropFirst().lowercased())
    }

    /// Whether the file at `path` is one of ours that nothing has touched for
    /// `staleAge`: a plain file (never a link or a folder), this user's, with
    /// one name, whose content, attributes and creation are all that old. The
    /// change date counts too because a finished download is given the photo's
    /// own, older modification date just before it is moved into place.
    static func isStale(_ path: String, now: Date) -> Bool {
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == geteuid(), info.st_nlink == 1 else {
            return false
        }
        let newest = [info.st_mtimespec, info.st_ctimespec, info.st_birthtimespec].map(\.tv_sec).max() ?? .max
        return Double(newest) < now.timeIntervalSince1970 - staleAge
    }

    /// Removes the stale downloads directly in `folder` (not in its
    /// subfolders: a download is never put in one). Returns how many.
    @discardableResult
    static func sweep(_ folder: URL, now: Date = Date()) -> Int {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return 0 }
        var removed = 0
        for name in names where isName(name) {
            let path = folder.appending(path: name, directoryHint: .notDirectory).path
            guard isStale(path, now: now) else { continue }
            // `unlink` removes this one name: never a folder, never what a link leads to.
            if unlink(path) == 0 {
                removed += 1
            } else {
                log.error("Could not remove a left-over download: \(String(cString: strerror(errno)), privacy: .public)")
            }
        }
        if removed > 0 { log.info("Removed \(removed) left-over downloads of an earlier import") }
        return removed
    }
}
