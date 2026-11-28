#!/bin/bash
# 在 macOS 上构建 CLI 与菜单栏 App，并打包为 BetterScreen.app
set -euo pipefail
cd "$(dirname "$0")/.."
[ "${SKIP_SWIFT_BUILD:-}" = 1 ] || swift build -c release
BIN=.build/release
APP=build/BetterScreen.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns Resources/BrandIcon.png Resources/MenuIcon.png "$APP/Contents/Resources/"
cp "$BIN/BetterScreenApp" "$APP/Contents/MacOS/BetterScreen"
cp "$BIN/betterscreen" "$APP/Contents/MacOS/BetterScreenRecovery"
# Case-insensitive macOS volumes must not alias the GUI and recovery helper.
if cmp -s "$APP/Contents/MacOS/BetterScreen" "$APP/Contents/MacOS/BetterScreenRecovery"; then
    echo "GUI and recovery helper unexpectedly identical" >&2
    exit 1
fi
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>BetterScreen</string>
<key>CFBundleIdentifier</key><string>com.betterscreen.app</string>
<key>CFBundleExecutable</key><string>BetterScreen</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.10.0</string>
<key>CFBundleVersion</key><string>20261128.8</string>
<key>CFBundleDevelopmentRegion</key><string>zh-Hans</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
xattr -cr "$APP" 2>/dev/null || true
codesign --force --sign - "$APP/Contents/MacOS/BetterScreenRecovery"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
echo "CLI: $BIN/betterscreen"
echo "App: $APP"
