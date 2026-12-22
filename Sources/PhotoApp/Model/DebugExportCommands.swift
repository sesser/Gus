#if DEBUG_SCRIPT
import AppKit
import PhotoCore
import PhotoUI

/// The debug script's export commands (see `DebugScript`):
///
///     export window                 (opens the export sheet for the selection)
///     export windowshot <png>       (the sheet)
///     export close                  (closes the sheet)
///     export set <key>=<value>…     format=jpeg|tiff  bits=8|16  compression=none|lzw|zip
///                                   color=srgb|p3|adobe|prophoto  quality=<0…1>  ppi=<n>
///                                   size=full|long:<n>|short:<n>|fit:<w>x<h>|percent:<n>
///                                   sharpen=off|light|standard|strong[:print]
///                                   meta=all|nolocation|copyright|none  names=original|template
///                                   dest=<folder>  reveal=on|off
///                                   watermark=<png>|off  anchor=<name>  wmsize=<n>  margin=<n>  opacity=<0…1>
///                                   hdr=on|off  (Include HDR, available or not; issue #286)
///                                   vformat=mp4|mov  vcodec=h264|hevc  vsize=original|uhd2160|hd1080|hd720
///                                   vquality=high|medium|small  (the Video section; issue #368)
///     export hdrfail on|nogainmap|off   (HDR photos of later exports fail: the HDR version, or no gain map)
///     export template <text>        (the file name template; also switches names to it)
///     export tokens …               (the sheet's template field, see TemplateFieldProbe)
///     export run [keepboth|overwrite|skip] [nowait]   (waits, then prints the summary and the Activity
///                                   details seen while it ran; nowait returns at once)
///     export run twice …            (two requests at once, as a double Return: prints how many started)
///     export run cancel             (closes the sheet while the request counts: prints whether it started or asked)
///     export preset save|apply|delete <name>
///     export print                  (the targets, settings and destination; Include HDR's control and
///                                    the header's HDR line, from the functions the sheet reads)
@MainActor
enum DebugExportCommands {
    static func run(_ words: [String], model: LibraryModel) async {
        let export = model.export
        let argument = words.dropFirst().joined(separator: " ")
        switch words.first {
        case "window":
            export.begin()
            try? await Task.sleep(for: .milliseconds(800))
        case "windowshot":
            // A sheet on the library window; the snapshot shows the sheet.
            guard let window = NSApp.windows.first(where: { $0.attachedSheet != nil }) else {
                print("debug-script: the export sheet is not open")
                return
            }
            WindowSnapshot.write(window, to: URL(fileURLWithPath: (argument as NSString).expandingTildeInPath))
        case "tokens":
            TemplateFieldProbe.run(Array(words.dropFirst()), in: NSApp.windows.first { $0.attachedSheet != nil }?.attachedSheet)
        case "close":
            model.showsExportSheet = false
            try? await Task.sleep(for: .milliseconds(400))
        case "set":
            for pair in words.dropFirst() {
                let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
                guard parts.count == 2 else { continue }
                set(parts[0], parts[1], on: export)
            }
        case "hdrfail":
            // Issue #286, design §13.2: AC11's fault.
            switch words.dropFirst().first {
            case "on": export.hdrFault = .hdrFailed
            case "nogainmap": export.hdrFault = .noUsableGainMap
            default: export.hdrFault = nil
            }
            print("debug-script: export hdrfail \(export.hdrFault.map { "\($0)" } ?? "off")")
        case "template":
            export.settings.fileNameTemplate = argument
            export.settings.naming = .template
        case "run":
            if export.versionIDs.isEmpty { export.begin() }
            let policy = ExportConflictPolicy.allCases.first { $0.rawValue.lowercased() == words.dropFirst().first }
                ?? .keepBoth
            if words.contains("cancel") {
                // Export, then the sheet closed while the files in the way are counted.
                let request = Task { await export.requestExport() }
                for _ in 0..<10_000 where !export.isRequesting { await Task.yield() }
                let wasCounting = export.isRequesting
                model.showsExportSheet = false
                let started = await request.value
                try? await Task.sleep(for: .milliseconds(300))
                print("debug-script: export request closed while counting \(wasCounting):"
                      + " started \(started) alert \(export.conflict != nil) exporting \(export.isExporting)")
                return
            }
            let started: Bool
            if words.contains("twice") {
                // Return pressed twice: two requests before the first has counted.
                async let first = export.requestExport()
                async let second = export.requestExport()
                let results = await [first, second]
                print("debug-script: export requests started \(results.filter { $0 }.count) of 2")
                started = results.contains(true)
            } else {
                started = await export.requestExport()
            }
            if !started {
                if export.conflict != nil {
                    print("debug-script: export conflicts \(export.conflict?.count ?? 0)"
                          + " originals \(export.conflict?.masters ?? 0), using \(policy.rawValue)")
                    print("debug-script:   alert message: "
                          + ExportModel.conflictMessage(count: export.conflict?.count ?? 0,
                                                        masters: export.conflict?.masters ?? 0,
                                                        content: export.content))
                    export.resolveConflict(policy)
                } else {
                    print("debug-script: export did not start: \(export.issue?.text ?? "")")
                    return
                }
            }
            // `nowait` returns at once (File ▸ Stop's checks run while it exports).
            if words.contains("nowait") {
                try? await Task.sleep(for: .milliseconds(200))
                return
            }
            // What Activity showed: its detail lines, and whether the bar moved within an item.
            var details: [String] = []
            var withinItem = false
            while export.isExporting {
                if let detail = export.progressDetail, details.last != detail { details.append(detail) }
                if let done = export.progress?.done, done != done.rounded(.down) { withinItem = true }
                try? await Task.sleep(for: .milliseconds(20))
            }
            print("debug-script: export progress \(details.joined(separator: " | ")) within item \(withinItem)")
            if let summary = export.lastSummary {
                print("debug-script: export finished '\(ExportModel.finishedMessage(summary, export.content))'")
                print("debug-script: exported \(summary.written.count) to \(summary.destination.path)"
                      + " skipped \(summary.skippedExisting) originals kept \(summary.protectedMasters)"
                      + " videos \(summary.skippedVideos)"
                      + " failed \(summary.failures.count) cancelled \(summary.cancelled)"
                      + " hdr \(summary.writtenInHDR.count)")
                for url in summary.written { print("debug-script:   \(url.lastPathComponent)") }
                for failure in summary.failures { print("debug-script:   \(ExportModel.text(failure))") }
                for url in summary.writtenInHDR { print("debug-script:   hdr \(url.lastPathComponent)") }
                if ExportActivityReport(summary).suggestsSDR { print("debug-script:   \(HDRText.exportSDRAdvice)") }
            }
        case "preset":
            let name = words.dropFirst(2).joined(separator: " ")
            await export.refreshPresets()
            switch words.dropFirst().first {
            case "save":
                export.savePreset(named: name)
                try? await Task.sleep(for: .milliseconds(300))
            case "apply":
                export.applyPreset(id: export.presets.first { $0.name == name }?.id)
            case "delete":
                export.applyPreset(id: export.presets.first { $0.name == name }?.id)
                export.deleteSelectedPreset()
                try? await Task.sleep(for: .milliseconds(300))
            default:
                break
            }
            print("debug-script: export presets " + export.presets.map(\.name).joined(separator: ", "))
        default:
            print("debug-script: export \(export.versionIDs.count) \(export.content) (photos \(export.photoCount)"
                  + " videos \(export.videoCount)) to \(export.destination.path)")
            print("debug-script: export title '\(ExportSheetText.title(export.content, count: export.versionIDs.count))'"
                  + " video \((try? export.video.jsonString()) ?? "")")
            print("debug-script: export hdr videos \(export.hdrVideos.map(String.init) ?? "unread")"
                  + " notice '\(export.hdrVideoNotice ?? "")'")
            // Issue #286, design §13.2: Include HDR as the form shows it, and the header's line.
            print("debug-script: export " + hdrControlLine(export.settings, offersHDR: true))
            let notice = export.hdrNotice
            let kind = HDRText.exportNotice(notice) == nil ? "none" : notice.isWarning ? "warning" : "info"
            print("debug-script: export hdr notice \(kind) '\(HDRText.exportNotice(notice) ?? "")'"
                  + " photos \(export.photoCount) hdrPhotos \(export.hdrPhotos)")
            print("debug-script: export settings \((try? export.settings.jsonString()) ?? "")")
            // The sheet's issue line, and the shared form's own watermark issue (code review C3).
            print("debug-script: export issue '\(export.issue?.text ?? "-")' place \(export.issue.map { "\($0.place)" } ?? "-") "
                  + "form '\(export.editor.watermarkIssue ?? "-")' watermark '\(export.settings.watermark?.name ?? "-")'")
        }
    }

    /// `hdr control absent|enabled|dimmed checked <bool> caption '<text>'`.
    static func hdrControlLine(_ settings: ExportSettings, offersHDR: Bool) -> String {
        let control = HDRText.includeHDRControl(settings, offersHDR: offersHDR)
        guard control.isShown else { return "hdr control absent" }
        return "hdr control \(control.isEnabled ? "enabled" : "dimmed") checked \(settings.hdr) caption '\(control.caption)'"
    }

    private static func set(_ key: String, _ value: String, on export: ExportModel) {
        var settings = export.settings
        switch key {
        case "format":
            settings.format = ExportSettings.FileFormat(rawValue: value) ?? settings.format
        case "bits":
            settings.tiffBitDepth = Int(value) == 8 ? 8 : 16
        case "compression":
            settings.tiffCompression = ExportSettings.TIFFCompression(rawValue: value) ?? settings.tiffCompression
        case "color":
            let spaces: [String: ExportSettings.ColorSpace] = ["srgb": .sRGB, "p3": .displayP3, "adobe": .adobeRGB,
                                                               "prophoto": .proPhoto]
            settings.colorSpace = spaces[value.lowercased()] ?? settings.colorSpace
        case "quality":
            settings.jpegQuality = Double(value) ?? settings.jpegQuality
        case "ppi":
            settings.ppi = Int(value) ?? settings.ppi
        case "size":
            let parts = value.split(separator: ":").map(String.init)
            switch parts.first {
            case "long": settings.sizing = .longEdge
            case "short": settings.sizing = .shortEdge
            case "fit": settings.sizing = .fit
            case "percent": settings.sizing = .percent
            default: settings.sizing = .full
            }
            if parts.count > 1 {
                if settings.sizing == .fit {
                    let box = parts[1].split(separator: "x").compactMap { Int($0) }
                    if box.count == 2 { (settings.boxWidth, settings.boxHeight) = (box[0], box[1]) }
                } else if settings.sizing == .percent {
                    settings.percent = Double(parts[1]) ?? settings.percent
                } else {
                    settings.edgeLength = Int(parts[1]) ?? settings.edgeLength
                }
            }
        case "sharpen":
            let parts = value.split(separator: ":").map(String.init)
            settings.sharpening = ExportSettings.SharpeningAmount(rawValue: parts.first ?? "") ?? .off
            settings.sharpeningTarget = parts.dropFirst().first == "print" ? .print : .screen
        case "meta":
            let modes: [String: ExportSettings.Metadata] = ["all": .all, "nolocation": .noLocation,
                                                            "copyright": .copyright, "none": .none]
            settings.metadata = modes[value.lowercased()] ?? settings.metadata
        case "names":
            settings.naming = ExportSettings.Naming(rawValue: value) ?? settings.naming
        case "dest":
            export.destination = URL(fileURLWithPath: (value as NSString).expandingTildeInPath, isDirectory: true)
        case "reveal":
            export.revealsInFinder = value == "on"
        case "watermark":
            if value == "off" {
                settings.watermarkEnabled = false
            } else {
                // The route Choose Image… takes (code review C3).
                export.editor.watermarkPicked(URL(fileURLWithPath: (value as NSString).expandingTildeInPath))
                settings = export.settings
            }
        case "anchor":
            if let anchor = Watermark.Anchor.allCases.first(where: { $0.rawValue.lowercased() == value.lowercased() }) {
                settings.watermark?.anchor = anchor
            }
        case "wmsize":
            if let number = Double(value) { settings.watermark?.size = number }
        case "margin":
            if let number = Double(value) { settings.watermark?.margin = number }
        case "opacity":
            if let number = Double(value) { settings.watermark?.opacity = number }
        case "hdr":
            settings.hdr = value == "on"
        case "vformat":
            export.video.format = VideoExportSettings.Format(rawValue: value) ?? export.video.format
        case "vcodec":
            export.video.codec = VideoExportSettings.Codec(rawValue: value) ?? export.video.codec
        case "vsize":
            export.video.size = VideoExportSettings.Size(rawValue: value) ?? export.video.size
        case "vquality":
            export.video.quality = VideoExportSettings.Quality(rawValue: value) ?? export.video.quality
        default:
            print("debug-script: unknown export setting \(key)")
        }
        export.settings = settings
    }
}
#endif
