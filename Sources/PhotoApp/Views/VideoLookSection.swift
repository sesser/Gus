import AppKit
import PhotoCore
import PhotoUI
import SwiftUI

/// The Look section of a video's Adjust tab (video-editing-export design
/// §10.2, §10.3): the look's name or No Look, the HDR caption, what the last
/// preset left out, then Choose Look-Up Table…, Remove Look and Show
/// Original / Show Adjustments. No sliders (PRD R10).
struct VideoLookSection: View {
    let model: LibraryModel
    @InspectorExpanded(Self.key, family: .adjust, default: true) private var isExpanded

    static let key = "adjust.section.videoLook"

    private var video: VideoEditor { model.video }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // A reset like the Trim section's (video looks design review I6): it removes the look.
            SectionHeader(title: VideoText.lookSection, isExpanded: $isExpanded, family: .adjust,
                          reset: video.canRemoveLook ? { video.removeLook() } : nil, resetTitle: VideoText.removeLook) {
                AppKitButton(symbol: "arrow.counterclockwise", style: .borderless, tint: .secondaryLabelColor,
                             help: VideoText.removeLook, isEnabled: video.canRemoveLook) {
                    video.removeLook()
                }
                .disabled(!video.canRemoveLook)
            }
            if isExpanded {
                VStack(alignment: .leading, spacing: 4) {
                    Text(name)
                        .font(.system(size: 11))
                        .foregroundStyle(video.look == nil ? .secondary : .primary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    if video.look != nil, video.isHDR {
                        caption(VideoText.hdrCaption)
                    }
                    if let note = video.note {
                        caption(VideoText.note(note))
                    }
                }
                AppKitButton(title: VideoText.chooseLookTable, style: .push,
                             help: String(localized: "Choose a look-up table as this video's look",
                                          comment: "Help tag of the Look section's Choose Look-Up Table… button"),
                             isEnabled: video.canChangeLook) {
                    model.showsLookTableSheet = true
                }
                // SwiftUI's environment re-enables a hosted button otherwise (HeadingResetTests).
                .disabled(!video.canChangeLook)
                HStack(spacing: 10) {
                    AppKitButton(title: VideoText.removeLook, style: .push,
                                 help: String(localized: "Play and export the video without a look",
                                              comment: "Help tag of the Look section's Remove Look button"),
                                 isEnabled: video.canRemoveLook) {
                        video.removeLook()
                    }
                    .disabled(!video.canRemoveLook)
                    AppKitButton(title: video.showsOriginal ? VideoText.showAdjustments : VideoText.showOriginal,
                                 style: .push,
                                 help: video.showsOriginal ? VideoText.showAdjustmentsHelp : VideoText.showOriginalHelp,
                                 isEnabled: video.canShowOriginal) {
                        video.toggleOriginal()
                    }
                    .disabled(!video.canShowOriginal)
                    Spacer()
                }
            }
        }
    }

    /// "Preset: Warm Dusk", "LUT: Name" (its library name while listed) or "No Look".
    private var name: String {
        guard let look = video.look else { return VideoText.noLook }
        return VideoText.lookName(look, tableName: model.lookTableLibrary.displayName(for: look.adjustments.lookTable))
    }

    /// The trim section's caption style: secondary, wrapping.
    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
