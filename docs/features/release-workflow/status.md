Issue: #349 · Complexity: Routine

# Release workflow: status

State: Done (see Build below for the CI-toolchain run).

Tooling change, no PRD or design (`docs/WORKFLOW.md`, "Docs and process changes"); it touches CI, so it gets code review.

## What was built

- `Scripts/package-release.sh [tag]` (POSIX sh; `sh -n`, `dash -n` and `zsh -n` accept it). It does not build: `Scripts/build-app.sh all` runs first (the workflow does that), and the script fails with that instruction if a bundle is missing. It:
  - reads `MARKETING_VERSION` from `Support/Version.xcconfig` and the product names from `Branding.xcconfig` the way `build-app.sh` does (the script spells no brand value; `BrandingTests` passes);
  - requires the version to be `X.Y.Z`, and, when given a tag, the tag to equal it exactly (no `v`);
  - for each of the two bundles checks `CFBundleShortVersionString` equals the version and `lipo -archs` of the executable is exactly `arm64` (the notes say Apple silicon only), and reads `LSMinimumSystemVersion` from the built `Info.plist` for the notes, so the "macOS 15" in the notes is not typed in;
  - stages `<name>-<version>/` (the app, `LICENSE`, `THIRD_PARTY_NOTICES.md`) and zips it with `ditto -c -k --keepParent --norsrc --noextattr --noqtn --noacl` (the extra flags keep extended attributes out of the zip, see C1); spaces in a product name become hyphens in the zip name;
  - writes `build/release/RELEASE_NOTES.md` (Apple silicon only, macOS minimum, the importer is a separate optional app, unsigned build with Open Anyway and `xattr -dr com.apple.quarantine`, ExifTool optional with the link).
  - Output is all under `build/release/`, which `/build/` in `.gitignore` already covers.
- `.github/workflows/release.yml`: `push` of tags `[0-9]+.[0-9]+.[0-9]+` (a GitHub glob, so `v0.1.0` and `0.1.0-rc1` do not match, and the script checks again strictly); `macos-26`; Xcode 26.3 selected as `build.yml` does; `permissions: contents: write` on the job, not the workflow (C2); `actions/checkout@v6` with `persist-credentials: false`; a fast tag check before the build, then a check that the tagged commit is on `master` (see Owner ruling); `Scripts/build-app.sh all`; the package script; `gh release create "$TAG" --draft --verify-tag --title "$TAG" --notes-file … build/release/*.zip` with `GH_TOKEN: ${{ github.token }}`. `timeout-minutes: 30`. The tag reaches `run:` only through `env:`. No `workflow_dispatch`: a manual run has no tag and a release must never be made for a branch.

## Checks run

| Check | Result |
| --- | --- |
| `Scripts/build-app.sh all` | exit 0 |
| `Scripts/package-release.sh` (no tag) and `… 0.1.0` | exit 0; two zips and `RELEASE_NOTES.md` in `build/release/` |
| tag `0.1.1`, tag `v0.1.0` | exit 1, "tag … is not MARKETING_VERSION '0.1.0'" |
| `MARKETING_VERSION` edited to `0.1.1` with the 0.1.0 bundles built | exit 1, "Gus.app is version 0.1.0, not 0.1.1" (edit reverted) |
| `MARKETING_VERSION` edited to `0.1` | exit 1, "is not X.Y.Z" (edit reverted) |
| `lipo` replaced by a shim printing `x86_64 arm64` | exit 1, "executable is 'x86_64 arm64'" |
| Unzipped both zips into scratch folders | each holds `<name>-0.1.0/` with the app, `LICENSE`, `THIRD_PARTY_NOTICES.md`, no `__MACOSX`, and (after C1) no `._` entries; both apps' `Info.plist` version 0.1.0; `codesign -dv`: ad hoc (Apple silicon needs a signature to run; "unsigned" in the notes means no Developer ID or notarization) |
| `swift test --filter BrandingTests` | 7 tests passed (it scans `Scripts/`) |
| `actionlint`, `shellcheck` | not installed, not run; the YAML parses (Ruby `YAML.load_file`) and the workflow was read against the rules in the issue |

Not checked: the workflow itself (it runs only on a pushed tag on GitHub), `gh release create` and the `macos-26` runner's `ditto`/`lipo`/`plutil` (all system tools on macOS).

## detect-code-changes

`.github/actions/detect-code-changes` treats anything but `docs/`, `.claude/`, `*.md` and `.gitignore` as code, so this change (under `Scripts/` and `.github/workflows/`) runs both `build.yml` jobs in full, which is right: the script is not exercised by CI, but the rule is unchanged and needs none. A change to `release.yml` alone also builds, harmlessly. The release workflow is never triggered by a branch or pull request.

## Build

`swift build --build-tests` under the CI toolchain: not run for this change, which touches no Swift source (a shell script, a workflow and this file); CI's own build covers it.

## README

Proposal for the product manager or owner (not edited here): `README.md` or `CLAUDE.md` could name the release flow. Suggested text: "Releases: `release/X.Y.Z` off `develop`, merge to `master`, tag `X.Y.Z` on `master`; pushing the tag runs `.github/workflows/release.yml`, which builds unsigned arm64 zips of both apps and opens a draft GitHub release for the owner to review and publish. `Scripts/package-release.sh [tag]` does the packaging locally after `Scripts/build-app.sh all`."

## Review findings (`code-review.md`, commit 872434d)

- **C1 (Should fix), fixed.** The zips held 81 AppleDouble `._*` entries (`com.apple.provenance` on every file made on this Mac), which my earlier "no `__MACOSX`" check did not catch. The zip step is now `ditto -c -k --keepParent --norsrc --noextattr --noqtn --noacl`. Verified after the fix: `zipinfo -1 <zip> | grep -c '/\._\|^\._'` is 0 for `Gus-0.1.0.zip` (82 entries) and `Gus-Importer-0.1.0.zip` (32 entries); both unzipped apps pass `codesign --verify --deep --strict`.
- **C2 (Nit), fixed.** `permissions: contents: write` moved from the workflow to the `release` job, and the checkout step has `persist-credentials: false`; the last step still gets its token through `GH_TOKEN`. The YAML parses (Ruby), with no workflow-level `permissions`.
- Questions for the owner (master ancestry of the tagged commit; LGPL 2.1 section 6 for LibRaw's first binary distribution) are not mine to answer: no ancestry check was added, as the coordinator ruled.

## Owner ruling: the tagged commit must be on master

Ruling (relayed by the main session, after the review's open question): the workflow refuses a tag whose commit is not on `master`.

- Step "Check the tagged commit is on master", before the build, next to the tag check. `TAG` and `TAGGED_SHA` (`github.sha`) arrive through `env:`, never `${{ }}` in `run:`. It fails with an `::error::` unless `git merge-base --is-ancestor "$TAGGED_SHA" refs/remotes/origin/master` succeeds, so master's tip and any ancestor of it pass, and a commit only on `develop` or a feature branch fails. It also fails, with its own message, when the repository is shallow or `origin/master` is missing, so an unknown answer is never read as yes or as no.
- How master's history is fetched: `fetch-depth: 0` on `actions/checkout`. A tag-push checkout is one commit deep, and `merge-base --is-ancestor` on a shallow clone says no for a commit that is on master (shown below). `fetch-depth: 0` does the fetch with the job's token at checkout time and, with `persist-credentials: false` kept, leaves no token in `.git/config`, so it also works if the repository becomes private. A separate `git fetch origin master` would need the token passed to that step (the repository is public today, but that would break on a private one) and, in a shallow clone, would still have to be unshallowed. The cost is the whole history of this repository, small next to a 5-minute build. Without `fetch-depth: 0` it would need an extra step and token handling for no saving.
- Checked locally with the step's own `run:` body, extracted from the YAML and run in clones of a scratch repository (master m1, m2, m3; develop with d1 off m2): m1, m2 and m3 (the tip) exit 0; d1 exits 1 with the `::error::` line; a depth-1 clone exits 1 with the shallow message; a clone with no `origin/master` exits 1 with the missing-ref message; and the raw `merge-base --is-ancestor` on a depth-1 clone of master and the tagged commit exits 1 (the false negative the shallow guard prevents).
- Not checked: that `actions/checkout@v6` with `fetch-depth: 0` on a tag push creates `refs/remotes/origin/master` (it fetches every branch, as far as its documentation says); if it did not, the step's missing-ref message fails the run clearly rather than letting a release through. The first tag push on GitHub is the first real run.
- The release flow in the issue ("tag on `master`") is now enforced, not only documented.
