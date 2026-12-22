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

    @Test func aKeptUploadSaysWhatWasNotApplied() {
        #expect(PublishText.kept(.metadataSetting(sent: .all, now: .noLocation), now: .noLocation)
            == "sent earlier with Metadata set to “All metadata”, so any location it had is still on the server. This publish's “All except location” wasn't applied.")
        #expect(PublishText.kept(.metadataSetting(sent: .copyright, now: .all), now: .all)
            == "sent earlier with Metadata set to “Copyright and contact only”, and left that way. This publish's “All metadata” wasn't applied.")
    }

    @Test func aLocationIsNamedOnlyWhenThisPublishLeavesItOut() {
        let line = "sent earlier and left that way. Any change since to its title, caption, keywords or other metadata, or to Timeline or Archive, wasn't applied."
        #expect(PublishText.kept(.details, now: .all) == line)
        for now in [ExportSettings.Metadata.noLocation, .copyright, .none] {
            #expect(PublishText.kept(.details, now: now)
                == line + " If it was sent with “All metadata”, any location it had is still on the server.")
        }
    }

    @Test func activityCountsThePhotosLeftAsSent() {
        func lines(kept: Int) -> [String] {
            let items = (0..<3).map { index in
                var item = PublishItem(versionID: Int64(index), name: "\(index).jpg", album: false, stacking: false)
                item.upload = .accepted(.duplicate("\(index)"))
                item.check = .usable
                item.kept = index < kept ? .details : nil
                return item
            }
            let service = RemoteServiceRecord(name: "Home", address: "https://photos.example")
            return PublishText.activityLines(PublishRun(service: service, choices: PublishChoices(settings: ExportSettings(), album: .none, visibility: .timeline, stacking: false), description: nil, items: items))
        }
        // The app's bundle has the plural forms; a test sees the key.
        #expect(lines(kept: 2).last?.hasPrefix("2 already there ") == true)
        #expect(lines(kept: 2).count == lines(kept: 0).count + 1)
    }

    @Test func tooManyPhotosSaysWhatToDoAndGivesNoCause() {
        let line = PublishText.failure(.lookupTooMany, already: false)
        #expect(line.hasPrefix("not published: the server has too many photos from around this one's date"))
        #expect(line.hasSuffix("export it and upload it there."))
    }
}
