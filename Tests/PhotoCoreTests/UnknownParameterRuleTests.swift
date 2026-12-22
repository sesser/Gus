import Foundation
import Testing
@testable import PhotoCore

/// The rule every new parameter and module must keep (issue #396). A
/// parameter may be added to an adjustment without a new `kindVersion` only
/// because builds that do not know it write it back. When a test here fails:
///
/// - **a parameter is not known**: add it to the module's
///   `parameterDescriptions` (or, when scripts must not see it, to
///   `Adjustments.knownParameterNames`). Until then the build that writes it
///   also takes it for a later build's, and a reset of it does not stick.
/// - **a module is not covered**: add it to `Adjustments.moduleDescriptions`,
///   which gives it `Adjustments.unknownParameters`, or read it whole and
///   refuse what it does not know (`Adjustments.kindsReadWhole`, as masks do).
@Suite("The rule for new parameters")
struct UnknownParameterRuleTests {
    /// The kind of every adjustment `Adjustments` stores, found by looking at
    /// the type, so a new one cannot be forgotten here.
    static func storedKinds() throws -> Set<EditOperationKind> {
        var kinds = Set<EditOperationKind>()
        for child in Mirror(reflecting: Adjustments()).children {
            let label = try #require(child.label)
            switch child.value {
            case let module as any AdjustmentModule: kinds.insert(type(of: module).kind)
            case is LocalAdjustments: kinds.insert(LocalAdjustments.kind)
            case is Spots: kinds.insert(Spots.kind)
            case is CameraProfileReference: kinds.insert(CameraProfileReference.kind)
            default:
                #expect(["disabled", "preserved", "unknownParameters"].contains(label),
                        "Adjustments.\(label) is stored in a way this test does not know: does it keep a later build's parameters?")
            }
        }
        return kinds
    }

    /// Every module's reader, to see which parameters it asks for.
    static let readers: [EditOperationKind: @Sendable (ParameterValues) -> Void] = [
        Crop.kind: { _ = Crop($0) }, RawDecode.kind: { _ = RawDecode($0) }, LensDistortion.kind: { _ = LensDistortion($0) },
        LensVignetting.kind: { _ = LensVignetting($0) }, ColorAlignment.kind: { _ = ColorAlignment($0) },
        ColorFringes.kind: { _ = ColorFringes($0) }, WhiteBalance.kind: { _ = WhiteBalance($0) },
        Exposure.kind: { _ = Exposure($0) }, Tone.kind: { _ = Tone($0) }, Presence.kind: { _ = Presence($0) },
        ToneCurve.kind: { _ = ToneCurve($0) }, ColorMixer.kind: { _ = ColorMixer($0) },
        BlackAndWhite.kind: { _ = BlackAndWhite($0) }, ColorGrade.kind: { _ = ColorGrade($0) },
        LookTable.kind: { _ = LookTable($0) }, Vignette.kind: { _ = Vignette($0) },
        NoiseReduction.kind: { _ = NoiseReduction($0) }, Sharpen.kind: { _ = Sharpen($0) }, Grain.kind: { _ = Grain($0) },
        HDRChoice.kind: { _ = HDRChoice($0) },
    ]

    @Test("Every adjustment is read value by value, keeping what it does not know, or read whole")
    func everyKindIsCovered() throws {
        let kinds = try Self.storedKinds()
        #expect(Set(Adjustments.knownParameterNames.keys).union(Adjustments.kindsReadWhole) == kinds)
        #expect(Adjustments.kindsReadWhole.isDisjoint(with: Adjustments.knownParameterNames.keys))
        #expect(Set(Self.readers.keys) == Set(Adjustments.knownParameterNames.keys))
    }

    @Test("A parameter this build does not know is written back, or its stack is refused")
    func unknownParametersAreNeverDropped() throws {
        let mask = Mask(components: [], adjustments: LocalValues())
        let spot = Spot(center: MaskPoint(x: 0.2, y: 0.2), size: 0.01, source: MaskPoint(x: 0.3, y: 0.2))
        for kind in try Self.storedKinds() {
            let known: [String: EditParameter] = switch kind {
            case LocalAdjustments.kind: LocalAdjustments(masks: [mask]).parameters
            case Spots.kind: Spots(spots: [spot]).parameters
            case CameraProfileReference.kind: ["identifier": .string("p")]
            default: try UnknownParameterTests.known(kind)
            }
            // The stack reads without the parameter: what follows is about the parameter alone.
            _ = try EditStack.decode(from: EditStack(operations: [EditOperation(kind: kind, parameters: known)]).jsonString())
            let json = try EditStack(operations: [UnknownParameterTests.operation(kind, known)]).jsonString()
            guard let stack = try? EditStack.decode(from: json) else {
                #expect(Adjustments.kindsReadWhole.contains(kind), "\(kind.rawValue)")
                continue
            }
            #expect(Adjustments(stack: stack).editStack.hasSameContent(as: stack), "\(kind.rawValue) lost a parameter")
        }
    }

    @Test("Every parameter a module reads is one it is known to have, and the other way round")
    func everyParameterReadIsKnown() throws {
        for (kind, read) in Self.readers {
            // With every parameter there, so none is skipped for want of another, then with none,
            // so a name read only when another is missing is seen too.
            var values = try UnknownParameterTests.known(kind)
            if kind == RawDecode.kind { values[RawDecode.storedLookParameter] = .string("flat") }
            var asked = Set<String>()
            for stored in [values, [:]] { read(ParameterValues(stored) { asked.insert($0) }) }
            #expect(asked == Adjustments.knownParameterNames[kind], "\(kind.rawValue)")
        }
    }

    @Test("A build does not take its own parameters for a later build's")
    func ownParametersAreNotUnknown() throws {
        for kind in Adjustments.knownParameterNames.keys {
            let values = Adjustments(stack: EditStack(operations: [
                EditOperation(kind: kind, parameters: try UnknownParameterTests.known(kind)),
            ]))
            #expect(values.unknownParameters.isEmpty, "\(kind.rawValue)")
        }
    }
}
