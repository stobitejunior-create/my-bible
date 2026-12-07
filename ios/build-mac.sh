#!/bin/bash
# Builds the Mac version of the Swift app (the same app as the iPhone and iPad) for Apple Silicon and Intel Macs, as
# dist/Stobite Bible.dmg, and copies it to Downloads. Nothing here expires. It holds Ben's own versions: never publish it.
# Usage: ios/build-mac.sh [--install]
set -euo pipefail
cd "$(dirname "$0")/.."
python3 ios/make_data.py >/dev/null
node ios/make_makarios.mjs >/dev/null || echo "Couldn’t refresh the Dag Heward-Mills list; using the last one"
DD="$HOME/Library/Developer/Xcode/DerivedData/MyBible-mac"; APP="$DD/Build/Products/Release-maccatalyst/Stobite Bible.app"
rm -rf "$APP"
xcodebuild -project ios/MyBible.xcodeproj -scheme MyBible -configuration Release -destination 'generic/platform=macOS,variant=Mac Catalyst' \
  -derivedDataPath "$DD" ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= build -quiet 2>&1 | grep -E "error" || true
[[ -x "$APP/Contents/MacOS/Stobite Bible" ]] || { echo "Build failed"; exit 1; }
codesign --verify --deep --strict "$APP"
T=$(mktemp -d); ditto "$APP" "$T/Stobite Bible.app"; ln -s /Applications "$T/Applications"
mkdir -p dist; hdiutil create -quiet -ov -volname "Stobite Bible" -srcfolder "$T" -format UDZO "dist/Stobite Bible.dmg"; rm -rf "$T"
cp "dist/Stobite Bible.dmg" "$HOME/Downloads/"; echo "Made ~/Downloads/Stobite Bible.dmg"
if [[ "${1:-}" == "--install" ]]; then rm -rf "/Applications/Stobite Bible.app"; ditto "$APP" "/Applications/Stobite Bible.app"; echo "Installed in Applications"; fi
