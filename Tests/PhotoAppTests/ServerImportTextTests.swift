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
}
