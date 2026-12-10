import AppKit
import PhotoCore
import PhotoUI
import SwiftUI

/// The Audio section of a video's Adjust tab (video-editing-export design
/// §11): Original Sound with its level, or "This video has no sound.", then
/// the added file: Add Audio File…, or its name, its level, Replace… and
/// Remove. Keep, remove, replace and mix come from these two controls, with
/// no mode picker. A level is one undo step per drag.
struct VideoAudioSection: View {
    let video: VideoEditor
    @InspectorExpanded(Self.key, family: .adjust, default: true) private var isExpanded

    static let key = "adjust.section.videoAudio"

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: VideoText.audioSection, isExpanded: $isExpanded, family: .adjust)
            if isExpanded {
                original
                added
            }
        }
    }

    private var audio: VideoAudio { video.audio }

    @ViewBuilder
    private var original: some View {
        if video.hasSound {
            VStack(alignment: .leading, spacing: 4) {
                AppKitCheckbox(state: audio.keepsOriginal ? .on : .off, label: VideoText.originalSound,
                               help: VideoText.originalSoundHelp, title: VideoText.originalSound,
                               isEnabled: video.canChangeOriginalSound) {
                    video.setKeepsOriginal(!audio.keepsOriginal)
                }
                AdjustSlider(title: VideoText.volume, value: Double(audio.originalVolume), range: 0...100,
                             defaultValue: 100, format: .percent,
                             isEnabled: video.canChangeOriginalSound && audio.keepsOriginal,
                             accessibilityLabel: VideoText.originalVolumeLabel,
                             fieldAccessibilityLabel: VideoText.volumeFieldLabel(VideoText.originalVolumeLabel)) { value, phase in
                    video.setOriginalVolume(Int(value.rounded()), phase: phase)
                }
            }
        } else {
            caption(VideoText.noSound)
        }
    }

    @ViewBuilder
    private var added: some View {
        VStack(alignment: .leading, spacing: 4) {
            ControlGroupLabel(text: VideoText.addedAudio)
            if let file = audio.added {
                Text(file.name)
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(file.name)
                    .textSelection(.enabled)
                if video.addedFileIsMissing {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                            .accessibilityHidden(true)
                        Text(VideoText.addedFileMissing)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                AdjustSlider(title: VideoText.volume, value: Double(file.volume), range: 0...100,
                             defaultValue: 100, format: .percent, isEnabled: video.canChangeAudio,
                             accessibilityLabel: VideoText.addedVolumeLabel,
                             fieldAccessibilityLabel: VideoText.volumeFieldLabel(VideoText.addedVolumeLabel)) { value, phase in
                    video.setAddedVolume(Int(value.rounded()), phase: phase)
                }
                HStack(spacing: 10) {
                    AppKitButton(title: VideoText.replace, style: .push, help: VideoText.replaceAudioHelp,
                                 isEnabled: video.canChangeAudio) {
                        video.chooseAudioFile()
                    }
                    // SwiftUI's environment re-enables a hosted button otherwise (HeadingResetTests).
                    .disabled(!video.canChangeAudio)
                    AppKitButton(title: VideoText.remove, style: .push, help: VideoText.removeAudioHelp,
                                 isEnabled: video.canRemoveAudioFile) {
                        video.removeAudioFile()
                    }
                    .disabled(!video.canRemoveAudioFile)
                    Spacer()
                }
                .padding(.top, 6)
                caption(VideoText.addedAudioCaption)
            } else {
                AppKitButton(title: VideoText.addAudioFile, style: .push, help: VideoText.addAudioHelp,
                             isEnabled: video.canChangeAudio) {
                    video.chooseAudioFile()
                }
                .disabled(!video.canChangeAudio)
            }
        }
    }

    /// The Look section's caption style: secondary, wrapping.
    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
