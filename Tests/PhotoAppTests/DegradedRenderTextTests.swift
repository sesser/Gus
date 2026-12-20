@testable import PhotoApp
@testable import PhotoCore
import Testing

/// The sentences for a photo not rendered as edited (issue #397), in the
/// designer's wording (design review DQ1, DQ2): the inspector's caption,
/// Activity's export line and the publish results' line.
@MainActor
@Suite("Degraded render texts")
struct DegradedRenderTextTests {
    @Test func theCaptionNamesTheTableAndSaysWhatToDo() {
        #expect(LookTableText.missing("Red Wash")
                == "“Red Wash” is missing from the library, so this photo is shown without it. Import it again, or choose another table.")
        #expect(LookTableText.missing("")
                == "This table is missing from the library, so this photo is shown without it. Import it again, or choose another table.")
    }

    @Test func exportLines() {
        func line(_ reason: ExportSummary.Failure.Reason) -> String {
            ExportModel.text(ExportSummary.Failure(fileName: "IMG_1.jpg", reason: reason))
        }
        #expect(line(.missingLookTable(name: "Red Wash"))
                == "IMG_1.jpg: its look-up table “Red Wash” is missing from the library. Import it again, or choose another table.")
        #expect(line(.missingLookTable(name: ""))
                == "IMG_1.jpg: its look-up table is missing from the library. Import it again, or choose another table.")
        #expect(line(.kernelUnavailable(step: .lensCorrections))
                == "IMG_1.jpg: lens correction could not be set up on this Mac. Turn it off to export the photo without it.")
        #expect(line(.kernelUnavailable(step: .spots))
                == "IMG_1.jpg: Spots could not be set up on this Mac. Turn it off to export the photo without it.")
    }

    @Test func publishLines() {
        #expect(PublishText.failure(.missingLookTable(name: "Red Wash"), already: false)
                == "not published: its look-up table “Red Wash” is missing from the library. Import it again, or choose another table.")
        #expect(PublishText.failure(.missingLookTable(name: ""), already: false)
                == "not published: its look-up table is missing from the library. Import it again, or choose another table.")
        #expect(PublishText.failure(.kernelUnavailable(step: .colorFringes), already: false)
                == "not published: Color Fringes could not be set up on this Mac. Turn it off to publish the photo without it.")
        #expect(PublishText.failure(.kernelUnavailable(step: .colorAlignment), already: false)
                == "not published: Color Alignment could not be set up on this Mac. Turn it off to publish the photo without it.")
    }
}
