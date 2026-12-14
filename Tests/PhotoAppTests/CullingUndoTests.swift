import Foundation
@testable import PhotoApp
import PhotoCore
import Testing

/// Ratings, flags and color labels through `LibraryModel`: shown at once,
/// saved in order on the write chain (`persist`), and undone and redone as
/// one step per action, in the model and in the catalog.
@MainActor
@Suite("Culling and undo through the library model", .timeLimit(.minutes(1)))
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

    /// Three actions queued without waiting, then undone one at a time: each
    /// undo's write runs after the change it reverses, so the catalog passes
    /// back through every earlier state in order.
    @Test func undoStepsLandInTheOrderTheyWereMade() async throws {
        try await ScratchLibrary.with([.jpeg("A")]) { library throws in
            try library.select("A.JPG")
            let id = try library.item("A.JPG").versionID
            library.inEvent { library.model.perform(.setRating(Rating(clamping: 3))) }
            library.inEvent { library.model.perform(.setFlag(.rejected)) }
            library.inEvent { library.model.perform(.setColorLabel(.green)) }
            await library.settle()
            var row = try await library.version(id)
            #expect((row.rating, row.flag, row.colorLabel) == (Rating(clamping: 3), .rejected, .green))

            library.undo()
            await library.settle()
            row = try await library.version(id)
            #expect((row.rating, row.flag, row.colorLabel) == (Rating(clamping: 3), .rejected, ColorLabel.none))

            library.undo()
            await library.settle()
            row = try await library.version(id)
            #expect((row.rating, row.flag, row.colorLabel) == (Rating(clamping: 3), Flag.none, ColorLabel.none))

            library.undo()
            await library.settle()
            row = try await library.version(id)
            #expect((row.rating, row.flag, row.colorLabel) == (Rating.unrated, Flag.none, ColorLabel.none))
            #expect(!library.model.undoManager.canUndo)
        }
    }

    /// Undo and redo queued back to back, with no wait between them, end
    /// where they started: the chain runs them in the order they were asked.
    @Test func undoAndRedoQueuedBackToBackLandInOrder() async throws {
        try await ScratchLibrary.with([.jpeg("A")]) { library throws in
            try library.select("A.JPG")
            let id = try library.item("A.JPG").versionID
            library.inEvent { library.model.perform(.setRating(Rating(clamping: 2))) }
            library.inEvent { library.model.perform(.setRating(Rating(clamping: 5))) }
            library.undo()
            library.undo()
            library.redo()
            await library.settle()
            #expect(try library.item("A.JPG").rating == Rating(clamping: 2))
            #expect(try await library.version(id).rating == Rating(clamping: 2))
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
