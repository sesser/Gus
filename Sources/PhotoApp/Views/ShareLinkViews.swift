import AppKit
import PhotoCore
import PhotoUI
import SwiftUI

/// The Share Link controls (issue #297, design §2.2 to §2.5): shared by the
/// publish sheet's section and the results' Create Share Link page, so the
/// two cannot drift (design §7). Shown with the option on; every control is a
/// system control.
struct ShareLinkControls: View {
    @Binding var form: ShareLinkForm
    let exposure: ShareLinkExposure

    var body: some View {
        // What it covers (R7), following the Album pop-up at once.
        Caption(text: PublishText.exposure(exposure))
        if exposure.showsEarlierLinksNote {
            Caption(text: PublishText.earlierLinksNote)
        }
        // Not announced: it says what the box just ticked does (design §2.2).
        IssueText(text: PublishText.linkWarning)
        Toggle(PublishText.showMetadata, isOn: $form.showMetadata)
            .toggleStyle(.checkbox)
        Caption(text: PublishText.showMetadataCaption)
        // Indented under Show metadata: the dependency shown by position (HIG Toggles).
        VStack(alignment: .leading, spacing: 4) {
            Toggle(PublishText.allowDownload, isOn: $form.allowDownload)
                .toggleStyle(.checkbox)
                .disabled(!form.showMetadata)
                .accessibilityHint(Text(form.showMetadata ? "" : PublishText.downloadNeedsMetadata))
            if !form.showMetadata {
                Caption(text: PublishText.downloadNeedsMetadata)
            }
        }
        .padding(.leading, 16)
        Picker(PublishText.expires, selection: $form.expiry) {
            ForEach(ShareLinkExpiry.allCases, id: \.self) { expiry in
                Text(PublishText.expiry(expiry)).tag(expiry)
            }
        }
        .pickerStyle(.menu)
        if form.expiry != .never {
            Caption(text: PublishText.expiryCaption)
        }
        // Secure fields with no content type: nothing is suggested or offered
        // for saving (design §4.3, M1). The text never leaves the form value.
        SecureField(PublishText.password,
                    text: Binding(get: { form.password.text }, set: { form.password = ShareLinkPassword($0) }),
                    prompt: Text(PublishText.passwordPrompt))
            .textContentType(nil)
            .accessibilityHint(Text(PublishText.passwordCaption))
        Caption(text: PublishText.passwordCaption)
        if !form.password.isEmpty {
            SecureField(PublishText.confirmPassword,
                        text: Binding(get: { form.confirmation.text }, set: { form.confirmation = ShareLinkPassword($0) }),
                        prompt: Text(PublishText.confirmPrompt))
                .textContentType(nil)
                .accessibilityHint(Text(form.passwordIssue == .mismatch ? PublishText.passwordsDontMatch : ""))
            if form.passwordIssue == .mismatch {
                AnnouncedIssue(text: PublishText.passwordsDontMatch)
            }
        }
    }
}

/// The publish sheet's Share Link section (design §2, §3): after Album.
struct ShareLinkSection: View {
    let publish: PublishModel

    var body: some View {
        @Bindable var publish = publish
        Section(PublishText.shareLinkSection) {
            Toggle(PublishText.createShareLink, isOn: $publish.shareLink.isOn)
                .toggleStyle(.checkbox)
                .accessibilityHint(Text(hint))
                .id(ShareLinkSection.anchor)
            if publish.shareLink.isOn {
                // The permission gap, above the exposure text (design §3).
                if !publish.missing.shareLink.isEmpty {
                    AnnouncedIssue(text: PublishText.shareLinkNeeds(publish.missing.shareLink))
                }
                ShareLinkControls(form: $publish.shareLink, exposure: publish.shareLinkExposure)
            } else {
                Caption(text: PublishText.shareLinkOffCaption)
            }
        }
    }

    static let anchor = "shareLinkSection"

    private var hint: String {
        if !publish.missing.shareLink.isEmpty { return PublishText.shareLinkNeeds(publish.missing.shareLink) }
        return [PublishText.exposure(publish.shareLinkExposure), PublishText.linkWarning].joined(separator: " ")
    }
}

/// The results sheet's Share Link section (design §6.2, §6.5, §7): the
/// run's links and attempts, Copy Link, and Create Link….
struct ShareLinkResultsSection: View {
    let model: LibraryModel
    let run: PublishRun
    /// The attempt whose Copy Link reads Copied, for two seconds.
    @Binding var copied: UUID?

    private var publish: PublishModel { model.publish }

    var body: some View {
        Section(PublishText.shareLinkSection) {
            ForEach(run.shownLinkAttempts) { attempt in
                attemptRows(attempt)
            }
            if run.linkAttempts.isEmpty {
                // Not reached: a run with the option on records an attempt when it ends.
                Caption(text: PublishText.makingLink)
            }
            if publish.isMakingLink(run.id) {
                // In Create Link…'s place while its create is on its way (R16-6).
                HStack {
                    ProgressView().controlSize(.small)
                    Caption(text: PublishText.makingLink)
                }
                .accessibilityElement(children: .combine)
            } else if let offer = run.createLinkOffer {
                let refusal = publish.retryRefusal(run)
                HStack {
                    Button(PublishText.createLinkTitle(offer)) { publish.showLinkPage(for: run) }
                        .disabled(refusal != nil)
                        .accessibilityHint(Text(refusal.map(PublishText.retryRefusal) ?? ""))
                    if let refusal { Caption(text: PublishText.retryRefusal(refusal)) }
                }
            }
        }
    }

    @ViewBuilder private func attemptRows(_ attempt: ShareLinkAttempt) -> some View {
        switch attempt.outcome {
        case .made(let address):
            // The host only: never the address or its key (R9, design §6.2).
            LabeledContent(PublishText.linkTo(address.host)) {
                Button {
                    publish.copy(address)
                    copied = attempt.id
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        if copied == attempt.id { copied = nil }
                    }
                } label: {
                    if copied == attempt.id {
                        Label(PublishText.copied, systemImage: "checkmark")
                    } else {
                        Text(PublishText.copyLink)
                    }
                }
                .accessibilityHint(Text(PublishText.copyLinkHint))
            }
            if let kind = attempt.kind { Caption(text: PublishText.linkOpens(kind)) }
            if let gap = run.gap(of: attempt) { Caption(text: PublishText.linkGap(gap)) }
            if let local = PublishText.linkLocalOnly(address) { IssueText(text: local) }
            Caption(text: PublishText.linkKeptUntilQuit)
        case .notMade(let cause, let permission):
            IssueText(text: PublishText.linkNotMade)
            Text(PublishText.linkReason(cause, missingPermission: permission))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        case .mayExist:
            IssueText(text: PublishText.linkMayExist)
        case .stopped:
            IssueText(text: PublishText.linkNotMadeStopped)
        case .nothingFinished:
            IssueText(text: PublishText.linkNotMadeNothing)
        case .nothingFiled:
            IssueText(text: PublishText.linkNotMadeNotFiled)
        }
    }
}

/// Create Link…'s page of the results sheet (design §7): the same controls
/// as the publish sheet, Cancel and Create Link.
struct CreateLinkPage: View {
    let model: LibraryModel
    let run: PublishRun

    private var publish: PublishModel { model.publish }

    var body: some View {
        @Bindable var publish = publish
        let state = publish.linkPage?.state ?? .editing
        VStack(spacing: 0) {
            Text(PublishText.createLinkPageTitle)
                .font(.system(size: 13, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            Divider()
            Form {
                Section {
                    if let kind = run.newLinkRequest?.kind { Text(PublishText.createLinkCovers(kind)) }
                    ShareLinkControls(form: $publish.linkPageForm, exposure: exposure)
                }
                .disabled(state == .making)
            }
            .formStyle(.grouped)
            Divider()
            HStack(spacing: 12) {
                switch state {
                case .editing:
                    EmptyView()
                case .making:
                    ProgressView().controlSize(.small)
                    Caption(text: PublishText.makingLink)
                case .failed(let failure):
                    AnnouncedIssue(text: PublishText.linkPageFailure(failure))
                }
                Spacer()
                // Close while making: a sent create can't be called back (R16-6).
                Button(publish.linkPage?.dismissCloses == true ? PublishText.closeButton : String(localized: "Cancel"),
                       role: .cancel) { publish.closeLinkPage() }
                    .keyboardShortcut(.cancelAction)
                Button(PublishText.createLinkButton) { publish.createLink() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(state == .making || publish.linkPageForm.passwordIssue != nil)
                    .accessibilityHint(Text(PublishText.passwordHint(publish.linkPageForm.passwordIssue) ?? ""))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
    }

    private var exposure: ShareLinkExposure {
        if case .album(let name)? = run.newLinkRequest?.kind { return .existingAlbum(name: name) }
        return .runPhotos
    }
}
