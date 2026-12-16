import AppKit
import PhotoCore

/// The open photo's history entries as the panel shows them, with the photo
/// they were read for and the formatters of that load.
struct EditHistoryList {
    var versionID: Int64?
    /// Newest first; the first entry is the current state.
    var entries: [EditHistoryEntry] = []
    var time = EditHistoryTime()
    /// Reading the entries failed.
    var failed = false
}

extension LibraryModel {
    /// A write recorded (or may have recorded) entries: the History list
    /// reloads. The editors and the failed-save restore call this.
    func historyChanged() {
        history.changed()
    }

    /// Returns the open photo to the state `entry` recorded (click or Return in
    /// the list). One undo step named "Revert to “…”", one new entry.
    func revertHistory(to entry: EditHistoryEntry) {
        let list = history.list
        guard mode == .loupe, list.entries.first?.id != entry.id, let versionID = list.versionID else { return }
        if item(versionID: versionID)?.isVideo == true {
            video.revert(toHistoryEntry: entry, ofVersion: versionID)
        } else {
            editor.revert(toHistoryEntry: entry, ofVersion: versionID)
        }
    }
}
