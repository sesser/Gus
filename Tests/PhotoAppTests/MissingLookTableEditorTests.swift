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
    /// and the frame becomes the preview; the grid and film strip are told
    /// (owner ruling 7). An import of another table renders nothing again.
    ///
    /// `atFullSize`: the loupe at 100% or more (a photo smaller than the
    /// window shows whole at 100%), where frames of the visible region are
    /// rendered and a whole frame of the same values counts as current.
    /// `viaPresets`: the table comes in a preset file, not the table browser.
    @Test(arguments: zip([false, true, false], [false, false, true]))
    func importingTheTableWhileItsPhotoIsOpenShowsItAtOnce(atFullSize: Bool, viaPresets: Bool) async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let model = library.model
            let editor = model.editor
            let observer = ArrivalObserver()
            model.addObserver(observer)
            try await Self.openWithMissingTable(library, atFullSize: atFullSize)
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
            let requests = editor.debugRenderRequests
            let undoName = model.undoManager.undoActionName
            try await Self.importTable(Self.greenTable, into: library, viaPresets: viaPresets)
            #expect(editor.debugRenderRequests == requests)
            #expect(editor.missingLookTableName == Self.tableName)
            #expect(observer.arrivals == 1)

            // The photo's own table: rendered again with it, no edit made.
            try await Self.importTable(Self.redTable, into: library, viaPresets: viaPresets)
            #expect(observer.arrivals == 2)
            await waitUntil { editor.missingLookTableName == nil && !editor.showsLive }
            #expect(editor.frame?.degradations.isEmpty == true)
            #expect(editor.frame?.adjustments == editor.savedAdjustments)
            #expect(model.previews.memoryCachedImage(for: request) != nil)
            // Nothing was edited: no undo step.
            #expect(model.undoManager.undoActionName == undoName)
        }
    }

    /// Code review C6: Show Original is on while the table arrives. Turning
    /// it off renders a frame, which clears the caption and is the preview.
    @Test func showOriginalDuringTheImport() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let model = library.model
            let editor = model.editor
            try await Self.openWithMissingTable(library, atFullSize: false)
            let revision = editor.frameRevision
            editor.showsOriginal = true
            await waitUntil { editor.frameRevision > revision && editor.frame?.adjustments == editor.originalValues }
            try await Self.importTable(Self.redTable, into: library, viaPresets: false)
            #expect(editor.missingLookTableName == Self.tableName)

            editor.showsOriginal = false
            await waitUntil { editor.missingLookTableName == nil && !editor.showsLive }
            #expect(editor.frame?.adjustments == editor.savedAdjustments && editor.frame?.degradations.isEmpty == true)
            let request = try #require(model.previewRequest(for: try library.item("A.JPG"), tier: .preview))
            let preview = try #require(model.previews.memoryCachedImage(for: request))
            #expect(try Self.meanRedGreen(preview).green < 30)
        }
    }

    /// Code review C5: the image under the crop frame is made again with the table.
    @Test func theCropImageFollows() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let editor = library.model.editor
            try await Self.openWithMissingTable(library, atFullSize: false)
            editor.beginCrop()
            await waitUntil { editor.cropSession != nil && editor.cropImage != nil }
            let before = try Self.meanRedGreen(try #require(editor.cropImage))
            #expect(before.green > 30)
            try await Self.importTable(Self.redTable, into: library, viaPresets: false)
            await waitUntil {
                guard let image = editor.cropImage, let mean = try? Self.meanRedGreen(image) else { return false }
                return mean.red > 200 && mean.green < 30
            }
            #expect(editor.cropSession != nil)
        }
    }

    /// Code review (third pass): with the mask overlay on at 100% the editor
    /// stays live, and the region's frame of the same values on screen would
    /// count as current; it renders again with the table. A whole frame or a
    /// region already rendering when the table arrives (the mask's, here) may
    /// land after it without the table: it must not count as current either.
    @Test func theRegionRendersAgainWithTheOverlayOn() async throws {
        try await ScratchLibrary.with([.jpeg("A")], loadsVolumes: true) { library throws in
            let editor = library.model.editor
            try await Self.openWithMissingTable(library, atFullSize: true)
            let regions = try #require(editor.visit.regionRenderer)
            try await regions.prepare(editor.savedAdjustments, cancellation: RenderCancellation())
            library.inEvent { editor.addMask(.radial) }
            let mask = try #require(editor.selectedMaskID)
            editor.showsMaskOverlay = true
            await library.settle()
            await waitUntil {
                editor.frameRevision > 0 && editor.regionFrame?.overlayMask == mask
                    && editor.regionFrame?.adjustments == editor.adjustments
            }
            #expect(editor.showsLive)
            let before = try #require(editor.regionFrame?.image.cgImage)
            try await Self.importTable(Self.redTable, into: library, viaPresets: false)
            // The region's new frame, and the whole frame that clears the caption, in either order.
            await waitUntil {
                editor.frameRevision > 0 && editor.regionFrame != nil && editor.regionFrame?.image.cgImage !== before
                    && editor.missingLookTableName == nil
            }
            #expect(editor.regionFrame?.adjustments == editor.adjustments)
        }
    }

    // MARK: Helpers

    /// Opens A.JPG and gives it the red table, which the library has no copy
    /// of, and waits for the caption. Opening renders a frame for the
    /// histogram after a pause: had in hand first, so no render other than
    /// the one a test expects can land later (it would hide a missing one).
    private static func openWithMissingTable(_ library: ScratchLibrary, atFullSize: Bool) async throws {
        let editor = library.model.editor
        _ = try await library.open("A.JPG")
        await waitUntil { editor.histogram != nil }
        if atFullSize { editor.setLoupeViewport(CGRect(x: 0, y: 0, width: 1, height: 1)) }
        let table = LookTable(identifier: Digest.sha256Hex(redTable), name: tableName)
        library.inEvent { editor.change("Look-Up Table", phase: .committed) { $0.lookTable = table } }
        await library.settle()
        await waitUntil { !editor.showsLive && editor.missingLookTableName != nil }
    }

    private static let greenTable = Data(("LUT_3D_SIZE 2\n" + String(repeating: "0 1 0\n", count: 8)).utf8)

    /// Imports `table` through the table browser's import, or in a preset
    /// file through the presets' import, as the app does.
    private static func importTable(_ table: Data, into library: ScratchLibrary, viaPresets: Bool) async throws {
        let model = library.model
        let folder = library.root.appending(path: "Import-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if viaPresets {
            let source = LookTableStore(directory: folder.appending(path: "Source", directoryHint: .isDirectory))
            let identifier = try source.install(table)
            var values = Adjustments()
            values.lookTable = LookTable(identifier: identifier, name: "Carried")
            let preset = AdjustmentPreset(name: "Carried \(identifier.prefix(6))", collection: "Pack",
                                          groups: [.lookTable], adjustments: values)
            let url = folder.appending(path: "Pack.\(PresetFile.fileExtension)")
            try PresetFile(presets: [preset], store: source).data().write(to: url)
            #expect(await model.presetLibrary.importPresets([url], showsSummary: false) != nil)
        } else {
            try table.write(to: folder.appending(path: "Table.cube"))
            await model.lookTableLibrary.runImport(draft(folder))
        }
    }

    /// Mean 8-bit red and green of `image`, drawn small into sRGB.
    private static func meanRedGreen(_ image: CGImage) throws -> (red: Double, green: Double) {
        let side = 16
        let context = try #require(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        let bytes = try #require(context.data).bindMemory(to: UInt8.self, capacity: side * side * 4)
        var red = 0, green = 0
        for pixel in 0..<(side * side) {
            red += Int(bytes[pixel * 4])
            green += Int(bytes[pixel * 4 + 1])
        }
        return (Double(red) / Double(side * side), Double(green) / Double(side * side))
    }

    /// Counts `libraryLookTablesArrived`, as the grid and film strip get it.
    @MainActor
    private final class ArrivalObserver: LibraryItemsObserver {
        var arrivals = 0
        func libraryItemsReloaded() {}
        func libraryItemsChanged(at indices: IndexSet) {}
        func libraryFocusChanged() {}
        func libraryAvailabilityChanged() {}
        func libraryLookTablesArrived() { arrivals += 1 }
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
