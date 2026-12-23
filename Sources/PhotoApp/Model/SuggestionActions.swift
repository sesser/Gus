import Foundation
import PhotoCore

extension LibraryModel {
    /// Photo ▸ Suggest Keywords, the context menu's and the toolbar's: the
    /// action targets, with the suggestions in view (Info tab, Keywords
    /// expanded; design.md I7). The analysis itself is
    /// `KeywordSuggestionModel`'s.
    func suggestKeywordsForTargets() {
        keywordSuggestions.suggest(for: actionTargetVersionIDs)
        showsInspector = true
        inspectorTab = .info
        InspectorExpansion.shared.set(InspectorView.keywordsKey, true)
    }
}
