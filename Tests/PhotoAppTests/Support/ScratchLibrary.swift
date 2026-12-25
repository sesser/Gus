import Foundation
@testable import PhotoApp
import PhotoCore
import PhotoFixtures
import Testing

/// A library window's model on a library of its own, in a temporary folder:
/// the catalog opened the way a launch opens it (`LibraryOpening`, lock
/// held), synthetic masters imported in place, and the model built with the
/// same parts `LibraryModel.open(_:)` gives it, except the metadata reader,
/// which is ImageIO's alone so no ExifTool process starts.
///
/// Nothing here reaches the owner's library, the Keychain or Photos: the
/// folder is new, and `make` checks that the model got the in-memory key
/// store and no Photos library (the rules a test process gets because it has
/// no bundle identifier; see `RemoteKeyStores` and `PhotoLibraryPublishing`).
@MainActor
final class ScratchLibrary {
    /// What a master is written as.
    enum Master {
        /// `<name>.JPG`.
        case jpeg(String)
        /// `<name>.DNG` and `<name>.JPG`, which import as a RAW+JPEG pair.
        case pair(String)
        /// `<name>.MOV`: a one-second H.264 clip, 10 frames a second.
        case video(String)
    }

    let root: URL
    let photos: URL
    let locations: LibraryLocations
    let lock: LibraryLock
    let model: LibraryModel
    /// The model's undo manager.
    let undoManager = EventUndoManager()
    var catalog: Catalog { model.catalog }

    private init(root: URL, photos: URL, locations: LibraryLocations, lock: LibraryLock, model: LibraryModel) {
        self.root = root
        self.photos = photos
        self.locations = locations
        self.lock = lock
        self.model = model
    }

    /// Runs `body` with a new library holding `masters`, listed and focused
    /// on the first photo, then releases its lock and removes its folder.
    /// `suggester` replaces the app's keyword suggester (Vision's).
    static func with(_ masters: [Master], loadsVolumes: Bool = false, suggester: (any KeywordSuggester)? = nil,
                     _ body: (ScratchLibrary) async throws -> Void) async throws {
        let library = try await make(masters, loadsVolumes: loadsVolumes, suggester: suggester)
        defer { library.close() }
        try await body(library)
    }

    static func make(_ masters: [Master], loadsVolumes: Bool,
                     suggester: (any KeywordSuggester)? = nil) async throws -> ScratchLibrary {
        TestDefaults.pin()
        let root = FileManager.default.temporaryDirectory
            .appending(path: "PhotoAppTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        do {
            return try await make(masters, in: root, loadsVolumes: loadsVolumes, suggester: suggester)
        } catch {
            try? FileManager.default.removeItem(at: root)
            throw error
        }
    }

    private static func make(_ masters: [Master], in root: URL, loadsVolumes: Bool,
                             suggester: (any KeywordSuggester)?) async throws -> ScratchLibrary {
        let photos = root.appending(path: "Photos", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true)
        for (index, master) in masters.enumerated() {
            try await write(master, seed: UInt64(index + 1), in: photos)
        }

        let locations = LibraryLocations.rooted(at: root.appending(path: "Library", directoryHint: .isDirectory))
        try locations.createDirectories()
        guard case .opened(let lock, let catalog) = try LibraryOpening.open(locations) else {
            throw ScratchLibraryError.refused
        }
        let importer = Importer(catalog: catalog, metadataReader: MediaMetadataReader(photos: ImageIOMetadataReader()))
        let lookTables = LookTableStore(locations: locations)
        let maskRasters = MaskRasterStore(catalog: catalog)
        let generator = PreviewGenerator(renderer: AdjustmentRenderer(lookTables: lookTables, maskRasters: maskRasters))
        let previews = PreviewService(cacheDirectory: locations.previewCacheDirectory, catalog: catalog,
                                      generator: generator)
        let model = LibraryModel(locations: locations, catalog: catalog, importer: importer, previews: previews,
                                 lookTables: lookTables, maskRasters: maskRasters,
                                 suggester: suggester ?? VisionKeywordSuggester(),
                                 adjustSections: AdjustSectionOrderModel(defaults: MemoryDefaults()))
        let library = ScratchLibrary(root: root, photos: photos, locations: locations, lock: lock, model: model)

        // The process's own rules kept everything else off: if a test runner
        // ever has a bundle identifier, stop here rather than reach the
        // Keychain or Photos.
        try #require(model.remoteKeyStore is InMemoryKeyStore && model.publish.photoLibrary == nil)

        // Undo grouped per simulated event (`inEvent`) without AppKit's event loop.
        model.undoManager = library.undoManager

        if !masters.isEmpty {
            let summary = try await importer.importFolder(photos, options: ImportOptions(projectName: "Scratch"))
            try #require(summary.failures.isEmpty, "Import failed: \(summary.failures)")
        }
        if loadsVolumes {
            // The masters' volume online, so the editor can open their files.
            await model.refreshVolumes()
        }
        await library.reload()
        return library
    }

    /// Releases the lock and removes the folder.
    func close() {
        model.editor.follow(nil)
        lock.release()
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: Driving the model

    /// Reloads the list and waits until it is in place.
    func reload() async {
        let before = model.itemsRevision
        model.reloadItems(keepFocus: true)
        await waitUntil { self.model.itemsRevision > before }
    }

    /// Waits until every write queued on the model's write chain so far has
    /// landed in the catalog. A chain that never ends fails the test at its
    /// time limit (`awaitCompletion`) instead of hanging the run.
    func settle() async {
        let model = self.model
        _ = await awaitCompletion("the write chain") { done in
            model.afterPendingWrites { _ in done() }
        }
    }

    /// Runs `body` as one event (a key press, one control's action): what it
    /// registers for undo is one step, as AppKit groups it.
    func inEvent(_ body: () -> Void) {
        undoManager.endEvent()
        body()
        undoManager.endEvent()
    }

    func undo() { undoManager.undo() }
    func redo() { undoManager.redo() }

    /// The listed photo whose file is `fileName`.
    func item(_ fileName: String) throws -> CatalogItem {
        try #require(model.items.first { $0.fileName == fileName }, "\(fileName) is not listed")
    }

    func index(_ fileName: String) throws -> Int {
        try #require(model.items.firstIndex { $0.fileName == fileName }, "\(fileName) is not listed")
    }

    /// Focuses and selects one listed photo.
    func select(_ fileName: String) throws {
        model.setFocus(try index(fileName))
    }

    /// The version's row as the catalog has it now.
    func version(_ id: Int64) async throws -> VersionRecord {
        try #require(try await catalog.version(id: id))
    }

    /// The version of `fileName` (listed or not: a pair's hidden half).
    func versionID(ofFile fileName: String) async throws -> Int64 {
        let all = try await catalog.libraryItems(matching: LibraryFilter(scope: .allPhotos, groupsPairs: false))
        return try #require(all.first { $0.fileName == fileName }?.versionID, "\(fileName) is not in the catalog")
    }

    // MARK: Masters

    private static func write(_ master: Master, seed: UInt64, in folder: URL) async throws {
        switch master {
        case .jpeg(let name):
            try SyntheticImages.writeJPEG(to: folder.appending(path: "\(name).JPG"), width: 96, height: 64, seed: seed)
        case .pair(let name):
            try SyntheticDNG.write(to: folder.appending(path: "\(name).DNG"),
                                   options: SyntheticDNG.Options(width: 96, height: 64, seed: seed))
            try SyntheticImages.writeJPEG(to: folder.appending(path: "\(name).JPG"), width: 96, height: 64, seed: seed)
        case .video(let name):
            try await SyntheticVideo.write(to: folder.appending(path: "\(name).MOV"),
                                           options: SyntheticVideo.Options(width: 64, height: 32, seconds: 1, seed: seed))
        }
    }
}

enum ScratchLibraryError: Error {
    /// `LibraryOpening` refused the new library (it can't be locked).
    case refused
}

/// The preferences a new `LibraryModel` reads at launch that decide what the
/// tests see, pinned in the process's argument domain. That domain is
/// volatile (never written to disk) and read before any other, so values a
/// model or an earlier run stored in the test runner's own domain (never the
/// app's: the runner has no bundle identifier) can't change a result.
@MainActor
enum TestDefaults {
    private static var pinned = false

    static func pin() {
        guard !pinned else { return }
        pinned = true
        let empty = try? JSONEncoder().encode([String: SourceViewSettings]())
        UserDefaults.standard.setVolatileDomain([
            // All Photos, with no filter or search.
            "sidebar.selection": "all",
            "browser.sourceSettings": empty ?? Data(),
            // A rating or flag never moves the focus to the next photo.
            "culling.autoAdvance": false,
            // RAW+JPEG pairs listed as one photo (the app's default).
            "browser.groupPairs": true,
            // No sidecar writes beside the masters (SidecarSyncTests cover them).
            "sidecars.write": false,
        ], forName: UserDefaults.argumentDomain)
    }
}
