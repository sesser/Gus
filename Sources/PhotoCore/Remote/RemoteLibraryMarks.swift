import Foundation
import GRDB

/// Which of a server's photos the library already has: imported from it
/// (`remoteLink`, issue #271 R11) or published to it (`remotePublication`,
/// issue #28 R20). The Import window marks them In Library.
///
/// The catalog is the only source of truth. A link and a record go with their
/// version (`ON DELETE CASCADE`; issue #28 R17: removing a photo from the
/// library removes its records), so this value only mirrors what the catalog
/// said when it was last read, and a read replaces the answer for the photos
/// it asked about: it must be able to drop a mark, not only add one (#325).
///
/// Because a read can drop a mark, an older read applied after a newer one
/// would bring a removed photo's mark back, or take a published photo's away.
/// Every read therefore takes a number before it starts (`beginReading()`),
/// and `replace` ignores a read for any id that a read with a higher number
/// has already answered. A read begun after a change sees that change, and a
/// later change begins its own read, so the highest number is the freshest.
public struct RemoteLibraryMarks: Equatable, Sendable {
    /// What one catalog read found among the ids it was given.
    public struct Reading: Equatable, Sendable {
        public var linked: Set<String>
        public var published: Set<String>

        public init(linked: Set<String> = [], published: Set<String> = []) {
            self.linked = linked
            self.published = published
        }
    }

    public private(set) var linked: Set<String> = []
    public private(set) var published: Set<String> = []

    /// The number the last `beginReading()` gave.
    public private(set) var latestReading = 0
    /// The highest read number that answered each id.
    private var answeredBy: [String: Int] = [:]

    public init() {}

    /// Numbers a catalog read. Call it before the read starts, on the actor
    /// that owns the marks, so that numbers follow the order the reads began.
    public mutating func beginReading() -> Int {
        latestReading += 1
        return latestReading
    }

    /// Imported from the server or published to it.
    public func isInLibrary(_ id: String) -> Bool {
        linked.contains(id) || published.contains(id)
    }

    /// Takes `reading` (read number `number`) as the answer for `ids`: an id
    /// the reading holds is marked, any other id of `ids` loses the marks it
    /// had. Ids outside `ids` are left alone, and so is an id a newer read
    /// has answered already. Returns the ids whose In Library state changed.
    @discardableResult
    public mutating func replace(among ids: [String], with reading: Reading, number: Int) -> Changes {
        var changes = Changes()
        for id in ids where (answeredBy[id] ?? 0) <= number {
            answeredBy[id] = number
            let was = isInLibrary(id)
            if reading.linked.contains(id) { linked.insert(id) } else { linked.remove(id) }
            if reading.published.contains(id) { published.insert(id) } else { published.remove(id) }
            let now = isInLibrary(id)
            if now && !was { changes.marked.insert(id) }
            if was && !now { changes.unmarked.insert(id) }
        }
        return changes
    }

    public struct Changes: Equatable, Sendable {
        /// Ids that became In Library.
        public var marked: Set<String> = []
        /// Ids that stopped being In Library.
        public var unmarked: Set<String> = []

        public var isEmpty: Bool { marked.isEmpty && unmarked.isEmpty }
    }
}

extension Catalog {
    /// Which of `remoteIDs` are linked or published for the server at
    /// `address`, read in one transaction so the two answers agree.
    public func remoteLibraryMarks(provider: RemoteProvider, address: String, among remoteIDs: [String]) async throws
        -> RemoteLibraryMarks.Reading {
        guard !remoteIDs.isEmpty else { return RemoteLibraryMarks.Reading() }
        return try await database.read { db in
            var reading = RemoteLibraryMarks.Reading()
            for chunk in remoteIDs.chunked(into: 10_000) {
                let arguments = StatementArguments([provider.rawValue, address] + chunk)
                let marks = databaseQuestionMarks(count: chunk.count)
                reading.linked.formUnion(try String.fetchAll(db, sql: """
                    SELECT remoteId FROM remoteLink WHERE provider = ? AND address = ? AND remoteId IN (\(marks))
                    """, arguments: arguments))
                reading.published.formUnion(try String.fetchAll(db, sql: """
                    SELECT remoteId FROM remotePublication WHERE provider = ? AND address = ? AND remoteId IN (\(marks))
                    """, arguments: arguments))
            }
            return reading
        }
    }
}
