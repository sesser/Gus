import CoreGraphics
import Foundation
import PhotoFixtures
import Testing
@testable import PhotoCore

/// Issue #332, R8, AC8: `photocli mask add --shape <camera kind>` and
/// `mask list`; R9, AC9: a pair's halves keep their own masks.
@Suite("Camera mattes: command line and pairs", .offCooperativePool)
struct CameraMatteCommandTests {
    /// A library with a Portrait HEIC (Skin found, Teeth empty) and a plain JPEG.
    static func withLibrary(_ body: (CommandTests.TemporaryLibrary, _ portrait: Int64, _ plain: Int64) async throws -> Void)
        async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let photos = root.appending(path: "Photos", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true)
            try CameraMatteImages.write(to: photos.appending(path: "IMG_0613.heic"), width: 320, height: 240, seed: 613,
                                        mattes: [.skin: .region(CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.5),
                                                                width: 80, height: 60),
                                                 .teeth: .empty(width: 80, height: 60)])
            try SyntheticImages.writeJPEG(to: photos.appending(path: "IMG_0001.jpg"), width: 320, height: 240, seed: 1)
            let locations = LibraryLocations.rooted(at: root.appending(path: "Library", directoryHint: .isDirectory))
            try locations.createDirectories()
            let catalog = try Catalog.open(at: locations.catalogFileURL)
            _ = try await Importer(catalog: catalog, metadataReader: ImageIOMetadataReader()).importFolder(photos)
            let items = try await catalog.libraryItems(matching: LibraryFilter(groupsPairs: false))
            let portrait = try #require(items.first { $0.fileName == "IMG_0613.heic" }).versionID
            let plain = try #require(items.first { $0.fileName == "IMG_0001.jpg" }).versionID
            let cli = CommandLineInterface(environment: .hermetic(currentDirectory: root))
            try await body(CommandTests.TemporaryLibrary(root: root.appending(path: "Library"), photos: photos,
                                                         locations: locations, versionIDs: [portrait, plain], cli: cli),
                           portrait, plain)
        }
    }

    @Test("mask add --shape cameraSkin adds the kind alone; list shows each camera component's state (AC8)")
    func addAndList() async throws {
        try await Self.withLibrary { library, portrait, _ in
            let id = String(portrait)
            let dry = await library.run("mask", "add", "--version", id, "--shape", "cameraSkin", "--dry-run")
            #expect(dry.output.exitCode == 0, "\(dry.output.standardError)")
            #expect(dry.json["written"] == false && dry.json["camera"]?["state"] == "found")

            let added = await library.run("mask", "add", "--version", id, "--shape", "cameraSkin", "--set", "exposure=0.3")
            #expect(added.json["written"] == true, "\(added.output.standardError)")
            let component = added.json["masks"]?.arrayValue?.first?["components"]?.arrayValue?.first
            #expect(component?["shape"] == "cameraSkin" && component?["state"] == "found")
            // The stack holds the kind and nothing else (AC5).
            let catalog = try Catalog.open(at: library.locations.catalogFileURL)
            let stored = try #require(try await catalog.version(id: portrait)).editStack
            #expect(stored.contains(#"{"shape":"cameraSkin"}"#), "\(stored)")
            #expect(try await catalog.maskRasterDigests().isEmpty)

            // Teeth is in the file and empty: offered, and says so.
            let teeth = await library.run("mask", "add", "--version", id, "--mask", "0", "--shape", "cameraTeeth",
                                          "--operation", "subtract")
            #expect(teeth.json["camera"]?["state"] == "empty", "\(teeth.output.standardError)")
            let listed = await library.run("mask", "list", "--version", id)
            let components = listed.json["masks"]?.arrayValue?.first?["components"]?.arrayValue ?? []
            #expect(components.map { $0["shape"] } == ["cameraSkin", "cameraTeeth"])
            #expect(components.map { $0["state"] } == ["found", "empty"])

            // The original gone: the list says the data can't be read, and nothing is written (AC5).
            let kept = try #require(try await catalog.version(id: portrait)).editStack
            try FileManager.default.removeItem(at: library.photos.appending(path: "IMG_0613.heic"))
            let offline = await library.run("mask", "list", "--version", id)
            let states = offline.json["masks"]?.arrayValue?.first?["components"]?.arrayValue?.map { $0["state"] }
            #expect(states == ["unreadable", "unreadable"])
            let refused = await library.run("mask", "add", "--version", id, "--shape", "cameraSkin")
            #expect(refused.json["code"] == "fileNotFound")
            let after = try #require(try await Catalog.open(at: library.locations.catalogFileURL).version(id: portrait))
            #expect(after.editStack == kept, "the stack was rewritten with the master offline")
        }
    }

    @Test("A kind the photo lacks is a clear error that names what it has; --params is refused (AC8)")
    func refusals() async throws {
        try await Self.withLibrary { library, portrait, plain in
            let hair = await library.run("mask", "add", "--version", String(portrait), "--shape", "cameraHair")
            #expect(hair.output.exitCode == 2 && hair.json["code"] == "invalidValue")
            #expect(hair.json["error"] == "This photo has no camera data for hair. It has: cameraSkin, cameraTeeth.")
            let none = await library.run("mask", "add", "--version", String(plain), "--shape", "cameraPortrait")
            #expect(none.json["error"] == "This photo has no camera data for the portrait subject. It has none.")
            let params = await library.run("mask", "add", "--version", String(portrait), "--shape", "cameraSkin",
                                           "--params", "{}")
            #expect(params.json["code"] == "invalidValue")
            let catalog = try Catalog.open(at: library.locations.catalogFileURL)
            #expect(try #require(try await catalog.version(id: plain)).editStack == EditStack.identity.jsonString())
        }
    }

    @Test("adjustments lists the camera kinds with no parameters")
    func described() {
        guard case .object(let shapes)? = MaskCommands.description["shapes"] else {
            Issue.record("no shapes")
            return
        }
        for kind in CameraMatteKind.allCases { #expect(shapes[kind.rawValue] == .array([])) }
    }

    @Test("In a RAW+JPEG pair a camera mask on the JPEG is the JPEG's alone (AC9)")
    func pairKeepsItsOwn() async throws {
        let fixture = try await CatalogFixture.make()
        _ = try await fixture.catalog.insertMasters([
            CatalogFixture.master(1, hash: String(format: "%064x", 1), path: "shoot/IMG_0613.DNG"),
            CatalogFixture.master(2, hash: String(format: "%064x", 2), path: "shoot/IMG_0613.HEIC"),
        ], volumeID: fixture.volume.id!, projectID: fixture.project.id!)
        let items = try await fixture.catalog.libraryItems(matching: LibraryFilter(groupsPairs: false))
        let raw = try #require(items.first { $0.fileName == "IMG_0613.DNG" })
        let heic = try #require(items.first { $0.fileName == "IMG_0613.HEIC" })
        #expect(raw.partnerVersionID == heic.versionID, "the two are a pair")
        let masked = DetectionMaskModelTests.masks([MaskComponent(.cameraMatte(.skin))]).editStack
        try await fixture.catalog.setEditStack(masked, forVersion: heic.versionID, historyLabel: "Add Skin Mask")
        let heicStack = try #require(try await fixture.catalog.version(id: heic.versionID)).decodedEditStack()
        let rawStack = try #require(try await fixture.catalog.version(id: raw.versionID)).decodedEditStack()
        #expect(Adjustments(stack: heicStack).local.masks.first?.components.first?.shape == .cameraMatte(.skin))
        #expect(Adjustments(stack: rawStack).local.isIdentity, "the RAW has no mask")
    }
}
