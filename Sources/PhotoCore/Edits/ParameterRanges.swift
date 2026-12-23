import Foundation

extension EditStack {
    /// This stack with each number a module describes brought into its range
    /// (`Adjustments.moduleDescriptions`). For settings from outside the
    /// library only (a shared preset file, issue #401): a stack the catalog
    /// holds is never changed on reading, since that would change how the
    /// photo renders, so `decode` does not do this.
    ///
    /// Only values out of range change. Operations of unknown kinds or newer
    /// versions and parameters without a description stay as they are, as do
    /// masks and spots, which check their own numbers when read.
    func clampedToParameterRanges() -> EditStack {
        var stack = self
        for index in stack.operations.indices where stack.operations[index].kindVersion == 1 {
            guard let module = Adjustments.moduleDescription(stack.operations[index].kind) else { continue }
            for parameter in module.parameters {
                guard let value = stack.operations[index].parameters[parameter.name] else { continue }
                stack.operations[index].parameters[parameter.name] = parameter.type.clamped(value)
            }
        }
        return stack
    }
}

extension AdjustmentParameter.ValueType {
    /// `value` with its numbers in range; a value of another type as it is
    /// (the module's reader leaves it out).
    func clamped(_ value: EditParameter) -> EditParameter {
        func clamp(_ number: Double, _ range: ClosedRange<Double>) -> EditParameter {
            .number(min(max(number, range.lowerBound), range.upperBound))
        }
        switch (self, value) {
        case (.number(let range), .number(let number)):
            return clamp(number, range)
        case (.integer(let range), .number(let number)):
            return clamp(number, Double(range.lowerBound)...Double(range.upperBound))
        case (.points, .list(let items)):
            return .list(items.map { if case .number(let number) = $0 { clamp(number, 0...1) } else { $0 } })
        case (.okLabColor, .list(let items)):
            return .list(items.enumerated().map { index, item in
                if case .number(let number) = item { clamp(number, index == 0 ? 0...1 : -0.5...0.5) } else { item }
            })
        default:
            return value
        }
    }
}
