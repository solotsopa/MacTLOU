#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Makes "MacTLOU Builder.app", the window around ps4-recomp for The Last of Us Remastered, and its zip.
#
# Usage: scripts/build-builder.sh        (runs scripts/build.sh first when bin/ps4-recomp is missing)

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

VERSION="$(cat builder/VERSION)"
OUT=dist
APP="$OUT/MacTLOU Builder.app"
C="$APP/Contents"

[ -x bin/ps4-recomp ] || ./scripts/build.sh

rm -rf "$APP"
mkdir -p "$C/MacOS" "$C/Helpers" "$C/Resources"
echo "=== [builder] Compiling ==="
xcrun swiftc -O -swift-version 5 -target arm64-apple-macos13 -o "$C/MacOS/MacTLOU Builder" builder/Sources/*.swift
strip -x "$C/MacOS/MacTLOU Builder"
cp bin/ps4-recomp "$C/Helpers/"
cp docs/patches/the-last-of-us-remastered-1.11.xml LICENSE "$C/Resources/"

ICONS="$(mktemp -d)/AppIcon.iconset"
mkdir "$ICONS"
for s in 16 32 128 256 512; do
    sips -z $s $s builder/AppIcon.png --out "$ICONS/icon_${s}x${s}.png" >/dev/null
    sips -z $((s * 2)) $((s * 2)) builder/AppIcon.png --out "$ICONS/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONS" -o "$C/Resources/AppIcon.icns"
rm -rf "$(dirname "$ICONS")"

cat >"$C/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleExecutable</key><string>MacTLOU Builder</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIdentifier</key><string>io.github.solotsopa.mactlou-builder</string>
    <key>CFBundleName</key><string>MacTLOU Builder</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>CFBundleDocumentTypes</key>
    <array><dict>
        <key>CFBundleTypeName</key><string>Folder</string>
        <key>CFBundleTypeRole</key><string>Viewer</string>
        <key>LSHandlerRank</key><string>None</string>
        <key>LSItemContentTypes</key><array><string>public.folder</string></array>
    </dict></array>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>GPL-2.0. Built on PS4Recomp. Not affiliated with Sony or Naughty Dog.</string>
</dict>
</plist>
EOF

# Nothing of the building computer goes into a release.
for f in "$C/MacOS/MacTLOU Builder" "$C/Helpers/ps4-recomp"; do
    if strings -a "$f" | grep -qF -e "$HOME/" -e "$PWD/"; then
        echo "error: $f contains a path of this computer" >&2
        exit 1
    fi
done

codesign --force --sign - "$C/Helpers/ps4-recomp"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"

ZIP="$OUT/MacTLOU-Builder-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --norsrc --keepParent "$APP" "$ZIP"
(cd "$OUT" && shasum -a 256 "$(basename "$ZIP")" >"$(basename "$ZIP").sha256")
echo "=== [builder] $ZIP ==="
ls -lh "$ZIP"
