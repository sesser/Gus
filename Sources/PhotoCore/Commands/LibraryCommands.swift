import Foundation

/// Commands over a library's catalog. Reads are always allowed; writes go
/// through the same `Catalog` calls the app makes, each as one transaction,
/// and are not undoable (undo belongs to the app's window).
enum LibraryCommands {
    static let libraryRoot = CommandParameter("libraryRoot", .path,
                                              "The library folder; the app's standard library when left out.")
    static let versions = CommandParameter("version", .integer, "A version id; repeat for several.", required: true,
                                           repeatable: true)

    // MARK: Query

    static let projects = CommandSpec(
        id: "query.projects",
        summary: "Lists the library's projects with their photo counts.",
        access: .read,
        parameters: [libraryRoot],
        run: { invocation in
            let library = try invocation.environment.openLibrary(invocation.arguments)
            let summaries = try await library.catalog.projectSummaries(groupingPairs: false)
            return ["projects": .array(summaries.map { summary in
                [
                    "id": JSONValue(summary.id),
                    "name": .string(summary.project.name),
                    "sourcePath": JSONValue(summary.project.sourcePath),
                    "createdAt": .string(ISO8601DateFormatter().string(from: summary.project.createdAt)),
                    "versionCount": JSONValue(summary.versionCount),
                ]
            })]
        })

    static let images = CommandSpec(
        id: "query.images",
        summary: """
            Lists versions matching a smart-album rule set given as JSON: {"match": "all"|"any", "rules": [{"field", \
            "comparison", "value"}]} (an array of rules alone means "all"; no rules lists everything). Each item has \
            its rating, flag, label, keywords and stored edit stack. Both files of a RAW+JPEG pair are listed.
            """,
        access: .read,
        parameters: [
            CommandParameter("rules", .json, "The rules, as JSON.", positional: true),
            CommandParameter("project", .integer, "Only this project."),
            CommandParameter("limit", .integer, "At most this many items (default 1000)."),
            libraryRoot,
        ],
        run: runImages)

    static func runImages(_ invocation: CommandInvocation) async throws -> JSONValue {
        let arguments = invocation.arguments
        let rules = try smartAlbumRules(arguments.values["rules"])
        let library = try invocation.environment.openLibrary(arguments)
        let filter = LibraryFilter(scope: .rules(rules, projectID: arguments.integer("project").map(Int64.init)),
                                   groupsPairs: false)
        let items = try await library.catalog.libraryItems(matching: filter)
        let limit = max(0, arguments.integer("limit") ?? 1000)
        var results: [JSONValue] = []
        for item in items.prefix(limit) {
            guard let details = try await library.catalog.details(forVersion: item.versionID) else { continue }
            let keywords = try await library.catalog.keywords(forVersion: item.versionID).map(\.name)
            results.append(try describe(details, keywords: keywords))
        }
        return ["count": JSONValue(items.count), "truncated": .bool(items.count > limit), "images": .array(results)]
    }

    /// Smart-album rules from scripts: ids are optional, a missing comparison
    /// takes the field's first one, a missing value is empty.
    static func smartAlbumRules(_ value: JSONValue?) throws(CommandError) -> SmartAlbumRules {
        guard let value, value != .null else { return SmartAlbumRules() }
        let object: [String: JSONValue] = value.arrayValue.map { ["rules": .array($0)] } ?? value.objectValue ?? [:]
        guard value.arrayValue != nil || value.objectValue != nil else {
            throw CommandError(.invalidValue, "--rules is an object with match and rules, or an array of rules")
        }
        let match: SmartAlbumRules.Match
        switch object["match"]?.stringValue {
        case nil: match = .all
        case let text?:
            guard let parsed = SmartAlbumRules.Match(rawValue: text) else {
                throw CommandError(.invalidValue, "match is all or any")
            }
            match = parsed
        }
        var rules: [SmartRule] = []
        for rule in object["rules"]?.arrayValue ?? [] {
            guard let name = rule["field"]?.stringValue, let field = SmartRule.Field(rawValue: name) else {
                throw CommandError(.invalidValue, "Each rule needs a field, one of "
                                   + SmartRule.Field.allCases.map(\.rawValue).joined(separator: ", "))
            }
            var comparison: SmartRule.Comparison?
            if let text = rule["comparison"]?.stringValue {
                guard let parsed = SmartRule.Comparison(rawValue: text), field.kind.comparisons.contains(parsed) else {
                    throw CommandError(.invalidValue, "\(name) compares with "
                                       + field.kind.comparisons.map(\.rawValue).joined(separator: ", "))
                }
                comparison = parsed
            }
            let value: RuleValue
            do {
                value = try (rule["value"] ?? [:]).decode(RuleValue.self)
            } catch {
                throw CommandError(.invalidValue, "The value of a \(name) rule is not valid: \(error)")
            }
            rules.append(SmartRule(field: field, comparison: comparison, value: value))
        }
        return SmartAlbumRules(match: match, rules: rules)
    }

    static func describe(_ details: VersionDetails, keywords: [String]) throws -> JSONValue {
        let version = details.version
        let image = details.image
        let url = details.volume.url(forRelativePath: image.relativePath)
        // One unreadable stack must not fail a whole query: it is listed without its stack.
        let stack: EditStack?
        let failure: EditStack.ReadFailure?
        do {
            stack = try version.decodedEditStack()
            failure = nil
        } catch {
            stack = nil
            failure = EditStack.ReadFailure(error)
        }
        return [
            "versionID": JSONValue(version.id ?? 0),
            "imageID": JSONValue(image.id ?? 0),
            "projectID": JSONValue(image.projectId),
            "versionNumber": JSONValue(version.versionNumber),
            "fileName": .string(image.fileName),
            "path": .string(url.path),
            "online": .bool(FileManager.default.fileExists(atPath: url.path)),
            "captureDate": image.captureDate.map { .string(ISO8601DateFormatter().string(from: $0)) } ?? .null,
            "rating": JSONValue(version.rating.rawValue),
            "flag": .string(flagName(version.flag)),
            "colorLabel": .string(labelName(version.colorLabel)),
            "keywords": .array(keywords.map(JSONValue.string)),
            "editStack": try stack.map { try JSONValue(encoding: $0) } ?? .null,
            "renderHash": stack.map { .string($0.renderHash) } ?? .string(version.editStackHash),
            "unreadableEditStack": failure.map { .string($0.name) } ?? .null,
        ]
    }

    // MARK: Develop

    static let develop = CommandSpec(
        id: "develop",
        summary: """
            Resets, then sets, parameters of a version's edit stack: --reset kind.parameter, kind or all, then \
            --set kind.parameter=value. --dry-run prints the result without saving it. Not undoable.
            """,
        access: .writeUnlessDryRun,
        parameters: [
            CommandParameter("version", .integer, "The version id.", required: true),
            CommandParameter("set", .string, "kind.parameter=value (see adjustments).", repeatable: true),
            CommandParameter("reset", .string, "kind.parameter, kind or all.", repeatable: true),
            CommandParameter("dryRun", .flag, "Print the resulting stack and render hash; change nothing."),
            libraryRoot,
        ],
        run: runDevelop)

    static func runDevelop(_ invocation: CommandInvocation) async throws -> JSONValue {
        let arguments = invocation.arguments
        let edits: [AdjustmentEdit]
        do throws(AdjustmentEdit.Failure) {
            edits = try arguments.strings("reset").map(AdjustmentEdit.parseReset)
                + arguments.strings("set").map(AdjustmentEdit.parseSet)
        } catch {
            throw commandError(error)
        }
        let library = try invocation.environment.openLibrary(arguments)
        let id = Int64(arguments.integer("version") ?? 0)
        guard let details = try await library.catalog.details(forVersion: id) else {
            throw CommandError(.versionNotFound, "No version \(id)")
        }
        let before = try details.version.readableEditStack()
        var after: EditStack
        do throws(AdjustmentEdit.Failure) {
            after = try before.applying(edits)
        } catch {
            throw commandError(error)
        }
        after = try alignColors(after, edits: edits,
                                source: details.volume.url(forRelativePath: details.image.relativePath),
                                lookTables: library.lookTables)
        // Machine learning noise reduction is never stored on a file that is not RAW (PRD R10).
        if !SupportedFormats.isRaw(pathExtension: (details.image.fileName as NSString).pathExtension),
           Adjustments(stack: after).asksForMachineLearning, !Adjustments(stack: before).asksForMachineLearning {
            throw CommandError(.invalidEdit, "noiseReduction.machineLearning applies to RAW files only")
        }
        // The HDR choice exists only for a gain-map photo (issue #282, AC15). Turning it on reads the
        // original's header: one that can't be read is refused, never assumed to have a gain map.
        if after.hdrChoice, !before.hdrChoice {
            let source = details.volume.url(forRelativePath: details.image.relativePath)
            guard FileManager.default.isReadableFile(atPath: source.path) else {
                throw CommandError(.fileNotFound, "hdr.on reads the original to find its gain map; no readable file at \(source.path)")
            }
            guard GainMap.exists(source) else {
                throw CommandError(.invalidEdit, "hdr.on applies only to a photo with a gain map (a HEIC or JPEG, not HLG or PQ)")
            }
        }
        let dryRun = arguments.flag("dryRun")
        let changed = after != before
        if changed, !dryRun {
            try await library.catalog.setEditStack(after, forVersion: id, historyLabel: EditHistory.developCommandLabel)
        }
        return [
            "versionID": JSONValue(id),
            "editStack": try JSONValue(encoding: after),
            "renderHash": .string(after.renderHash),
            "changed": .bool(changed),
            "written": .bool(changed && !dryRun),
            "dryRun": .bool(dryRun),
        ]
    }

    /// Color alignment as the app sets it: `colorAlignment.automatic=true`
    /// measures the master and stores what it measured (R8); setting `red` or
    /// `blue` makes the values hand-set (R10); `colorAlignment.automatic=false`
    /// alone removes the correction.
    static func alignColors(_ stack: EditStack, edits: [AdjustmentEdit], source: URL,
                            lookTables: LookTableStore?) throws -> EditStack {
        func sets(_ name: String, to value: String? = nil) -> Bool {
            edits.contains {
                if case .set(ColorAlignment.kind, name, let text) = $0 { value == nil || text == value } else { false }
            }
        }
        var values = Adjustments(stack: stack)
        if sets("automatic", to: "true") {
            guard FileManager.default.fileExists(atPath: source.path) else {
                throw CommandError(.fileNotFound, "colorAlignment.automatic measures the original; no file at \(source.path)")
            }
            let generator = PreviewGenerator(engine: RenderEngine(contextCount: 1, name: "command-line"),
                                             renderer: AdjustmentRenderer(lookTables: lookTables))
            do {
                let measured = try ColorAlignmentMeasurement.measure(source: source, adjustments: values, generator: generator)
                values = values.measuringAlignment(measured)
            } catch {
                throw CommandError(.renderFailed, "colorAlignment.automatic: the original could not be measured")
            }
        } else if sets("red") || sets("blue") {
            values.colorAlignment.automatic = false
        } else if sets("automatic", to: "false") {
            // Unchecking removes the correction, as the check box does.
            values.colorAlignment = ColorAlignment()
        } else {
            return stack
        }
        return values.editStack
    }

    static func commandError(_ failure: AdjustmentEdit.Failure) -> CommandError {
        switch failure {
        case .malformed(let text):
            CommandError(.invalidEdit, "\(text) is not kind.parameter=value (or kind.parameter, kind, all to reset)")
        case .unknownModule(let kind):
            CommandError(.invalidEdit, "No adjustment module \(kind); see the adjustments command")
        case .unknownParameter(let kind, let parameter):
            CommandError(.invalidEdit, "\(kind) has no parameter \(parameter)")
        case .invalidValue(let kind, let parameter, let reason):
            CommandError(.invalidEdit, "\(kind).\(parameter): \(reason)")
        case .noEffect(let kind, let parameter):
            CommandError(.invalidEdit, "\(kind).\(parameter) has no effect alone (a crop needs x, y, width and height)")
        }
    }

    // MARK: Culling

    static let rate = cullingCommand(
        id: "rate", summary: "Sets the rating (0–5) of versions.", parameter: "rating", values: "0 … 5"
    ) { text, catalog, ids throws in
        guard let stars = Int(text), let rating = Rating(rawValue: stars) else { return false }
        try await catalog.setRating(rating, forVersions: ids)
        return true
    }

    static let flag = cullingCommand(
        id: "flag", summary: "Sets the flag of versions.", parameter: "flag", values: "picked, rejected or none"
    ) { text, catalog, ids throws in
        guard let flag = Flag.allCases.first(where: { flagName($0) == text }) else { return false }
        try await catalog.setFlag(flag, forVersions: ids)
        return true
    }

    static let label = cullingCommand(
        id: "label", summary: "Sets the color label of versions.", parameter: "label",
        values: ColorLabel.allCases.map(labelName).joined(separator: ", ")
    ) { text, catalog, ids throws in
        guard let label = ColorLabel.allCases.first(where: { labelName($0) == text }) else { return false }
        try await catalog.setColorLabel(label, forVersions: ids)
        return true
    }

    /// A command that sets one culling value on versions. As in the app, the
    /// value also reaches the other file of a RAW+JPEG pair.
    static func cullingCommand(
        id: String, summary: String, parameter: String, values: String,
        apply: @escaping @Sendable (String, Catalog, [Int64]) async throws -> Bool
    ) -> CommandSpec {
        CommandSpec(
            id: id,
            summary: summary + " The other file of a RAW+JPEG pair follows, as in the app. Not undoable.",
            access: .write,
            parameters: [versions, CommandParameter(parameter, .string, values, required: true, positional: true),
                         libraryRoot],
            run: { invocation in
                let arguments = invocation.arguments
                let library = try invocation.environment.openLibrary(arguments)
                let ids = arguments.integers("version")
                for versionID in ids where try await library.catalog.version(id: versionID) == nil {
                    throw CommandError(.versionNotFound, "No version \(versionID)")
                }
                let text = arguments.string(parameter) ?? ""
                guard try await apply(text, library.catalog, ids) else {
                    throw CommandError(.invalidValue, "--\(parameter) is \(values)")
                }
                return ["versionIDs": .array(ids.map(JSONValue.init)), .init(parameter): .string(text)]
            })
    }

    static func flagName(_ flag: Flag) -> String {
        switch flag {
        case .picked: "picked"
        case .rejected: "rejected"
        case .none: "none"
        }
    }

    static func labelName(_ label: ColorLabel) -> String {
        label.xmpName?.lowercased() ?? "none"
    }

    // MARK: Export

    static let export = CommandSpec(
        id: "export",
        summary: """
            Exports versions to a folder with a saved export preset (--preset, by name or id) or the default \
            settings, changed by --settings (ExportSettings as JSON, for example {"format": "tiff", \
            "sizing": "longEdge", "edgeLength": 1600}). With {"hdr": true} (Include HDR, macOS 26 or later, \
            JPEG in sRGB or Display P3), photos whose HDR choice is on are written with a gain map; the output's \
            hdr object counts them and says why when the settings rule HDR out.
            """,
        access: .read,
        parameters: [
            versions,
            CommandParameter("to", .path, "The destination folder (created if needed).", required: true),
            CommandParameter("preset", .string, "A saved export preset, by name or id."),
            CommandParameter("settings", .json, "Settings over the preset's (or the defaults)."),
            CommandParameter("policy", .string, """
                When a file exists: keepBoth (default), overwrite or skip. A library master is never \
                overwritten: the export gets a numbered name, counted in protectedMasters.
                """),
            libraryRoot,
        ],
        run: runExport)

    static func runExport(_ invocation: CommandInvocation) async throws -> JSONValue {
        let arguments = invocation.arguments
        let library = try invocation.environment.openLibrary(arguments)
        var settings = ExportSettings()
        if let name = arguments.string("preset") {
            let presets = try await library.catalog.exportPresets()
            guard let preset = presets.first(where: { $0.name == name || $0.id.map(String.init) == name }) else {
                throw CommandError(.presetNotFound, "No export preset \(name)")
            }
            settings = preset.settings
        }
        if let overrides = arguments.values["settings"]?.objectValue {
            var merged = try JSONValue(encoding: settings).objectValue ?? [:]
            merged.merge(overrides) { $1 }
            do {
                settings = try JSONValue.object(merged).decode(ExportSettings.self)
            } catch {
                throw CommandError(.invalidValue, "--settings does not fit the export settings: \(error)")
            }
        }
        let policy: ExportConflictPolicy
        switch arguments.string("policy") ?? "keepBoth" {
        case "keepBoth": policy = .keepBoth
        case "overwrite": policy = .overwrite
        case "skip": policy = .skip
        default: throw CommandError(.invalidValue, "--policy is keepBoth, overwrite or skip")
        }
        let ids = arguments.integers("version")
        for versionID in ids where try await library.catalog.version(id: versionID) == nil {
            throw CommandError(.versionNotFound, "No version \(versionID)")
        }
        let destination = invocation.environment.url(arguments.string("to") ?? "")
        let renderer = ExportRenderer(generator: PreviewGenerator(renderer: AdjustmentRenderer(lookTables: library.lookTables,
                                                                                            maskRasters: library.maskRasters)),
                                      watermarks: WatermarkStore(locations: library.locations))
        let job = ExportJob(catalog: library.catalog, renderer: renderer)
        let summary = await job.run(ExportRequest(versionIDs: ids, settings: settings, destination: destination,
                                                  policy: policy))
        return [
            "destination": .string(summary.destination.path),
            "written": .array(summary.written.map { .string($0.path) }),
            "skippedExisting": JSONValue(summary.skippedExisting),
            // Written under a numbered name because theirs is a master's, whatever --policy says.
            "protectedMasters": JSONValue(summary.protectedMasters),
            "skippedVideos": JSONValue(summary.skippedVideos),
            "failures": .array(summary.failures.map { failure in
                ["fileName": .string(failure.fileName), "reason": .string(String(describing: failure.reason))]
            }),
            // The written files whose stacks ask for machine learning noise reduction (PRD R13).
            "machineLearning": .array(summary.machineLearning.map { result in
                var object = RenderCommands.machineLearningJSON(result.outcome).objectValue ?? [:]
                object["fileName"] = .string(result.fileName)
                object["output"] = .string(result.output.path)
                return .object(object)
            }),
            "settings": try JSONValue(encoding: settings),
            "hdr": hdrJSON(settings: settings, summary: summary),
        ]
    }

    /// Include HDR's outcome (issue #286, R13, AC7): how many files were
    /// written with a gain map and, with the setting on but ruled out by the
    /// format, the color space or the system, why the files are SDR.
    static func hdrJSON(settings: ExportSettings, summary: ExportSummary,
                        offered: Bool = HDRExportRule.isOffered) -> JSONValue {
        var object: [String: JSONValue] = [
            "requested": .bool(settings.hdr),
            "written": JSONValue(summary.writtenInHDR.count),
            "files": .array(summary.writtenInHDR.map { .string($0.path) }),
        ]
        if let reason = HDRExportRule.sdrReason(settings, offered: offered) {
            object["sdrReason"] = .string(reason)
            object["message"] = .string(hdrMessage(reason))
        }
        return .object(object)
    }

    /// Says what to choose; never that a color space can't (design §11).
    static func hdrMessage(_ reason: String) -> String {
        switch reason {
        case HDRExportRule.Unavailable.format.rawValue:
            "Files were written in SDR. To export HDR, choose JPEG."
        case HDRExportRule.Unavailable.colorSpace.rawValue:
            "Files were written in SDR. To export HDR, choose sRGB or Display P3."
        case HDRExportRule.Unavailable.formatAndColorSpace.rawValue:
            "Files were written in SDR. To export HDR, choose JPEG and sRGB or Display P3."
        default:
            "Files were written in SDR. HDR export needs macOS 26 or later."
        }
    }
}
