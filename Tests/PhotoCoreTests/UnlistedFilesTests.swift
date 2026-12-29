import Foundation
import Testing
@testable import PhotoCore

/// The look by file name for photos and videos an import doesn't list (issue
/// #97, R18, design §16.8).
@Suite("Unlisted files on a source")
struct UnlistedFilesTests {
    /// Looks through a card, or a folder, that holds empty files at `paths`.
    private func look(_ paths: [String], isCard: Bool = true, _ prepare: (URL) throws -> Void = { _ in }) throws -> UnlistedFiles {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: "unlisted-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? files.removeItem(at: root) }
        for path in (isCard ? ["DCIM/100TEST/a.JPG"] : ["a.JPG"]) + paths {
            let url = root.appending(path: path)
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: url)
        }
        try prepare(root)
        return UnlistedFiles.look(in: root, isCard: isCard)
    }

    private let some = UnlistedFiles(holdsPhotosOrVideos: true), none = UnlistedFiles()

    /// AC14.
    @Test(arguments: ["PRIVATE/M4ROOT/CLIP/C0001.MP4", "PRIVATE/AVCHD/BDMV/STREAM/00000.MTS", "clip.mov", "Photos/b.jpg",
                      "Zoo/c.cr3", "DCIMX/d.jpg", "Other/DCIM/e.jpg"])
    func aCardsPhotosAndVideosOutsideDCIM(path: String) throws {
        #expect(try look([path]) == some)
    }

    /// With its index in place macOS takes a camera's `AVCHD` folder for a
    /// package, which the scan passes over.
    @Test(arguments: [true, false]) func videosInAPackage(isCard: Bool) throws {
        var isPackage: Bool?
        let found = try look(["PRIVATE/AVCHD/BDMV/INDEX.BDM", "PRIVATE/AVCHD/BDMV/STREAM/00000.MTS"], isCard: isCard) { root in
            isPackage = try root.appending(path: "PRIVATE/AVCHD").resourceValues(forKeys: [.isPackageKey]).isPackage
        }
        #expect(isPackage == true && found == some)
        #expect(try look(["Trip.fcpbundle/Media/b.mxf"], isCard: isCard) == some)
    }

    /// The scan lists the app's own formats in `DCIM` of a card, and all over a folder.
    @Test func whatTheImportListsDoesNotCount() throws {
        #expect(try look(["DCIM/100TEST/b.MOV", "DCIM/101TEST/c.CR3", "DCIM/d.heic"]) == none)
        #expect(try look(["PRIVATE/M4ROOT/CLIP/C0001.MP4", "DCIM/b.jpg", "c.dng"], isCard: false) == none)
    }

    /// The formats the import can't read count anywhere, on any source.
    @Test func otherFormatsCountAnywhere() throws {
        #expect(SupportedFormats.unlistedExtensions.count == 27)
        #expect(SupportedFormats.unlistedExtensions.isDisjoint(with: SupportedFormats.allExtensions))
        for type in SupportedFormats.unlistedExtensions {
            #expect(try look(["DCIM/100TEST/b.\(type.uppercased())"]) == some, "\(type)")
        }
        #expect(try look(["Shoot/b.pef"], isCard: false) == some)
        #expect(try look(["PRIVATE/AVCHD/BDMV/STREAM/00000.MTS"], isCard: false) == some)
    }

    /// AC15.
    @Test func supportFilesAndHiddenFilesDoNotCount() throws {
        #expect(try look(["PRIVATE/M4ROOT/MEDIAPRO.XML", "PRIVATE/M4ROOT/THMBNL/C0001T01.THM", "PRIVATE/AVCHD/BDMV/INDEX.BDM",
                          "MISC/SETTINGS.DAT", "DCIM/100TEST/a.LRV", "DCIM/100TEST/a.WAV", "NIKON001.DSC", "mp4",
                          "PRIVATE/._C0001.MP4", ".Trashes/501/b.JPG", "PRIVATE/.b.mts"]) == none)
        // Hidden as on a FAT card, by a flag and not by name.
        #expect(try look(["Hidden/b.mp4"]) { root in
            var folder = root.appending(path: "Hidden"), values = URLResourceValues()
            values.isHidden = true
            try folder.setResourceValues(values)
        } == none)
    }

    /// Not a file on the source: a link out of it, a link to a file, a folder with such a name.
    @Test func linksAndFoldersDoNotCount() throws {
        let files = FileManager.default
        let outside = files.temporaryDirectory.appending(path: "outside-\(UUID().uuidString)", directoryHint: .isDirectory)
        try files.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: outside) }
        try Data().write(to: outside.appending(path: "b.mts"))
        #expect(try look([]) { root in
            try files.createSymbolicLink(at: root.appending(path: "Link"), withDestinationURL: outside)
            try files.createSymbolicLink(at: root.appending(path: "c.mts"), withDestinationURL: outside.appending(path: "b.mts"))
            try files.createDirectory(at: root.appending(path: "d.mts"), withIntermediateDirectories: true)
        } == none)
    }

    /// The app never reads in a Photos library (`.claude/rules/apple-photos.md`).
    @Test func aPhotosLibraryIsNotLookedInto() throws {
        #expect(try look(["Pictures/Photos Library.photoslibrary/originals/0/b.avi"]) == none)
        #expect(try look(["Pictures/Photos Library.photoslibrary/originals/0/b.avi", "Pictures/z.avi"]) == some)
    }

    /// What can't be opened is said, and doesn't end the look.
    @Test func foldersThatCannotBeOpened() throws {
        #expect(UnlistedFiles.look(in: URL(fileURLWithPath: "/nowhere-\(UUID().uuidString)"), isCard: true)
                == UnlistedFiles(couldNotReadAll: true))
        #expect(try look(["Locked/b.txt", "z/c.mp4"]) { root in
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: root.appending(path: "Locked").path)
        } == UnlistedFiles(holdsPhotosOrVideos: true, couldNotReadAll: true))
    }
}
