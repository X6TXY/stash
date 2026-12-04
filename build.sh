#!/bin/bash
# Builds build/Stash.app
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
BIN="$(swift build -c release --show-bin-path)"
APP="build/Stash.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Stash" "$APP/Contents/MacOS/Stash"
cp "Resources/Stash.icns" "$APP/Contents/Resources/Stash.icns"
cp -R Resources/*.lproj "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Stash</string>
  <key>CFBundleExecutable</key><string>Stash</string>
  <key>CFBundleIdentifier</key><string>dev.local.stash</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.3</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>ru</string></array>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleIconFile</key><string>Stash</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
# Stable identity if Scripts/setup-signing.sh was run (permissions then survive rebuilds), else ad-hoc.
KC="$PWD/.signing/stash-signing.keychain-db"
if [ -f "$KC" ] && security unlock-keychain -p "$(cat "$PWD/.signing/pass")" "$KC" 2>/dev/null \
   && codesign --force --keychain "$KC" --sign "Stash Local Signing" "$APP" >/dev/null 2>&1; then
  echo "built $APP (signed with the local identity)"
else
  codesign --force --sign - "$APP" >/dev/null 2>&1
  echo "built $APP (ad-hoc signed — run Scripts/setup-signing.sh to keep permissions across rebuilds)"
fi
