import Foundation
import GRDB
import Testing
@testable import PhotoCore

/// Issue #325: the Import window's In Library marks for a server must follow
/// the catalog both ways. A link and a publish record go with their version
/// (issue #28 R17), so a mark read earlier has to be dropped when a read no
/// longer finds it; the window kept every mark it ever read until relaunch.
@Suite("Server In Library marks")
struct RemoteLibraryMarksTests {
    private typealias Marks = RemoteLibraryMarks

    @Test("A read replaces the answers for the ids it asked about and leaves the others alone")
    func replacesAmongTheIdsAsked() {
        var marks = Marks()
        let first = marks.replace(among: ["a", "b", "c"], with: .init(linked: ["a"], published: ["b"]))
        #expect(first == .init(marked: ["a", "b"], unmarked: []))
        #expect(marks.isInLibrary("a") && marks.isInLibrary("b") && !marks.isInLibrary("c"))

        // The photo behind "a" was removed; "b" is outside the second read.
        let second = marks.replace(among: ["a", "c"], with: .init())
        #expect(second == .init(marked: [], unmarked: ["a"]))
        #expect(!marks.isInLibrary("a"))
        #expect(marks.isInLibrary("b"))
        #expect(marks.published == ["b"] && marks.linked.isEmpty)
    }

    @Test("A photo both imported and published stays In Library while either record remains")
    func staysWhileEitherRemains() {
        var marks = Marks()
        marks.replace(among: ["a"], with: .init(linked: ["a"], published: ["a"]))
        let changes = marks.replace(among: ["a"], with: .init(linked: [], published: ["a"]))
        #expect(changes.isEmpty)
        #expect(marks.isInLibrary("a") && marks.linked.isEmpty)
    }

    @Test("Removing photos from the library takes their marks: imported, published and both (#325, issue #28 R17)")
    func removalDropsMarks() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await PublishJobTests.fixture(root, files: ["a.jpg", "b.jpg", "c.jpg"])
            let a = try await f.version("a.jpg"), b = try await f.version("b.jpg"), c = try await f.version("c.jpg")
            let target = RemoteLinkTarget(provider: .immich, address: f.address, serviceID: nil)
            try await f.catalog.database.write { db in
                _ = try Catalog.insertLink(db, remoteID: "linked", fingerprint: "x", link: target, versionID: a, at: Date())
                _ = try Catalog.insertLink(db, remoteID: "both", fingerprint: "x", link: target, versionID: c, at: Date())
                for (remoteID, version) in [("published", b), ("both", c)] {
                    var record = RemotePublicationRecord(address: f.address, remoteId: remoteID, versionId: version,
                                                         serviceId: nil, answer: .created, pictureDigest: "p",
                                                         metadataDigest: "m", fileDigest: "f")
                    try record.insert(db)
                }
            }
            let ids = ["linked", "published", "both", "unrelated"]
            var marks = Marks()
            marks.replace(among: ids, with: try await f.catalog.remoteLibraryMarks(provider: .immich, address: f.address,
                                                                                    among: ids))
            #expect(marks.linked == ["linked", "both"] && marks.published == ["published", "both"])
            #expect(ids.map(marks.isInLibrary) == [true, true, true, false])

            // Another server's marks are not this one's.
            let other = try await f.catalog.remoteLibraryMarks(provider: .immich, address: "https://other.example", among: ids)
            #expect(other == .init())

            // Remove the imported photo and the one that was both; the published one stays.
            try await f.catalog.removePhotos(versionIDs: [a, c])
            let after = try await f.catalog.remoteLibraryMarks(provider: .immich, address: f.address, among: ids)
            let changes = marks.replace(among: ids, with: after)
            #expect(changes.unmarked == ["linked", "both"] && changes.marked.isEmpty)
            #expect(ids.map(marks.isInLibrary) == [false, true, false, false])

            // Removing the last one empties the marks.
            try await f.catalog.removePhotos(versionIDs: [b])
            marks.replace(among: ids, with: try await f.catalog.remoteLibraryMarks(provider: .immich, address: f.address,
                                                                                    among: ids))
            #expect(marks == Marks())
        }
    }

    @Test("The one read agrees with the two reads it replaces, and an empty list reads nothing")
    func agreesWithTheSeparateReads() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let f = try await PublishJobTests.fixture(root, files: ["a.jpg", "b.jpg"])
            let a = try await f.version("a.jpg"), b = try await f.version("b.jpg")
            let target = RemoteLinkTarget(provider: .immich, address: f.address, serviceID: nil)
            try await f.catalog.database.write { db in
                _ = try Catalog.insertLink(db, remoteID: "l", fingerprint: "x", link: target, versionID: a, at: Date())
                var record = RemotePublicationRecord(address: f.address, remoteId: "p", versionId: b, serviceId: nil,
                                                     answer: .duplicate, pictureDigest: "p", metadataDigest: "m",
                                                     fileDigest: "f")
                try record.insert(db)
            }
            let ids = ["l", "p", "x"]
            let reading = try await f.catalog.remoteLibraryMarks(provider: .immich, address: f.address, among: ids)
            #expect(reading.linked == (try await f.catalog.linkedRemoteIDs(provider: .immich, address: f.address, among: ids)))
            #expect(reading.published == (try await f.catalog.publishedRemoteIDs(address: f.address, among: ids)))
            #expect(try await f.catalog.remoteLibraryMarks(provider: .immich, address: f.address, among: []) == .init())
        }
    }
}
