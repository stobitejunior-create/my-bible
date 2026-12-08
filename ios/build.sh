#!/bin/bash
# Builds the native iPhone/iPad app and installs it on every iPhone/iPad connected to this Mac (cable, or the same
# Wi-Fi once paired in Xcode). Free Apple ID signing lasts 7 days: run this again to renew.
# Usage: ios/build.sh            build + install on connected devices
#        ios/build.sh --check    build only (no device needed)
set -euo pipefail
cd "$(dirname "$0")/.."
python3 ios/make_data.py >/dev/null
node ios/make_makarios.mjs >/dev/null || echo "Couldn’t refresh the Dag Heward-Mills list; using the last one"
DD="$HOME/Library/Developer/Xcode/DerivedData/MyBible-cli"
xcodebuild -project ios/MyBible.xcodeproj -scheme MyBible -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath "$DD" -allowProvisioningUpdates build -quiet 2>&1 | grep -E "error|warning: .*provision" || true
APP="$DD/Build/Products/Release-iphoneos/Bible.app"
[[ -d "$APP" ]] || { echo "Build failed"; exit 1; }
echo "Built $APP"
[[ "${1:-}" == "--check" ]] && exit 0
JSON=$(mktemp); xcrun devicectl list devices --json-output "$JSON" >/dev/null 2>&1 || true
IDS=$(python3 -c "import json,sys; d=json.load(open('$JSON')); print(' '.join(x['identifier'] for x in d.get('result',{}).get('devices',[]) if x.get('hardwareProperties',{}).get('platform')=='iOS' and x.get('connectionProperties',{}).get('tunnelState')!='unavailable'))" 2>/dev/null || true)
rm -f "$JSON"
if [[ -z "$IDS" ]]; then echo "No iPhone or iPad connected. Plug one in (and unlock it), then run this again."; exit 0; fi
for id in $IDS; do
  # building for the device itself adds it to the free signing profile if it's new
  xcodebuild -project ios/MyBible.xcodeproj -scheme MyBible -configuration Release -destination "id=$id" -derivedDataPath "$DD" \
    -allowProvisioningUpdates -allowProvisioningDeviceRegistration build -quiet 2>&1 | grep -E "error" || true
  echo "Installing on $id…"
  xcrun devicectl device install app --device "$id" "$APP" >/dev/null && { echo "  installed ✓"; OK=1; } || echo "  couldn’t install (is it unlocked and trusted? Developer Mode on? Settings → Privacy & Security)"
done
# Remember this version for the automatic 7-day renewal (Stobite Notify/ios/renew).
RENEW="$HOME/Developer/Stobite Notify/ios/renew/renew.py"
[[ -n "${OK:-}" && -f "$RENEW" ]] && python3 "$RENEW" --keep bible "$APP" || true
