#!/bin/sh
# Builds an app with SwiftPM and assembles a signed .app bundle in build/ (ad hoc
# unless SIGNING_IDENTITY names an identity).
# Every brand-dependent value comes from Branding.xcconfig, the same way an Xcode
# project would use it, so this script never names the product.
#
#   Scripts/build-app.sh                       the library app
#   Scripts/build-app.sh importer              the standalone importer
#   Scripts/build-app.sh all                   both
#   CONFIGURATION=debug Scripts/build-app.sh   builds a debug bundle
#   RELEASE_BUNDLE=1 Scripts/build-app.sh all  builds the bundles that are released (issue #402)
#   SIGNING_IDENTITY="Apple Development: …" Scripts/build-app.sh
#                                              signs with that keychain identity (its name, or
#                                              part of it, or its SHA-1) instead of ad hoc
#
# Without RELEASE_BUNDLE=1 a bundle is a development one, with --debug-script and its
# commands, the fake Immich server and the fake Photos library: what QA, test-app.sh,
# the pre-push hook and sign-off use. A release bundle has none of them and refuses
# --debug-script (Package.swift). The release workflow sets it, and
# package-release.sh packages nothing else. It builds in .build-release, so its
# objects never mix with the development ones. Both kinds are written to build/.
#
# A bundle signed with a stable identity keeps its privacy grants (Photos) across
# rebuilds; an ad-hoc one is a new client to macOS each time its code changes.

set -eu

ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
CONFIGURATION=${CONFIGURATION:-release}
KIND=${1:-library}
SIGNING_IDENTITY=${SIGNING_IDENTITY:-}

# Package.swift reads the variable too, so it is exported, and anything but 1, 0 or
# nothing is an error rather than a development bundle someone takes for a release.
case ${RELEASE_BUNDLE:-0} in
    0)
        RELEASE_BUNDLE=0
        SCRATCH_PATH=
        ;;
    1)
        SCRATCH_PATH=.build-release
        ;;
    *)
        echo "error: RELEASE_BUNDLE is '$RELEASE_BUNDLE': set it to 1 for a release bundle, or leave it unset" >&2
        exit 2
        ;;
esac
export RELEASE_BUNDLE

# A named identity that isn't there fails the build; it never falls back to ad hoc.
# Only the numbered identity lines count ('  1) <hash> "<name>"'), less their
# number, never the "N valid identities found" summary.
if [ -n "$SIGNING_IDENTITY" ] &&
    ! security find-identity -v -p codesigning | sed -n -E 's/^[[:space:]]*[0-9]+\)[[:space:]]+//p' |
        grep -F -q -- "$SIGNING_IDENTITY"; then
    echo "error: SIGNING_IDENTITY names a code-signing identity that isn't available: $SIGNING_IDENTITY" >&2
    echo "       (security find-identity -v -p codesigning lists the valid ones; unset SIGNING_IDENTITY to sign ad hoc)" >&2
    exit 1
fi

case $KIND in
    all)
        "$0" library
        "$0" importer
        exit 0
        ;;
    library)
        PREFIX=
        SWIFT_PRODUCT=PhotoApp
        BOOK_AUDIENCE=library
        INFO_TEMPLATE="$ROOT/Support/Info.plist"
        ;;
    importer)
        PREFIX=IMPORTER_
        SWIFT_PRODUCT=PhotoImporter
        BOOK_AUDIENCE=importer
        INFO_TEMPLATE="$ROOT/Support/Importer-Info.plist"
        ;;
    *)
        echo "usage: $0 [library|importer|all]" >&2
        exit 2
        ;;
esac

# setting KEY FILE: prints the last "KEY = value" assignment in an xcconfig file.
setting() {
    sed -n -e "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*//p" "$2" | sed -e 's/[[:space:]]*$//' | tail -n 1
}

BRANDING="$ROOT/Branding.xcconfig"
VERSIONS="$ROOT/Support/Version.xcconfig"
PRODUCT_NAME=$(setting "${PREFIX}PRODUCT_NAME" "$BRANDING")
PRODUCT_DISPLAY_NAME=$(setting "${PREFIX}PRODUCT_DISPLAY_NAME" "$BRANDING")
PRODUCT_BUNDLE_IDENTIFIER=$(setting "${PREFIX}PRODUCT_BUNDLE_IDENTIFIER" "$BRANDING")
PRODUCT_URL_SCHEME=$(setting PRODUCT_URL_SCHEME "$BRANDING")
PRESET_FILE_EXTENSION=$(setting PRESET_FILE_EXTENSION "$BRANDING")
MARKETING_VERSION=$(setting MARKETING_VERSION "$VERSIONS")
CURRENT_PROJECT_VERSION=$(setting CURRENT_PROJECT_VERSION "$VERSIONS")
EXECUTABLE_NAME=$PRODUCT_NAME

for name in PRODUCT_NAME PRODUCT_DISPLAY_NAME PRODUCT_BUNDLE_IDENTIFIER PRODUCT_URL_SCHEME \
            PRESET_FILE_EXTENSION MARKETING_VERSION CURRENT_PROJECT_VERSION; do
    eval "value=\${$name}"
    if [ -z "$value" ]; then
        echo "error: $name is not set in Branding.xcconfig or Support/Version.xcconfig" >&2
        exit 1
    fi
done

cd "$ROOT"

# The SDK an app links against, not its minimum, decides which design macOS
# runs it in: built with the macOS 26 SDK or later it gets the current one.
# Swift Build (SwiftPM's default build system) links through swiftc, which
# hands clang the SDK as --sysroot, and clang reads the SDK version only from
# -isysroot or SDKROOT, which Swift Build does not pass on. Without -isysroot
# the executable records its minimum (15.0) as its SDK.
SDK_PATH=$(xcrun --sdk macosx --show-sdk-path)
swift_build() {
    swift build -c "$CONFIGURATION" ${SCRATCH_PATH:+--scratch-path "$SCRATCH_PATH"} \
        -Xswiftc -Xclang-linker -Xswiftc -isysroot -Xswiftc -Xclang-linker -Xswiftc "$SDK_PATH" "$@"
}

swift_build --product "$SWIFT_PRODUCT"
swift_build --product catalog-strings
swift_build --product help-book
BIN=$(swift_build --show-bin-path)

LINKED_SDK=$(vtool -show-build "$BIN/$SWIFT_PRODUCT" | awk '$1 == "sdk" { print $2; exit }')
case ${LINKED_SDK%%.*} in
    ''|*[!0-9]*) LINKED_MAJOR=0 ;;
    *) LINKED_MAJOR=${LINKED_SDK%%.*} ;;
esac
if [ "$LINKED_MAJOR" -lt 26 ]; then
    echo "error: $SWIFT_PRODUCT links the macOS ${LINKED_SDK:-unknown} SDK; the app needs the macOS 26 SDK or later" \
         "(Xcode 26 or later, selected with xcode-select)" >&2
    exit 1
fi

APP="$ROOT/build/$PRODUCT_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/$SWIFT_PRODUCT" "$APP/Contents/MacOS/$EXECUTABLE_NAME"
for bundle in "$BIN"/*.bundle "$BIN"/*.resources; do
    if [ -d "$bundle" ]; then
        cp -R "$bundle" "$APP/Contents/Resources/"
    fi
done

# Escapes a value for use as a sed replacement with "|" as the delimiter.
escape() {
    printf '%s' "$1" | sed -e 's/[\\|&]/\\&/g'
}

sed -e 's|\$(PRODUCT_NAME)|'"$(escape "$PRODUCT_NAME")"'|g' \
    -e 's|\$(PRODUCT_DISPLAY_NAME)|'"$(escape "$PRODUCT_DISPLAY_NAME")"'|g' \
    -e 's|\$(PRODUCT_BUNDLE_IDENTIFIER)|'"$(escape "$PRODUCT_BUNDLE_IDENTIFIER")"'|g' \
    -e 's|\$(PRODUCT_URL_SCHEME)|'"$(escape "$PRODUCT_URL_SCHEME")"'|g' \
    -e 's|\$(PRESET_FILE_EXTENSION)|'"$(escape "$PRESET_FILE_EXTENSION")"'|g' \
    -e 's|\$(EXECUTABLE_NAME)|'"$(escape "$EXECUTABLE_NAME")"'|g' \
    -e 's|\$(MARKETING_VERSION)|'"$(escape "$MARKETING_VERSION")"'|g' \
    -e 's|\$(CURRENT_PROJECT_VERSION)|'"$(escape "$CURRENT_PROJECT_VERSION")"'|g' \
    "$INFO_TEMPLATE" > "$APP/Contents/Info.plist"
if grep -q '\$(' "$APP/Contents/Info.plist"; then
    echo "error: unresolved build variable in Info.plist:" >&2
    grep '\$(' "$APP/Contents/Info.plist" >&2
    exit 1
fi
plutil -lint -s "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

"$BIN/catalog-strings" "$ROOT/Sources/PhotoUI/Resources/Localizable.xcstrings" "$APP/Contents/Resources"

# The Help Book: docs/USER_GUIDE.md, cut to this app's topics, as pages in Resources/Help.help
# with a search index (hiutil). Info.plist names it (CFBundleHelpBookFolder, and
# CFBundleHelpBookName, which is the book's own bundle identifier). A guide that cannot be made
# into a book (a link to a topic that isn't there, a marker left open, no hiutil) fails the build.
"$BIN/help-book" "$ROOT/docs/USER_GUIDE.md" "$BOOK_AUDIENCE" \
    --name "$PRODUCT_DISPLAY_NAME" \
    --identifier "$PRODUCT_BUNDLE_IDENTIFIER.help" \
    --version "$MARKETING_VERSION" --build "$CURRENT_PROJECT_VERSION" \
    "$APP/Contents/Resources"

# The icon: Support/AppIcon/AppIcon.appiconset holds every size iconutil expects, already in
# the macOS icon shape (an 824 px body on a 1024 px canvas). Recent macOS draws .icns icons on
# a light plate at the non-Retina 16 and 32 px sizes, whatever their shape (tested on macOS
# 27); avoiding it takes the Icon Composer format, compiled by Xcode's actool, which this
# build does not use (the layers for it are in Support/AppIcon/IconComposer-layers).
ICONSET="$ROOT/build/$SWIFT_PRODUCT.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
cp "$ROOT/Support/AppIcon/AppIcon.appiconset"/icon_*.png "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

# SwiftPM checks packages out read-only (GRDB's PrivacyInfo.xcprivacy is 0444) and cp -R keeps
# the mode. A file its owner cannot write also blocks `xattr -dr com.apple.quarantine`
# on the app without sudo. Done before signing, with everything else in the bundle in place:
# the signature seals file contents, not their write permission.
chmod -R u+w "$APP"

if [ -n "$SIGNING_IDENTITY" ]; then
    codesign --force --sign "$SIGNING_IDENTITY" --timestamp=none "$APP"
else
    codesign --force --sign - --timestamp=none "$APP"
fi
# Finder and the Dock cache icons by bundle; a fresh date makes them look again.
touch "$APP"
echo "$APP"
