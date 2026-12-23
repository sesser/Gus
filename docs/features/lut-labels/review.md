Issue: #432 · Reviewer: apple-ui-designer · Branch `feature/lut-labels`

# Say LUT, not look-up table: terms review

No PRD or `design.md`: reviewed against the issue's owner rulings, wording
table and acceptance criteria, and `status.md`. I read the String Catalog, the
views that use the strings and the guide. I did not run the app or see the UI,
and I had no shell, so this is a review of the files, not of the diff.

## Verdict

**Pass with one change.** The renamed strings are correct: capitalization,
articles, ellipses and plurals are right, and menus, sheet titles, the group
heading, the video's Look section and the Activity, export and publish
messages use one term. The change is the **Table** menu label, which should
read **LUT** (F1), with two guide sentences that follow it (F2, F3).

## Requirements table

| Requirement | Result |
|---|---|
| No visible string says "look-up table" (criterion 1) | Pass by reading: the catalog's matches are comments and the `presetPackTool.lookUpTable` identifier |
| Wording table in the issue | Pass: each row is in the catalog as written |
| A bare "table" meaning a LUT follows | Fail on one label (F1); the rest pass |
| The Adjust group's menu label (designer's call) | Ruled: **LUT** (F1) |
| Capitalization: title-style menu items, buttons, sheet titles; sentence-style messages, help tags, placeholders | Pass |
| "a LUT" grammar, ellipses, plural forms | Pass by reading; plurals on screen are M5 |
| Guide uses the UI's terms and spells the term out once (criterion 2) | Pass, apart from F2 and F3, which follow F1 |
| Both Help Books build, debug script and suite pass (criteria 2 to 4) | Not checked here (code review and QA) |
| `README.md`, `docs/SCOPE.md` (criterion 5) | At Ship |

## Findings

### F1. The menu label still says Table (Should fix)

- Current: `Table`
- Replacement: `LUT`
- Where: `Sources/PhotoApp/Views/EffectsControls.swift`, lines 45 and 52
  (`LabeledPopUp(title: String(localized: "Table"))`); delete the `Table` key
  from `Localizable.xcstrings`.
- The `LUT` key already exists, so no new key is needed (`status.md` expects
  one). Its comment should cover both uses, for example "Adjust tab group and
  the label of its menu; also an undo action name".

See "Design question" below for why.

### F2. Guide, LUTs topic, second sentence (follows F1)

- Current: "Under **Effects**, the **LUT** group's **Table** menu lists the
  LUTs by collection, …"
- Replacement: "Under **Effects**, the **LUT** menu lists the LUTs by
  collection, …"
- Where: `docs/USER_GUIDE.md`, about line 1487. "The **LUT** group's **LUT**
  menu lists the LUTs" would say the word three times for no gain.

### F3. Guide, LUTs topic, the missing-copy paragraph (follows F1)

- Current: "… and the **LUT** group says so under the **Table** menu, naming
  the LUT."
- Replacement: "… and a note under the **LUT** menu says so, naming the LUT."
- Where: `docs/USER_GUIDE.md`, about line 1515.

The **Effects** line (about line 900, "**LUT** (see [LUTs](#luts))") is right
as it is.

## Fixes confirmed (335e67b9)

F1 to F3 are fixed as written; nothing is reopened. Checked in the current
files (no shell, so not as a diff; the app was not run).

- **F1:** both `LabeledPopUp` titles in `EffectsControls.swift` (lines 45 and
  52) are `LUT`; no `"Table"` literal or catalog key is left under `Sources`;
  the `LUT` key's comment reads "Adjust tab group and the label of its menu;
  also an undo action name".
- **F2, F3:** both sentences in the guide's LUTs topic read as asked, and the
  guide has no other "**Table** menu".

The verdict is now **Pass**, including the rows of the requirements table that
turned on F1 to F3. M1 to M6 are unchanged and still open for a person.

## The three titles changed by inference

All three are confirmed; change nothing.

| String | Why |
|---|---|
| **Add LUTs…** | Title-style button. The ellipsis is right: it opens a file panel. "Add", not "Import", is right on a collection's own row, where the question is which collection gets the files. |
| **LUT name** | Sentence-style placeholder, matching **Collection name** on the same page. |
| **Not a readable LUT** | Sentence-style status. "a LUT" is right: LUT is said as a word. The guide uses the same words ("isn't a readable LUT"). |

## Design question: the menu label (ruling: LUT)

The group reads, top to bottom: the **LUT** heading with its checkbox; a row
with a label in the 80 pt column, the pop-up menu and **Browse…** (which drops
under the menu in a narrow inspector); then **Intensity** and **Color Space**.

- **Keep "Table": no.** "Table" was short for "look-up table". With the long
  form gone from the app it points at nothing, and on a Mac "table" means rows
  and columns. It would be the one place a LUT has a second name, against the
  HIG's Consistency principle and the owner's ruling.
- **"LUT": yes.** It names what the menu's items are, and matches "LUT: Name"
  in the video's Look section and **Choose LUT…**. The repeat under the heading
  is visible but costs little: the heading is semibold and switches the group,
  the row label is regular and names the value beside it.
- **No label: no.** The closed menu can read just **None**, and the HIG's
  Pop-up buttons page asks that people can predict the options without opening
  it, "for example" through an introductory label. It would also break the
  column the other rows' controls start on.
- **"Name", "File" or "Look": no.** "Name" reads as a text field, the built-in
  LUTs are not files, and "Look" already means a video's preset or LUT.

The HIG does not say whether a row label may repeat its group's heading; that
part is my judgment.

## Other bare "table" wording

| String | Ruling |
|---|---|
| `Table` (menu label) | Change to `LUT` (F1) |
| The lens-correction captions, tooltips and announcements ("camera correction table", "camera's own table", "vignetting table", "distortion table"; 15 keys) and the same words in the guide | Keep: the maker's correction data, not a LUT |

I found no other visible "table" that means a LUT, in the browser, Import and
Manage pages, the alerts, `photocli`'s messages or the debug script's lines.
"Collection" wording needed no change. The preset pack report's **LUT Mapping**
is unchanged and right. The guide's `missingLookTable` is a JSON value
`photocli` prints and stays.

## On the engineer's requirements issue

History entries saved earlier still read "Look-Up Table". I agree with option
(a), leave them: History records what was done under the name the app used
then, and new entries read "LUT". The product manager decides.

## Manual checks

The current list is under "Review of the heading removal (4459c91f)", below.

## Not filed

- The warning icon on an unreadable file in **Import LUTs** has a tooltip that
  shows the Swift error's name (`missingSize`, `malformedLine(12)`), from
  `LookTableImport.candidates` in `LookTableLibrary.swift`. Older than this
  branch and not a matter of the LUT term; the row already says "Not a readable
  LUT".
- The Import page's **Color space** and the Adjust tab's **Color Space** differ
  in capitalization. Older than this branch; cosmetic.

## Review of the heading removal (4459c91f)

The owner's two rulings (no **LUT** heading; its check box ends the menu's row)
are taken as given. Reviewed by reading the code and the guide; I did not run
the app and had no shell. Widths below are estimates from the code.

### Verdict

**Pass with one change (F4).** The check box is placed correctly and the guide
is right. **Browse…** should always sit under the menu.

| What was checked | Result |
|---|---|
| Check box column against Vignette, Grain and the Effects heading | Pass: the same 16 pt box followed by the same 20 pt slot, centered on the menu's line |
| Spacing under the Effects heading | Pass: no padding wanted. The row's center is about one row pitch below the heading's, and Tone Curve, Color Mixer and Color Grading also start with controls directly under their headings |
| Discoverability | Pass: the box appears once a LUT is applied, as other groups' boxes appear once changed, in the column people already use. The row label says what it switches (HIG Toggles: identify what a toggle affects) |
| Accessibility label | Pass by reading: "LUT", from the group's title, with "Turn off LUT to compare" or "Turn on LUT" as help |
| Turned off | Pass: the box stays visible and usable. See the note below on what grays |
| Missing-LUT note | Pass: unchanged, full width under the menu (under **Browse…** when stacked), and the box shows with it, so the group can still be switched |
| Guide, both passages | Pass: "the end of its own row, under **Effects**" and "the check box at the end of the **LUT** row" match the layout; no change |

**What grays when the group is off.** Not the menu's line: the label is always
secondary and the menu and **Browse…** do not read the group's state. Only
Intensity's value and slider fill change, and at the default 100 there is
neither a fill nor a primary-colored value, so often the unchecked box is the
only change in the inspector. That is enough (a check box shows its own state),
and it is how the row behaved with the heading. `status.md`'s "the label and
Intensity go gray" overstates it.

### F4. Ruling on the design question: (b), always under the menu (Should fix)

- **Why not (a).** The row would change shape with the LUT's name, the
  inspector's width and the "Show scroll bars" setting. Choosing a LUT in the
  menu could move **Browse…** and every control below it down a row, and
  choosing a short one move them back. A control should not move because of the
  value picked in the one beside it.
- **Stacked is already the common case.** "Teal and Orange" stacks at the
  default width, and imported names tend to be longer.
- **It reads better.** The check box ends the menu's line, next to what it
  switches. Side by side, it follows **Browse…** and can look like that
  button's. The menu also gets the whole column before it truncates.
- **Cost.** One more row in a wide inspector, in the last section of the tab.
- **Not (c):** the title is what says which LUT is applied, and even "None"
  would be cut with a space-taking scroll bar.
- **Not a symbol-only Browse button:** it loses the word the guide and the
  Adjust menu use, and puts an unlabeled symbol beside an unlabeled box.

This is judgment; the HIG has no rule for this row.

**Change**, in `Sources/PhotoApp/Views/EffectsControls.swift`, lines 41 to 55
(`LookTableControls.body`): replace the comment and the `ViewThatFits` with its
second arrangement.

```swift
// Always under the menu: beside it, the row would change shape with
// the LUT's name and the inspector's width.
VStack(alignment: .leading, spacing: 6) {
    menuRow { tableMenu(table) }
    browseButton
        .padding(.leading, 80)
}
```

`menuRow`, `details(table)` and the guide stay as they are. `status.md`'s
"both `ViewThatFits` arrangements" and Design question 1 should record the
ruling.

### Manual checks

At the bundled app, after F4. These replace the earlier M1 to M3; M4 to M6 are
unchanged.

- **M1.** Adjust tab ▸ Effects: no **LUT** heading; the row reads **LUT**, then
  the menu, with **Browse…** under it. The menu's and the button's left edges
  line up, the row does not crowd the **Effects** heading, and **Browse…** does
  not crowd **Intensity**. Choosing **None**, **Warm**, **Teal and Orange** and
  an imported LUT with a long name never moves **Browse…**; the long name
  truncates.
- **M2.** With a LUT applied, the check box at the right of the menu's line is
  in one column with the **Effects** heading's and, once changed, Vignette's and
  Grain's. With **None** there is no box. Tooltips: the menu ("Choose a LUT"),
  **Browse…**, and the box ("Turn off LUT to compare").
- **M3.** Uncheck the box: the photo shows without the LUT, the box stays,
  and the menu keeps the LUT's name; check it again. With a window in front,
  the **Adjust** menu shows **Import LUTs…** and **Browse LUTs…**, enabled;
  **Edit** shows **Undo LUT** after choosing one and **Undo Turn Off LUT** after
  unchecking.
- **M4.** A video's **Look** section: "LUT: Name", **Choose LUT…** and its
  tooltip.
- **M5.** Import two or more files ("Imported 2 LUTs."); **Manage…**, then
  remove a collection with one LUT and one with several: the alert reads in the
  singular and the plural.
- **M6.** **Help**: searching "look-up table" and "LUT" both find the LUTs
  topic.

### Not filed

- `LabeledPopUp` reads the group's on state and never uses it, so
  `showsTurnedOff` around a pop-up row changes nothing. Older than this branch,
  and labels staying secondary is the inspector's rule.

## F4 confirmed (34f09b8b)

`LookTableControls.body` in `EffectsControls.swift` is the block asked for:
**Browse…** is always under the menu and no `ViewThatFits` is left. Nothing is
reopened; the verdict on the heading removal is now **Pass**. Checked by reading
the current file (no shell, so not as a diff; the app was not run).

- **Inset: accepted, and my 80 was wrong.** `LabeledPopUp` puts `gap` (6)
  between its `labelWidth` (80) column and the control, so the menu starts at 86.
  `labelWidth + gap` is that position, and `AdjustView.swift` already insets to
  the control column the same way. The measured alignment is the engineer's.
- **Earlier design: accepted.** The 6 pt offset there gets no special case, under
  the owner's ruling of no macOS 15 tailoring. No follow-up.

M1 to M6 are unchanged and open for a person.
