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
            let size = try #require(try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64)
            return SourceFile(url: url, size: size, modifiedAt: Date(timeIntervalSince1970: day * 86_400), kind: .jpeg, metadata: ImageMetadata())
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
