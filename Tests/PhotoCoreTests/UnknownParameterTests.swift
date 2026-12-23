import CoreImage
import Foundation
import Testing
@testable import PhotoCore

/// Parameters a later build stored inside an adjustment this build knows are
/// kept by everything that writes a stack (issue #396): they are not
/// rendered, not reset, not copied to another photo and not lost.
///
/// These tests look only at stored stacks, so they run against any build.
/// `UnknownParameterRuleTests` holds the rule for adjustments still to come.
@Suite("A later build's parameters")
struct UnknownParameterTests {
    /// What a later build might add, one of every type a stack can hold.
    static let later: [String: EditParameter] = [
        "laterAmount": .number(35), "laterIsOn": .bool(true), "laterMode": .string("fine"),
        "laterCurve": .list([0, 0.25, 1, 0.75].map(EditParameter.number)),
        "laterShape": .object(["x": .number(0.5), "tags": .list([.string("a")])]),
    ]

    static func operation(_ kind: EditOperationKind, _ known: [String: EditParameter] = [:],
                          isEnabled: Bool = true) -> EditOperation {
        EditOperation(kind: kind, isEnabled: isEnabled, parameters: known.merging(later) { $1 })
    }

    /// A stack as this build reads it from the catalog.
    static func stored(_ operations: EditOperation...) throws -> EditStack {
        try EditStack.decode(from: EditStack(operations: operations).jsonString())
    }

    /// The later parameters `stack` holds for `kind`.
    static func kept(_ kind: EditOperationKind, in stack: EditStack) -> [String: EditParameter] {
        stack.operations.first { $0.kind == kind }?.parameters.filter { $0.key.hasPrefix("later") } ?? [:]
    }

    static func isOn(_ kind: EditOperationKind, in stack: EditStack) -> Bool? {
        stack.operations.first { $0.kind == kind }?.isEnabled
    }

    /// Every parameter of a module at a value other than its default.
    static func known(_ kind: EditOperationKind) throws -> [String: EditParameter] {
        let module = try #require(Adjustments.moduleDescription(kind))
        return Dictionary(uniqueKeysWithValues: module.parameters.map {
            ($0.name, AdjustmentParameterTests.otherValue($0))
        })
    }

    static let kinds = Adjustments.moduleDescriptions.map(\.kind.rawValue)

    // MARK: Editing

    @Test("Opened and saved, a stack keeps them, its render hash included; so does an edit of another adjustment",
          arguments: kinds)
    func everyKindKeepsThem(name: String) throws {
        let kind = EditOperationKind(rawValue: name)
        for (known, isEnabled) in [(try Self.known(kind), true), (try Self.known(kind), false), ([:], true), ([:], false)] {
            let stack = try Self.stored(Self.operation(kind, known, isEnabled: isEnabled))
            var values = Adjustments(stack: stack)
            #expect(values.editStack.hasSameContent(as: stack))
            #expect(values.editStack.renderHash == stack.renderHash)

            let other: EditOperationKind = kind == Grain.kind ? Vignette.kind : Grain.kind
            if other == Grain.kind { values.grain.strength = 20 } else { values.vignette.amount = 20 }
            values.enableModules(changedFrom: Adjustments(stack: stack))
            #expect(Self.kept(kind, in: values.editStack) == Self.later)
            #expect(Self.isOn(kind, in: values.editStack) == isEnabled)
            #expect(values.editStack.operations.contains { $0.kind == other })
        }
    }

    @Test("Editing another parameter of the same adjustment keeps them, back to its default too")
    func editingTheSameKind() throws {
        var values = Adjustments(stack: try Self.stored(Self.operation("noiseReduction", ["luminance": .number(20)])))
        values.noiseReduction.luminance = 40
        values.noiseReduction.machineLearning = true
        #expect(values.editStack.operations.first?.parameters
                == Self.later.merging(["luminance": .number(40), "machineLearning": .bool(true)]) { $1 })
        // The whole module replaced, as Auto Tone and the pickers do.
        values.noiseReduction = NoiseReduction()
        #expect(values.editStack.operations.first?.parameters == Self.later)
    }

    @Test("Turning a group off and on keeps them, with the group's state")
    func togglingAGroup() throws {
        // Tone holds nothing but a later build's parameters: it goes off and on with Exposure.
        var values = Adjustments(stack: try Self.stored(Self.operation("exposure", ["ev": .number(1)]),
                                                        Self.operation("tone")))
        values.setEnabled(.light, false)
        for kind: EditOperationKind in ["exposure", "tone"] {
            #expect(Self.kept(kind, in: values.editStack) == Self.later)
            #expect(Self.isOn(kind, in: values.editStack) == false)
        }
        // Saved and opened again while off.
        values = Adjustments(stack: values.editStack)
        #expect(!values.isEnabled(.light))
        values.setEnabled(.light, true)
        for kind: EditOperationKind in ["exposure", "tone"] {
            #expect(Self.kept(kind, in: values.editStack) == Self.later)
            #expect(Self.isOn(kind, in: values.editStack) == true)
        }
    }

    // MARK: Reset

    @Test("Resetting a heading keeps them and leaves nothing to reset", arguments: [true, false])
    func resettingAHeading(isEnabled: Bool) throws {
        let before = Adjustments(stack: try Self.stored(
            Self.operation("noiseReduction", ["luminance": .number(20)], isEnabled: isEnabled)))
        #expect(before.isModified(.details))
        var reset = before.resetting(.details)
        // As `AdjustmentEditor.change` and `EditStack.applying` do after every change.
        reset.enableModules(changedFrom: before)
        #expect(reset.editStack.operations.first?.parameters == Self.later)
        // Off stays off: turned on, they would start to apply in the later build.
        #expect(Self.isOn("noiseReduction", in: reset.editStack) == isEnabled)
        // The inspector shows an unedited heading: nothing to reset, no check box, controls not dimmed.
        #expect(!reset.isModified(Adjustments.Section.details) && !reset.isModified(Adjustments.Group.noiseReduction))
        #expect(reset.isEnabled(.noiseReduction) && reset.isDefault)
        // Using a control of the group turns it on, as always.
        var edited = reset
        edited.noiseReduction.luminance = 5
        edited.enableModules(changedFrom: reset)
        #expect(Self.isOn("noiseReduction", in: edited.editStack) == true)
        #expect(Self.kept("noiseReduction", in: edited.editStack) == Self.later)
    }

    @Test("Reset All Adjustments keeps them, as it keeps whole operations of a later build")
    func resettingEverything() throws {
        let future = EditOperation(kind: "futureModule", parameters: ["x": .number(1)])
        let values = Adjustments(stack: try Self.stored(
            Self.operation("crop", ["quarterTurns": .number(1)]), Self.operation("rawDecode", ["look": .string("flat")]),
            Self.operation("tone", ["contrast": .number(20)], isEnabled: false), Self.operation("hdr", ["on": .bool(true)]),
            EditOperation(kind: "grain", parameters: ["strength": .number(10)]), future))
        let reset = values.resettingAll().editStack
        #expect(reset.operations.map(\.kind.rawValue) == ["crop", "rawDecode", "tone", "hdr", "futureModule"])
        #expect(reset.operations.dropLast().allSatisfy { $0.parameters == Self.later })
        #expect(Self.isOn("tone", in: reset) == false && Self.isOn("crop", in: reset) == true)
        #expect(!reset.hdrChoice)
        #expect(reset.operations.last == future)
    }

    // MARK: Copies between photos

    @Test("A paste keeps the target's and brings none of the source's")
    func pasting() throws {
        let source = Adjustments(stack: try Self.stored(
            Self.operation("tone", ["contrast": .number(20)]), Self.operation("sharpen", ["amount": .number(50)]),
            Self.operation("crop", ["angle": .number(2)]), Self.operation("vignette", isEnabled: false)))
        let target = Adjustments(stack: try Self.stored(
            EditOperation(kind: "tone", parameters: ["shadows": .number(5), "laterAmount": .number(1)]),
            EditOperation(kind: "crop", parameters: ["laterAmount": .number(2)]),
            EditOperation(kind: "grain", isEnabled: false, parameters: ["strength": .number(9), "laterAmount": .number(3)])))
        let pasted = source.pasted(onto: target).editStack
        #expect(pasted.operations.map { [$0.kind.rawValue: $0.parameters] } == [
            ["crop": ["angle": .number(2), "laterAmount": .number(2)]],
            ["tone": ["contrast": .number(20), "laterAmount": .number(1)]],
            ["sharpen": ["amount": .number(50)]],
            // Reset by the paste (the source has no grain), so as a reset: still off.
            ["grain": ["laterAmount": .number(3)]],
        ])
        #expect(pasted.operations.map(\.isEnabled) == [true, true, true, false])
    }

    @Test("A preset applied over a photo keeps the photo's and brings none of its own")
    func applyingAPreset() throws {
        let preset = AdjustmentPreset(name: "P", groups: [.light], adjustments: Adjustments(
            stack: try Self.stored(Self.operation("exposure", ["ev": .number(1)]))), keepingStoredDecode: true)
        let photo = Adjustments(stack: try Self.stored(
            EditOperation(kind: "exposure", parameters: ["ev": .number(-1), "laterAmount": .number(1)]),
            Self.operation("tone", ["contrast": .number(20)]), Self.operation("presence", ["clarity": .number(5)])))
        let applied = preset.applied(onto: photo).editStack
        #expect(applied.operations.map(\.parameters) == [
            ["ev": .number(1), "laterAmount": .number(1)], Self.later,
            Self.later.merging(["clarity": .number(5)]) { $1 },
        ])
    }

    @Test("A preset of a later build keeps its own through import, a rename and an export")
    func storedPresets() async throws {
        let settings = try EditStack(operations: [
            Self.operation("rawDecode", ["decoderVersion": .string("7")]),
            Self.operation("tone", ["contrast": .number(20)]), Self.operation("presence", isEnabled: false),
        ]).jsonString()
        let json = #"{"format":"adjustmentPresets","formatVersion":1,"lookTables":[],"presets":[{"name":"Later","settings":"#
            + settings + "}]}"
        func expectKept(_ preset: AdjustmentPreset, _ step: Comment) {
            let stack = preset.adjustments.editStack
            for kind: EditOperationKind in ["rawDecode", "tone", "presence"] {
                #expect(Self.kept(kind, in: stack) == Self.later, step)
            }
            #expect(Self.isOn("presence", in: stack) == false, step)
        }
        let catalog = try await CatalogFixture.make().catalog
        let imported = try #require(try PresetFile(data: Data(json.utf8)).adjustmentPresets().first)
        expectKept(imported, "import")
        _ = try await catalog.saveAdjustmentPreset(imported)
        var stored = try #require(try await catalog.adjustmentPresets().first)
        expectKept(stored, "stored")
        stored.name = "Renamed"
        _ = try await catalog.saveAdjustmentPreset(stored)
        let renamed = try #require(try await catalog.adjustmentPresets().first)
        #expect(renamed.name == "Renamed")
        expectKept(renamed, "renamed")
        try await RepositoryFiles.withTemporaryDirectory { folder in
            let file = PresetFile(presets: [renamed], store: LookTableStore(directory: folder))
            expectKept(try #require(try PresetFile(data: file.data()).adjustmentPresets().first), "export")
        }
    }

    // MARK: The catalog

    @Test("A batch change, its undo and a History entry keep them in the catalog")
    func batchUndoAndHistory() async throws {
        let (fixture, id) = try await StoredLookTests.oneVersion()
        let catalog = fixture.catalog
        func stored() async throws -> EditStack {
            try #require(try await catalog.version(id: id)).decodedEditStack()
        }
        let opened = try Self.stored(Self.operation("tone", ["contrast": .number(20)]))
        try await catalog.setEditStack(opened, forVersion: id, historyLabel: "Later build")
        let change = try await catalog.changeEditStacks(ofVersions: [id], historyLabel: "Tone") { values in
            var next = values
            next.tone.contrast = 50
            next.grain.strength = 10
            return next
        }
        #expect(Self.kept("tone", in: try await stored()) == Self.later)
        try await catalog.setEditStacks(change.before, historyLabel: "Undo Tone")
        #expect(try await stored().hasSameContent(as: opened))
        try await catalog.setEditStacks(change.after, historyLabel: "Redo Tone")
        #expect(Self.kept("tone", in: try await stored()) == Self.later)
        let oldest = try #require(try await catalog.editHistory(forVersion: id).last)
        let entry = try #require(try await catalog.editHistoryStack(entryID: oldest.id, forVersion: id))
        #expect(entry.hasSameContent(as: opened))
    }

    // MARK: photocli

    @Test("photocli develop keeps them: --set, and --reset of a parameter, a module and everything")
    func develop() async throws {
        try await CommandTests.withLibrary { library in
            let id = library.versionIDs[0]
            let catalog = try Catalog.open(at: library.locations.catalogFileURL)
            let future = EditOperation(kind: "futureModule", parameters: ["x": .number(1)])
            let before = try Self.stored(Self.operation("tone", ["contrast": .number(20), "shadows": .number(5)]),
                                         Self.operation("grain", ["strength": .number(10)], isEnabled: false), future)
            for (arguments, known) in [
                (["--set", "tone.contrast=30"], ["contrast": EditParameter.number(30), "shadows": .number(5)]),
                (["--reset", "tone.contrast"], ["shadows": .number(5)]),
                (["--reset", "tone"], [:]),
                (["--reset", "all"], [:]),
                (["--reset", "all", "--set", "tone.contrast=30"], ["contrast": .number(30)]),
            ] {
                try await catalog.setEditStack(before, forVersion: id, historyLabel: "Later build")
                let result = await library.cli.run(["develop", "--version", String(id)] + arguments
                                                   + ["--library-root", library.root.path])
                #expect(result.exitCode == 0, "\(result.standardError)")
                let after = try #require(try await catalog.version(id: id)).decodedEditStack()
                #expect(after.operations.first { $0.kind == "tone" }?.parameters == Self.later.merging(known) { $1 },
                        "\(arguments)")
                #expect(Self.kept("grain", in: after) == Self.later && Self.isOn("grain", in: after) == false, "\(arguments)")
                #expect(after.operations.last == future, "\(arguments)")
            }
        }
    }

    // MARK: Videos

    @Test("A video's look keeps them while its trim changes; a new look, or none, replaces the look whole")
    func videoLooks() throws {
        let look = EditOperation(kind: "videoLook", parameters: ["source": .string("preset"), "name": .string("Later")])
        let stack = try Self.stored(look, Self.operation("tone", ["contrast": .number(20)]))
        var edits = try VideoEdits(stack: stack)
        edits.trim = VideoTrim(timescale: 600, start: 60)
        #expect(Self.kept("tone", in: edits.editStack) == Self.later)
        #expect(VideoLook.removing(from: stack) == .identity)
        // Nothing of the look is left behind, which would make the video uneditable.
        #expect(try stack.applying([.resetAll]) == .identity)
        #expect(try stack.applying([.reset(kind: "tone", parameter: "contrast")]).operations.count == 2)
    }

    @Test("photocli develop --reset all keeps a later build's look whole, its modules included, and resets the rest")
    func laterVideoLooks() throws {
        let look = EditOperation(kind: "videoLook", kindVersion: 2, parameters: ["mix": .number(0.5)])
        let modules = [EditOperation(kind: "exposure", parameters: ["ev": .number(1)]),
                       Self.operation("tone", ["contrast": .number(20)]),
                       EditOperation(kind: "blackAndWhite", isEnabled: false, parameters: ["on": .bool(true)]),
                       // Not part of any look this build makes.
                       EditOperation(kind: "vignette", parameters: ["amount": .number(-20)])]
        let trim = EditOperation(kind: "videoTrim", parameters: ["timescale": .number(600), "start": .number(60)])
        let sound = VideoAudio(keepsOriginal: false).operation
        let stack = try EditStack.decode(from: EditStack(operations: [trim, look] + modules + [sound]).jsonString())
        let reset = try stack.applying([.resetAll])
        // The modules come first, as in every stack `Adjustments` writes.
        #expect(reset.hasSameContent(as: EditStack(operations: modules + [look])))
    }

    /// A later build can extend a look and leave its own operation at version 1
    /// (code review C4). Nothing tells which adjustments are the look's, so
    /// it stays with all of them.
    @Test("--reset all keeps a look whole beside an adjustment this build doesn't know",
          arguments: [EditOperation(kind: "haze", parameters: ["amount": .number(10)]),
                      EditOperation(kind: "presence", kindVersion: 2, parameters: ["clarity": .number(10)])])
    func extendedVideoLooks(extension later: EditOperation) throws {
        let look = EditOperation(kind: "videoLook", parameters: ["source": .string("preset"), "name": .string("Later")])
        let tone = EditOperation(kind: "tone", parameters: ["contrast": .number(20)])
        let trim = EditOperation(kind: "videoTrim", parameters: ["timescale": .number(600), "start": .number(60)])
        let stack = try Self.stored(trim, look, tone, later)
        #expect(try stack.applying([.resetAll]).hasSameContent(as: EditStack(operations: [tone, look, later])))
    }

    /// Every mix of a look, adjustments, a later build's adjustments, a trim
    /// and a sound: what `VideoEdits` accepts, read as the later build would
    /// (it knows every operation), it accepts after `--reset all` too, and
    /// nothing this build doesn't know is lost.
    @Test("--reset all never leaves a video an adjustment without its look, or a look without its adjustments")
    func resetAllKeepsVideoStacksValid() throws {
        func versions(_ kind: EditOperationKind, _ parameters: [String: EditParameter]) -> [[EditOperation]] {
            [[], [EditOperation(kind: kind, parameters: parameters)],
             [EditOperation(kind: kind, kindVersion: 2, parameters: ["x": .number(1)])]]
        }
        let looks = versions("videoLook", ["source": .string("preset"), "name": .string("L")])
        let trims = versions("videoTrim", ["timescale": .number(600), "start": .number(60)])
        let sounds = versions("videoAudio", VideoAudio(keepsOriginal: false).operation.parameters)
        let known = [[], [EditOperation(kind: "tone", parameters: ["contrast": .number(20)])],
                     [Self.operation("tone", ["contrast": .number(20)])], [Self.operation("tone")]]
        let later = [[], [EditOperation(kind: "haze", parameters: ["amount": .number(1)])],
                     [EditOperation(kind: "presence", kindVersion: 2, parameters: ["clarity": .number(1)])]]
        let videoKinds: Set<EditOperationKind> = ["videoLook", "videoTrim", "videoAudio"]
        func isValid(_ stack: EditStack) -> Bool {
            stack.operations.contains { $0.kind == "videoLook" } == stack.operations.contains { !videoKinds.contains($0.kind) }
        }
        var checked = 0
        for look in looks { for trim in trims { for sound in sounds { for module in known { for extra in later {
            let stack = try EditStack.decode(from: EditStack(operations: trim + look + module + extra + sound).jsonString())
            let reset = try stack.applying([.resetAll])
            let kept = Set(reset.operations.map(\.id)), names = stack.operations.map { "\($0.kind.rawValue) \($0.kindVersion)" }
            // Operations of adjustments get new ids; those this build does not know keep theirs.
            for operation in stack.operations where operation.kindVersion == 2 || operation.kind == "haze" {
                #expect(kept.contains(operation.id), "\(names) lost \(operation.kind.rawValue)")
            }
            guard isValid(stack) else { continue }
            checked += 1
            #expect(isValid(reset), "\(names) became \(reset.operations.map(\.kind.rawValue))")
            if extra.isEmpty, (look + trim + sound).allSatisfy({ $0.kindVersion == 1 }), !(look + trim + sound).isEmpty {
                #expect(reset == .identity, "\(names)")
            }
        } } } } }
        #expect(checked > 100)
    }

    @Test("A reset with nothing to reset leaves the stored stack as it is, order, ids and render hash")
    func resettingNothing() async throws {
        let look = EditOperation(kind: "videoLook", kindVersion: 2, parameters: ["mix": .number(0.5)])
        let future = EditOperation(kind: "futureModule", parameters: ["x": .number(1)])
        // In an order this build would not write.
        for stack in [try Self.stored(look, EditOperation(kind: "exposure", parameters: ["ev": .number(1)])),
                      try Self.stored(future, Self.operation("tone"), Self.operation("exposure", isEnabled: false))] {
            #expect(try stack.applying([.resetAll]) == stack)
            #expect(try stack.applying([.reset(kind: "grain", parameter: nil), .reset(kind: "tone", parameter: "contrast")]) == stack)
        }
        // The grid's Reset All Adjustments, over photos with and without something to reset.
        let (fixture, id) = try await StoredLookTests.oneVersion()
        let stack = try Self.stored(future, Self.operation("tone"))
        try await fixture.catalog.setEditStack(stack, forVersion: id, historyLabel: "Later build")
        _ = try await fixture.catalog.changeEditStacks(ofVersions: [id], historyLabel: "Reset") { $0.resettingAll() }
        let version = try #require(try await fixture.catalog.version(id: id))
        #expect(try version.decodedEditStack() == stack && version.editStackHash == stack.renderHash)
        let photo = BatchEdit.stackChange(videos: [], video: { $0 }, photo: { $1.resettingAll() })
        #expect(photo(id, stack) == stack)
    }

    // MARK: Turning on by a value

    @Test("After a reset, setting the value a turned-off module had turns it on, as setting any other does",
          arguments: [AdjustmentEdit.resetAll, .reset(kind: "tone", parameter: nil)])
    func settingTheSameValueAfterAReset(reset: AdjustmentEdit) throws {
        let set = AdjustmentEdit.set(kind: "tone", parameter: "contrast", value: "20")
        for off in [Self.operation("tone", ["contrast": .number(20)], isEnabled: false),
                    EditOperation(kind: "tone", isEnabled: false, parameters: ["contrast": .number(20)])] {
            let stack = try Self.stored(off)
            let after = try stack.applying([reset, set])
            #expect(after.operations.map(\.isEnabled) == [true] && after.operations.first?.parameters == off.parameters)
            // A reset alone turns nothing on.
            #expect(try stack.applying([reset]).operations.allSatisfy { !$0.isEnabled })
        }
    }

    /// An old machine learning decoder choice reads as machine learning on (code review C5).
    @Test("With an old machine learning decoder choice too, a value set after a reset turns its module on, and a reset alone doesn't")
    func settingAfterAResetWithAnOldDecoderChoice() throws {
        let old = EditOperation(kind: "rawDecode", parameters: ["decoderVersion": .string("9")])
        let off = EditOperation(kind: "noiseReduction", isEnabled: false, parameters: ["color": .number(37.5)])
        let stack = try Self.stored(old, off)
        for set in ["noiseReduction.machineLearning=true", "rawDecode.decoderVersion=9"] {
            let after = try stack.applying([.reset(kind: "noiseReduction", parameter: nil), try AdjustmentEdit.parseSet(set)])
            #expect(after.operations.map(\.parameters) == [["machineLearning": .bool(true)]], "\(set)")
            #expect(after.operations.map(\.isEnabled) == [true], "\(set)")
        }
        // Resetting the decoder choice leaves Noise Reduction off.
        let reset = try stack.applying([.reset(kind: "rawDecode", parameter: nil)])
        #expect(reset.hasSameContent(as: EditStack(operations: [off])))
    }

    // MARK: Rendering

    @Test("They render nothing: alone, the picture is the original; beside a value, that value's")
    func rendering() throws {
        let renderer = AdjustmentRenderer()
        let context = RenderContext(scale: 1, isRaw: false)
        let image = CIImage(color: CIColor(red: 0.2, green: 0.4, blue: 0.6)).cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8))
        for isEnabled in [true, false] {
            let alone = try Self.stored(Self.operation("tone", isEnabled: isEnabled))
            #expect(try renderer.apply(alone, to: image, context: context) === image)
            #expect(renderer.preservesExtendedRange(alone) && renderer.decodeSettings(for: alone) == .none)
        }
        let beside = Adjustments(stack: try Self.stored(Self.operation("exposure", ["ev": .number(1)])))
        var plain = Adjustments()
        plain.exposure.ev = 1
        let engine = RenderEngine(contextCount: 1, name: "unknown-parameters")
        let samples = try [beside, plain].map {
            try #require(PixelSample(renderer.render($0, to: image, context: context), engine: engine)).rgba
        }
        #expect(samples[0] == samples[1])
    }
}
