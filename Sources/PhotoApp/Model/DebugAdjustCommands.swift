#if DEBUG_SCRIPT
import AppKit
import PhotoCore

/// The debug script's commands for the Adjust tab:
///
///     adjust <name> <value>     (exposure, contrast, highlights, shadows, whites, blacks,
///                               clarity, dehaze, vibrance, saturation, temperature, tint,
///                               warmth, shift, amount, radius, detail, masking,
///                               luminance-nr, color-nr, balance, blending, intensity,
///                               vignette, vignette-size, roundness, grain, grain-shadows,
///                               grain-midtones, grain-highlights, roughness, grain-color, grain-size)
///     adjust lutspace srgb|displayP3|adobeRGB|proPhoto
///     adjust off|on <group>     (whiteBalance, light, presence, toneCurve, sharpening,
///                               noiseReduction, colorMixer, colorGrade, lookTable, vignette, grain)
///     adjust wb <preset>        (stores the mode as a paste would, whatever the file)
///     adjust wb pick <preset>   (as the Mode pop-up does: the group's own rule for this photo)
///     adjust curve rgb|red|green|blue <x,y> <x,y> …
///     adjust grade shadows|midtones|highlights <hue> <amount> [<luminance>]
///     adjust mix red|orange|yellow|green|aqua|blue|purple|magenta <hue> <saturation> <luminance>
///     adjust auto tone|wb       (waits for the measurement; any word but wb is Auto Tone)
///     adjust bw …               (Black & White; see DebugBlackAndWhiteCommands)
///     adjust reset all|develop|tone|details|colorMixer|colorGrading|effects
///     adjust crop begin|done|cancel|reset|show   (begin waits for the crop frame)
///     adjust crop rect <x> <y> <width> <height>  (unit coordinates of the turned frame)
///     adjust crop angle <degrees> | turn left|right | aspect free|square|threeTwo|fourThree|sixteenNine
///     adjust mask add linear|radial|brush|luminanceRange|colorRange   (a new mask, selected)
///     adjust mask component <shape> add|subtract|intersect           (into the selected mask)
///     adjust mask select <index>|none    adjust mask overlay on|off    adjust mask remove
///     adjust mask enable on|off           (the selected mask's check box)
///     adjust mask set <control> <value>  (exposure … sharpen, amount; the selected mask)
///     adjust mask brush <x0> <y0> <x1> <y1> …   (one stroke; unit coordinates of the photo on screen)
///     adjust mask sample <x> <y>          (adds the color there to the selected color range)
///     adjust mask brushsize <percent of the long edge>   adjust mask erase on|off
///     adjust mask invert <n> | operation <n> add|subtract|intersect | removecomponent <n>   (the selected mask's
///                               component n, as its row's controls)    adjust mask move -1|1   (Move Up / Down)
///     adjust mask detect|detectcomponent|detector|update|cancel|raster …   (detections; see DebugMaskDetectionCommands)
///     adjust fringe pick 1|2 <x> <y>   (picks at unit coordinates of the photo on screen through a
///                               click's path: the pixel rule, refusal; waits for the save)
///     adjust fringe fill 1|2 purple|green    adjust fringe clear 1|2    adjust fringe tolerance 1|2 <value>
///     adjust align auto on|off  (waits for the measurement)   adjust align redcyan|blueyellow <value>
///     adjust scrub <name> <from> <to> <steps> [ms-per-step] [hold]   (a drag: value-changing steps, then a commit,
///                                unless hold; name as above, temperature, luminance-nr, or mask:<control> for the
///                                selected mask's local control)
///     original on|off           tab info|adjust          print adjustments
@MainActor
enum DebugAdjustCommands {
    static let numbers: [String: WritableKeyPath<Adjustments, Double>] = [
        "exposure": \.exposure.ev,
        "contrast": \.tone.contrast, "highlights": \.tone.highlights, "shadows": \.tone.shadows,
        "whites": \.tone.whites, "blacks": \.tone.blacks,
        "clarity": \.presence.clarity, "dehaze": \.presence.dehaze,
        "vibrance": \.presence.vibrance, "saturation": \.presence.saturation,
        "warmth": \.whiteBalance.relativeTemperature, "shift": \.whiteBalance.relativeTint,
        "amount": \.sharpen.amount, "radius": \.sharpen.radius, "detail": \.sharpen.detail, "masking": \.sharpen.masking,
        "balance": \.colorGrade.balance, "blending": \.colorGrade.blending, "intensity": \.lookTable.intensity,
        "vignette": \.vignette.amount, "vignette-size": \.vignette.size, "roundness": \.vignette.roundness,
        "grain": \.grain.strength, "grain-shadows": \.grain.shadows, "grain-midtones": \.grain.midtones,
        "grain-highlights": \.grain.highlights, "roughness": \.grain.roughness, "grain-color": \.grain.color,
        "grain-size": \.grain.size,
    ]

    static func run(_ words: [String], editor: AdjustmentEditor) async {
        guard let name = words.first else { return }
        let arguments = Array(words.dropFirst())
        let value = Double(arguments.first ?? "")
        let actionName = "Debug \(name)"
        switch name {
        case "scrub":
            await scrub(arguments, editor: editor)
        case "auto":
            if arguments.first == "wb" { editor.autoWhiteBalance() } else { editor.autoTone() }
            try? await Task.sleep(for: .milliseconds(50))
            while editor.isMeasuring { try? await Task.sleep(for: .milliseconds(50)) }
        case "reset":
            if let section = Adjustments.Section(rawValue: arguments.first ?? "") {
                editor.reset(section)
            } else {
                editor.resetAll()
            }
        case "off", "on":
            guard let group = Adjustments.Group(rawValue: arguments.first ?? "") else { break }
            editor.setEnabled(group, name == "on")
        case "lutspace":
            let space = LookTable.ColorSpace(rawValue: arguments.first ?? "") ?? .sRGB
            editor.change(actionName, phase: .committed) { $0.lookTable.colorSpace = space }
        case "wb":
            if arguments.first == "pick" {
                // The Mode pop-up's rule (`WhiteBalanceControls.picking`); Auto measures.
                let preset = WhiteBalance.Preset(rawValue: arguments.dropFirst().first ?? "") ?? .asShot
                let controls = editor.whiteBalanceControls
                if preset == .auto, controls != .unavailable {
                    editor.autoWhiteBalance()
                    try? await Task.sleep(for: .milliseconds(50))
                    while editor.isMeasuring { try? await Task.sleep(for: .milliseconds(50)) }
                } else if let picked = controls.picking(preset, from: editor.adjustments.whiteBalance) {
                    editor.change(String(localized: "White Balance"), phase: .committed) { $0.whiteBalance = picked }
                } else {
                    print("debug-script: adjust wb pick \(preset.rawValue) changes nothing here")
                }
                break
            }
            let preset = WhiteBalance.Preset(rawValue: arguments.first ?? "") ?? .asShot
            editor.change(actionName, phase: .committed) { $0.whiteBalance = .raw(preset) }
        case "temperature", "tint":
            guard let value else { break }
            // As the sliders: the other value starts from as shot, by either decoder.
            let asShot = editor.whiteBalanceControls.asShot
            editor.change(actionName, phase: .committed) {
                $0.whiteBalance.preset = .custom
                $0.whiteBalance.temperature = name == "temperature" ? value : $0.whiteBalance.temperature ?? asShot?.kelvin
                $0.whiteBalance.tint = name == "tint" ? value : $0.whiteBalance.tint ?? asShot?.tint
            }
        case "luminance-nr":
            editor.change(actionName, phase: .committed) { $0.noiseReduction.luminance = value }
        case "color-nr":
            editor.change(actionName, phase: .committed) { $0.noiseReduction.color = value }
        case "mix":
            guard let band = ColorMixer.Band(rawValue: arguments.first ?? "") else { break }
            let values = arguments.dropFirst().compactMap(Double.init)
            guard values.count == 3 else { break }
            editor.change(actionName, phase: .committed) {
                $0.colorMixer[band] = .init(hue: values[0], saturation: values[1], luminance: values[2])
            }
        case "curve":
            guard let channel = ToneCurve.Channel(rawValue: arguments.first ?? "") else { break }
            let points = arguments.dropFirst().compactMap { pair -> CurvePoint? in
                let parts = pair.split(separator: ",").compactMap { Double($0) }
                return parts.count == 2 ? CurvePoint(x: parts[0], y: parts[1]) : nil
            }
            editor.change(actionName, phase: .committed) { $0.toneCurve[channel] = points }
        case "fringe", "align":
            await DebugLensCommands.adjust(name, arguments, editor: editor)
        case "bw":
            DebugBlackAndWhiteCommands.run(arguments, editor: editor)
        case "crop":
            await runCrop(arguments, editor: editor)
        case "mask" where DebugMaskDetectionCommands.handles(["mask"] + arguments):
            await DebugMaskDetectionCommands.run(["mask"] + arguments, editor: editor)
        case "mask":
            runMask(arguments, editor: editor)
        case "grade":
            guard let range = ColorGrade.Range(rawValue: arguments.first ?? "") else { break }
            let numbers = arguments.dropFirst().compactMap(Double.init)
            guard numbers.count >= 2 else { break }
            editor.change(actionName, phase: .committed) {
                $0.colorGrade[range] = GradeWheel(hue: numbers[0], amount: numbers[1],
                                                  luminance: numbers.count > 2 ? numbers[2] : 0)
            }
        default:
            guard let keyPath = numbers[name], let value else {
                print("debug-script: unknown adjustment \(name)")
                return
            }
            editor.change(actionName, phase: .committed) { $0[keyPath: keyPath] = value }
        }
    }

    /// A scripted drag: value-changing steps that wait for frames as a real
    /// drag does, then one commit (unless `hold`).
    private static func scrub(_ arguments: [String], editor: AdjustmentEditor) async {
        let numbers = arguments.dropFirst().compactMap(Double.init)
        guard let name = arguments.first, numbers.count >= 3 else {
            print("debug-script: adjust scrub expects <name> <from> <to> <steps> [ms] [hold]")
            return
        }
        let from = numbers[0], to = numbers[1]
        let steps = max(Int(numbers[2]), 1)
        let delay = numbers.count > 3 ? numbers[3] : 16
        let hold = arguments.contains("hold")
        let apply: (Double, EditPhase) -> Void = { value, phase in
            switch name {
            case "temperature":
                editor.change("Debug temperature", phase: phase) {
                    $0.whiteBalance.preset = .custom
                    $0.whiteBalance.temperature = value
                    $0.whiteBalance.tint = $0.whiteBalance.tint ?? editor.whiteBalanceControls.asShot?.tint
                }
            case "luminance-nr":
                editor.change("Debug luminance", phase: phase) { $0.noiseReduction.luminance = value }
            case let local where local.hasPrefix("mask:"):
                guard let control = LocalValues.controls.first(where: { $0.name == local.dropFirst(5) }) else { return }
                editor.setLocal(control.keyPath, value, phase: phase)
            default:
                guard let keyPath = keyPath(named: name) else { return }
                editor.change("Debug \(name)", phase: phase) { $0[keyPath: keyPath] = value }
            }
        }
        for step in 0...steps {
            apply(from + (to - from) * Double(step) / Double(steps), .changing)
            try? await Task.sleep(for: .milliseconds(delay))
        }
        if !hold { apply(to, .committed) }
    }

    private static func keyPath(named name: String) -> WritableKeyPath<Adjustments, Double>? {
        numbers[name]
    }

    private static func runMask(_ arguments: [String], editor: AdjustmentEditor) {
        let rest = Array(arguments.dropFirst())
        let numbers = rest.compactMap(Double.init)
        switch arguments.first {
        case "add":
            if let kind = MaskShapeKind(rawValue: rest.first ?? "") { editor.addMask(kind) }
        case "component":
            if let kind = MaskShapeKind(rawValue: rest.first ?? "") {
                editor.addComponent(kind, operation: MaskOperation(rawValue: rest.dropFirst().first ?? "") ?? .add)
            }
        case "select":
            let masks = editor.adjustments.local.masks
            editor.selectedMaskID = Int(rest.first ?? "").flatMap { masks.indices.contains($0) ? masks[$0].id : nil }
        case "overlay":
            editor.showsMaskOverlay = rest.first == "on"
        case "remove":
            if let id = editor.selectedMaskID { editor.removeMask(id) }
        case "enable":
            // The selected mask's check box.
            if let id = editor.selectedMaskID { editor.setMaskEnabled(id, rest.first != "off") }
        case "set":
            guard let name = rest.first, let value = numbers.first else { break }
            if name == "amount" {
                editor.setMaskAmount(value, phase: .committed)
            } else if let control = LocalValues.controls.first(where: { $0.name == name }) {
                editor.setLocal(control.keyPath, value, phase: .committed)
            }
        case "brush":
            let points = stride(from: 0, to: numbers.count - 1, by: 2).map { CGPoint(x: numbers[$0], y: numbers[$0 + 1]) }
            guard let first = points.first, let last = points.last else { break }
            editor.isBrushing = true
            editor.beginStroke(at: first)
            for point in points.dropFirst().dropLast() { editor.continueStroke(to: point) }
            editor.continueStroke(to: last, finished: true)
        case "sample":
            if numbers.count >= 2 { editor.sampleColor(at: CGPoint(x: numbers[0], y: numbers[1])) }
        case "brushsize":
            if let value = numbers.first { editor.brushTemplate.size = value / 100 }
        case "erase":
            editor.brushTemplate.erase = rest.first == "on"
        case "invert":
            // The selected mask's component n's Invert button.
            if let index = Int(rest.first ?? "") {
                editor.setComponent(index, String(localized: "Invert"), phase: .committed) { $0.invert.toggle() }
            }
        case "operation":
            // The selected mask's component n's operation pop-up.
            if let index = Int(rest.first ?? ""), let operation = MaskOperation(rawValue: rest.dropFirst().first ?? "") {
                editor.setComponent(index, String(localized: "Mask Operation"), phase: .committed) { $0.operation = operation }
            }
        case "removecomponent":
            if let index = Int(rest.first ?? "") { editor.removeComponent(index) }
        case "move":
            // The selected mask's ⋯ Move Up (-1) or Move Down (1).
            if let id = editor.selectedMaskID, let offset = Int(rest.first ?? "") { editor.moveMask(id, by: offset) }
        default:
            print("debug-script: unknown mask command \(arguments.joined(separator: " "))")
        }
        print("debug-script: masks \(editor.adjustments.local.masks.count), selected "
              + "\(editor.selectedMask?.name ?? "none"), components \(editor.selectedMask?.components.count ?? 0)")
    }

    private static func runCrop(_ arguments: [String], editor: AdjustmentEditor) async {
        let numbers = arguments.dropFirst().compactMap(Double.init)
        switch arguments.first {
        case "begin":
            editor.beginCrop()
            for _ in 0..<200 where editor.cropSession == nil {
                try? await Task.sleep(for: .milliseconds(50))
            }
        case "done": editor.endCrop(save: true)
        case "cancel": editor.endCrop(save: false)
        case "reset": editor.resetCrop()
        case "rect" where numbers.count == 4:
            editor.setCropRect(CropRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3]))
        case "angle" where numbers.count == 1:
            editor.straighten(numbers[0], phase: .changing)
        case "turn":
            editor.rotate(clockwise: arguments.dropFirst().first != "left")
        case "aspect":
            editor.setCropAspect(CropAspect(rawValue: arguments.dropFirst().first ?? "") ?? .free)
        case "show":
            if let session = editor.cropSession {
                print("debug-script: crop session \(session.crop) aspect \(session.aspect)"
                      + " camera \(session.cameraRect) source \(session.sourceSize)")
            } else {
                print("debug-script: crop none, saved \(editor.adjustments.crop)")
            }
        default:
            print("debug-script: unknown crop command \(arguments.joined(separator: " "))")
        }
    }

    static func printState(_ editor: AdjustmentEditor) {
        let json = (try? editor.adjustments.editStack.jsonString()) ?? "?"
        print("debug-script: adjust state \(editor.state) live \(editor.showsLive) original \(editor.showsOriginal)"
              + " hash \(editor.item?.editStackHash.prefix(12) ?? "-") stack \(json)")
    }
}
#endif
