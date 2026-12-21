import CoreGraphics
import Foundation
@testable import PhotoApp
import PhotoCore
import Testing

/// A photo whose look-up table has no copy in the library (issue #397): the
/// editor names the table for the Adjust tab's Look-Up Table group, and its
/// frames, rendered without the table, never become the photo's cached
/// preview. Once the table is back, both follow.
@MainActor
@Suite("Missing look-up table in the editor", .timeLimit(.minutes(10)))
struct MissingLookTableEditorTests {
    /// A table that turns everything red, not installed in the library.
    private static let redTable = Data(("LUT_3D_SIZE 2\n" + String(repeating: "1 0 0\n", count: 8)).utf8)
    private static let tableName = "Red Wash"

    @Test func theEditorNamesAMissingTableAndCachesNoFrameWithoutIt() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let model = library.model
            let editor = model.editor
            _ = try await library.open("A.JPG")
            #expect(editor.missingLookTableName == nil)

            let table = LookTable(identifier: Digest.sha256Hex(Self.redTable), name: Self.tableName)
            library.inEvent { editor.change("Look-Up Table", phase: .committed) { $0.lookTable = table } }
            await library.settle()
            // `frame` is not observed (`frameRevision` is): wait on the state the inspector reads.
            await waitUntil { !editor.showsLive && editor.missingLookTableName != nil }
            #expect(editor.missingLookTableName == Self.tableName)
            #expect(editor.frame?.adjustments == editor.savedAdjustments)
            let frame = try #require(editor.frame)
            #expect(frame.degradations == [.missingLookTable(identifier: table.identifier ?? "", name: Self.tableName)])
            // The saved edit's frame was not handed over, and nothing is on disk for it.
            let item = try library.item("A.JPG")
            #expect(item.editStackHash == editor.savedAdjustments.editStack.renderHash)
            let request = try #require(model.previewRequest(for: item, tier: .preview))
            #expect(model.previews.memoryCachedImage(for: request) == nil)
            #expect(!model.previews.cache.contains(request.key))

            // At intensity 0 the table would apply nothing: nothing to say.
            library.inEvent { editor.change("Intensity", phase: .committed) { $0.lookTable.intensity = 0 } }
            await waitUntil { editor.missingLookTableName == nil }
            #expect(editor.frame?.adjustments.lookTable.intensity == 0)

            // The table is imported again: the group says nothing, and the saved edit's frame is its preview.
            try model.lookTables.install(Self.redTable)
            library.inEvent { editor.change("Intensity", phase: .committed) { $0.lookTable.intensity = 100 } }
            await library.settle()
            await waitUntil { !editor.showsLive }
            #expect(editor.frame?.adjustments == editor.savedAdjustments)
            #expect(editor.frame?.degradations.isEmpty == true)
            #expect(editor.missingLookTableName == nil)
            let restored = try #require(model.previewRequest(for: try library.item("A.JPG"), tier: .preview))
            #expect(model.previews.memoryCachedImage(for: restored) != nil)
        }
    }

    /// QA Q1: the table is imported again while its photo is open, with no
    /// edit after it. The photo renders with it at once, the caption goes,
    /// and the frame becomes the preview. An import of another table renders
    /// nothing again.
    ///
    /// `atFullSize`: the loupe at 100% or more (a photo smaller than the
    /// window shows whole at 100%), where frames of the visible region are
    /// rendered and a whole frame of the same values counts as current.
    @Test(arguments: [false, true])
    func importingTheTableWhileItsPhotoIsOpenShowsItAtOnce(atFullSize: Bool) async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let model = library.model
            let editor = model.editor
            _ = try await library.open("A.JPG")
            // Opening renders a frame for the histogram after a pause: had in hand first, so no
            // render other than the import's can land after it (it would hide a missing re-render).
            await waitUntil { editor.histogram != nil }
            if atFullSize { editor.setLoupeViewport(CGRect(x: 0, y: 0, width: 1, height: 1)) }
            let table = LookTable(identifier: Digest.sha256Hex(Self.redTable), name: Self.tableName)
            library.inEvent { editor.change("Look-Up Table", phase: .committed) { $0.lookTable = table } }
            await library.settle()
            await waitUntil { !editor.showsLive && editor.missingLookTableName != nil }
            if atFullSize {
                // The full-resolution master ready for these values: from now on the loop renders the
                // region, and the whole frame of the same values counts as current.
                let regions = try #require(editor.visit.regionRenderer)
                try await regions.prepare(editor.savedAdjustments, cancellation: RenderCancellation())
                #expect(await regions.isReady(for: editor.savedAdjustments))
            }
            let request = try #require(model.previewRequest(for: try library.item("A.JPG"), tier: .preview))
            #expect(model.previews.memoryCachedImage(for: request) == nil)

            // Another table arrives: the photo's is still missing, and nothing renders again.
            let folder = library.root.appending(path: "Tables", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let other = folder.appending(path: "Green.cube")
            try Data(("LUT_3D_SIZE 2\n" + String(repeating: "0 1 0\n", count: 8)).utf8).write(to: other)
            let requests = editor.debugRenderRequests
            let undoName = model.undoManager.undoActionName
            await model.lookTableLibrary.runImport(Self.draft(folder))
            #expect(editor.debugRenderRequests == requests)
            #expect(editor.missingLookTableName == Self.tableName)

            // The photo's own table: rendered again with it, no edit made.
            try FileManager.default.removeItem(at: other)
            try Self.redTable.write(to: folder.appending(path: "Red Wash.cube"))
            await model.lookTableLibrary.runImport(Self.draft(folder))
            await waitUntil { editor.missingLookTableName == nil && !editor.showsLive }
            #expect(editor.frame?.degradations.isEmpty == true)
            #expect(editor.frame?.adjustments == editor.savedAdjustments)
            #expect(model.previews.memoryCachedImage(for: request) != nil)
            // Nothing was edited: no undo step.
            #expect(model.undoManager.undoActionName == undoName)
        }
    }

    private static func draft(_ folder: URL) -> LookTableLibraryModel.ImportDraft {
        LookTableLibraryModel.ImportDraft(source: folder.path, candidates: LookTableImport.candidates(in: folder),
                                          collectionID: nil, newName: "Imported")
    }

    /// Code review C2: the refiner's full-resolution sharpening map is not a
    /// picture of the photo, so it leaves the caption as it was.
    @Test func theSharpeningMapKeepsTheCaption() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let editor = library.model.editor
            _ = try await library.open("A.JPG")
            let table = LookTable(identifier: Digest.sha256Hex(Self.redTable), name: Self.tableName)
            library.inEvent { editor.change("Look-Up Table", phase: .committed) { $0.lookTable = table } }
            await library.settle()
            await waitUntil { !editor.showsLive && editor.missingLookTableName != nil }

            editor.showSharpeningMap()
            #expect(editor.showsSharpeningMap)
            await waitUntil { editor.frameRevision > 0 && editor.frame?.isFullResolutionMap == true }
            #expect(editor.frame?.content == .sharpeningMap)
            #expect(editor.missingLookTableName == Self.tableName)
        }
    }
}
