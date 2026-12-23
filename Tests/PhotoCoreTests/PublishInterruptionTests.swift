import Foundation
import GRDB
import PhotoFixtures
import Synchronization
import Testing
@testable import PhotoCore

/// Issue #400: a publish interrupted at any point never uploads a finished
/// photo again, and a catalog that can't be read is said to be unreadable,
/// never taken for one the photo was removed from. Immich is
/// `FakeImmichServer`, Apple Photos `FakePhotoLibrary`.
@Suite("Interrupted publishing and unreadable catalogs")
struct PublishInterruptionTests {
    typealias Runs = PublishJobTests
    typealias Fixture = PublishJobTests.Fixture

    static func attempts(_ catalog: Catalog) async throws -> [RemoteUploadAttempt] {
        try await catalog.database.read { db in try RemoteUploadAttempt.order(Column("id")).fetchAll(db) }
    }

    /// A job as the next launch makes it: another catalog connection, no
    /// state of the run before.
    static func job(_ f: Fixture, _ catalog: Catalog, stacking: Bool = false) -> PublishJob {
        PublishJob(catalog: catalog, renderer: ExportRenderer(), destination: f.client,
                   accountID: stacking ? FakeImmichServer.ownerID : nil, folderMap: [], retry: .none,
                   endingBound: .seconds(2), concurrency: 1, temporaryRoot: f.temporary, timeZone: .gmt)
    }

    /// Requests to upload the server got, whatever it answered.
    static func uploadRequests(_ f: Fixture) -> Int {
        f.server.requests.count { $0.method == "POST" && $0.path == "/api/assets" }
    }

    static func setCaption(_ caption: String, of versionID: Int64, in catalog: Catalog) async throws {
        try await catalog.database.write { db in
            try db.execute(sql: "UPDATE image SET caption = ? WHERE id = (SELECT imageId FROM version WHERE id = ?)",
                           arguments: [caption, versionID])
        }
    }

    // MARK: Never a second upload

    @Test("The app gone after the server took the third of four files: the next publish sends only the fourth")
    func crashAfterUpload() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root, files: ["a.jpg", "b.jpg", "c.jpg", "d.jpg"])
            var ids: [Int64] = []
            for name in ["a.jpg", "b.jpg", "c.jpg", "d.jpg"] { ids.append(try await f.version(name)) }
            // What the catalog holds at the moment the server has the third
            // file and no answer has gone out: a crash there leaves this.
            let left = try DatabaseQueue()
            let received = Mutex(0)
            let copied = Mutex<String?>(nil)
            f.server.onUploadReceived { [server = f.server, database = f.catalog.database] _ in
                guard received.withLock({ $0 += 1; return $0 }) == 3 else { return }
                do { try database.backup(to: left) } catch { copied.withLock { $0 = "\(error)" } }
                server.add(.drop)
            }
            _ = await f.job(stacking: false).run(try await f.makeRun(ids, stacking: false))
            #expect(copied.withLock { $0 } == nil)
            #expect(f.server.uploads.count == 3)
            f.server.onUploadReceived(nil)
            f.server.remove(.drop)
            f.server.clearRequests()

            let catalog = try Catalog(database: left)
            let recorded = try await catalog.publications(address: f.address, versionIDs: ids)
            #expect(Set(recorded.keys) == [ids[0], ids[1]])
            #expect(try await Self.attempts(catalog).map(\.versionId) == [ids[2]])
            // The rendered file would differ now, so the server's own check
            // for identical bytes would not have caught a second upload.
            try await Self.setCaption("Typed after the crash", of: ids[2], in: catalog)

            // Skip leaves out the recorded ones, as the question's default does.
            let rest = ids.filter { recorded[$0] == nil }
            let run = await Self.job(f, catalog).run(try await f.makeRun(rest, stacking: false))
            #expect(run.ending == .completed)
            #expect(Self.uploadRequests(f) == 1, "only the fourth was sent")
            #expect(f.server.uploads.map { $0.fields["filename"] } == ["a.jpg", "b.jpg", "c.jpg", "d.jpg"])
            #expect(run.items[0].upload == .accepted(.duplicate(f.server.uploads[2].assetID)))
            #expect(run.items[0].check == .usable)
            #expect(run.items[1].upload == .accepted(.created(f.server.uploads[3].assetID)))
            let after = try await catalog.publications(address: f.address, versionIDs: ids)
            #expect(ids.allSatisfy { after[$0]?.count == 1 })
            #expect(try await Self.attempts(catalog).isEmpty)
            f.expectOnlyAllowedRequests()
        }
    }

    @Test("Stopped after two of four files, the run forgotten: the next publish sends the other two")
    func stoppedRunForgotten() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root, files: ["a.jpg", "b.jpg", "c.jpg", "d.jpg"])
            var ids: [Int64] = []
            for name in ["a.jpg", "b.jpg", "c.jpg", "d.jpg"] { ids.append(try await f.version(name)) }
            // The second file arrives and its answer never does: the Stop's
            // wait gives up at its bound, as a quit then would.
            f.server.onUploadReceived { [server = f.server] _ in server.add(.holdUploadAnswer) }
            var job = f.job(stacking: false)
            job.waitForEndingDeadline = { _ in }
            let run = try await f.makeRun(ids, stacking: false)
            let task = Task { [job] in await job.run(run) }
            while f.server.heldAnswerCount == 0 { await Task.yield() }
            task.cancel()
            _ = await task.value
            f.server.onUploadReceived(nil)
            f.server.remove(.holdUploadAnswer)
            let sent = f.server.uploads.count

            let recorded = try await f.catalog.publications(address: f.address, versionIDs: ids)
            #expect(recorded.count < sent, "an upload the catalog has no record of")
            try await Self.setCaption("Typed since", of: ids[sent - 1], in: f.catalog)
            let rest = ids.filter { recorded[$0] == nil }
            let next = await Self.job(f, f.catalog).run(try await f.makeRun(rest, stacking: false))
            #expect(next.ending == .completed)
            #expect(Self.uploadRequests(f) == ids.count)
            #expect(Set(f.server.uploads.map(\.assetID)).count == ids.count)
            #expect(try await f.catalog.publications(address: f.address, versionIDs: ids).count == ids.count)
            #expect(try await Self.attempts(f.catalog).isEmpty)
            f.server.releaseHeldAnswers()
        }
    }

    @Test("A lost answer: Retry Failed finds the photo on the server and finishes its album without sending it")
    func retryAfterLostAnswer() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root, files: ["a.jpg"])
            let a = try await f.version("a.jpg")
            let album = FakeImmichServer.Album(name: "Kept", assetCount: 0)
            f.server.setAlbums([album])
            f.server.add(.loseAnswer(method: "POST", path: "/assets", times: 1))
            let run = await f.job(stacking: false)
                .run(try await f.makeRun([a], album: .existing(id: album.id, name: "Kept"), stacking: false))
            #expect(run.items[0].upload == .failed(.uploadInterrupted))
            try await Self.setCaption("Typed since", of: a, in: f.catalog)
            let retried = await f.job(stacking: false).run(run, retrying: true)
            #expect(retried.ending == .completed)
            #expect(retried.items[0].assetID == f.server.uploads.first?.assetID)
            #expect(retried.items[0].album == .done)
            #expect(Self.uploadRequests(f) == 1)
            #expect(try await f.catalog.publications(address: f.address, versionIDs: [a])[a]?.count == 1)
            f.expectOnlyAllowedRequests()
        }
    }

    @Test("A record that couldn't be written, and the app gone: the next publish records the photo without sending it")
    func recordFailedThenGone() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root, files: ["a.jpg"])
            let a = try await f.version("a.jpg")
            let failures = SimulatedWriteFailures(f.catalog, count: 0)
            // The attempt is written before this; the record, and the job's
            // second try at it, come after.
            f.server.onUploadReceived { _ in failures.failAll() }
            let run = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false))
            f.server.onUploadReceived(nil)
            #expect(run.items[0].isAccepted && run.items[0].recordFailure != nil)
            failures.stop()
            #expect(try await f.catalog.publications(address: f.address, versionIDs: [a]).isEmpty)
            #expect(try await Self.attempts(f.catalog).count == 1)

            let next = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false))
            #expect(next.items[0].assetID == run.items[0].assetID)
            #expect(Self.uploadRequests(f) == 1)
            #expect(try await f.catalog.publications(address: f.address, versionIDs: [a])[a]?.count == 1)
            #expect(try await Self.attempts(f.catalog).isEmpty)
        }
    }

    @Test("An upload moved to the archive or the trash since is still found; one in the trash is reported there",
          arguments: [false, true])
    func foundWhereverItIs(trashed: Bool) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root, files: ["a.jpg"])
            let a = try await f.version("a.jpg")
            f.server.add(.loseAnswer(method: "POST", path: "/assets", times: 1))
            _ = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false))
            let asset = try #require(f.server.uploads.first?.assetID)
            f.server.update(asset) { if trashed { $0.isTrashed = true } else { $0.visibility = "archive" } }
            try await Self.setCaption("Typed since", of: a, in: f.catalog)
            let next = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false))
            #expect(next.items[0].assetID == asset)
            #expect(next.items[0].check == (trashed ? .alreadyThere(.inTrash) : .usable))
            #expect(Self.uploadRequests(f) == 1)
        }
    }

    // MARK: What is still sent

    @Test("A file the server never took is sent by the next publish, and its attempt goes")
    func neverArrived() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root, files: ["a.jpg"])
            let a = try await f.version("a.jpg")
            f.server.add(.answer(method: "POST", path: "/assets", status: 503, times: 1))
            let run = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false))
            #expect(!run.items[0].isAccepted)
            #expect(try await Self.attempts(f.catalog).count == 1)
            let next = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false))
            #expect(next.counts.published == 1)
            #expect(f.server.uploads.count == 1)
            #expect(try await Self.attempts(f.catalog).isEmpty)
        }
    }

    @Test("Edited since the lost answer: the earlier upload is recorded and the photo goes as it is now, also when that fails first")
    func editedSince() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root, files: ["a.jpg"])
            let a = try await f.version("a.jpg")
            f.server.add(.loseAnswer(method: "POST", path: "/assets", times: 1))
            var run = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false))
            let first = try #require(f.server.uploads.first?.assetID)
            try await f.catalog.setEditStack(Runs.edit(0.5), forVersion: a, historyLabel: "Exposure")
            // The edit's upload fails: the photo stays in this run's retry,
            // its first upload being no later run's.
            f.server.add(.answer(method: "POST", path: "/assets", status: 400, times: 1))
            run = await f.job(stacking: false).run(run, retrying: true)
            #expect(!run.items[0].isAccepted)
            #expect(try await f.catalog.publications(address: f.address, versionIDs: [a])[a]?.map(\.remoteId) == [first])
            #expect(run.offersRetry(laterPublished: try await f.catalog.laterPublications(of: run)))
            run = await f.job(stacking: false).run(run, retrying: true)
            #expect(run.counts.published == 1)
            #expect(f.server.uploads.count == 2)
            #expect(try await f.catalog.publications(address: f.address, versionIDs: [a])[a]?.count == 2)
            #expect(try await Self.attempts(f.catalog).isEmpty)
        }
    }

    @Test("When the server can't say whether it has the file, nothing is sent and the next publish asks again")
    func serverCannotSay() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root, files: ["a.jpg"])
            let a = try await f.version("a.jpg")
            f.server.add(.loseAnswer(method: "POST", path: "/assets", times: 1))
            _ = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false))
            f.server.add(.answer(method: "POST", path: "/search/metadata", status: 500, times: 1))
            let refused = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false))
            #expect(refused.items[0].upload == .failed(.lookupFailed(.server(status: 500, message: "Status 500"))))
            #expect(refused.offersRetry)
            #expect(Self.uploadRequests(f) == 1)
            #expect(try await Self.attempts(f.catalog).count == 1)
            let next = await f.job(stacking: false).run(refused, retrying: true)
            #expect(next.items[0].isAccepted)
            #expect(Self.uploadRequests(f) == 1)
        }
    }

    @Test("An upload that can't be written down first is not sent, and Retry Failed sends it")
    func attemptNotWritten() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root, files: ["a.jpg"])
            let a = try await f.version("a.jpg")
            let run = try await f.makeRun([a], stacking: false)
            let failures = SimulatedWriteFailures(f.catalog)
            let ended = await f.job(stacking: false).run(run)
            guard case .failed(.catalogUnwritable(let reason)) = ended.items[0].upload else {
                Issue.record("\(ended.items[0].upload)")
                return
            }
            #expect(reason == "Database or disk is full.")
            #expect(Self.uploadRequests(f) == 0)
            #expect(ended.offersRetry)
            failures.stop()
            #expect(await f.job(stacking: false).run(ended, retrying: true).counts.published == 1)
        }
    }

    @Test("A refused upload never arrived: its attempt goes, unless an earlier try may have")
    func refusedUpload() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root)
            let a = try await f.version("a.jpg"), b = try await f.version("b.jpg")
            f.server.add(.answer(method: "POST", path: "/assets", status: 400, times: 1))
            _ = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false))
            #expect(try await Self.attempts(f.catalog).isEmpty)
            // The next try needs nothing of the search.
            f.server.clearRequests()
            #expect(await f.job(stacking: false).run(try await f.makeRun([a], stacking: false)).counts.published == 1)
            #expect(!f.server.requests.contains { $0.path == "/api/search/metadata" })

            // b arrives, its answer is lost, and the same run's next try is refused.
            f.server.add(.loseAnswer(method: "POST", path: "/assets", times: 1))
            f.server.onUploadReceived { [server = f.server] _ in
                server.add(.answer(method: "POST", path: "/assets", status: 413, times: 1))
            }
            let retry = RemoteRetryPolicy(delays: [.zero])
            let run = await f.job(stacking: false, retry: retry).run(try await f.makeRun([b], stacking: false))
            f.server.onUploadReceived(nil)
            #expect(!run.items[0].isAccepted)
            #expect(try await Self.attempts(f.catalog).map(\.versionId) == [b])
        }
    }

    @Test("An earlier upload sent with another Metadata setting is kept, nothing is sent, and the result names both settings",
          arguments: [(ExportSettings.Metadata.all, ExportSettings.Metadata.noLocation), (.all, .none), (.copyright, .all)])
    func keptWithItsSetting(sent: ExportSettings.Metadata, now: ExportSettings.Metadata) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root, files: ["a.jpg"])
            let a = try await f.version("a.jpg")
            var settings = ExportSettings()
            settings.metadata = sent
            f.server.add(.loseAnswer(method: "POST", path: "/assets", times: 1))
            let lost = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false, settings: settings))
            #expect(lost.items[0].kept == nil)
            settings.metadata = now
            let run = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false, settings: settings))
            #expect(run.items[0].upload == .accepted(.duplicate(f.server.uploads[0].assetID)))
            #expect(run.items[0].kept == .metadataSetting(sent: sent, now: now))
            #expect(run.counts.alreadyOnServer == 1 && run.counts.leftAsSent == 1)
            #expect(!run.items[0].hasFailed)
            #expect(Self.uploadRequests(f) == 1)
        }
    }

    /// What changed between the two publishes, besides the lost answer.
    enum Changed: CaseIterable { case nothing, caption, captionAndSetting, visibility, rating }

    @Test("Other differences are never blamed on the Metadata setting, and none at all says nothing", arguments: Changed.allCases)
    func keptOtherwise(changed: Changed) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root, files: ["a.jpg"])
            let a = try await f.version("a.jpg")
            f.server.add(.loseAnswer(method: "POST", path: "/assets", times: 1))
            _ = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false))
            var settings = ExportSettings()
            var visibility = PublishVisibility.timeline
            switch changed {
            case .nothing: break
            case .caption: try await Self.setCaption("Typed since", of: a, in: f.catalog)
            case .captionAndSetting:
                try await Self.setCaption("Typed since", of: a, in: f.catalog)
                settings.metadata = .none
            case .visibility: visibility = .archive
            case .rating:
                try await f.catalog.database.write { db in
                    try db.execute(sql: "UPDATE version SET rating = 4 WHERE id = ?", arguments: [a])
                }
            }
            let run = await f.job(stacking: false)
                .run(try await f.makeRun([a], stacking: false, visibility: visibility, settings: settings))
            #expect(run.items[0].isDuplicate)
            #expect(Self.uploadRequests(f) == 1)
            // A rating is never sent, so it is no difference.
            #expect(run.items[0].kept == ([.nothing, .rating].contains(changed) ? nil : .details))
        }
    }

    // MARK: Whose upload it is

    @Test("Without stacking too, a partner's file with the same checksum is never taken for this account's: the photo is sent")
    func partnersFile() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root, files: ["a.jpg"])
            let a = try await f.version("a.jpg")
            // Sent, and never arrived.
            f.server.add(.answer(method: "POST", path: "/assets", status: 503, times: 1))
            _ = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false))
            let attempt = try #require(try await Self.attempts(f.catalog).first)
            #expect(attempt.account == FakeImmichServer.ownerID)
            let partners = FakeImmichServer.Asset(fileName: "a.jpg", data: Data("theirs".utf8), ownerID: "a-partner",
                                                  takenAt: attempt.fileDate, checksumOverride: attempt.checksum)
            f.server.addAssets([partners])
            let next = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false))
            #expect(next.counts.published == 1)
            #expect(next.items[0].assetID != partners.id)
            #expect(f.server.uploads.count == 1)
        }
    }

    @Test("Publishing to another account of the server neither takes nor removes the first one's attempt")
    func anotherAccount() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root, files: ["a.jpg"])
            let a = try await f.version("a.jpg")
            f.server.add(.loseAnswer(method: "POST", path: "/assets", times: 1))
            _ = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false))
            let first = try #require(f.server.uploads.first?.assetID)
            let left = try await Self.attempts(f.catalog)
            #expect(left.map(\.account) == [FakeImmichServer.ownerID])
            // As other bytes: the fake has one account, and would answer duplicate.
            try await Self.setCaption("For the other account", of: a, in: f.catalog)
            let other = PublishJob(catalog: f.catalog, renderer: ExportRenderer(), destination: f.client,
                                   accountID: "another-account", folderMap: [], retry: .none, concurrency: 1,
                                   temporaryRoot: f.temporary, timeZone: .gmt)
            #expect(await other.run(try await f.makeRun([a], stacking: false)).counts.published == 1)
            #expect(f.server.uploads.count == 2)
            #expect(try await Self.attempts(f.catalog) == left)
            // The first account's next publish still finds its own.
            let next = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false))
            #expect(next.items[0].assetID == first)
            #expect(f.server.uploads.count == 2)
        }
    }

    @Test("A key that can't read its account holds a photo it can't place, says which permission is missing, and goes on once it has it")
    func keyWithoutAccount() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root)
            let a = try await f.version("a.jpg"), b = try await f.version("b.jpg")
            f.server.setPermissions(["asset.upload", "asset.read"])
            f.server.add(.loseAnswer(method: "POST", path: "/assets", times: 1))
            _ = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false))
            #expect(try await Self.attempts(f.catalog).map(\.account) == [nil])

            // b has no attempt: such a key publishes as ever.
            let held = await f.job(stacking: false).run(try await f.makeRun([a, b], stacking: false))
            guard case .failed(.lookupFailed(.server(403, let message?))) = held.items[0].upload else {
                Issue.record("\(held.items[0].upload)")
                return
            }
            #expect(message.contains("user.read"))
            #expect(held.items[1].isAccepted)
            #expect(held.ending == .completed)
            #expect(f.server.uploads.count == 2)

            f.server.setPermissions(["asset.upload", "asset.read", "user.read"])
            let retried = await f.job(stacking: false).run(held, retrying: true)
            #expect(retried.items[0].assetID == f.server.uploads[0].assetID)
            #expect(f.server.uploads.count == 2)
            #expect(try await Self.attempts(f.catalog).isEmpty)
        }
    }

    @Test("The account's read is tried again: one 503 there doesn't hold a photo whose upload was lost")
    func accountReadTriedAgain() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root, files: ["a.jpg"])
            let a = try await f.version("a.jpg")
            f.server.add(.loseAnswer(method: "POST", path: "/assets", times: 1))
            _ = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false))
            f.server.add(.answer(method: "GET", path: "/users/me", status: 503, times: 1))
            f.server.clearRequests()
            let run = await f.job(stacking: false, retry: RemoteRetryPolicy(delays: [.zero]))
                .run(try await f.makeRun([a], stacking: false))
            #expect(f.server.requests.count { $0.path == "/api/users/me" } == 2)
            #expect(run.items[0].upload == .accepted(.duplicate(f.server.uploads[0].assetID)))
        }
    }

    @Test("An attempt that names no account stays when this account doesn't have its file: it may be another's")
    func attemptWithoutAccountStays() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root, files: ["a.jpg"])
            let a = try await f.version("a.jpg")
            f.server.setPermissions(["asset.upload", "asset.read"])
            f.server.add(.answer(method: "POST", path: "/assets", status: 503, times: 1))
            _ = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false))
            let left = try await Self.attempts(f.catalog)
            #expect(left.map(\.account) == [nil])
            f.server.setPermissions(["asset.upload", "asset.read", "user.read"])
            let run = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false))
            #expect(run.counts.published == 1)
            #expect(try await Self.attempts(f.catalog) == left)
        }
    }

    // MARK: The question asked of the server

    @Test("A list too long for one reading is read again in halves; photos all of one moment are said to be too many")
    func longLists() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root, files: ["a.jpg"])
            let a = try await f.version("a.jpg")
            f.server.add(.loseAnswer(method: "POST", path: "/assets", times: 1))
            _ = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false))
            let attempt = try #require(try await Self.attempts(f.catalog).first)
            func others(_ offset: (Int) -> TimeInterval) -> [FakeImmichServer.Asset] {
                (0..<100).map { FakeImmichServer.Asset(fileName: "\($0).jpg", data: Data("other \($0) \(offset($0))".utf8),
                                                       takenAt: attempt.fileDate.addingTimeInterval(offset($0))) }
            }
            var limits = ImmichClient.UploadedSearchLimits()
            limits.pageSize = 10
            limits.pages = 2
            // 100 photos over 50 hours: more than the 20 one reading takes.
            f.server.addAssets(others { TimeInterval($0 - 50) * 1800 })
            let uploads = f.server.uploads.count
            try await ImmichClient.$uploadedSearchLimits.withValue(limits) {
                let absent = try await f.client.uploadedAsset(checksum: "none", near: attempt.fileDate, ownerID: nil)
                #expect(absent == .absent)
                // Bounded over all the halves, too.
                var few = limits
                few.requests = 7
                f.server.clearRequests()
                let givenUp = try await ImmichClient.$uploadedSearchLimits.withValue(few) {
                    try await f.client.uploadedAsset(checksum: "none", near: attempt.fileDate, ownerID: nil)
                }
                #expect(givenUp == .tooMany)
                #expect(f.server.requests.count { $0.path == "/api/search/metadata" } == 7)
                // 100 more in the same second: no halving helps, and nothing is sent.
                f.server.addAssets(others { _ in 1 })
                let run = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false))
                #expect(run.items[0].upload == .failed(.lookupTooMany))
                #expect(run.ending == .completed)
            }
            #expect(f.server.uploads.count == uploads)
            #expect(await f.job(stacking: false).run(try await f.makeRun([a], stacking: false)).items[0].isAccepted)
            #expect(f.server.uploads.count == uploads)
        }
    }

    @Test("The lookup reads every page, takes only the account's own upload, and sends dates and nothing about the photo")
    func lookup() async throws {
        let server = try await FakeImmichServer()
        server.setPermissions(Runs.publishing)
        let client = try RemoteConnectionTests.client(server, timeout: Runs.requestTimeout)
        let date = Date(timeIntervalSince1970: 1_714_557_600)
        func asset(_ name: String, _ offset: TimeInterval, owner: String = FakeImmichServer.ownerID, library: String? = nil)
            -> FakeImmichServer.Asset {
            FakeImmichServer.Asset(fileName: name, data: Data(name.utf8), ownerID: owner,
                                   takenAt: date.addingTimeInterval(offset), libraryID: library)
        }
        // The oldest of 1,001: on the second page. An offset puts it 14 hours off.
        let wanted = asset("wanted.jpg", -14 * 3600)
        let partners = asset("partner.jpg", 0, owner: "someone-else")
        let external = asset("external.jpg", 0, library: "library")
        let distant = asset("distant.jpg", 3 * 24 * 3600)
        server.setAssets((0..<1000).map { asset("other-\($0).jpg", TimeInterval($0)) } + [wanted, partners, external, distant])
        let owner = FakeImmichServer.ownerID
        #expect(try await client.uploadedAsset(checksum: wanted.checksum, near: date, ownerID: owner) == .found(wanted.id))
        #expect(server.requests.count == 2)
        for request in server.requests {
            #expect(request.method == "POST" && request.path == "/api/search/metadata")
            let body = try #require(try JSONSerialization.jsonObject(with: request.body) as? [String: Any])
            #expect(Set(body.keys).isSubset(of: ["filter", "orderBy", "size", "withExif", "cursor"]))
            #expect((body["filter"] as? [String: Any])?.keys.sorted() == ["takenAt"])
        }
        // Whose it is can't be told without the account.
        #expect(try await client.uploadedAsset(checksum: wanted.checksum, near: date, ownerID: nil) == .ownerUnknown(wanted.id))
        for other in [partners, external, distant] {
            #expect(try await client.uploadedAsset(checksum: other.checksum, near: date, ownerID: owner) == .absent)
        }
    }

    // MARK: A catalog that can't be read

    /// Reads of `table` fail until `restore`.
    static func hide(_ table: String, in catalog: Catalog) async throws {
        try await catalog.database.write { db in try db.execute(sql: "ALTER TABLE \(table) RENAME TO hidden_\(table)") }
    }

    static func restore(_ table: String, in catalog: Catalog) async throws {
        try await catalog.database.write { db in try db.execute(sql: "ALTER TABLE hidden_\(table) RENAME TO \(table)") }
    }

    static func expectUnreadable(_ item: PublishItem, sourceLocation: SourceLocation = #_sourceLocation) {
        guard case .failed(.catalogUnreadable(let reason)) = item.upload else {
            Issue.record("\(item.upload)", sourceLocation: sourceLocation)
            return
        }
        // SQLite's words as a sentence, never the statement.
        #expect(reason.hasPrefix("No such table: ") && reason.hasSuffix(".") && !reason.contains("SELECT"),
                "\(reason)", sourceLocation: sourceLocation)
    }

    /// When the catalog stops answering: before the run's own reads, or
    /// after them, as each photo is looked for.
    enum Moment: CaseIterable { case start, eachPhoto }

    @Test("Immich: a catalog that can't be read is reported as that, never as removed, and Retry Failed publishes the photos",
          arguments: Moment.allCases)
    func unreadableForServer(_ moment: Moment) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root)
            let ids = [try await f.version("a.jpg"), try await f.version("b.jpg")]
            let run = try await f.makeRun(ids, stacking: false)
            let table = moment == .start ? "versionKeyword" : "version"
            var job = f.job(stacking: false)
            if moment == .start {
                try await Self.hide(table, in: f.catalog)
            } else {
                job.beforeFirstPhoto = { [catalog = f.catalog] in try? await Self.hide(table, in: catalog) }
            }
            let ended = await job.run(run)
            for item in ended.items { Self.expectUnreadable(item) }
            #expect(ended.retryCandidates == ids)
            #expect(Self.uploadRequests(f) == 0)
            try await Self.restore(table, in: f.catalog)
            let retried = await f.job(stacking: false).run(ended, retrying: true)
            #expect(retried.counts.published == 2)
        }
    }

    @Test("Apple Photos: a catalog that can't be read is reported as that, never as removed, and Retry Failed adds the photos",
          arguments: Moment.allCases)
    func unreadableForPhotos(_ moment: Moment) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await PhotoLibraryRunTests.fixture(root, files: ["a.jpg", "b.jpg"])
            let ids = [try await f.version("a.jpg"), try await f.version("b.jpg")]
            let run = try await f.makeRun(ids)
            let table = moment == .start ? "versionKeyword" : "version"
            var job = f.job()
            if moment == .start {
                try await Self.hide(table, in: f.catalog)
            } else {
                job.beforeFirstPhoto = { [catalog = f.catalog] in try? await Self.hide(table, in: catalog) }
            }
            let ended = await job.run(run)
            for item in ended.items { Self.expectUnreadable(item) }
            #expect(ended.retryCandidates == ids)
            #expect(f.library.adds.isEmpty)
            try await Self.restore(table, in: f.catalog)
            guard case .ran(let retried) = await f.job().retry(ended) else {
                Issue.record("the retry ran")
                return
            }
            #expect(retried.counts.published == 2)
        }
    }

    @Test("A photo really removed is still reported as removed")
    func removed() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root)
            let a = try await f.version("a.jpg")
            let run = try await f.makeRun([a], stacking: false)
            _ = try await f.catalog.removePhotos(versionIDs: [a])
            #expect(await f.job(stacking: false).run(run).items[0].upload == .failed(.removedFromLibrary))
        }
    }

    @Test("Retry Failed sends nothing while it can't read whether a later run already sent the photo")
    func retryWithUnreadableRecords() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root, files: ["a.jpg"])
            let a = try await f.version("a.jpg")
            f.server.add(.answer(method: "POST", path: "/assets", status: 400, times: 1))
            let failed = await f.job(stacking: false).run(try await f.makeRun([a], stacking: false))
            #expect(!failed.items[0].isAccepted)
            // A later run sends it.
            #expect(await f.job(stacking: false).run(try await f.makeRun([a], stacking: false)).counts.published == 1)
            let sent = Self.uploadRequests(f)
            try await Self.hide("remotePublication", in: f.catalog)
            let retried = await f.job(stacking: false).run(failed, retrying: true)
            Self.expectUnreadable(retried.items[0])
            #expect(Self.uploadRequests(f) == sent)
            try await Self.restore("remotePublication", in: f.catalog)
        }
    }

    @Test("Originals that can't be looked up for a read error are a failed step with its reason, not \"no original\"")
    func unreadableSources() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root, files: ["a.jpg"])
            let a = try await f.version("a.jpg")
            let run = try await f.makeRun([a])
            try await Self.hide("remoteLink", in: f.catalog)
            let ended = await f.job().run(run)
            #expect(ended.items[0].isAccepted)
            guard case .failed(.findOriginal(.system(let reason)))? = ended.items[0].stacking else {
                Issue.record("\(String(describing: ended.items[0].stacking))")
                return
            }
            #expect(!reason.isEmpty)
            try await Self.restore("remoteLink", in: f.catalog)
            #expect(await f.job().run(ended, retrying: true).items[0].stacking == .noOriginal(.noMappedFolder))
        }
    }

    @Test("A photo whose turn comes as the run is stopped is not reached, not removed or unreadable")
    func cancelledRead() async throws {
        let catalog = try Catalog.makeInMemory()
        let task = Task {
            await Runs.untilCancelled()
            return await PublishCatalogReads.photo(1, exportItem: nil, failure: "x", catalog: catalog)
        }
        task.cancel()
        guard case .cancelled = await task.value else {
            Issue.record("not reached")
            return
        }
    }

    @Test("A Stop during an attempt's write leaves the catalog syncing as before, and the attempt written")
    func stoppedWhileWriting() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root, files: ["a.jpg"])
            let a = try await f.version("a.jpg")
            let attempt = RemoteUploadAttempt(address: f.address, versionId: a, account: nil, pictureDigest: "p",
                                              metadataDigest: "m", fileDigest: "f", checksum: "c", fileDate: Date())
            // Stopped as the attempt's own row is written, between the two
            // settings of the connection.
            let running = Mutex<Task<Void, Never>?>(nil)
            let seen = Mutex(false)
            try await f.catalog.database.write { db in
                db.trace { event in
                    guard "\(event)".contains("INSERT INTO \"remoteUploadAttempt\"") else { return }
                    seen.withLock { $0 = true }
                    running.withLock { $0?.cancel() }
                }
            }
            let start = AsyncStream<Void>.makeStream()
            let task = Task { [catalog = f.catalog] in
                for await _ in start.stream { break }
                _ = try? await catalog.beginUploadAttempt(attempt)
            }
            running.withLock { $0 = task }
            start.continuation.yield()
            await task.value
            #expect(seen.withLock { $0 })
            let (synchronous, fullfsync) = try await f.catalog.database.write { db in
                db.trace(options: [])
                return (try Int.fetchOne(db, sql: "PRAGMA synchronous"), try Int.fetchOne(db, sql: "PRAGMA fullfsync"))
            }
            #expect(synchronous == 1 && fullfsync == 0)
            #expect(try await Self.attempts(f.catalog).count == 1)
            // An unanswered upload counts for the address warning (R26, review C6).
            #expect(try await f.catalog.hasRecordsOrLinks(address: f.address))
        }
    }

    @Test("The open log has a database error's statement, and only the type of a row that can't be decoded")
    func whatTheLogMaySay() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Runs.fixture(root, files: ["a.jpg"])
            let a = try await f.version("a.jpg")
            try await Self.setCaption("At home", of: a, in: f.catalog)
            try await f.catalog.database.write { db in try db.execute(sql: "UPDATE image SET importedAt = 'no date'") }
            let undecodable = await #expect(throws: (any Error).self) { try await f.catalog.details(forVersion: a) }
            let row = try #require(undecodable)
            #expect(String(describing: row).contains("At home"), "what must stay out of the open log")
            #expect(CatalogReason.openText(row) == "GRDB.RowDecodingError")
            #expect(!CatalogReason.text(row).contains("At home"))
            let missing = await #expect(throws: DatabaseError.self) {
                try await f.catalog.database.read { db in try Int.fetchOne(db, sql: "SELECT 1 FROM nowhere WHERE 'x' = ?", arguments: ["At home"]) }
            }
            let text = CatalogReason.openText(try #require(missing))
            #expect(text.contains("nowhere") && !text.contains("At home"))
        }
    }

    // MARK: Migration v19

    @Test("v18 to v19: the launch copies the catalog first, keeps its rows and adds the empty attempts table; attempts go with their photo")
    func migration() async throws {
        try await BackupFixtures.withLibrary { locations in
            let url = locations.catalogFileURL
            try BackupFixtures.writeCatalog(at: locations, upTo: "v18", folded: ["One"])
            let old = try DatabaseQueue(path: url.path)
            try await old.write { db in
                try db.execute(sql: """
                    INSERT INTO volume (id, identity, name, mountPath) VALUES (1, 'v', 'V', '/');
                    INSERT INTO image (id, volumeId, projectId, relativePath, fileName, fileSize, modifiedAt, contentHash,
                                       format, sortDate, importedAt)
                        VALUES (1, 1, 1, 'a.jpg', 'a.jpg', 1, '2024-05-01', 'h', 'jpg', '2024-05-01', '2024-05-01');
                    """)
                try db.execute(sql: """
                    INSERT INTO version (id, uuid, imageId, versionNumber, isDefault, editStack, editStackHash, createdAt, modifiedAt)
                        VALUES (1, 'u', 1, 1, 1, '{}', 'e', '2024-05-01', '2024-05-01');
                    INSERT INTO remotePublication (provider, address, remoteId, versionId, answer, pictureDigest, metadataDigest,
                                                   fileDigest, publishedAt)
                        VALUES ('immich', 'https://s.example', 'r1', 1, 'created', 'p', 'm', 'f', '2024-05-02');
                    """)
            }
            try old.close()

            guard case .opened(let lock, let catalog) = try LibraryOpening.open(locations, lockTimeout: .zero,
                                                                               now: BackupFixtures.now) else {
                Issue.record("the library opens")
                return
            }
            defer { lock.release() }
            #expect(BackupFixtures.backupNames(locations) == [CatalogBackup.name(.beforeUpdate, date: BackupFixtures.now)])
            let copy = CatalogBackups(locations).folder.appending(path: BackupFixtures.backupNames(locations)[0])
            #expect(try BackupFixtures.migrations(of: copy).max { $0.count == $1.count ? $0 < $1 : $0.count < $1.count } == "v18")
            #expect(try await catalog.database.read { db in try CatalogSchema.migrator.appliedMigrations(db) }.contains("v19"))
            let records = try await catalog.publications(address: "https://s.example", versionIDs: [1])
            #expect(records[1]?.map(\.remoteId) == ["r1"])
            #expect(try await Self.attempts(catalog).isEmpty)
            let violations = try await catalog.database.read { db in try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").count }
            #expect(violations == 0)

            let attempt = RemoteUploadAttempt(address: "https://s.example", versionId: 1, account: nil, pictureDigest: "p", metadataDigest: "m",
                                              fileDigest: "f2", checksum: "c", fileDate: BackupFixtures.now)
            func synchronous() async throws -> Int? {
                try await catalog.database.write { db in try Int.fetchOne(db, sql: "PRAGMA synchronous") }
            }
            let before = try await synchronous()
            try await catalog.beginUploadAttempt(attempt)
            #expect(try await synchronous() == before, "only the attempt's own commit is synced")
            let written = try await catalog.uploadAttempts(address: "https://s.example", versionID: 1)
            #expect(written.count == 1)
            // One the server was asked about goes as the next is written.
            try await catalog.beginUploadAttempt(attempt, removing: written.compactMap(\.id))
            #expect(try await catalog.uploadAttempts(address: "https://s.example", versionID: 1).map(\.id) != written.map(\.id))
            #expect(try await catalog.uploadAttempts(address: "https://s.example", versionID: 1).count == 1)
            #expect(try await catalog.uploadAttempts(address: "https://other.example", versionID: 1).isEmpty)
            try await catalog.database.write { db in try db.execute(sql: "DELETE FROM version WHERE id = 1") }
            #expect(try await Self.attempts(catalog).isEmpty)
            try catalog.database.close()
        }
    }
}
