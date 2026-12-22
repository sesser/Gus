import Foundation
import GRDB

/// One upload about to be sent, or sent with no answer recorded (issue #400):
/// written before the file goes out, removed with the record of its answer
/// (`Catalog.recordPublication`). One found by a later publish means the
/// server may have the file already.
public struct RemoteUploadAttempt: Codable, Hashable, Sendable, Identifiable, FetchableRecord,
    MutablePersistableRecord {
    public static let databaseTableName = "remoteUploadAttempt"

    public var id: Int64?
    public var provider: RemoteProvider
    /// The server's normalized address.
    public var address: String
    public var versionId: Int64
    /// As the publication's (`RemotePublicationRecord`), for its record.
    public var pictureDigest: String
    public var metadataDigest: String
    public var fileDigest: String
    /// The file's checksum as the server lists it (Immich: base64 SHA-1).
    public var checksum: String
    /// The date sent with the file, near which the server lists it.
    public var fileDate: Date
    public var startedAt: Date

    public init(id: Int64? = nil, provider: RemoteProvider = .immich, address: String, versionId: Int64,
                pictureDigest: String, metadataDigest: String, fileDigest: String, checksum: String, fileDate: Date,
                startedAt: Date = Date()) {
        self.id = id
        self.provider = provider
        self.address = address
        self.versionId = versionId
        self.pictureDigest = pictureDigest
        self.metadataDigest = metadataDigest
        self.fileDigest = fileDigest
        self.checksum = checksum
        self.fileDate = fileDate
        self.startedAt = startedAt
    }

    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

extension Catalog {
    /// Writes `attempt` before its file is sent. `settled`: earlier attempts
    /// the server was asked about and does not have, removed with it.
    ///
    /// Committed with a sync to the disk, which the catalog's other writes
    /// leave to the next checkpoint (`synchronous = NORMAL`): those can be
    /// lost to a power cut or a kernel panic, though not to a crash of the
    /// app. This one row is enough: if the answer's record is lost and it
    /// isn't, the next publish finds the upload on the server.
    public func beginUploadAttempt(_ attempt: RemoteUploadAttempt, removing settled: [Int64] = []) async throws {
        try await database.writeWithoutTransaction { db in
            let synchronous = try Int.fetchOne(db, sql: "PRAGMA synchronous") ?? 1
            try db.execute(sql: "PRAGMA synchronous = FULL")
            defer { try? db.execute(sql: "PRAGMA synchronous = \(synchronous)") }
            try db.inTransaction {
                _ = try RemoteUploadAttempt.deleteAll(db, keys: settled)
                var attempt = attempt
                try attempt.insert(db)
                return .commit
            }
        }
    }

    /// The uploads of `versionID` to the server at `address` with no answer
    /// recorded, the newest first.
    public func uploadAttempts(provider: RemoteProvider = .immich, address: String, versionID: Int64) async throws
        -> [RemoteUploadAttempt] {
        try await database.read { db in
            try RemoteUploadAttempt.fetchAll(db, sql: """
                SELECT * FROM remoteUploadAttempt WHERE versionId = ? AND provider = ? AND address = ? ORDER BY id DESC
                """, arguments: [versionID, provider.rawValue, address])
        }
    }
}
