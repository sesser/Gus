import CoreMedia
import Foundation
import GRDB
@testable import PhotoApp
import PhotoCore
import PhotoFixtures
import Testing

/// A write on the window's chain that fails (issue #399): the catalog is the
/// truth, so the window goes back to what it holds, undo and redo are
/// emptied, and Activity has one warning per burst of failures.
///
/// Writes fail through `SimulatedWriteFailures`, a transaction observer
/// that refuses each commit as a full disk would (`SQLITE_FULL`), so the
/// catalog is left exactly as it was.
@MainActor
@Suite("A failed save puts the window back to the catalog", .timeLimit(.minutes(10)))
struct FailedSaveTests {
    /// A rating whose write fails, made by an undo: the photo shows the
    /// catalog's rating again, undo and redo are both empty, and one
    /// warning says so, titled Save Changes (not after a step: here the
    /// step on top of the undo stack is the one below the failed undo).
    @Test func aFailedCullingWriteRestoresTheCatalogsValuesAndEmptiesUndoAndRedo() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")]) { library throws in
            let model = library.model
            try library.select("A.JPG")
            let id = try library.item("A.JPG").versionID
            library.inEvent { model.perform(.setRating(Rating(clamping: 3))) }
            library.inEvent { model.perform(.setRating(Rating(clamping: 4))) }
            await library.settle()
            let posts = library.activityPosts

            let failures = library.failWrites()
            // The undo's write (back to 3) fails: Redo would now offer a step that never happened.
            library.undo()
            #expect(try library.culling("A.JPG").rating == Rating(clamping: 3))
            #expect(model.undoManager.canRedo)
            await library.restored(1)

            #expect(failures.failedCommits == 1)
            #expect(try await library.version(id).rating == Rating(clamping: 4))
            #expect(try library.culling("A.JPG").rating == Rating(clamping: 4))
            #expect(!model.undoManager.canUndo)
            #expect(!model.undoManager.canRedo)
            #expect(library.activityPosts == posts + 1)
            let warning = try #require(model.activity.messages.last)
            #expect(warning.isWarning)
            #expect(warning.title == ActivityTitle.saveChanges)
            #expect(warning.text.hasPrefix(SaveFailureText.notSaved(count: 1) + "\n"))
            #expect(!model.isRestoringAfterFailedSave)
        }
    }

    /// The default for writes queued behind a failed one: they still run.
    /// One photo's rating fails, the next photo's, queued right behind it,
    /// is saved; the window ends equal to the catalog, and the step of the
    /// saved change is emptied with the rest (it was registered before the
    /// window was put back).
    @Test func aFailedWriteFollowedByASuccessfulOneEndsWithTheModelEqualToTheCatalog() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B"), .jpeg("C")]) { library throws in
            let model = library.model
            let names = ["A.JPG", "B.JPG", "C.JPG"]
            let failures = library.failWrites(count: 1)
            try library.select("A.JPG")
            library.inEvent { model.perform(.setRating(Rating(clamping: 5))) }
            try library.select("B.JPG")
            library.inEvent { model.perform(.setFlag(.picked)) }
            await library.restored(1)

            #expect(failures.failedCommits == 1)
            #expect(try library.culling("A.JPG") == Culling())
            #expect(try library.culling("B.JPG") == Culling(flag: .picked))
            #expect(try library.shown(names) == (try await library.stored(names)))
            #expect(!model.undoManager.canUndo)
            #expect(library.model.focusedItem?.fileName == "B.JPG")
        }
    }

    /// Several failures before the window is put back (a full disk during
    /// fast culling) give one restore and one warning that counts them; a
    /// later failure, after that restore, gives its own.
    @Test func aBurstOfFailuresGivesOneWarningAndALaterFailureItsOwn() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B"), .jpeg("C"), .jpeg("D"), .jpeg("E")]) { library throws in
            let model = library.model
            let names = model.items.map(\.fileName)
            let posts = library.activityPosts
            let failures = library.failWrites()
            for (step, name) in names.enumerated() {
                try library.select(name)
                library.inEvent { model.perform(.setRating(Rating(clamping: step + 1))) }
            }
            await library.restored(1)

            #expect(failures.failedCommits == names.count)
            #expect(model.failedSaveRestores == 1)
            #expect(library.activityPosts == posts + 1)
            let warning = try #require(model.activity.messages.last)
            #expect(warning.text.hasPrefix(SaveFailureText.notSaved(count: names.count) + "\n"))
            #expect(warning.title == ActivityTitle.saveChanges)
            #expect(model.items.allSatisfy { $0.rating == .unrated })
            #expect(!model.undoManager.canUndo)

            // A separate failure later: a restore and a warning of its own.
            failures.failNext(1)
            try library.select("A.JPG")
            library.inEvent { model.perform(.setFlag(.rejected)) }
            await library.restored(2)
            #expect(library.activityPosts == posts + 2)
            #expect(try library.culling("A.JPG") == Culling())
        }
    }

    /// A failure while an undo group opened by hand is still open (the debug
    /// script's group around a command, with grouping by event off): the
    /// window is put back at once, and undo and redo are emptied when the
    /// group closes. Emptying them inside it would drop the group, and its
    /// `endUndoGrouping` would raise.
    @Test func aFailureInsideAnOpenUndoGroupEmptiesTheStackWhenTheGroupCloses() async throws {
        try await ScratchLibrary.with([.jpeg("A")]) { library throws in
            let model = library.model
            let undoManager = library.undoManager
            try library.select("A.JPG")
            library.failWrites()
            undoManager.beginUndoGrouping()
            model.perform(.setRating(Rating(clamping: 5)))
            await library.restored(1)

            #expect(try library.culling("A.JPG") == Culling())
            #expect(undoManager.groupingLevel == 1)
            undoManager.endUndoGrouping()
            #expect(!undoManager.canUndo)
            #expect(!undoManager.canRedo)
        }
    }

    /// The selection is kept through the restore: a label on three selected
    /// photos that fails leaves the three selected, with their labels back.
    @Test func aFailedChangeToASelectionKeepsTheSelection() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B"), .jpeg("C"), .jpeg("D")]) { library throws in
            let model = library.model
            model.setFocus(1)
            model.setFocus(3, extend: true)
            let selected = model.actionTargetVersionIDs
            #expect(selected.count == 3)
            library.failWrites()
            library.inEvent { model.perform(.setColorLabel(.purple)) }
            #expect(model.items.count { $0.colorLabel == .purple } == 3)
            await library.restored(1)

            #expect(model.items.allSatisfy { $0.colorLabel == ColorLabel.none })
            #expect(Set(model.actionTargetVersionIDs) == Set(selected))
            #expect(!model.undoManager.canUndo)
        }
    }

    /// A RAW+JPEG pair shown as two photos: a failed change shows on both
    /// cells at once, and the restore puts both back, as the catalog has
    /// both halves.
    @Test func aFailedWriteToAPairRestoresBothHalves() async throws {
        try await ScratchLibrary.with([.pair("P")]) { library throws in
            let model = library.model
            let before = model.itemsRevision
            model.groupPairs = false
            await waitUntil { model.itemsRevision > before && model.items.count == 2 }
            try library.select("P.JPG")
            let raw = try library.item("P.DNG").versionID
            let jpeg = try library.item("P.JPG").versionID
            library.inEvent { model.perform(.setColorLabel(.red)) }
            await library.settle()

            library.failWrites()
            library.inEvent { model.perform(.setColorLabel(.blue)) }
            #expect(try library.item("P.DNG").colorLabel == .blue)
            await library.restored(1)

            #expect(try library.item("P.JPG").colorLabel == .red)
            #expect(try library.item("P.DNG").colorLabel == .red)
            #expect(try await library.version(raw).colorLabel == .red)
            #expect(try await library.version(jpeg).colorLabel == .red)
            #expect(!model.undoManager.canUndo)
        }
    }

    /// An edit whose save fails: the editor goes back to the saved stack,
    /// the grid's item keeps the saved stack's hash, no preview of the
    /// unsaved edit is cached, and undo is empty.
    @Test func aFailedEditSaveRestoresTheSavedStackAndCachesNoPreviewOfIt() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let model = library.model
            let editor = model.editor
            let id = try await library.open("A.JPG")
            library.inEvent { editor.change("Exposure", phase: .committed) { $0.exposure.ev = 0.5 } }
            await library.settle()
            let saved = editor.savedAdjustments

            library.failWrites()
            library.inEvent { editor.change("Exposure", phase: .changing) { $0.exposure.ev = 1.2 } }
            library.inEvent { editor.change("Exposure", phase: .committed) { $0.exposure.ev = 1.5 } }
            let unsaved = editor.savedAdjustments
            #expect(unsaved.exposure.ev == 1.5)
            await library.restored(1)

            #expect(editor.state == .ready)
            #expect(editor.adjustments == saved)
            #expect(editor.savedAdjustments == saved)
            #expect(try await library.savedAdjustments(id) == saved)
            let item = try library.item("A.JPG")
            #expect(item.editStackHash == saved.editStack.renderHash)
            #expect(try await library.catalog.editHistory(forVersion: id).count == 1)
            #expect(!model.undoManager.canUndo)

            // The loupe goes back to the saved edit's renditions, and a frame of the saved values
            // replaces the unsaved one; nothing of the unsaved edit is cached.
            #expect(!editor.showsLive)
            if editor.savedAdjustments == saved {
                await waitUntil {
                    _ = editor.frameRevision
                    return editor.frame?.adjustments == saved
                }
            }
            var unsavedItem = item
            unsavedItem.editStackHash = unsaved.editStack.renderHash
            for tier in PreviewTier.allCases {
                let request = try #require(model.previewRequest(for: unsavedItem, tier: tier))
                #expect(model.previews.memoryCachedImage(for: request) == nil)
                #expect(!model.previews.cache.contains(request.key))
            }
        }
    }

    /// The refusal of a write over a stored stack this build can't read
    /// goes the same way: nothing is written, and the open editor, put back
    /// to the catalog, finds the stack unreadable and turns editing off, as
    /// when such a photo is opened.
    @Test func aRefusedWriteOverAnUnreadableStackTurnsTheEditorOff() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let model = library.model
            let editor = model.editor
            let id = try await library.open("A.JPG")
            // Written under the open editor, as only another build could.
            try await library.storeStack(FailedSaveTests.newerJSON, forVersion: id)

            library.inEvent { editor.change("Exposure", phase: .committed) { $0.exposure.ev = 1 } }
            await library.restored(1)

            #expect(editor.state == .unreadable(.newerVersion(99)))
            #expect(try await library.version(id).editStack == FailedSaveTests.newerJSON)
            #expect(!model.undoManager.canUndo)
        }
    }

    /// Where the catalog leaves unreadable stacks alone without failing (a
    /// paste or preset), nothing is restored and undo keeps the step: only
    /// a failed write empties it.
    @Test func aBatchChangeSkippingAnUnreadableStackRestoresNothing() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")]) { library throws in
            let model = library.model
            let a = try library.item("A.JPG").versionID
            let b = try library.item("B.JPG").versionID
            try await library.storeStack(FailedSaveTests.newerJSON, forVersion: b)
            let posts = library.activityPosts

            library.inEvent {
                model.changeAdjustments(ofVersions: [a, b], actionName: "Paste Adjustments") { values in
                    var changed = values
                    changed.exposure.ev = 0.7
                    return changed
                }
            }
            // The batch's own warning, posted once its write has landed.
            await waitUntil { model.activity.messages.contains(where: \.isWarning) }

            #expect(try await library.savedAdjustments(a).exposure.ev == 0.7)
            #expect(try await library.version(b).editStack == FailedSaveTests.newerJSON)
            #expect(model.failedSaveRestores == 0)
            #expect(!model.isRestoringAfterFailedSave)
            #expect(model.undoManager.undoActionName == "Paste Adjustments")
            #expect(library.activityPosts == posts + 1)
            #expect(!model.activity.messages.contains { $0.text.hasPrefix(SaveFailureText.notSaved(count: 1)) })
        }
    }

    /// A keyword added to a photo whose write fails: the keyword list and
    /// the catalog have none of it, and the undo step is gone.
    @Test func aFailedKeywordChangeLeavesNoStepAndNoKeyword() async throws {
        try await ScratchLibrary.with([.jpeg("A")]) { library throws in
            let model = library.model
            let id = try library.item("A.JPG").versionID
            library.failWrites()
            library.inEvent { model.addKeywords(["Harbour"], to: [id]) }
            #expect(model.undoManager.undoActionName == "Add Keyword")
            await library.restored(1)

            #expect(!model.keywords.contains { $0.name == "Harbour" })
            #expect(try await library.catalog.keywordSummaries().isEmpty)
            #expect(!model.undoManager.canUndo)
            let warning = try #require(model.activity.messages.last)
            #expect(warning.title == ActivityTitle.saveChanges)
        }
    }

    /// An album renamed in the sidebar shows the new name at once; when its
    /// write fails the sidebar has the catalog's name again. Adding photos
    /// to it, failing later, is a separate failure with its own restore.
    @Test func aFailedAlbumChangeShowsTheCatalogsAlbum() async throws {
        try await ScratchLibrary.with([.jpeg("A")]) { library throws in
            let model = library.model
            let id = try library.item("A.JPG").versionID
            library.inEvent { model.createAlbum(named: "Trip", projectID: nil, adding: []) }
            await library.settle()
            await waitUntil { model.albums.count == 1 }
            let album = try #require(model.albums.first).id

            let failures = library.failWrites()
            library.inEvent { model.renameAlbum(album, to: "Holiday") }
            #expect(model.albums.first?.album.name == "Holiday")
            await library.restored(1)
            #expect(model.albums.first?.album.name == "Trip")
            #expect(try await library.catalog.albumSummaries().map(\.album.name) == ["Trip"])
            #expect(!model.undoManager.canUndo)

            failures.failNext(1)
            library.inEvent { model.addToAlbum(album, versionIDs: [id]) }
            #expect(model.undoManager.undoActionName == "Add to Album")
            await library.restored(2)
            #expect(try await library.catalog.versionIDs(inAlbum: album).isEmpty)
            #expect(model.albums.first?.count == 0)
            #expect(!model.undoManager.canUndo)
        }
    }

    /// The two rules the restore rests on (code review C3). A rating on A
    /// fails while an edit of C is held on the chain: undo is emptied at
    /// once. B is rated after the failure has reached the window, its step
    /// registered from values the restore will replace. Nothing is restored
    /// while the held write runs; once it ends, the window equals the
    /// catalog, B's rating and C's edit are kept, and B's step is gone too.
    @Test func theRestoreWaitsForQueuedWritesAndEmptiesUndoAgain() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B"), .jpeg("C")]) { library throws in
            let model = library.model
            let names = ["A.JPG", "B.JPG", "C.JPG"]
            let c = try library.item("C.JPG").versionID
            let gate = Gate()
            defer { gate.open() }
            let failures = library.failWrites(count: 1)
            try library.select("A.JPG")
            library.inEvent { model.perform(.setRating(Rating(clamping: 5))) }
            library.inEvent {
                model.changeAdjustments(ofVersions: [c], actionName: "Exposure", preparing: {
                    await gate.wait()
                    return { _, values in
                        var changed = values
                        changed.exposure.ev = 0.5
                        return changed
                    }
                })
            }
            await pollUntil { failures.failedCommits == 1 && model.isRestoringAfterFailedSave }
            // Emptied at the failure, not only at the restore: A's step and C's.
            #expect(!model.undoManager.canUndo)
            #expect(!model.undoManager.canRedo)

            try library.select("B.JPG")
            library.inEvent { model.perform(.setRating(Rating(clamping: 2))) }
            #expect(model.undoManager.canUndo)
            // Every chance for a restore that doesn't wait for the chain to run.
            for _ in 0..<3 { _ = try await library.catalog.libraryItems(matching: model.filter) }
            for _ in 0..<200 { await Task.yield() }
            #expect(model.failedSaveRestores == 0)
            #expect(model.isRestoringAfterFailedSave)

            gate.open()
            await library.restored(1)
            #expect(try library.shown(names) == (try await library.stored(names)))
            #expect(try library.culling("A.JPG") == Culling())
            #expect(try library.culling("B.JPG") == Culling(rating: Rating(clamping: 2)))
            #expect(try await library.savedAdjustments(c).exposure.ev == 0.5)
            #expect(!model.undoManager.canUndo)
            #expect(!model.undoManager.canRedo)
        }
    }

    /// A failure that joins a burst empties undo at once as well: a step
    /// registered between two failures of one burst is gone before the
    /// restore (code review M8).
    @Test func eachFailureOfABurstEmptiesUndoAtOnce() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")]) { library throws in
            let model = library.model
            let first = Gate()
            let second = Gate()
            defer {
                first.open()
                second.open()
            }
            let failures = library.failWrites()
            try library.select("A.JPG")
            library.inEvent { model.perform(.setRating(Rating(clamping: 5))) }
            model.persist { await first.wait() }
            await pollUntil { failures.failedCommits == 1 && model.isRestoringAfterFailedSave }
            #expect(!model.undoManager.canUndo)

            try library.select("B.JPG")
            library.inEvent { model.perform(.setRating(Rating(clamping: 2))) }
            let secondStarted = Signal()
            model.persist {
                secondStarted.isSet = true
                await second.wait()
            }
            #expect(model.undoManager.canUndo)
            first.open()
            // The second gate's write has begun, so B's failure has been handled.
            await pollUntil { secondStarted.isSet }
            #expect(failures.failedCommits == 2)
            #expect(!model.undoManager.canUndo)
            #expect(model.failedSaveRestores == 0)

            second.open()
            await library.restored(1)
            #expect(try library.culling("B.JPG") == Culling())
            let warning = try #require(model.activity.messages.last)
            #expect(warning.text.hasPrefix(SaveFailureText.notSaved(count: 2) + "\n"))
            #expect(!model.undoManager.canUndo)
        }
    }

    /// The source changes while the restore reads the list (code review
    /// C2): the list read for All Photos is not put in place over the
    /// album's; the restore reads the album's and puts that in place with
    /// the rest of the restore.
    @Test func aSourceChangedDuringTheRestoreKeepsTheNewSourcesList() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B"), .jpeg("C")]) { library throws in
            let model = library.model
            let a = try library.item("A.JPG").versionID
            let b = try library.item("B.JPG").versionID
            library.inEvent { model.createAlbum(named: "Trip", projectID: nil, adding: [b]) }
            // A new album is selected in the sidebar once its write has landed: then back to All Photos.
            await waitUntil {
                if case .album = model.sidebarSelection { true } else { false }
            }
            let album = try #require(model.albums.first).id
            #expect(model.sidebarSelection == .album(album))
            model.sidebarSelection = .allPhotos
            // No reload left under way (not observed, so polled).
            await pollUntil { model.itemsAreLoaded && model.items.count == 3 && model.sourceTotal == 3 }
            let posts = library.activityPosts

            // Runs once the restore has read All Photos' list, before it puts it in place.
            model.restoreDidReadList = { [weak model] in
                guard let model else { return }
                model.restoreDidReadList = nil
                model.sidebarSelection = .album(album)
                // `items` is not observed: its observed stand-in and the total are read first.
                await waitUntil {
                    let total = model.sourceTotal
                    _ = model.itemsRevision
                    return model.items.map(\.fileName) == ["B.JPG"] && total == 1
                }
            }
            library.failWrites(count: 1)
            try library.select("A.JPG")
            library.inEvent { model.perform(.setRating(Rating(clamping: 5))) }
            await library.restored(1)

            #expect(model.restoreDidReadList == nil, "the restore's read never ran the hook")
            #expect(model.sidebarSelection == .album(album))
            #expect(model.items.map(\.fileName) == ["B.JPG"])
            #expect(model.sourceTotal == 1)
            #expect(try await library.version(a).rating == .unrated)
            #expect(!model.undoManager.canUndo)
            #expect(library.activityPosts == posts + 1)
        }
    }

    /// A search edit that changes no search term (a space) while the
    /// restore reads the list (code review C4): the filter differs, but no
    /// reload comes, so the restore reads the list again for the filter
    /// shown and puts it in place with the warning. A shows the catalog's
    /// rating, not the unsaved one.
    @Test func aSearchEditWithoutANewTermDuringTheRestoreStillRestoresTheList() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B"), .jpeg("C")]) { library throws in
            let model = library.model
            let names = ["A.JPG", "B.JPG", "C.JPG"]
            let posts = library.activityPosts
            model.restoreDidReadList = { [weak model] in
                guard let model else { return }
                model.restoreDidReadList = nil
                model.searchText = " "
            }
            library.failWrites(count: 1)
            try library.select("A.JPG")
            library.inEvent { model.perform(.setRating(Rating(clamping: 5))) }
            #expect(try library.culling("A.JPG").rating == Rating(clamping: 5))
            await library.restored(1)

            #expect(model.restoreDidReadList == nil, "the restore's read never ran the hook")
            #expect(model.searchText == " ")
            #expect(try library.culling("A.JPG") == Culling())
            #expect(try library.shown(names) == (try await library.stored(names)))
            #expect(model.focusedItem?.fileName == "A.JPG")
            #expect(!model.undoManager.canUndo)
            #expect(library.activityPosts == posts + 1)
        }
    }

    /// A reload begins while the restore reads (code review C5): an import
    /// writes the catalog outside the write chain and reloads, so its list
    /// has a photo the restore's read doesn't. The restore reads again
    /// rather than put its older list over the newer one: the new photo
    /// and the total stay.
    @Test func aReloadBegunDuringTheRestoreKeepsWhatItRead() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B"), .jpeg("C")]) { library throws in
            let model = library.model
            let names = ["A.JPG", "B.JPG", "C.JPG"]
            let later = library.root.appending(path: "Later", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: later, withIntermediateDirectories: true)
            try SyntheticImages.writeJPEG(to: later.appending(path: "D.JPG"), width: 96, height: 64, seed: 9)

            // As an import does: its commit, then the live refresh's reload (`importDidProgress`).
            model.restoreDidReadList = { [weak model] in
                guard let model else { return }
                model.restoreDidReadList = nil
                _ = try? await model.importer.importFolder(later, options: ImportOptions(projectName: "Later"))
                model.reloadItems(keepFocus: true)
                await waitUntil {
                    let total = model.sourceTotal
                    _ = model.itemsRevision
                    return model.items.count == 4 && total == 4
                }
            }
            library.failWrites(count: 1)
            try library.select("A.JPG")
            library.inEvent { model.perform(.setRating(Rating(clamping: 5))) }
            await library.restored(1)

            #expect(model.restoreDidReadList == nil, "the restore's read never ran the hook")
            #expect(try await library.catalog.libraryItems(matching: model.filter).count == 4)
            #expect(model.items.map(\.fileName).sorted() == ["A.JPG", "B.JPG", "C.JPG", "D.JPG"])
            #expect(model.sourceTotal == 4)
            #expect(try library.shown(names) == (try await library.stored(names)))
            #expect(try library.culling("A.JPG") == Culling())
            #expect(model.focusedItem?.fileName == "A.JPG")
            #expect(!model.undoManager.canUndo)
        }
    }

    /// The Info tab, the suggestions and History are told to read the
    /// catalog again (QA Q2), whatever the failed change was: a rating here.
    /// (The Info field's own reset, `MetadataTextField.restoreRevision`,
    /// needs a window: manual check P1.)
    @Test func theRestoreAsksInfoSuggestionsAndHistoryToReadAgain() async throws {
        try await ScratchLibrary.with([.jpeg("A")]) { library throws in
            let model = library.model
            try library.select("A.JPG")
            await library.settle()
            let before = (model.descriptionRevision, model.keywordSuggestions.revision, model.history.revision,
                          model.failedSaveRestores, model.sidecarSync.diskChangeRevision)
            library.failWrites(count: 1)
            library.inEvent { model.perform(.setRating(Rating(clamping: 5))) }
            await library.restored(1)

            #expect(model.descriptionRevision > before.0)
            #expect(model.keywordSuggestions.revision > before.1)
            #expect(model.history.revision > before.2)
            #expect(model.failedSaveRestores == before.3 + 1)
            // Issue #404, L-T7: the outside-changes count is read again too.
            #expect(model.sidecarSync.diskChangeRevision > before.4)
        }
    }

    /// An open editor whose saved values are the catalog's is left alone
    /// when another change fails (QA Q4): a slider drag over a saved
    /// exposure stays under way, its values on screen, while a rating fails
    /// and the window is put back.
    @Test func aGestureOverSavedValuesIsLeftAloneWhenAnotherSaveFails() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let model = library.model
            let editor = model.editor
            let id = try await library.open("A.JPG")
            library.inEvent { editor.change("Exposure", phase: .committed) { $0.exposure.ev = 0.5 } }
            await library.settle()
            let saved = editor.savedAdjustments
            #expect(try await library.savedAdjustments(id) == saved)

            library.inEvent { editor.change("Exposure", phase: .changing) { $0.exposure.ev = 0.9 } }
            library.failWrites(count: 1)
            library.inEvent { model.perform(.setRating(Rating(clamping: 5))) }
            await library.restored(1)

            #expect(editor.state == .ready)
            #expect(editor.adjustments.exposure.ev == 0.9)
            #expect(editor.savedAdjustments == saved)
            #expect(editor.showsLive)
            #expect(try library.culling("A.JPG") == Culling())
        }
    }

    /// What a later build might write: a schema this build does not know.
    static let newerJSON = #"{"operations":[{"id":"7D6F0B0A-3C55-4C8E-9A64-0F1D2E3C4B5A","isEnabled":true,"#
        + #""kind":"localAdjustments","kindVersion":1,"parameters":{"masks":[{"amount":80}]}}],"schemaVersion":99}"#
}

/// The failed-save rule for the video loupe (issue #399, QA Q1), in a suite of
/// its own: opening a video takes minutes on the CI runner (the four video
/// suites in PhotoCoreTests with limits ran 462 to 521 s there, their wait at
/// the video gate included, in runs 49882800822 and 50332201131, and now carry
/// 20 minutes, `.videoTimeLimit`). It was
/// split off when `FailedSaveTests` had a one-minute limit, and Swift Testing
/// gives a test the shortest of its own and its suite's `.timeLimit`s, so a
/// longer limit on the test could not lift it (issue #410). Both suites now
/// carry 10 minutes, and this one stays separate. `.videoWork`, the gate that
/// runs video tests one at a time, lives in PhotoCoreTests' target: this suite
/// does not take it.
@MainActor
@Suite("A failed save puts the video loupe back to the catalog", .timeLimit(.minutes(10)))
struct FailedVideoSaveTests {
    /// The video loupe (QA Q1): a trim is shown at once, before its write.
    /// An out point whose save fails goes, and the loupe shows the stored
    /// trim (the in point alone) again.
    @Test func aFailedTrimShowsTheStoredTrimAgain() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .video("V")], loadsVolumes: true) { library throws in
            let model = library.model
            let video = model.video
            try library.select("V.MOV")
            let item = try library.item("V.MOV")
            let session = video.open(item, url: model.sourceURL(for: item))
            defer { video.close(session: session) }
            await waitUntil { video.state == .ready && video.frames != nil }

            video.playhead = { CMTime(seconds: 0.3, preferredTimescale: 600) }
            library.inEvent { video.setInPoint() }
            await library.settle()
            let saved = try #require(video.trim)
            #expect(VideoEdits.read(try await library.version(item.versionID).decodedEditStack())?.trim == saved)

            library.failWrites(count: 1)
            video.playhead = { CMTime(seconds: 0.7, preferredTimescale: 600) }
            library.inEvent { video.setOutPoint() }
            let unsaved = try #require(video.trim)
            #expect(unsaved != saved)
            await library.restored(1)

            #expect(video.trim == saved)
            let stored = try await library.version(item.versionID).decodedEditStack()
            #expect(VideoEdits.read(stored)?.trim == saved)
            #expect(video.storedStack?.hasSameContent(as: stored) == true)
            #expect(!model.undoManager.canUndo)
        }
    }
}

extension ScratchLibrary {
    /// Makes the catalog's writes fail from now on, or only the next `count`.
    @discardableResult
    func failWrites(count: Int? = nil) -> SimulatedWriteFailures {
        SimulatedWriteFailures(catalog, count: count)
    }

    /// Waits until the window has been put back to the catalog `count`
    /// times since it opened.
    func restored(_ count: Int) async {
        await waitUntil { self.model.failedSaveRestores >= count }
        #expect(model.failedSaveRestores == count)
    }

    /// Messages posted to Activity so far (each post takes the next id, a
    /// repeated message included).
    var activityPosts: Int {
        model.activity.messages.last.map { $0.id + 1 } ?? 0
    }

    /// Writes `json` as the stored stack of `id`, as another build would.
    func storeStack(_ json: String, forVersion id: Int64) async throws {
        try await catalog.database.write { db in
            _ = try VersionRecord.filter(key: id).updateAll(db, [VersionRecord.Columns.editStack.set(to: json)])
        }
    }
}
