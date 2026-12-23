#if DEBUG_SCRIPT
import Foundation
import GRDB
import Synchronization

/// Makes this catalog's writes fail as a full disk would, for tests and the
/// debug script's `failwrites` only (issue #399): nothing in the app turns it
/// on otherwise.
///
/// It is a transaction observer on the writer connection that refuses each
/// commit while it is on: SQLite rolls the transaction back and the write
/// throws `SQLITE_FULL` ("database or disk is full"), so the catalog is left
/// exactly as it was, through the same path a real failure takes. Reads are
/// not affected. Every write of the catalog fails, the window's and the
/// background ones (sidecar sync, metadata refresh) alike.
public final class SimulatedWriteFailures: Sendable {
    private let database: any DatabaseWriter
    private let observer: Observer

    /// Fails every write from now until `stop()`, or only the next `count`
    /// writes when given. It stays installed until the catalog closes, kept
    /// or not; `stop()` lets writes through again.
    @discardableResult
    public init(_ catalog: Catalog, count: Int? = nil) {
        database = catalog.database
        observer = Observer(remaining: count)
        database.add(transactionObserver: observer, extent: .databaseLifetime)
    }

    /// Writes refused so far.
    public var failedCommits: Int { observer.state.withLock { $0.failed } }

    /// Fails every write from now on.
    public func failAll() { observer.state.withLock { $0.remaining = nil; $0.isOn = true } }

    /// Fails the next `count` writes, then lets writes through again.
    public func failNext(_ count: Int) { observer.state.withLock { $0.remaining = count; $0.isOn = count > 0 } }

    /// Lets writes through again.
    public func stop() { observer.state.withLock { $0.isOn = false } }

    /// The error a refused write throws: SQLite's own for a full disk.
    public static var error: DatabaseError {
        DatabaseError(resultCode: .SQLITE_FULL, message: "database or disk is full")
    }

    private final class Observer: TransactionObserver, Sendable {
        struct State {
            var isOn: Bool
            /// Writes still to fail; nil for all of them.
            var remaining: Int?
            var failed = 0
        }

        let state: Mutex<State>

        init(remaining: Int?) {
            state = Mutex(State(isOn: remaining.map { $0 > 0 } ?? true, remaining: remaining))
        }

        func observes(eventsOfKind eventKind: DatabaseEventKind) -> Bool { false }
        func databaseDidChange(with event: DatabaseEvent) {}
        func databaseDidCommit(_ db: Database) {}
        func databaseDidRollback(_ db: Database) {}

        func databaseWillCommit() throws {
            let refuses = state.withLock { state -> Bool in
                guard state.isOn else { return false }
                state.failed += 1
                if let remaining = state.remaining {
                    state.remaining = remaining - 1
                    if remaining - 1 <= 0 { state.isOn = false }
                }
                return true
            }
            if refuses { throw SimulatedWriteFailures.error }
        }
    }
}
#endif
