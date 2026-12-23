import Foundation
import PhotoFixtures
import Testing
@testable import PhotoCore

@Suite("Sidecar sync")
struct SidecarSyncTests {
    struct Library {
        let root: URL
        let folder: URL
        let catalog: Catalog
        let sync: SidecarSync
        var mounted: Set<Int64> = []

        func version(named name: String) async throws -> CatalogItem {
            try #require(try await catalog.libraryItems(matching: LibraryFilter(groupsPairs: false)).first { $0.fileName == name })
        }

        func sidecar(_ name: String) throws -> SidecarValues {
            try SidecarFiles.read(folder.appending(path: name)).values
        }

        func exists(_ name: String) -> Bool {
            FileManager.default.fileExists(atPath: folder.appending(path: name).path)
        }

        /// Another app edits a sidecar: the change lands with a later date.
        func editSidecar(_ name: String, _ change: (XMPDocument) -> Void) throws {
            let url = folder.appending(path: name)
            let document = try XMPDocument(data: Data(contentsOf: url))
            change(document)
            try document.data().write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(5)], ofItemAtPath: url.path)
        }
    }

    private func makeLibrary(_ root: URL, files: [String], sidecars: [String: SidecarValues] = [:]) async throws -> Library {
        let folder = root.appending(path: "Shoot")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (index, name) in files.enumerated() {
            let url = folder.appending(path: name)
            if FileKind(pathExtension: url.pathExtension) == .raw {
                try SyntheticDNG.write(to: url, options: .init(width: 400, height: 300, seed: UInt64(index + 1)))
            } else {
                try SyntheticImages.writeJPEG(to: url, width: 64, height: 48, seed: UInt64(index + 1),
                                              exif: .init(dateTimeOriginal: "2024:05:01 10:00:0\(index)"))
            }
        }
        for (name, values) in sidecars {
            _ = try SidecarFiles.write(values, previous: nil, to: folder.appending(path: name))
        }
        let catalog = try Catalog.makeInMemory()
        _ = try await Importer(catalog: catalog, metadataReader: ImageIOMetadataReader()).importFolder(folder)
        var library = Library(root: root, folder: folder, catalog: catalog,
                              sync: SidecarSync(catalog: catalog, metadataReader: ImageIOMetadataReader()))
        library.mounted = Set(try await catalog.volumes().compactMap(\.id))
        return library
    }

    @Test func importTakesValuesFromSidecars() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let values = SidecarValues(rating: Rating(clamping: 3), flag: .rejected, colorLabel: .blue,
                                       keywords: ["dog", "beach"], creator: "Pat Doe", rights: "© Pat Doe")
            let library = try await makeLibrary(root, files: ["a.jpg", "b.jpg"], sidecars: ["a.xmp": values])
            let a = try await library.version(named: "a.jpg")
            #expect(a.rating == Rating(clamping: 3) && a.flag == .rejected && a.colorLabel == .blue)
            #expect(try await library.catalog.keywords(forVersion: a.versionID).map(\.name) == ["beach", "dog"])
            let image = try #require(try await library.catalog.allImages().first { $0.fileName == "a.jpg" })
            #expect(image.artist == "Pat Doe" && image.copyright == "© Pat Doe")

            // Nothing differs from the files, so nothing is written.
            let report = try await library.sync.processQueue(mountedVolumes: library.mounted)
            #expect(report.written == 0 && report.changedOnDisk == 0)
            #expect(!library.exists("b.xmp"))
            #expect(try await !library.catalog.hasQueuedSidecarWork())
        }
    }

    @Test func libraryChangesAreWrittenAndPairsShareOneSidecar() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await makeLibrary(root, files: ["IMG_1.DNG", "IMG_1.JPG", "IMG_2.JPG"])
            let catalog = library.catalog
            let jpeg = try await library.version(named: "IMG_1.JPG")
            try await catalog.setRating(Rating(clamping: 4), forVersions: [jpeg.versionID])
            try await catalog.addKeywords(named: ["sunset"], toVersions: [jpeg.versionID])
            let report = try await library.sync.processQueue(mountedVolumes: library.mounted)
            #expect(report.written == 1)
            #expect(try library.sidecar("IMG_1.xmp").rating == Rating(clamping: 4))
            #expect(try library.sidecar("IMG_1.xmp").keywords == ["sunset"])
            #expect(!library.exists("IMG_1.JPG.xmp") && !library.exists("IMG_1.DNG.xmp") && !library.exists("IMG_2.xmp"))

            // A second change edits the same file and keeps what other apps put in it.
            try library.editSidecar("IMG_1.xmp") { $0.setSimple("http://ns.example.com/other/", "Setting", "kept") }
            try await catalog.resolveTestBaseline(library)
            try await catalog.setColorLabel(.red, forVersions: [jpeg.versionID])
            #expect(try await library.sync.processQueue(mountedVolumes: library.mounted).written == 1)
            let document = try XMPDocument(data: Data(contentsOf: library.folder.appending(path: "IMG_1.xmp")))
            #expect(document.values().colorLabel == .red)
            #expect(document.simple("http://ns.example.com/other/", "Setting") == "kept")
        }
    }

    /// Issue #401, part 1: the sync decides to write from the file's size and
    /// date, then reads it again to edit it. A sidecar that can't be read at
    /// that moment used to be replaced by a new packet holding only the
    /// library's values: everything another app kept in it was gone.
    @Test("A sidecar that can't be read again when it is written is left as it is, and stays owed")
    func aSidecarThatCannotBeReadIsNeverReplaced() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await makeLibrary(root, files: ["a.jpg"], sidecars: ["a.xmp": SidecarValues(rating: Rating(clamping: 1))])
            _ = try await library.sync.processQueue(mountedVolumes: library.mounted)
            let url = library.folder.appending(path: "a.xmp")
            let before = try Data(contentsOf: url)
            let a = try await library.version(named: "a.jpg")
            try await library.catalog.setRating(Rating(clamping: 5), forVersions: [a.versionID])

            // Size and date stay as the sync last saw them; only reading fails.
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
            let report = try await library.sync.processQueue(mountedVolumes: library.mounted)
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
            #expect(report.failed == 1 && report.written == 0)
            #expect(try Data(contentsOf: url) == before)
            #expect(try await library.catalog.hasQueuedSidecarWork())

            // Readable again: the next run writes it.
            #expect(try await library.sync.processQueue(mountedVolumes: library.mounted).written == 1)
            #expect(try library.sidecar("a.xmp").rating == Rating(clamping: 5))
        }
    }

    @Test("Writing over something that is there but is no readable sidecar fails and changes nothing")
    func writingNeverReplacesWhatItCannotRead() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let values = SidecarValues(rating: Rating(clamping: 2))
            for (name, contents) in [("cut.xmp", Data("<x:xmpmeta xmlns:x=\"adobe:ns:meta/\"><rdf".utf8)), ("empty.xmp", Data())] {
                let url = root.appending(path: name)
                try contents.write(to: url)
                #expect(throws: (any Error).self) { try SidecarFiles.write(values, previous: nil, to: url) }
                #expect(try Data(contentsOf: url) == contents)
            }
            // A link to a sidecar on a disk that isn't there: not "no sidecar".
            let link = root.appending(path: "link.xmp")
            try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "/nowhere/\(UUID().uuidString)")
            #expect(throws: (any Error).self) { try SidecarFiles.write(values, previous: nil, to: link) }
            #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) != nil)
            // Nothing there: a new sidecar.
            _ = try SidecarFiles.write(values, previous: nil, to: root.appending(path: "new.xmp"))
            #expect(try SidecarFiles.read(root.appending(path: "new.xmp")).values.rating == Rating(clamping: 2))
        }
    }

    /// A photo with one copy whose sidecar another app changed, waiting for review.
    private func libraryWithAChangedSidecarAndACopy(_ root: URL, files: [String] = ["a.jpg"], sidecar: String = "a.xmp")
        async throws -> (library: Library, original: CatalogItem, copyID: Int64) {
        let library = try await makeLibrary(root, files: files, sidecars: [sidecar: SidecarValues(rating: Rating(clamping: 1))])
        _ = try await library.sync.processQueue(mountedVolumes: library.mounted)
        let original = try await library.version(named: files[0])
        let copyID = try await library.catalog.duplicateVersions(ids: [original.versionID])[0].copyVersionID
        try library.editSidecar(sidecar) { $0.setSimple(XMPDocument.Namespace.xmp, "Rating", "5") }
        let report = try await library.sync.checkForChanges(mountedVolumes: library.mounted)
        #expect(report.changedOnDisk == 1)
        return (library, original, copyID)
    }

    @Test("virtual-copies D-V1: the Changed on Disk source lists originals only, and a copy alone has no change to review")
    func copiesTakeNoPartInSidecarReview() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let (library, original, copyID) = try await libraryWithAChangedSidecarAndACopy(root)
            let catalog = library.catalog
            // The source: one item for the master, its original, and a count that matches the sidebar's.
            let listed = try await catalog.libraryItems(matching: LibraryFilter(scope: .changedOnDisk))
            #expect(listed.map(\.versionID) == [original.versionID])
            #expect(try await catalog.itemCount(matching: LibraryFilter(scope: .changedOnDisk)) == 1)
            #expect(try await catalog.diskChangeCount() == 1)
            // The inspector: nothing for the copy alone, the change for the original.
            #expect(try await catalog.diskChanges(forVersions: [copyID]).isEmpty)
            #expect(try await catalog.diskChanges(forVersions: [original.versionID]).map(\.imageID) == [original.imageID])
            // The copy is still in the library, beside its original.
            #expect(try await catalog.libraryItems(matching: LibraryFilter()).map(\.versionID) == [original.versionID, copyID])
        }
    }

    @Test("virtual-copies C1: two versions of one master in a selection list its change once (this trapped)")
    func twoVersionsOfOneMasterListItsChangeOnce() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let (library, original, copyID) = try await libraryWithAChangedSidecarAndACopy(root)
            let catalog = library.catalog
            let second = try await catalog.duplicateVersions(ids: [copyID])[0].copyVersionID
            // The original with its copies, in any order and named twice.
            for selection in [[original.versionID, copyID], [copyID, second, original.versionID],
                              [original.versionID, original.versionID, copyID]] {
                let changes = try await catalog.diskChanges(forVersions: selection)
                #expect(changes.map(\.imageID) == [original.imageID])
                #expect(changes.first?.disk.rating == Rating(clamping: 5))
            }
            // Two copies of one master, without their original: nothing to review.
            #expect(try await catalog.diskChanges(forVersions: [copyID, second]).isEmpty)
            // The owner lookup itself takes a master named more than once.
            let owners = try await catalog.database.read { db in
                try Catalog.sidecarOwners(db, images: [original.imageID, original.imageID])
            }
            #expect(owners == [original.imageID: original.imageID])
        }
    }

    @Test("virtual-copies D-V1: a pair's change is listed for its two files, not for a copy of either")
    func aPairsChangeIsNotListedForACopy() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let (library, raw, rawCopy) = try await libraryWithAChangedSidecarAndACopy(root, files: ["IMG_1.dng", "IMG_1.jpg"],
                                                                                        sidecar: "IMG_1.xmp")
            let catalog = library.catalog
            let jpeg = try await library.version(named: "IMG_1.jpg")
            let jpegCopy = try await catalog.duplicateVersions(ids: [jpeg.versionID])[0].copyVersionID
            let separate = try await catalog.libraryItems(matching: LibraryFilter(scope: .changedOnDisk, groupsPairs: false))
            #expect(Set(separate.map(\.versionID)) == [raw.versionID, jpeg.versionID])
            #expect(try await catalog.libraryItems(matching: LibraryFilter(scope: .changedOnDisk)).count == 1)
            #expect(try await catalog.diskChanges(forVersions: [rawCopy, jpegCopy]).isEmpty)
            // The JPEG's original still leads to the RAW's sidecar.
            #expect(try await catalog.diskChanges(forVersions: [jpeg.versionID, jpegCopy]).map(\.imageID) == [raw.imageID])
        }
    }

    @Test func outsideChangesAreFlaggedNotOverwritten() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await makeLibrary(root, files: ["a.jpg"],
                                                sidecars: ["a.xmp": SidecarValues(rating: Rating(clamping: 1))])
            let catalog = library.catalog
            let a = try await library.version(named: "a.jpg")
            // Another app gives it five stars and a keyword, then the library changes too.
            try library.editSidecar("a.xmp") { document in
                document.setSimple(XMPDocument.Namespace.xmp, "Rating", "5")
                document.setArray(XMPDocument.Namespace.dc, "subject", .bag, ["heeler"])
            }
            try await catalog.setRating(Rating(clamping: 2), forVersions: [a.versionID])
            try await catalog.addKeywords(named: ["dog"], toVersions: [a.versionID])
            let report = try await library.sync.processQueue(mountedVolumes: library.mounted)
            #expect(report.changedOnDisk == 1 && report.written == 0)
            #expect(try library.sidecar("a.xmp").rating == Rating(clamping: 5))

            let changes = try await catalog.diskChanges(forVersions: [a.versionID])
            let change = try #require(changes.first)
            #expect(change.library.rating == Rating(clamping: 2) && change.disk.rating == Rating(clamping: 5))
            #expect(Set(change.changedFields) == [.rating, .keywords])
            #expect(try await catalog.libraryItems(matching: LibraryFilter(scope: .changedOnDisk)).map(\.fileName) == ["a.jpg"])
            #expect(try await catalog.diskChangeCount() == 1)

            // Further library changes leave the file alone until someone decides.
            try await catalog.setFlag(.picked, forVersions: [a.versionID])
            _ = try await library.sync.processQueue(mountedVolumes: library.mounted)
            #expect(try library.sidecar("a.xmp").flag == .none)

            // Take the file's rating, keep both keywords.
            let fresh = try await catalog.diskChanges(forVersions: [a.versionID])
            try await library.sync.resolve(fresh, with: .fields([.rating], mergeKeywords: true), mountedVolumes: library.mounted)
            let resolved = try await library.version(named: "a.jpg")
            #expect(resolved.rating == Rating(clamping: 5) && resolved.flag == .picked)
            #expect(try await catalog.keywords(forVersion: a.versionID).map(\.name) == ["dog", "heeler"])
            let written = try library.sidecar("a.xmp")
            #expect(written.rating == Rating(clamping: 5) && written.flag == .picked && Set(written.keywords) == ["dog", "heeler"])
            #expect(try await catalog.diskChangeCount() == 0)
            #expect(try await !catalog.hasQueuedSidecarWork())
            #expect(try await library.sync.processQueue(mountedVolumes: library.mounted) == SidecarSync.Report())
        }
    }

    @Test func keepingLibraryValuesOrTakingTheFiles() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let start = SidecarValues(rating: Rating(clamping: 1))
            let library = try await makeLibrary(root, files: ["a.jpg", "b.jpg"], sidecars: ["a.xmp": start, "b.xmp": start])
            let catalog = library.catalog
            for name in ["a.xmp", "b.xmp"] {
                try library.editSidecar(name) { $0.setSimple(XMPDocument.Namespace.xmp, "Rating", "4") }
            }
            let report = try await library.sync.checkForChanges(mountedVolumes: library.mounted)
            #expect(report.changedOnDisk == 2 && report.checked == 2)
            let a = try await library.version(named: "a.jpg")
            let b = try await library.version(named: "b.jpg")

            try await library.sync.resolve(try await catalog.diskChanges(forVersions: [a.versionID]), with: .keepLibrary,
                                           mountedVolumes: library.mounted)
            #expect(try library.sidecar("a.xmp").rating == Rating(clamping: 1))
            try await library.sync.resolve(try await catalog.diskChanges(forVersions: [b.versionID]), with: .useFile,
                                           mountedVolumes: library.mounted)
            #expect(try await library.version(named: "b.jpg").rating == Rating(clamping: 4))
            #expect(try library.sidecar("b.xmp").rating == Rating(clamping: 4))
            #expect(try await library.sync.checkForChanges(mountedVolumes: library.mounted).changedOnDisk == 0)
        }
    }

    @Test func newSidecarsFromOtherAppsAreNoticed() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await makeLibrary(root, files: ["a.jpg", "b.jpg"])
            _ = try SidecarFiles.write(SidecarValues(keywords: ["from elsewhere"]), previous: nil,
                                       to: library.folder.appending(path: "a.jpg.xmp"))
            // Same values as the library: noted, not flagged.
            _ = try SidecarFiles.write(SidecarValues(), previous: nil, to: library.folder.appending(path: "b.xmp"))
            let report = try await library.sync.checkForChanges(mountedVolumes: library.mounted)
            #expect(report.changedOnDisk == 1)
            let a = try await library.version(named: "a.jpg")
            #expect(try await library.catalog.diskChanges(forVersions: [a.versionID]).first?.disk.keywords == ["from elsewhere"])
        }
    }

    @Test func mastersChangedByOtherAppsAreRehashedAndCompared() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await makeLibrary(root, files: ["a.jpg"])
            let before = try #require(try await library.catalog.allImages().first)
            // Another app embeds a rating in the JPEG itself.
            try SyntheticImages.writeJPEG(to: library.folder.appending(path: "a.jpg"), width: 64, height: 48, seed: 1,
                                          exif: .init(dateTimeOriginal: "2024:05:01 10:00:00", xmpRating: 5))
            try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(5)],
                                                  ofItemAtPath: library.folder.appending(path: "a.jpg").path)
            let report = try await library.sync.checkForChanges(mountedVolumes: library.mounted)
            #expect(report.changedOnDisk == 1)
            let after = try #require(try await library.catalog.allImages().first)
            #expect(after.contentHash != before.contentHash)
            let a = try await library.version(named: "a.jpg")
            let change = try #require(try await library.catalog.diskChanges(forVersions: [a.versionID]).first)
            #expect(change.source == .embedded && change.disk.rating == Rating(clamping: 5))
            // Keeping the library's values does not touch the original.
            let bytes = try Data(contentsOf: library.folder.appending(path: "a.jpg"))
            try await library.sync.resolve([change], with: .keepLibrary, mountedVolumes: library.mounted)
            #expect(try Data(contentsOf: library.folder.appending(path: "a.jpg")) == bytes)
            #expect(try await library.sync.checkForChanges(mountedVolumes: library.mounted).changedOnDisk == 0)
        }
    }

    @Test(.timeLimit(.minutes(10))) func offlineMastersWaitAndReadOnlyFoldersFail() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await makeLibrary(root, files: ["a.jpg"])
            let a = try await library.version(named: "a.jpg")
            try await library.catalog.setRating(Rating(clamping: 3), forVersions: [a.versionID])
            #expect(try await library.sync.processQueue(mountedVolumes: []).written == 0)
            #expect(try await library.catalog.hasQueuedSidecarWork())

            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: library.folder.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: library.folder.path) }
            let report = try await library.sync.processQueue(mountedVolumes: library.mounted)
            #expect(report.failed == 1 && report.written == 0)
            #expect(!library.exists("a.xmp"))
        }
    }

    // MARK: Issue #391: the queue keeps what a run did not finish

    /// Fires once: the change a test makes while a run is between writing a
    /// sidecar and taking its master off the queue.
    private actor Once {
        private var fired = false
        func take() -> Bool {
            defer { fired = true }
            return !fired
        }
    }

    @Test("#391: a change made while a run writes the sidecar reaches it in the same run")
    func aChangeMadeDuringARunIsWritten() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await makeLibrary(root, files: ["a.jpg"])
            let catalog = library.catalog
            let a = try await library.version(named: "a.jpg")
            try await catalog.setRating(Rating(clamping: 2), forVersions: [a.versionID])
            // The re-rating lands after the run wrote two stars and before it
            // takes the photo off the queue. Its trigger adds no row: the row
            // is still there.
            let once = Once()
            await library.sync.setAfterQueuedSync { _ in
                if await once.take() { try await catalog.setRating(Rating(clamping: 4), forVersions: [a.versionID]) }
            }
            let report = try await library.sync.processQueue(mountedVolumes: library.mounted)
            #expect(try library.sidecar("a.xmp").rating == Rating(clamping: 4))
            #expect(report.written == 2 && report.failed == 0)
            #expect(try await !catalog.hasQueuedSidecarWork())
        }
    }

    @Test("#391: a failed write stays queued, is not retried in the same run, and is written once the cause is gone", .timeLimit(.minutes(10)))
    func aFailedWriteIsRetriedOnTheNextRun() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await makeLibrary(root, files: ["a.jpg"])
            let a = try await library.version(named: "a.jpg")
            try await library.catalog.setRating(Rating(clamping: 3), forVersions: [a.versionID])

            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: library.folder.path)
            var restored = false
            defer {
                if !restored {
                    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: library.folder.path)
                }
            }
            // One failure for the run (the master is skipped after it, so the
            // run ends), and the master is still queued.
            let failing = try await library.sync.processQueue(mountedVolumes: library.mounted)
            #expect(failing.failed == 1 && failing.written == 0)
            #expect(try await library.catalog.hasQueuedSidecarWork())

            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: library.folder.path)
            restored = true
            let retry = try await library.sync.processQueue(mountedVolumes: library.mounted)
            #expect(retry.written == 1 && retry.failed == 0)
            #expect(try library.sidecar("a.xmp").rating == Rating(clamping: 3))
            #expect(try await !library.catalog.hasQueuedSidecarWork())
        }
    }

    @Test("#391: an unreadable sidecar is retried on the next run and does not hold up the others", .timeLimit(.minutes(10)))
    func anUnreadableSidecarIsRetried() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await makeLibrary(root, files: ["a.jpg", "b.jpg"])
            let catalog = library.catalog
            let a = try await library.version(named: "a.jpg")
            let b = try await library.version(named: "b.jpg")
            try Data("not a sidecar".utf8).write(to: library.folder.appending(path: "a.xmp"))
            try await catalog.setRating(Rating(clamping: 5), forVersions: [a.versionID, b.versionID])

            let first = try await library.sync.processQueue(mountedVolumes: library.mounted)
            #expect(first.failed == 1 && first.written == 1)
            #expect(try library.sidecar("b.xmp").rating == Rating(clamping: 5))
            #expect(try await catalog.queuedSidecarOwners() == [a.imageID])

            // Another run with the file still broken: one failure again, no loop.
            #expect(try await library.sync.processQueue(mountedVolumes: library.mounted).failed == 1)

            try FileManager.default.removeItem(at: library.folder.appending(path: "a.xmp"))
            let second = try await library.sync.processQueue(mountedVolumes: library.mounted)
            #expect(second.written == 1 && second.failed == 0)
            #expect(try library.sidecar("a.xmp").rating == Rating(clamping: 5))
            #expect(try await !catalog.hasQueuedSidecarWork())
        }
    }

    @Test("#391: keeping the library's values for a photo whose volume is offline writes its sidecar when the volume returns")
    func keepingTheLibraryOfflineWritesWhenTheVolumeReturns() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await makeLibrary(root, files: ["a.jpg"], sidecars: ["a.xmp": SidecarValues(rating: Rating(clamping: 1))])
            let catalog = library.catalog
            try library.editSidecar("a.xmp") { $0.setSimple(XMPDocument.Namespace.xmp, "Rating", "4") }
            #expect(try await library.sync.checkForChanges(mountedVolumes: library.mounted).changedOnDisk == 1)
            let a = try await library.version(named: "a.jpg")

            try await library.sync.resolve(try await catalog.diskChanges(forVersions: [a.versionID]), with: .keepLibrary,
                                           mountedVolumes: [])
            #expect(try library.sidecar("a.xmp").rating == Rating(clamping: 4))
            #expect(try await catalog.diskChangeCount() == 0)

            let report = try await library.sync.processQueue(mountedVolumes: library.mounted)
            #expect(report.written == 1)
            #expect(try library.sidecar("a.xmp").rating == Rating(clamping: 1))
            #expect(try await !catalog.hasQueuedSidecarWork())
        }
    }

    @Test("#391: a pair's queue row is taken off only while its RAW's values are the ones synced")
    func pairsAreDequeuedByTheirOwnersValues() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await makeLibrary(root, files: ["IMG_1.DNG", "IMG_1.JPG"])
            let catalog = library.catalog
            let raw = try await library.version(named: "IMG_1.DNG")
            let jpeg = try await library.version(named: "IMG_1.JPG")
            try await catalog.dequeueSidecarWork([raw.imageID])
            // A keyword on the JPEG alone: the queue row is the JPEG's, the owner the RAW.
            try await catalog.addKeywords(named: ["sunset"], toVersions: [jpeg.versionID])
            try await catalog.database.write { db in
                try db.execute(sql: "DELETE FROM sidecarQueue WHERE imageId = ?", arguments: [raw.imageID])
            }
            #expect(try await catalog.queuedSidecarOwners() == [raw.imageID])
            let synced = try #require(try await catalog.sidecarTargets(owners: [raw.imageID]).first).values
            #expect(synced.keywords == ["sunset"])

            // Values from before the change: the row stays.
            let stale = SidecarValues()
            #expect(try await catalog.dequeueSidecarWork(synced: [raw.imageID: stale]) == [raw.imageID])
            #expect(try await catalog.queuedSidecarOwners() == [raw.imageID])
            // The values the library holds: the JPEG's row goes with its RAW.
            #expect(try await catalog.dequeueSidecarWork(synced: [raw.imageID: synced]).isEmpty)
            #expect(try await !catalog.hasQueuedSidecarWork())
        }
    }

    @Test("#391: owners a run skips do not hide the rest of the queue, however many rows they hold")
    func skippedOwnersDoNotStarveTheQueue() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await makeLibrary(root, files: ["IMG_1.DNG", "IMG_1.JPG", "IMG_2.DNG", "IMG_2.JPG", "IMG_3.JPG"])
            let catalog = library.catalog
            let items = try await catalog.libraryItems(matching: LibraryFilter(groupsPairs: false))
            try await catalog.setRating(Rating(clamping: 2), forVersions: items.map(\.versionID))
            let raw1 = try await library.version(named: "IMG_1.DNG").imageID
            let raw2 = try await library.version(named: "IMG_2.DNG").imageID
            let single = try await library.version(named: "IMG_3.JPG").imageID
            // Both pairs queue two rows each, ahead of the single photo's.
            let rows = try await catalog.database.read { db in try Int64.fetchAll(db, sql: "SELECT imageId FROM sidecarQueue") }
            #expect(rows.count == 5 && rows.max() == single)
            // Two skipped owners, four of their rows first: a page of
            // `limit + skipped` rows would have found no one.
            #expect(try await catalog.queuedSidecarOwners(limit: 1, excluding: [raw1, raw2]) == [single])
            #expect(try await catalog.queuedSidecarOwners(limit: 2) == [raw1, raw2])
        }
    }

    @Test("#391: settling a review during a run keeps an owed write queued (volume offline)")
    func aReviewSettledDuringARunKeepsItsWriteOffline() async throws {
        try await reviewSettledDuringARun(readOnly: false)
    }

    @Test("#391: settling a review during a run keeps an owed write queued (read-only folder)")
    func aReviewSettledDuringARunKeepsItsWriteReadOnly() async throws {
        try await reviewSettledDuringARun(readOnly: true)
    }

    /// A flagged photo, edited (so queued), is settled with Keep Library while
    /// a queue run that read it is in flight, and its write has to wait: the
    /// run must not take it off the queue (code review C1).
    private func reviewSettledDuringARun(readOnly: Bool) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await makeLibrary(root, files: ["a.jpg"], sidecars: ["a.xmp": SidecarValues(rating: Rating(clamping: 1))])
            let catalog = library.catalog
            try library.editSidecar("a.xmp") { $0.setSimple(XMPDocument.Namespace.xmp, "Rating", "4") }
            #expect(try await library.sync.checkForChanges(mountedVolumes: library.mounted).changedOnDisk == 1)
            let a = try await library.version(named: "a.jpg")
            try await catalog.setDescriptiveField(.caption, to: "Edited", forVersions: [a.versionID])
            #expect(try await catalog.hasQueuedSidecarWork())
            let sync = library.sync
            let mounted = library.mounted
            let folder = library.folder
            let once = Once()
            await sync.setAfterQueuedSync { _ in
                guard await once.take() else { return }
                if readOnly {
                    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
                }
                try await sync.resolve(try await catalog.diskChanges(forVersions: [a.versionID]), with: .keepLibrary,
                                       mountedVolumes: readOnly ? mounted : [])
            }
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
            _ = try await sync.processQueue(mountedVolumes: mounted)
            #expect(try await catalog.diskChangeCount() == 0)
            #expect(try await catalog.hasQueuedSidecarWork(), "the owed write is still queued")

            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
            await sync.setAfterQueuedSync(nil)
            _ = try await sync.processQueue(mountedVolumes: mounted)
            #expect(try library.sidecar("a.xmp").rating == Rating(clamping: 1))
            #expect(try library.sidecar("a.xmp").caption == "Edited")
            #expect(try await !catalog.hasQueuedSidecarWork())
        }
    }

    @Test("#391: a sidecar the import could not write is written by the next queue run", .timeLimit(.minutes(10)))
    func aFailedImportSidecarIsRetried() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let library = try await makeLibrary(root, files: ["a.jpg"])
            let catalog = library.catalog
            let a = try await library.version(named: "a.jpg")
            let imageID = a.imageID
            // Values applied at import go out through writeSidecars, not the queue.
            try await catalog.setDescriptiveField(.creator, to: "Pat Doe", forVersions: [a.versionID])
            try await catalog.dequeueSidecarWork([imageID])

            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: library.folder.path)
            var restored = false
            defer {
                if !restored {
                    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: library.folder.path)
                }
            }
            let forced = try await library.sync.writeSidecars(forImages: [imageID], mountedVolumes: library.mounted)
            #expect(forced.failed == 1)
            #expect(try await catalog.queuedSidecarOwners() == [imageID])

            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: library.folder.path)
            restored = true
            #expect(try await library.sync.processQueue(mountedVolumes: library.mounted).written == 1)
            #expect(try library.sidecar("a.xmp").creator == "Pat Doe")
        }
    }
}

extension Catalog {
    /// Test helper: accept whatever the sidecars hold now as the baseline, as a
    /// check would after another app's harmless edit.
    func resolveTestBaseline(_ library: SidecarSyncTests.Library) async throws {
        for change in try await diskChanges(forVersions: libraryItems(matching: LibraryFilter(groupsPairs: false)).map(\.versionID)) {
            try await library.sync.resolve([change], with: .useFile, mountedVolumes: library.mounted)
        }
        _ = try await library.sync.checkForChanges(mountedVolumes: library.mounted)
        for change in try await diskChanges(forVersions: libraryItems(matching: LibraryFilter(groupsPairs: false)).map(\.versionID)) {
            try await library.sync.resolve([change], with: .useFile, mountedVolumes: library.mounted)
        }
    }
}
