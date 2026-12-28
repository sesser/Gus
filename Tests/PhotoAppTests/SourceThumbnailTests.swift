import AppKit
import Foundation
@testable import PhotoCore
import PhotoFixtures
@testable import PhotoUI
import Testing

/// Two cards of one camera share their name and their file names, so a file's
/// place alone doesn't say which picture it is (issue #97, design review F1).
@Suite("Import grid thumbnails", .timeLimit(.minutes(1)))
@MainActor
struct SourceThumbnailTests {
    /// A landscape picture, then a portrait one in its place, as scanned.
    private func files(in root: URL) throws -> (first: SourceFile, replace: () throws -> SourceFile) {
        let url = root.appending(path: "DSC00001.JPG")
        func write(_ width: Int, _ height: Int, day: Double) throws -> SourceFile {
            try? FileManager.default.removeItem(at: url)
            try SyntheticImages.writeJPEG(to: url, width: width, height: height, seed: 1)
            let date = Date(timeIntervalSince1970: day * 86_400)
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
            let size = try #require(try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64)
            return SourceFile(url: url, size: size, modifiedAt: date, kind: .jpeg, metadata: ImageMetadata())
        }
        return (try write(64, 32, day: 1), { try write(32, 64, day: 2) })
    }

    @Test func anotherFileInItsPlaceHasItsOwnThumbnail() async throws {
        try await ScratchLibrary.with([]) { library in
            let thumbnails = SourceThumbnails()
            let (first, replace) = try files(in: library.root)
            let one = try #require(await thumbnails.thumbnail(for: first, pixelSize: 64, colorSpace: nil))
            #expect(one.width > one.height)
            let second = try replace()
            let other = try #require(await thumbnails.thumbnail(for: second, pixelSize: 64, colorSpace: nil))
            #expect(other.width < other.height)
        }
    }

    /// A picture read while another card was in place isn't kept as the first
    /// one's, which gets its own when it is back (code review C10).
    @Test func aThumbnailReadFromAnotherCardIsNotKept() async throws {
        try await ScratchLibrary.with([]) { library in
            let thumbnails = SourceThumbnails()
            let (first, replace) = try files(in: library.root)
            let aside = library.root.appending(path: "aside.JPG")
            try FileManager.default.moveItem(at: first.url, to: aside)
            _ = try replace()
            _ = await thumbnails.thumbnail(for: first, pixelSize: 64, colorSpace: nil)
            try FileManager.default.removeItem(at: first.url)
            try FileManager.default.moveItem(at: aside, to: first.url)
            let back = try #require(await thumbnails.thumbnail(for: first, pixelSize: 64, colorSpace: nil))
            #expect(back.width > back.height)
        }
    }

    /// A file that is still there is read once, with the size and date a scan gives it.
    @Test func aThumbnailIsKept() async throws {
        try await ScratchLibrary.with([]) { library in
            let url = library.root.appending(path: "DSC00001.JPG")
            try SyntheticImages.writeJPEG(to: url, width: 64, height: 32, seed: 1)
            let shots = try await SourceScanner.scan(library.root, reader: ImageIOMetadataReader())
            let file = try #require(shots.first { $0.primary.name == "DSC00001.JPG" }?.primary)
            let thumbnails = SourceThumbnails()
            let read = try #require(await thumbnails.thumbnail(for: file, pixelSize: 64, colorSpace: nil))
            try FileManager.default.removeItem(at: url)
            #expect(await thumbnails.thumbnail(for: file, pixelSize: 64, colorSpace: nil) === read)
        }
    }

    /// Also in a cell that shows the first when the second is scanned.
    @Test func aCellShowsTheFileThatIsThereNow() async throws {
        try await ScratchLibrary.with([]) { library in
            let (first, replace) = try files(in: library.root)
            let cell = ImportCell()
            let view = try #require(cell.view as? ImportCellView)
            cell.configure(with: SourceShot(files: [first]), included: true, colorSpace: nil, pixelSize: 64)
            await pollUntil { view.image != nil }
            #expect(view.image.map { $0.width > $0.height } == true)
            cell.configure(with: SourceShot(files: [try replace()]), included: true, colorSpace: nil, pixelSize: 64)
            #expect(view.image == nil)
            await pollUntil { view.image != nil }
            #expect(view.image.map { $0.width < $0.height } == true)
        }
    }
}
