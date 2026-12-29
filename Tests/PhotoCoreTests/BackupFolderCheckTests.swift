import Foundation
import Testing
@testable import PhotoCore

/// The checks before an import with a backup folder starts (issue #97, R4, R5;
/// AC2, AC3).
@Suite("Backup folder check", .offCooperativePool)
struct BackupFolderCheckTests {
    struct Layout {
        var root: URL
        var card: URL, photos: URL, backup: URL

        init(_ root: URL) throws {
            self.root = root
            card = root.appending(path: "Card", directoryHint: .isDirectory)
            photos = root.appending(path: "Photos", directoryHint: .isDirectory)
            backup = root.appending(path: "Backup", directoryHint: .isDirectory)
            for folder in [card.appending(path: "DCIM/100TEST"), photos, backup] {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            }
        }

        func check(_ folder: URL?, catalog: Catalog? = nil) async throws -> BackupFolderStatus {
            try await check(folder, source: card, destination: photos, catalog: catalog)
        }

        func check(_ folder: URL?, source: URL?, destination: URL, catalog: Catalog? = nil) async throws -> BackupFolderStatus {
            try await BackupFolderCheck.run(folder: folder, source: source, destination: destination, catalog: catalog)
        }
    }

    private func with(_ body: (Layout) async throws -> Void) async throws {
        try await RepositoryFiles.withTemporaryDirectory { try await body(Layout($0)) }
    }

    @Test func eachUnusableFolderIsRefusedWithItsReason() async throws {
        try await with { layout in
            let files = FileManager.default
            #expect(try await layout.check(nil) == .refused(.noneChosen))
            #expect(try await layout.check(layout.root.appending(path: "Nowhere")) == .refused(.missing))
            let file = layout.root.appending(path: "file")
            try Data([1]).write(to: file)
            #expect(try await layout.check(file) == .refused(.missing))
            let locked = layout.root.appending(path: "Locked", directoryHint: .isDirectory)
            try files.createDirectory(at: locked, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o555])
            #expect(try await layout.check(locked) == .refused(.notWritable))
            #expect(try await layout.check(layout.card) == .refused(.isSource))
            #expect(try await layout.check(layout.card.appending(path: "DCIM")) == .refused(.insideSource))
            #expect(try await layout.check(layout.photos) == .refused(.isDestination))
            let inside = layout.photos.appending(path: "2024/Backup")
            try files.createDirectory(at: inside, withIntermediateDirectories: true)
            #expect(try await layout.check(inside) == .refused(.insideDestination))
            // It holds both: the source is looked for first.
            #expect(try await layout.check(layout.root) == .refused(.containsSource))
            #expect(try await layout.check(layout.root, source: nil, destination: layout.photos)
                    == .refused(.containsDestination))
            // Nothing of the test writes stays.
            for folder in [layout.card, layout.photos, layout.backup, layout.root] {
                #expect(try files.contentsOfDirectory(atPath: folder.path).allSatisfy { !$0.hasPrefix(".backup") })
            }
        }
    }

    /// Symbolic links and letter case lead to the same folders.
    @Test func foldersAreComparedByWhereTheyAre() async throws {
        try await with { layout in
            let files = FileManager.default
            let toPhotos = layout.root.appending(path: "Link"), toCard = layout.root.appending(path: "CardLink")
            try files.createSymbolicLink(at: toPhotos, withDestinationURL: layout.photos)
            try files.createSymbolicLink(at: toCard, withDestinationURL: layout.card.appending(path: "DCIM"))
            #expect(try await layout.check(toPhotos) == .refused(.isDestination))
            #expect(try await layout.check(toCard) == .refused(.insideSource))
            let year = layout.photos.appending(path: "2024")
            try files.createDirectory(at: year, withIntermediateDirectories: true)
            #expect(try await layout.check(toPhotos.appending(path: "2024")) == .refused(.insideDestination))
            let otherCase = layout.root.appending(path: "PHOTOS")
            if files.fileExists(atPath: otherCase.path) {
                #expect(try await layout.check(otherCase) == .refused(.isDestination))
            }
            // A sibling whose name only begins the same is another folder.
            let sibling = layout.root.appending(path: "Photos 2")
            try files.createDirectory(at: sibling, withIntermediateDirectories: true)
            #expect(try await layout.check(sibling) == .usable(BackupDiskSharing(source: true, destination: true)))
        }
    }

    /// The destination may not be there yet: the import makes it.
    @Test func aDestinationThatIsNotThereYet() async throws {
        try await with { layout in
            let later = layout.backup.appending(path: "New/Photos")
            let inside = try await layout.check(layout.backup, source: layout.card, destination: later)
            #expect(inside == .refused(.containsDestination))
            let elsewhere = layout.root.appending(path: "New/Photos")
            let apart = try await layout.check(layout.backup, source: layout.card, destination: elsewhere)
            #expect(apart == .usable(BackupDiskSharing(source: true, destination: true)))
        }
    }

    /// One folder reached through two mounts has two identifiers: the file the
    /// check writes tells. Two mounts are stood in for by saying so.
    @Test func aFolderThroughTwoMountsIsFoundByTheProbe() throws {
        try RepositoryFiles.withTemporaryDirectorySync { root in
            let layout = try Layout(root)
            let inside = layout.photos.appending(path: "A/B")
            try FileManager.default.createDirectory(at: inside, withIntermediateDirectories: true)
            func relation(_ folder: URL, to other: URL, probe: String = "probe") throws -> FolderProbe.Relation {
                try Data().write(to: folder.appending(path: "probe"))
                defer { try? FileManager.default.removeItem(at: folder.appending(path: "probe")) }
                var real = try #require(RealFolder(folder))
                // Another mount of a server's folder: another device number.
                real.device = -1
                real.isLocal = false
                return FolderProbe(folder: real, file: probe).relation(to: other)
            }
            #expect(try relation(layout.photos, to: layout.photos) == .same)
            #expect(try relation(inside, to: layout.photos) == .inside)
            #expect(try relation(layout.root, to: layout.photos) == .contains)
            #expect(try relation(layout.backup, to: layout.photos) == .separate)
        }
    }

    // MARK: Library photos (RI-3)

    private func library(at folder: URL) async throws -> Catalog {
        let catalog = try Catalog.makeInMemory()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("photo".utf8).write(to: folder.appending(path: "a.jpg"))
        _ = try await Importer(catalog: catalog, metadataReader: ImageIOMetadataReader()).importFolder(folder)
        #expect(try await catalog.allImages().count == 1)
        return catalog
    }

    @Test func aFolderHoldingLibraryPhotosIsRefused() async throws {
        try await with { layout in
            let earlier = layout.backup.appending(path: "2023/Trip")
            let catalog = try await library(at: earlier)
            #expect(try await layout.check(layout.backup, catalog: catalog) == .refused(.holdsLibraryPhotos))
            #expect(try await layout.check(earlier, catalog: catalog) == .refused(.holdsLibraryPhotos))
            // Also when the file, and its folder, are gone.
            try FileManager.default.removeItem(at: layout.backup.appending(path: "2023"))
            #expect(try await layout.check(layout.backup, catalog: catalog) == .refused(.holdsLibraryPhotos))
            #expect(try await layout.check(layout.root.appending(path: "Card"), catalog: catalog) == .refused(.isSource))
        }
    }

    /// Every backup holds the library photos' content: that is no reason.
    @Test func aCopyOfALibraryPhotoIsNoReasonToRefuse() async throws {
        try await with { layout in
            let trip = layout.photos.appending(path: "Trip")
            let catalog = try await library(at: trip)
            try FileManager.default.copyItem(at: trip, to: layout.backup.appending(path: "Trip"))
            #expect(try await layout.check(layout.backup, catalog: catalog)
                    == .usable(BackupDiskSharing(source: true, destination: true)))
        }
    }

    /// A photo on a disk that isn't connected can't be in a folder that is,
    /// also when that disk was last mounted at the same path.
    @Test func aPhotoOnAnotherDiskOfThatPathIsNoReasonToRefuse() async throws {
        try await with { layout in
            let catalog = try Catalog.makeInMemory()
            let volume = try await catalog.registerVolume(VolumeDescriptor(
                identity: "uuid:gone", name: "Gone", mountPath: layout.backup.path, isRemovable: true, isNetwork: false))
            let project = try await catalog.createProject(name: "P", sourcePath: "/")
            _ = try await catalog.insertMasters(
                [NewMaster(relativePath: "a.jpg", fileSize: 1, modifiedAt: Date(), contentHash: "x", metadata: .empty)],
                volumeID: try #require(volume.id), projectID: try #require(project.id))
            #expect(try await layout.check(layout.backup, catalog: catalog)
                    == .usable(BackupDiskSharing(source: true, destination: true)))
        }
    }

    // MARK: Disks (R5)

    @Test func theStartupDisksDriveIsKnown() throws {
        // The system and data volumes are two volumes of one drive.
        #expect(PhysicalDisk.isShared("/", FileManager.default.temporaryDirectory.path))
        #expect(!PhysicalDisk.isShared("/", "/dev"))
        #expect(PhysicalDisk.drives(ofDevice: "//user@server/share").isEmpty)
    }

    @Test(.enabled(if: MemoryHeavy.MergeSafetyTests.canAttachFAT32, "hdiutil can't make or attach a FAT32 image here"))
    func aBackupOnADiskOfItsOwnHasNoWarning() async throws {
        try await with { layout in
            try await DiskImage.with(in: layout.root, name: "Drive") { drive in
                let folder = drive.url.appending(path: "Backup", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                #expect(try await layout.check(folder) == .usable(BackupDiskSharing()))
                try drive.detach()
                #expect(try await layout.check(folder) == .refused(.missing))
            }
        }
    }
}

extension RepositoryFiles {
    static func withTemporaryDirectorySync<T>(_ body: (URL) throws -> T) throws -> T {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "photocore-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: url) }
        return try body(url)
    }
}

/// A FAT32 disk image mounted in a test's folder: a disk that can be full, or
/// go away.
struct DiskImage: Sendable {
    let url: URL
    private let image: URL

    static func with(in root: URL, name: String, size: String = "64m", _ body: (DiskImage) async throws -> Void) async throws {
        let disk = DiskImage(url: root.appending(path: name, directoryHint: .isDirectory), image: root.appending(path: "\(name).dmg"))
        try FileManager.default.createDirectory(at: disk.url, withIntermediateDirectories: true)
        try hdiutil("create", "-size", size, "-fs", "MS-DOS FAT32", "-volname", "BACKUP", disk.image.path)
        try disk.attach()
        defer { try? disk.detach() }
        try await body(disk)
    }

    func attach() throws { try Self.hdiutil("attach", "-nobrowse", "-mountpoint", url.path, image.path) }
    func detach() throws { try Self.hdiutil("detach", "-force", url.path) }

    private static func hdiutil(_ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
    }
}
