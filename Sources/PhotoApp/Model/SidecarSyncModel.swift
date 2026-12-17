import Foundation
import Observation
import os
import PhotoCore

/// XMP sidecars for the library window (issue #404, L6): whether they are
/// written, the background runs that write them after changes, the check for
/// files other apps changed, and settling those changes.
///
/// The catalog is the source of truth; originals are never written, and a
/// sidecar another app changed is never written over (`SidecarSync`, which
/// does the files). This model decides when: a run starts shortly after a
/// change (`LibraryModel.persist` asks after every write), and a removal from
/// the library pauses runs while it writes (`pause`, `resume`).
@MainActor
@Observable
final class SidecarSyncModel {
    @ObservationIgnored weak var library: LibraryModel?

    /// Write XMP sidecars when photos change (Settings).
    var writesSidecars: Bool {
        didSet {
            UserDefaults.standard.set(writesSidecars, forKey: Self.writesSidecarsKey)
            if writesSidecars { schedule() }
        }
    }
    /// Photos whose sidecar or file another app changed, waiting for review.
    private(set) var diskChangeCount = 0
    /// Bumped when outside changes are found or settled.
    private(set) var diskChangeRevision = 0
    private(set) var isCheckingDisk = false

    /// The run that writes sidecars, or waits to start one.
    @ObservationIgnored private(set) var task: Task<Void, Never>?
    /// A run was asked for while one was going: it goes again after.
    @ObservationIgnored private var isPending = false
    /// The task is inside a queue run, not waiting to start one: a removal
    /// lets it finish its file instead of cancelling it (`pause`).
    @ObservationIgnored private var isInRun = false
    @ObservationIgnored private(set) var diskCheckTask: Task<Void, Never>?

    private static let writesSidecarsKey = "sidecars.write"
    private static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "sidecars")

    init(defaults: UserDefaults = .standard) {
        writesSidecars = defaults.object(forKey: Self.writesSidecarsKey) as? Bool ?? true
    }

    // MARK: Writing

    /// Writes queued sidecar changes shortly after the last change, in the
    /// background. A request while a run is busy starts another run after it.
    func schedule() {
        guard writesSidecars, let library else { return }
        if task != nil {
            isPending = true
            return
        }
        let sidecars = library.sidecars
        task = Task {
            try? await Task.sleep(for: .milliseconds(1500))
            repeat {
                isPending = false
                let mounted = library.onlineVolumeIDs
                do {
                    // Writes nothing while a removal from the library has the
                    // queue paused; the removal asks for a run when it ends.
                    isInRun = true
                    defer { isInRun = false }
                    let report = try await sidecars.processQueue(mountedVolumes: mounted)
                    if report.changedOnDisk > 0 { await refreshDiskChanges() }
                    if report.failed > 0 {
                        library.report(String(localized: "Could not write \(report.failed) sidecar files."),
                                       action: ActivityTitle.saveChanges, warning: true)
                    }
                } catch is CancellationError {
                } catch {
                    Self.log.error("Writing sidecars failed: \(error.localizedDescription, privacy: .public)")
                }
            } while isPending && !Task.isCancelled
            task = nil
        }
    }

    /// Stops sidecar writing and waits for a run in flight. The run ends
    /// after the file it is on (`SidecarSync.pauseQueue`); it is not
    /// cancelled, which could end it between writing a sidecar and
    /// recording that it did. A task still waiting to start its run is
    /// cancelled, so the removal does not wait out its delay.
    func pause() async {
        library?.sidecars.pauseQueue()
        if !isInRun { task?.cancel() }
        await task?.value
    }

    /// Lets sidecar writing go on after `pause`, with a run for what waited.
    func resume() {
        library?.sidecars.resumeQueue()
        schedule()
    }

    // MARK: Checking

    /// Looks for sidecars and masters other apps changed, on every mounted
    /// volume, in the background.
    func checkForDiskChanges(delay: Duration = .zero) {
        guard diskCheckTask == nil, let library else { return }
        let sidecars = library.sidecars
        diskCheckTask = Task {
            try? await Task.sleep(for: delay)
            isCheckingDisk = true
            do {
                let report = try await sidecars.checkForChanges(mountedVolumes: library.onlineVolumeIDs)
                Self.log.info("Checked \(report.checked) masters: \(report.changedOnDisk) changed outside the app")
            } catch is CancellationError {
            } catch {
                Self.log.error("Checking for changes failed: \(error.localizedDescription, privacy: .public)")
            }
            isCheckingDisk = false
            await refreshDiskChanges()
            diskCheckTask = nil
        }
    }

    /// Reads how many photos wait for review; with none left, the Changed on
    /// Disk source hands the browser back to All Photos.
    func refreshDiskChanges() async {
        guard let library else { return }
        diskChangeCount = (try? await library.catalog.diskChangeCount()) ?? diskChangeCount
        diskChangeRevision += 1
        if diskChangeCount == 0, library.sidebarSelection == .changedOnDisk { library.sidebarSelection = .allPhotos }
    }

    // MARK: Review

    /// Settles outside changes for the given photos, then shows the result.
    func resolveDiskChanges(_ changes: [DiskChange], with resolution: SidecarSync.Resolution) {
        guard !changes.isEmpty, let library else { return }
        let sidecars = library.sidecars
        let mounted = library.onlineVolumeIDs
        library.persist { try await sidecars.resolve(changes, with: resolution, mountedVolumes: mounted) }
        library.afterPendingWrites { model in
            await model.sidecarSync.refreshDiskChanges()
            await model.refreshKeywords()
            model.reloadItems(keepFocus: true)
        }
    }
}
