Issue: #352 · Complexity: Routine

# Release bundles hold a read-only file: status

Owner: swift-macos-engineer. Branch: `bug/bundle-read-only-resources`. State: **Done** (2026-12-06).
Next: code-reviewer, then qa-tester (no UI change, so no designer review).

## Bug

**Steps to reproduce.** Build from a clean SwiftPM checkout (CI, or a fresh clone), run
`Scripts/build-app.sh all` and `Scripts/package-release.sh 0.1.0`, unzip a zip, then run
`xattr -dr com.apple.quarantine <app>` as the user, as the release notes say.

**Expected.** The attribute is removed with no sudo.

**Actual.** `xattr: [Errno 13] Permission denied: '<app>/Contents/Resources/GRDB_GRDB.bundle/Contents/Resources/PrivacyInfo.xcprivacy'`,
in both apps. (Setting the attribute fails the same way.)

**Root cause.** SwiftPM stores package checkouts read-only, so GRDB's `PrivacyInfo.xcprivacy` is
mode 0444. `build-app.sh` copies each resource bundle into the app with `cp -R`, which keeps the
mode, and `xattr` cannot change an attribute on a file the user cannot write. It is the only such
file in either bundle (checked on the 0.1.0 zips). Locally the file is usually 0644, because the
`.build` copy was made earlier from a writable file; the bug shows on a clean checkout.

**Check that fails without the fix.** There is no Swift test (the change is two shell scripts, and
the suite has no harness for them). The check is the guard in `package-release.sh`
(`find "$app" ! -perm -u+w`). To reproduce locally I made the built resource read-only
(`chmod a-w` on `.build/out/Products/Release/GRDB_GRDB.bundle/Contents/Resources/PrivacyInfo.xcprivacy`,
the file `cp -R` reads) and ran the develop scripts:

- `find build/*.app ! -perm -u+w` listed `PrivacyInfo.xcprivacy` in both apps.
- Unzipped `Gus-0.1.0.zip`, `xattr -dr com.apple.quarantine` exited 1 with the Errno 13 above.
- With only the guard added, `Scripts/package-release.sh 0.1.0` exited 1 naming the file.

## Fix

- `Scripts/build-app.sh`: `chmod -R u+w "$APP"` after the last resource is in the bundle and before
  `codesign`. Both apps go through the same code path (`all` runs the script per kind).
- `Scripts/package-release.sh`: `package_app` fails, naming up to five offenders, if
  `find "$app" ! -perm -u+w` finds any file or folder the owner cannot write.
- The release notes keep plain `xattr -dr` (no sudo): correct once the bundle is fixed, no change.

## Results

With the source resource still 0444 (so the fix is what makes it pass):

| Check | Result |
|---|---|
| `Scripts/build-app.sh all` | both bundles built |
| `find build/*.app ! -perm -u+w` | empty |
| `codesign --verify --deep --strict` on both bundles | exit 0 (valid on disk) |
| `Scripts/package-release.sh 0.1.0` | both zips and notes written, exit 0 |
| Each zip unzipped (`ditto -x -k`), quarantine set with `xattr -w -r`, then `xattr -dr com.apple.quarantine`, no sudo | both exit 0, quarantine count 0 afterwards |
| `codesign --verify --deep --strict` on the unzipped apps after that | exit 0 |
| `sh -n` and `dash -n` on both scripts | clean |
| `swift test --filter BrandingTests` | 7 tests passed |

shellcheck and actionlint are not installed and were not added.

Xcode 26.3 build (`swift build --build-tests`): not needed, no Swift or test source changed.

## README

Nothing to change.
