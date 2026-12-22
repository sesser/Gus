import PhotoCore
import PhotoUI
import Testing

/// What the import window says when a busy server stopped a run (issue #401).
@Suite("Server import texts")
struct ServerImportTextTests {
    @Test func aBusyServerIsNamedWithItsAnswerAndThePhoto() throws {
        var result = RemoteImportResult(nextCounter: 1)
        result.imported = 2
        result.failures = [RemoteImportFailure(name: "IMG_7.JPG", kind: .serverError(429))]
        result.stop = .serverBusy(status: 429, photo: "IMG_7.JPG")
        let alert = try #require(ServerText.alert(result, name: "Home"))
        #expect(alert.title.contains("Home") && alert.title.contains("429"))
        #expect(alert.message.contains("IMG_7.JPG") && alert.message.hasSuffix("deselect it and import the others."))
        let lines = ServerText.activityLines(RemoteImportReport(result), name: "Home").split(separator: "\n")
        #expect(lines.count == 4)
        #expect(lines[1] == alert.title && lines[3].hasPrefix("IMG_7.JPG: "))
    }

    /// After two 500s in a row the message says that two photos failed (design
    /// review D8); 429 and 408 stop at one photo and say so.
    @Test func twoPhotosInARowAreSaid() throws {
        func message(_ status: Int) throws -> String {
            var result = RemoteImportResult(nextCounter: 1)
            result.imported = 3
            result.stop = .serverBusy(status: status, photo: "IMG_7.JPG")
            return try #require(ServerText.alert(result, name: "Home")).message
        }
        #expect(try message(500) == "3 photos were imported before the import stopped. The server could not send two photos in a row, even after several tries; the last was IMG_7.JPG. Photos already imported are marked, so importing again later takes only the rest. If the same photo fails again, deselect it and import the others.")
        for status in [408, 429] {
            #expect(try message(status).contains("The server could not send IMG_7.JPG after several tries."))
        }
    }
}
