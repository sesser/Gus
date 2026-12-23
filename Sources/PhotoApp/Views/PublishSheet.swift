import AppKit
import PhotoCore
import PhotoUI
import SwiftUI

/// File ▸ Publish… (issue #28, design §3): a sheet on the library window built
/// like Export, with two pages of its own (File Settings, the folder map).
/// The run starts after the sheet closes, with progress in Activity.
struct PublishSheet: View {
    let model: LibraryModel

    private var publish: PublishModel { model.publish }

    var body: some View {
        @Bindable var publish = publish
        Group {
            switch publish.page {
            case .main: PublishMainPage(model: model)
            case .settings: PublishSettingsPage(model: model)
            case .folderMap: PublishFolderMapPage(model: model)
            }
        }
        .frame(width: PublishSheetMetrics.width)
        .frame(minHeight: 480, idealHeight: 640)
        .presentationSizing(.fitted)
        // Skip or New Copy (design §8): Skip is the default; Cancel returns to the sheet.
        .alert(questionTitle,
               isPresented: Binding(get: { publish.question != nil }, set: { if !$0 { publish.question = nil } }),
               presenting: publish.question) { _ in
            Button(PublishText.skip) { publish.answer(skip: true) }
                .keyboardShortcut(.defaultAction)
            Button(PublishText.newCopy) { publish.answer(skip: false) }
            Button("Cancel", role: .cancel) { publish.question = nil }
        } message: { question in
            Text(question.isPhotoLibrary
                 ? PublishText.photoLibraryQuestionMessage(published: question.published, total: question.total)
                 : PublishText.questionMessage(published: question.published, total: question.total))
        }
        // A Photos setting changed in System Settings shows on coming back
        // (issue #299, design §3.3).
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            publish.applicationBecameActive()
        }
    }

    /// The question's title for its destination (design §8; Apple Photos' §4).
    private var questionTitle: String {
        guard let question = publish.question else { return "" }
        if let service = question.service {
            return PublishText.questionTitle(question.published, server: service.name)
        }
        return PublishText.photoLibraryQuestionTitle(question.published)
    }
}

// MARK: - The main page (design §3.1 to §3.8)

private struct PublishMainPage: View {
    let model: LibraryModel

    private var publish: PublishModel { model.publish }

    var body: some View {
        VStack(spacing: 0) {
            PublishHeader(model: model)
                .padding(.horizontal, PublishSheetMetrics.padding)
                .padding(.vertical, 14)
            Divider()
            if publish.isLoading, publish.service == nil {
                // The servers are being read: nothing chosen yet (review F9).
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // No empty state: Apple Photos is always a destination
                // (issue #299, design §3.1), and Add Server… is in the pop-up.
                // Nothing in the form changes while Publish is being
                // confirmed, or before the saved choices are in it (issue
                // #401, code review C14); Cancel stays on (review F1).
                PublishForm(model: model)
                    .disabled(publish.formIsOff)
            }
            Divider()
            buttons
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
        }
    }

    /// Publish's hint: Apple Photos' access when it dims it (design review
    /// F4), what dims it in the Share Link section, else the start issue.
    private var publishHint: String {
        if publish.photoLibraryChosen, let issue = PublishText.photoLibraryAccessIssue(publish.photoAccess) {
            return issue
        }
        if publish.shareLink.isOn, !publish.missing.shareLink.isEmpty {
            return PublishText.shareLinkNeeds(publish.missing.shareLink)
        }
        // The folder map couldn't be read (issue #401, design review D12).
        if publish.stacking, let line = savedSettingsUnreadLine { return line }
        return PublishText.passwordHint(publish.shareLink.passwordIssue) ?? publish.startIssue ?? ""
    }

    private var savedSettingsUnreadLine: String? {
        guard publish.savedSettingsUnread, let service = publish.service else { return nil }
        return PublishText.savedSettingsUnread(server: service.name)
    }

    private var buttons: some View {
        HStack(spacing: 12) {
            if publish.isConfirming {
                ProgressView().controlSize(.small)
                Text(publish.isWaitingForPermission ? PublishText.waitingForPermission : String(localized: "Checking…"))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            } else if let issue = publish.startIssue {
                AnnouncedIssue(text: issue)
            }
            Spacer()
            Button("Cancel", role: .cancel) { model.showsPublishSheet = false }
                .keyboardShortcut(.cancelAction)
            Button(PublishText.title(publish.versionIDs.count)) {
                // What is shown is taken here, not when the task gets its turn.
                guard let pressed = publish.press() else { return }
                Task { await publish.confirm(pressed) }
            }
            .keyboardShortcut(.defaultAction)
            .disabled(!publish.canPublish)
            .accessibilityHint(Text(publishHint))
        }
    }
}

/// The first photo, how many are published, from where, and what is known
/// before anything runs (design §3.2).
private struct PublishHeader: View {
    let model: LibraryModel

    var body: some View {
        let publish = model.publish
        HStack(spacing: PublishSheetMetrics.thumbnailGap) {
            Group {
                if let image = publish.editor.previewImage {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                } else {
                    Color(nsColor: Palette.cell)
                }
            }
            .frame(width: PublishSheetMetrics.thumbnail, height: PublishSheetMetrics.thumbnail)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                // Where the photos go (design review F1): fitted, one line.
                Text(PublishHeaderTitle.text(for: publish))
                    .font(Font(PublishHeaderTitle.font))
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                if publish.offlinePhotos > 0 { InfoLine(text: PublishText.offlineLine(publish.offlinePhotos)) }
                if publish.hdrPhotos > 0 { InfoLine(text: PublishText.hdrLine(publish.hdrPhotos)) }
            }
            Spacer()
        }
    }

    private var subtitle: String {
        let source = String(localized: "From \(model.publish.sourceName)", comment: "Export and Merge to HDR sheets: the sidebar source")
        let skipped = model.publish.skippedVideos
        guard skipped > 0 else { return source }
        return [source, String(localized: "\(skipped) videos are skipped", comment: "Export sheet: videos are not exported")]
            .joined(separator: " · ")
    }
}

/// The publish sheet's fixed width and the header's measures, which decide
/// how much of a server's name fits in the title.
enum PublishSheetMetrics {
    static let width: CGFloat = 560
    /// The header's side padding.
    static let padding: CGFloat = 20
    static let thumbnail: CGFloat = 44
    static let thumbnailGap: CGFloat = 12
    /// The header title's line: the sheet less its padding, the thumbnail
    /// and its gap (464 pt).
    static var titleWidth: CGFloat { width - 2 * padding - thumbnail - thumbnailGap }
}

/// The header's title (design review F1): **Publish ‹n› Photos to Apple
/// Photos**, or **to “‹server›”** with the name shortened in the middle to fit
/// one line, words and count whole (`MiddleTruncation`); the plain **Publish
/// ‹n› Photos** while no destination is chosen. The Publish button keeps the
/// plain form.
@MainActor
enum PublishHeaderTitle {
    /// The title's 13 pt semibold system font, also what it is measured in.
    static var font: NSFont { NSFont.systemFont(ofSize: 13, weight: .semibold) }

    static func text(for publish: PublishModel) -> String {
        let count = publish.versionIDs.count
        if publish.photoLibraryChosen { return PublishText.titleToApplePhotos(count) }
        guard let name = publish.service?.name else { return PublishText.title(count) }
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        return MiddleTruncation.fit(name, maxWidth: Double(PublishSheetMetrics.titleWidth),
                                    line: { PublishText.titleToServer(count, server: $0) }) {
            Double(ceil(($0 as NSString).size(withAttributes: attributes).width))
        }
    }
}

/// An `info.circle` line, 11 pt secondary.
struct InfoLine: View {
    let text: String

    var body: some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "info.circle")
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
    }
}

/// An issue under the control it concerns (design §13, review F13): an icon
/// and text, announced when it appears and when its words change. The one
/// way the sheet shows an issue, so none is left unannounced; the control it
/// concerns takes the same text as its hint.
struct AnnouncedIssue: View {
    let text: String

    var body: some View {
        IssueText(text: text)
            .onAppear { AccessibilityText.announce(text, priority: .medium) }
            .onChange(of: text) { _, new in AccessibilityText.announce(new, priority: .medium) }
    }
}

private struct PublishForm: View {
    let model: LibraryModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var publish: PublishModel { model.publish }

    var body: some View {
        @Bindable var publish = publish
        ScrollViewReader { proxy in
            Form {
                serverSection
                // Immich's own concepts: hidden for Apple Photos, their values
                // kept for the server (issue #299, design §3.2).
                if !publish.photoLibraryChosen {
                    albumSection
                    // Who can see it, after how it is filed (issue #297, design §2.1).
                    ShareLinkSection(publish: publish)
                    stackingSection
                }
                filesSection
            }
            .formStyle(.grouped)
            // The new rows are scrolled into view as the option turns on (design §2.1).
            .onChange(of: publish.shareLink.isOn) { _, isOn in
                guard isOn else { return }
                withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo(ShareLinkSection.anchor, anchor: .top) }
            }
        }
    }

    // MARK: Destination (design §3.3; Apple Photos' design §3.1)

    private var destinationTitle: String {
        if publish.photoLibraryChosen { return PublishText.applePhotos }
        return publish.service?.name ?? String(localized: "None")
    }

    private var serverSection: some View {
        Section(PublishText.destination) {
            LabeledContent(PublishText.destination) {
                Menu(destinationTitle) {
                    Picker(PublishText.destination, selection: Binding(get: { publish.destinationChoice },
                                                                       set: { choice in
                        switch choice {
                        case .photoLibrary?:
                            Task { await publish.choosePhotoLibrary() }
                        case .server(let id)?:
                            guard let service = publish.servers.first(where: { $0.id == id }) else { return }
                            Task { await publish.choose(service) }
                        case nil:
                            break
                        }
                    })) {
                        // Apple Photos first: always there, nothing to check (design §3.1).
                        if publish.photoLibrary != nil {
                            Text(PublishText.applePhotos).tag(PublishModel.DestinationChoice.photoLibrary as PublishModel.DestinationChoice?)
                            if !publish.servers.isEmpty { Divider() }
                        }
                        ForEach(publish.servers) { service in
                            Text(service.name).tag(service.id.map { PublishModel.DestinationChoice.server($0) })
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    Divider()
                    Button("Add Server…") { publish.showServerSheet(editing: false) }
                    if let service = publish.service {
                        Button(String(localized: "Edit “\(service.name)”…", comment: "Publish sheet: server menu")) {
                            publish.showServerSheet(editing: true)
                        }
                    }
                }
                .fixedSize()
                .accessibilityHint(Text(serverHint))
            }
            // The chosen server was removed in the import window (review D-13).
            if publish.chosenServerRemoved {
                AnnouncedIssue(text: PublishText.chosenServerRemoved)
            }
            if publish.photoLibraryChosen {
                PhotoLibraryDestinationRows(publish: publish)
            }
            if let service = publish.service {
                Caption(text: service.address)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(service.address)
                if service.serverAddress?.scheme == .http {
                    IssueText(text: PublishText.notEncrypted)
                }
            }
            // A Publish given up after the address or certificate changed (review D-15).
            if publish.connectionChangedLine {
                AnnouncedIssue(text: PublishText.connectionChanged)
            }
            // The form's choices aren't the saved ones, and the folder map is
            // unknown (issue #401, design review D12).
            if publish.savedSettingsUnread, let service = publish.service {
                VStack(alignment: .leading, spacing: 6) {
                    AnnouncedIssue(text: PublishText.savedSettingsUnread(server: service.name))
                    Button("Try Again") { Task { await publish.readSavedSettingsAgain() } }
                }
            }
            checkState
            if !publish.missing.server.isEmpty {
                AnnouncedIssue(text: PublishText.cantPublish(publish.missing.server))
            }
            if !publish.missing.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Caption(text: PublishText.fixPermissions)
                    HStack {
                        Button("Check Again") { publish.runCheck() }
                        Button("Edit Server…") { publish.showServerSheet(editing: true) }
                    }
                }
            }
        }
    }

    /// The Server section's issue: a removal, a Publish given up (D-15), a
    /// failed check, else a missing permission.
    private var serverHint: String {
        if publish.chosenServerRemoved { return PublishText.chosenServerRemoved }
        if publish.photoLibraryChosen { return PublishText.photoLibraryAccessIssue(publish.photoAccess) ?? "" }
        if publish.connectionChangedLine { return PublishText.connectionChanged }
        if publish.savedSettingsUnread, let service = publish.service {
            return PublishText.savedSettingsUnread(server: service.name)
        }
        if case .failed(let result) = publish.check { return PublishText.checkTitle(result, service: publish.service) }
        return publish.missing.server.isEmpty ? "" : PublishText.cantPublish(publish.missing.server)
    }

    @ViewBuilder private var checkState: some View {
        switch publish.check {
        case .idle, .passed:
            EmptyView()
        case .checking:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Caption(text: PublishText.checking(publish.service?.name ?? ""))
            }
        case .failed(let result):
            let text = ServerText.result(result, host: publish.service?.serverAddress?.host ?? "",
                                         name: publish.service?.name ?? "", purpose: .publishing)
            VStack(alignment: .leading, spacing: 6) {
                // Titles and details from `PublishText.checkTitle` and
                // `checkDetail`, which the debug script prints too (QA Q4).
                if case .keychain = result {
                    Label(PublishText.checkTitle(result, service: publish.service), systemImage: "exclamationmark.triangle")
                        .font(.system(size: 13, weight: .semibold))
                    Caption(text: PublishText.checkDetail(result, service: publish.service))
                } else if case .untrustedCertificate = result {
                    // Review D-3: the Server sheet shows this on its certificate page.
                    Label(PublishText.checkTitle(result, service: publish.service), systemImage: "exclamationmark.triangle")
                        .font(.system(size: 13, weight: .semibold))
                    Text(PublishText.checkDetail(result, service: publish.service))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                } else if text != nil {
                    Label(PublishText.checkTitle(result, service: publish.service), systemImage: "exclamationmark.triangle")
                        .font(.system(size: 13, weight: .semibold))
                    Text(PublishText.checkDetail(result, service: publish.service))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Button("Try Again") { publish.runCheck() }
                    switch result {
                    case .certificateChanged, .untrustedCertificate:
                        Button("Review Certificate…") { publish.showServerSheet(editing: true, reviewingCertificate: true) }
                    default:
                        Button("Edit Server…") { publish.showServerSheet(editing: true) }
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .onAppear { announceCheck(result) }
            .onChange(of: result) { _, new in announceCheck(new) }
        }
    }

    private func announceCheck(_ result: ConnectionCheckResult) {
        AccessibilityText.announce(PublishText.checkTitle(result, service: publish.service), priority: .medium)
    }

    // MARK: Album (design §3.4)

    private var albumSection: some View {
        Section("Album") {
            LabeledContent("Album") {
                albumMenu
            }
            if publish.isNewAlbum {
                TextField("Name", text: Bindable(publish).newAlbumName)
                if let existing = publish.newAlbumNameTaken {
                    VStack(alignment: .leading, spacing: 4) {
                        InfoLine(text: PublishText.albumNameTaken)
                        Button(PublishText.useExistingAlbum) { publish.album = .existing(id: existing.id, name: existing.name) }
                    }
                }
            }
            if let issue = albumIssue {
                VStack(alignment: .leading, spacing: 4) {
                    AnnouncedIssue(text: issue)
                    if case .failed = publish.albumsState, publish.missing.album.isEmpty {
                        Button("Try Again") { publish.loadAlbums() }
                    }
                }
            }
            Picker("Show in", selection: Bindable(publish).visibility) {
                Text("Timeline").tag(PublishVisibility.timeline)
                Text("Archive").tag(PublishVisibility.archive)
            }
            .pickerStyle(.segmented)
            .accessibilityHint(Text(archiveCaption ?? ""))
            if let archiveCaption {
                if publish.stacking {
                    AnnouncedIssue(text: archiveCaption)
                } else {
                    Caption(text: archiveCaption)
                }
            }
        }
    }

    /// The Album section's one issue (design §3.4, §5): a missing permission,
    /// else the list failing, else the remembered album gone.
    private var albumIssue: String? {
        if !publish.missing.album.isEmpty { return PublishText.albumNeeds(publish.missing.album) }
        if case .failed(let reason) = publish.albumsState { return PublishText.albumsFailed(reason) }
        if publish.rememberedAlbumGone { return PublishText.albumGone(publish.album.name ?? "") }
        return nil
    }

    private var archiveCaption: String? {
        guard publish.visibility == .archive else { return nil }
        return publish.stacking ? PublishText.archiveStacked : PublishText.archivePlain
    }

    private var albumTitle: String {
        if !(publish.serverInfo.map { PublishPermissions.canListAlbums($0.permissions) } ?? true), publish.album == .none {
            return String(localized: "None")
        }
        if publish.albumsState == .loading { return PublishText.loadingAlbums }
        if publish.rememberedAlbumGone { return PublishText.chooseAlbum }
        switch publish.album {
        case .none: return String(localized: "None")
        case .new: return PublishText.newAlbumItem
        case .existing(_, let name): return name
        }
    }

    /// None, New Album… and the account's albums as one inline picker, so
    /// the current choice is ticked (design §3.4, review F12). Only once the
    /// check has passed and the key lacks album.read are New Album… dimmed
    /// and the reason shown; the pop-up is dimmed until the check passes.
    private var albumMenu: some View {
        let info = publish.serverInfo
        let lacksRead = info.map { !PublishPermissions.canListAlbums($0.permissions) } ?? false
        let selection = Binding<PublishAlbumChoice>(
            get: { if case .new = publish.album { .new(name: "") } else { publish.album } },
            set: { choice in
                if case .new = choice { publish.album = .new(name: publish.newAlbumName) } else { publish.album = choice }
            })
        return Menu(albumTitle) {
            Picker("Album", selection: selection) {
                Text("None").tag(PublishAlbumChoice.none)
                Text(PublishText.newAlbumItem).tag(PublishAlbumChoice.new(name: ""))
                    .disabled(lacksRead)
                if !lacksRead, !publish.albums.isEmpty {
                    Divider()
                    ForEach(publish.albums) { album in
                        Text(ServerText.album(album)).tag(PublishAlbumChoice.existing(id: album.id, name: album.name))
                    }
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            if lacksRead {
                Text(PublishText.albumsNeedRead)
            }
        }
        .fixedSize()
        .disabled(info == nil || publish.albumsState == .loading)
        .accessibilityHint(Text(albumIssue ?? ""))
    }

    // MARK: Stacking (design §3.5)

    private var stackingSection: some View {
        Section("Stacking") {
            Toggle("Stack with original", isOn: Bindable(publish).stacking)
                .toggleStyle(.checkbox)
                .accessibilityHint(Text(publish.missing.stacking.isEmpty ? "" : PublishText.stackingNeeds(publish.missing.stacking)))
            Caption(text: PublishText.stackingCaption)
            if publish.stacking {
                // The folder map is the chosen server's: none without one (review D-13).
                if publish.service != nil {
                    LabeledContent("Folder map") {
                        HStack {
                            // No count while the map isn't known (review D12).
                            if publish.folderMapIsLoaded {
                                Text(PublishText.folderCount(publish.folderMap.count)).foregroundStyle(.secondary)
                            }
                            Button("Edit Folder Map…") { publish.showFolderMapPage() }
                                .disabled(!publish.canEditFolderMap)
                        }
                    }
                    if publish.folderMapIsLoaded, publish.folderMap.isEmpty, publish.noneLinked {
                        InfoLine(text: PublishText.noOriginalYet)
                    }
                    if publish.savedSettingsUnread { InfoLine(text: PublishText.publishWithoutStacking) }
                }
                if !publish.missing.stacking.isEmpty {
                    AnnouncedIssue(text: PublishText.stackingNeeds(publish.missing.stacking))
                }
                Button("Check Originals") { publish.checkOriginals() }
                    .disabled(!publish.canCheckOriginals)
                    .accessibilityHint(Text(originalsIssue ?? ""))
                OriginalsCheckView(publish: publish)
            }
        }
    }

    /// Check Originals' issue: the check stopped (design §7).
    private var originalsIssue: String? {
        if case .failed(let reason) = publish.originals { return PublishText.checkStopped(reason) }
        return nil
    }

    // MARK: Files (design §3.6)

    private var filesSection: some View {
        Section("Files") {
            ExportPresetRow(presets: publish.presets, selectedID: publish.presetID, modified: publish.modifiedPreset,
                            apply: { publish.applyPreset(id: $0) }, save: { publish.savePreset(named: $0) },
                            update: { if let preset = publish.modifiedPreset { publish.savePreset(named: preset.name) } },
                            delete: { publish.deleteSelectedPreset() })
            LabeledContent("Settings") {
                HStack(alignment: .firstTextBaseline) {
                    Text(PublishText.settingsSummary(publish.editor.settings))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Edit Settings…") { publish.showSettingsPage() }
                        .accessibilityHint(Text(publish.settingsIssue ?? ""))
                }
            }
            if let issue = publish.settingsIssue { AnnouncedIssue(text: issue) }
            // Include HDR came with a preset: it applies to Export only (issue #286, design §8).
            if let line = PublishText.hdrSettingLine(publish.editor.settings) { InfoLine(text: line) }
            TextField("Description", text: Bindable(publish).description, prompt: Text(PublishText.descriptionPrompt),
                      axis: .vertical)
                .lineLimit(2...4)
                .disabled(!publish.descriptionIsSent)
            if !publish.descriptionIsSent {
                Caption(text: PublishText.descriptionNotSent(publish.editor.settings.metadata))
            }
            Caption(text: publish.photoLibraryChosen
                    ? PublishText.photoLibraryFilesCaption(publish.editor.settings.metadata)
                    : PublishText.filesCaption(publish.editor.settings.metadata))
        }
    }
}

/// Check Originals' state under its button (design §7).
private struct OriginalsCheckView: View {
    let publish: PublishModel

    var body: some View {
        switch publish.originals {
        case .notRun:
            EmptyView()
        case .running(let done, let total):
            HStack {
                ProgressView(value: Double(done), total: Double(max(total, 1)))
                Text(PublishText.originalsProgress(done, total)).font(.system(size: 11)).monospacedDigit()
                    .accessibilityAddTraits(.updatesFrequently)
                Button("Stop") { publish.stopOriginalsCheck() }
            }
        case .failed(let reason):
            AnnouncedIssue(text: PublishText.checkStopped(reason))
        case .result(let result):
            VStack(alignment: .leading, spacing: 4) {
                Label(PublishText.originalsSummary(found: result.found, of: result.checked),
                      systemImage: result.found == result.checked ? "checkmark.circle" : "exclamationmark.triangle")
                ForEach(result.groups, id: \.group) { entry in
                    ReasonGroup(group: entry.group, photos: entry.photos, opensAtFirst: result.groups.count == 1)
                }
                if result.offline > 0 { Caption(text: PublishText.originalsOffline(result.offline)) }
                Caption(text: PublishText.unstackedNote)
            }
        }
    }
}

// MARK: - File Settings (design §3.6)

private struct PublishSettingsPage: View {
    let model: LibraryModel

    var body: some View {
        let publish = model.publish
        VStack(spacing: 0) {
            Text("File Settings")
                .font(.system(size: 13, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            Divider()
            Form {
                // The missing watermark the main page reports shows here too.
                // A file just picked that isn't a PNG says so first (review F27).
                // No Include HDR: publishing is SDR (issue #286, design §8).
                ExportSettingsSections(editor: publish.editor, offersHDR: false,
                                       watermarkIssue: publish.editor.watermarkIssue ?? publish.settingsIssue)
            }
            .formStyle(.grouped)
            Divider()
            HStack(spacing: 12) {
                Spacer()
                Button("Cancel", role: .cancel) { publish.closeSettingsPage(keeping: false) }
                    .keyboardShortcut(.cancelAction)
                Button("Done") { publish.closeSettingsPage(keeping: true) }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
    }
}

// MARK: - The folder map (design §6)

private struct PublishFolderMapPage: View {
    let model: LibraryModel
    @FocusState private var focusedField: UUID?

    private var publish: PublishModel { model.publish }

    var body: some View {
        @Bindable var publish = publish
        VStack(spacing: 0) {
            Text(PublishText.folderMapTitle(publish.service?.name ?? ""))
                .font(.system(size: 13, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            Divider()
            Form {
                Section {
                    Caption(text: PublishText.folderMapExplanation)
                }
                ForEach($publish.editingMap) { $mapping in
                    Section {
                        let shown = publish.displayPath(mapping)
                        LabeledContent("On this Mac") {
                            HStack {
                                Text(shown.connected ? shown.path : "\(shown.path) \(PublishText.notConnected)")
                                    .lineLimit(1)
                                    .truncationMode(.head)
                                    .help(shown.path)
                                Button("Choose…") { publish.chooseFolder(replacing: mapping.id, in: NSApp.keyWindow) }
                            }
                        }
                        let issues = PublishFolderMapping.issues(of: mapping, in: publish.editingMap)
                        let issueText = [issues.contains(.emptyServerPath) ? PublishText.enterServerPath : nil,
                                         issues.contains(.duplicateFolder) ? PublishText.folderAlreadyMapped : nil]
                            .compactMap { $0 }
                        // As typed: the trailing slash is dropped on Done and
                        // in matching, never while typing (review F6).
                        TextField("On the server", text: $mapping.serverPath,
                                  prompt: Text(verbatim: "/mnt/media/photos"))
                            .focused($focusedField, equals: mapping.id)
                            .accessibilityHint(Text(issueText.joined(separator: " ")))
                            // Add Folder… leaves the new section's server field
                            // focused (design §6, review F17), once it is in the window.
                            .onAppear {
                                guard publish.focusedMapping == mapping.id else { return }
                                publish.focusedMapping = nil
                                DispatchQueue.main.async { focusedField = mapping.id }
                            }
                        ForEach(issueText, id: \.self) { AnnouncedIssue(text: $0) }
                        if !mapping.serverPath.isEmpty, !mapping.serverPath.hasPrefix("/") {
                            Caption(text: PublishText.pathsStartWithSlash)
                        }
                        if let example = publish.example(for: mapping) {
                            Text(PublishText.lookedFor(example.name, at: example.path))
                                .font(.system(size: 11))
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Caption(text: PublishText.noSelectedPhotoHere)
                        }
                        HStack {
                            Spacer()
                            Button("Remove Folder") { publish.editingMap.removeAll { $0.id == mapping.id } }
                        }
                    }
                }
                Section {
                    Button("Add Folder…") { publish.chooseFolder(in: NSApp.keyWindow) }
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack(spacing: 12) {
                Spacer()
                Button("Cancel", role: .cancel) { publish.closeFolderMapPage(saving: false) }
                    .keyboardShortcut(.cancelAction)
                Button("Done") { publish.closeFolderMapPage(saving: true) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!publish.folderMapCanSave)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
    }
}

/// One reason's photos, closed unless it is the only reason (design §7): at
/// most ten, then "And ‹n› more.".
private struct ReasonGroup: View {
    let group: NoOriginalReason.Group
    let photos: [(name: String, reason: NoOriginalReason)]
    @State private var isExpanded: Bool

    init(group: NoOriginalReason.Group, photos: [(name: String, reason: NoOriginalReason)], opensAtFirst: Bool) {
        self.group = group
        self.photos = photos
        _isExpanded = State(initialValue: opensAtFirst)
    }

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            // One leading edge whatever the lines' lengths (design §7, review F26).
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(photos.prefix(10).enumerated()), id: \.offset) { _, photo in
                    Text("\(photo.name): \(PublishText.reason(photo.reason))")
                        .font(.system(size: 11))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if photos.count > 10 {
                    Text(PublishText.andMore(photos.count - 10)).font(.system(size: 11))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Text("\(photos.count): \(PublishText.groupTitle(group))")
        }
    }
}
