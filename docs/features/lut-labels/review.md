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

At the bundled app, after F1.

- **M1.** Adjust tab ▸ Effects: the **LUT** heading and the **LUT** menu label
  read well together; the label is not cut off; menu and **Browse…** line up,
  side by side in a wide inspector and stacked in a narrow one.
- **M2.** Tooltips: the menu ("Choose a LUT"), **Browse…**, and the heading's
  checkbox ("Turn off LUT to compare").
- **M3.** With a window in front, the **Adjust** menu shows **Import LUTs…**
  and **Browse LUTs…**, enabled; **Edit** shows **Undo LUT** after choosing
  one and **Undo Turn Off LUT** after unchecking the group.
- **M4.** A video's **Look** section: "LUT: Name", **Choose LUT…** and its
  tooltip.
- **M5.** Import two or more files ("Imported 2 LUTs."); **Manage…**, then
  remove a collection with one LUT and one with several: the alert reads in the
  singular and the plural.
- **M6.** **Help**: searching "look-up table" and "LUT" both find the LUTs
  topic.

## Not filed

- The warning icon on an unreadable file in **Import LUTs** has a tooltip that
  shows the Swift error's name (`missingSize`, `malformedLine(12)`), from
  `LookTableImport.candidates` in `LookTableLibrary.swift`. Older than this
  branch and not a matter of the LUT term; the row already says "Not a readable
  LUT".
- The Import page's **Color space** and the Adjust tab's **Color Space** differ
  in capitalization. Older than this branch; cosmetic.
