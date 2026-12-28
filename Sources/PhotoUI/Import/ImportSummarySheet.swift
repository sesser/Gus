import PhotoCore
import SwiftUI

/// The end of an import with a backup folder (issue #97, design §9): what is
/// backed up, what isn't and why, and whether the card can be erased.
struct ImportSummarySheet: View {
    let summary: BackupSummary
    let close: () -> Void
    private enum Focus { case list, done }
    @FocusState private var focus: Focus?

    private var report: BackupReport { summary.report }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: BackupText.symbol(summary.symbol))
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(BackupText.headline(summary))
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    if let cause = summary.cause {
                        Text(BackupText.cause(cause)).foregroundStyle(.secondary)
                    }
                }
            }
            lines(summary.verdicts.map { BackupText.verdict($0, source: summary.sourceName) })
            lines(summary.details.map { BackupText.detail($0, source: summary.sourceName) })
            if !report.isComplete {
                List {
                    section(String(localized: "Not backed up", comment: "Import summary: list heading"), report.notBackedUp)
                    section(String(localized: "Not copied to the destination", comment: "Import summary: list heading"), report.notCopied)
                }
                .listStyle(.bordered)
                .frame(height: 180)
                .focused($focus, equals: .list)
            }
            if summary.isCard {
                Text("Files the import doesn’t list, such as camera settings, are not copied.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Done", action: close)
                    .keyboardShortcut(.defaultAction)
                    .focused($focus, equals: .done)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onExitCommand(perform: close)
        .onAppear {
            focus = report.isComplete ? .done : .list
            // The library's Activity may just have said it.
            let headline = BackupText.headline(summary)
            if AccessibilityText.lastAnnouncement?.hasPrefix(headline) != true {
                AccessibilityText.announce(headline, priority: .medium)
            }
        }
    }

    @ViewBuilder private func lines(_ lines: [String]) -> some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(lines, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
            }
        }
    }

    @ViewBuilder private func section(_ title: String, _ rows: [BackupReport.Row]) -> some View {
        if !rows.isEmpty {
            Section(title) {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(summary.path(of: row.url))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(row.url.path)
                        Text(BackupText.reason(row.reason))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(row.url.lastPathComponent))
                    .accessibilityValue(Text(BackupText.reason(row.reason)))
                }
            }
        }
    }
}
