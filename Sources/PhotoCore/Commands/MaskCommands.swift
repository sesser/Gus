import Foundation

/// Masks of a version (docs/archive/PHASE6_PLAN.md, "Scripting"). Every change edits
/// the stored mask objects and reads them back through the same strict reader
/// as a stored stack, so a command can never save what the app would refuse;
/// adding goes no further than `MaskLimits`.
enum MaskCommands {
    static let mask = CommandParameter("mask", .string, "A mask's id, or its index from 0 (see mask list).",
                                       required: true)
    static let dryRun = CommandParameter("dryRun", .flag, "Print the result; change nothing.")

    static let list = CommandSpec(
        id: "mask.list",
        summary: "Lists a version's masks as stored: shape parameters, operations, amount and local values.",
        access: .read,
        parameters: [CommandParameter("version", .integer, "The version id.", required: true), LibraryCommands.libraryRoot],
        run: { invocation in
            let (library, _, stack) = try await load(invocation)
            let local = Adjustments(stack: stack).local
            return ["masks": masksJSON(local, results: try await results(of: local, in: library.catalog),
                                       camera: try await cameraStates(of: local, invocation))]
        })

    static let add = CommandSpec(
        id: "mask.add",
        summary: """
            Adds a mask with one component, or with --mask a component to an existing mask. --params takes the \
            shape's parameters as a JSON object (see adjustments, local.shapes); --set takes the mask's local values \
            and amount (exposure=0.5, amount=80). subject, people and background are found in the photo on this Mac \
            (no --params) and stored in the library; with --dry-run the photo is looked at and nothing is stored. \
            cameraPortrait, cameraSkin, cameraHair, cameraTeeth and cameraGlasses use the data the camera recorded in \
            the photo's file (no --params; only on a photo that has it). Not undoable.
            """,
        access: .writeUnlessDryRun,
        parameters: [
            CommandParameter("version", .integer, "The version id.", required: true),
            CommandParameter("shape", .string, """
                linear, radial, brush, luminanceRange, colorRange, subject, people or background (found in the photo), \
                or cameraPortrait, cameraSkin, cameraHair, cameraTeeth or cameraGlasses (recorded by the camera).
                """, required: true),
            CommandParameter("params", .json, "The shape's parameters, a JSON object."),
            CommandParameter("operation", .string, "add (default), subtract or intersect."),
            CommandParameter("invert", .flag, "Invert this component."),
            CommandParameter("mask", .string, "Add the component to this mask (id or index) instead of a new one."),
            CommandParameter("name", .string, "The new mask's name."),
            CommandParameter("set", .string, "name=value for the mask: a local value or amount.", repeatable: true),
            dryRun, LibraryCommands.libraryRoot,
        ],
        run: runAdd)

    static let set = CommandSpec(
        id: "mask.set",
        summary: """
            Changes one mask: --set amount=…, exposure=…, name=…, isEnabled=false, or component.K.key=value for \
            its K-th component's parameters, operation or invert. Values may be JSON. Not undoable.
            """,
        access: .writeUnlessDryRun,
        parameters: [
            CommandParameter("version", .integer, "The version id.", required: true), mask,
            CommandParameter("set", .string, "name=value.", repeatable: true), dryRun, LibraryCommands.libraryRoot,
        ],
        run: runSet)

    static let remove = CommandSpec(
        id: "mask.remove",
        summary: "Removes a mask, or with --component K one of its components. Not undoable.",
        access: .writeUnlessDryRun,
        parameters: [
            CommandParameter("version", .integer, "The version id.", required: true), mask,
            CommandParameter("component", .integer, "Remove only this component (index from 0)."),
            dryRun, LibraryCommands.libraryRoot,
        ],
        run: runRemove)

    // MARK: Running

    static func load(_ invocation: CommandInvocation) async throws -> (OpenLibrary, Int64, EditStack) {
        let library = try invocation.environment.openLibrary(invocation.arguments)
        let id = Int64(invocation.arguments.integer("version") ?? 0)
        guard let version = try await library.catalog.version(id: id) else {
            throw CommandError(.versionNotFound, "No version \(id)")
        }
        return (library, id, try version.readableEditStack())
    }

    /// Applies `change` to the stored mask objects, reads them back strictly,
    /// and saves unless it is a dry run.
    static func change(_ invocation: CommandInvocation, creating: Bool, detected: Detected? = nil,
                       camera: JSONValue? = nil, _ change: (inout [[String: EditParameter]]) throws(CommandError) -> Void) async throws -> JSONValue {
        let (library, id, before) = try await load(invocation)
        var adjustments = Adjustments(stack: before)
        var masks = adjustments.local.masks.map(\.parameters)
        try change(&masks)
        let local: LocalAdjustments
        do {
            local = try LocalAdjustments(masks.isEmpty ? [:] : ["masks": .list(masks.map(EditParameter.object))])
        } catch .invalid(let reason) {
            throw CommandError(.invalidEdit, "Not a valid mask: \(reason)")
        } catch .exceedsLimits(let reason) {
            throw CommandError(.invalidEdit, "Over the limits: \(reason)")
        }
        if creating, !MaskLimits.allows(local) {
            throw CommandError(.invalidEdit, "Over the limits")
        }
        adjustments.local = local
        let after = adjustments.editStack
        let dryRun = invocation.arguments.flag("dryRun")
        let changed = after != before
        if changed, !dryRun {
            // The result and the stack naming it in one transaction, so no
            // cleanup can come between them (code review C4).
            try await library.catalog.setEditStacks([id: after], historyLabel: EditHistory.maskCommandLabel, at: Date(),
                                                    byteBudget: EditHistory.maxBytes,
                                                    storing: detected?.raster.map { [$0] } ?? [])
        }
        var known = try await results(of: local, in: library.catalog)
        if let raster = detected?.raster { known[raster.digest] = raster.instances }
        let cameraStates = try await cameraStates(of: local, invocation)
        var out: [String: JSONValue] = [
            "versionID": JSONValue(id), "masks": masksJSON(local, results: known, camera: cameraStates),
            "editStack": try JSONValue(encoding: after),
            "renderHash": .string(after.renderHash), "changed": .bool(changed), "written": .bool(changed && !dryRun),
            "dryRun": .bool(dryRun),
        ]
        if let detected { out["detection"] = detected.json }
        if let camera { out["camera"] = camera }
        return .object(out)
    }

    // MARK: Camera mattes (issue #332)

    /// The version's master, which must be there to read its camera data.
    static func master(_ invocation: CommandInvocation, shape: String) async throws -> URL {
        let library = try invocation.environment.openLibrary(invocation.arguments)
        let id = Int64(invocation.arguments.integer("version") ?? 0)
        guard let details = try await library.catalog.details(forVersion: id) else {
            throw CommandError(.versionNotFound, "No version \(id)")
        }
        let source = details.volume.url(forRelativePath: details.image.relativePath)
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw CommandError(.fileNotFound, "--shape \(shape) reads the original; no file at \(source.path)")
        }
        return source
    }

    /// The camera data of `kind` in the version's master for `mask add`
    /// (R8, AC8): its state, or a clear error when the photo doesn't have it.
    static func camera(_ kind: CameraMatteKind, _ invocation: CommandInvocation) async throws -> JSONValue {
        let source = try await master(invocation, shape: kind.rawValue)
        let survey = CameraMattes.survey(source)
        let lookup = survey[kind] ?? .absent
        switch lookup {
        case .found, .empty:
            return ["kind": .string(kind.rawValue), "state": .string(lookup.state.rawValue)]
        case .unreadable(let failure):
            throw CommandError(.failed, "The camera data in \(source.lastPathComponent) could not be read (\(failure))")
        case .absent:
            let has = CameraMatteKind.allCases.filter { survey[$0]?.isOffered == true }.map(\.rawValue)
            throw CommandError(.invalidValue, "This photo has no camera data for \(cameraNoun(kind)). "
                               + (has.isEmpty ? "It has none." : "It has: \(has.joined(separator: ", "))."))
        }
    }

    /// The kind as a word in a sentence (design §11).
    static func cameraNoun(_ kind: CameraMatteKind) -> String {
        switch kind {
        case .portrait: "the portrait subject"
        case .skin: "skin"
        case .hair: "hair"
        case .teeth: "teeth"
        case .glasses: "glasses"
        }
    }

    /// The state of every camera kind `local` uses, read from the master
    /// (`found`, `empty`, `absent`, `unreadable`); empty when none is used.
    /// A master that isn't there reads as unreadable.
    static func cameraStates(of local: LocalAdjustments, _ invocation: CommandInvocation) async throws
        -> [CameraMatteKind: CameraMatteState] {
        let used = Set(local.masks.flatMap(\.components).compactMap(\.shape.cameraMatte))
        guard !used.isEmpty else { return [:] }
        let library = try invocation.environment.openLibrary(invocation.arguments)
        let id = Int64(invocation.arguments.integer("version") ?? 0)
        guard let details = try await library.catalog.details(forVersion: id) else { return [:] }
        let source = details.volume.url(forRelativePath: details.image.relativePath)
        return CameraMattes.survey(source, kinds: CameraMatteKind.allCases.filter(used.contains)).mapValues(\.state)
    }

    // MARK: Detection (issue #88)

    /// A detection for `mask add`: the result to store, or why there is none.
    struct Detected {
        var kind: MaskDetectionKind
        var raster: MaskRaster?
        var failure: MaskDetectionError?

        var state: String {
            switch failure {
            case .unavailable: "unavailable"
            case .failed, .unreadable, .unusableMask: "failed"
            case nil: (raster?.instances ?? 0) > 0 ? "found" : "empty"
            }
        }

        var json: JSONValue {
            var object: [String: JSONValue] = ["kind": .string(kind.rawValue), "state": .string(state)]
            if let raster {
                object["raster"] = .string(raster.digest)
                object["instances"] = JSONValue(raster.instances)
                object["width"] = JSONValue(raster.width)
                object["height"] = JSONValue(raster.height)
            }
            if let failure { object["reason"] = .string(failure.detail) }
            return .object(object)
        }
    }

    /// Looks at the version's master for `kind` (R4). A detection that fails or
    /// can't run here is still a component, with no result (R6).
    static func detect(_ kind: MaskDetectionKind, _ invocation: CommandInvocation) async throws -> Detected {
        let library = try invocation.environment.openLibrary(invocation.arguments)
        let id = Int64(invocation.arguments.integer("version") ?? 0)
        guard let details = try await library.catalog.details(forVersion: id) else {
            throw CommandError(.versionNotFound, "No version \(id)")
        }
        let stack = try details.version.readableEditStack()
        let source = details.volume.url(forRelativePath: details.image.relativePath)
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw CommandError(.fileNotFound, "--shape \(kind.rawValue) looks at the original; no file at \(source.path)")
        }
        do {
            let raster = try await MaskDetectionRun.run(kind, source: source, adjustments: Adjustments(stack: stack),
                                                        engine: RenderEngine(contextCount: 1, name: "command-line"),
                                                        detector: invocation.environment.maskDetector)
            return Detected(kind: kind, raster: raster)
        } catch let failure as MaskDetectionError {
            return Detected(kind: kind, failure: failure)
        }
    }

    /// The instance count of every stored result `local` names; a digest with no row is left out (missing).
    static func results(of local: LocalAdjustments, in catalog: Catalog) async throws -> [String: Int] {
        var found: [String: Int] = [:]
        for digest in local.maskRasterDigests {
            if let raster = try await catalog.maskRaster(digest: digest), MaskRasterStore.entry(raster) != nil {
                found[digest] = raster.instances
            }
        }
        return found
    }

    static func runAdd(_ invocation: CommandInvocation) async throws -> JSONValue {
        let arguments = invocation.arguments
        let shape = arguments.string("shape") ?? ""
        guard MaskShape.names.contains(shape) else {
            throw CommandError(.invalidValue, "--shape must be one of \(MaskShape.names.joined(separator: ", "))")
        }
        var component: [String: EditParameter] = ["shape": .string(shape)]
        var detected: Detected?
        var camera: JSONValue?
        if let kind = CameraMatteKind(rawValue: shape) {
            guard arguments.values["params"] == nil else {
                throw CommandError(.invalidValue, "--shape \(shape) takes no --params: the camera's data decides it")
            }
            camera = try await Self.camera(kind, invocation)
        } else if let kind = MaskDetectionKind(rawValue: shape) {
            guard arguments.values["params"] == nil else {
                throw CommandError(.invalidValue, "--shape \(shape) takes no --params: the photo decides the result")
            }
            let detection = try await detect(kind, invocation)
            if let raster = detection.raster { component["raster"] = .string(raster.digest) }
            detected = detection
        } else if let params = arguments.values["params"] {
            guard case .object(let object) = EditParameter(params) else {
                throw CommandError(.invalidValue, "--params must be a JSON object")
            }
            component.merge(object) { _, new in new }
        }
        if let operation = arguments.string("operation") { component["operation"] = .string(operation) }
        if arguments.flag("invert") { component["invert"] = .bool(true) }
        let settings = try arguments.strings("set").map(parseSetting)
        return try await change(invocation, creating: true, detected: detected, camera: camera) { masks throws(CommandError) in
            if let reference = arguments.string("mask") {
                let index = try find(reference, in: masks)
                var components: [EditParameter] = []
                if case .list(let existing)? = masks[index]["components"] { components = existing }
                components.append(.object(component))
                masks[index]["components"] = .list(components)
            } else {
                var mask: [String: EditParameter] = ["id": .string(UUID().uuidString), "components": .list([.object(component)])]
                if let name = arguments.string("name") { mask["name"] = .string(name) }
                for (key, value) in settings { try assign(key, value, to: &mask) }
                masks.append(mask)
            }
        }
    }

    static func runSet(_ invocation: CommandInvocation) async throws -> JSONValue {
        let settings = try invocation.arguments.strings("set").map(parseSetting)
        guard !settings.isEmpty else { throw CommandError(.missingArgument, "mask set needs --set name=value") }
        return try await change(invocation, creating: false) { masks throws(CommandError) in
            let index = try find(invocation.arguments.string("mask") ?? "", in: masks)
            for (key, value) in settings { try assign(key, value, to: &masks[index]) }
        }
    }

    static func runRemove(_ invocation: CommandInvocation) async throws -> JSONValue {
        try await change(invocation, creating: false) { masks throws(CommandError) in
            let index = try find(invocation.arguments.string("mask") ?? "", in: masks)
            if let component = invocation.arguments.integer("component") {
                guard case .list(var components)? = masks[index]["components"], components.indices.contains(component) else {
                    throw CommandError(.invalidValue, "No component \(component)")
                }
                components.remove(at: component)
                masks[index]["components"] = components.isEmpty ? nil : .list(components)
            } else {
                masks.remove(at: index)
            }
        }
    }

    // MARK: Helpers

    /// A mask by id, or by its index.
    static func find(_ reference: String, in masks: [[String: EditParameter]]) throws(CommandError) -> Int {
        if let index = masks.firstIndex(where: {
            if case .string(let id)? = $0["id"] { id.caseInsensitiveCompare(reference) == .orderedSame } else { false }
        }) {
            return index
        }
        if let index = Int(reference), masks.indices.contains(index) { return index }
        throw CommandError(.invalidValue, "No mask \(reference)")
    }

    /// `name=value`; the value is JSON when it parses as JSON, text otherwise.
    static func parseSetting(_ text: String) throws(CommandError) -> (String, EditParameter) {
        guard let equals = text.firstIndex(of: "="), equals != text.startIndex else {
            throw CommandError(.invalidValue, "--set takes name=value, not \(text)")
        }
        let key = String(text[..<equals])
        let raw = String(text[text.index(after: equals)...])
        let value = (try? JSONValue.parse(raw)).map(EditParameter.init) ?? .string(raw)
        return (key, value)
    }

    /// Mask keys (`amount`, `name`, `isEnabled`), local values (`exposure`, …),
    /// or `component.K.key`.
    static func assign(_ key: String, _ value: EditParameter, to mask: inout [String: EditParameter]) throws(CommandError) {
        let parts = key.split(separator: ".", maxSplits: 2).map(String.init)
        if parts.count == 3, parts[0] == "component", let index = Int(parts[1]) {
            guard case .list(var components)? = mask["components"], components.indices.contains(index),
                  case .object(var component) = components[index] else {
                throw CommandError(.invalidValue, "No component \(index)")
            }
            component[parts[2]] = value
            components[index] = .object(component)
            mask["components"] = .list(components)
        } else if ["amount", "name", "isEnabled"].contains(key) {
            mask[key] = value
        } else if LocalValues.controls.contains(where: { $0.name == key }) {
            var local: [String: EditParameter] = [:]
            if case .object(let existing)? = mask["adjustments"] { local = existing }
            local[key] = value
            mask["adjustments"] = .object(local)
        } else {
            throw CommandError(.invalidValue, "Unknown mask setting \(key)")
        }
    }

    /// The masks as stored, each detection component with its state
    /// (`found`, `empty`, `failed`, `missing`) and, with a result, its
    /// instances; `results` holds the instance count of each stored result.
    /// Each camera component has its state from `camera` (`found`, `empty`,
    /// `absent`, `unreadable`).
    static func masksJSON(_ local: LocalAdjustments, results: [String: Int] = [:],
                          camera: [CameraMatteKind: CameraMatteState] = [:]) -> JSONValue {
        .array(local.masks.enumerated().map { index, mask in
            var object = JSONValue(EditParameter.object(mask.parameters)).objectValue ?? [:]
            object["index"] = JSONValue(index)
            if case .array(var components)? = object["components"] {
                for (position, component) in mask.components.enumerated() {
                    if let kind = component.shape.cameraMatte, case .object(var listed) = components[position] {
                        listed["state"] = .string((camera[kind] ?? .unreadable).rawValue)
                        components[position] = .object(listed)
                        continue
                    }
                    guard let detection = component.shape.detection,
                          case .object(var listed) = components[position] else { continue }
                    if let digest = detection.raster, let instances = results[digest] {
                        listed["state"] = .string(instances > 0 ? "found" : "empty")
                        listed["instances"] = JSONValue(instances)
                    } else {
                        listed["state"] = .string(detection.raster == nil ? "failed" : "missing")
                    }
                    components[position] = .object(listed)
                }
                object["components"] = .array(components)
            }
            return .object(object)
        })
    }

    /// The local controls, shapes and limits, for `adjustments`.
    static var description: JSONValue {
        func number(_ name: String, _ range: ClosedRange<Double>, _ value: Double?) -> JSONValue {
            ["name": .string(name), "type": "number", "minimum": .number(range.lowerBound),
             "maximum": .number(range.upperBound), "default": value.map(JSONValue.number) ?? .null]
        }
        let coordinate = LinearGradient.coordinateRange
        return [
            "controls": .array(LocalValues.controls.map { number($0.name, $0.range, 0) }),
            "mask": .array([number("amount", Mask.amountRange, 100),
                            ["name": "name", "type": "text", "default": ""],
                            ["name": "isEnabled", "type": "flag", "default": true]]),
            "operations": .array(MaskOperation.allCases.map { .string($0.rawValue) }),
            "shapes": [
                "linear": .array([number("startX", coordinate, nil), number("startY", coordinate, nil),
                                  number("endX", coordinate, nil), number("endY", coordinate, nil),
                                  number("feather", LinearGradient.featherRange, 100)]),
                "radial": .array([number("centerX", coordinate, nil), number("centerY", coordinate, nil),
                                  number("radiusX", RadialGradient.radiusRange, nil),
                                  number("radiusY", RadialGradient.radiusRange, nil),
                                  number("rotation", RadialGradient.rotationRange, 0),
                                  number("feather", RadialGradient.featherRange, 50)]),
                "brush": .array([["name": "strokes", "type": "list", "items": .array([
                    ["name": "points", "type": "points"], number("size", BrushStroke.sizeRange, 0.03),
                    number("feather", BrushStroke.percentRange, 50), number("flow", BrushStroke.flowRange, 100),
                    number("density", BrushStroke.flowRange, 100), ["name": "erase", "type": "flag", "default": false],
                ])]]),
                "luminanceRange": .array([number("lower", LuminanceRange.range, 0.5),
                                          number("upper", LuminanceRange.range, 1),
                                          number("smoothness", LuminanceRange.range, 0.1)]),
                "colorRange": .array([["name": "samples", "type": "list of OkLab [L, a, b]"],
                                      number("tolerance", ColorRange.toleranceRange, 30)]),
                // Found in the photo: no parameters of their own; the stack holds the result's digest.
                "subject": .array([["name": "raster", "type": "digest", "default": .null]]),
                "people": .array([["name": "raster", "type": "digest", "default": .null]]),
                "background": .array([["name": "raster", "type": "digest", "default": .null]]),
                // Recorded by the camera (issue #332): the kind is all the stack holds.
                "cameraPortrait": .array([]), "cameraSkin": .array([]), "cameraHair": .array([]),
                "cameraTeeth": .array([]), "cameraGlasses": .array([]),
            ],
            "limits": ["masks": JSONValue(MaskLimits.masks), "componentsPerMask": JSONValue(MaskLimits.componentsPerMask),
                       "colorSamples": JSONValue(MaskLimits.colorSamples),
                       "brushPointsPerMask": JSONValue(MaskLimits.brushPointsPerMask)],
        ]
    }
}

extension EditParameter {
    /// A JSON value as a parameter (null becomes an empty list, which no reader accepts as a value).
    init(_ json: JSONValue) {
        switch json {
        case .null: self = .list([])
        case .bool(let value): self = .bool(value)
        case .number(let value): self = .number(value)
        case .string(let value): self = .string(value)
        case .array(let values): self = .list(values.map(EditParameter.init))
        case .object(let values): self = .object(values.mapValues(EditParameter.init))
        }
    }
}
