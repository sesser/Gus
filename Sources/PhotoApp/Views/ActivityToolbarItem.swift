import AppKit
import PhotoCore
import PhotoUI
import SwiftUI

/// One job the Activity item shows.
struct ActivityJob: Identifiable {
    let id: String
    let title: String
    /// The title as the toolbar shows it: fitted by shortening its name in
    /// the middle (`Export to “Ex…ts”`); the popover shows `title`.
    var toolbarTitle: String?
    /// Under the title in the popover ("12 of 24").
    var detail: String?
    let progress: Double?
    /// Nil when the job cannot be stopped.
    let stop: (@MainActor () -> Void)?
    /// Stop shown dimmed (an ending publish waits for answers, design §9).
    var stopDisabled = false
    /// With no progress, the popover shows a small spinner (a publish
    /// checking or ending, review F15).
    var spinsWhenIndeterminate = false
}

/// The toolbar's Activity item (section 1 of docs/UI_REDESIGN.md, and
/// docs/features/activity-item-persistent): always in the toolbar. Idle it
/// shows a log symbol, with a badge while messages are unread; while a job
/// runs, the job's progress and label. Its popover has every job (Stop) and
/// the messages, which stay until cleared. Rendering previews and suggesting
/// keywords show only after they have run a few seconds.
struct ActivityToolbarItem: View {
    let model: LibraryModel

    /// The identifier SwiftUI's toolbar gives the item contains this.
    static let toolbarIdentifier = "activity"

    var body: some View {
        let jobs = Self.jobs(model)
        let badge = model.activity.badge(jobsRunning: !jobs.isEmpty)
        let unread = ActivityText.unread(badge)
        Button {
            model.setActivityPopoverShown(true, anchor: .item)
        } label: {
            HStack(spacing: 6) {
                if let job = jobs.first {
                    if let progress = job.progress {
                        ProgressView(value: progress).frame(width: 100)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                    Text(job.toolbarTitle ?? job.title).monospacedDigit().toolbarStatusText()
                } else {
                    ActivityRestLabel(badge: badge)
                }
            }
            .toolbarCapsuleInset()
        }
        .buttonStyle(.borderless)
        .help(unread ?? String(localized: "Activity"))
        // A name, and the unread count as its value. While a job runs the
        // label is the visible job text, as before.
        .accessibilityLabel(jobs.isEmpty ? Text("Activity") : Text(jobs[0].toolbarTitle ?? jobs[0].title))
        .accessibilityValue(unread ?? "")
        // The set is the popover closing (a click outside it, Escape).
        .activityPopover(model: model, anchor: .item)
    }

    /// Running jobs, the most important first.
    static func jobs(_ model: LibraryModel) -> [ActivityJob] {
        _ = model.activityTick
        var jobs: [ActivityJob] = []
        // A removal from the library that takes a moment: indeterminate, and
        // without Stop (library-ops design §6.3).
        if let removal = model.removalJob {
            jobs.append(ActivityJob(id: "removal", title: removal.title, detail: removal.detail, progress: nil, stop: nil))
        }
        // A Duplicate of many photos: the same, its copies being one
        // transaction (virtual-copies design §4.4).
        if let duplicate = model.duplicateJob {
            jobs.append(ActivityJob(id: "duplicate", title: duplicate.title, detail: duplicate.detail, progress: nil, stop: nil))
        }
        if let progress = model.folderImport.progress {
            // Add Folder “Trip” or Add 3 Folders; "Folder 1 of 3 · 12 of 412", no
            // plural on a second number (the strings cannot inflect it).
            let batch = model.folderImport.batch
            let title = batch.map { ActivityTitle.addFolders($0.count, name: $0.name) } ?? ActivityTitle.addFolder(nil)
            let toolbarTitle = batch.flatMap { $0.count == 1 ? $0.name : nil }.map { name in
                ToolbarMetrics.statusLine(name: name) { ActivityTitle.addFolder($0) }
            }
            let several = batch.flatMap { $0.count > 1 ? $0 : nil }
            let detail = switch progress.phase {
            case .scanning: String(localized: "Looking for photos…")
            case .importing, .finished:
                several.map {
                    String(localized: "Folder \($0.index) of \($0.count) · \(progress.filesProcessed) of \(progress.filesFound)",
                           comment: "Activity: a batch of folders, then photos imported of found")
                } ?? String(localized: "\(progress.filesProcessed) of \(progress.filesFound)",
                            comment: "Activity: photos imported of found")
            }
            jobs.append(ActivityJob(id: "import", title: title, toolbarTitle: toolbarTitle, detail: detail,
                                    progress: progress.phase == .scanning ? nil
                                        : Double(progress.filesProcessed) / Double(max(progress.filesFound, 1)),
                                    stop: { model.folderImport.cancel() }))
        }
        // A copy goes on when the import window closes (final review Q1).
        let copy = model.cardImport
        if let progress = copy.progress, let name = copy.sourceName {
            jobs.append(ActivityJob(id: "copy", title: CardImportModel.activityTitle(name: name),
                                    toolbarTitle: ToolbarMetrics.statusLine(name: name) {
                                        CardImportModel.activityTitle(name: $0)
                                    },
                                    detail: copy.progressDetail,
                                    progress: Double(progress.bytesDone) / Double(max(progress.bytesTotal, 1)),
                                    stop: { copy.cancelImport() }, stopDisabled: copy.isStopping))
        }
        if let progress = model.export.progress {
            let folder = model.export.destination.lastPathComponent
            jobs.append(ActivityJob(id: "export", title: ActivityTitle.exportTo(folder),
                                    toolbarTitle: ToolbarMetrics.statusLine(name: folder) { ActivityTitle.exportTo($0) },
                                    detail: model.export.progressDetail,
                                    progress: progress.done / Double(max(progress.total, 1)),
                                    stop: { model.export.cancel() }))
        }
        // A publish run (issue #28, design §9). A retry's check: a spinner,
        // Stop on (review D-2). Ending: a spinner, Stop dimmed until the run
        // has ended, whatever a photo reports meanwhile (review F2, D-1).
        if var progress = model.publish.progress {
            let name = model.publish.jobName
            let photoLibrary = model.publish.jobIsPhotoLibrary
            let ending = model.publish.isEnding
            if ending { progress.phase = .ending }
            // Making the share link: a spinner in place of the bar (issue #297, design §5).
            let indeterminate = ending || progress.phase == .checking || progress.phase == .linking
            // An Apple Photos run has a fixed title, no server name in it (issue #299, design §5).
            let title = photoLibrary ? PublishText.photoLibraryJobTitle : PublishText.jobTitle(name)
            let toolbarTitle = photoLibrary ? PublishText.photoLibraryJobTitle
                : ToolbarMetrics.statusLine(name: name) { PublishText.jobTitle($0) }
            jobs.append(ActivityJob(id: "publish", title: title, toolbarTitle: toolbarTitle,
                                    detail: PublishText.detail(progress, name: name, photoLibrary: photoLibrary),
                                    progress: indeterminate ? nil : Double(progress.done) / Double(max(progress.total, 1)),
                                    stop: { model.publish.cancel() }, stopDisabled: ending, spinsWhenIndeterminate: true))
        }
        // An HDR merge: its steps, weighted, and Stop (hdr-merge design §7.1).
        if let progress = model.merge.progress {
            let name = model.merge.jobName ?? ""
            jobs.append(ActivityJob(id: "merge", title: MergeText.jobTitle(name),
                                    toolbarTitle: ToolbarMetrics.statusLine(name: name) { MergeText.jobTitle($0) },
                                    detail: MergeText.detail(progress.phase), progress: progress.fraction,
                                    stop: { model.merge.cancel() }))
        }
        if let progress = model.batchAutoProgress {
            // Paste or a preset measuring color alignment shows under the command's own title.
            let title = model.batchAutoTitle
                ?? String(localized: "Measuring tone \(progress.done) of \(progress.total)",
                          comment: "Activity: batch Auto Tone")
            let detail: String? = model.batchAutoTitle == nil ? nil
                : String(localized: "\(progress.done) of \(progress.total)")
            jobs.append(ActivityJob(id: "auto", title: title, toolbarTitle: model.batchAutoToolbarTitle, detail: detail,
                                    progress: Double(progress.done) / Double(max(progress.total, 1)),
                                    stop: { model.batchAutoTask?.cancel() }))
        }
        // A paste or preset reading files for the lens frame question: the same
        // row as a measuring paste's, on a task of its own (lens-corrections DQ-5).
        if let read = model.lensReadProgress {
            jobs.append(ActivityJob(id: "lensread", title: read.title, toolbarTitle: read.toolbarTitle,
                                    detail: String(localized: "\(read.done) of \(read.total)"),
                                    progress: Double(read.done) / Double(max(read.total, 1)),
                                    stop: { model.lensQuestionTask?.cancel() }))
        }
        let now = Date()
        if let progress = model.folderImport.warming, let start = model.folderImport.warmingStarted,
           ActivityLog.shows(background: true, startedAt: start, now: now) {
            jobs.append(ActivityJob(id: "previews", title: String(localized: "Rendering previews \(progress.done) of \(progress.total)"),
                                    progress: Double(progress.done) / Double(max(progress.total, 1)), stop: nil))
        }
        if let progress = model.keywordSuggestions.progress, let start = model.keywordSuggestions.started,
           ActivityLog.shows(background: true, startedAt: start, now: now) {
            jobs.append(ActivityJob(id: "suggestions",
                                    title: String(localized: "Suggesting keywords \(progress.done) of \(progress.total)"),
                                    progress: Double(progress.done) / Double(max(progress.total, 1)), stop: nil))
        }
        return jobs
    }
}

extension View {
    /// The Activity popover, shown while the log's popover is open on `anchor`
    /// (design §8): the toolbar item's, and the one on the fallback spot in
    /// the content. At most one is bound to an open popover.
    func activityPopover(model: LibraryModel, anchor: ActivityLog.Anchor) -> some View {
        popover(isPresented: Binding(
            get: { model.activity.isPopoverShown && model.activity.anchor == anchor },
            set: { if !$0, model.activity.anchor == anchor { model.setActivityPopoverShown(false) } }),
                arrowEdge: .bottom) {
            ActivityPopover(model: model)
        }
    }
}

/// The item's resting label: a log symbol, and the unread badge in its top
/// trailing corner. The label always reserves the badge's room, so the badge
/// appearing moves nothing (design §2, §3).
struct ActivityRestLabel: View {
    let badge: ActivityLog.Badge

    var body: some View {
        Image(systemName: ActivityBadgeMetrics.symbol)
            .padding(.trailing, ActivityBadgeMetrics.reservedTrailing)
            .padding(.vertical, ActivityBadgeMetrics.reservedVertical)
            .overlay(alignment: .topTrailing) {
                ActivityBadgeView(badge: badge)
                    .accessibilityHidden(true)
            }
    }
}

/// Sizes of the badge (design §3). Monochrome, so no color is named here.
enum ActivityBadgeMetrics {
    /// A log; never the "i" in a circle (design §2).
    static let symbol = "list.bullet.rectangle"
    /// The count's capsule: as high as wide for one digit.
    static let size: CGFloat = 14
    /// The warning's triangle.
    static let triangleSize: CGFloat = 14
    /// Room the label keeps for the badge: beside the symbol, and above and below
    /// it (both, so the symbol stays centered on its neighbors').
    static let reservedTrailing: CGFloat = 10
    static let reservedVertical: CGFloat = 6
    /// The popover's message list scrolls above this height (design §6.3) and
    /// never takes more of the screen than `maxScreenFraction`.
    static let listMaxHeight: CGFloat = 360
    static let maxScreenFraction: CGFloat = 0.5
}

/// A capsule with the count, or a triangle with an exclamation mark for a
/// warning: different shapes, so no state depends on color (design §3).
struct ActivityBadgeView: View {
    let badge: ActivityLog.Badge

    var body: some View {
        switch badge {
        case .none:
            EmptyView()
        case .count(let count):
            Text(count.formatted())
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.background)
                .padding(.horizontal, 4)
                .frame(minWidth: ActivityBadgeMetrics.size, minHeight: ActivityBadgeMetrics.size)
                .background(.primary, in: Capsule())
        case .warning:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: ActivityBadgeMetrics.triangleSize))
                .foregroundStyle(.primary)
        }
    }
}

/// The item's help text and accessibility value (design §9): the unread count,
/// never a message's text, so nothing from a link-making run reaches them.
enum ActivityText {
    /// Nil with nothing unread (or while a job runs: the badge is none then).
    static func unread(_ badge: ActivityLog.Badge) -> String? {
        switch badge {
        case .none:
            nil
        case .count(let count):
            String(localized: "\(count) unread messages", comment: "Activity item: tooltip and accessibility value, with the number of unread messages")
        case .warning(let count):
            String(localized: "\(count) unread messages, including a warning",
                   comment: "Activity item: tooltip and accessibility value, when one of the unread messages is a warning")
        }
    }
}

struct ActivityPopover: View {
    let model: LibraryModel
    /// The message list's height at the popover's width, to size its scroll area.
    @State private var listHeight: CGFloat = 0

    var body: some View {
        let jobs = ActivityToolbarItem.jobs(model)
        let messages = model.activity.messages
        VStack(alignment: .leading, spacing: 10) {
            ForEach(jobs) { job in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(job.title).monospacedDigit()
                        Spacer()
                        if let stop = job.stop {
                            Button("Stop") { stop() }
                                .disabled(job.stopDisabled)
                        }
                    }
                    if let detail = job.detail {
                        Text(detail).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                    if let progress = job.progress {
                        ProgressView(value: progress)
                    } else if job.spinsWhenIndeterminate {
                        ProgressView().controlSize(.small)
                    }
                }
            }
            if !jobs.isEmpty, !messages.isEmpty {
                Divider()
            }
            if !messages.isEmpty {
                // Scrolls above a height cap; jobs above and Clear below stay put
                // (design §6.3). An AppKit scroll view: CLAUDE.md, "No SwiftUI
                // `ScrollView` under the toolbar" (docs/features/activity-item-persistent/status.md).
                AppKitScrollView {
                    ActivityMessageRows(model: model)
                        .onGeometryChange(for: CGFloat.self, of: \.size.height) { listHeight = $0 }
                }
                .frame(height: min(listHeight, Self.maxListHeight))
                Divider()
                HStack {
                    Spacer()
                    Button("Clear") { model.clearActivity() }
                        .help("Remove all messages")
                }
            }
            if jobs.isEmpty, messages.isEmpty {
                Text("Nothing is running.")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 320)
    }

    /// The smaller of the design's cap and a share of the screen's visible height.
    private static var maxListHeight: CGFloat {
        let screen = (NSApp.keyWindow?.screen ?? NSScreen.main)?.visibleFrame.height ?? .infinity
        return min(ActivityBadgeMetrics.listMaxHeight, screen * ActivityBadgeMetrics.maxScreenFraction)
    }
}

/// The messages, newest first: the action's undo name with the message as detail.
private struct ActivityMessageRows: View {
    let model: LibraryModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(model.activity.messages.reversed()) { message in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: message.isWarning ? "exclamationmark.triangle" : "info.circle")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        if let title = message.title {
                            Text(title).fontWeight(.semibold)
                        }
                        Text(message.text)
                            .foregroundStyle(message.title == nil ? .primary : .secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                        Text(message.date, style: .relative)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        // A publish run's results (issue #28, design §10.1): the
                        // popover closes, then the sheet opens. The message stays (R9).
                        if let id = message.actionID.flatMap(PublishText.runID(fromAction:)) {
                            Button(PublishText.showResults) {
                                model.setActivityPopoverShown(false)
                                model.publish.showResults(id)
                            }
                            // Dimmed while this run is retried (review D-11).
                            .disabled(model.otherModalIsUp || model.publish.isBeingRetried(id))
                        }
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: message.actionID == nil ? .combine : .contain)
            }
        }
    }
}
