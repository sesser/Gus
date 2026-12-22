import Foundation

/// Changes to single parameters of an edit stack, checked against
/// `Adjustments.moduleDescriptions`, as scripts make them. Values go through
/// `Adjustments`, so defaults are left out exactly as when the app saves.
public enum AdjustmentEdit: Hashable, Sendable {
    /// `kind.parameter=value`, the value given as text.
    case set(kind: EditOperationKind, parameter: String, value: String)
    /// One parameter back to its default, or the whole module when
    /// `parameter` is nil. A later build's parameters in the module stay.
    case reset(kind: EditOperationKind, parameter: String?)
    /// Every module back to its default: the original. What this build does
    /// not understand stays (`EditStack.unknownContent`), as in the app.
    case resetAll

    public enum Failure: Error, Hashable, Sendable {
        case malformed(String)
        case unknownModule(String)
        case unknownParameter(kind: String, parameter: String)
        case invalidValue(kind: String, parameter: String, reason: String)
        /// The module ignored the value, for example one edge of a crop without the others.
        case noEffect(kind: String, parameter: String)
    }

    /// Parses `kind.parameter=value`.
    public static func parseSet(_ text: String) throws(Failure) -> AdjustmentEdit {
        guard let equals = text.firstIndex(of: "="), let dot = text[..<equals].firstIndex(of: ".") else {
            throw .malformed(text)
        }
        let kind = String(text[..<dot])
        let parameter = String(text[text.index(after: dot)..<equals])
        guard !kind.isEmpty, !parameter.isEmpty else { throw .malformed(text) }
        return .set(kind: EditOperationKind(rawValue: kind), parameter: parameter,
                    value: String(text[text.index(after: equals)...]))
    }

    /// Parses `kind.parameter`, `kind` or `all`.
    public static func parseReset(_ text: String) throws(Failure) -> AdjustmentEdit {
        if text == "all" { return .resetAll }
        let parts = text.split(separator: ".", maxSplits: 1).map(String.init)
        guard let kind = parts.first, !kind.isEmpty else { throw .malformed(text) }
        return .reset(kind: EditOperationKind(rawValue: kind), parameter: parts.count > 1 ? parts[1] : nil)
    }

    /// The typed value of `text` for `parameter` of `kind`.
    public static func value(_ text: String, for parameter: AdjustmentParameter,
                             of kind: EditOperationKind) throws(Failure) -> EditParameter {
        switch value(text, for: parameter) {
        case .success(let value): value
        case .failure(let failure): throw .invalidValue(kind: kind.rawValue, parameter: parameter.name,
                                                        reason: failure.reason)
        }
    }

    private struct InvalidValue: Error {
        var reason: String
        init(_ reason: String) { self.reason = reason }
    }

    private static func value(_ text: String, for parameter: AdjustmentParameter) -> Result<EditParameter, InvalidValue> {
        switch parameter.type {
        case .integer(let range):
            guard let number = Int(text) else { return .failure(InvalidValue("not a whole number: \(text)")) }
            guard range.contains(number) else {
                return .failure(InvalidValue("\(number) is outside \(range.lowerBound) … \(range.upperBound)"))
            }
            return .success(.number(Double(number)))
        case .number(let range):
            guard let number = Double(text), number.isFinite else {
                return .failure(InvalidValue("not a number: \(text)"))
            }
            guard range.contains(number) else {
                return .failure(InvalidValue("\(number) is outside \(range.lowerBound) … \(range.upperBound)"))
            }
            return .success(.number(number))
        case .choice(let choices):
            guard choices.contains(text) else {
                return .failure(InvalidValue("one of \(choices.joined(separator: ", "))"))
            }
            return .success(.string(text))
        case .text:
            return .success(.string(text))
        case .points:
            let items = text.split(separator: ",")
            let values = items.compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            guard values.count == items.count, values.count >= 4, values.count.isMultiple(of: 2),
                  values.allSatisfy({ (0...1).contains($0) })
            else { return .failure(InvalidValue("a list x0,y0,x1,y1,… of at least two points, each 0 … 1")) }
            return .success(.list(values.map(EditParameter.number)))
        case .okLabColor:
            if let listed = CommonFringeColor(name: text) {
                let color = listed.color
                return .success(.list([.number(color.x), .number(color.y), .number(color.z)]))
            }
            let values = text.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            guard values.count == 3, (0...1).contains(values[0]), (-0.5...0.5).contains(values[1]),
                  (-0.5...0.5).contains(values[2])
            else {
                let names = CommonFringeColor.allCases.map(\.rawValue).joined(separator: ", ")
                return .failure(InvalidValue("an OkLab color L,a,b (L 0 … 1, a and b −0.5 … 0.5) or one of \(names)"))
            }
            return .success(.list(values.map(EditParameter.number)))
        case .boolean:
            switch text {
            case "true": return .success(.bool(true))
            case "false": return .success(.bool(false))
            default: return .failure(InvalidValue("true or false"))
            }
        }
    }
}

extension EditStack {
    /// The stack with `edits` applied in order, normalized once at the end as
    /// the app saves it (so the edges of a crop can be set one at a time).
    /// Changing a module that is turned off turns it back on, as in the app.
    /// Fails when a value set does not end up in the stack (one edge of a
    /// crop without the others).
    public func applying(_ edits: [AdjustmentEdit]) throws(AdjustmentEdit.Failure) -> EditStack {
        var stack = self
        // What the edits are compared with to turn on the modules they
        // change: this stack after its resets, which turn nothing on.
        var baseline = self
        // Modules reset as a whole, and those of them given a value since:
        // these are turned on, whatever they held before. Not left to the
        // comparison: with an old machine learning decoder choice, Noise
        // Reduction reads as changed or not by `rawDecode`.
        var resetKinds: Set<EditOperationKind> = []
        var setAfterReset: Set<EditOperationKind> = []
        // The last edit of each parameter decides what it should be at the end.
        var expected: [String: (kind: EditOperationKind, name: String, value: EditParameter?)] = [:]
        // The on state of a module that has one (Black & White, Distortion,
        // Lens Vignetting), decided by the edits alone (whatever the photo
        // held before): `on` set or reset by name wins, otherwise another of
        // its values set means on. A reset of the module (or of everything)
        // forgets both.
        var explicitOn: [EditOperationKind: Bool] = [:]
        var setsValue: Set<EditOperationKind> = []
        for edit in edits {
            switch edit {
            case .resetAll:
                stack = stack.unknownContent
                baseline = stack
                resetKinds = Set(Adjustments.knownParameterNames.keys)
                setAfterReset = []
                expected = [:]
                explicitOn = [:]
                setsValue = []
            case .reset(let kind, let name):
                guard let module = Adjustments.moduleDescription(kind) else { throw .unknownModule(kind.rawValue) }
                if let name {
                    guard module.parameters.contains(where: { $0.name == name }) else {
                        throw .unknownParameter(kind: kind.rawValue, parameter: name)
                    }
                    stack.changeOperation(kind) { $0[name] = nil }
                    expected["\(kind.rawValue).\(name)"] = nil
                    if Self.switchedKinds.keys.contains(kind), name == "on" { explicitOn[kind] = false }
                } else {
                    stack.resetOperation(kind)
                    baseline.resetOperation(kind)
                    resetKinds.insert(kind)
                    setAfterReset.remove(kind)
                    expected = expected.filter { $0.value.kind != kind }
                    explicitOn[kind] = nil
                    setsValue.remove(kind)
                }
            case .set(let kind, let name, let text):
                guard let module = Adjustments.moduleDescription(kind) else { throw .unknownModule(kind.rawValue) }
                guard let parameter = module.parameters.first(where: { $0.name == name }) else {
                    throw .unknownParameter(kind: kind.rawValue, parameter: name)
                }
                let value = try AdjustmentEdit.value(text, for: parameter, of: kind)
                if kind == RawDecode.kind, name == "decoderVersion",
                   MachineLearningNoiseReduction.isMachineLearningVersion(text) {
                    // One state (ml-denoise PRD R3): the machine learning
                    // decoder is machine learning noise reduction on.
                    stack.changeOperation(kind) { $0[name] = nil }
                    stack.changeOperation(NoiseReduction.kind) { $0["machineLearning"] = .bool(true) }
                    if resetKinds.contains(NoiseReduction.kind) { setAfterReset.insert(NoiseReduction.kind) }
                    expected["\(kind.rawValue).\(name)"] = nil
                    expected["\(NoiseReduction.kind.rawValue).machineLearning"] = (NoiseReduction.kind, "machineLearning",
                                                                                   .bool(true))
                    continue
                }
                stack.changeOperation(kind) { $0[name] = value }
                if resetKinds.contains(kind) { setAfterReset.insert(kind) }
                expected["\(kind.rawValue).\(name)"] = (kind, name, value == parameter.defaultValue ? nil : value)
                if Self.switchedKinds.keys.contains(kind) {
                    if name == "on" { explicitOn[kind] = value == .bool(true) } else { setsValue.insert(kind) }
                }
            }
        }
        var after = Adjustments(stack: stack)
        let storedOn = Self.switchedKinds.mapValues { after.isSwitchedOn($0) }
        after.enableModules(changedFrom: Adjustments(stack: baseline))
        after.enableModules(setAfterReset)
        for (kind, group) in Self.switchedKinds {
            if let on = explicitOn[kind] {
                // `on=true` is the group's Turn On: it also turns a turned-off group back on.
                if on { after.setEnabled(group, true) } else { after.setSwitchedOn(group, false) }
            } else {
                after.setSwitchedOn(group, setsValue.contains(kind) || storedOn[kind] == true)
            }
        }
        for (kind, name, value) in expected.values where after.parameters(of: kind)[name] != value {
            throw .noEffect(kind: kind.rawValue, parameter: name)
        }
        return after.editStack.unlessOnlyReordered(from: self)
    }

    /// What a reset of everything leaves: operations this build does not
    /// understand, and inside the modules it does, the parameters it does not
    /// know (`Adjustments.resettingAll`).
    ///
    /// On a video, the trim, sound and look this build knows go. A look and
    /// its modules are one edit, never stored one without the other
    /// (`VideoEdits`), so the look goes with every module, or stays with
    /// every module. It stays when the stack holds any operation this build
    /// does not understand but a trim or sound: a newer look, or an unknown
    /// or newer module that may be part of it.
    var unknownContent: EditStack {
        let videoKinds: [EditOperationKind: Int] = [VideoTrim.kind: VideoTrim.kindVersion,
                                                    VideoLook.kind: VideoLook.kindVersion,
                                                    VideoAudio.kind: VideoAudio.kindVersion]
        func isUnderstood(_ operation: EditOperation) -> Bool {
            if let version = videoKinds[operation.kind] { return operation.kindVersion == version }
            return operation.kindVersion == 1 && (Adjustments.kindsReadWhole.contains(operation.kind)
                || Adjustments.knownParameterNames[operation.kind] != nil)
        }
        func isTrimOrSound(_ operation: EditOperation) -> Bool {
            operation.kind == VideoTrim.kind || operation.kind == VideoAudio.kind
        }
        let isVideo = operations.contains { videoKinds[$0.kind] != nil }
        let keepsLook = operations.contains { $0.kind == VideoLook.kind }
            && operations.contains { !isUnderstood($0) && !isTrimOrSound($0) }
        return EditStack(operations: operations.compactMap { operation in
            if !isUnderstood(operation) || (keepsLook && !isTrimOrSound(operation)) { return operation }
            if isVideo { return nil }
            var rest = operation
            rest.parameters = Adjustments.unknownParameters(in: operation)
            return rest.parameters.isEmpty ? nil : rest
        })
    }

    /// The modules with an explicit on state, and their groups.
    static let switchedKinds: [EditOperationKind: Adjustments.Group] = [
        BlackAndWhite.kind: .blackAndWhite, LensDistortion.kind: .distortion, LensVignetting.kind: .lensVignetting,
    ]

    /// Puts a module back at its defaults; a later build's parameters stay.
    private mutating func resetOperation(_ kind: EditOperationKind) {
        changeOperation(kind) { parameters in
            parameters = Adjustments.unknownParameters(in: EditOperation(kind: kind, parameters: parameters))
        }
    }

    /// Changes the parameters of the module's operation, adding one when the stack has none.
    private mutating func changeOperation(_ kind: EditOperationKind, _ change: (inout [String: EditParameter]) -> Void) {
        if let index = operations.firstIndex(where: { $0.kind == kind && $0.kindVersion == 1 }) {
            change(&operations[index].parameters)
        } else {
            var parameters: [String: EditParameter] = [:]
            change(&parameters)
            operations.append(EditOperation(kind: kind, parameters: parameters))
        }
    }
}

extension Adjustments {
    /// The on state of a group whose module has one (`EditStack.switchedKinds`).
    func isSwitchedOn(_ group: Group) -> Bool {
        switch group {
        case .blackAndWhite: blackAndWhite.isOn
        case .distortion: distortion.isOn
        case .lensVignetting: lensVignetting.isOn
        default: false
        }
    }

    mutating func setSwitchedOn(_ group: Group, _ isOn: Bool) {
        switch group {
        case .blackAndWhite: blackAndWhite.isOn = isOn
        case .distortion: distortion.isOn = isOn
        case .lensVignetting: lensVignetting.isOn = isOn
        default: break
        }
    }
}
