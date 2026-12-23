import Foundation
@testable import PhotoApp
import PhotoCore
import Testing

/// Ratings, flags and color labels through `LibraryModel`: shown at once,
/// saved in order on the write chain (`persist`), and undone and redone as
/// one step per action, in the model and in the catalog.
@MainActor
@Suite("Culling and undo through the library model", .timeLimit(.minutes(10)))
struct CullingUndoTests {
    @Test func aRatingShowsAtOnceAndReachesTheCatalogOnTheWriteChain() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B")]) { library throws in
            try library.select("A.JPG")
            let id = try library.item("A.JPG").versionID
            library.inEvent { library.model.perform(.setRating(Rating(clamping: 4))) }

            // On screen before the write lands.
            #expect(try library.item("A.JPG").rating == Rating(clamping: 4))
            await library.settle()
            #expect(try await library.version(id).rating == Rating(clamping: 4))
            // The other photo is untouched.
            let other = try library.item("B.JPG").versionID
            #expect(try await library.version(other).rating == .unrated)
            #expect(library.model.undoManager.undoActionName == "Set Rating")
        }
    }

    @Test func undoThenRedoRestoresTheModelAndTheCatalog() async throws {
        try await ScratchLibrary.with([.jpeg("A")]) { library throws in
            try library.select("A.JPG")
            let id = try library.item("A.JPG").versionID
            library.inEvent { library.model.perform(.setFlag(.picked)) }
            await library.settle()
            #expect(try await library.version(id).flag == .picked)

            library.undo()
            #expect(try library.item("A.JPG").flag == Flag.none)
            await library.settle()
            #expect(try await library.version(id).flag == Flag.none)
            #expect(!library.model.undoManager.canUndo)
            #expect(library.model.undoManager.canRedo)

            library.redo()
            #expect(try library.item("A.JPG").flag == .picked)
            await library.settle()
            #expect(try await library.version(id).flag == .picked)
            #expect(library.model.undoManager.canUndo)
        }
    }

    /// Three actions queued without waiting, then three undos queued without
    /// waiting. Each write carries the whole rating, flag and label, and the
    /// two states checked in the catalog are each written by one write only
    /// (the third action's, the third undo's), so the catalog shows them only
    /// if that write ran last of its batch: an undo's write runs after the
    /// change it reverses.
    @Test func undoStepsLandInTheOrderTheyWereMade() async throws {
        try await ScratchLibrary.with([.jpeg("A")]) { library throws in
            let model = library.model
            try library.select("A.JPG")
            let id = try library.item("A.JPG").versionID
            library.inEvent { model.perform(.setRating(Rating(clamping: 3))) }
            library.inEvent { model.perform(.setFlag(.rejected)) }
            library.inEvent { model.perform(.setColorLabel(.green)) }
            await library.settle()
            var row = try await library.version(id)
            #expect((row.rating, row.flag, row.colorLabel) == (Rating(clamping: 3), .rejected, .green))

            // On screen at once, step by step; in the catalog once the chain has run.
            library.undo()
            #expect(try library.culling("A.JPG") == Culling(rating: Rating(clamping: 3), flag: .rejected))
            library.undo()
            #expect(try library.culling("A.JPG") == Culling(rating: Rating(clamping: 3)))
            library.undo()
            #expect(try library.culling("A.JPG") == Culling())
            await library.settle()
            row = try await library.version(id)
            #expect((row.rating, row.flag, row.colorLabel) == (Rating.unrated, Flag.none, ColorLabel.none))
            #expect(!model.undoManager.canUndo)
        }
    }

    /// Four ratings, four undos and four redos queued back to back with no
    /// wait: the model and the catalog end on the fourth rating. This
    /// sequence ends on a state two of its twelve writes produce (the fourth
    /// rating and the last redo), so a reordered chain can still pass it.
    /// Test 3 ends on a state only its last write produces, and test 9's
    /// History order is the check that fails on every reordering.
    @Test func undoAndRedoQueuedBackToBackLandInOrder() async throws {
        try await ScratchLibrary.with([.jpeg("A")]) { library throws in
            try library.select("A.JPG")
            let id = try library.item("A.JPG").versionID
            for stars in 1...4 {
                library.inEvent { library.model.perform(.setRating(Rating(clamping: stars))) }
            }
            for _ in 1...4 { library.undo() }
            #expect(try library.item("A.JPG").rating == .unrated)
            for _ in 1...4 { library.redo() }
            #expect(try library.item("A.JPG").rating == Rating(clamping: 4))
            await library.settle()
            #expect(try await library.version(id).rating == Rating(clamping: 4))
        }
    }

    /// Several selected photos change in one action: one undo step puts
    /// every one of them back.
    @Test func aChangeToASelectionIsOneUndoStep() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B"), .jpeg("C")]) { library throws in
            let model = library.model
            model.setFocus(0)
            model.setFocus(model.items.count - 1, extend: true)
            #expect(model.actionTargets.count == 3)
            library.inEvent { model.perform(.setColorLabel(.blue)) }
            await library.settle()
            let ids = model.items.map(\.versionID)
            #expect(try await library.colorLabels(ids) == [.blue, .blue, .blue])

            library.undo()
            await library.settle()
            #expect(try await library.colorLabels(ids) == [ColorLabel.none, .none, .none])
            #expect(model.items.allSatisfy { $0.colorLabel == ColorLabel.none })
            #expect(!model.undoManager.canUndo)
        }
    }

    /// Selected photos that hold different values: a label for all of them
    /// keeps each one's own rating and flag, in the catalog too, and the undo
    /// puts back each one's own previous values. The model writes one catalog
    /// call per distinct value, for the change and for its undo, so every
    /// photo is checked, not one.
    @Test func aChangeToPhotosWithDifferentValuesKeepsEachOnesOwn() async throws {
        try await ScratchLibrary.with([.jpeg("A"), .jpeg("B"), .jpeg("C")]) { library throws in
            let model = library.model
            try library.select("A.JPG")
            library.inEvent { model.perform(.setRating(Rating(clamping: 1))) }
            try library.select("B.JPG")
            library.inEvent { model.perform(.setRating(Rating(clamping: 3))) }
            library.inEvent { model.perform(.setFlag(.picked)) }
            try library.select("C.JPG")
            library.inEvent { model.perform(.setFlag(.rejected)) }
            library.inEvent { model.perform(.setColorLabel(.red)) }
            let before: [String: Culling] = [
                "A.JPG": Culling(rating: Rating(clamping: 1)),
                "B.JPG": Culling(rating: Rating(clamping: 3), flag: .picked),
                "C.JPG": Culling(flag: .rejected, colorLabel: .red),
            ]
            await library.settle()
            #expect(try await library.stored(before.keys) == before)

            model.setFocus(0)
            model.setFocus(model.items.count - 1, extend: true)
            #expect(model.actionTargets.count == 3)
            library.inEvent { model.perform(.setColorLabel(.blue)) }
            let after = before.mapValues { Culling(rating: $0.rating, flag: $0.flag, colorLabel: .blue) }
            #expect(try library.shown(before.keys) == after)
            await library.settle()
            #expect(try await library.stored(before.keys) == after)

            library.undo()
            #expect(try library.shown(before.keys) == before)
            await library.settle()
            #expect(try await library.stored(before.keys) == before)

            library.redo()
            await library.settle()
            #expect(try await library.stored(before.keys) == after)
        }
    }

    /// A RAW+JPEG pair listed as one photo: its culling reaches both files
    /// in the catalog (`ImagePairing`), and so does the undo.
    @Test func aGroupedPairsPartnerFollowsTheChangeAndItsUndo() async throws {
        try await ScratchLibrary.with([.pair("P"), .jpeg("S")]) { library throws in
            let model = library.model
            #expect(model.groupPairs)
            let shown = try library.item("P.DNG")
            #expect(shown.representsPair)
            #expect(model.items.count == 2)
            let raw = try await library.versionID(ofFile: "P.DNG")
            let jpeg = try await library.versionID(ofFile: "P.JPG")
            #expect(shown.partnerVersionID == jpeg)

            try library.select("P.DNG")
            library.inEvent { model.perform(.setRating(Rating(clamping: 5))) }
            library.inEvent { model.perform(.setFlag(.picked)) }
            await library.settle()
            for id in [raw, jpeg] {
                let row = try await library.version(id)
                #expect(row.rating == Rating(clamping: 5))
                #expect(row.flag == .picked)
            }

            library.undo()
            library.undo()
            await library.settle()
            for id in [raw, jpeg] {
                let row = try await library.version(id)
                #expect(row.rating == .unrated)
                #expect(row.flag == Flag.none)
            }
            let single = try library.item("S.JPG").versionID
            #expect(try await library.version(single).rating == .unrated)
        }
    }

    /// Pairs shown as two photos: a change to one half shows on the other's
    /// cell at once, before the write, and the undo puts both back.
    @Test func anUngroupedPairsOtherHalfShowsTheChangeAtOnce() async throws {
        try await ScratchLibrary.with([.pair("P")]) { library throws in
            let model = library.model
            let before = model.itemsRevision
            model.groupPairs = false
            await waitUntil { model.itemsRevision > before && model.items.count == 2 }

            try library.select("P.JPG")
            let raw = try library.item("P.DNG").versionID
            let jpeg = try library.item("P.JPG").versionID
            library.inEvent { model.perform(.setColorLabel(.red)) }
            #expect(try library.item("P.JPG").colorLabel == .red)
            #expect(try library.item("P.DNG").colorLabel == .red)
            await library.settle()
            #expect(try await library.version(raw).colorLabel == .red)

            library.undo()
            #expect(try library.item("P.DNG").colorLabel == ColorLabel.none)
            await library.settle()
            #expect(try await library.version(raw).colorLabel == ColorLabel.none)
            #expect(try await library.version(jpeg).colorLabel == ColorLabel.none)
        }
    }
}

extension ScratchLibrary {
    /// The color labels the catalog has for `ids`, in order.
    func colorLabels(_ ids: [Int64]) async throws -> [ColorLabel] {
        var labels: [ColorLabel] = []
        for id in ids { labels.append(try await version(id).colorLabel) }
        return labels
    }
}

extension ScratchLibrary {
    /// What the model shows for each of `fileNames`.
    func shown(_ fileNames: some Sequence<String>) throws -> [String: Culling] {
        var result: [String: Culling] = [:]
        for name in fileNames { result[name] = try culling(name) }
        return result
    }

    /// What the catalog has for each of `fileNames`.
    func stored(_ fileNames: some Sequence<String>) async throws -> [String: Culling] {
        var result: [String: Culling] = [:]
        for name in fileNames {
            let row = try await version(try item(name).versionID)
            result[name] = Culling(rating: row.rating, flag: row.flag, colorLabel: row.colorLabel)
        }
        return result
    }

    /// The rating, flag and label the model shows for `fileName`.
    func culling(_ fileName: String) throws -> Culling {
        let item = try item(fileName)
        return Culling(rating: item.rating, flag: item.flag, colorLabel: item.colorLabel)
    }
}

/// A photo's rating, flag and color label, as compared in these tests.
struct Culling: Equatable {
    var rating = Rating.unrated
    var flag = Flag.none
    var colorLabel = ColorLabel.none
}
