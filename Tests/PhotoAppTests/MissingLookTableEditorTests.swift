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
