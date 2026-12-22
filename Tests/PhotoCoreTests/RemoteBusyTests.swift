import Foundation
import PhotoFixtures
import Synchronization
import Testing
@testable import PhotoCore

/// Issue #401, part 4 (owner's rulings, 2026-12-22): when the server answers a
/// download with 429, 500 or 408 the import backs off, then stops; after a 500
/// only when the next photo ends in one too.
@Suite("Server import on a busy server", .timeLimit(.minutes(2)))
struct RemoteBusyTests {
    /// Records the waits instead of making them.
    final class Waits: Sendable {
        private let taken = Mutex<[Duration]>([])
        var all: [Duration] { taken.withLock { $0 } }
        @Sendable func wait(_ duration: Duration) async throws { taken.withLock { $0.append(duration) } }
    }

    static func importer(_ setup: RemoteImportTests.Setup, retry: RemoteRetryPolicy = .standard,
                         wait: @escaping @Sendable (Duration) async throws -> Void) -> RemoteImporter {
        RemoteImporter(catalog: setup.catalog, sidecars: nil, source: setup.client, metadataReader: ImageIOMetadataReader(),
                       retry: retry, wait: wait)
    }

    static func originals(_ setup: RemoteImportTests.Setup) -> [String] {
        setup.server.requests.filter { $0.path.hasSuffix("/original") }.map(\.path)
    }

    static func path(_ asset: RemoteAsset) -> String { "/assets/\(asset.id)/original" }

    @Test("A server busy for a while is waited for, longer each time, and the import goes on", arguments: [429, 500, 408])
    func backsOff(status: Int) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let setup = try await RemoteImportTests.setup(assets: try FakeImmichServer.jpegAssets(count: 3))
            let listed = try await RemoteImportTests.listed(setup)
            setup.server.add(.answer(method: "GET", path: Self.path(listed[1]), status: status, times: 3))
            let waits = Waits()
            let result = await Self.importer(setup, wait: waits.wait).run(listed, options: RemoteImportTests.options(root, setup))
            #expect(result.imported == 3 && result.stop == nil && result.failures.isEmpty)
            #expect(waits.all == [.seconds(2), .seconds(10), .seconds(30)])
            // Only the same request again.
            #expect(Self.originals(setup) == [0, 1, 1, 1, 1, 2].map { "/api" + Self.path(listed[$0]) })
        }
    }

    @Test("A server that stays busy stops the import: the rest is never asked for", arguments: [429, 408])
    func stops(status: Int) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let setup = try await RemoteImportTests.setup(assets: try FakeImmichServer.jpegAssets(count: 4))
            let listed = try await RemoteImportTests.listed(setup)
            for asset in listed.dropFirst() {
                setup.server.add(.answer(method: "GET", path: Self.path(asset), status: status, times: 1000))
            }
            let waits = Waits()
            let result = await Self.importer(setup, wait: waits.wait).run(listed, options: RemoteImportTests.options(root, setup))
            #expect(result.imported == 1)
            #expect(result.stop == .serverBusy(status: status, photo: listed[1].fileName))
            #expect(result.failures == [RemoteImportFailure(name: listed[1].fileName, kind: .serverError(status))])
            #expect(waits.all.count == 3)
            #expect(Self.originals(setup) == [0, 1, 1, 1, 1].map { "/api" + Self.path(listed[$0]) })
            #expect(RemoteImportTests.files(in: root.appending(path: "Photos")) == [listed[0].fileName])

            let report = RemoteImportReport(result)
            #expect(report.isWarning && report.needsAlert)
            #expect(report.lines == [.imported(1), .stopCause(.serverBusy(status: status, photo: listed[1].fileName)),
                                     .couldNotImport(1), .failure(result.failures[0])])
        }
    }

    /// What a run of `count` photos does when the ones at `failing` always
    /// answer with that status; `imported` ones are in the library already.
    private static func run(_ count: Int, failing: [Int: Int], imported: Set<Int> = []) async throws
        -> (result: RemoteImportResult, asked: [Int], waits: [Duration], names: [String]) {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let setup = try await RemoteImportTests.setup(assets: try FakeImmichServer.jpegAssets(count: count))
            let listed = try await RemoteImportTests.listed(setup)
            let options = RemoteImportTests.options(root, setup)
            if !imported.isEmpty {
                let first = await importer(setup, wait: Waits().wait).run(imported.sorted().map { listed[$0] }, options: options)
                #expect(first.imported == imported.count)
            }
            for (index, status) in failing {
                setup.server.add(.answer(method: "GET", path: path(listed[index]), status: status, times: 1000))
            }
            let before = originals(setup).count
            let waits = Waits()
            let result = await importer(setup, wait: waits.wait).run(listed, options: options)
            let paths = listed.map { "/api" + path($0) }
            return (result, originals(setup).dropFirst(before).compactMap(paths.firstIndex(of:)), waits.all, listed.map(\.fileName))
        }
    }

    @Test("A photo that always ends in 500 is counted as failed, and the import goes on")
    func aLone500IsThatPhotosFailure() async throws {
        let run = try await Self.run(4, failing: [1: 500])
        #expect(run.result.stop == nil && run.result.imported == 3)
        #expect(run.result.failures == [RemoteImportFailure(name: run.names[1], kind: .serverError(500))])
        #expect(run.asked == [0, 1, 1, 1, 1, 2, 3])
        #expect(run.waits == [.seconds(2), .seconds(10), .seconds(30)])
        #expect(RemoteImportReport(run.result).lines == [.imported(3), .couldNotImport(1), .failure(run.result.failures[0])])
    }

    @Test("Two photos in a row that end in 500 stop the import, naming the second")
    func two500sInARowStop() async throws {
        let run = try await Self.run(4, failing: [1: 500, 2: 500])
        #expect(run.result.stop == .serverBusy(status: 500, photo: run.names[2]))
        #expect(run.result.imported == 1)
        #expect(run.result.failures == [1, 2].map { RemoteImportFailure(name: run.names[$0], kind: .serverError(500)) })
        #expect(run.asked == [0, 1, 1, 1, 1, 2, 2, 2, 2])
    }

    @Test("A download that ends any other way in between starts the count again", arguments: [nil, 404] as [Int?])
    func anotherAnswerResetsTheCount(between: Int?) async throws {
        let run = try await Self.run(5, failing: between.map { [1: 500, 2: $0, 3: 500] } ?? [1: 500, 3: 500])
        #expect(run.result.stop == nil)
        #expect(run.result.imported == (between == nil ? 3 : 2))
        #expect(run.asked.last == 4)
    }

    @Test("A photo already in the library is not a download: the count goes on past it")
    func aSkippedPhotoDoesNotReset() async throws {
        let run = try await Self.run(5, failing: [1: 500, 3: 500], imported: [2])
        #expect(run.result.stop == .serverBusy(status: 500, photo: run.names[3]))
        #expect(run.asked == [0, 1, 1, 1, 1, 3, 3, 3, 3])
    }

    @Test("The last answer decides: 500s that end in 429 stop at once")
    func theLastAnswerDecides() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let setup = try await RemoteImportTests.setup(assets: try FakeImmichServer.jpegAssets(count: 2))
            let listed = try await RemoteImportTests.listed(setup)
            let failing = FakeImmichServer.Fault.answer(method: "GET", path: Self.path(listed[0]), status: 500, times: 1000)
            setup.server.add(failing)
            let waits = Waits()
            let importer = Self.importer(setup) { duration in
                try await waits.wait(duration)
                guard waits.all.count == 3 else { return }
                setup.server.remove(failing)
                setup.server.add(.answer(method: "GET", path: Self.path(listed[0]), status: 429, times: 1000))
            }
            let result = await importer.run(listed, options: RemoteImportTests.options(root, setup))
            #expect(result.stop == .serverBusy(status: 429, photo: listed[0].fileName))
            #expect(Self.originals(setup).count == 4)
        }
    }

    @Test("The server's Retry-After is honored, up to a minute", arguments: [
        ("25", [Duration.seconds(25), .seconds(25), .seconds(30)]),
        // No shorter than the import's own waits.
        ("1", [.seconds(2), .seconds(10), .seconds(30)]),
        ("86400", [.seconds(60), .seconds(60), .seconds(60)]),
        ("99999999999999999999999999", [.seconds(60), .seconds(60), .seconds(60)]),
        ("Fri, 31 Dec 9999 23:59:59 GMT", [.seconds(60), .seconds(60), .seconds(60)]),
        ("soon", [.seconds(2), .seconds(10), .seconds(30)]),
        ("-5", [.seconds(2), .seconds(10), .seconds(30)]),
    ])
    func retryAfter(header: String, expected: [Duration]) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let setup = try await RemoteImportTests.setup(assets: try FakeImmichServer.jpegAssets(count: 1))
            let listed = try await RemoteImportTests.listed(setup)
            setup.server.add(.retryAfter(header))
            setup.server.add(.answer(method: "GET", path: Self.path(listed[0]), status: 429, times: 3))
            let waits = Waits()
            let result = await Self.importer(setup, wait: waits.wait).run(listed, options: RemoteImportTests.options(root, setup))
            #expect(result.imported == 1)
            #expect(waits.all == expected)
        }
    }

    @Test("A Retry-After is seconds or an HTTP date, rounded up; anything else is no answer")
    func parsing() {
        let now = Date(timeIntervalSince1970: 1_798_000_000.5)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        #expect(RemoteBusy.retryAfter(" 120 ", now: now) == .seconds(120))
        #expect(RemoteBusy.retryAfter(formatter.string(from: now.addingTimeInterval(10)), now: now) == .seconds(10))
        for none in [nil, "", "0", "1.5", "+5", "٥", formatter.string(from: now.addingTimeInterval(-10)),
                     String(repeating: "9", count: 65)] as [String?] {
            #expect(RemoteBusy.retryAfter(none, now: now) == nil, "\(none ?? "nil")")
        }
    }

    @Test("Stop during a wait ends the import at once, with nothing more asked for")
    func stopWhileWaiting() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let setup = try await RemoteImportTests.setup(assets: try FakeImmichServer.jpegAssets(count: 2))
            let listed = try await RemoteImportTests.listed(setup)
            setup.server.add(.answer(method: "GET", path: "/assets/", status: 429, times: 1000))
            let (waiting, began) = AsyncStream.makeStream(of: Void.self)
            let importer = Self.importer(setup) { _ in
                began.yield()
                // The import's own way of waiting, for longer than the suite's time limit.
                try await Task.sleep(for: .seconds(3600))
            }
            let task = Task { await importer.run(listed, options: RemoteImportTests.options(root, setup)) }
            for await _ in waiting { break }
            task.cancel()
            let result = await task.value
            #expect(result.stop == .stopped)
            #expect(result.failures.isEmpty && result.imported == 0)
            #expect(Self.originals(setup).count == 1)
            #expect(RemoteImportTests.files(in: root.appending(path: "Photos")).isEmpty)
        }
    }

    @Test("Publishing's retries don't change: its waits are its own")
    func publishingKeepsItsWaits() {
        #expect(RemoteRetryPolicy.standard.delays == [.seconds(1), .seconds(2), .seconds(4)])
        #expect(!RemoteError.busy(status: 500, retryAfter: nil).isTransient)
        #expect(!RemoteError.status(500).isTransient && !RemoteError.status(429).isTransient)
    }
}
