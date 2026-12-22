#!/bin/bash
# usage: scripts/build.sh [debug|release]   Makes build/ReadLock.app with the helper inside, and prints its path.
set -euo pipefail
config=${1:-debug}
[ "$config" = debug ] || [ "$config" = release ] || { echo "usage: scripts/build.sh [debug|release]" >&2; exit 2; }
cd "$(dirname "$0")/.."
swift build -c "$config" --product ReadLockApp >&2
swift build -c "$config" --product readlock >&2
swift build -c "$config" --product readlock-watchdog >&2
bin=$(swift build -c "$config" --show-bin-path)
app=build/ReadLock.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/ReadLockApp" "$bin/readlock" "$bin/readlock-watchdog" "$app/Contents/MacOS/"
cp Sources/ReadLockApp/Resources/* "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.readlock.ReadLock</string>
  <key>CFBundleName</key><string>ReadLock</string>
  <key>CFBundleExecutable</key><string>ReadLockApp</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>27.0</string>
  <key>LSUIElement</key><true/>
  <key>ReadLockBuild</key><string>$config</string>
</dict></plist>
PLIST
codesign --force --sign - "$app" >&2
echo "$app"
