#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
export CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache"
swift build --manifest-cache local --configuration release -debug-info-format none --product UsageBar "$@"
output="$(swift build --manifest-cache local --configuration release --show-bin-path "$@")"
app="$PWD/dist/IA Usage Bar.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$output/UsageBar" "$app/Contents/MacOS/UsageBar"
cp -R "$output/IAUsageBar_UsageBar.bundle" "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>UsageBar</string>
    <key>CFBundleIdentifier</key><string>local.iausagebar.app</string>
    <key>CFBundleName</key><string>IA Usage Bar</string>
    <key>CFBundleDisplayName</key><string>IA Usage Bar</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
codesign --verify --strict "$app"
printf '%s\n' "$app"
