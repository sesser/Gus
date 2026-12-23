import Foundation
import PhotoFixtures
import Synchronization
import Testing
@testable import PhotoCore

@Suite("Copying imports")
struct CopyImportTests {
    /// A card: DCIM/100TEST with a.JPG, b.DNG + b.JPG, c.HEIC, taken on 2024-05-01.
    /// (ImageIO does not open synthetic DNGs much smaller than 400 × 300.)
    private func makeCard(_ root: URL) throws -> URL {
        let folder = root.appending(path: "CARD/DCIM/100TEST")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let date = "2024:05:01 10:00:00"
        try SyntheticImages.writeJPEG(to: folder.appending(path: "a.JPG"), width: 64, height: 48, seed: 1,
                                      exif: .init(dateTimeOriginal: date))
        try SyntheticDNG.write(to: folder.appending(path: "b.DNG"), options: .init(width: 400, height: 300, seed: 2,
                                                                                   dateTimeOriginal: date))
        try SyntheticImages.writeJPEG(to: folder.appending(path: "b.JPG"), width: 64, height: 48, seed: 3,
                                      exif: .init(dateTimeOriginal: date))
        guard let image = SyntheticImages.makeImage(width: 64, height: 48, seed: 4) else { throw CocoaError(.fileWriteUnknown) }
        try SyntheticImages.write(image, to: folder.appending(path: "c.HEIC"), type: .heic, exif: .init(dateTimeOriginal: date))
        return root.appending(path: "CARD")
    }

    private func scan(_ card: URL, _ catalog: Catalog, hasher: any ContentHasher = SHA256ContentHasher()) async throws -> [SourceShot] {
        let shots = try await SourceScanner.scan(card, reader: ImageIOMetadataReader())
        return try await SourceScanner.markDuplicates(in: shots, catalog: catalog, hasher: hasher)
    }

    @Test func shotsGroupPairsAndOnlySizeMatchesAreHashed() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = try makeCard(root)
            let catalog = try Catalog.makeInMemory()
            // a.JPG is already in the library, imported from elsewhere.
            let elsewhere = root.appending(path: "Elsewhere")
            try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: card.appending(path: "DCIM/100TEST/a.JPG"), to: elsewhere.appending(path: "a.jpg"))
            _ = try await Importer(catalog: catalog, metadataReader: ImageIOMetadataReader()).importFolder(elsewhere)

            let hasher = CountingHasher()
            let shots = try await scan(card, catalog, hasher: hasher)
            #expect(shots.map { $0.files.map(\.name) } == [["a.JPG"], ["b.DNG", "b.JPG"], ["c.HEIC"]])
            #expect(shots.map(\.isDuplicate) == [true, false, false])
            #expect(hasher.hashed == 1)
        }
    }

    @Test func copiesVerifiesAndCatalogsWithTemplates() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = try makeCard(root)
            let library = root.appending(path: "Photos")
            let catalog = try Catalog.makeInMemory()
            let shots = try await scan(card, catalog)
            let options = CopyImportOptions(destination: library,
                                            template: ImportTemplate(folder: "{capture:yyyy}/{capture:yyyy-MM-dd} {job}",
                                                                     fileName: "{job}-{seq:3}"),
                                            jobCode: "Smith", firstCounter: 7)
            let result = try await CopyImporter(catalog: catalog).run(shots: shots, sourceRoot: card, options: options)
            #expect(result.failures.isEmpty)
            #expect(result.copied == 4 && result.alreadyAtDestination == 0)
            #expect(result.nextCounter == 10)
            #expect(result.project?.name == "2024-05-01 Smith")
            #expect(Set(result.verifiedSources.map(\.url.lastPathComponent)) == ["a.JPG", "b.DNG", "b.JPG", "c.HEIC"])

            let folder = library.appending(path: "2024/2024-05-01 Smith")
            let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
            #expect(names == ["Smith-001.JPG", "Smith-002.DNG", "Smith-002.JPG", "Smith-003.HEIC"])
            // Copies are byte-identical, keep the original dates, and the pair pairs again.
            let original = card.appending(path: "DCIM/100TEST/b.DNG")
            let copy = folder.appending(path: "Smith-002.DNG")
            #expect(try Data(contentsOf: copy) == Data(contentsOf: original))
            let dates = try [original, copy].map { try $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
            #expect(abs(try #require(dates[0]).timeIntervalSince(try #require(dates[1]))) < 0.001)
            let items = try await catalog.libraryItems(matching: LibraryFilter(scope: .project(result.project!.id!)))
            #expect(items.map(\.fileName) == ["Smith-001.JPG", "Smith-002.DNG", "Smith-003.HEIC"])
            #expect(items[1].representsPair)
            #expect(try await catalog.lastImportRun()?.sourcePath == card.path)
            // The card is untouched.
            #expect(FileManager.default.fileExists(atPath: original.path))

            // Importing the card again finds everything in the library.
            #expect(try await scan(card, catalog).allSatisfy(\.isDuplicate))
        }
    }

    @Test func nameClashesGetSuffixesForTheWholeShot() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = try makeCard(root)
            let library = root.appending(path: "Photos")
            let folder = library.appending(path: "in")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // A different b.DNG is there already; an identical c.HEIC too.
            try Data("other".utf8).write(to: folder.appending(path: "b.DNG"))
            try FileManager.default.copyItem(at: card.appending(path: "DCIM/100TEST/c.HEIC"), to: folder.appending(path: "c.HEIC"))
            let catalog = try Catalog.makeInMemory()
            let result = try await CopyImporter(catalog: catalog).run(
                shots: try await scan(card, catalog), sourceRoot: card,
                options: CopyImportOptions(destination: library, template: ImportTemplate(folder: "in", fileName: "{name}")))
            #expect(result.copied == 3 && result.alreadyAtDestination == 1)
            let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
            #expect(names == ["a.JPG", "b-1.DNG", "b-1.JPG", "b.DNG", "c.HEIC"])
            #expect(result.verifiedSources.count == 4)
        }
    }

    @Test func importMetadataExpandsTokensAndAlwaysWritesSidecars() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = try makeCard(root)
            let library = root.appending(path: "Photos")
            let catalog = try Catalog.makeInMemory()
            let sidecars = SidecarSync(catalog: catalog, metadataReader: ImageIOMetadataReader())
            let preset = SidecarValues(creator: "Pat Doe", rights: "© {capture:yyyy} Pat Doe", usageTerms: "Ask first",
                                       contact: CreatorContact(email: "pat@example.com"))
            let result = try await CopyImporter(catalog: catalog, sidecars: sidecars).run(
                shots: try await scan(card, catalog), sourceRoot: card,
                options: CopyImportOptions(destination: library, template: ImportTemplate(folder: "in", fileName: "{name}"),
                                           metadata: preset))
            let image = try #require(try await catalog.allImages().first { $0.fileName == "a.JPG" })
            #expect(image.artist == "Pat Doe" && image.copyright == "© 2024 Pat Doe" && image.usageTerms == "Ask first")
            #expect(result.insertedVersionIDs.count == 4)
            let folder = library.appending(path: "in")
            let sidecar = try SidecarFiles.read(folder.appending(path: "a.xmp")).values
            #expect(sidecar.rights == "© 2024 Pat Doe" && sidecar.contact?.email == "pat@example.com")
            // One sidecar for the pair.
            #expect(FileManager.default.fileExists(atPath: folder.appending(path: "b.xmp").path))
            #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "b.JPG.xmp").path))
            #expect(try await !catalog.hasQueuedSidecarWork())
        }
    }

    @Test func withoutACatalogCopiesOnlyAndWritesPresetSidecars() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = try makeCard(root)
            let destination = root.appending(path: "Photos")
            let folder = destination.appending(path: "in")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // Another app already has a sidecar where c's would go.
            _ = try SidecarFiles.write(SidecarValues(creator: "Someone else"), previous: nil, to: folder.appending(path: "c.xmp"))
            let shots = try await SourceScanner.scan(card, reader: ImageIOMetadataReader())
            let preset = SidecarValues(creator: "Pat Doe", rights: "© {capture:yyyy} Pat Doe")
            let result = try await CopyImporter(catalog: nil).run(
                shots: shots, sourceRoot: card,
                options: CopyImportOptions(destination: destination, template: ImportTemplate(folder: "in", fileName: "{name}"),
                                           metadata: preset))
            #expect(result.failures.isEmpty && result.copied == 4)
            #expect(result.project == nil && result.insertedVersionIDs.isEmpty)
            #expect(result.verifiedSources.count == 4)
            let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
            #expect(names == ["a.JPG", "a.xmp", "b.DNG", "b.JPG", "b.xmp", "c.HEIC", "c.xmp"])
            let sidecar = try SidecarFiles.read(folder.appending(path: "a.xmp")).values
            #expect(sidecar.creator == "Pat Doe" && sidecar.rights == "© 2024 Pat Doe")
            #expect(try SidecarFiles.read(folder.appending(path: "c.xmp")).values.creator == "Someone else")
        }
    }

    @Test func onlyVerifiedSourcesAreDeleted() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = try makeCard(root)
            let catalog = try Catalog.makeInMemory()
            let shots = try await scan(card, catalog)
            let result = try await CopyImporter(catalog: catalog).run(
                shots: [shots[1]], sourceRoot: card, options: CopyImportOptions(destination: root.appending(path: "Photos")))
            #expect(CopyImporter.deleteSources(result.verifiedSources).isEmpty)
            let left = try FileManager.default.contentsOfDirectory(atPath: card.appending(path: "DCIM/100TEST").path).sorted()
            #expect(left == ["a.JPG", "c.HEIC"])
        }
    }

    // MARK: Ending early, and duplicates (issue #398)

    /// The files under `folder`, hidden ones included, by name, sorted.
    private func files(in folder: URL) -> [String] {
        (FileManager.default.enumerator(atPath: folder.path)?.allObjects ?? []).compactMap { $0 as? String }
            .filter { !((try? folder.appending(path: $0).resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false) }
            .map { ($0 as NSString).lastPathComponent }.sorted()
    }

    /// Runs an import that is expected to end early.
    private func interrupted(_ importer: CopyImporter, _ shots: [SourceShot], _ card: URL, _ options: CopyImportOptions,
                             progress: @escaping @Sendable (CopyImportProgress) -> Void) async throws -> CopyImportInterrupted {
        let task = Task { try await importer.run(shots: shots, sourceRoot: card, options: options, progress: progress) }
        return try await #require(throws: CopyImportInterrupted.self) { _ = try await task.value }
    }

    /// As Stop: cancels the import's task, whose thread progress is reported on.
    private static func stop(when condition: @escaping @Sendable (CopyImportProgress) -> Bool)
        -> @Sendable (CopyImportProgress) -> Void {
        { if condition($0) { withUnsafeCurrentTask { $0?.cancel() } } }
    }

    @Test func aStopCatalogsWhatWasCopiedAndTheNextImportTakesTheRest() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = try makeCard(root)
            let library = root.appending(path: "Photos")
            let catalog = try Catalog.makeInMemory()
            let importer = CopyImporter(catalog: catalog)
            var options = CopyImportOptions(destination: library, template: ImportTemplate(folder: "in", fileName: "{counter:3}"),
                                            firstCounter: 7)
            let end = try await interrupted(importer, try await scan(card, catalog), card, options,
                                            progress: Self.stop { $0.filesDone == 1 })
            #expect(end.isStop)
            #expect(files(in: library) == ["007.JPG"])
            #expect(try await catalog.allImages().map(\.fileName) == ["007.JPG"])
            #expect(end.result.copied == 1 && end.result.nextCounter == 8)

            let rest = try await scan(card, catalog)
            #expect(rest.map(\.isDuplicate) == [true, false, false])
            options.firstCounter = end.result.nextCounter
            let result = try await importer.run(shots: rest, sourceRoot: card, options: options)
            #expect(result.copied == 3 && result.duplicates == 0)
            #expect(files(in: library) == ["007.JPG", "008.DNG", "008.JPG", "009.HEIC"])
            #expect(try await catalog.allImages().map(\.fileName).sorted() == files(in: library))
        }
    }

    @Test func aStopInAPairFinishesThePair() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = try makeCard(root)
            let library = root.appending(path: "Photos")
            let catalog = try Catalog.makeInMemory()
            let options = CopyImportOptions(destination: library, template: ImportTemplate(folder: "in", fileName: "{seq:3}"))
            // Between b.DNG and b.JPG.
            _ = try await interrupted(CopyImporter(catalog: catalog), try await scan(card, catalog), card, options,
                                      progress: Self.stop { $0.filesDone == 2 })
            #expect(files(in: library) == ["001.JPG", "002.DNG", "002.JPG"])
            let items = try await catalog.libraryItems(matching: LibraryFilter())
            #expect(items.map(\.fileName).sorted() == ["001.JPG", "002.DNG"])
            #expect(items.filter(\.representsPair).count == 1)
        }
    }

    @Test func aStopWhileAFileIsReadLeavesNothingOfIt() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = try makeCard(root)
            let library = root.appending(path: "Photos")
            let catalog = try Catalog.makeInMemory()
            // The first bytes of b.DNG, with a.JPG done.
            let end = try await interrupted(CopyImporter(catalog: catalog), try await scan(card, catalog), card,
                                            CopyImportOptions(destination: library),
                                            progress: { progress in
                Self.stop { $0.filesDone == 1 && $0.currentName == "b.DNG" }(progress)
            })
            #expect(end.isStop)
            #expect(files(in: library) == ["a.JPG"])
            #expect(try await catalog.allImages().map(\.fileName) == ["a.JPG"])
        }
    }

    /// `isDuplicate` is asked between the reading and the check: a Stop there
    /// ends a check that may be interrupted, and lets the other finish.
    @Test(arguments: [true, false]) func aStopWhileACopyIsCheckedLeavesNothingOfIt(stoppable: Bool) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = try makeCard(root).appending(path: "DCIM/100TEST/a.JPG")
            let folder = root.appending(path: "Photos")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let copy = Task {
                try await CopyImporter.copyVerified(source, to: folder.appending(path: "a.JPG"), modifiedAt: Date(),
                                                    checksCancellation: stoppable) { _ in
                    withUnsafeCurrentTask { $0?.cancel() }
                    return false
                } progress: { _ in }
            }
            if stoppable {
                await #expect(throws: CancellationError.self) { _ = try await copy.value }
            } else {
                #expect(try await copy.value == CopyImporter.hash(of: source, uncached: false))
            }
            #expect(files(in: folder) == (stoppable ? [] : ["a.JPG"]))
        }
    }

    @Test func aStopStillWritesThePresetsSidecars() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = try makeCard(root)
            let library = root.appending(path: "Photos")
            let catalog = try Catalog.makeInMemory()
            let sidecars = SidecarSync(catalog: catalog, metadataReader: ImageIOMetadataReader())
            _ = try await interrupted(CopyImporter(catalog: catalog, sidecars: sidecars), try await scan(card, catalog), card,
                                      CopyImportOptions(destination: library, template: ImportTemplate(folder: "in", fileName: "{name}"),
                                                        metadata: SidecarValues(creator: "Pat Doe")),
                                      progress: Self.stop { $0.filesDone == 1 })
            #expect(files(in: library) == ["a.JPG", "a.xmp"])
            #expect(try SidecarFiles.read(library.appending(path: "in/a.xmp")).values.creator == "Pat Doe")
        }
    }

    @Test func aFailedCatalogWriteEndsTheImportWithNoStrayCopies() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = try makeCard(root)
            let library = root.appending(path: "Photos")
            let catalog = try Catalog.makeInMemory()
            let failures = SimulatedWriteFailures(catalog, count: 0)
            let end = try await interrupted(CopyImporter(catalog: catalog), try await scan(card, catalog), card,
                                            CopyImportOptions(destination: library)) { progress in
                if progress.currentName == "b.DNG" { failures.failAll() }
            }
            failures.stop()
            #expect(!end.isStop)
            #expect(files(in: library) == ["a.JPG"])
            #expect(try await catalog.allImages().map(\.fileName) == ["a.JPG"])
            #expect(end.result.verifiedSources.map(\.url.lastPathComponent) == ["a.JPG"])
        }
    }

    /// The card goes while b.DNG's turn comes: every later file fails and the
    /// run ends normally, or, when a name clash has it read the card outside a
    /// file's own copy, with an error.
    @Test(arguments: [false, true]) func aPulledCardKeepsWhatWasCopied(clash: Bool) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = try makeCard(root)
            let library = root.appending(path: "Photos")
            let folder = library.appending(path: "in")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let catalog = try Catalog.makeInMemory()
            let shots = try await scan(card, catalog)
            if clash {
                try Data(count: Int(shots[1].primary.size)).write(to: folder.appending(path: "b.DNG"))
            }
            let importer = CopyImporter(catalog: catalog)
            let options = CopyImportOptions(destination: library, template: ImportTemplate(folder: "in", fileName: "{name}"))
            let pull: @Sendable (CopyImportProgress) -> Void = {
                if $0.filesDone == 1 { try? FileManager.default.removeItem(at: card) }
            }
            if clash {
                let end = try await interrupted(importer, shots, card, options, progress: pull)
                #expect(!end.isStop && end.result.copied == 1)
            } else {
                let result = try await importer.run(shots: shots, sourceRoot: card, options: options, progress: pull)
                #expect(result.copied == 1 && result.failures.count == 3)
            }
            #expect(files(in: library) == (clash ? ["a.JPG", "b.DNG"] : ["a.JPG"]))
            #expect(try await catalog.allImages().map(\.fileName) == ["a.JPG"])
        }
    }

    /// Which reads fail, by position, and how; and whether that means the card
    /// has gone (QA Q1). Its folder is there all the time.
    @Test(arguments: [
        ([1, 2, 3], POSIXErrorCode.ENXIO, true),
        ([3], .ENXIO, true),
        ([2, 3], .EIO, true),
        // A damaged spot, with files read after it.
        ([1], .EIO, false),
        // The file's own trouble, also when it is the last.
        ([1], .EACCES, false),
        ([3], .EACCES, false),
        ([3], .ENOENT, false),
    ])
    func anImportIsCutOffOnlyWhenItsLastReadsFindNoCard(failing: [Int], code: POSIXErrorCode, cutOff: Bool) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = root.appending(path: "Card")
            try FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
            let names = ["0.JPG", "1.JPG", "2.JPG", "3.JPG"]
            for (index, name) in names.enumerated() {
                try SyntheticImages.writeJPEG(to: card.appending(path: name), width: 64, height: 48, seed: UInt64(index))
            }
            let unreadable = Set(failing.map { names[$0] })
            let importer = CopyImporter(catalog: nil) { url in
                // As `FileHandle` reports it.
                if unreadable.contains(url.lastPathComponent) {
                    throw CocoaError(.fileReadUnknown, userInfo: [
                        NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(code.rawValue)),
                    ])
                }
                return try FileHandle(forReadingFrom: url)
            }
            let shots = try await SourceScanner.scan(card, reader: ImageIOMetadataReader()).sorted { $0.primary.name < $1.primary.name }
            let result = try await importer.run(
                shots: shots, sourceRoot: card,
                options: CopyImportOptions(destination: root.appending(path: "Photos"), template: ImportTemplate(folder: "", fileName: "{name}")))
            #expect(result.failures.count == failing.count && result.copied == 4 - failing.count)
            #expect(result.wasCutOff == cutOff)
        }
    }

    /// A real one, forced off after its first photo. The folder it was mounted
    /// on stays, empty, as a card's does for a moment.
    @Test(.enabled(if: MemoryHeavy.MergeSafetyTests.canAttachFAT32, "hdiutil can't make or attach a FAT32 image here"))
    func aCardForcedOffCutsTheImportOff() async throws {
        try await offCooperativePool {
            try await RepositoryFiles.withTemporaryDirectory { root in
                let card = root.appending(path: "Card", directoryHint: .isDirectory)
                let image = root.appending(path: "card.dmg").path
                try FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
                try Self.hdiutil("create", "-size", "64m", "-fs", "MS-DOS FAT32", "-volname", "CAMERA", image)
                try Self.hdiutil("attach", "-nobrowse", "-mountpoint", card.path, image)
                defer { try? Self.hdiutil("detach", "-force", card.path) }
                for index in 0..<3 { try Data(repeating: UInt8(index), count: 5000).write(to: card.appending(path: "\(index).JPG")) }
                let result = try await CopyImporter(catalog: nil).run(
                    shots: try await SourceScanner.scan(card, reader: ImageIOMetadataReader()), sourceRoot: card,
                    options: CopyImportOptions(destination: root.appending(path: "Photos"), template: ImportTemplate(folder: "", fileName: "{name}"))) {
                    if $0.filesDone == 1, $0.filesImported == 1 { try? Self.hdiutil("detach", "-force", card.path) }
                }
                #expect(FileManager.default.fileExists(atPath: card.path))
                #expect(result.copied == 1 && result.failures.count == 2 && result.wasCutOff)
            }
        }
    }

    /// The destination drive forced off during the first file of a pair: the
    /// second one's error says "no permission", so only the volume tells
    /// (code review C11).
    @Test(.enabled(if: MemoryHeavy.MergeSafetyTests.canAttachFAT32, "hdiutil can't make or attach a FAT32 image here"))
    func aDestinationForcedOffCutsTheImportOff() async throws {
        try await offCooperativePool {
            try await RepositoryFiles.withTemporaryDirectory { root in
                let card = try makeCard(root)
                let drive = root.appending(path: "Drive", directoryHint: .isDirectory)
                let image = root.appending(path: "drive.dmg").path
                try FileManager.default.createDirectory(at: drive, withIntermediateDirectories: true)
                try Self.hdiutil("create", "-size", "64m", "-fs", "MS-DOS FAT32", "-volname", "DRIVE", image)
                try Self.hdiutil("attach", "-nobrowse", "-mountpoint", drive.path, image)
                defer { try? Self.hdiutil("detach", "-force", drive.path) }
                let pair = try await SourceScanner.scan(card, reader: ImageIOMetadataReader()).filter { $0.files.count == 2 }
                #expect(pair.count == 1)
                let result = try await CopyImporter(catalog: nil).run(
                    shots: pair, sourceRoot: card,
                    options: CopyImportOptions(destination: drive, template: ImportTemplate(folder: "in", fileName: "{name}"))) {
                    if $0.bytesDone > 0, $0.filesDone == 0 { try? Self.hdiutil("detach", "-force", drive.path) }
                }
                #expect(result.copied == 0 && result.failures.count == 2 && result.wasCutOff)
            }
        }
    }

    @Test func theSameContentTwiceIsCopiedOnceAndCounted() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = try makeCard(root)
            let source = card.appending(path: "DCIM/100TEST")
            let other = card.appending(path: "DCIM/101TEST")
            try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
            // a.JPG again beside it under another name, and in another folder under its own.
            try FileManager.default.copyItem(at: source.appending(path: "a.JPG"), to: source.appending(path: "a2.JPG"))
            try FileManager.default.copyItem(at: source.appending(path: "a.JPG"), to: other.appending(path: "a.JPG"))
            let library = root.appending(path: "Photos")
            let catalog = try Catalog.makeInMemory()
            let last = Mutex(CopyImportProgress())
            let result = try await CopyImporter(catalog: catalog).run(
                shots: try await scan(card, catalog), sourceRoot: card,
                options: CopyImportOptions(destination: library, template: ImportTemplate(folder: "in", fileName: "{seq:3}"))) { update in
                last.withLock { $0 = update }
            }
            #expect(result.duplicates == 2 && result.failures.isEmpty)
            // The importer's quit question says how many are copied and checked.
            let progress = last.withLock { $0 }
            #expect(progress.filesDone == 6 && progress.filesTotal == 6 && progress.filesImported == 4)
            // No gap in the numbers, and what counts is what the catalog has.
            #expect(files(in: library) == ["001.JPG", "002.DNG", "002.JPG", "003.HEIC"])
            #expect(result.imported == 4 && result.nextCounter == 4)
            #expect(try await catalog.allImages().count == result.imported)
            // Not copied, so not deleted with the originals; the first by path is the one imported.
            #expect(result.verifiedSources.count == 4)
            #expect(CopyImporter.deleteSources(result.verifiedSources).isEmpty)
            #expect(files(in: card) == ["a.JPG", "a2.JPG"])
            #expect(FileManager.default.fileExists(atPath: other.appending(path: "a.JPG").path))
        }
    }

    /// Under the same name in one folder, the second is found "already there".
    @Test func theSameNameAndContentTwiceIsOneImport() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = try makeCard(root)
            let other = card.appending(path: "DCIM/101TEST")
            try FileManager.default.copyItem(at: card.appending(path: "DCIM/100TEST"), to: other)
            let library = root.appending(path: "Photos")
            let catalog = try Catalog.makeInMemory()
            let result = try await CopyImporter(catalog: catalog).run(
                shots: try await scan(card, catalog), sourceRoot: card,
                options: CopyImportOptions(destination: library, template: ImportTemplate(folder: "in", fileName: "{name}")))
            #expect(result.imported == 4 && result.alreadyAtDestination == 0 && result.duplicates == 4)
            #expect(files(in: library) == ["a.JPG", "b.DNG", "b.JPG", "c.HEIC"])
            #expect(try await catalog.libraryItems(matching: LibraryFilter()).filter(\.representsPair).count == 1)
        }
    }

    /// A pair is compared file by file: only its known half is left out.
    @Test func aPairWithOneKnownFileBringsTheOther() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = try makeCard(root)
            let source = card.appending(path: "DCIM/100TEST")
            // Sorts before the pair.
            try FileManager.default.copyItem(at: source.appending(path: "b.JPG"), to: source.appending(path: "a-pick.JPG"))
            let library = root.appending(path: "Photos")
            let catalog = try Catalog.makeInMemory()
            let result = try await CopyImporter(catalog: catalog).run(
                shots: try await scan(card, catalog), sourceRoot: card,
                options: CopyImportOptions(destination: library, template: ImportTemplate(folder: "in", fileName: "{name}")))
            #expect(result.imported == 4 && result.duplicates == 1)
            #expect(files(in: library) == ["a-pick.JPG", "a.JPG", "b.DNG", "c.HEIC"])
            #expect(try await catalog.allImages().map(\.fileName).sorted() == files(in: library))
            #expect(!result.verifiedSources.contains { $0.url.lastPathComponent == "b.JPG" })
        }
    }

    /// The importer: the same rule within one import, and a pair whose RAW is
    /// left out still gives its JPEG the preset's sidecar.
    @Test func withoutACatalogTheSameContentIsCopiedOnceToo() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = try makeCard(root)
            let source = card.appending(path: "DCIM/100TEST")
            try FileManager.default.copyItem(at: source.appending(path: "b.DNG"), to: source.appending(path: "a-pick.DNG"))
            let destination = root.appending(path: "Photos")
            let result = try await CopyImporter(catalog: nil).run(
                shots: try await SourceScanner.scan(card, reader: ImageIOMetadataReader()), sourceRoot: card,
                options: CopyImportOptions(destination: destination, template: ImportTemplate(folder: "in", fileName: "{name}"),
                                           metadata: SidecarValues(creator: "Pat Doe")))
            #expect(result.copied == 4 && result.duplicates == 1 && result.verifiedSources.count == 4)
            #expect(files(in: destination) == ["a-pick.DNG", "a-pick.xmp", "a.JPG", "a.xmp", "b.JPG", "b.xmp", "c.HEIC", "c.xmp"])
        }
    }

    // MARK: Sources that are their own destination (code review C1)

    /// A folder whose photos already lie where the import would put them,
    /// also reached through a link: imported, and none may be deleted.
    @Test(arguments: [false, true], [false, true])
    func aSourceThatIsItsOwnDestinationIsNeverDeletable(cataloged: Bool, linked: Bool) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = root.appending(path: "Photos")
            try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: try makeCard(root).appending(path: "DCIM/100TEST"), to: library.appending(path: "in"))
            let link = root.appending(path: "Link")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: library)
            let source = (linked ? link : library).appending(path: "in")
            let catalog = cataloged ? try Catalog.makeInMemory() : nil
            let result = try await CopyImporter(catalog: catalog).run(
                shots: try await SourceScanner.scan(source, reader: ImageIOMetadataReader()), sourceRoot: source,
                options: CopyImportOptions(destination: library, template: ImportTemplate(folder: "in", fileName: "{name}")))
            #expect(result.imported == 4 && result.alreadyAtDestination == 4 && result.failures.isEmpty)
            #expect(result.verifiedSources.isEmpty && result.keptInPlace == 4)
            if let catalog { #expect(try await catalog.allImages().count == 4) }
        }
    }

    /// The RAW's name at the destination is a hard link to the one on the
    /// card: one file, so its card name is kept; its JPEG got a real copy.
    @Test func aHardLinkedHalfOfAPairIsNotDeletable() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = try makeCard(root)
            let library = root.appending(path: "Photos")
            let folder = library.appending(path: "in")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.linkItem(at: card.appending(path: "DCIM/100TEST/b.DNG"), to: folder.appending(path: "b.DNG"))
            let catalog = try Catalog.makeInMemory()
            let result = try await CopyImporter(catalog: catalog).run(
                shots: try await scan(card, catalog), sourceRoot: card,
                options: CopyImportOptions(destination: library, template: ImportTemplate(folder: "in", fileName: "{name}")))
            #expect(result.imported == 4)
            #expect(CopyImporter.deleteSources(result.verifiedSources).isEmpty)
            #expect(files(in: card) == ["b.DNG"])
            #expect(files(in: library) == ["a.JPG", "b.DNG", "b.JPG", "c.HEIC"])
        }
    }

    /// The template's name is another photo's, and the next free one is the source.
    @Test func aSourceFoundUnderAClashSuffixIsNotDeletable() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let folder = root.appending(path: "Photos/in")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try SyntheticImages.writeJPEG(to: folder.appending(path: "a.JPG"), width: 64, height: 48, seed: 1)
            try SyntheticImages.writeJPEG(to: folder.appending(path: "a-1.JPG"), width: 64, height: 48, seed: 2)
            let shots = try await SourceScanner.scan(folder, reader: ImageIOMetadataReader()).filter { $0.primary.name == "a-1.JPG" }
            let result = try await CopyImporter(catalog: nil).run(
                shots: shots, sourceRoot: folder,
                options: CopyImportOptions(destination: root.appending(path: "Photos"),
                                           template: ImportTemplate(folder: "in", fileName: "a")))
            #expect(result.alreadyAtDestination == 1 && result.verifiedSources.isEmpty)
            #expect(files(in: folder) == ["a-1.JPG", "a.JPG"])
        }
    }

    private static let ignoresCase = (try? FileManager.default.temporaryDirectory
        .resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]).volumeSupportsCaseSensitiveNames) == false

    @Test(.enabled(if: ignoresCase, "the temporary folder's volume tells case apart"))
    func aSourceWhoseNameDiffersOnlyInCaseIsNotDeletable() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let folder = root.appending(path: "Photos/in")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try SyntheticImages.writeJPEG(to: folder.appending(path: "PHOTO.JPG"), width: 64, height: 48, seed: 1)
            let result = try await CopyImporter(catalog: nil).run(
                shots: try await SourceScanner.scan(folder, reader: ImageIOMetadataReader()), sourceRoot: folder,
                options: CopyImportOptions(destination: root.appending(path: "Photos"),
                                           template: ImportTemplate(folder: "IN", fileName: "photo")))
            #expect(result.alreadyAtDestination == 1 && result.verifiedSources.isEmpty)
        }
    }

    /// The source's folder can't be read any more when the two are compared:
    /// not known to be two files, so not deletable.
    @Test func aSourceThatCannotBeComparedIsNotDeletable() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = try makeCard(root)
            let source = card.appending(path: "DCIM/100TEST")
            let folder = root.appending(path: "Photos/in")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: source.appending(path: "a.JPG"), to: folder.appending(path: "a.JPG"))
            let shots = try await SourceScanner.scan(card, reader: ImageIOMetadataReader()).filter { $0.primary.name == "a.JPG" }
            let options = CopyImportOptions(destination: root.appending(path: "Photos"),
                                            template: ImportTemplate(folder: "in", fileName: "{name}"))
            // As long as it can be compared, it is another file.
            let known = try await CopyImporter(catalog: nil).run(shots: shots, sourceRoot: card, options: options)
            #expect(known.alreadyAtDestination == 1 && known.verifiedSources.map(\.url) == shots.map(\.id))

            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: source.path) }
            let unknown = try await CopyImporter(catalog: nil).run(shots: shots, sourceRoot: card, options: options) {
                guard $0.currentName == "a.JPG" else { return }
                try? FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: source.path)
            }
            #expect(unknown.alreadyAtDestination == 1 && unknown.verifiedSources.isEmpty)
        }
    }

    /// What a mount says of itself decides whether two identifiers can be
    /// compared (C5). The two files here are different ones on one real volume.
    @Test(arguments: [
        // mounts of the source and the destination (nil: can't be read), and
        // whether they may be one file
        (("/Volumes/CARD", true), ("/", true), false),
        (("/", true), ("/", true), false),
        (("/Volumes/NAS", false), ("/Volumes/NAS", false), false),
        (("/Volumes/CARD", true), ("/Volumes/NAS", false), true),
        (("/Volumes/NAS", false), ("/", true), true),
        (("/Volumes/NAS", false), ("/Volumes/NAS-1", false), true),
        (nil, ("/", true), true),
        (("/", true), nil, true),
    ] as [((String, Bool)?, (String, Bool)?, Bool)])
    func twoMountsMayShowOneFileUnlessBothAreLocal(source: (String, Bool)?, destination: (String, Bool)?,
                                                   mayBeOne: Bool) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = try makeCard(root)
            let folder = root.appending(path: "Photos/in")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: card.appending(path: "DCIM/100TEST/a.JPG"), to: folder.appending(path: "a.JPG"))
            let importer = CopyImporter(catalog: nil, volumeOf: { url in
                (url.path.contains("/CARD/") ? source : destination).map { SameFile.Volume(mountPath: $0.0, isLocal: $0.1) }
            }, openSource: { try FileHandle(forReadingFrom: $0) })
            let result = try await importer.run(
                shots: try await SourceScanner.scan(card, reader: ImageIOMetadataReader()), sourceRoot: card,
                options: CopyImportOptions(destination: root.appending(path: "Photos"),
                                           template: ImportTemplate(folder: "in", fileName: "{name}")))
            #expect(result.copied == 3 && result.alreadyAtDestination == 1)
            // Only the file found there is in doubt, never one copied now.
            #expect(result.keptInPlace == (mayBeOne ? 1 : 0))
            #expect(result.verifiedSources.count == (mayBeOne ? 3 : 4))
            #expect(result.verifiedSources.contains { $0.url.lastPathComponent == "a.JPG" } == !mayBeOne)
        }
    }

    /// One file is one file whatever its mounts say, and a real one is read.
    @Test func oneFileIsNeverTwo() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let file = root.appending(path: "a")
            let other = root.appending(path: "b")
            for new in [file, other] { try Data("x".utf8).write(to: new) }
            for mounts in [("/", "/"), ("/", "/Volumes/X")] {
                var paths = [mounts.0, mounts.1]
                #expect(SameFile.isPossible(file, file) { _ in SameFile.Volume(mountPath: paths.removeFirst(), isLocal: true) })
            }
            #expect(SameFile.Volume.of(file)?.isLocal == true)
            #expect(SameFile.isPossible(file, file) && !SameFile.isPossible(file, other))
            #expect(SameFile.isPossible(file, root.appending(path: "missing")))
        }
    }

    /// One source lies at the destination and another has the same content:
    /// whichever comes first, the one at the destination stays.
    @Test(arguments: ["A-first", "Z-last"]) func theFileAtTheDestinationOutlivesItsTwin(other: String) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let twin = root.appending(path: other)
            let folder = root.appending(path: "Photos/in")
            for new in [twin, folder] { try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true) }
            try SyntheticImages.writeJPEG(to: twin.appending(path: "a.JPG"), width: 64, height: 48, seed: 1)
            try FileManager.default.copyItem(at: twin.appending(path: "a.JPG"), to: folder.appending(path: "a.JPG"))
            let catalog = try Catalog.makeInMemory()
            let result = try await CopyImporter(catalog: catalog).run(
                shots: try await scan(root, catalog), sourceRoot: root,
                options: CopyImportOptions(destination: root.appending(path: "Photos"),
                                           template: ImportTemplate(folder: "in", fileName: "{name}")))
            #expect(result.imported == 1 && result.duplicates == 1)
            #expect(CopyImporter.deleteSources(result.verifiedSources).isEmpty)
            #expect(files(in: folder) == ["a.JPG"])
        }
    }

    // MARK: Sources that changed before they were deleted (code review C7)

    /// Imports `card` with "{name}" names next to it.
    private func copyAll(_ card: URL, to root: URL) async throws -> CopyImportResult {
        try await CopyImporter(catalog: nil).run(
            shots: try await SourceScanner.scan(card, reader: ImageIOMetadataReader()), sourceRoot: card,
            options: CopyImportOptions(destination: root.appending(path: "Photos"),
                                       template: ImportTemplate(folder: "in", fileName: "{name}")))
    }

    enum Change: CaseIterable { case content, date, removed }

    @Test(arguments: Change.allCases) func aSourceThatChangedAfterItsCopyIsNotDeleted(change: Change) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = try makeCard(root)
            let result = try await copyAll(card, to: root)
            #expect(result.verifiedSources.count == 4)
            let file = try #require(result.verifiedSources.first { $0.url.lastPathComponent == "a.JPG" }).url
            let date = try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
            switch change {
            case .content:
                // An editor that keeps the date.
                try (try Data(contentsOf: file) + Data([0])).write(to: file)
                try FileManager.default.setAttributes([.modificationDate: try #require(date)], ofItemAtPath: file.path)
            case .date:
                // Another picture of the same size.
                try Data(repeating: 7, count: try Data(contentsOf: file).count).write(to: file)
            case .removed:
                try FileManager.default.removeItem(at: file)
            }
            let kept = CopyImporter.deleteSources(result.verifiedSources)
            #expect(kept.changed == (change == .removed ? [] : [file]) && kept.failed == (change == .removed ? [file] : []))
            #expect(files(in: card) == (change == .removed ? [] : ["a.JPG"]))
        }
    }

    /// A photo replaced by another of the same size while it is being copied:
    /// only the first was copied, so the second is kept (code review C9).
    @Test func aSourceReplacedWhileItIsCopiedIsNotDeleted() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = try makeCard(root)
            let shots = try await SourceScanner.scan(card, reader: ImageIOMetadataReader()).filter { $0.primary.name == "a.JPG" }
            let file = try #require(shots.first).id
            let copied = try Data(contentsOf: file)
            let other = Data(repeating: 7, count: copied.count)
            let result = try await CopyImporter(catalog: nil).run(
                shots: shots, sourceRoot: card,
                options: CopyImportOptions(destination: root.appending(path: "Photos"),
                                           template: ImportTemplate(folder: "in", fileName: "{name}"))) {
                // Once: its bytes have been read, and its copy isn't in place yet.
                guard $0.bytesDone > 0, (try? Data(contentsOf: file)) != other else { return }
                try? other.write(to: file)
            }
            #expect(try Data(contentsOf: root.appending(path: "Photos/in/a.JPG")) == copied)
            #expect(result.verifiedSources.map(\.url) == [file])
            #expect(CopyImporter.deleteSources(result.verifiedSources).changed == [file])
            #expect(try Data(contentsOf: file) == other)
        }
    }

    private static func hdiutil(_ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
    }

    /// Two cards of one camera: the same volume name, file names, sizes and
    /// dates, so only the volume tells them apart. The second is left alone,
    /// and the first, put back, is cleared.
    @Test(.enabled(if: MemoryHeavy.MergeSafetyTests.canAttachFAT32, "hdiutil can't make or attach a FAT32 image here"))
    func aCardPutInPlaceOfTheImportedOneIsNotTouched() async throws {
        try await offCooperativePool {
            try await RepositoryFiles.withTemporaryDirectory { root in
                let card = root.appending(path: "Card", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
                func insert(_ image: String) throws {
                    try Self.hdiutil("attach", "-nobrowse", "-mountpoint", card.path, root.appending(path: image).path)
                }
                func pull() throws { try Self.hdiutil("detach", "-force", card.path) }
                defer { try? pull() }

                let names = ["DSC_0001.JPG", "DSC_0002.JPG"]
                // Not in DCIM: a volume with that folder opens the import
                // window of an app that is running on this Mac.
                let folder = card.appending(path: "100TEST")
                for (image, byte) in [("a.dmg", UInt8(1)), ("b.dmg", 2)] {
                    try Self.hdiutil("create", "-size", "64m", "-fs", "MS-DOS FAT32", "-volname", "CAMERA", root.appending(path: image).path)
                    try insert(image)
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    for (index, name) in names.enumerated() {
                        let file = folder.appending(path: name)
                        try Data(repeating: byte, count: 5000 + index).write(to: file)
                        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000)],
                                                              ofItemAtPath: file.path)
                    }
                    try pull()
                }

                try insert("a.dmg")
                let result = try await copyAll(card, to: root)
                #expect(result.verifiedSources.map(\.url.lastPathComponent) == names)
                try pull()
                let gone = CopyImporter.deleteSources(result.verifiedSources)
                #expect(gone.failed.count == 2 && gone.changed.isEmpty)

                try insert("b.dmg")
                for source in result.verifiedSources {
                    let now = try #require(SourceFacts.of(source.url)), then = try #require(source.facts)
                    #expect(now.size == then.size && now.modifiedAt == then.modifiedAt)
                }
                let swapped = CopyImporter.deleteSources(result.verifiedSources)
                #expect(swapped.changed.count == 2 && swapped.failed.isEmpty)
                #expect(files(in: folder) == names)
                try pull()

                try insert("a.dmg")
                #expect(CopyImporter.deleteSources(result.verifiedSources).isEmpty)
                #expect(files(in: folder) == [])
            }
        }
    }

    @Test func contentThatCameIntoTheLibrarySinceTheScanIsNotCopied() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = try makeCard(root)
            let catalog = try Catalog.makeInMemory()
            let shots = try await scan(card, catalog)
            let elsewhere = root.appending(path: "Elsewhere")
            try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: card.appending(path: "DCIM/100TEST/a.JPG"), to: elsewhere.appending(path: "x.JPG"))
            _ = try await Importer(catalog: catalog, metadataReader: ImageIOMetadataReader()).importFolder(elsewhere)
            let library = root.appending(path: "Photos")
            let result = try await CopyImporter(catalog: catalog).run(shots: shots, sourceRoot: card,
                                                                      options: CopyImportOptions(destination: library))
            #expect(result.imported == 3 && result.duplicates == 1)
            #expect(files(in: library) == ["b.DNG", "b.JPG", "c.HEIC"])
        }
    }

    /// The library has another photo at the path, whose file is gone from the
    /// disk: the copy could not be cataloged, so it is a failure, not an import.
    @Test func aPathTheLibraryKnowsForAnotherPhotoIsAFailure() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let card = try makeCard(root)
            let library = root.appending(path: "Photos")
            let folder = library.appending(path: "in")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try SyntheticImages.writeJPEG(to: folder.appending(path: "a.JPG"), width: 64, height: 48, seed: 99)
            let catalog = try Catalog.makeInMemory()
            _ = try await Importer(catalog: catalog, metadataReader: ImageIOMetadataReader()).importFolder(folder)
            try FileManager.default.removeItem(at: folder.appending(path: "a.JPG"))
            let result = try await CopyImporter(catalog: catalog).run(
                shots: try await scan(card, catalog), sourceRoot: card,
                options: CopyImportOptions(destination: library, template: ImportTemplate(folder: "in", fileName: "{name}")))
            #expect(result.imported == 3)
            #expect(result.failures.map { ($0.path as NSString).lastPathComponent } == ["a.JPG"])
            #expect(files(in: library) == ["b.DNG", "b.JPG", "c.HEIC"])
            #expect(!result.verifiedSources.contains { $0.url.lastPathComponent == "a.JPG" })
        }
    }
}

@Suite("Metadata presets")
struct MetadataPresetTests {
    @Test func presetsAreSavedUpdatedAndDeleted() async throws {
        let catalog = try Catalog.makeInMemory()
        var preset = try await catalog.saveMetadataPreset(
            MetadataPreset(name: "Studio", values: SidecarValues(creator: "Pat", rights: "© {capture:yyyy} Pat")))
        preset.values.usageTerms = "Editorial use"
        _ = try await catalog.saveMetadataPreset(preset)
        _ = try await catalog.saveMetadataPreset(MetadataPreset(name: "Agency", values: SidecarValues(creator: "Agency")))
        #expect(try await catalog.metadataPresets().map(\.name) == ["Agency", "Studio"])
        #expect(try await catalog.metadataPresets().last?.values.usageTerms == "Editorial use")
        try await catalog.deleteMetadataPreset(id: preset.id!)
        #expect(try await catalog.metadataPresets().map(\.name) == ["Agency"])
    }

    @Test func presetsCanLiveInPreferences() async throws {
        let suite = "photocore-tests-\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let store = DefaultsMetadataPresetStore(suiteName: suite)
        var studio = try await store.saveMetadataPreset(MetadataPreset(name: "Studio", values: SidecarValues(creator: "Pat")))
        let agency = try await store.saveMetadataPreset(MetadataPreset(name: "agency", values: SidecarValues(creator: "Agency")))
        #expect(studio.id != nil && agency.id != nil && agency.id != studio.id)
        studio.values.usageTerms = "Editorial use"
        _ = try await store.saveMetadataPreset(studio)
        #expect(try await store.metadataPresets().map(\.name) == ["agency", "Studio"])
        #expect(try await store.metadataPresets().last?.values.usageTerms == "Editorial use")
        try await store.deleteMetadataPreset(id: agency.id!)
        #expect(try await store.metadataPresets().map(\.name) == ["Studio"])
    }
}
