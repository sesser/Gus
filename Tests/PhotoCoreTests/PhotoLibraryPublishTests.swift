import CryptoKit
import Foundation
import ImageIO
import PhotoFixtures
import Synchronization
import Testing
@testable import PhotoCore

/// Issue #299: publishing to Apple Photos, against `FakePhotoLibrary` only
/// (R14). Nothing here reaches PhotoKit. Waits are on the fake's own events
/// and on a deadline the test opens; no test sleeps or times a step.
@Suite("Apple Photos publishing rules")
struct PhotoLibraryRulesTests {
    @Test("Each mapped Photos error is a stop, a failed photo or a retry (R12, AC11)")
    func failureMapping() {
        let domain = PhotoLibraryFailure.Code.domain
        let cases: [(Int, PhotoLibraryFailure, PhotoLibraryStop?)] = [
            (3311, .accessDenied, .accessDenied),
            (3310, .accessRestricted, .accessRestricted),
            (3114, .libraryOffline, .libraryOffline),
            (3143, .librarySwitched, .librarySwitched),
            (3305, .notEnoughSpace, nil),
            (3302, .invalidFile("bad"), nil),
            (3301, .interrupted, nil),
            (3300, .other("bad"), nil),
        ]
        for (code, failure, stop) in cases {
            let mapped = PhotoLibraryFailure(domain: domain, code: code, reason: "bad")
            #expect(mapped == failure, "\(code)")
            #expect(mapped.stop == stop, "\(code)")
        }
        // Another domain is never taken for a Photos code.
        #expect(PhotoLibraryFailure(domain: NSCocoaErrorDomain, code: 3311, reason: nil) == .other(nil))
        // The system's words are cut as a server's are.
        let long = String(repeating: "x", count: 300)
        #expect(PhotoLibraryFailure(domain: domain, code: 3302, reason: long) == .invalidFile(String(repeating: "x", count: 200)))
        #expect(PhotoLibraryFailure(domain: domain, code: 1, reason: "  ") == .other(nil))
        for stop in PhotoLibraryStop.allCases { #expect(PhotoLibraryFailure(stop).stop == stop) }
    }

    @Test("Denied and restricted stop; authorized goes on; not determined counts as denied once asked (R5)")
    func accessStops() {
        #expect(PhotoLibraryAccess.authorized.stop == nil)
        #expect(PhotoLibraryAccess.denied.stop == .accessDenied)
        #expect(PhotoLibraryAccess.restricted.stop == .accessRestricted)
        #expect(PhotoLibraryAccess.notDetermined.stop == .accessDenied)
    }

    @Test("Only a bundled launch without --debug-script or --benchmark-scroll may use the real library (R14, AC13)")
    func launchRule() {
        let plain = LaunchOptions(arguments: ["app", "--library-root", "/tmp/x"])
        let scripted = LaunchOptions(arguments: ["app", "--library-root", "/tmp/x", "--debug-script", "quit"])
        let bench = LaunchOptions(arguments: ["app", "--benchmark-scroll", "/tmp/r.json"])
        #expect(PhotoLibraryPublishing.usesSystemLibrary(bundleIdentifier: "a.b", options: plain))
        #expect(!PhotoLibraryPublishing.usesSystemLibrary(bundleIdentifier: "a.b", options: scripted))
        #expect(!PhotoLibraryPublishing.usesSystemLibrary(bundleIdentifier: "a.b", options: bench))
        #expect(!PhotoLibraryPublishing.usesSystemLibrary(bundleIdentifier: nil, options: plain))
        // The same rule as the Keychain's for a test launch.
        for options in [plain, scripted, bench] {
            #expect(PhotoLibraryPublishing.usesSystemLibrary(bundleIdentifier: "a.b", options: options)
                == !RemoteKeyStores.usesMemory(bundleIdentifier: "a.b", options: options))
        }
    }

    @Test("A creation date is set only at Copyright and contact only and at None: the exact moment with an offset, #28's rule without (R9, AC8, RI-b)")
    func creationDate() throws {
        // 10:20:30 at UTC+2, stored as its instant (08:20:30Z) with the offset.
        let instant = try Date.ISO8601FormatStyle().parse("2019-06-15T08:20:30Z")
        for level in [ExportSettings.Metadata.all, .noLocation] {
            #expect(PhotoLibraryPublishing.creationDate(captureDate: instant, offsetSeconds: 7200, level: level) == nil)
            #expect(PhotoLibraryPublishing.creationDate(captureDate: instant, offsetSeconds: nil, level: level) == nil)
        }
        for level in [ExportSettings.Metadata.copyright, .none] {
            // Offset known: the moment itself, not shifted (owner ruling RI-b).
            let exact = PhotoLibraryPublishing.creationDate(captureDate: instant, offsetSeconds: 7200, level: level)
            #expect(exact == instant)
            #expect(exact.map(PublishUploadBody.isoUTC) == "2019-06-15T08:20:30.000Z")
            // Immich is still sent the wall-clock time labelled UTC for the same photo (unchanged).
            let immich = PublishJob.uploadDate(captureDate: instant, offsetSeconds: 7200, modifiedAt: Date(), timeZone: .gmt)
            #expect(PublishUploadBody.isoUTC(immich) == "2019-06-15T10:20:30.000Z")
            #expect(exact != immich)
            // No offset recorded: #28's rule, the wall-clock time (stored as if UTC) labelled UTC.
            let floating = PhotoLibraryPublishing.creationDate(captureDate: instant, offsetSeconds: nil, level: level)
            #expect(floating == PublishJob.uploadDate(captureDate: instant, offsetSeconds: nil, modifiedAt: Date(), timeZone: .gmt))
            #expect(floating.map(PublishUploadBody.isoUTC) == "2019-06-15T08:20:30.000Z")
            // A negative offset is the moment too.
            #expect(PhotoLibraryPublishing.creationDate(captureDate: instant, offsetSeconds: -25_200, level: level) == instant)
            // No capture date: none set (design §3.4).
            #expect(PhotoLibraryPublishing.creationDate(captureDate: nil, offsetSeconds: nil, level: level) == nil)
            #expect(PhotoLibraryPublishing.creationDate(captureDate: nil, offsetSeconds: 7200, level: level) == nil)
        }
    }

    @Test("The destination's records use a provider and an address no server has (R6, design §13.8)")
    func destinationIdentity() throws {
        let service = PhotoLibraryPublishing.service(named: "Apple Photos")
        #expect(service.provider == .applePhotos && service.id == nil)
        #expect(service.address == PhotoLibraryPublishing.address)
        #expect(ServerAddress(normalized: PhotoLibraryPublishing.address) == nil)
        if case .success = ServerAddress.parse(PhotoLibraryPublishing.address) { Issue.record("a server address") }
        let run = PublishRun(service: service, choices: PublishChoices(settings: ExportSettings(), stacking: false),
                             description: nil, items: [])
        #expect(run.isPhotoLibrary)
        #expect(PhotoLibraryPublishing.resetCommand(bundleIdentifier: "me.example.copy") == "tccutil reset Photos me.example.copy")
    }

    @Test("The add request carries a file, a name and a date, and nothing else (AC7)")
    func requestShape() {
        let request = PhotoLibraryAddRequest(file: URL(fileURLWithPath: "/tmp/a.jpg"), fileName: "a.jpg", creationDate: nil)
        let labels = Mirror(reflecting: request).children.compactMap(\.label)
        #expect(labels == ["file", "fileName", "creationDate"])
    }
}

@Suite("Apple Photos publishing runs")
struct PhotoLibraryRunTests {
    struct Fixture {
        let root: URL
        let folder: URL
        let catalog: Catalog
        let library: FakePhotoLibrary
        let temporary: URL

        func version(_ fileName: String) async throws -> Int64 {
            let image = try #require(try await catalog.allImages().first { $0.fileName == fileName })
            let versions = try await catalog.versions(ofImage: try #require(image.id))
            return try #require(versions.first { $0.isDefault }?.id)
        }

        func job(bound: Duration = .seconds(60), concurrency: Int = 2) -> PhotoLibraryPublishJob {
            var job = PhotoLibraryPublishJob(catalog: catalog, renderer: ExportRenderer(), destination: library,
                                             endingBound: bound, concurrency: concurrency, temporaryRoot: temporary)
            job.interruptedDelays = [.zero, .zero]
            return job
        }

        func makeRun(_ versionIDs: [Int64], settings: ExportSettings = ExportSettings(), description: String? = nil,
                     videos: Int = 0) async throws -> PublishRun {
            var items: [PublishItem] = []
            for id in versionIDs {
                let details = try #require(try await catalog.details(forVersion: id))
                items.append(PublishItem(versionID: id, name: details.image.fileName, album: false, stacking: false))
            }
            return PublishRun(service: PhotoLibraryPublishing.service(named: "Apple Photos"),
                              choices: PublishChoices(settings: settings, stacking: false), description: description,
                              items: items, videos: videos)
        }

        func records(_ versionIDs: [Int64]) async throws -> [Int64: [RemotePublicationRecord]] {
            try await catalog.publications(provider: .applePhotos, address: PhotoLibraryPublishing.address,
                                           versionIDs: versionIDs)
        }

        var temporaryIsEmpty: Bool {
            ((try? FileManager.default.contentsOfDirectory(atPath: temporary.path)) ?? []).isEmpty
        }
    }

    static func fixture(_ root: URL, files: [String] = ["a.jpg", "b.jpg", "c.jpg"],
                        access: PhotoLibraryAccess = .authorized, offset: String? = nil) async throws -> Fixture {
        let folder = root.appending(path: "Shoot")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (index, name) in files.enumerated() {
            let url = folder.appending(path: name)
            if name.uppercased().hasSuffix(".DNG") {
                try SyntheticDNG.write(to: url, options: .init(width: 300, height: 200, seed: UInt64(index + 1)))
            } else {
                var exif = SyntheticImages.Exif(dateTimeOriginal: "2024:05:0\(index + 1) 10:00:00", offsetTimeOriginal: offset)
                exif.latitude = 45.5
                exif.longitude = -122.6
                try SyntheticImages.writeJPEG(to: url, width: 160, height: 120, seed: UInt64(index + 1), exif: exif)
            }
        }
        let catalog = try Catalog.makeInMemory()
        _ = try await Importer(catalog: catalog, metadataReader: ImageIOMetadataReader()).importFolder(folder)
        return Fixture(root: root, folder: folder, catalog: catalog, library: FakePhotoLibrary(access: access),
                       temporary: root.appending(path: "Temporary"))
    }

    /// A deadline the test opens: the ending's wait returns only then.
    final class Deadline: Sendable {
        private let gate = FirstAnswer<Bool>()
        func wait() async { _ = await gate.value() }
        func open() { gate.resolve(true) }
    }

    static func properties(_ data: Data) throws -> [CFString: Any] {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        return try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }

    // MARK: Adding (R2, R3, R6, R13)

    @Test("Targets follow Export: one file per photo, pair and copy, each the export's bytes and name, added and recorded (AC2, AC3, AC5, R6, AC12)")
    func addsAsExported() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root, files: ["a.jpg", "p.DNG", "p.jpg"])
            let a = try await f.version("a.jpg")
            let copy = try await f.catalog.duplicateVersion(id: a)
            // As the sheet resolves them: the pair once from its raw, the copy on its own, a video left out and counted.
            var items = try await f.catalog.libraryItems(matching: LibraryFilter(groupsPairs: true))
            let video = CatalogItem(versionID: 999, imageID: 999, volumeID: items[0].volumeID, rating: .unrated, flag: .none,
                                    colorLabel: .none, contentHash: "", editStackHash: "", relativePath: "Shoot/clip.mov",
                                    pixelWidth: 1920, pixelHeight: 1080, orientation: 1)
            items.append(video)
            let resolved = ExportTargets.resolve(items)
            let raw = try await f.version("p.DNG")
            #expect(resolved.videos == 1)
            #expect(Set(resolved.versionIDs) == [a, try #require(copy.id), raw])
            var settings = ExportSettings()
            settings.metadata = .all
            let run = try await f.makeRun(resolved.versionIDs, settings: settings, description: "Typed", videos: resolved.videos)
            let ended = await f.job().run(run)
            #expect(ended.ending == .completed)
            #expect(ended.counts.published == 3 && ended.counts.videos == 1)
            let adds = f.library.adds
            #expect(adds.count == 3)
            // One status read, then only adds; never a request in a run (the sheet asked before it,
            // design §3.5; the read is code review C1's).
            #expect(f.library.calls.first == .status && f.library.requests == 0)
            #expect(f.library.calls.dropFirst().allSatisfy { if case .add = $0 { true } else { false } })
            // Each add is the bytes and name of an export with the same settings and description.
            let exportItems = try await ExportJob(catalog: f.catalog, renderer: ExportRenderer()).items(for: resolved.versionIDs)
            for (index, item) in exportItems.enumerated() {
                let rendered = try #require(adds.first { $0.request.fileName == ExportNaming.fileName(
                    for: item.templateContext(sequence: index + 1, exportDate: run.startedAt), settings: settings) })
                let exported = root.appending(path: "export-\(index)-\(rendered.request.fileName)")
                try ExportRenderer().export(source: item.sourceURL, stack: item.details.version.decodedEditStack(),
                                            values: PublishJob.values(item.values, description: "Typed"),
                                            settings: settings, to: exported, replacing: false, hdr: false)
                #expect(rendered.data == (try Data(contentsOf: exported)), "\(rendered.request.fileName)")
                // A rendered temporary file, never the original (R13).
                #expect(rendered.request.file.path.hasPrefix(f.temporary.path))
                #expect(rendered.request.file != item.sourceURL)
            }
            // Each add is recorded with the identifier Photos gave, the fixed address and no server.
            let records = try await f.records(resolved.versionIDs)
            #expect(records.count == 3)
            for record in records.values.flatMap({ $0 }) {
                #expect(record.provider == .applePhotos && record.address == PhotoLibraryPublishing.address)
                #expect(record.serviceId == nil && record.answer == .created)
                #expect(adds.contains { $0.identifier == record.remoteId })
            }
            #expect(f.temporaryIsEmpty)
            // Removing a photo from the library removes its records (R6).
            _ = try await f.catalog.removePhotos(versionIDs: [raw])
            #expect(try await f.records([raw]).isEmpty)
        }
    }

    @Test("Each level's file reaches Photos with its tags; a date is set only where the file has none, the moment when its offset is known (AC7, AC8, RI-b)")
    func metadataLevels() async throws {
        for offset in [nil, "+02:00"] as [String?] {
            try await RepositoryFiles.withTemporaryDirectory { root in
                let f = try await Self.fixture(root, files: ["a.jpg"], offset: offset)
                let a = try await f.version("a.jpg")
                let image = try #require(try await f.catalog.allImages().first)
                #expect(image.captureOffsetSeconds == (offset == nil ? nil : 7200))
                for level in [ExportSettings.Metadata.all, .noLocation, .copyright, .none] {
                    var settings = ExportSettings()
                    settings.metadata = level
                    let before = f.library.adds.count
                    _ = await f.job().run(try await f.makeRun([a], settings: settings))
                    let add = try #require(f.library.adds.dropFirst(before).first)
                    let properties = try Self.properties(add.data)
                    let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
                    let hasDate = exif?[kCGImagePropertyExifDateTimeOriginal] != nil
                    let hasPlace = properties[kCGImagePropertyGPSDictionary] != nil
                    switch level {
                    case .all:
                        #expect(hasDate && hasPlace, "\(level)")
                    case .noLocation:
                        #expect(hasDate && !hasPlace, "\(level)")
                    case .copyright, .none:
                        #expect(!hasDate && !hasPlace, "\(level)")
                    }
                    let date = add.request.creationDate.map(PublishUploadBody.isoUTC)
                    switch (level, offset) {
                    case (.all, _), (.noLocation, _):
                        #expect(date == nil, "\(level)")
                    case (_, nil):
                        // 10:00 with no offset: #28's rule, the wall-clock time labelled UTC.
                        #expect(date == "2024-05-01T10:00:00.000Z", "\(level)")
                        #expect(add.request.creationDate == PublishJob.uploadDate(
                            captureDate: image.captureDate, offsetSeconds: nil, modifiedAt: image.modifiedAt, timeZone: .gmt))
                    case (_, _?):
                        // 10:00 at UTC+2: that moment, 08:00Z.
                        #expect(date == "2024-05-01T08:00:00.000Z", "\(level)")
                        #expect(add.request.creationDate == image.captureDate)
                    }
                }
            }
        }
    }

    // MARK: Records before the next add, and Stop (R6, R10)

    @Test("Each add is recorded before the next starts; a Stop with an add in hand records it if Photos answers in time (AC5, AC9)")
    func stopRecordsTheAddInHand() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root)
            let a = try await f.version("a.jpg"), b = try await f.version("b.jpg"), c = try await f.version("c.jpg")
            f.library.enqueue([.accept, .hold])
            var job = f.job()
            let deadline = Deadline()
            job.waitForEndingDeadline = { _ in await deadline.wait() }
            let task = Task { await job.run(try await f.makeRun([a, b, c])) }
            await f.library.waitForHeldAdd()
            // b is in Photos' hands: a's record is already there, b's is not.
            #expect(try await f.records([a, b, c]).keys.sorted() == [a])
            task.cancel()
            f.library.releaseHeld()
            let ended = try await task.value
            #expect(ended.ending == .stopped(.stopped))
            #expect(ended.items.map(\.isAccepted) == [true, true, false])
            #expect(try await f.records([a, b, c]).keys.sorted() == [a, b])
            // c was never handed over.
            #expect(f.library.adds.count == 2)
            #expect(ended.counts.published == 2 && ended.counts.notPublished == 1)
            #expect(f.temporaryIsEmpty)
            // The ending's deadline wait, asked for by the Stop, ends too.
            deadline.open()
        }
    }

    @Test("An add not answered by the ending's deadline is not recorded and counts as not published (R10, RI-3, AC9)")
    func stopGivesUpAtTheDeadline() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root)
            let a = try await f.version("a.jpg"), b = try await f.version("b.jpg")
            f.library.enqueue([.hold])
            var job = f.job()
            let deadline = Deadline()
            let asked = FirstAnswer<Bool>()
            job.waitForEndingDeadline = { _ in
                asked.resolve(true)
                await deadline.wait()
            }
            let progress = ReportBox<[PublishProgress]>([])
            let task = Task { await job.run(try await f.makeRun([a, b]), progress: { p in progress.mutate { $0.append(p) } }) }
            await f.library.waitForHeldAdd()
            task.cancel()
            // The ending waits for the add in hand, saying so, until the deadline.
            _ = await asked.value()
            deadline.open()
            let ended = try await task.value
            #expect(progress.value.contains { $0.phase == .ending && $0.awaitsAnswer })
            #expect(ended.ending == .stopped(.stopped))
            #expect(ended.items.allSatisfy { $0.upload == .pending })
            #expect(ended.counts.notPublished == 2 && ended.counts.published == 0)
            // Photos answering after the deadline changes nothing (RI-3).
            f.library.releaseHeld()
            #expect(try await f.records([a, b]).isEmpty)
            #expect(f.library.adds.count == 1)
            #expect(f.temporaryIsEmpty)
        }
    }

    // MARK: Failures and Retry Failed (R11, R12)

    @Test("Two failed photos are listed with reasons; Retry Failed adds only those two, with the run's settings (AC10)")
    func retryFailed() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root, files: ["a.jpg", "b.jpg", "c.jpg", "d.jpg"])
            let ids = [try await f.version("a.jpg"), try await f.version("b.jpg"), try await f.version("c.jpg"),
                       try await f.version("d.jpg")]
            f.library.enqueue([.accept, .fail(.invalidFile("Unsupported")), .fail(.notEnoughSpace)])
            var settings = ExportSettings()
            settings.metadata = .copyright
            let first = await f.job().run(try await f.makeRun(ids, settings: settings))
            #expect(first.ending == .completed)
            #expect(first.counts.published == 2 && first.counts.failed == 2)
            #expect(first.items[1].failures == [.photoLibrary(.invalidFile("Unsupported"))])
            #expect(first.items[2].failures == [.photoLibrary(.notEnoughSpace)])
            #expect(first.retryCandidates == [ids[1], ids[2]])
            let before = f.library.adds.count
            let retried = try #require(await f.job().retry(first).ended(stopAsked: false))
            #expect(f.library.adds.count == before + 2)
            #expect(f.library.adds.dropFirst(before).map(\.request.fileName) == ["b.jpg", "c.jpg"])
            // The run's settings: Copyright and contact only sets the date.
            #expect(f.library.adds.dropFirst(before).allSatisfy { $0.request.creationDate != nil })
            #expect(retried.counts.published == 4 && retried.counts.failed == 0 && retried.hasBeenRetried)
            #expect(try await f.records(ids).values.map(\.count) == [1, 1, 1, 1])
            // The run and the retry each read access once and asked nothing: it was granted.
            #expect(f.library.requests == 0 && f.library.statusReads == 2)
        }
    }

    @Test("Access and library errors stop the run; space, invalid file and other errors fail one photo (R12, AC11)")
    func errorOutcomes() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root)
            let ids = [try await f.version("a.jpg"), try await f.version("b.jpg"), try await f.version("c.jpg")]
            for stop in PhotoLibraryStop.allCases {
                f.library.enqueue([.accept, .fail(PhotoLibraryFailure(stop))])
                let before = f.library.adds.count
                let ended = await f.job().run(try await f.makeRun(ids))
                #expect(ended.ending == .stopped(.photoLibrary(stop)), "\(stop)")
                #expect(ended.items[1].failures == [.photoLibrary(PhotoLibraryFailure(stop))], "\(stop)")
                #expect(ended.items[2].upload == .pending, "\(stop): not sent after the stop")
                #expect(f.library.adds.count == before + 2, "\(stop)")
                // After a fault, Retry Failed covers the failed and the unreached.
                #expect(ended.retryCandidates == [ids[1], ids[2]], "\(stop)")
            }
            for failure in [PhotoLibraryFailure.notEnoughSpace, .invalidFile(nil), .other("Odd")] {
                f.library.enqueue([.fail(failure)])
                let ended = await f.job().run(try await f.makeRun(ids))
                #expect(ended.ending == .completed, "\(failure)")
                #expect(ended.items[0].failures == [.photoLibrary(failure)], "\(failure)")
                #expect(ended.counts.published == 2, "\(failure)")
            }
            #expect(f.temporaryIsEmpty)
        }
    }

    @Test("An interrupted add is tried again up to the bound, then fails that photo (R12, AC11)")
    func interrupted() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root, files: ["a.jpg", "b.jpg"])
            let a = try await f.version("a.jpg"), b = try await f.version("b.jpg")
            let job = f.job()
            // Once, then fine: published, one record.
            f.library.enqueue([.fail(.interrupted)])
            var ended = await job.run(try await f.makeRun([a]))
            #expect(ended.counts.published == 1 && f.library.adds.count == 2)
            #expect(try await f.records([a])[a]?.count == 1)
            // Every try interrupted: the first and the bound's two more, then failed; b goes on.
            f.library.enqueue(Array(repeating: .fail(.interrupted), count: 1 + job.interruptedDelays.count))
            let before = f.library.adds.count
            ended = await job.run(try await f.makeRun([a, b]))
            #expect(ended.items[0].failures == [.photoLibrary(.interrupted)])
            #expect(ended.items[1].isAccepted && ended.ending == .completed)
            #expect(f.library.adds.count == before + 3 + 1)
        }
    }

    @Test("Retry Failed checks access first: denied ends it at the check, never asked is asked once (AC4, design §6.3)")
    func retryChecksAccess() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root, files: ["a.jpg", "b.jpg"])
            let a = try await f.version("a.jpg"), b = try await f.version("b.jpg")
            f.library.enqueue([.accept, .fail(.accessDenied)])
            let first = await f.job().run(try await f.makeRun([a, b]))
            #expect(first.ending == .stopped(.photoLibrary(.accessDenied)))
            // Still off: the retry stops at its check, adds nothing and asks nothing.
            f.library.access = .denied
            let adds = f.library.adds.count
            let outcome = await f.job().retry(first)
            guard case .checkStopped(let checked) = outcome else {
                Issue.record("expected a stop at the check, got \(outcome)")
                return
            }
            // A Stop asked before the app acted on it wins (D-10).
            #expect(outcome.ended(stopAsked: true) == nil)
            #expect(checked.ending == .stopped(.photoLibrary(.accessDenied)) && !checked.hasBeenRetried)
            #expect(f.library.adds.count == adds && f.library.requests == 0)
            // Reset in System Settings: the retry asks once, is granted, and adds only b.
            f.library.access = .notDetermined
            f.library.setRequestAnswer(.authorized)
            let retried = try #require(await f.job().retry(checked).ended(stopAsked: false))
            #expect(f.library.requests == 1)
            #expect(retried.ending == .completed && retried.counts.published == 2)
            #expect(f.library.adds.dropFirst(adds).map(\.request.fileName) == ["b.jpg"])
        }
    }

    @Test("A Stop during a retry's access check calls it off: the run stays as it was (design §5, publishing D-10)")
    func retryCalledOff() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root, files: ["a.jpg"])
            let a = try await f.version("a.jpg")
            f.library.enqueue([.fail(.notEnoughSpace)])
            let first = await f.job().run(try await f.makeRun([a]))
            f.library.access = .notDetermined
            f.library.setRequestAnswer(nil)
            let job = f.job()
            let task = Task { await job.retry(first) }
            await f.library.waitForHeldRequest()
            task.cancel()
            // The prompt answered later has no effect on the run (design §5).
            f.library.answerRequest(.authorized)
            let outcome = await task.value
            guard case .calledOff = outcome else {
                Issue.record("expected the retry called off, got \(outcome)")
                return
            }
            #expect(f.library.adds.count == 1)
        }
    }

    // MARK: Skip or New Copy (R7, R20)

    @Test("Published before: every photo with an Apple Photos record is asked about, edited or not; Immich's records don't count (AC6, AC19, RI-a)")
    func publishedBefore() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root)
            let a = try await f.version("a.jpg"), b = try await f.version("b.jpg"), c = try await f.version("c.jpg")
            #expect(try await PhotoLibraryPublishing.publishedBefore([a, b, c], catalog: f.catalog).isEmpty)
            // An Immich record for c is Immich's alone.
            _ = try await f.catalog.recordPublication(RemotePublicationRecord(
                address: "https://home.example", remoteId: "immich-asset", versionId: c, serviceId: nil, answer: .created,
                pictureDigest: "x", metadataDigest: "x", fileDigest: "x"))
            _ = await f.job().run(try await f.makeRun([a, b]))
            #expect(try await PhotoLibraryPublishing.publishedBefore([a, b, c], catalog: f.catalog) == [a, b])
            #expect(try await f.catalog.publications(address: "https://home.example", versionIDs: [a, b, c]).keys.sorted() == [c])
            // Re-edited since: still asked about, as Immich asks about any recorded photo (owner ruling RI-a).
            let before = try #require(try await f.records([b])[b]?.first?.pictureDigest)
            try await f.catalog.setEditStack(PublishJobTests.edit(0.4), forVersion: b, historyLabel: "Exposure")
            let items = try await ExportJob(catalog: f.catalog, renderer: ExportRenderer()).items(for: [b])
            #expect(PublishJob.pictureDigest(try #require(items.first), settings: ExportSettings()) != before)
            #expect(try await PhotoLibraryPublishing.publishedBefore([a, b, c], catalog: f.catalog) == [a, b])
            // New Copy adds a second photo and a second record for a.
            _ = await f.job().run(try await f.makeRun([a]))
            #expect(try await f.records([a])[a]?.count == 2)
            let ids = try #require(try await f.records([a])[a]).map(\.remoteId)
            #expect(Set(ids).count == 2)
            #expect(try await PhotoLibraryPublishing.publishedBefore([a], catalog: f.catalog) == [a])
        }
    }

    // MARK: Access read again when a run starts (R5, code review C1)

    @Test("Access off when a run starts (turned off while the question was up) stops it before anything is rendered, sent or asked (R5, C1)")
    func runReadsAccessFirst() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root, files: ["a.jpg", "b.jpg"])
            let a = try await f.version("a.jpg"), b = try await f.version("b.jpg")
            let expected: [(PhotoLibraryAccess, PhotoLibraryStop)] = [
                (.denied, .accessDenied), (.restricted, .accessRestricted),
                // Reset meanwhile: only Publish asks, so a run doesn't.
                (.notDetermined, .accessDenied),
            ]
            for (access, stop) in expected {
                f.library.access = access
                let reads = f.library.statusReads
                var job = f.job()
                let started = ReportBox(false)
                job.beforeFirstPhoto = { started.mutate { $0 = true } }
                let reports = ReportBox<[PublishProgress]>([])
                let ended = await job.run(try await f.makeRun([a, b])) { report in reports.mutate { $0.append(report) } }
                let progress = reports.value
                #expect(ended.ending == .stopped(.photoLibrary(stop)), "\(access)")
                #expect(ended.endedAt != nil, "\(access)")
                #expect(ended.items.allSatisfy { $0.upload == .pending }, "\(access): not published")
                #expect(ended.retryCandidates == [a, b], "\(access)")
                #expect(!started.value && progress.isEmpty, "\(access): nothing rendered")
                #expect(f.library.statusReads == reads + 1 && f.library.requests == 0, "\(access)")
                #expect(f.library.adds.isEmpty, "\(access)")
            }
            #expect(try await f.records([a, b]).isEmpty)
            #expect(f.temporaryIsEmpty)
            // On again: the same run goes ahead.
            f.library.access = .authorized
            let ended = await f.job().run(try await f.makeRun([a, b]))
            #expect(ended.ending == .completed && ended.counts.published == 2)
        }
    }

    // MARK: Accepted with no identifier (code review C2)

    @Test("An add Photos accepted without an identifier counts as added and is recorded; Retry Failed never adds it again (C2)")
    func acceptedWithoutIdentifier() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await Self.fixture(root, files: ["a.jpg", "b.jpg"])
            let a = try await f.version("a.jpg"), b = try await f.version("b.jpg")
            f.library.enqueue([.acceptWithoutIdentifier, .fail(.notEnoughSpace)])
            let first = await f.job().run(try await f.makeRun([a, b]))
            #expect(first.ending == .completed)
            #expect(first.items[0].isAccepted && first.items[0].failures.isEmpty)
            #expect(first.counts.published == 1 && first.counts.failed == 1)
            let record = try #require(try await f.records([a])[a]?.first)
            #expect(record.remoteId.hasPrefix("unidentified:"))
            #expect(f.library.adds[0].identifier == nil)
            // Asked about on a later publish, like any recorded photo.
            #expect(try await PhotoLibraryPublishing.publishedBefore([a, b], catalog: f.catalog) == [a])
            // Retry Failed covers b only: a is in Photos already.
            #expect(first.retryCandidates == [b])
            let before = f.library.adds.count
            let retried = try #require(await f.job().retry(first).ended(stopAsked: false))
            #expect(f.library.adds.dropFirst(before).map(\.request.fileName) == ["b.jpg"])
            #expect(retried.counts.published == 2)
            // Two such adds get two records: their placeholders differ.
            f.library.enqueue([.acceptWithoutIdentifier, .acceptWithoutIdentifier])
            _ = await f.job().run(try await f.makeRun([a, b]))
            let all = try await f.records([a, b]).values.flatMap { $0 }.map(\.remoteId)
            #expect(Set(all).count == all.count)
        }
    }
}

/// A value behind a lock, for collecting reports from the job's tasks.
final class ReportBox<Value: Sendable>: Sendable {
    private let lock: Mutex<Value>

    init(_ value: Value) { lock = Mutex(value) }

    var value: Value { lock.withLock { $0 } }

    func mutate(_ body: (inout Value) -> Void) { lock.withLock { body(&$0) } }
}
