import AppKit
import PhotoCore
import PhotoUI
import SwiftUI

/// The Adjust tab for the video in the loupe (video-editing-export design
/// §2, §5, §10, §11): its state, then the Presets, Look, Trim and Audio
/// sections. No adjustment sliders (PRD R10); the Audio section's two are
/// sound levels.
struct VideoAdjustView: View {
    let model: LibraryModel

    var body: some View {
        // An offline video shows its poster in the loupe, with no player to open it.
        if let item = model.focusedItem, model.isOffline(item) {
            ContentUnavailableView(VideoText.offlineTitle, systemImage: "externaldrive.badge.xmark",
                                   description: Text(VideoText.offlineMessage))
        } else {
            state
        }
    }

    @ViewBuilder
    private var state: some View {
        switch model.video.state {
        case .idle, .loading:
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .offline:
            ContentUnavailableView(VideoText.offlineTitle, systemImage: "externaldrive.badge.xmark",
                                   description: Text(VideoText.offlineMessage))
        case .unreadable(let failure):
            ContentUnavailableView(VideoText.unreadableTitle, systemImage: "exclamationmark.triangle",
                                   description: Text(AdjustText.unreadableMessage(failure)))
        case .ready:
            AppKitScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    PresetsSection(model: model)
                    InspectorSeparator()
                    VideoLookSection(model: model)
                    InspectorSeparator()
                    VideoTrimSection(video: model.video)
                    InspectorSeparator()
                    VideoAudioSection(video: model.video)
                }
                .padding(InspectorMetrics.padding)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// In, Out and Duration (read-only, `m:ss.ff`), then Trim… and Reset (design §5).
struct VideoTrimSection: View {
    let video: VideoEditor
    @InspectorExpanded(Self.key, family: .adjust, default: true) private var isExpanded

    static let key = "adjust.section.videoTrim"

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: VideoText.trimSection, isExpanded: $isExpanded, family: .adjust,
                          reset: video.canResetTrim ? { video.resetTrim() } : nil) {
                AppKitButton(symbol: "arrow.counterclockwise", style: .borderless, tint: .secondaryLabelColor,
                             help: VideoText.resetTrim, isEnabled: video.canResetTrim) {
                    video.resetTrim()
                }
                .disabled(!video.canResetTrim)
            }
            if isExpanded {
                rows
                HStack(spacing: 10) {
                    AppKitButton(title: VideoText.trimMenu, symbol: "timeline.selection", style: .push,
                                 help: String(localized: "Show the trim handles on the whole clip (⌘T)",
                                              comment: "Help tag of the inspector's Trim… button"),
                                 isEnabled: video.canBeginTrimming) {
                        video.beginTrimming()
                    }
                    // SwiftUI's environment re-enables a hosted button otherwise (HeadingResetTests).
                    .disabled(!video.canBeginTrimming)
                    AppKitButton(title: VideoText.reset, style: .push,
                                 help: String(localized: "Play and export the whole clip again",
                                              comment: "Help tag of the inspector's Trim Reset button"),
                                 isEnabled: video.canResetTrim) {
                        video.resetTrim()
                    }
                    .disabled(!video.canResetTrim)
                    Spacer()
                }
            }
        }
    }

    @ViewBuilder
    private var rows: some View {
        if let range = video.range {
            VStack(alignment: .leading, spacing: 4) {
                row(VideoText.inPoint, VideoText.time(range.start))
                row(VideoText.outPoint, VideoText.time(range.end))
                row(VideoText.duration, VideoText.time(range.end - range.start))
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: InspectorMetrics.gap) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: InspectorMetrics.labelWidth, alignment: .leading)
            Text(value)
                .monospacedDigit()
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 11))
        .accessibilityElement(children: .combine)
    }
}
