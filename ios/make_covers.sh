#!/bin/bash
# Makes ios/MyBible/Imported/covers.pack: a small picture of every book's cover, kept inside the app so books that are only in
# iCloud show their covers. Run it again after adding books (it only does the new ones), then build the apps.
# Books that were only in iCloud are downloaded a few at a time and go back afterwards. Never commit or publish the result.
set -e
cd "$(dirname "$0")/.."
BOOKS="${1:-$HOME/Library/Mobile Documents/com~apple~CloudDocs/Authors}"
WORK="$HOME/Library/Caches/Bible covers"; mkdir -p "$WORK/home" "$WORK/covers"
xcodebuild -project ios/MyBible.xcodeproj -scheme MyBible -configuration Debug -destination 'platform=macOS,variant=Mac Catalyst,arch=arm64' -derivedDataPath "$WORK/build" \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PRODUCT_BUNDLE_IDENTIFIER=test.mybible.covers build -quiet
CFFIXED_USER_HOME="$WORK/home" "$WORK/build/Build/Products/Debug-maccatalyst/Bible.app/Contents/MacOS/Bible" -makeCovers "$BOOKS" -coversTo "$WORK/covers" 2>/dev/null | grep --line-buffered COVERS || true
python3 - "$WORK/covers" ios/MyBible/Imported/covers.pack <<'P'
import sys, os, json
at, out = {}, bytearray()
for f in sorted(os.listdir(sys.argv[1])):
    if f.endswith('.heic'): d = open(os.path.join(sys.argv[1], f), 'rb').read(); at[f[:-5]] = [len(out), len(d)]; out += d
i = json.dumps(at, separators=(',', ':')).encode()
open(sys.argv[2], 'wb').write(len(i).to_bytes(4, 'big') + i + out)
print(len(at), 'covers,', round(len(out) / 1e6, 1), 'MB')
P
rm -rf "$WORK/build"
