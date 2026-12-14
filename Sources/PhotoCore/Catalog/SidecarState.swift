import Foundation
import GRDB

/// What sidecar sync needs to know about one master that owns a sidecar.
public struct SidecarTarget: Hashable, Sendable {
    public var imageID: Int64
    public var volumeID: Int64
    public var masterURL: URL
    public var masterSize: Int64
    public var masterModifiedAt: Date
    public var contentHash: String
    /// The file name the app writes (see `SidecarFiles`).
    public var sidecarName: String
    /// The library's values now.
    public var values: SidecarValues
    public var sync: MetadataSyncRecord?

    public var folder: URL { masterURL.deletingLastPathComponent() }

    public var baseline: SidecarValues? {
        sync.flatMap { try? SidecarValues.decode(from: $0.baseline) }
    }
}

/// A photo whose sidecar or master another app changed, for review.
public struct DiskChange: Hashable, Sendable, Identifiable {
    public var imageID: Int64
    public var fileName: String
    public var library: SidecarValues
    public var disk: SidecarValues
    public var baseline: SidecarValues
    public var source: MetadataSyncRecord.Source
    public var id: Int64 { imageID }

    /// Fields the other app changed.
    public var changedFields: [SidecarValues.Field] { disk.differingFields(from: library) }
}

extension Catalog {
    // MARK: Owners

    /// The master that owns each image's sidecar: a pair's RAW, otherwise itself.
    /// `images` may name a master more than once (two versions of it).
    static func sidecarOwners(_ db: Database, images: [Int64]) throws -> [Int64: Int64] {
        var owners = Dictionary(images.map { ($0, $0) }, uniquingKeysWith: { first, _ in first })
        for chunk in images.chunked(into: 10_000) {
            let rows = try Row.fetchCursor(db, sql: """
                SELECT companionImageId, rawImageId FROM imagePair
                WHERE companionImageId IN (\(databaseQuestionMarks(count: chunk.count)))
                """, arguments: StatementArguments(Array(chunk)))
            while let row = try rows.next() { owners[row[0]] = row[1] }
        }
        return owners
    }

    /// Sidecar owners on the given volumes, for a full check.
    public func sidecarOwners(onVolumes volumeIDs: Set<Int64>) async throws -> [Int64] {
        guard !volumeIDs.isEmpty else { return [] }
        return try await database.read { db in
            try Int64.fetchAll(db, sql: """
                SELECT id FROM image
                WHERE volumeId IN (\(databaseQuestionMarks(count: volumeIDs.count)))
                  AND id NOT IN (SELECT companionImageId FROM imagePair)
                ORDER BY id
                """, arguments: StatementArguments(Array(volumeIDs)))
        }
    }

    // MARK: Queue

    /// Up to `limit` owners of queued masters, leaving out `excluded` (masters
    /// a run skips: offline, or failed in this run). The queue is read in
    /// pages until enough owners are found, so however many queued rows the
    /// excluded owners hold (a pair can hold two), the rest are still reached.
    public func queuedSidecarOwners(limit: Int = 256, excluding excluded: Set<Int64> = []) async throws -> [Int64] {
        try await database.read { db in
            var owners: Set<Int64> = []
            var after = Int64.min
            while owners.count < limit {
                let page = try Int64.fetchAll(db, sql: """
                    SELECT imageId FROM sidecarQueue WHERE imageId > ? ORDER BY imageId LIMIT ?
                    """, arguments: [after, limit])
                guard let last = page.last else { break }
                after = last
                owners.formUnion(try Self.sidecarOwners(db, images: page).values.filter { !excluded.contains($0) })
            }
            return Array(owners.sorted().prefix(limit))
        }
    }

    public func hasQueuedSidecarWork() async throws -> Bool {
        try await database.read { db in try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM sidecarQueue)") ?? false }
    }

    /// Takes owners (and their pair partners) off the queue, whatever their
    /// values: for owners whose master is gone from the catalog.
    public func dequeueSidecarWork(_ owners: [Int64]) async throws {
        try await database.write { db in try Self.dequeue(db, owners: owners) }
    }

    /// Takes synced owners (and their pair partners) off the queue, each only
    /// while the library's values still equal the ones its sidecar was synced
    /// with (`SidecarValues.sameAs`, the comparison the sync makes). The check
    /// and the delete are one write, so a change can land only before it
    /// (and keeps its master queued) or after it (and its trigger queues the
    /// master again). Without the check a change made while the sidecar was
    /// being written would be lost: its trigger's `INSERT OR IGNORE` adds no
    /// row while the master is queued. An owner whose master is gone is taken
    /// off. Returns the owners whose values changed (not taken off; an owner
    /// that was never queued is among them too when its values changed).
    @discardableResult
    public func dequeueSidecarWork(synced: [Int64: SidecarValues]) async throws -> Set<Int64> {
        guard !synced.isEmpty else { return [] }
        return try await database.write { db in
            var settled: [Int64] = []
            var changed: Set<Int64> = []
            for (owner, values) in synced {
                if let image = try ImageRecord.fetchOne(db, key: owner),
                   !(try Self.sidecarValues(db, image: image)).sameAs(values) {
                    changed.insert(owner)
                } else {
                    settled.append(owner)
                }
            }
            try Self.dequeue(db, owners: settled)
            return changed
        }
    }

    /// Puts owners on the queue (a no-op for those already on it), for
    /// masters whose sidecar a direct write could not bring in step.
    public func queueSidecarWork(_ owners: [Int64]) async throws {
        guard !owners.isEmpty else { return }
        try await database.write { db in
            for owner in owners {
                try db.execute(sql: "INSERT OR IGNORE INTO sidecarQueue (imageId) VALUES (?)", arguments: [owner])
            }
        }
    }

    private static func dequeue(_ db: Database, owners: [Int64]) throws {
        for chunk in owners.chunked(into: 10_000) {
            let list = databaseQuestionMarks(count: chunk.count)
            try db.execute(sql: """
                DELETE FROM sidecarQueue WHERE imageId IN (\(list))
                   OR imageId IN (SELECT companionImageId FROM imagePair WHERE rawImageId IN (\(list)))
                """, arguments: StatementArguments(Array(chunk) + Array(chunk)))
        }
    }

    // MARK: Targets

    public func sidecarTargets(owners: [Int64]) async throws -> [SidecarTarget] {
        guard !owners.isEmpty else { return [] }
        return try await database.read { db in
            var targets: [SidecarTarget] = []
            for chunk in owners.chunked(into: 2_000) {
                let images = try ImageRecord.fetchAll(db, keys: Array(chunk))
                let volumes = Dictionary(uniqueKeysWithValues: try VolumeRecord.fetchAll(db, keys: Set(images.map(\.volumeId)))
                    .compactMap { volume in volume.id.map { ($0, volume) } })
                let syncs = Dictionary(uniqueKeysWithValues: try MetadataSyncRecord.fetchAll(db, keys: Array(chunk))
                    .map { ($0.imageId, $0) })
                for image in images {
                    guard let id = image.id, let volume = volumes[image.volumeId] else { continue }
                    targets.append(SidecarTarget(
                        imageID: id, volumeID: image.volumeId,
                        masterURL: volume.url(forRelativePath: image.relativePath),
                        masterSize: image.fileSize, masterModifiedAt: image.modifiedAt, contentHash: image.contentHash,
                        sidecarName: SidecarFiles.preferredName(forMaster: image.fileName,
                                                                stemIsShared: try Self.stemIsShared(db, image)),
                        values: try Self.sidecarValues(db, image: image), sync: syncs[id]))
                }
            }
            return targets
        }
    }

    /// Another master in the folder, other than a pair partner, has the same stem.
    private static func stemIsShared(_ db: Database, _ image: ImageRecord) throws -> Bool {
        guard let key = image.pairingKey, let id = image.id else { return false }
        return try Bool.fetchOne(db, sql: """
            SELECT EXISTS (SELECT 1 FROM image WHERE volumeId = ? AND pairingKey = ? AND id <> ?
              AND id NOT IN (SELECT companionImageId FROM imagePair WHERE rawImageId = ?)
              AND id NOT IN (SELECT rawImageId FROM imagePair WHERE companionImageId = ?))
            """, arguments: [image.volumeId, key, id, id, id]) ?? false
    }

    /// Fields kept on `image` rather than on its default version.
    static let descriptiveFields: [SidecarValues.Field] = [
        .creator, .rights, .caption, .usageTerms, .contact, .title, .altText, .extendedDescription, .jobTitle,
    ]

    /// The library's values for a master: its default version's culling and
    /// keywords, and its descriptive columns.
    static func sidecarValues(_ db: Database, image: ImageRecord) throws -> SidecarValues {
        var values = SidecarValues()
        if let version = try VersionRecord.filter(VersionRecord.Columns.imageId == image.id && Column("isDefault") == true)
            .fetchOne(db) {
            values.rating = version.rating
            values.flag = version.flag
            values.colorLabel = version.colorLabel
            values.keywords = try String.fetchAll(db, sql: """
                SELECT keyword.name FROM versionKeyword JOIN keyword ON keyword.id = versionKeyword.keywordId
                WHERE versionKeyword.versionId = ? ORDER BY keyword.name COLLATE NOCASE
                """, arguments: [version.id])
        }
        return values.taking(Self.descriptiveFields, from: image.descriptiveValues)
    }

    // MARK: Records

    /// Records what a sidecar check found. A master removed from the library
    /// while it was being checked has nothing to record: without this guard
    /// the row's foreign key would fail and end the whole check.
    public func saveSync(_ record: MetadataSyncRecord) async throws {
        try await database.write { db in
            guard try ImageRecord.exists(db, key: record.imageId) else { return }
            try record.save(db)
        }
    }

    /// Updates a master whose file another app changed (embedded metadata, for
    /// instance). A new content hash means new previews.
    public func updateMasterFile(imageID: Int64, size: Int64, modifiedAt: Date, contentHash: String) async throws {
        try await database.write { db in
            try db.execute(sql: "UPDATE image SET fileSize = ?, modifiedAt = ?, contentHash = ? WHERE id = ?",
                           arguments: [size, modifiedAt, contentHash, imageID])
        }
    }

    /// Sets the library's values for a master (and its pair partner) to
    /// `values`: culling, keywords (added and removed to match) and the
    /// descriptive fields.
    public func applySidecarValues(_ values: SidecarValues, toImage imageID: Int64) async throws {
        try await database.write { db in
            guard let image = try ImageRecord.fetchOne(db, key: imageID),
                  let version = try VersionRecord.filter(VersionRecord.Columns.imageId == imageID && Column("isDefault") == true)
                    .fetchOne(db), let versionID = version.id
            else { return }
            let targets = [versionID] + (try ImagePairing.partnerVersionIDs(db, of: [versionID]))
            for target in targets {
                try db.execute(sql: "UPDATE version SET rating = ?, flag = ?, colorLabel = ? WHERE id = ?",
                               arguments: [values.rating.rawValue, values.flag.rawValue, values.colorLabel.rawValue, target])
            }
            let current = try Self.sidecarValues(db, image: image).keywords
            let wanted = Set(values.keywords.map { $0.lowercased() })
            let missing = values.keywords.filter { name in !current.contains { $0.lowercased() == name.lowercased() } }
            _ = try Self.addKeywords(db, names: missing, toVersions: [versionID])
            for name in current where !wanted.contains(name.lowercased()) {
                guard let keyword = try Self.existingKeyword(db, name: name) else { continue }
                for target in targets {
                    try db.execute(sql: "DELETE FROM versionKeyword WHERE versionId = ? AND keywordId = ?",
                                   arguments: [target, keyword.id])
                }
            }
            let images = [imageID] + (try Int64.fetchAll(db, sql: "SELECT imageId FROM version WHERE id IN (\(databaseQuestionMarks(count: targets.count)))",
                                                         arguments: StatementArguments(targets)))
            for target in Set(images) {
                try db.execute(sql: """
                    UPDATE image SET artist = ?, copyright = ?, caption = ?, usageTerms = ?, creatorContact = ?,
                                     title = ?, altText = ?, extendedDescription = ?, jobTitle = ?
                    WHERE id = ?
                    """, arguments: [values.creator, values.rights, values.caption, values.usageTerms,
                                     values.contact.flatMap(ImageRecord.contactJSON), values.title, values.altText,
                                     values.extendedDescription, values.jobTitle, target])
            }
        }
    }

    // MARK: Review

    public func diskChangeCount() async throws -> Int {
        try await database.read { db in
            try MetadataSyncRecord.filter(Column("status") == MetadataSyncRecord.Status.changedOnDisk.rawValue).fetchCount(db)
        }
    }

    /// Outside changes waiting for review among the masters of the originals
    /// in `versionIDs`. A sidecar belongs to its master's default version, so
    /// a copy (File ▸ Duplicate) takes no part: alone it has no change to
    /// review, and beside its original the change is listed once
    /// (virtual-copies design D-V1).
    public func diskChanges(forVersions versionIDs: [Int64]) async throws -> [DiskChange] {
        guard !versionIDs.isEmpty else { return [] }
        return try await database.read { db in
            var images: Set<Int64> = []
            for chunk in versionIDs.chunked(into: 10_000) {
                images.formUnion(try Int64.fetchAll(db, sql: """
                    SELECT imageId FROM version WHERE isDefault AND id IN (\(databaseQuestionMarks(count: chunk.count)))
                    """, arguments: StatementArguments(Array(chunk))))
            }
            guard !images.isEmpty else { return [] }
            let owners = Array(Set(try Self.sidecarOwners(db, images: images.sorted()).values)).sorted()
            var changes: [DiskChange] = []
            for chunk in owners.chunked(into: 2_000) {
                let records = try MetadataSyncRecord.fetchAll(db, keys: Array(chunk))
                for record in records where record.status == .changedOnDisk {
                    guard let image = try ImageRecord.fetchOne(db, key: record.imageId),
                          let disk = record.diskValues.flatMap({ try? SidecarValues.decode(from: $0) }),
                          let baseline = try? SidecarValues.decode(from: record.baseline)
                    else { continue }
                    changes.append(DiskChange(imageID: record.imageId, fileName: image.fileName,
                                              library: try Self.sidecarValues(db, image: image),
                                              disk: disk, baseline: baseline, source: record.diskSource))
                }
            }
            return changes
        }
    }
}
