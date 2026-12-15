import Foundation

/// Saves that failed before the window was put back to what the catalog
/// holds: one restore and one warning answer them all (issue #399).
struct FailedSaveBurst {
    /// Writes that failed.
    var count: Int
    /// The first failure's reason, as the system gives it.
    let detail: String
    /// The undo step of the first failed write, when there was one.
    let action: String?
}

/// Activity's warning after saves failed (issue #399).
enum SaveFailureText {
    /// The warning's first line, which VoiceOver also hears; the reason follows on a line of its own.
    static func notSaved(count: Int) -> String {
        count == 1
            ? String(localized: "Your change couldn't be saved. Photos are back to their saved values, and undo history was cleared.",
                     comment: "Activity warning after a change could not be saved to the library; the reason follows on the next line")
            : String(localized: "\(count) changes couldn't be saved. Photos are back to their saved values, and undo history was cleared.",
                     comment: "Activity warning after several changes in a row could not be saved to the library (the count is 2 or more); the reason follows on the next line")
    }
}
