#!/bin/bash
# 在 macOS 上构建 CLI 与菜单栏 App，并打包为 BetterScreen.app
set -euo pipefail
cd "$(dirname "$0")/.."
[ "${SKIP_SWIFT_BUILD:-}" = 1 ] || swift build -c release
BIN="$(swift build -c release --show-bin-path 2>/dev/null || echo .build/release)"
if [ ! -x "$BIN/BetterScreenApp" ] || [ ! -x "$BIN/betterscreen" ]; then
    BIN=.build/release
fi
APP=build/BetterScreen.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns Resources/BrandIcon.png Resources/MenuIcon.png "$APP/Contents/Resources/"
mkdir -p "$APP/Contents/Resources/Licenses"
cp Vendor/Snug/LICENSE "$APP/Contents/Resources/Licenses/Snug-LICENSE.txt"
cp Vendor/Snug/Vendor/PermissionFlow/LICENSE "$APP/Contents/Resources/Licenses/PermissionFlow-LICENSE.txt"
cp Vendor/Snug/Assets/device-models.json "$APP/Contents/Resources/device-models.json"

PF_BUNDLE=""
for cand in "$BIN/PermissionFlow_PermissionFlow.bundle" ".build/release/PermissionFlow_PermissionFlow.bundle" "$(find .build -maxdepth 4 -type d -name 'PermissionFlow_PermissionFlow.bundle' -path '*/release/*' 2>/dev/null | head -n 1)"; do
    if [ -n "$cand" ] && [ -d "$cand" ]; then
        PF_BUNDLE="$cand"
        break
    fi
done
if [ -z "$PF_BUNDLE" ]; then
    echo "错误：未找到 PermissionFlow_PermissionFlow.bundle" >&2
    exit 1
fi
/usr/bin/ditto "$PF_BUNDLE" "$APP/Contents/Resources/PermissionFlow_PermissionFlow.bundle"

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
<key>CFBundleShortVersionString</key><string>0.12.0</string>
<key>CFBundleVersion</key><string>20261206.2</string>
<key>CFBundleDevelopmentRegion</key><string>zh-Hans</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
if [ -n "$(/usr/bin/find -P "$APP" -type l -print -quit)" ]; then
    echo "错误：$APP 内包含不允许的符号链接" >&2
    exit 1
fi
xattr -cr "$APP" 2>/dev/null || true
SIGN_IDENTITY="${BETTERSCREEN_SIGN_IDENTITY:--}"
codesign --force --sign "$SIGN_IDENTITY" "$APP/Contents/MacOS/BetterScreenRecovery"
codesign --force --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --deep --strict "$APP"
echo "CLI: $BIN/betterscreen"
echo "App: $APP"