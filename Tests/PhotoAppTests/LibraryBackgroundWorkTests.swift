import CoreGraphics
import Foundation
import GRDB
@testable import PhotoApp
import PhotoCore
import PhotoFixtures
import Synchronization
import Testing

// What keyword suggestions, folder imports and sidecar sync do for the
// library window (issue #404, part 3, L-T4 to L-T6). Written against
// `LibraryModel` before that state moved into models of its own, and kept
// as the move's safety net. Scratch libraries and folders only: the masters
// and sidecars are in each test's temporary folder.

/// L-T4. Keyword suggestions: analysis, accepting and dismissing, each as
/// one undo step, and a pair sharing what is accepted.
@MainActor
@Suite("Keyword suggestions", .timeLimit(.minutes(10)))
struct KeywordSuggestionTests {
    /// Analysis of the photos asked for: when it ends, progress is cleared,
    /// the revision has moved on, and the photo is analyzed (it is no longer
    /// a target) while the one not asked for still is. The app's
    /// on-device suggester, as in the app: what it suggests for a synthetic
    /// image is not checked, only that the analysis ran and was stored.
    @Test func analysisRunsForThePhotosAskedFor() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let model = library.model
            let a = try library.item("A.JPG").versionID
            let b = try library.item("B.JPG").versionID
            let version = model.keywordSuggestions.suggester.analysisVersion
            #expect(try await library.catalog.analysisTargets(forVersions: [a, b], analysisVersion: version).count == 2)
            let before = model.keywordSuggestions.revision
            model.keywordSuggestions.suggest(for: [a])
            await waitUntil { model.keywordSuggestions.progress == nil && model.keywordSuggestions.revision > before }
            #expect(model.keywordSuggestions.analysisTask == nil)
            let targets = try await library.catalog.analysisTargets(forVersions: [a, b], analysisVersion: version)
            #expect(targets.map(\.versionID) == [b])
        }
    }

    /// With a suggester of the test's own (L4: it is injected): what it
    /// suggests is stored and offered, and a photo asked for while an
    /// analysis runs is analyzed as well.
    @Test func analysisStoresWhatTheSuggesterSaysAndTakesLaterRequests() async throws {
        let suggester = HeldSuggester(name: "harbour")
        defer { suggester.gate.open() }
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true, suggester: suggester) { library throws in
            let model = library.model
            let a = try library.item("A.JPG")
            let b = try library.item("B.JPG")
            let before = model.keywordSuggestions.revision

            model.keywordSuggestions.suggest(for: [a.versionID])
            await pollUntil { suggester.calls == 1 }
            model.keywordSuggestions.suggest(for: [b.versionID])
            #expect(model.keywordSuggestions.analysisTask != nil)
            suggester.gate.open()
            await waitUntil { model.keywordSuggestions.progress == nil && model.keywordSuggestions.revision > before }

            #expect(suggester.calls == 2)
            #expect(model.keywordSuggestions.analysisTask == nil)
            #expect(try await suggested(for: a, in: library) == ["harbour"])
            #expect(try await suggested(for: b, in: library) == ["harbour"])
        }
    }

    /// Accepting a suggestion adds the keyword to the selected photo it was
    /// suggested for, as one undo step; undo takes it off and offers the
    /// suggestion again; redo adds it back.
    @Test func acceptingIsOneUndoStep() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")]) { library throws in
            let model = library.model
            let a = try library.item("A.JPG")
            let b = try library.item("B.JPG")
            try await suggest("beach", for: a, in: library)
            try library.select("A.JPG")

            let registrations = library.undoManager.registrations
            let accepted = model.keywordSuggestions.revision
            library.inEvent { model.keywordSuggestions.accept("beach") }
            await waitUntil { model.keywordSuggestions.revision > accepted }
            // Required: without the step, the undo below would wait for a change that never comes.
            try #require(library.undoManager.registrations == registrations + 1)
            #expect(library.undoManager.undoActionName == "Add Suggested Keyword")
            #expect(try await keywordNames(a.versionID, in: library) == ["beach"])
            #expect(try await keywordNames(b.versionID, in: library).isEmpty)
            #expect(try await suggested(for: a, in: library).isEmpty)
            #expect(model.keywords.map(\.name).contains("beach"))

            let undone = model.keywordSuggestions.revision
            library.undo()
            await waitUntil { model.keywordSuggestions.revision > undone }
            #expect(try await keywordNames(a.versionID, in: library).isEmpty)
            #expect(try await suggested(for: a, in: library) == ["beach"])

            let redone = model.keywordSuggestions.revision
            library.redo()
            await waitUntil { model.keywordSuggestions.revision > redone }
            #expect(try await keywordNames(a.versionID, in: library) == ["beach"])
            #expect(try await suggested(for: a, in: library).isEmpty)
        }
    }

    /// Dismissing hides the suggestion without adding the keyword, as one
    /// undo step; undo offers it again; redo hides it again.
    @Test func dismissingIsOneUndoStep() async throws {
        try await ScratchLibrary.with([.jpeg("A")]) { library throws in
            let model = library.model
            let a = try library.item("A.JPG")
            try await suggest("beach", for: a, in: library)
            try library.select("A.JPG")

            let registrations = library.undoManager.registrations
            let dismissed = model.keywordSuggestions.revision
            library.inEvent { model.keywordSuggestions.dismiss("beach") }
            await waitUntil { model.keywordSuggestions.revision > dismissed }
            // Required: without the step, the undo below would wait for a change that never comes.
            try #require(library.undoManager.registrations == registrations + 1)
            #expect(library.undoManager.undoActionName == "Hide Suggestion")
            #expect(try await suggested(for: a, in: library).isEmpty)
            #expect(try await keywordNames(a.versionID, in: library).isEmpty)

            let undone = model.keywordSuggestions.revision
            library.undo()
            await waitUntil { model.keywordSuggestions.revision > undone }
            #expect(try await suggested(for: a, in: library) == ["beach"])

            let redone = model.keywordSuggestions.revision
            library.redo()
            await waitUntil { model.keywordSuggestions.revision > redone }
            #expect(try await suggested(for: a, in: library).isEmpty)
        }
    }

    /// A RAW+JPEG pair, listed as one photo: an accepted suggestion reaches
    /// both files (`ImagePairing`).
    @Test func aPairSharesAnAcceptedSuggestion() async throws {
        try await ScratchLibrary.with([.pair("P")]) { library throws in
            let model = library.model
            let listed = try #require(model.items.first)
            try await suggest("tree", for: listed, in: library)
            model.setFocus(0)
            let revision = model.keywordSuggestions.revision
            library.inEvent { model.keywordSuggestions.accept("tree") }
            await waitUntil { model.keywordSuggestions.revision > revision }
            #expect(try await keywordNames(try await library.versionID(ofFile: "P.DNG"), in: library) == ["tree"])
            #expect(try await keywordNames(try await library.versionID(ofFile: "P.JPG"), in: library) == ["tree"])
        }
    }

    /// Stores `name` as an open suggestion for the master `item` is analyzed
    /// through (a pair's JPEG), as an analysis would.
    private func suggest(_ name: String, for item: CatalogItem, in library: ScratchLibrary) async throws {
        let target = try #require(try await library.catalog.analysisTargets(forVersions: [item.versionID],
                                                                            analysisVersion: 1).first)
        try await library.catalog.storeSuggestions([SuggestedKeyword(name: name, confidence: 0.9)],
                                                   forImage: target.imageID, analysisVersion: 1)
    }

    private func suggested(for item: CatalogItem, in library: ScratchLibrary) async throws -> [String] {
        try await library.catalog.suggestionSummary(forVersions: [item.versionID]).suggestions.map(\.name)
    }

    private func keywordNames(_ versionID: Int64, in library: ScratchLibrary) async throws -> [String] {
        try await library.catalog.keywords(forVersion: versionID).map(\.name).sorted()
    }
}

/// Suggests one keyword for every image, counting the images it is asked
/// about; the first answer waits for `gate`, so a test can ask for more
/// while an analysis runs.
private final class HeldSuggester: KeywordSuggester, Sendable {
    let name: String
    let gate = Gate()
    private let count = Mutex(0)

    init(name: String) {
        self.name = name
    }

    var analysisVersion: Int { 1 }

    var calls: Int { count.withLock { $0 } }

    func suggestions(for image: CGImage) async throws -> [SuggestedKeyword] {
        let call = count.withLock { count -> Int in
            count += 1
            return count
        }
        if call == 1 { await gate.wait() }
        return [SuggestedKeyword(name: name, confidence: 0.8)]
    }
}

/// L-T5. Adding folders without copying: each folder becomes a project of
/// its own, imported in place; one Activity message for a batch; drops of
/// things that are not folders; cancelling.
@MainActor
@Suite("Folder import", .timeLimit(.minutes(10)))
struct FolderImportTests {
    /// One folder: a project named after it, selected; one Activity message;
    /// progress cleared; the masters stay where they were, unchanged, and
    /// nothing is copied beside them.
    @Test func aFolderBecomesAProjectInPlace() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let model = library.model
            let trip = try folder("Trip", photos: ["T1", "T2"], in: library)
            let bytes = try masters(in: trip)
            let posted = model.activity.messages.count

            model.folderImport.importFolder(trip)
            #expect(model.folderImport.isRunning)
            await waitUntil { model.activity.messages.count > posted }
            await pollUntil { !model.folderImport.isRunning }

            #expect(model.activity.messages.count == posted + 1)
            let message = try #require(model.activity.messages.last)
            #expect(message.text == "Imported: 2. Already in the library: 0.")
            #expect(message.title == ActivityTitle.addFolder("Trip"))
            #expect(!message.isWarning)
            let project = try #require(model.projects.first { $0.project.name == "Trip" })
            #expect(project.versionCount == 2)
            #expect(model.sidebarSelection == .project(project.id))
            #expect(model.folderImport.progress == nil && model.folderImport.batch == nil && !model.folderImport.isImporting)

            #expect(try masters(in: trip) == bytes)
            let paths = try await library.catalog.libraryItems(matching: LibraryFilter(scope: .project(project.id)))
                .map(\.relativePath).sorted()
            #expect(paths.count == 2)
            #expect(paths.allSatisfy { $0.hasSuffix("Trip/T1.JPG") || $0.hasSuffix("Trip/T2.JPG") })
        }
    }

    /// Two folders in one drop: one project each, one message for the
    /// batch, and the first new project selected.
    @Test func twoFoldersAreOneBatch() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let model = library.model
            let first = try folder("First", photos: ["F1"], in: library)
            let second = try folder("Second", photos: ["S1", "S2"], in: library)
            let posted = model.activity.messages.count

            model.folderImport.importFolders([first, second])
            await waitUntil { model.activity.messages.count > posted }
            await pollUntil { !model.folderImport.isRunning }

            #expect(model.activity.messages.count == posted + 1)
            let message = try #require(model.activity.messages.last)
            #expect(message.text == "2 folders. Imported: 3. Already in the library: 0.")
            #expect(message.title == ActivityTitle.addFolders(2))
            let firstProject = try #require(model.projects.first { $0.project.name == "First" })
            #expect(model.projects.contains { $0.project.name == "Second" && $0.versionCount == 2 })
            #expect(model.sidebarSelection == .project(firstProject.id))
            #expect(model.folderImport.batch == nil && model.folderImport.progress == nil)
        }
    }

    /// A drop of a file alone imports nothing and warns at once; a folder
    /// dropped with a file imports and says the file was ignored.
    @Test func whatIsNotAFolderIsIgnored() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let model = library.model
            let stray = library.root.appending(path: "Stray.JPG")
            try SyntheticImages.writeJPEG(to: stray, width: 32, height: 32, seed: 9)

            var posted = model.activity.messages.count
            model.folderImport.importFolders([stray])
            #expect(!model.folderImport.isRunning)
            #expect(model.activity.messages.count == posted + 1)
            var message = try #require(model.activity.messages.last)
            #expect(message.text == "Only folders can be imported. Drag in a folder of photos.")
            #expect(message.title == ActivityTitle.addFolder(nil))
            #expect(message.isWarning)

            let trip = try folder("Trip", photos: ["T1"], in: library)
            posted = model.activity.messages.count
            model.folderImport.importFolders([trip, stray])
            await waitUntil { model.activity.messages.count > posted }
            await pollUntil { !model.folderImport.isRunning }
            message = try #require(model.activity.messages.last)
            #expect(message.text == "Imported: 1. Already in the library: 0. Ignored 1 items that are not folders.")
        }
    }

    /// Stop before the first folder is read: "Import cancelled.", no project.
    @Test func cancellingSaysSo() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let model = library.model
            let trip = try folder("Trip", photos: ["T1"], in: library)
            let posted = model.activity.messages.count

            model.folderImport.importFolder(trip)
            model.folderImport.cancel()
            await waitUntil { model.activity.messages.count > posted }
            await pollUntil { !model.folderImport.isRunning }

            let message = try #require(model.activity.messages.last)
            #expect(message.text == "Import cancelled.")
            #expect(message.title == ActivityTitle.addFolder("Trip"))
            #expect(!model.projects.contains { $0.project.name == "Trip" })
            #expect(model.folderImport.progress == nil && model.folderImport.batch == nil)
        }
    }

    /// The new photos are analyzed for keyword suggestions (added with L5,
    /// with a suggester of the test's own); the photo already there is not.
    @Test func importedPhotosAreAnalyzed() async throws {
        let suggester = HeldSuggester(name: "harbour")
        suggester.gate.open()
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true, suggester: suggester) { library throws in
            let model = library.model
            let trip = try folder("Trip", photos: ["T1"], in: library)
            let posted = model.activity.messages.count
            let revision = model.keywordSuggestions.revision

            model.folderImport.importFolder(trip)
            await waitUntil { model.activity.messages.count > posted }
            // Asked for before the batch's message: running, or already done.
            try #require(model.keywordSuggestions.analysisTask != nil || suggester.calls == 1)
            await waitUntil { model.keywordSuggestions.progress == nil && model.keywordSuggestions.revision > revision }

            #expect(suggester.calls == 1)
            let project = try #require(model.projects.first { $0.project.name == "Trip" })
            let imported = try await library.catalog.libraryItems(matching: LibraryFilter(scope: .project(project.id)))
            #expect(try await library.catalog.suggestionSummary(forVersions: imported.map(\.versionID))
                .suggestions.map(\.name) == ["harbour"])
            await pollUntil { !model.folderImport.isRunning }
        }
    }

    /// A folder of JPEGs at `<root>/<name>`.
    private func folder(_ name: String, photos: [String], in library: ScratchLibrary) throws -> URL {
        let folder = library.root.appending(path: name, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for photo in photos {
            // A seed of its own per name, so no two photos have the same bytes
            // (the importer would find the second already in the library).
            let seed = photo.utf8.reduce(UInt64(1000)) { $0 &* 31 &+ UInt64($1) }
            try SyntheticImages.writeJPEG(to: folder.appending(path: "\(photo).JPG"), width: 48, height: 32, seed: seed)
        }
        return folder
    }

    /// Every file in `folder` with its bytes.
    private func masters(in folder: URL) throws -> [String: Data] {
        var files: [String: Data] = [:]
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) {
            files[name] = try Data(contentsOf: folder.appending(path: name))
        }
        return files
    }
}

/// L-T6. Sidecar writing: turned on, it writes the catalog's values after
/// each change; paused, a run writes nothing until it is resumed; a removal
/// pauses it while the removal's catalog write runs and resumes it after;
/// another app's edit is counted, not overwritten, and settled. A paused
/// queue shows as a run that writes nothing (`SidecarSync.processQueue`).
/// The harness pins sidecar writing off (`TestDefaults`), so each test that
/// needs the model's runs turns it on and off again.
@MainActor
@Suite("Sidecar sync", .timeLimit(.minutes(10)))
struct SidecarSyncModelTests {
    /// Off, a change schedules no run and no sidecar appears; turned on, a
    /// run starts and writes the change made while off; a later change is
    /// written after its write.
    @Test func turnedOnItWritesTheCatalogsValues() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let model = library.model
            defer { model.sidecarSync.writesSidecars = false }
            let sidecar = library.photos.appending(path: "A.xmp")
            try library.select("A.JPG")
            library.inEvent { model.perform(.setRating(Rating(clamping: 3))) }
            await library.settle()
            #expect(model.sidecarSync.task == nil)
            #expect(!FileManager.default.fileExists(atPath: sidecar.path))

            model.sidecarSync.writesSidecars = true
            #expect(model.sidecarSync.task != nil)
            await syncRuns(model)
            #expect(try SidecarFiles.read(sidecar).values.rating == Rating(clamping: 3))

            library.inEvent { model.perform(.setRating(Rating(clamping: 4))) }
            await library.settle()
            await syncRuns(model)
            #expect(try SidecarFiles.read(sidecar).values.rating == Rating(clamping: 4))
        }
    }

    /// A removal waits behind a change queued before it: afterwards the
    /// change is written, and a later change is written too (the queue was
    /// resumed after the removal). That the removed photo gets no sidecar is
    /// `aRemovalPausesSidecarWritingWhileItRuns`.
    @Test func aRemovalResumesSidecarWritingWhenItEnds() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let model = library.model
            defer { model.sidecarSync.writesSidecars = false }
            model.sidecarSync.writesSidecars = true
            await syncRuns(model)
            let a = library.photos.appending(path: "A.xmp")

            try library.select("B.JPG")
            model.removeTargetsFromLibrary()
            await waitUntil { model.pendingRemoval != nil }
            let pending = try #require(model.pendingRemoval)

            // The rating and the removal queue behind the gate, in that order.
            let gate = Gate()
            defer { gate.open() }
            model.writes.enqueue { await gate.wait() }
            try library.select("A.JPG")
            library.inEvent { model.perform(.setRating(Rating(clamping: 2))) }
            model.confirmRemoval(pending)
            gate.open()
            await waitUntil { !model.isRemoving }
            await library.settle()
            await syncRuns(model)

            #expect(!model.items.contains { $0.fileName == "B.JPG" })
            #expect(try SidecarFiles.read(a).values.rating == Rating(clamping: 2))

            try library.select("A.JPG")
            library.inEvent { model.perform(.setRating(Rating(clamping: 5))) }
            await library.settle()
            await syncRuns(model)
            #expect(try SidecarFiles.read(a).values.rating == Rating(clamping: 5))
        }
    }

    /// Paused, a run started by a change writes nothing and the change stays
    /// queued; resumed, the next run writes it.
    @Test func pausedItWritesNothingUntilResumed() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let model = library.model
            defer { model.sidecarSync.writesSidecars = false }
            let sidecar = library.photos.appending(path: "A.xmp")
            model.sidecarSync.writesSidecars = true
            await syncRuns(model)

            await model.sidecarSync.pause()
            try library.select("A.JPG")
            library.inEvent { model.perform(.setRating(Rating(clamping: 3))) }
            await library.settle()
            #expect(model.sidecarSync.task != nil)
            await syncRuns(model)
            #expect(!FileManager.default.fileExists(atPath: sidecar.path))

            model.sidecarSync.resume()
            await syncRuns(model)
            #expect(try SidecarFiles.read(sidecar).values.rating == Rating(clamping: 3))
        }
    }

    /// While the removal's catalog write runs, the queue is paused: a run
    /// started then writes nothing, neither for the photo being removed nor
    /// for the other. The write is held from inside, by a trigger on the
    /// removal's own delete, so nothing depends on timing: unpaused, the run
    /// reads the queue as committed before the removal (both photos) and
    /// writes their sidecars before it waits for the held write. Once the
    /// removal ends, the queue is resumed and a run writes A only.
    @Test func aRemovalPausesSidecarWritingWhileItRuns() async throws {
        // Writing stays off, so the only runs are the test's own.
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let model = library.model
            let a = library.photos.appending(path: "A.xmp")
            let b = library.photos.appending(path: "B.xmp")
            func written() -> Bool {
                FileManager.default.fileExists(atPath: a.path) || FileManager.default.fileExists(atPath: b.path)
            }
            try library.select("A.JPG")
            library.inEvent { model.perform(.setRating(Rating(clamping: 2))) }
            try library.select("B.JPG")
            library.inEvent { model.perform(.setRating(Rating(clamping: 1))) }
            await library.settle()

            let hold = HeldWrite()
            defer { hold.release() }
            try library.catalog.database.write { db in
                db.add(function: DatabaseFunction("hold_removal", argumentCount: 0) { _ in
                    hold.enterAndWait()
                    return nil
                })
                try db.execute(sql: """
                    CREATE TEMP TRIGGER hold_removal AFTER DELETE ON main.image
                    BEGIN SELECT hold_removal(); END
                    """)
            }

            model.removeTargetsFromLibrary()
            await waitUntil { model.pendingRemoval != nil }
            model.confirmRemoval(try #require(model.pendingRemoval))
            await pollUntil { hold.entered }

            let mounted = model.onlineVolumeIDs
            let sidecars = model.sidecars
            let ran = Mutex(false)
            let run = Task { () -> SidecarSync.Report in
                defer { ran.withLock { $0 = true } }
                return try await sidecars.processQueue(mountedVolumes: mounted)
            }
            await pollUntil { ran.withLock { $0 } || written() }
            #expect(!written())
            hold.release()
            #expect(try await run.value == SidecarSync.Report())

            await waitUntil { !model.isRemoving }
            await library.settle()
            try library.catalog.database.write { db in
                try db.execute(sql: "DROP TRIGGER hold_removal")
            }
            #expect(!model.items.contains { $0.fileName == "B.JPG" })
            let after = try await sidecars.processQueue(mountedVolumes: mounted)
            #expect(after.written == 1)
            #expect(try SidecarFiles.read(a).values.rating == Rating(clamping: 2))
            #expect(!FileManager.default.fileExists(atPath: b.path))
        }
    }

    /// Another app changes a sidecar: the check counts it and moves the
    /// revision on; the next run leaves that file alone; keeping the
    /// library's values settles it, writes them, and the Changed on Disk
    /// source hands back to All Photos once nothing is left in it.
    @Test func anOutsideEditIsCountedLeftAloneAndSettled() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")], loadsVolumes: true) { library throws in
            let model = library.model
            defer { model.sidecarSync.writesSidecars = false }
            let sidecar = library.photos.appending(path: "A.xmp")
            let id = try library.item("A.JPG").versionID
            model.sidecarSync.writesSidecars = true
            try library.select("A.JPG")
            library.inEvent { model.perform(.setRating(Rating(clamping: 3))) }
            await library.settle()
            await syncRuns(model)
            #expect(model.sidecarSync.diskChangeCount == 0)

            // Another app: a different rating, saved later.
            let written = try SidecarFiles.read(sidecar).values
            var theirs = written
            theirs.rating = Rating(clamping: 5)
            _ = try SidecarFiles.write(theirs, previous: written, to: sidecar)
            try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(5)], ofItemAtPath: sidecar.path)

            let revision = model.sidecarSync.diskChangeRevision
            model.sidecarSync.checkForDiskChanges()
            let check = try #require(model.sidecarSync.diskCheckTask)
            await check.value
            #expect(model.sidecarSync.diskChangeCount == 1)
            #expect(model.sidecarSync.diskChangeRevision > revision)
            #expect(!model.sidecarSync.isCheckingDisk)
            #expect(model.sidecarSync.diskCheckTask == nil)

            // The library changes the photo again: its sidecar is not written over.
            library.inEvent { model.perform(.setRating(Rating(clamping: 4))) }
            await library.settle()
            await syncRuns(model)
            #expect(try SidecarFiles.read(sidecar).values.rating == Rating(clamping: 5))

            // Changed on Disk lists A alone (All Photos lists A and B). No
            // reload is under way after this (`items` itself is not observed).
            model.sidebarSelection = .changedOnDisk
            await pollUntil { model.itemsAreLoaded }
            #expect(model.items.map(\.fileName) == ["A.JPG"])
            let changes = try await library.catalog.diskChanges(forVersions: [id])
            #expect(changes.count == 1)
            // Settling reads the count again, then the list: once the list
            // has moved on (no other reload was under way), the count is read.
            let listed = model.itemsRevision
            model.sidecarSync.resolveDiskChanges(changes, with: .keepLibrary)
            await waitUntil { model.itemsRevision > listed }
            #expect(model.sidecarSync.diskChangeCount == 0)
            #expect(model.sidebarSelection == .allPhotos)
            await library.settle()
            await syncRuns(model)
            #expect(try SidecarFiles.read(sidecar).values.rating == Rating(clamping: 4))
        }
    }

    /// Holds the catalog's writer inside a write, from a SQL function the
    /// write calls, until the test releases it. The wait is bounded only so
    /// that a failing test cannot hold the writer for good.
    private final class HeldWrite: Sendable {
        private let state = Mutex(false)
        private let gate = DispatchSemaphore(value: 0)

        var entered: Bool { state.withLock { $0 } }

        /// Called on the writer's thread; holds it once.
        func enterAndWait() {
            let first = state.withLock { entered in
                defer { entered = true }
                return !entered
            }
            if first { _ = gate.wait(timeout: .now() + .seconds(60)) }
        }

        func release() { gate.signal() }
    }

    /// Waits for sidecar runs until none is running or queued. Each run is a
    /// task the model holds, and clears it as it ends; one asked for while
    /// another runs goes after it. The same task twice is a finished run
    /// that kept its task: an issue at once, not a loop that never yields.
    private func syncRuns(_ model: LibraryModel) async {
        var last: Task<Void, Never>?
        while let task = model.sidecarSync.task {
            if task == last {
                Issue.record("A finished sidecar run left its task set")
                return
            }
            await task.value
            last = task
        }
    }
}
