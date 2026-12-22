#!/bin/sh
# Packages the two built apps as release zips and writes the release notes.
# Every brand-dependent value comes from Branding.xcconfig and the version from
# Support/Version.xcconfig, so this script never names the product.
#
#   Scripts/package-release.sh          zips what RELEASE_BUNDLE=1 Scripts/build-app.sh all built
#   Scripts/package-release.sh 0.1.0    the same, failing unless the tag is the
#                                       marketing version exactly (X.Y.Z, no "v")
#
# It does not build: run `RELEASE_BUNDLE=1 Scripts/build-app.sh all` first (the
# release workflow does). It fails if a bundle is missing, is a development
# bundle (one with the debug script or the fake server), is not the version in
# Version.xcconfig, is not Apple silicon only (which the notes state), or holds
# a file or folder its owner cannot write (the notes tell people to run xattr
# on the app without sudo, which fails on such a file).
#
# Output, all under build/release/ (ignored by git):
#   <name>-<version>.zip           the library app, LICENSE and THIRD_PARTY_NOTICES.md beside it
#   <importer name>-<version>.zip  the standalone importer, the same way
#   RELEASE_NOTES.md               the notes for the GitHub release
# Spaces in a product name become hyphens in the zip names.

set -eu

ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
TAG=${1:-}

# setting KEY FILE: prints the last "KEY = value" assignment in an xcconfig file.
setting() {
    sed -n -e "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*//p" "$2" | sed -e 's/[[:space:]]*$//' | tail -n 1
}

fail() {
    echo "error: $*" >&2
    exit 1
}

BRANDING="$ROOT/Branding.xcconfig"
VERSION=$(setting MARKETING_VERSION "$ROOT/Support/Version.xcconfig")
LIBRARY_NAME=$(setting PRODUCT_NAME "$BRANDING")
LIBRARY_DISPLAY=$(setting PRODUCT_DISPLAY_NAME "$BRANDING")
IMPORTER_NAME=$(setting IMPORTER_PRODUCT_NAME "$BRANDING")
IMPORTER_DISPLAY=$(setting IMPORTER_PRODUCT_DISPLAY_NAME "$BRANDING")

for name in VERSION LIBRARY_NAME LIBRARY_DISPLAY IMPORTER_NAME IMPORTER_DISPLAY; do
    eval "value=\${$name}"
    [ -n "$value" ] || fail "$name is not set in Branding.xcconfig or Support/Version.xcconfig"
done

# A release version is three numbers; the tag is that and nothing else.
case $VERSION in
    *[!0-9.]*|''|.*|*.|*..*) fail "MARKETING_VERSION '$VERSION' is not X.Y.Z" ;;
esac
[ "$(printf '%s' "$VERSION" | tr -cd . | wc -c | tr -d ' ')" = 2 ] ||
    fail "MARKETING_VERSION '$VERSION' is not X.Y.Z"
if [ -n "$TAG" ] && [ "$TAG" != "$VERSION" ]; then
    fail "tag '$TAG' is not MARKETING_VERSION '$VERSION' in Support/Version.xcconfig"
fi

for file in LICENSE THIRD_PARTY_NOTICES.md; do
    [ -f "$ROOT/$file" ] || fail "$file is missing from the repository root"
done

OUT="$ROOT/build/release"
rm -rf "$OUT"
mkdir -p "$OUT/staging"

MINIMUM_OS=
ARCHS=

# What tells a release executable (issue #402): none of the development code. Read
# from the executable itself, so no marker file can say otherwise. Running it to see
# would start a development bundle's app, under the release identifier, to find out
# that it is one. A search that finds nothing proves nothing by itself, so the line
# the app refuses --debug-script with (DebugScriptAvailability.refusalMessage in
# PhotoCore, compiled into every build) has to be found first.
REFUSAL='This build has no debug script (--debug-script). Nothing was opened; quitting.'
REBUILD="rebuild with RELEASE_BUNDLE=1 Scripts/build-app.sh all"

# check_release_executable NAME FILE: the refusal is there, the script and the fakes
# are not.
check_release_executable() {
    LC_ALL=C grep -a -q -F -e "$REFUSAL" "$2" ||
        fail "$1.app's executable does not have the --debug-script refusal, so it can't be checked; $REBUILD"
    for marker in 'debug-script: ' DebugScriptChecks FakeImmichServer FakePhotoLibrary PhotoFixtures; do
        if LC_ALL=C grep -a -q -F -e "$marker" "$2"; then
            fail "$1.app still has development code ('$marker' is in its executable); $REBUILD"
        fi
    done
}

# package_app NAME ZIP_BASE: checks build/NAME.app and zips it with the license files.
package_app() {
    app="$ROOT/build/$1.app"
    [ -d "$app" ] || fail "$app is missing: run RELEASE_BUNDLE=1 Scripts/build-app.sh all first"
    plist="$app/Contents/Info.plist"

    bundle_version=$(plutil -extract CFBundleShortVersionString raw -o - "$plist")
    [ "$bundle_version" = "$VERSION" ] ||
        fail "$1.app is version $bundle_version, not $VERSION: $REBUILD"

    # SwiftPM checkouts are read-only and cp -R keeps that mode, so a resource
    # copied from one can make the downloaded app impossible to xattr.
    unwritable=$(find "$app" ! -perm -u+w | head -n 5)
    [ -z "$unwritable" ] || fail "$1.app holds files or folders its owner cannot write" \
        "(xattr -dr in the release notes would fail without sudo); Scripts/build-app.sh makes the bundle" \
        "owner-writable, so rebuild with it. First ones:
$unwritable"

    executable=$(plutil -extract CFBundleExecutable raw -o - "$plist")
    check_release_executable "$1" "$app/Contents/MacOS/$executable"
    archs=$(lipo -archs "$app/Contents/MacOS/$executable")
    [ "$archs" = arm64 ] || fail "$1.app's executable is '$archs', the notes say Apple silicon only (arm64)"
    ARCHS=$archs

    minimum=$(plutil -extract LSMinimumSystemVersion raw -o - "$plist")
    if [ -n "$MINIMUM_OS" ] && [ "$MINIMUM_OS" != "$minimum" ]; then
        fail "the two apps name different minimum systems ($MINIMUM_OS and $minimum)"
    fi
    MINIMUM_OS=$minimum

    folder="$2-$VERSION"
    mkdir "$OUT/staging/$folder"
    ditto "$app" "$OUT/staging/$folder/$1.app"
    cp "$ROOT/LICENSE" "$ROOT/THIRD_PARTY_NOTICES.md" "$OUT/staging/$folder/"
    # No extended attributes: ditto would store each (com.apple.provenance on
    # every file made here) as a "._" AppleDouble entry that other unzip tools
    # extract as a stray file beside the real one. The code signature does not
    # cover them.
    ditto -c -k --keepParent --norsrc --noextattr --noqtn --noacl \
        "$OUT/staging/$folder" "$OUT/$folder.zip"
    echo "$OUT/$folder.zip"
}

LIBRARY_ZIP_BASE=$(printf '%s' "$LIBRARY_NAME" | tr ' ' '-')
IMPORTER_ZIP_BASE=$(printf '%s' "$IMPORTER_NAME" | tr ' ' '-')
package_app "$LIBRARY_NAME" "$LIBRARY_ZIP_BASE"
package_app "$IMPORTER_NAME" "$IMPORTER_ZIP_BASE"
rm -rf "$OUT/staging"

# Read as the person downloading: the bundle's user-facing names, not file names.
cat > "$OUT/RELEASE_NOTES.md" <<NOTES
$LIBRARY_DISPLAY $VERSION

**Requirements.** Apple silicon only (Intel Macs are not supported). macOS ${MINIMUM_OS%.0} or later.

**Downloads.**

- \`$LIBRARY_ZIP_BASE-$VERSION.zip\`: $LIBRARY_DISPLAY, the photo library app.
- \`$IMPORTER_ZIP_BASE-$VERSION.zip\`: $IMPORTER_DISPLAY, a separate, optional app that copies photos from a card or folder without a library. You don't need it to use $LIBRARY_DISPLAY.

Each zip holds the app with the license and third-party notices beside it. Unzip it and move the app to Applications.

**This build is unsigned.** It isn't signed with a Developer ID or notarized, so macOS blocks it the first time. To open it:

1. Try to open the app, then dismiss the warning.
2. Open System Settings, then Privacy & Security, scroll to the message about the app and choose Open Anyway.

Or remove the quarantine flag in Terminal before the first launch:

\`\`\`
xattr -dr com.apple.quarantine "/Applications/$LIBRARY_NAME.app"
xattr -dr com.apple.quarantine "/Applications/$IMPORTER_NAME.app"
\`\`\`

**ExifTool is optional.** If [ExifTool](https://exiftool.org) is installed, the app uses it to read metadata; without it, the app uses the system's built-in reader.
NOTES
echo "$OUT/RELEASE_NOTES.md"
