# Release bundles hold a read-only file: QA

Owner: qa-tester. Date: 2026-12-06. Step 4 of `docs/WORKFLOW.md`.
Tested: `bug/bundle-read-only-resources` at ba4ce22, on an Apple silicon Mac, macOS 27.2.1 (26B131), macOS 27.2 SDK (default Xcode).

## Verdict

Passes. Both bundles now build owner-writable, sign and verify, package, and the quarantine attribute comes off the unzipped apps with no sudo. The packaging guard refuses a bundle with a read-only file or folder. The release notes carry no `sudo`. Nothing needs a person (no UI, and the apps were not launched).

## Acceptance criteria

The criteria are the Bug section of `status.md` and issue #352. There is no Swift test for them (the change is two shell scripts, and the suite has no harness for shell); the checks below are shell runs, recorded under Scripts.

| Criterion (Bug section / #352) | How | Evidence | Result |
|---|---|---|---|
| B1. After `build-app.sh all`, no file or folder in either bundle is unwritable by its owner, even though the source resource is mode 0444 | Script | S1: `find build/*.app ! -perm -u+w` empty; source `.build/out/Products/Release/GRDB_GRDB.bundle/Contents/Resources/PrivacyInfo.xcprivacy` still `-r--r--r--`, bundle copies `-rw-r--r--` | Pass |
| B2. Both bundles still sign and verify | Script | S1: `codesign --verify --deep --strict` exit 0 on `Gus.app` and `Gus Importer.app` | Pass |
| B3. `Scripts/package-release.sh 0.1.0` succeeds on the fixed bundles | Script | S1: exit 0, two zips and `RELEASE_NOTES.md` written | Pass |
| B4. On a clean unzip, with the quarantine attribute applied recursively, `xattr -dr com.apple.quarantine <app>` succeeds with no sudo, for both apps | Script | S2: Gus 79 files quarantined, exit 0, 0 left; Importer 29, exit 0, 0 left | Pass |
| B5. The unzipped apps still verify after the attribute is removed, and hold no unwritable file | Script | S2: `codesign --verify --deep --strict` exit 0 and `find ! -perm -u+w` count 0 on both | Pass |
| B6. The bug is reproduced by a read-only file in a bundle: `xattr` fails with Errno 13 | Script | S3: set and delete both exit 1 with `[Errno 13] Permission denied: …/PrivacyInfo.xcprivacy` (unfixed behaviour; the engineer also reproduced it with the develop scripts, `status.md`) | Pass (bug shown) |
| B7. The guard fails the packaging when a file or a folder in a bundle is read-only, naming it, and passes again when restored | Script | S3: read-only file: exit 1 naming the file; read-only folder: exit 1 naming the folder; restored: exit 0 | Pass |
| B8. The release notes the script writes have no `sudo` | Script | S1: `grep -c sudo build/release/RELEASE_NOTES.md` is 0; the notes show plain `xattr -dr` for both apps | Pass |
| B9. Nothing else regressed in what tests cover (branding scan over `Scripts` and build files) | Test | `swift test --filter BrandingTests`: 7 tests passed | Pass |

## Findings

None. Code review's one Nit (C1, the guard ignores `find`'s exit status) is accepted there and does not change a result here: an unreadable folder would fail at `ditto` right after.

Not exercised, by design: the unfixed `build-app.sh` itself was not rebuilt in a scratch tree of `develop` (a full rebuild with its own `.build`). B6 uses the same state in a scratch copy of the fixed bundle (a read-only resource), and the engineer's `status.md` records the develop run.

## Scripts

All run from `/Users/randy/Projects/Gus` on the branch; scratch is `/private/tmp/claude-501/s/961833671625/scratchpad`. No app was launched.

S1, build and package (the source resource was 0444 before and after, so the fix is what makes it pass):

```sh
rm -rf build/*.app build/release
Scripts/build-app.sh all
find build/*.app ! -perm -u+w
for a in build/*.app; do codesign --verify --deep --strict "$a"; echo "$a $?"; done
Scripts/package-release.sh 0.1.0
grep -c sudo build/release/RELEASE_NOTES.md
```

Showed: build exit 0; the `find` printed nothing; both `codesign` exit 0; the package script exit 0 with both zips and the notes; `sudo` count 0.

S2, unzip, quarantine, remove (per zip, app is one folder down in the zip):

```sh
S=/private/tmp/claude-501/s/961833671625/scratchpad
d=$S/unz-Gus-0.1.0; mkdir -p $d; ditto -x -k build/release/Gus-0.1.0.zip $d
app=$(ls -d "$d"/*/*.app)
xattr -w -r com.apple.quarantine "0083;00000000;Safari;" "$app"
xattr -dr com.apple.quarantine "$app"; echo $?
xattr -r "$app" | grep -c com.apple.quarantine
codesign --verify --deep --strict "$app"; find "$app" ! -perm -u+w | wc -l
```

Repeated with `Gus-Importer-0.1.0.zip`. Showed: 79 and 29 files quarantined, `xattr -dr` exit 0, 0 left, `codesign` exit 0, 0 unwritable.

S3, guard and the bug, in a scratch root (copy of `Scripts`, `Branding.xcconfig`, `Support/Version.xcconfig`, `LICENSE`, `THIRD_PARTY_NOTICES.md`, and the two built apps):

```sh
f="$R/build/Gus.app/Contents/Resources/GRDB_GRDB.bundle/Contents/Resources/PrivacyInfo.xcprivacy"
chmod a-w "$f"; "$R/Scripts/package-release.sh" 0.1.0
xattr -w -r com.apple.quarantine "0083;00000000;Safari;" "$R/build/Gus.app"
xattr -dr com.apple.quarantine "$R/build/Gus.app"
chmod u+w "$f"
d="$R/build/Gus.app/Contents/Resources/GRDB_GRDB.bundle"; chmod a-w "$d"
"$R/Scripts/package-release.sh" 0.1.0; chmod u+w "$d"
"$R/Scripts/package-release.sh" 0.1.0
```

Showed: guard exit 1 with "Gus.app holds files or folders its owner cannot write …" and the file named; `xattr` exit 1, Errno 13 on that file; folder case exit 1 naming the folder; restored, exit 0.

Safety: the apps were not launched; no process named Gus or Gus Importer was running afterwards; no file in `~/Library/Application Support/Gus/Library` is newer than the start of the run; `git status` was clean before this file.

## For a person

None required. If the owner wants to see the fix as a user would: after the next release build, download the zip, unzip it, and run the two `xattr -dr com.apple.quarantine …` lines from the release notes without `sudo`; they should print nothing. This also needs the CI-built release, whose checkout is read-only (the case that triggers the bug), which no check here can stand in for; the scripts treat both the same, because the fix is the `chmod`, not the source mode.

## Follow-up

Not yet run (first pass).

### Owner's sign-off

Signed off by the owner on 2026-12-06 at commit 3e808b2 (the branch tip, `bug/bundle-read-only-resources`), with no checks left open. The optional check (run the release notes' `xattr -dr` lines without sudo on the next CI-built release zip) stays optional and is not a condition of the sign-off. Recorded by qa-tester at the main session's relay; the main session commits it.
