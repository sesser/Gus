# Import from Immich: a removed photo stays In Library: QA

Owner: qa-tester. Date: 2026-12-02. Step 4 of `docs/WORKFLOW.md` (bug fix, issue #325).
Tested: `bug/immich-in-library-stale-after-remove` at d53b781, on an Apple M4 Pro, macOS 27.2.1 (26B131), macOS SDK 27.2 (Xcode.app).

## Verdict

Passes. The bug reproduces on `develop` (750e74d) and is gone on the branch for every path the Bug section lists, by debug script; the unit tests for the rule pass, and fail when the rule is made add-only again. One visual check is left for the owner (P1).

## Acceptance criteria

The issue has no acceptance criteria; the criteria are the Bug section of `status.md` and the paths it lists.

| AC | How | Evidence | Result |
|---|---|---|---|
| B1. Remove an imported photo with the import window open: it is not In Library, can be checked again (same launch) | Script | S1 (fixed: `marked 2` then `1`, cell 1 is an `AXCheckBox` again, value 0, tooltip back) | Pass |
| B2. Same with the import window closed, then reopened | Script | S2 (develop: `marked 2`; fixed: `marked 1`) | Pass |
| B3. Rescan after a removal keeps it unmarked | Script | S1 and S2 (`marked 1` after Rescan; develop `marked 2`) | Pass |
| B4. Import the photo again after removal | Script | S2 (`marked 2` after `import run`; library holds IMG_0002-1 and IMG_0001) | Pass |
| B5. A published photo that is then removed loses its mark (#28 R17: removing a photo removes its records) | Script | S3 (develop: `marked 1`, `1`, `1`; fixed: `marked 1`, `0`, `0`) | Pass |
| B6. Undo of Duplicate, when the copy was published since | Script | S4 (fixed: `marked 1` then `0` straight after `undo`, no Rescan) | Pass |
| B7. Undo of Merge to HDR, when the merged photo was published since | Script | S5 (fixed: `marked 1` then `0` straight after `undo`; items back to RAW_101 RAW_102 RAW_103) | Pass |
| B8. The rule: a catalog reading replaces the marks of the ids it asked about, and an older reading never overrides a newer one | Test | `RemoteLibraryMarksTests` (8 tests: replace, both-records, removal, ordering). Read them: with `replace` made add-only they fail (8 expectations over 4 tests, run in a scratch checkout of the branch); the reading-order tests are pure value tests | Pass |
| B9. No network request is added; nothing else changes | Test, review | `code-review.md` (catalog reads only); full `swift test` 1788 tests in 240 suites passed | Pass |
| B10. The tile looks right after the in-place update (badge and dimming gone, check box back) | Person | P1 | Open |

Out of scope, not counted: Redo of Duplicate and of Merge to HDR losing publish records (pre-existing; proposed follow-up in `status.md`). Undo of a removal does not exist (removal clears the undo stack).

## Findings

None.

## Scripts

Setup (scratch space only). The fixed bundle is a copy of `build/Gus.app` built from d53b781 by `Scripts/build-app.sh`, identifier `me.sesser.gus.debugtest.qa325`, re-signed ad hoc; the unfixed one is `Scripts/build-app.sh` run in a scratch checkout of `develop` (750e74d), identifier `me.sesser.gus.debugtest.qa325u`. Library: `photobench generate --output SRC --jpeg 4 --dng 0 --heic 0 --videos 0 --brackets 1`, then `photobench import --library-root BASE --source SRC` (22 photos). Each run launches the copy's executable directly (`<copy>/Contents/MacOS/Gus --library-root <fresh copy of BASE, or an empty folder for S1 to S3 where noted> --debug-script "…"`). No activated launch, no clipboard command. `DEST` is a scratch folder (`import dest`). `marked` is from `import server print`. Before and after: no instance running, nothing in the owner's `~/Library/Application Support/Gus/Library` newer than my start.

S1, window open (empty library):

```
wait 2; import open; wait 2; import server fake start 6; import server add Home fake; import dest DEST; import toggle 0; import toggle 1; import run; wait 2; print items; import server print; sidebar builtin all; wait 1; search IMG_0002; wait 1; selectall; print items; removephotos; alert press Remove; wait 2; print items; import grid; import server print; import server rescan; wait 2; import server print; quit
```

Fixed: imported IMG_0002 and IMG_0001 (`marked 2`); after the removal `items` is empty, `import grid` shows cell 1 (IMG_0002) as `AXCheckBox` value 0 with tooltip "IMG_0002.JPG / Edited on the server…", `marked 1`, and `marked 1` after Rescan.

S2, window closed, then reopened, Rescan, import again (empty library), run on both bundles:

```
wait 2; import open; wait 2; import server fake start 6; import server add Home fake; import dest DEST; import toggle 0; import toggle 1; import run; wait 2; import close; wait 1; sidebar builtin all; wait 1; search IMG_0002; wait 1; selectall; removephotos; alert press Remove; wait 2; print items; import open; wait 2; import server print; import server rescan; wait 2; import server print; import toggle 1; import run; wait 3; import server print; quit
```

Develop: `marked 2`, `2` after Rescan, `2` after the import (the removed photo is stuck In Library and cannot be checked). Fixed: `marked 1`, `1` after Rescan, `2` after the import; final items `IMG_0002-1 IMG_0001`.

S3, published photo, then removed (library of 22, run on both bundles):

```
wait 2; sidebar builtin all; search IMG_00001; wait 1; selectall; import open; wait 2; import server fake start 6; import server fake fault permissions all; import server add Home fake; wait 2; publish sheet; publish album none; publish stacking off; publish start; publish wait; import server rescan; wait 2; import server print; removephotos; alert press Remove; wait 2; print items; import server print; import server rescan; wait 2; import server print; quit
```

Develop: `marked 1`, then `1`, then `1` after Rescan. Fixed: `marked 1`, then `0` right after the removal, `0` after Rescan.

S4, Undo of Duplicate (library of 22, fixed bundle):

```
wait 2; sidebar builtin all; search IMG_00001; wait 1; selectall; duplicate; print items; import open; wait 2; import server fake start 6; import server fake fault permissions all; import server add Home fake; wait 2; publish sheet; publish album none; publish stacking off; publish start; publish wait; import server rescan; wait 2; print items; import server print; undo; wait 2; print items; import server print; import server rescan; wait 2; import server print; quit
```

Fixed: items `IMG_00001 IMG_00001` (original and copy), published 1 photo, `marked 1`; after `undo` items `IMG_00001`, `marked 0`, and `0` after Rescan.

S5, Undo of Merge to HDR (library of 22, fixed bundle):

```
wait 2; sidebar builtin all; search RAW_10; wait 1; selectall; merge sheet; merge start; import open; wait 2; import server fake start 6; import server fake fault permissions all; import server add Home fake; wait 2; publish sheet; publish album none; publish stacking off; publish start; publish wait; import server rescan; wait 2; print items; import server print; undo; wait 2; print items; import server print; import server rescan; wait 2; import server print; quit
```

Fixed: items `RAW_101 RAW_102 RAW_102_HDR RAW_103`, `marked 1`; after `undo` items `RAW_101 RAW_102 RAW_103`, `marked 0`, and `0` after Rescan.

Tests: full `swift test` on d53b781: 1788 tests in 240 suites passed (118 s). `swift test --filter RemoteLibraryMarksTests`: 8 of 8 passed. Mutation, in a scratch checkout of d53b781 outside the repository: `replace` no longer removes a mark (the old add-only behavior): 8 expectations fail in 4 tests (replace, both-records, removal, and the number-later test); the ordering tests that pass do not depend on removal.

## For a person

P1 (covers B10; no designer manual check, there was no design review). The scripts show the tile's role, value and tooltip change in place, not how it looks. With a real Immich server, on a scratch library:

1. Build and start the app on a scratch library (commands below), add your server under Import, and import one photo from it (the tile gets the In Library badge and dims).
2. In the library window, select that photo and use File > Remove from Library…, Remove, with the import window open beside it.
3. Look at the tile in the import window: the badge and the dimming should go at once and the check box should be back, without choosing the server again. Check the box and import it again to confirm it comes in.

Commands, each on its own line:

```
Scripts/build-app.sh
```

```
mkdir -p /tmp/gus-qa325/src
```

```
swift run -c release photobench generate --output /tmp/gus-qa325/src --jpeg 4 --dng 0 --heic 0 --videos 0
```

```
swift run -c release photobench import --library-root /tmp/gus-qa325/lib --source /tmp/gus-qa325/src
```

```
open -n build/Gus.app --args --library-root /tmp/gus-qa325/lib
```

That launch uses your normal preferences and Keychain (so your saved server is there) and only the scratch library. To keep your preferences out of it, give a copy its own identifier first:

```
cp -R build/Gus.app /tmp/gus-qa325/Gus.app
```

```
plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest.qa325owner /tmp/gus-qa325/Gus.app/Contents/Info.plist
```

```
codesign --force --deep --sign - /tmp/gus-qa325/Gus.app
```

```
open -n /tmp/gus-qa325/Gus.app --args --library-root /tmp/gus-qa325/lib
```

(With the copy, the server has to be added again; a copy has its own Keychain service.)

## Follow-up

Open: none.

### Owner's sign-off

- Signed off by the owner on 2026-12-03.
- Commit signed off: 9d96154 (the QA commit). The code under test is 835d2c4; no source or test change since.
- Checks left open: none. The owner did P1 and signed off with nothing open.

| Item | Status |
| --- | --- |
| P1 | Done by the owner, 2026-12-03 |
