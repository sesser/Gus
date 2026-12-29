import Darwin
import Foundation

/// The backup folder of a running import (issue #97). It writes only new files
/// under it, never replaces one, and never makes the folder itself again: once
/// its disk has gone, that could put the "backup" on the startup disk.
struct BackupFolder: Sendable {
    /// Read errors of the file being copied, apart from errors writing the copy.
    struct SourceReadFailure: Error {
        var underlying: any Error
    }

    enum Outcome: Equatable {
        case copied
        case alreadyThere
        /// Its content is another file's of this import, backed up already.
        case twin
        case failed(BackupFailure)
    }

    /// What lies at a path, compared with a file of the source.
    enum Occupant: Equatable {
        case none
        /// Read back around the file cache, and the same.
        case same
        case other
    }

    /// One file to back up.
    struct Item {
        var file: SourceFile
        /// Its path below the backup folder.
        var path: [String]
        /// The source's content hash, when it is known.
        var hash: String?
        /// Its verified copy at the destination, read in place of the source:
        /// a card is slower, and may be gone by now.
        var copy: URL?
        /// Read back a moment ago, while its name was chosen, and the same.
        var wasFound = false
    }

    let url: URL
    private let source: URL
    private let destination: URL
    private let folder: RealFolder?
    private let volume: SourceVolume?
    private let steps: CopyImporter.Steps

    init(_ url: URL, source: URL, destination: URL, steps: CopyImporter.Steps) {
        self.url = url
        self.source = source
        self.destination = destination
        self.steps = steps
        folder = RealFolder(url)
        volume = SourceVolume.of(url)
    }

    /// The folder is there, on the volume it was on when the import began.
    var isAvailable: Bool {
        guard let folder, let volume, let now = RealFolder(url) else { return false }
        return now.inode == folder.inode && SourceVolume.of(url) == volume
    }

    func url(of path: [String]) -> URL { Self.url(of: path, in: url) }

    private static func url(of path: [String], in folder: URL) -> URL {
        path.enumerated().reduce(folder) {
            $0.appending(path: $1.element, directoryHint: $1.offset == path.count - 1 ? .notDirectory : .isDirectory)
        }
    }

    /// `hash` gives the source's content hash; asked only when the sizes match.
    func occupant(of path: [String], size: Int64, hash: () throws -> String, read: (Int64) -> Void) throws -> Occupant {
        let place = url(of: path)
        var info = stat()
        guard lstat(place.path, &info) == 0 else { return .none }
        guard stat(place.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size == size else { return .other }
        let expected = try hash()
        // A file that can't be read is not a backup.
        guard let found = try? CopyImporter.hash(of: place, uncached: true, progress: read) else { return .other }
        return found == expected ? .same : .other
    }

    /// Copies one file, or finds it there. Nothing here stops half way: a Stop
    /// waits for the shot in progress. `written`: bytes of the copy;
    /// `read`: any bytes read back.
    func backUp(_ item: Item, secured: Set<String>, written: (Int64) -> Void, read: (Int64) -> Void) async
        -> (outcome: Outcome, hash: String?) {
        guard isAvailable else { return (.failed(.folderUnavailable), nil) }
        var hash = item.hash
        do {
            func sourceHash() throws -> String {
                if let hash { return hash }
                let found = try readSource { try CopyImporter.hash(of: item.file.url, uncached: false, progress: read) }
                hash = found
                return found
            }
            if let known = item.hash ?? item.file.libraryCopy?.contentHash, secured.contains(known), try sourceHash() == known {
                return (.twin, known)
            }
            let place = url(of: item.path)
            let found = item.wasFound ? .same : try occupant(of: item.path, size: item.file.size, hash: sourceHash, read: read)
            switch found {
            case .other: return (.failed(isAvailable ? .nameTaken : .folderUnavailable), hash)
            case .same:
                // One physical file is not two copies, whatever leads to it:
                // not the original's, and not the one at the destination, a
                // file's of the library included (it has the same path there).
                let others = [item.file.url, item.copy, Self.url(of: item.path, in: destination)].compactMap { $0 }
                // Nor is a link, which holds nothing itself.
                guard Self.isRegularFile(place), try leadsNowhereElse(place.deletingLastPathComponent()),
                      !others.contains(where: { Self.isOneFile(place, $0) }) else { throw CocoaError(.fileWriteFileExists) }
                return isAvailable ? (.alreadyThere, hash) : (.failed(.folderUnavailable), hash)
            case .none: break
            }
            try makeFolders(for: item.path)
            let expected = hash ?? item.file.libraryCopy?.contentHash
            func copy(_ from: URL, open: (URL) throws -> FileHandle) async throws -> String? {
                try await CopyImporter.copySteps(from, to: place, modifiedAt: item.file.modifiedAt, expected: expected,
                                                 checksCancellation: false, isUnbuffered: true, wrote: steps.wrote, open: open,
                                                 isDuplicate: { item.hash == nil && secured.contains($0) },
                                                 progress: written, readBack: read, sawHash: { hash = $0 })
            }
            let made: String?
            if let verified = item.copy {
                do {
                    made = try await copy(verified) { try FileHandle(forReadingFrom: $0) }
                } catch where error is SourceReadFailure || error is CopyImporter.SourceChanged {
                    // The copy at the destination changed or went: the original tells.
                    made = try await copy(item.file.url, open: steps.openSource)
                }
            } else {
                made = try await copy(item.file.url, open: steps.openSource)
            }
            guard isAvailable else { return (.failed(.folderUnavailable), hash) }
            return (made == nil ? .twin : .copied, hash)
        } catch {
            return (.failed(isAvailable ? Self.reason(error, isBackup: true) : .folderUnavailable), hash)
        }
    }

    private func readSource<T>(_ body: () throws -> T) throws -> T {
        do { return try body() } catch { throw SourceReadFailure(underlying: error) }
    }

    /// Makes the folders below the backup folder, one at a time, so a backup
    /// folder that has just gone is an error and not made again.
    private func makeFolders(for path: [String]) throws {
        var place = url
        for name in path.dropLast() {
            place.append(path: name, directoryHint: .isDirectory)
            guard mkdir(place.path, 0o777) != 0 else { continue }
            let code = errno
            guard code == EEXIST, RealFolder(place) != nil else { throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO) }
        }
        guard try leadsNowhereElse(place) else { throw CocoaError(.fileWriteFileExists) }
    }

    /// Whether a folder below the backup folder really is there, or at least
    /// not, through a symbolic link, in the destination or the source.
    private func leadsNowhereElse(_ place: URL) throws -> Bool {
        guard let folder, let real = RealFolder(place) else { throw POSIXError(.ENOENT) }
        if real.path == folder.path || real.path.hasPrefix(folder.path == "/" ? "/" : folder.path + "/") { return true }
        let probe = FolderProbe(folder: real)
        return [source, destination].allSatisfy { ![.same, .inside].contains(probe.relation(to: $0)) }
    }

    /// A file, not a symbolic link to one.
    private static func isRegularFile(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && info.st_mode & S_IFMT == S_IFREG
    }

    /// One file by two names, a hard or symbolic link. Within a mount only: the
    /// folders were checked before the import for being one through two mounts.
    static func isOneFile(_ first: URL, _ second: URL) -> Bool {
        var one = stat(), other = stat()
        guard stat(first.path, &one) == 0, stat(second.path, &other) == 0 else { return false }
        return one.st_dev == other.st_dev && one.st_ino == other.st_ino
    }

    /// Why copying failed, in the summary's terms.
    static func reason(_ error: any Error, isBackup: Bool) -> BackupFailure {
        switch error {
        case is SourceReadFailure: return .sourceUnreadable
        case is CopyImporter.VerificationFailed, is CopyImporter.SourceChanged: return .mismatch
        default: break
        }
        if isOutOfSpace(error) { return .noSpace }
        if isBackup, CopyImporter.isLost(error) { return .folderUnavailable }
        return .other(text(error))
    }

    static func text(_ error: any Error) -> String {
        switch error {
        case let error as SourceReadFailure: error.underlying.localizedDescription
        case let error as CopyImporter.PathTaken: error.description
        case let error as CopyImporter.VerificationFailed: error.description
        default: error.localizedDescription
        }
    }

    private static func isOutOfSpace(_ error: any Error) -> Bool {
        if let error = error as? POSIXError { return error.code == .ENOSPC || error.code == .EDQUOT }
        if let error = error as? CocoaError, error.code == .fileWriteOutOfSpace { return true }
        return ((error as NSError).userInfo[NSUnderlyingErrorKey] as? any Error).map(isOutOfSpace) ?? false
    }
}
