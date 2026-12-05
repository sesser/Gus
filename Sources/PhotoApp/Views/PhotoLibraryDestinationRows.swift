import PhotoCore
import PhotoUI
import SwiftUI

/// What the publish sheet shows under Destination with Apple Photos chosen
/// (issue #299, design §3.3, §3.4): what an add can and can't do, the iCloud
/// sentence, and the access state, with its blocks when it is off.
struct PhotoLibraryDestinationRows: View {
    let publish: PublishModel

    var body: some View {
        Caption(text: PublishText.photoLibraryCaption)
        InfoLine(text: PublishText.iCloudNote)
        switch publish.photoAccess {
        case .notDetermined?:
            InfoLine(text: PublishText.permissionNotAsked)
        case .denied?:
            PhotoLibraryAccessBlock(publish: publish, title: PublishText.accessDeniedTitle,
                                    detail: PublishText.accessDeniedDetail, offersReset: true)
        case .restricted?:
            PhotoLibraryAccessBlock(publish: publish, title: PublishText.accessRestrictedTitle,
                                    detail: PublishText.accessRestrictedDetail, offersReset: false)
        case .authorized?, nil:
            EmptyView()
        }
    }
}

/// Denied or restricted (design §3.3): the route in words and in a button,
/// Check Again, and for denied the stale-grant fix, closed.
private struct PhotoLibraryAccessBlock: View {
    let publish: PublishModel
    let title: String
    let detail: String
    let offersReset: Bool
    @State private var showsReset = false
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: "exclamationmark.triangle")
                .font(.system(size: 13, weight: .semibold))
            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Check Again") { publish.checkPhotoAccessAgain() }
                Button(PublishText.openSystemSettings) { publish.openPhotoSettings() }
                // Check Again found nothing changed (design review F3).
                if let still = publish.photoAccessStillLine {
                    Text(still)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            if offersReset {
                DisclosureGroup(PublishText.staleGrantLabel, isExpanded: $showsReset) {
                    VStack(alignment: .leading, spacing: 6) {
                        Caption(text: PublishText.staleGrantText)
                        HStack(alignment: .firstTextBaseline) {
                            // The running bundle's identifier, never a catalog string (AP5).
                            Text(verbatim: publish.resetCommand)
                                .font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            Button {
                                publish.copyResetCommand()
                                copied = true
                                Task {
                                    try? await Task.sleep(for: .seconds(2))
                                    copied = false
                                }
                            } label: {
                                if copied {
                                    Label(PublishText.copied, systemImage: "checkmark")
                                } else {
                                    Text(PublishText.copyCommand)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .onAppear { AccessibilityText.announce(title, priority: .medium) }
        .onChange(of: title) { _, new in AccessibilityText.announce(new, priority: .medium) }
    }
}
