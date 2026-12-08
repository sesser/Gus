# Camera mattes as masks: design review

Reviewer: apple-ui-designer. Date: 2026-12-07. Issue: #332 (slug `portrait-depth-mattes`), tier hard.
Reviewed against [`design.md`](design.md) (with rulings DQ-1 to DQ-3), the PRD's acceptance criteria (issue body),
`status.md` (debug-script results, M1 to M7) and `docs/USER_GUIDE.md`.

**How this was reviewed.** From code and documents; nothing was built or run. Read:
`Sources/PhotoApp/Model/CameraMatteEditing.swift`, `Views/MasksSection.swift` (`DetectionButton`,
`ComponentRow`, `CameraMatteCaption`, the mask row's Update Detection items), `Views/LibraryCommands.swift`
(New Mask), `Views/LibraryMenuContext.swift`, `Model/ActivityTitle.swift`, `Model/DebugMaskDetectionCommands.swift`,
`Loupe/MaskOverlayView.swift`, `Views/AdjustControls.swift` (`AppKitMenuButton.Entry.header`), the String
Catalog entries, and the guide's "Masks from the camera" and Scripting paragraphs. What the engineer ran in the
debug script (status.md, "Debug-script checks run") is taken as reported, not re-run.

## Verdict

**Pass, with two minor findings and no blockers (F1 closed; F2 waits for the owner's M1).** The built result matches the design: one control (the
existing wand pull-down and Adjust ▸ New Mask) gains a "From the Camera" group that is absent, not dimmed, on
photos without camera data; adding is immediate; the row is the AI row without Update and with a state caption.
The wording is in the String Catalog exactly as designed. What cannot be judged from code (the menu-bar header,
caption wrapping, how the edges look) is listed as manual checks, below.

## Design requirements

| # | Requirement | Result | Evidence |
|---|---|---|---|
| C1 | One control: the camera choices are a second group in the existing pull-down (both rows) and Adjust ▸ New Mask; no new button, row or submenu | Pass | `DetectionButton.entries` appends `.separator`, `.header("From the Camera")`, then the kinds; `AppKitMenuButton` and its width are unchanged; `print inspectorwidth` reports `fits` (status.md) |
| C2 | Group absent, not dimmed, without camera data; a kind the photo lacks is absent; no tooltip change | Pass | `cameraKinds.isEmpty` returns the old entries; `availableCameraMattes` is empty while loading, in a raw, or when no kind is Found or Empty; the tooltips switch to the camera strings only when kinds exist (`MasksSection` lines 33 and 315); script: `plain.jpg` and `pair.dng` offer `[]` with the shipped tooltip |
| C3 | Five kinds in fixed order, "Portrait Subject" not "Subject" | Pass | `CameraMatteKind.allCases` order; titles in `CameraMatteEditing.swift`; catalog keys present with the "Camera data kind" comment |
| C4 | Adding is immediate, one undo step and History entry, +0.3 EV for all five, selected, no Detecting line | Pass | `addCameraMask` and `addCameraComponent`: no pending state, `changeMasks(... .committed ...)`, `exposure = 0.3`, `selectedMaskID = mask.id`; undo names "Add Skin Mask" and "Add Skin to Mask" (script) |
| C4 | Overlay flash only for Found, reused AI mechanism | Pass | `if state == .found { flashOverlay(on:) }`; Empty and problem states never flash |
| C4 | Limits: 32 masks, 16 components, dimmed as a whole with the existing tooltips | Pass | The `dimmed:` argument is the AI one (`canDetectMask`, `canDetectComponent`, `maskLimit`, `componentLimit`) |
| C5 | Row: icon, title, operation, Invert, Remove, and a caption in the sliders' slot; no Update | Pass | `ComponentRow.shapeControls` case `.cameraMatte` renders `CameraMatteCaption` (no button); caption at the 22 pt title inset as the AI row |
| C5 | Captions exact; triangle only for Not in the photo and Can't be read; none while Loading | Pass | `CameraMatteText` strings match design §5 character for character; `isProblem` is `absent` or `unreadable`; `state != .loading` gates the view; triangle `accessibilityHidden` |
| C5 | Empty means peak 31 or less (DQ-2) | Pass (code), needs manual check M4 | `emptyLevel = 31` per status.md; tests named there; the real-sample test is env-gated and was run by the engineer |
| C6 | A component with no usable result is skipped, whatever operation and Invert | Pass | Not UI; `CameraMatteRenderingTests.idleComponentsRenderAsWithout` (status.md). The caption says "It selects nothing." |
| C7 | No Update, stored result or refresh for camera components | Pass | `canUpdateDetection(of:)` and `hasDetection` read `shape.detection` only, so a camera-only mask has no Update Detection in its ⋯ and context menus and the Adjust item is dimmed; `ActivityTitle` row only for Can't be read |
| C8 | Offline master: no new state; a photo opened while its volume is away shows the existing "Original Offline" pane; a master that goes away while the photo is open leaves the editor ready and the camera rows read Can't be read | Pass | "Original Offline" pane (RI-2) only for a photo opened offline; for a mid-session loss: the `unreadable` caption on each camera row, the From the Camera group leaves the menus, one `Camera Data “<kind>”` Activity warning, rows back to "From the camera." on remount with no second warning (scripted check C1 in status.md; code review C1 fixed in f525a97 and confirmed); stack not rewritten (`CameraMatteCommandTests`). Corrected 2026-12-07: the first draft of this row and of M7 expected "Original Offline" for the mid-session case, which is not what design §6 specifies or what is built |
| C9 | No shortcuts, no toolbar item, no new menu; Add to Mask inspector-only | Pass | Menu bar items have none; `cameraAction` in the Add to Mask row only |
| C10 | Accessibility: titles read as written; static captions; the add is announced; no color-only state | Pass (code); VoiceOver not checked, by project rule | `AccessibilityText.announce(CameraMatteText.added(...), priority: .medium)`, with the Empty caption appended for Empty; triangle plus sentence |
| §3 | Header over the second group only, absent when no data | Pass | `.header` only inside the `!cameraKinds.isEmpty` branch |
| §3 | A kind with an empty matte is still listed | Pass | `isOffered` is Found or Empty |
| §7 | Camera items follow the AI items' enablement; menu bar kinds read through `LibraryMenuContext` | Pass | `.disabled(!can { $0.canDetectMask })`; `cameraMatteKinds` in the menu context, published through `focusedSceneValue` |
| §7 / DQ-3 | Activity: title `Camera Data “<kind>”`, first line, one of three fixed second lines; once per visit; silent when no component uses it | Pass | `ActivityTitle.cameraData`, `CameraMatteText.couldNotRead` and `detail`; `reportUnreadableCameraMattes` guards `cameraMatteWarned` and only fires for a kind a component uses; the old "form this app" key is gone from the catalog |
| §8 | Menu-bar header as a SwiftUI `Section` inside New Mask | Needs manual check (M1) | Code is as designed; rendering is only visible in the menu bar of a key window (status.md says the script cannot reach it) |
| §9 | Tooltips on photos with camera data; plain strings otherwise | Pass | `newMaskHelp` and `addHelp` in the catalog |
| §10 | Localization keys | Pass | Every row of the table is in `Localizable.xcstrings`, including the ten Add Mask / Add to Mask names, `%@ mask added.`, and `Camera Data “%@”` |
| §11 | Guide terms match the UI | Pass, one gap (F1) | "From the Camera", "Portrait Subject, Skin, Hair, Teeth, Glasses", "From the camera." match the catalog; `photocli` names `cameraPortrait` ... `cameraGlasses` as designed |

### Acceptance criteria the design touches

| AC | Result | Note |
|---|---|---|
| AC2 | Pass | Offered and added in the pull-down and menu (script: `portrait-all`, `portrait-some`); the editing effect is `CameraMatteRenderingTests` |
| AC3 | Pass | No group, no tooltip change on `plain.jpg` and `pair.dng` |
| AC5 | Pass | A photo opened while its volume is away shows the existing "Original Offline" pane; a master lost while the photo is open reads Can't be read on its camera rows (design §6); stack unchanged in both |
| AC8 | Pass | Command-line error and names per design §11; reviewed only through the guide's text |
| AC9 | Pass | `pair.dng` offers nothing, `pair.heic` offers Portrait Subject and Skin |
| AC4, AC6, AC7 | Not a UI review | Rendering; code review and QA own them |

## Findings for the engineer

**F1 (low, user guide). Closed 2026-12-07.** The guide's "Masks from the camera" paragraph now says the same
button in the **Add to Mask** row adds one to the selected mask, and that an unreadable camera mask posts an
Activity warning naming the photo, once each time it is opened; both match the UI and design §7. Original
finding: the "Masks from the camera" paragraph names only "the wand button's menu (and
**Adjust ▸ New Mask**)". The same group is in the **Add to Mask** row's wand button, which the "Masks from
the photo" paragraph says explicitly ("The same button in the **Add to Mask** row adds Subject, People or
Background to the selected mask"). Add one clause ("the same button in the **Add to Mask** row adds one to
the selected mask"). Optional, same paragraph: a sentence that a camera mask the app can't read posts a
warning in Activity, since the guide's Activity text is where a person would look for it. Touches the guide,
so it is a code change (the Help Book is built from it); the placement in `develop`'s restructured guide is
already described in `status.md`.

**F2 (conditional, depends on M1). Open.** `LibraryCommands` puts a `Divider()` immediately before
`Section(CameraMatteText.header)`. If the menu bar draws a separator above a titled Section by itself, the
menu shows two separators in a row; if the header does not render at all, design §8's fallback applies (a
"From the Camera ▸" submenu in the menu bar only). Do nothing until the owner reports M1; then remove the
`Divider()` or switch to the fallback, as M1 shows. I could not verify SwiftUI's behavior here.

No other findings. Nothing in the diff conflicts with the HIG: the group uses a separator and a section header
(Menus: grouping), the pull-down stays a pull-down for adding (Pull-down buttons), items have no icons within
their group (Menus: icons for all or none), and hiding the group is the owner-accepted departure (DQ-1).

## What's working

- The pull-down is unchanged for a photo without camera data: same entries, same tooltip, same width.
- Camera kinds are a separate type, so none can reach the Update or stored-result code; `canUpdateDetection`
  correctly ignores them.
- Captions are statements, not instructions; problems carry a triangle and a sentence.
- The Activity row now names the object (`Camera Data “Skin”`) and the second line names the cause, so the
  list does not hold a bare "Skin".
- The debug script reports each component's state and caption text exactly, and a forced-state override
  that changes captions and menus only, so wording can be diffed against section 5 without a window.

## Manual checks (for a person at the bundled app)

None involve VoiceOver or other macOS versions. The engineer's M1 to M7 are folded in as marked. Use a scratch
library with `photobench mattes` for 2 to 6 and 9 where the real photos are not needed.

| # | Check | From |
|---|---|---|
| M1 | **Menu bar.** On a real iPhone Portrait photo in the loupe, open **Adjust ▸ New Mask**: the "From the Camera" header shows as a non-selectable header over Portrait Subject, Skin, Hair, Teeth, Glasses (only the kinds the photo has), with exactly one separator above it. If the header is missing, doubled or selectable, F2 and the fallback apply. Each kind adds a mask that edits (the effect only where the camera marked). With an AI detection pending the camera items dim with the AI ones. | status M1, design §8 |
| M2 | **No data.** On a camera JPEG and on a raw: the wand pull-down shows only Subject, People, Background; the tooltips are the old ones; Adjust ▸ New Mask has no group. | status M2 |
| M3 | **Pull-down.** The wand pull-down in both the New Mask and Add to Mask rows on a Portrait photo: header, separator, order, items readable; the row does not move its right edge when moving between a Portrait photo and a plain one (arrow keys). | design §2, B |
| M4 | **Captions at 256 pt.** At the narrowest inspector, force each state with `adjust mask camerastate <kind> found\|empty\|absent\|unreadable` and read all five Empty captions and the two problem captions: they wrap inside the row, at the title's inset, with the triangle on the first line only for the two problems, none for Empty. Also on a real photo: a Teeth or Glasses matte that shows nothing (IMG_0617, IMG_0621, IMG_0626 teeth; IMG_0613, 0614, 0617, 0618 glasses) says it selects nothing, and IMG_0624's teeth and IMG_0615's glasses (the weakest real mattes, 70 and 75) say "From the camera." and select something. | status M3, DQ-2 |
| M5 | **Edges and the flash.** On a real Portrait photo adding Skin, Hair or Portrait Subject turns the red overlay on for about 1.5 s with the edge on the person, not offset; at 100% the edges are clean enough to edit, as the AI masks'. Adding an Empty kind does not flash. | status M4, design §4 |
| M6 | **Combine.** Skin, Hair and Portrait Subject combined with Intersect and Subtract and Invert behave as described (an Empty component changes nothing). Undo and Redo restore each add in one step; History names "Add Skin Mask". | status M5 |
| M7 | **Offline.** (a) With the photo open and a camera mask in place, take the master's volume away: the Adjust tab stays (the editor is still ready), every camera mask row reads Can't be read (triangle and sentence), the From the Camera group leaves the wand pull-down and Adjust ▸ New Mask, Activity gets exactly one `Camera Data “<kind>”` warning, the stack is not rewritten (no new History entry) and the preview stays. Remount: the rows read "From the camera." again, the mask edits, and no second warning appears. (b) Select a photo whose volume is already away: the Adjust tab shows "Original Offline" with no mask rows. | status M6 (corrected), design §6 |
| M8 | **Activity warning.** Only a damaged real file produces it: title `Camera Data “<kind>”`, then "Couldn't read the camera data in <file>.", then one of the three sentences; exactly one row per visit to the photo. | status M7, DQ-3 |
| M9 | **Update Detection.** On a mask with only camera components, the ⋯ menu, the context menu and Adjust ▸ Update Detection have no (or a dimmed) Update item; on a mask with Subject plus Skin only Subject updates. | design §7 |
| M10 | **Guide.** Read "Masks from the camera" in the Help Book next to "Masks from the photo": terms match the UI (F1 is applied). | USER_GUIDE |

## Requirements issues

None. The design's two earlier ones (RI-1, RI-2) are closed.

## Follow-ups

No new issue proposed. F1 was a small guide change on this branch and is done.
