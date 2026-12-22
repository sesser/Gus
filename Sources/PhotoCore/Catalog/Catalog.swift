import Foundation
import GRDB

/// The photo catalog: a SQLite database of volumes, masters, versions and their
/// organization. All access is async and safe from any task.
public final class Catalog: Sendable {
    public let database: any DatabaseWriter

    /// A catalog whose schema this build can't use (issue #392). Nothing in
    /// it was changed.
    public enum IncompatibleSchema: Error, Equatable, Sendable, CustomStringConvertible {
        /// A newer build migrated it: it records migrations this build
        /// doesn't know (their identifiers, sorted).
        case newer(unknownMigrations: [String])
        /// It lacks migrations this build has (in their order). Only a
        /// read-only open refuses this; `open` migrates it.
        case older(missingMigrations: [String])

        public var description: String {
            switch self {
            case .newer(let unknown):
                "The catalog was changed by a newer version of the app (migrations \(unknown.joined(separator: ", ")) "
                    + "are unknown to this one). Use a newer version; nothing was changed."
            case .older(let missing):
                "The catalog is older than this version of the app (migrations \(missing.joined(separator: ", ")) "
                    + "have not run). Open it in the app first to update it; nothing was changed."
            }
        }
    }

    /// How long a connection waits for another connection, in this process
    /// or another, to finish writing before it fails with `SQLITE_BUSY`.
    /// Writes are short; the wait covers a write from `photocli` or a second
    /// pool overlapping one of the app's (issue #392).
    public static let busyTimeout: TimeInterval = 5

    /// Opens (creating if needed) the catalog at `url` in WAL mode and runs
    /// migrations. This is the one way a catalog on disk is migrated, so what
    /// has to come before a migration is here, for every program (issue #395;
    /// `CatalogBackups.prepareForOpening`): an existing catalog with
    /// migrations to run is checked and copied to `Backups` beside it first.
    ///
    /// Throws, with nothing in the catalog changed, `IncompatibleSchema.newer`
    /// when a newer build has migrated it, `DamagedCatalog` when it fails the
    /// check or SQLite can't read it, and `CatalogBackupFailure` when the copy
    /// can't be made. `now` is the time the copy is dated.
    public static func open(at url: URL, now: Date = Date()) throws -> Catalog {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let backups = CatalogBackups(catalogFileURL: url)
        try backups.prepareForOpening(now: now)
        let pool: DatabasePool
        do {
            pool = try DatabasePool(path: url.path, configuration: makeConfiguration())
            if let mismatch = try pool.read({ db in try schemaMismatch(db, requiringAll: false) }) {
                throw mismatch
            }
        } catch where CatalogFile.isDamage(error) {
            throw backups.damaged(CatalogFile.problem(error))
        }
        return try Catalog(database: pool)
    }

    /// A catalog folder a read-only open can't use: the catalog has no `-wal`
    /// (or `-shm`) file and the folder can't be written, so SQLite can't make
    /// them (a read-only volume, or a folder without write permission).
    public struct UnwritableFolder: Error, Equatable, Sendable, CustomStringConvertible {
        public var folder: String
        /// The system's reason (`strerror`), such as "Permission denied".
        public var reason: String

        public var description: String {
            "The catalog in \(folder) can't be read: SQLite has to create its -wal and -shm files beside it, "
                + "and the folder can't be written (\(reason)). Make the folder writable, or copy the library "
                + "to a disk you can write to."
        }
    }

    /// Opens an existing catalog for reading only: no catalog or folder is
    /// created, no migration runs, nothing in the catalog file is written, and
    /// any write throws. The read commands (`query`, `mask list`, `render`,
    /// `export`, `--dry-run`) open with it and take no library lock (#234).
    ///
    /// What it touches beside the catalog (#222, #392 Q2): a WAL database is
    /// read through its `-wal` file and the `-shm` WAL index, and a read-only
    /// connection can't create the `-wal` (SQLite fails with error 14). So
    /// when the catalog is a WAL database (its header says so) with no `-wal`
    /// (only `catalog.sqlite` was copied or restored), this creates an empty
    /// one, with the catalog's permissions, which is the state SQLite itself
    /// leaves; SQLite then creates the `-shm` and every read writes it. Both
    /// stay after the read. An empty `-wal` holds no transactions, so the
    /// catalog's contents are unchanged. A file that isn't a WAL database
    /// (damaged, say) gets nothing beside it and fails to open as before. In
    /// a folder that can't be written and lacks either file it throws
    /// `UnwritableFolder`.
    ///
    /// Reads assume the schema this build knows, so a catalog that is not
    /// exactly at this build's migrations throws `IncompatibleSchema`
    /// (`newer` or `older`).
    public static func openForReading(at url: URL) throws -> Catalog {
        let queue = try readOnlyQueue(at: url)
        if let mismatch = try queue.read({ db in try schemaMismatch(db, requiringAll: true) }) {
            throw mismatch
        }
        return Catalog(unmigrated: queue)
    }

    /// The read-only connection of `openForReading`, whatever the catalog's
    /// schema.
    static func readOnlyQueue(at url: URL) throws -> DatabaseQueue {
        var configuration = makeConfiguration()
        configuration.readonly = true
        // SQLite keeps the -wal and -shm beside the file a symlinked catalog
        // points to, so that is where the -wal is made and checked for.
        let resolved = url.resolvingSymlinksInPath()
        var attempt = 0
        while true {
            attempt += 1
            let walFailure = createEmptyWALIfMissing(for: resolved)
            do {
                return try DatabaseQueue(path: url.path, configuration: configuration)
            } catch let error as DatabaseError where error.resultCode == .SQLITE_CANTOPEN {
                let folder = resolved.deletingLastPathComponent().path
                if let code = walFailure ?? (access(folder, W_OK) == 0 ? nil : errno) {
                    throw UnwritableFolder(folder: folder, reason: String(cString: strerror(code)))
                }
                // The last writer closing can remove the -wal between its
                // creation and the open (persistent WAL is off); once more.
                guard attempt < 2 else { throw error }
            }
        }
    }

    /// Creates an empty `-wal` file beside a WAL-mode catalog when there is
    /// none, with the catalog's permissions. Returns `errno` when it couldn't
    /// (nil when it made one, one was there, or the file is not a WAL
    /// database).
    private static func createEmptyWALIfMissing(for url: URL) -> Int32? {
        // Looked for first: `isWALDatabase` opens and closes the catalog's file,
        // and closing any descriptor of it drops the locks this process's own
        // connections hold (POSIX locks). While the app has it open, it is there.
        guard access(url.path + "-wal", F_OK) != 0, isWALDatabase(url) else { return nil }
        var info = stat()
        let mode = stat(url.path, &info) == 0 ? mode_t(info.st_mode & 0o777) : 0o644
        let descriptor = Darwin.open(url.path + "-wal", O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, mode)
        guard descriptor >= 0 else { return errno == EEXIST ? nil : errno }
        Darwin.close(descriptor)
        return nil
    }

    /// Whether `url` starts with an SQLite header in WAL mode: the magic
    /// string, then file format versions (bytes 18 and 19) of 2.
    static func isWALDatabase(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 20), header.count == 20 else { return false }
        return header.prefix(16) == Data("SQLite format 3\u{0}".utf8) && (header[18] == 2 || header[19] == 2)
    }

    /// Why this build can't use the catalog as it is, if it can't. A newer
    /// catalog always counts; a missing migration only with `requiringAll`.
    static func schemaMismatch(_ db: Database, requiringAll: Bool) throws -> IncompatibleSchema? {
        let migrator = CatalogSchema.migrator
        let applied = try migrator.appliedIdentifiers(db)
        let unknown = applied.subtracting(migrator.migrations)
        if !unknown.isEmpty {
            return .newer(unknownMigrations: unknown.sorted())
        }
        let missing = migrator.migrations.filter { !applied.contains($0) }
        if requiringAll, !missing.isEmpty {
            return .older(missingMigrations: missing)
        }
        return nil
    }

    /// A private in-memory catalog, for tests and previews.
    public static func makeInMemory() throws -> Catalog {
        try Catalog(database: DatabaseQueue(configuration: makeConfiguration()))
    }

    init(database: any DatabaseWriter) throws {
        self.database = database
        try CatalogSchema.migrator.migrate(database)
    }

    private init(unmigrated database: any DatabaseWriter) {
        self.database = database
    }

    /// How the catalog's connections sync their commits; one write asks for
    /// more and puts this back (`beginUploadAttempt`).
    static let synchronous = "NORMAL"

    private static func makeConfiguration() -> Configuration {
        var configuration = Configuration()
        configuration.foreignKeysEnabled = true
        configuration.label = "catalog"
        // Writes begin with BEGIN IMMEDIATE (GRDB's default for a writer), so
        // SQLite's busy handler applies to them in WAL mode. A pool's readers
        // already wait (GRDB gives them 10 s unless set).
        configuration.busyMode = .timeout(busyTimeout)
        configuration.prepareDatabase { db in
            // WAL with NORMAL sync is durable across app crashes; only a power loss
            // can drop the last few transactions.
            try db.execute(sql: "PRAGMA synchronous = \(Self.synchronous)")
        }
        return configuration
    }
}

// MARK: - Volumes

/// What the file system says about a volume.
public struct VolumeDescriptor: Hashable, Sendable {
    public var identity: String
    public var name: String
    public var mountPath: String
    public var isRemovable: Bool
    public var isNetwork: Bool

    public init(identity: String, name: String, mountPath: String, isRemovable: Bool = false, isNetwork: Bool = false) {
        self.identity = identity
        self.name = name
        self.mountPath = mountPath
        self.isRemovable = isRemovable
        self.isNetwork = isNetwork
    }
}

extension Catalog {
    /// Inserts the volume or refreshes its name and mount point.
    public func registerVolume(_ descriptor: VolumeDescriptor, seenAt date: Date = Date()) async throws -> VolumeRecord {
        try await database.write { db in
            if var existing = try VolumeRecord.filter(VolumeRecord.Columns.identity == descriptor.identity).fetchOne(db) {
                existing.name = descriptor.name
                existing.mountPath = descriptor.mountPath
                existing.isRemovable = descriptor.isRemovable
                existing.isNetwork = descriptor.isNetwork
                existing.lastSeenAt = date
                try existing.update(db)
                return existing
            }
            var record = VolumeRecord(id: nil, identity: descriptor.identity, name: descriptor.name,
                                      mountPath: descriptor.mountPath, isRemovable: descriptor.isRemovable,
                                      isNetwork: descriptor.isNetwork, lastSeenAt: date)
            try record.insert(db)
            return record
        }
    }

    public func volumes() async throws -> [VolumeRecord] {
        try await database.read { db in try VolumeRecord.order(VolumeRecord.Columns.id).fetchAll(db) }
    }

    public func updateVolume(id: Int64, mountPath: String, seenAt date: Date = Date()) async throws {
        try await database.write { db in
            _ = try VolumeRecord.filter(key: id).updateAll(db, [
                VolumeRecord.Columns.mountPath.set(to: mountPath),
                VolumeRecord.Columns.lastSeenAt.set(to: date),
            ])
        }
    }
}

// MARK: - Projects

public struct ProjectSummary: Hashable, Sendable, Identifiable {
    public var project: ProjectRecord
    public var versionCount: Int
    public var id: Int64 { project.id ?? 0 }
}

extension Catalog {
    public func createProject(name: String, sourcePath: String? = nil, createdAt: Date = Date()) async throws -> ProjectRecord {
        try await database.write { db in
            var project = ProjectRecord(name: name, sourcePath: sourcePath, createdAt: createdAt)
            try project.insert(db)
            return project
        }
    }

    /// The project a server import adds to (#271, the owner's ruling of
    /// 2026-11-24): the existing project whose name is exactly `name` (Swift
    /// string equality: case and inner white space count, canonically
    /// equivalent Unicode forms are equal), else a new one made with
    /// `sourcePath`. When several projects have that name, the oldest
    /// (`createdAt`, then `id`) is the one, so the choice never moves as
    /// projects are added. An existing project keeps its `sourcePath`. The
    /// lookup and the insert are one write, so two imports can't both make
    /// the project.
    public func projectForImport(named name: String, sourcePath: String?,
                                 createdAt: Date = Date()) async throws -> (project: ProjectRecord, created: Bool) {
        try await database.write { db in
            // Compared in Swift, not by SQLite's byte-wise `=`, so an NFD name
            // finds its NFC twin.
            let existing = try ProjectRecord
                .order(ProjectRecord.Columns.createdAt.asc, ProjectRecord.Columns.id.asc)
                .fetchAll(db)
                .first { $0.name == name }
            if let existing { return (existing, false) }
            var project = ProjectRecord(name: name, sourcePath: sourcePath, createdAt: createdAt)
            try project.insert(db)
            return (project, true)
        }
    }

    /// Projects, newest first, with the number of versions in each. With
    /// `groupingPairs`, a RAW+JPEG pair counts once.
    public func projectSummaries(groupingPairs: Bool = true) async throws -> [ProjectSummary] {
        try await database.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT project.*, COUNT(version.id) AS versionCount
                FROM project
                LEFT JOIN image ON image.projectId = project.id
                LEFT JOIN version ON version.imageId = image.id
                GROUP BY project.id
                ORDER BY project.createdAt DESC, project.id DESC
                """)
            // Both halves of a pair are in one project, and grouping hides one.
            let pairs = groupingPairs ? try ImagePairing.pairCountsByProject(db) : [:]
            return try rows.map { row in
                let project = try ProjectRecord(row: row)
                let count: Int = row["versionCount"]
                return ProjectSummary(project: project, versionCount: count - (pairs[project.id ?? 0] ?? 0))
            }
        }
    }

    /// Starts an import run; the masters it adds point back to it.
    public func createImportRun(sourcePath: String?, projectID: Int64?, startedAt: Date = Date()) async throws -> ImportRunRecord {
        try await database.write { db in
            var run = ImportRunRecord(id: nil, startedAt: startedAt, sourcePath: sourcePath, projectId: projectID)
            try run.insert(db)
            return run
        }
    }

    /// The most recent import run that added at least one master.
    public func lastImportRun() async throws -> ImportRunRecord? {
        try await database.read { db in
            try ImportRunRecord.fetchOne(db, sql: """
                SELECT * FROM importRun WHERE EXISTS (SELECT 1 FROM image WHERE image.importRunId = importRun.id)
                ORDER BY startedAt DESC, id DESC LIMIT 1
                """)
        }
    }

    /// Changes the project's name in the catalog. Its folder on disk keeps
    /// its name, and no sidecar changes (`InPlaceRename` is the rule for
    /// what a typed name becomes). Removing a project is `removeProject`.
    public func renameProject(id: Int64, to name: String) async throws {
        try await database.write { db in
            _ = try ProjectRecord.filter(key: id).updateAll(db, ProjectRecord.Columns.name.set(to: name))
        }
    }

    /// The volumes holding each project's masters, for telling whether a
    /// project's folder can be reached. A project without photos has no entry.
    public func projectVolumeIDs() async throws -> [Int64: Set<Int64>] {
        try await database.read { db in
            var volumes: [Int64: Set<Int64>] = [:]
            let rows = try Row.fetchCursor(db, sql: "SELECT DISTINCT projectId, volumeId FROM image")
            while let row = try rows.next() { volumes[row[0], default: []].insert(row[1]) }
            return volumes
        }
    }
}

// MARK: - Import support

/// A master about to be registered by the importer.
public struct NewMaster: Hashable, Sendable {
    public var relativePath: String
    public var fileSize: Int64
    public var modifiedAt: Date
    public var contentHash: String
    public var metadata: ImageMetadata
    /// The sidecar found next to the file, if any. Its values take precedence
    /// over the ones embedded in the file.
    public var sidecar: SidecarRead?

    public init(relativePath: String, fileSize: Int64, modifiedAt: Date, contentHash: String, metadata: ImageMetadata,
                sidecar: SidecarRead? = nil) {
        self.relativePath = relativePath
        self.fileSize = fileSize
        self.modifiedAt = modifiedAt
        self.contentHash = contentHash
        self.metadata = metadata
        self.sidecar = sidecar
    }

    /// Metadata with the sidecar's values in place of the embedded ones.
    var effectiveMetadata: ImageMetadata {
        guard let values = sidecar?.values else { return metadata }
        var merged = metadata
        merged.rating = values.flag == .rejected ? -1 : values.rating.rawValue
        merged.label = values.colorLabel.xmpName
        if !values.keywords.isEmpty { merged.keywords = values.keywords }
        merged.artist = values.creator ?? metadata.artist
        merged.copyright = values.rights ?? metadata.copyright
        merged.caption = values.caption ?? metadata.caption
        merged.usageTerms = values.usageTerms ?? metadata.usageTerms
        merged.creatorContact = values.contact ?? metadata.creatorContact
        merged.title = values.title ?? metadata.title
        merged.altText = values.altText ?? metadata.altText
        merged.extendedDescription = values.extendedDescription ?? metadata.extendedDescription
        merged.jobTitle = values.jobTitle ?? metadata.jobTitle
        return merged
    }
}

/// What the catalog already knows about a path.
public struct KnownFile: Hashable, Sendable {
    public var imageId: Int64
    public var fileSize: Int64
    public var modifiedAt: Date
    public var contentHash: String
}

public struct MasterInsertionResult: Hashable, Sendable {
    public var insertedImageIDs: [Int64] = []
    public var insertedVersionIDs: [Int64] = []
    /// Content hashes that were already in the catalog (lost a race with another import).
    public var duplicateHashes: [String] = []
    /// Paths that are already registered with different content.
    public var conflictingPaths: [String] = []
    /// RAW+JPEG pairs formed with the inserted masters.
    public var pairsCreated = 0
}

extension Catalog {
    /// Catalog entries for the given paths on one volume, keyed by relative path.
    public func knownFiles(volumeID: Int64, relativePaths: [String]) async throws -> [String: KnownFile] {
        guard !relativePaths.isEmpty else { return [:] }
        return try await database.read { db in
            var result: [String: KnownFile] = [:]
            let request = ImageRecord
                .filter(ImageRecord.Columns.volumeId == volumeID)
                .filter(relativePaths.contains(ImageRecord.Columns.relativePath))
            for image in try request.fetchAll(db) {
                result[image.relativePath] = KnownFile(imageId: image.id ?? 0, fileSize: image.fileSize,
                                                       modifiedAt: image.modifiedAt, contentHash: image.contentHash)
            }
            return result
        }
    }

    /// The subset of `hashes` already registered.
    public func existingContentHashes(_ hashes: some Collection<String>) async throws -> Set<String> {
        guard !hashes.isEmpty else { return [] }
        let values = Array(hashes)
        return try await database.read { db in
            Set(try String.fetchAll(db, ImageRecord
                .select(ImageRecord.Columns.contentHash)
                .filter(values.contains(ImageRecord.Columns.contentHash))))
        }
    }

    /// Registers masters and creates one default version for each, in one
    /// transaction. Rows that collide with an existing hash or path are skipped
    /// and reported; they never abort the batch.
    public func insertMasters(_ masters: [NewMaster], volumeID: Int64, projectID: Int64, importRunID: Int64? = nil,
                              importedAt: Date = Date()) async throws -> MasterInsertionResult {
        guard !masters.isEmpty else { return MasterInsertionResult() }
        return try await database.write { db in
            var result = MasterInsertionResult()
            try Self.insertMasters(db, masters, volumeID: volumeID, projectID: projectID, importRunID: importRunID,
                                   importedAt: importedAt, into: &result)
            return result
        }
    }

    /// `insertMasters` inside a transaction the caller holds (the remote
    /// importer adds the link in the same one).
    static func insertMasters(_ db: Database, _ masters: [NewMaster], volumeID: Int64, projectID: Int64,
                              importRunID: Int64?, importedAt: Date, into result: inout MasterInsertionResult) throws {
        for master in masters {
            try Self.insertMaster(db, master, volumeID: volumeID, projectID: projectID, importRunID: importRunID,
                                  importedAt: importedAt, into: &result)
        }
        // Partners may have come in an earlier batch or an earlier import.
        let keys = Set(masters.map { ImagePairing.key(forRelativePath: $0.relativePath) })
        let companions = try ImagePairing.pair(db, volumeID: volumeID, projectID: projectID, keys: keys)
        result.pairsCreated += companions.count
        // A pair's sidecar belongs to its RAW.
        for chunk in companions.chunked(into: 10_000) {
            try db.execute(sql: "DELETE FROM metadataSync WHERE imageId IN (\(databaseQuestionMarks(count: chunk.count)))",
                           arguments: StatementArguments(Array(chunk)))
        }
    }

    /// Inserts one master and its default version (`insertMasters`' step for
    /// each file), recording what happened in `result`: a master whose hash
    /// or path is already in the catalog is skipped and reported.
    static func insertMaster(_ db: Database, _ master: NewMaster, volumeID: Int64, projectID: Int64, importRunID: Int64?,
                             importedAt: Date, into result: inout MasterInsertionResult) throws {
        let metadata = master.effectiveMetadata
        var image = ImageRecord(
            id: nil, volumeId: volumeID, projectId: projectID,
            relativePath: master.relativePath,
            fileName: (master.relativePath as NSString).lastPathComponent,
            fileSize: master.fileSize, modifiedAt: master.modifiedAt,
            contentHash: master.contentHash,
            format: (master.relativePath as NSString).pathExtension.lowercased(),
            captureDate: metadata.captureDate, captureOffsetSeconds: metadata.captureOffsetSeconds,
            sortDate: metadata.captureDate ?? master.modifiedAt,
            pixelWidth: metadata.pixelWidth, pixelHeight: metadata.pixelHeight,
            orientation: metadata.orientation,
            cameraMake: metadata.cameraMake, cameraModel: metadata.cameraModel,
            lensModel: metadata.lensModel, iso: metadata.iso, exposureTime: metadata.exposureTime,
            fNumber: metadata.fNumber, focalLength: metadata.focalLength, importedAt: importedAt,
            pairingKey: ImagePairing.key(forRelativePath: master.relativePath), importRunId: importRunID,
            localDate: LocalDate.string(captureDate: metadata.captureDate, offset: metadata.captureOffsetSeconds,
                                        fallback: master.modifiedAt),
            metadataRevision: ImageMetadata.revision)
        image.applyExtendedMetadata(metadata)
        image.duration = metadata.duration
        try image.insert(db, onConflict: .ignore)
        guard db.changesCount > 0, let imageID = image.id else {
            let hashExists = try ImageRecord.filter(ImageRecord.Columns.contentHash == master.contentHash).fetchCount(db) > 0
            if hashExists {
                result.duplicateHashes.append(master.contentHash)
            } else {
                result.conflictingPaths.append(master.relativePath)
            }
            return
        }
        var version = VersionRecord.makeDefault(imageId: imageID, at: importedAt)
        (version.rating, version.flag, version.colorLabel) = metadata.embeddedCulling
        // A sidecar can hold a rating and a reject at once.
        if let values = master.sidecar?.values {
            (version.rating, version.flag, version.colorLabel) = (values.rating, values.flag, values.colorLabel)
        }
        try version.insert(db)
        result.insertedImageIDs.append(imageID)
        guard let versionID = version.id else { return }
        result.insertedVersionIDs.append(versionID)
        for name in metadata.keywords {
            let keyword = try Self.findOrCreateKeyword(db, name: name)
            if let keywordID = keyword.id {
                try VersionKeywordRecord(versionId: versionID, keywordId: keywordID).insert(db, onConflict: .ignore)
            }
        }
        // What the files say now is the sidecar baseline: values only change
        // the files once the library's values differ from it.
        let values = SidecarValues(rating: version.rating, flag: version.flag, colorLabel: version.colorLabel,
                                   keywords: metadata.keywords, creator: image.artist, rights: image.copyright,
                                   caption: image.caption, usageTerms: image.usageTerms,
                                   contact: metadata.creatorContact)
        let file = master.sidecar?.file
        try MetadataSyncRecord(
            imageId: imageID, sidecarName: file?.name, sidecarSize: file?.size, sidecarModifiedAt: file?.modifiedAt,
            sidecarDigest: file?.digest, baseline: try values.jsonString(), status: .inStep, diskValues: nil,
            diskSource: file == nil ? .embedded : .sidecar, checkedAt: importedAt, error: nil).insert(db)
    }
}

// MARK: - Metadata refresh

/// A master whose metadata columns were filled by an older reader.
public struct StaleMetadata: Hashable, Sendable {
    public var imageID: Int64
    public var url: URL
    /// Its volume's mount point.
    public var volumeURL: URL
}

extension Catalog {
    /// Up to `limit` masters on the given (mounted) volumes whose metadata was
    /// read by an older `ImageMetadata.revision`, in id order, after `lastID`.
    public func staleMetadata(onVolumes volumeIDs: Set<Int64>, after lastID: Int64 = 0,
                              limit: Int = 64) async throws -> [StaleMetadata] {
        guard !volumeIDs.isEmpty else { return [] }
        return try await database.read { db in
            let volumes = try VolumeRecord.fetchAll(db, keys: Array(volumeIDs))
            let mountPaths = Dictionary(uniqueKeysWithValues: volumes.compactMap { volume in volume.id.map { ($0, volume) } })
            let rows = try Row.fetchAll(db, sql: """
                SELECT id, volumeId, relativePath FROM image
                WHERE metadataRevision < ? AND id > ? AND volumeId IN (\(databaseQuestionMarks(count: volumeIDs.count)))
                ORDER BY id LIMIT ?
                """, arguments: StatementArguments([ImageMetadata.revision as (any DatabaseValueConvertible)?, lastID]
                                                    + volumeIDs.map { $0 } + [limit]))
            return rows.compactMap { row in
                guard let volume = mountPaths[row["volumeId"]] else { return nil }
                return StaleMetadata(imageID: row["id"], url: volume.url(forRelativePath: row["relativePath"]),
                                     volumeURL: URL(fileURLWithPath: volume.mountPath, isDirectory: true))
            }
        }
    }

    /// Stores freshly read metadata columns. Masters missing from `metadata`
    /// (deleted files) are marked as read with their values kept; `imageIDs`
    /// must leave out those whose read failed (`StaleMetadataRefresh`).
    ///
    /// An empty answer never removes stored values: the file held them once, so
    /// it is damaged. Those masters are left as they are, still due, and
    /// returned. With nothing to lose, an empty answer is stored like any other.
    @discardableResult
    public func refreshMetadata(_ metadata: [Int64: ImageMetadata], checked imageIDs: [Int64]) async throws -> [Int64] {
        try await database.write { db in
            var leftDue: [Int64] = []
            for imageID in imageIDs {
                guard var image = try ImageRecord.fetchOne(db, key: imageID) else { continue }
                if let values = metadata[imageID] {
                    var unchanged = image
                    unchanged.metadataRevision = ImageMetadata.revision
                    image.applyExtendedMetadata(values)
                    if values == .empty, image != unchanged {
                        leftDue.append(imageID)
                        continue
                    }
                } else {
                    image.metadataRevision = ImageMetadata.revision
                }
                try image.update(db)
            }
            return leftDue
        }
    }
}

// MARK: - Versions and culling

/// Everything the loupe info overlay needs about one version.
public struct VersionDetails: Hashable, Sendable {
    public var version: VersionRecord
    public var image: ImageRecord
    public var volume: VolumeRecord
}

extension Catalog {
    public func version(id: Int64) async throws -> VersionRecord? {
        try await database.read { db in try VersionRecord.fetchOne(db, key: id) }
    }

    public func versions(ofImage imageID: Int64) async throws -> [VersionRecord] {
        try await database.read { db in
            try VersionRecord.filter(VersionRecord.Columns.imageId == imageID)
                .order(VersionRecord.Columns.versionNumber).fetchAll(db)
        }
    }

    /// Every master, for tooling. The app never needs all of them at once.
    public func allImages() async throws -> [ImageRecord] {
        try await database.read { db in try ImageRecord.fetchAll(db) }
    }

    public func details(forVersion id: Int64) async throws -> VersionDetails? {
        try await database.read { db in
            guard let version = try VersionRecord.fetchOne(db, key: id),
                  let image = try ImageRecord.fetchOne(db, key: version.imageId),
                  let volume = try VolumeRecord.fetchOne(db, key: image.volumeId)
            else { return nil }
            return VersionDetails(version: version, image: image, volume: volume)
        }
    }

    public func setRating(_ rating: Rating, forVersions ids: some Collection<Int64>, at date: Date = Date()) async throws {
        try await update(ids, VersionRecord.Columns.rating, to: rating.databaseValue, at: date)
    }

    public func setFlag(_ flag: Flag, forVersions ids: some Collection<Int64>, at date: Date = Date()) async throws {
        try await update(ids, VersionRecord.Columns.flag, to: flag.databaseValue, at: date)
    }

    public func setColorLabel(_ label: ColorLabel, forVersions ids: some Collection<Int64>, at date: Date = Date()) async throws {
        try await update(ids, VersionRecord.Columns.colorLabel, to: label.databaseValue, at: date)
    }

    /// Sets all three culling values at once (used to restore them on undo).
    public func setCulling(rating: Rating, flag: Flag, colorLabel: ColorLabel, forVersions ids: some Collection<Int64>,
                           at date: Date = Date()) async throws {
        guard !ids.isEmpty else { return }
        let keys = Array(ids)
        try await database.write { db in
            let targets = keys + (try ImagePairing.partnerVersionIDs(db, of: keys))
            for chunk in targets.chunked(into: 10_000) {
                _ = try VersionRecord.filter(keys: chunk).updateAll(db, [
                    VersionRecord.Columns.rating.set(to: rating.databaseValue),
                    VersionRecord.Columns.flag.set(to: flag.databaseValue),
                    VersionRecord.Columns.colorLabel.set(to: colorLabel.databaseValue),
                    VersionRecord.Columns.modifiedAt.set(to: date),
                ])
            }
        }
    }

    private func update(_ ids: some Collection<Int64>, _ column: Column, to value: DatabaseValue, at date: Date) async throws {
        guard !ids.isEmpty else { return }
        let keys = Array(ids)
        try await database.write { db in
            let targets = keys + (try ImagePairing.partnerVersionIDs(db, of: keys))
            for chunk in targets.chunked(into: 10_000) {
                _ = try VersionRecord.filter(keys: chunk).updateAll(db, [
                    column.set(to: value),
                    VersionRecord.Columns.modifiedAt.set(to: date),
                ])
            }
        }
    }

    /// Replaces a version's edit stack and its render hash together, and records
    /// a history entry named `historyLabel` when the stack changed, in the same
    /// transaction. Throws `UnreadableEditStacks`, writing nothing, when the
    /// stored stack cannot be read: it may hold edits of a newer build.
    /// `rasters`, stored detection results the stack names, are written in
    /// the same transaction, so the stack is never saved without them
    /// (issue #399).
    public func setEditStack(_ stack: EditStack, forVersion id: Int64, historyLabel: String,
                             storing rasters: [MaskRaster] = [], at date: Date = Date()) async throws {
        try await setEditStacks([id: stack], historyLabel: historyLabel, at: date, byteBudget: EditHistory.maxBytes,
                                storing: rasters)
    }
}

// MARK: - Albums, stacks, keywords

extension Catalog {
    public func createAlbum(name: String, projectID: Int64? = nil, createdAt: Date = Date()) async throws -> AlbumRecord {
        try await database.write { db in
            var album = AlbumRecord(id: nil, uuid: UUID().uuidString, name: name, projectId: projectID, createdAt: createdAt)
            try album.insert(db)
            return album
        }
    }

    public func versionIDs(inAlbum albumID: Int64) async throws -> [Int64] {
        try await database.read { db in
            try Int64.fetchAll(db, AlbumMemberRecord
                .select(AlbumMemberRecord.Columns.versionId)
                .filter(AlbumMemberRecord.Columns.albumId == albumID)
                .order(AlbumMemberRecord.Columns.position))
        }
    }

    /// Stacks the versions in the given order; the first is the pick unless
    /// `pick` says otherwise. Fails if any version is already stacked.
    public func createStack(versionIDs: [Int64], pick: Int64? = nil, createdAt: Date = Date()) async throws -> StackRecord {
        try await database.write { db in
            var stack = StackRecord(id: nil, uuid: UUID().uuidString, pickVersionId: pick ?? versionIDs.first,
                                    createdAt: createdAt)
            try stack.insert(db)
            guard let stackID = stack.id else { return stack }
            for (position, versionID) in versionIDs.enumerated() {
                try StackMemberRecord(stackId: stackID, versionId: versionID, position: position).insert(db)
            }
            return stack
        }
    }

    public func versionIDs(inStack stackID: Int64) async throws -> [Int64] {
        try await database.read { db in
            try Int64.fetchAll(db, sql: "SELECT versionId FROM stackMember WHERE stackId = ? ORDER BY position",
                               arguments: [stackID])
        }
    }

    /// Returns the keyword with this name under `parentID`, creating it if needed.
    /// Names compare case-insensitively.
    public func keyword(named name: String, parentID: Int64? = nil) async throws -> KeywordRecord {
        try await database.write { db in
            let existing = try KeywordRecord.fetchOne(db, sql: """
                SELECT * FROM keyword WHERE ifnull(parentId, 0) = ifnull(?, 0) AND name = ? COLLATE NOCASE
                """, arguments: [parentID, name])
            if let existing { return existing }
            var keyword = KeywordRecord(id: nil, name: name, parentId: parentID)
            try keyword.insert(db)
            return keyword
        }
    }

    public func assignKeyword(_ keywordID: Int64, toVersions versionIDs: [Int64]) async throws {
        try await database.write { db in
            for versionID in versionIDs + (try ImagePairing.partnerVersionIDs(db, of: versionIDs)) {
                try VersionKeywordRecord(versionId: versionID, keywordId: keywordID).insert(db, onConflict: .ignore)
            }
        }
    }

    public func keywords(forVersion versionID: Int64) async throws -> [KeywordRecord] {
        try await database.read { db in
            try KeywordRecord.fetchAll(db, sql: """
                SELECT keyword.* FROM keyword
                JOIN versionKeyword ON versionKeyword.keywordId = keyword.id
                WHERE versionKeyword.versionId = ?
                ORDER BY keyword.name COLLATE NOCASE
                """, arguments: [versionID])
        }
    }
}
