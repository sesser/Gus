# Release bundles hold a read-only file: code review

Owner: code-reviewer. Date: 2026-12-06. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `bug/bundle-read-only-resources`, develop..c68d8e3 (one commit). Build and tests: no Swift or test source changed, so `swift build` and `swift test` were not rerun; `sh -n` on both scripts is clean, and the existing `build/*.app` bundles (built on this branch) show no file with `! -perm -u+w`.

## Verdict

Ready for QA. The fix is placed correctly (after the last write into the bundle, before `codesign`), covers both apps, and the guard is sound. No findings above Nit.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Nit | `Scripts/package-release.sh:82` | `unwritable=$(find "$app" ! -perm -u+w \| head -n 5)` ignores `find`'s exit status (no `pipefail` in POSIX sh). | If `find` could not read a directory (a folder without owner read/execute), it prints an error and the guard passes. The same bundle would then fail at `ditto` just below, so nothing wrong ships. Not worth changing. | none |

## Questions

None.

## Checked and fine

- **Placement.** Every write into `$APP` precedes the `chmod` at `build-app.sh:169`: executable copy, resource-bundle `cp -R` loop (lines 120-124), Info.plist and PkgInfo, `catalog-strings`, `help-book` (which runs `hiutil`), `iconutil`. Nothing after it writes except `codesign` (its `_CodeSignature` is created by the user, so it is writable) and `touch "$APP"`. The signature seals contents, not the write bit, and the engineer's `codesign --verify --deep --strict` runs on built and unzipped apps back that.
- **Both apps.** `all` re-runs the script per kind, so both bundles go through the same lines.
- **Symlinks.** I tried a scratch tree with a 0444 directory, a 0444 file, a 0444 file behind a symlink and a symlink to a file outside the tree. `chmod -R u+w` fixed the directory (parent first, so its children stayed reachable), the file and the link itself (macOS has its own mode on symlinks), and left the outside target at 0444. `find ! -perm -u+w` does not follow links either, so the guard and the fix agree. The current bundles hold no symlinks (`find -type l` is empty on both).
- **Guard.** It covers directories as well as files (a read-only directory also blocks `xattr -dr`). It runs on `build/*.app`, and `ditto` keeps modes, which the engineer confirmed by unzipping. It runs before the version-dependent work only after the existence and version checks, and the per-app name in the message comes from `$1`. The multi-line `fail` message prints correctly (`fail` joins its arguments with `$*`). The `$unwritable` list is printed as data, not evaluated.
- **Other permissions.** Only the owner write bit is added. No group or other bits change, no execute bits change, and the executable and `.help` files keep their modes. Nothing in the bundle becomes more exposed to other users.
- **Shell.** `sh -n` clean; the scripts use only POSIX constructs (`find -perm -u+w`, `$( )`, `head -n`), and `chmod -R u+w` is the same on macOS `chmod` and zsh invocations.
- **Release flow.** `.github/workflows/release.yml` runs `build-app.sh all` (line 80) then `package-release.sh` (line 85), so the guard checks what the build just made. The release notes already say plain `xattr -dr` (no `sudo` anywhere in the scripts), so no wording change is left.
- **Rules from CLAUDE.md.** No Swift, catalog, edit-stack, rendering, sidecar or UI change. No new dependency, no brand value (the guard message uses `$1`), no string-catalog entry needed (script text, not UI).
- **Test.** The Bug section's check is a shell guard, not a Swift test, and the repository has no shell-script test harness. The engineer's reproduction (read-only source file, develop scripts: guard lists the file, `xattr -dr` exits 1 with Errno 13; with the fix: both zips unzip and `xattr -dr` exits 0) is a failing run of the unfixed code, so no determinism claim is needed (deterministic filesystem behavior, no timing or shared state).
- **Determinism claim.** None made.

## Follow-up

Not yet run (first pass).
