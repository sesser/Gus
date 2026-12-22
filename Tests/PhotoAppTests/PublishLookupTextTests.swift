@testable import PhotoApp
import PhotoCore
import Testing

/// Publish Results' lines for a photo that wasn't sent because the catalog
/// or the server couldn't say what became of it (issue #400, design review
/// D1 and D2).
@MainActor
@Suite("Publish results for unanswered uploads")
struct PublishLookupTextTests {
    @Test func aCauseFollowsAsItsOwnSentence() {
        #expect(PublishText.failure(.catalogUnwritable("Database or disk is full."), already: false)
            == "not published: the library's catalog couldn't be written to, so nothing was sent. Database or disk is full.")
        #expect(PublishText.failure(.catalogUnreadable("Disk I/O error."), already: false)
            == "not published: the library's catalog couldn't be read. Disk I/O error.")
        #expect(PublishText.failure(.lookupFailed(.server(status: 500, message: nil)), already: false)
            == "not published: the app couldn't tell whether the server already has it, so nothing was sent. The server answered 500.")
    }

    @Test func tooManyPhotosSaysWhatToDoAndGivesNoCause() {
        let line = PublishText.failure(.lookupTooMany, already: false)
        #expect(line.hasPrefix("not published: the server has too many photos from around this one's date"))
        #expect(line.hasSuffix("export it and upload it there."))
    }
}
