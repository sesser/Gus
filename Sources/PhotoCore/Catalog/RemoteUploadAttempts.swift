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
    /// The server's id for the account it was sent to; nil when the key may
    /// not read it (`user.read`).
    public var account: String?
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
                account: String?, pictureDigest: String, metadataDigest: String, fileDigest: String, checksum: String,
                fileDate: Date, startedAt: Date = Date()) {
        self.id = id
        self.provider = provider
        self.address = address
        self.versionId = versionId
        self.account = account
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
    /// Writes `attempt` before its file is sent, and returns its id.
    /// `settled`: earlier attempts that are answered, removed with it.
    ///
    /// Committed through to the disk itself, which the catalog's other writes
    /// leave to the next checkpoint: those can be lost to a power cut or a
    /// kernel panic, though not to a crash of the app. This one row is
    /// enough: if the answer's record is lost and it isn't, the next publish
    /// finds the upload on the server. It costs about 5 ms.
    ///
    /// Made outside the caller's task: GRDB refuses every statement of a
    /// cancelled one, the ones that put the connection's settings back
    /// included, and every later write would then be synced too.
    @discardableResult
    public func beginUploadAttempt(_ attempt: RemoteUploadAttempt, removing settled: [Int64] = []) async throws -> Int64 {
        try await Task.detached { [database] in
            try await database.writeWithoutTransaction { db in
                try db.execute(sql: "PRAGMA fullfsync = 1; PRAGMA synchronous = FULL")
                defer { try? db.execute(sql: "PRAGMA fullfsync = 0; PRAGMA synchronous = \(Self.synchronous)") }
                var attempt = attempt
                try db.inTransaction {
                    _ = try RemoteUploadAttempt.deleteAll(db, keys: settled)
                    try attempt.insert(db)
                    return .commit
                }
                return db.lastInsertedRowID
            }
        }.value
    }

    /// Removes an attempt whose file the server is known not to have, whatever
    /// the caller's cancellation.
    public func removeUploadAttempt(id: Int64) async throws {
        try await Task.detached { [database] in
            _ = try await database.write { db in try RemoteUploadAttempt.deleteOne(db, key: id) }
        }.value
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
