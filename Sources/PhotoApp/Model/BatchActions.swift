import AppKit
import PhotoCore

/// Adjust commands that act on every selected photo in the grid as one undo
/// step, and on the photo on screen in the loupe (decision 5 of
/// docs/UI_REDESIGN.md).
extension LibraryModel {
    /// The photos a batch command changes: the versions the grid shows,
    /// without videos, and without offline photos when `needsMaster` reads the
    /// master. Stacks this build cannot read are left out by the catalog,
    /// which says so (`changeAdjustments`).
    ///
    /// - Parameters:
    ///   - targets: The command's photos taken when it started (a paste or
    ///     preset that asked first, code review C11); the current targets
    ///     when nil.
    ///   - videos: `.include` keeps videos apart in `videoIDs`, offline ones
    ///     too (Apply Preset, Remove Look; issue #369, R11).
    func batchSelection(action: String, targets: [CatalogItem]? = nil, videos: BatchEdit.Videos = .skip,
                        needsMaster: (CatalogItem) -> Bool = { _ in false }) -> BatchEdit.Selection {
        let selection = BatchEdit.select((targets ?? actionTargets.map { items[$0] }).map { item in
            BatchEdit.Candidate(versionID: item.versionID, isVideo: item.isVideo, needsMaster: needsMaster(item),
                                isOnline: !isOffline(item))
        }, videos: videos)
        // Said in the toolbar's Activity item.
        if selection.skippedVideos > 0 {
            report(String(localized: "\(selection.skippedVideos) videos were left unchanged.",
                          comment: "Activity, after a batch adjustment on the grid's selection"), action: action)
        }
        if selection.skippedOffline > 0 {
            report(String(localized: "\(selection.skippedOffline) photos were left unchanged: their originals are offline.",
                          comment: "Activity, after a batch adjustment that reads the originals"), action: action, warning: true)
        }
        return selection
    }

    /// Resets every adjustment (operations this build does not know stay).
    func resetAllAdjustments() {
        if mode == .loupe {
            editor.resetAll()
            return
        }
        let actionName = String(localized: "Reset Adjustments", comment: "Undo action name")
        changeAdjustments(ofVersions: batchSelection(action: actionName).versionIDs, actionName: actionName) {
            $0.resettingAll()
        }
    }

    /// A quarter turn, committed at once (in a crop session, the frame turns).
    /// A raw without a crop keeps its camera frame, read from the master.
    func rotate(clockwise: Bool) {
        if mode == .loupe {
            editor.rotate(clockwise: clockwise)
            return
        }
        let isRaw: (CatalogItem) -> Bool = { $0.fileKind == .raw }
        let actionName = String(localized: "Rotate", comment: "Undo action name")
        let selection = batchSelection(action: actionName, needsMaster: isRaw)
        let raws = selection.versionIDs.compactMap { id -> (Int64, URL)? in
            guard let item = item(versionID: id), isRaw(item), let url = sourceURL(for: item) else { return nil }
            return (id, url)
        }
        Task {
            let cameraRects = await Task.detached(priority: .userInitiated) {
                Dictionary(uniqueKeysWithValues: raws.map { ($0.0, CameraFrame.rectForCropping(of: $0.1)) })
            }.value
            changeAdjustments(ofVersions: selection.versionIDs, actionName: actionName) { id, values in
                var values = values
                values.crop = values.crop.turned(clockwise: clockwise, cameraRect: cameraRects[id] ?? nil)
                return values
            }
        }
    }

    /// Auto Tone: each photo measured from its master with its own
    /// adjustments, then all set as one undo step.
    func autoTone() {
        if mode == .loupe {
            editor.autoTone()
            return
        }
        let actionName = String(localized: "Auto Tone", comment: "Undo action name")
        let selection = batchSelection(action: actionName, needsMaster: { _ in true })
        let sources = selection.versionIDs.compactMap { id -> (Int64, URL)? in
            guard let item = item(versionID: id), let url = sourceURL(for: item) else { return nil }
            return (id, url)
        }
        guard !sources.isEmpty else { return }
        let catalog = self.catalog
        let writes = self.writes
        let adjuster = AutoAdjuster(generator: previews.interactiveGenerator)
        // Measured one photo at a time with progress in the Activity item;
        // Stop there writes nothing.
        batchAutoTask?.cancel()
        let run = batchAutoRun.begin()
        setBatchAutoProgress((0, sources.count))
        batchAutoTask = Task {
            defer {
                if batchAutoRun.owns(run) {
                    setBatchAutoProgress(nil)
                    batchAutoTask = nil
                }
            }
            // After pending saves, so each photo is measured with the values it has now.
            guard let stored = try? await writes.savedEditStacks(forVersions: sources.map(\.0), in: catalog) else { return }
            var measured: [Int64: AutoTone] = [:]
            for (index, (id, url)) in sources.enumerated() {
                guard !Task.isCancelled else { return }
                if let stack = stored.stacks[id] {
                    // Stop cancels this task; the detached measurement, which checks between its renders,
                    // is told too (a detached task does not inherit the cancel).
                    let measuring = Task.detached(priority: .userInitiated) {
                        try? adjuster.tone(source: url, adjustments: Adjustments(stack: stack))
                    }
                    if let tone = await withTaskCancellationHandler(operation: { await measuring.value },
                                                                    onCancel: { measuring.cancel() }) {
                        measured[id] = tone
                    }
                }
                guard batchAutoRun.owns(run) else { return }
                setBatchAutoProgress((index + 1, sources.count))
            }
            guard !Task.isCancelled else { return }
            // A photo with nothing to measure (almost all black or clipped, R14) or no values that
            // pass the check (ruling 17) is left as it is; with none to change there is no undo step at all.
            guard !measured.isEmpty else { return }
            let tones = measured
            changeAdjustments(ofVersions: Array(tones.keys), actionName: actionName) { id, values in
                var values = values
                tones[id]?.apply(to: &values)
                return values
            }
        }
    }

    /// Crop / Finish Cropping (`C`). In the grid, opens the loupe on the
    /// focused photo and starts cropping once it is ready.
    func crop() {
        if mode == .loupe {
            editor.toggleCrop()
            return
        }
        guard let index = focusIndex, items.indices.contains(index), !items[index].isVideo else { return }
        openLoupe(at: index)
        editor.beginCropWhenReady(versionID: items[index].versionID)
    }

    func item(versionID: Int64) -> CatalogItem? {
        indexOfVersion(versionID).map { items[$0] }
    }
}
