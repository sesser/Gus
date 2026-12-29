import Foundation
import GRDB

/// Why a backup folder can't be used (issue #97, R4), in the order the
/// reasons are looked for: the first that applies is reported.
public enum BackupFolderProblem: Hashable, Sendable, CaseIterable {
    case noneChosen
    /// Missing, not a folder, or its disk is not connected.
    case missing
    case notWritable
    case isSource, insideSource, containsSource
    case isDestination, insideDestination, containsDestination
    /// The catalog refers to a photo or video somewhere in it.
    case holdsLibraryPhotos
}

/// What the backup folder shares its physical disk with (R5): allowed, with a
/// warning.
public struct BackupDiskSharing: Hashable, Sendable {
    public var source: Bool
    public var destination: Bool

    public init(source: Bool = false, destination: Bool = false) {
        self.source = source
        self.destination = destination
    }

    public var isShared: Bool { source || destination }
}

public enum BackupFolderStatus: Hashable, Sendable {
    case refused(BackupFolderProblem)
    case usable(BackupDiskSharing)
}

/// Checks a backup folder before an import starts. It writes and removes one
/// small hidden file in the folder: permission bits say little on network and
/// FAT volumes, and the file also shows whether the source or destination is
/// the same folder reached another way (`FolderProbe`). Nothing is written to
/// the source or the destination.
public enum BackupFolderCheck {
    /// `source` is the whole card or the chosen folder; nil checks the rest.
    /// Reads and writes disks: never on the main actor.
    public static func run(folder: URL?, source: URL?, destination: URL, catalog: Catalog?) async throws -> BackupFolderStatus {
        guard let folder else { return .refused(.noneChosen) }
        guard let real = RealFolder(folder) else { return .refused(.missing) }
        let probe = ".backup-check-\(UUID().uuidString)"
        let file = URL(fileURLWithPath: real.path).appending(path: probe, directoryHint: .notDirectory)
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            try Data([1]).write(to: file, options: .withoutOverwriting)
        } catch {
            return .refused(RealFolder(folder) == real ? .notWritable : .missing)
        }
        let found = FolderProbe(folder: real, file: probe)
        if let source {
            switch found.relation(to: source) {
            case .same: return .refused(.isSource)
            case .inside: return .refused(.insideSource)
            case .contains: return .refused(.containsSource)
            case .separate: break
            }
        }
        switch found.relation(to: destination) {
        case .same: return .refused(.isDestination)
        case .inside: return .refused(.insideDestination)
        case .contains: return .refused(.containsDestination)
        case .separate: break
        }
        if let catalog, holdsMasters(of: try await catalog.masterFolders(), in: found) { return .refused(.holdsLibraryPhotos) }
        let destinationPath = RealFolder.nearest(to: destination.path)?.path
        return .usable(BackupDiskSharing(source: source.map { PhysicalDisk.isShared(real.path, $0.path) } ?? false,
                                         destination: destinationPath.map { PhysicalDisk.isShared(real.path, $0) } ?? false))
    }

    /// Whether the catalog refers to a file inside the folder, there or not. A
    /// volume that isn't mounted can't hold anything inside a folder that is.
    private static func holdsMasters(of folders: [MasterFolder], in probe: FolderProbe) -> Bool {
        let mounts = MountedVolumes.current()
        // Most masters share the folders above them: each is asked about once.
        var known: [String: Bool] = [:]
        func isInside(_ path: String) -> Bool {
            var passed: [String] = []
            var answer = false
            for path in RealFolder.upward(from: path) {
                if let earlier = known[path] {
                    answer = earlier
                    break
                }
                passed.append(path)
                if let folder = RealFolder(path: path), probe.isFolder(folder) {
                    answer = true
                    break
                }
            }
            for path in passed { known[path] = answer }
            return answer
        }
        return folders.contains { folder in
            guard let mount = mounts[folder.volumeIdentity] else { return false }
            let path = (mount as NSString).appendingPathComponent(folder.relativePath)
            // By the catalog's path, for files that are gone, and by where it leads.
            return isInside(path) || RealFolder.nearest(to: path).map { isInside($0.path) } == true
        }
    }
}

/// Mount points now, by the catalog's volume identity.
enum MountedVolumes {
    static func current() -> [String: String] {
        Dictionary(VolumeAvailability.mountedVolumes().map { ($0.identity, $0.mountPath) }, uniquingKeysWith: { first, _ in first })
    }
}

/// A folder the catalog has masters in.
struct MasterFolder: Hashable, Sendable {
    var volumeIdentity: String
    /// Within the volume; empty for its top.
    var relativePath: String
}

/// Where the library keeps a file that is also on the source being imported.
public struct LibraryCopy: Hashable, Sendable {
    var volumeIdentity: String
    /// Where the volume was mounted when last seen.
    var mountPath: String
    var relativePath: String
    var contentHash: String
}

extension Catalog {
    /// Every folder that holds a master.
    func masterFolders() async throws -> [MasterFolder] {
        try await database.read { db in
            // Trimming everything but slashes off the end leaves the folder.
            let rows = try Row.fetchCursor(db, sql: """
                SELECT DISTINCT volume.identity, rtrim(image.relativePath, replace(image.relativePath, '/', ''))
                FROM image JOIN volume ON volume.id = image.volumeId
                """)
            var folders: [MasterFolder] = []
            while let row = try rows.next() {
                let path: String = row[1]
                folders.append(MasterFolder(volumeIdentity: row[0], relativePath: String(path.dropLast())))
            }
            return folders
        }
    }

    /// The masters with these contents, by content hash.
    func libraryCopies(withHashes hashes: Set<String>) async throws -> [String: LibraryCopy] {
        guard !hashes.isEmpty else { return [:] }
        return try await database.read { db in
            var result: [String: LibraryCopy] = [:]
            for chunk in Array(hashes).chunked(into: 10_000) {
                let rows = try Row.fetchCursor(db, sql: """
                    SELECT volume.identity, volume.mountPath, image.relativePath, image.contentHash
                    FROM image JOIN volume ON volume.id = image.volumeId
                    WHERE image.contentHash IN (\(databaseQuestionMarks(count: chunk.count)))
                    """, arguments: StatementArguments(chunk))
                while let row = try rows.next() {
                    result[row[3]] = LibraryCopy(volumeIdentity: row[0], mountPath: row[1], relativePath: row[2], contentHash: row[3])
                }
            }
            return result
        }
    }
}

/// Where library copies lie under the destination folder (R3, R10, R15): the
/// backup of one goes to the same place under the backup folder.
public struct LibraryPlacement: Sendable {
    private let destination: URL
    private let real: RealFolder?
    private let mounts: [String: String]

    /// Reads the destination and the mounted volumes: never on the main actor.
    public init(destination: URL) {
        self.destination = destination.standardizedFileURL
        real = RealFolder(destination)
        mounts = MountedVolumes.current()
    }

    /// The file's path under the destination folder, or nil when it is stored
    /// elsewhere. By the catalog's path, whether or not the file is there now.
    public func path(of copy: LibraryCopy) -> [String]? {
        // A volume that isn't mounted holds only a destination that isn't there.
        guard let mount = mounts[copy.volumeIdentity] ?? (real == nil ? copy.mountPath : nil) else { return nil }
        let file = (mount as NSString).appendingPathComponent(copy.relativePath)
        var below = [(file as NSString).lastPathComponent]
        for folder in RealFolder.upward(from: (file as NSString).deletingLastPathComponent) {
            if folder == destination.path { return below }
            if let real, RealFolder(path: folder) == real { return below }
            below.insert((folder as NSString).lastPathComponent, at: 0)
        }
        return nil
    }

    public func path(of file: SourceFile) -> [String]? {
        file.libraryCopy.flatMap(path)
    }
}
