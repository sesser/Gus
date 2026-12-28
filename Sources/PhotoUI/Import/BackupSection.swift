import AppKit
import PhotoCore
import SwiftUI

/// The options' Backup section (issue #97, design §2): off by default, then a
/// folder, one line when something is wrong with it, and captions.
struct BackupSection: View {
    @Bindable var model: CardImportModel

    var body: some View {
        Section("Backup") {
            Toggle("Also copy to a backup folder", isOn: $model.makesBackup)
                .toggleStyle(.checkbox)
            if model.makesBackup {
                LabeledContent("Folder") {
                    HStack {
                        let path = model.backupFolder?.path ?? String(localized: "None")
                        Text(path)
                            .lineLimit(1)
                            .truncationMode(.head)
                            .help(path)
                            .accessibilityLabel(Text("Backup folder"))
                            .accessibilityValue(Text(path))
                        Button("Choose Folder…") { model.chooseBackupFolder() }
                            .accessibilityLabel(Text("Choose backup folder"))
                    }
                }
                if let text = model.backupStatusText {
                    Label(text, systemImage: "exclamationmark.triangle")
                        .font(.system(size: 11))
                        .fixedSize(horizontal: false, vertical: true)
                        .help(model.backupFolder?.path ?? "")
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(BackupText.warning + ": " + text))
                }
                ForEach(model.backupCaptions, id: \.self) { Caption(text: $0) }
            }
        }
        // Unchecking it can't be read as cancelling a backup in progress.
        .disabled(model.isCopying)
    }
}

extension CardImportModel {
    var backupCaptions: [String] {
        guard !copiesOnly else {
            return [String(localized: "Each copy is checked and uses the same subfolders and file names. Sidecar files stay in the destination folder.")]
        }
        var captions = [String(localized: "Each copy is checked and uses the same subfolders and file names. Sidecar files stay in the destination folder, and the backup folder isn’t added to the library.")]
        if backupCoverage.libraryShots > 0 {
            captions.append(String(localized: "\(backupCoverage.libraryShots) photos already in the library are backed up too."))
        }
        if let elsewhere = elsewhereCaption { captions.append(elsewhere) }
        return captions
    }

    private var elsewhereCaption: String? {
        guard backupCoverage.elsewhereShots > 0 else { return nil }
        return String(localized: "\(backupCoverage.elsewhereShots) photos already in the library are stored outside the destination folder and aren’t backed up.")
    }

    /// Under "All N Photos Are Already in the Library", with a backup folder.
    var libraryPhotosDescription: String? {
        guard hasBackup, backupCoverage != BackupCoverage() else { return nil }
        guard backupCoverage.libraryShots > 0 else {
            return String(localized: "They are stored outside the destination folder, so they aren’t backed up. To back them up, choose a destination folder that contains them.")
        }
        return [String(localized: "Back them up to copy any that are missing from the backup folder."), elsewhereCaption]
            .compactMap { $0 }.joined(separator: " ")
    }

    /// The main button: Import N Photos, or Back Up N Photos.
    var importTitle: String {
        switch importAction {
        case .importPhotos(let count): String(localized: "Import \(count) Photos", comment: "Import window button")
        case .backUp(let count): String(localized: "Back Up \(count) Photos", comment: "Import window button: nothing new to import")
        }
    }
}

struct BackupProgressLabel: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content.accessibilityLabel(Text("Copying to the destination and backup folders"))
        } else {
            content
        }
    }
}

/// A refusal, the same-disk question, and the summary sheet.
struct BackupAlerts: ViewModifier {
    @Bindable var model: CardImportModel

    func body(content: Content) -> some View {
        content
            .alert(title, isPresented: Binding(get: { isRefusal }, set: { if !$0 { model.dismissBackupAlert() } }),
                   presenting: model.backupAlert) { _ in
                Button("Choose Folder…") { model.chooseBackupFolder() }
                    .keyboardShortcut(.defaultAction)
                Button("Cancel", role: .cancel) {}
            } message: { alert in
                Text(Self.message(alert))
            }
            // Told apart by the Import they are about, not by their words: two
            // may read the same. One that came while the window was closed is
            // asked when it opens.
            .onChange(of: model.diskQuestion, initial: true) { _, question in
                if let question, case .sharesDisk(let sharing, let source, let onlyBacksUp)? = model.backupAlert {
                    Task { await ask(question, sharing, source: source, onlyBacksUp: onlyBacksUp) }
                }
            }
            .sheet(isPresented: $model.showsImportSummary) {
                if let summary = model.importSummary {
                    ImportSummarySheet(summary: summary) { model.showsImportSummary = false }
                }
            }
    }

    /// An AppKit alert: SwiftUI's makes its first button the default one
    /// whatever its shortcut, and here none may be, so that the Return that
    /// started the import can't answer it (design §4).
    private func ask(_ question: BackupStart.ID, _ sharing: BackupDiskSharing, source: String, onlyBacksUp: Bool) async {
        let alert = NSAlert()
        alert.messageText = BackupText.title(sharing, source: source)
        alert.informativeText = BackupText.message(sharing)
        alert.addButton(withTitle: String(localized: "Choose Folder…")).keyEquivalent = ""
        alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1B}"
        alert.addButton(withTitle: onlyBacksUp ? String(localized: "Back Up Anyway") : String(localized: "Import Anyway")).keyEquivalent = ""
        let answer = await WindowModal.run(alert, in: model.window)
        model.answerDiskQuestion(question, importsAnyway: answer == .alertThirdButtonReturn)
        if answer == .alertFirstButtonReturn { model.chooseBackupFolder() }
    }

    private var isRefusal: Bool {
        if case .refused? = model.backupAlert { true } else { false }
    }

    private var title: String {
        switch model.backupAlert {
        case .refused(let problem, let folder, _): BackupText.title(problem, folder: folder)
        case .sharesDisk(let sharing, let source, _): BackupText.title(sharing, source: source)
        case nil: ""
        }
    }

    static func message(_ alert: BackupAlert) -> String {
        switch alert {
        case .refused(let problem, let folder, let source):
            [BackupText.message(problem, source: source), folder?.path].compactMap { $0 }.joined(separator: "\n\n")
        case .sharesDisk(let sharing, _, _):
            BackupText.message(sharing)
        }
    }
}
