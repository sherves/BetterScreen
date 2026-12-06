#!/bin/bash
# 使用 macOS 原生 pkgbuild + productbuild 打包一步式图形安装器（零第三方依赖）
# 安装时单次管理员授权即可完成：安装 App、安装并启动 root 免密后台服务、链接 CLI、立即打开应用
set -euo pipefail
umask 022

cd "$(dirname "$0")/.."

APP="${APP_PATH:-build/BetterScreen.app}"
if [ ! -d "$APP" ] || [ ! -f "$APP/Contents/Info.plist" ] || \
   [ ! -x "$APP/Contents/MacOS/BetterScreen" ] || [ ! -x "$APP/Contents/MacOS/BetterScreenRecovery" ]; then
    echo "未找到完整的 $APP，正在先执行 scripts/build.sh..."
    bash scripts/build.sh
fi

if [ -L "$APP" ] || [ ! -d "$APP" ]; then
    echo "错误：$APP 不是有效的应用包目录" >&2
    exit 1
fi

/usr/bin/codesign --verify --strict "$APP"

VERSION="$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$APP/Contents/Info.plist")"
case "$VERSION" in
    ''|*[!0-9A-Za-z._-]*)
        echo "错误：无法读取有效的 CFBundleShortVersionString：$VERSION" >&2
        exit 1
        ;;
esac

ARCH="${ARCH:-$(/usr/bin/uname -m)}"
case "$ARCH" in
    arm64|x86_64) ;;
    *)
        echo "错误：不支持的架构：$ARCH" >&2
        exit 1
        ;;
esac

for bin in "$APP/Contents/MacOS/BetterScreen" "$APP/Contents/MacOS/BetterScreenRecovery"; do
    file_info="$(/usr/bin/file -b "$bin")"
    case "$file_info" in
        *Mach-O*"$ARCH"*) ;;
        *)
            echo "错误：$bin 架构与目标 $ARCH 不匹配（实际：$file_info）" >&2
            exit 1
            ;;
    esac
done

OUT_PKG="${OUT_PKG:-build/BetterScreen-${VERSION}-macOS-${ARCH}.pkg}"
mkdir -p "$(dirname "$OUT_PKG")"

WORK="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/betterscreen-pkg.XXXXXX")"
chmod 700 "$WORK"
trap 'rm -rf "$WORK"' EXIT

PKGROOT="$WORK/pkgroot"
SCRIPTS_DIR="$WORK/scripts"
RESOURCES_DIR="$WORK/resources"
mkdir -p "$PKGROOT/Applications" "$SCRIPTS_DIR" "$RESOURCES_DIR"

/usr/bin/ditto "$APP" "$PKGROOT/Applications/BetterScreen.app"
if [ -n "$(/usr/bin/find -P "$PKGROOT/Applications/BetterScreen.app" -type l -print -quit)" ]; then
    echo "错误：待打包的 BetterScreen.app 内包含不允许的符号链接" >&2
    exit 1
fi
/usr/bin/xattr -crs "$PKGROOT/Applications/BetterScreen.app" 2>/dev/null || true
/usr/bin/codesign --verify --strict "$PKGROOT/Applications/BetterScreen.app/Contents/MacOS/BetterScreenRecovery"
/usr/bin/codesign --verify --strict "$PKGROOT/Applications/BetterScreen.app"

# 禁用 BundleIsRelocatable，确保 macOS 安装器始终固定安装到 /Applications/BetterScreen.app
cat > "$WORK/components.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<array>
  <dict>
    <key>BundleHasStrictIdentifier</key>
    <true/>
    <key>BundleIsRelocatable</key>
    <false/>
    <key>BundleIsVersionChecked</key>
    <false/>
    <key>BundleOverwriteAction</key>
    <string>upgrade</string>
    <key>RootRelativeBundlePath</key>
    <string>Applications/BetterScreen.app</string>
  </dict>
</array>
</plist>
EOF

cat > "$SCRIPTS_DIR/postinstall" <<'POSTINSTALL'
#!/bin/bash
set -euo pipefail
umask 022

APP_PATH="/Applications/BetterScreen.app"
CLI_BIN="$APP_PATH/Contents/MacOS/BetterScreenRecovery"
CLI_LINK="/usr/local/bin/betterscreen"

if [ -L "$APP_PATH" ] || [ ! -d "$APP_PATH" ]; then
    echo "BetterScreen postinstall error: invalid app bundle at $APP_PATH" >&2
    exit 1
fi

# 1. 安全识别当前控制台图形登录用户（排除 root、loginwindow 与系统下划线账号如 _mbsetupuser）
CONSOLE_USER="$(/usr/bin/stat -f '%Su' /dev/console 2>/dev/null || true)"
CONSOLE_UID=0
CONSOLE_HOME=""
case "$CONSOLE_USER" in
    ''|root|loginwindow|_*|*[!A-Za-z0-9._-]*)
        CONSOLE_USER=""
        ;;
    *)
        RAW_UID="$(/usr/bin/id -u "$CONSOLE_USER" 2>/dev/null || echo 0)"
        case "$RAW_UID" in
            ''|*[!0-9]*) CONSOLE_UID=0 ;;
            *) CONSOLE_UID="$RAW_UID" ;;
        esac
        ;;
esac

if [ "$CONSOLE_UID" -ge 500 ] && [ -n "$CONSOLE_USER" ]; then
    CONSOLE_HOME="$(/usr/bin/dscl . -read "/Users/$CONSOLE_USER" NFSHomeDirectory 2>/dev/null | /usr/bin/sed -n 's/^NFSHomeDirectory: //p' || true)"
    if [ -z "$CONSOLE_HOME" ] || [ -L "$CONSOLE_HOME" ] || [ ! -d "$CONSOLE_HOME" ]; then
        CONSOLE_HOME=""
    fi
fi

# 2. 先保持 root 归属，拒绝包内符号链接并清除隔离属性、严格校验签名，消除提权 TOCTOU 窗口
if [ -n "$(/usr/bin/find -P "$APP_PATH" -type l -print -quit)" ]; then
    echo "BetterScreen postinstall error: disallowed symlink inside $APP_PATH" >&2
    exit 1
fi
/usr/sbin/chown -Rh root:wheel "$APP_PATH"
/usr/bin/xattr -crs "$APP_PATH" 2>/dev/null || true
if [ -L "$CLI_BIN" ] || [ ! -f "$CLI_BIN" ] || [ ! -x "$CLI_BIN" ]; then
    echo "BetterScreen postinstall error: missing executable $CLI_BIN" >&2
    exit 1
fi
/usr/bin/codesign --verify --strict "$CLI_BIN"
/usr/bin/codesign --verify --strict "$APP_PATH"

# 3. 卸载旧版与过期的 LaunchAgent，并干净停止正在运行的 BetterScreen / DisplayFocus 进程
if [ "$CONSOLE_UID" -ge 500 ] && [ -n "$CONSOLE_USER" ]; then
    /bin/launchctl bootout "gui/$CONSOLE_UID/com.holmes.displayfocus" 2>/dev/null || true
    /bin/launchctl bootout "gui/$CONSOLE_UID/com.betterscreen.app" 2>/dev/null || true
    if [ -n "$CONSOLE_HOME" ] && [ ! -L "$CONSOLE_HOME/Library" ] && [ ! -L "$CONSOLE_HOME/Library/LaunchAgents" ]; then
        LEGACY_AGENT="$CONSOLE_HOME/Library/LaunchAgents/com.holmes.displayfocus.plist"
        /usr/bin/sudo -u "$CONSOLE_USER" /bin/rm -f "$LEGACY_AGENT" 2>/dev/null || true
    fi
fi

/usr/bin/pkill -x BetterScreen 2>/dev/null || true
/usr/bin/pkill -x DisplayFocus 2>/dev/null || true
for _ in $(/usr/bin/seq 1 30); do
    if ! /usr/bin/pgrep -x BetterScreen >/dev/null 2>&1 && ! /usr/bin/pgrep -x DisplayFocus >/dev/null 2>&1; then
        break
    fi
    /bin/sleep 0.2
done

# 4. 在本次 root 安装会话内一步安装并启动 com.betterscreen.helper 免密后台守护（无需二次授权）
"$CLI_BIN" helper install

# 5. 仅当当前控制台用户属于本机 admin 组时，才将 /Applications/BetterScreen.app 归属为 "$CONSOLE_USER:admin"
#    以支持未来 1-click 免密自更新；非管理员则严格保持 root:wheel，防止标准用户劫持应用包或 CLI 目标
#    （/Library/PrivilegedHelperTools/com.betterscreen.helper 始终严格保持 root:wheel 0755）
if [ "$CONSOLE_UID" -ge 500 ] && [ -n "$CONSOLE_USER" ] && \
   /usr/sbin/dseditgroup -o checkmember -m "$CONSOLE_USER" admin >/dev/null 2>&1; then
    /usr/sbin/chown -Rh "${CONSOLE_USER}:admin" "$APP_PATH"
fi

# 6. 安全创建 /usr/local/bin/betterscreen CLI 软链接（防范符号链接劫持）
if [ -L /usr/local ] || [ -L /usr/local/bin ]; then
    echo "BetterScreen postinstall warning: /usr/local or /usr/local/bin is a symlink; skipping CLI symlink" >&2
else
    /bin/mkdir -p /usr/local/bin
    /bin/chmod 755 /usr/local/bin
    if [ -d "$CLI_LINK" ] && [ ! -L "$CLI_LINK" ]; then
        echo "BetterScreen postinstall warning: $CLI_LINK is a directory; skipping CLI symlink" >&2
    else
        /bin/ln -sfn "$CLI_BIN" "$CLI_LINK"
    fi
fi

# 7. 立即在当前用户图形会话中打开 BetterScreen.app
if [ "$CONSOLE_UID" -ge 500 ] && [ -n "$CONSOLE_USER" ]; then
    /bin/launchctl asuser "$CONSOLE_UID" /usr/bin/sudo -u "$CONSOLE_USER" /usr/bin/open "$APP_PATH" </dev/null >/dev/null 2>&1 || true
fi

exit 0
POSTINSTALL
chmod 755 "$SCRIPTS_DIR/postinstall"

cat > "$RESOURCES_DIR/welcome.html" <<EOF
<!DOCTYPE html>
<html lang="zh-Hans">
<head>
<meta charset="utf-8">
<title>BetterScreen ${VERSION}</title>
<style>
  :root {
    --bg: #F5F2EB;
    --card: #FAF8F4;
    --border: #E3DCCB;
    --text: #1F1E1B;
    --muted: #5C5852;
    --accent: #C96442;
    --badge-bg: #F1E4DA;
  }
  @media (prefers-color-scheme: dark) {
    :root {
      --bg: #1B1A18;
      --card: #242320;
      --border: #36342F;
      --text: #F3EFE6;
      --muted: #B6AFA4;
      --accent: #D97757;
      --badge-bg: #352721;
    }
  }
  body {
    margin: 0;
    padding: 20px 24px;
    background: var(--bg);
    color: var(--text);
    font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", "Helvetica Neue", sans-serif;
    font-size: 13px;
    line-height: 1.55;
  }
  .header {
    display: flex;
    align-items: center;
    gap: 10px;
    margin-bottom: 12px;
  }
  h1 {
    margin: 0;
    font-size: 21px;
    font-weight: 700;
    letter-spacing: -0.02em;
  }
  .badge {
    display: inline-block;
    padding: 2px 9px;
    border-radius: 999px;
    background: var(--badge-bg);
    color: var(--accent);
    font-size: 11px;
    font-weight: 600;
  }
  .lead {
    margin: 0 0 14px 0;
    color: var(--muted);
  }
  .card {
    background: var(--card);
    border: 1px solid var(--border);
    border-radius: 10px;
    padding: 13px 16px;
    margin-bottom: 12px;
  }
  .card h2 {
    margin: 0 0 8px 0;
    font-size: 13px;
    font-weight: 600;
    color: var(--accent);
  }
  ul {
    margin: 0;
    padding-left: 18px;
  }
  li {
    margin: 4px 0;
  }
  .note {
    font-size: 12px;
    color: var(--muted);
  }
</style>
</head>
<body>
  <div class="header">
    <h1>BetterScreen</h1>
    <span class="badge">v${VERSION} · ${ARCH}</span>
  </div>
  <p class="lead">轻量开源的 macOS 显示与电源工具：开盖仅外屏 · 全黑真无头远控 · 永久免密合盖不休眠。<br>Lightweight open-source macOS display &amp; power utility: Open-lid external-only · All-black headless · Permanent passwordless no-sleep.</p>

  <div class="card">
    <h2>本次单次授权将自动完成 / Included in this one-step install</h2>
    <ul>
      <li>安装 <strong>BetterScreen.app</strong> 到 <code>/Applications/BetterScreen.app</code>（并支持未来一键免密自动更新）。</li>
      <li>安装并启动受限 root 守护服务 <strong>com.betterscreen.helper</strong>，后续切换「合盖不休眠」与 HiDPI 永久免输密码、关机重启不失效。</li>
      <li>创建命令行工具软链接 <code>/usr/local/bin/betterscreen</code>，安装完成后自动打开菜单栏应用。</li>
    </ul>
  </div>

  <p class="note"><strong>System Requirements / 系统要求：</strong>macOS 14.0 或更高版本（${ARCH}）。仅需输入一次管理员密码即可全部就绪。</p>
</body>
</html>
EOF

cat > "$RESOURCES_DIR/conclusion.html" <<EOF
<!DOCTYPE html>
<html lang="zh-Hans">
<head>
<meta charset="utf-8">
<title>BetterScreen ${VERSION} 安装完成</title>
<style>
  :root {
    --bg: #F5F2EB;
    --card: #FAF8F4;
    --border: #E3DCCB;
    --text: #1F1E1B;
    --muted: #5C5852;
    --accent: #C96442;
    --code-bg: #EDE7DA;
  }
  @media (prefers-color-scheme: dark) {
    :root {
      --bg: #1B1A18;
      --card: #242320;
      --border: #36342F;
      --text: #F3EFE6;
      --muted: #B6AFA4;
      --accent: #D97757;
      --code-bg: #2E2C28;
    }
  }
  body {
    margin: 0;
    padding: 20px 24px;
    background: var(--bg);
    color: var(--text);
    font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", "Helvetica Neue", sans-serif;
    font-size: 13px;
    line-height: 1.55;
  }
  h1 {
    margin: 0 0 8px 0;
    font-size: 20px;
    font-weight: 700;
    color: var(--accent);
  }
  .lead {
    margin: 0 0 14px 0;
    color: var(--muted);
  }
  .card {
    background: var(--card);
    border: 1px solid var(--border);
    border-radius: 10px;
    padding: 13px 16px;
    margin-bottom: 12px;
  }
  .card h2 {
    margin: 0 0 8px 0;
    font-size: 13px;
    font-weight: 600;
  }
  ul {
    margin: 0;
    padding-left: 18px;
  }
  li {
    margin: 5px 0;
  }
  code {
    background: var(--code-bg);
    padding: 1px 5px;
    border-radius: 4px;
    font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
    font-size: 12px;
  }
</style>
</head>
<body>
  <h1>BetterScreen v${VERSION} 已就绪 / Ready to Use</h1>
  <p class="lead">BetterScreen 菜单栏应用已自动启动，免密后台守护服务与命令行工具均已配置完成。<br>BetterScreen is now running in your menu bar with the passwordless helper daemon and CLI active.</p>

  <div class="card">
    <h2>快速开始 / Quick Start</h2>
    <ul>
      <li>点击屏幕顶部菜单栏中的 <strong>BetterScreen</strong> 图标即可切换外接屏、无头模式、合盖不休眠、缩放与调光。</li>
      <li>默认全局无头模式快捷键：<code>⌃⌥⌘H</code>（带防误触倒计时，重启 Mac 自动恢复物理屏）。</li>
      <li>终端常用命令：<code>betterscreen status</code> · <code>betterscreen nosleep on</code> · <code>betterscreen headless on</code></li>
    </ul>
  </div>

  <p class="lead" style="font-size:12px;">后续新版本可在菜单栏内直接一键更新，无需再次下载安装包。<br>Future updates can be installed in one click right from the menu bar.</p>
</body>
</html>
EOF

cat > "$WORK/distribution.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
    <title>BetterScreen ${VERSION}</title>
    <organization>com.betterscreen</organization>
    <domains enable_localSystem="true" enable_currentUserHome="false" enable_anywhere="false"/>
    <options customize="never" require-scripts="false" rootVolumeOnly="true" hostArchitectures="${ARCH}"/>
    <volume-check>
        <allowed-os-versions>
            <os-version min="14.0"/>
        </allowed-os-versions>
    </volume-check>
    <welcome file="welcome.html" mime-type="text/html"/>
    <conclusion file="conclusion.html" mime-type="text/html"/>
    <choices-outline>
        <line choice="default">
            <line choice="com.betterscreen.app.pkg"/>
        </line>
    </choices-outline>
    <choice id="default"/>
    <choice id="com.betterscreen.app.pkg" visible="false">
        <pkg-ref id="com.betterscreen.app.pkg"/>
    </choice>
    <pkg-ref id="com.betterscreen.app.pkg" version="${VERSION}" onConclusion="none">BetterScreen-component.pkg</pkg-ref>
</installer-gui-script>
EOF

/usr/bin/pkgbuild \
    --root "$PKGROOT" \
    --install-location "/" \
    --component-plist "$WORK/components.plist" \
    --scripts "$SCRIPTS_DIR" \
    --identifier "com.betterscreen.app.pkg" \
    --version "$VERSION" \
    --ownership recommended \
    "$WORK/BetterScreen-component.pkg"

/usr/bin/productbuild \
    --distribution "$WORK/distribution.xml" \
    --package-path "$WORK" \
    --resources "$RESOURCES_DIR" \
    "$OUT_PKG"

# 验证生成的 .pkg 签名状态（预期未公证/未签名）与完整解包结构
echo "--- pkgutil --check-signature ---"
SIG_OUT="$(/usr/sbin/pkgutil --check-signature "$OUT_PKG" 2>&1 || true)"
echo "$SIG_OUT"
case "$SIG_OUT" in
    *Status:*) ;;
    *)
        echo "错误：pkgutil --check-signature 输出异常" >&2
        exit 1
        ;;
esac

echo "--- pkgutil --expand-full inspection ---"
EXPANDED="$WORK/expanded"
/usr/sbin/pkgutil --expand-full "$OUT_PKG" "$EXPANDED"

test -f "$EXPANDED/Distribution"
grep -q "hostArchitectures=\"${ARCH}\"" "$EXPANDED/Distribution"
grep -q 'min="14.0"' "$EXPANDED/Distribution"
test -f "$EXPANDED/Resources/welcome.html"
test -f "$EXPANDED/Resources/conclusion.html"
test -x "$EXPANDED/BetterScreen-component.pkg/Scripts/postinstall"
test -x "$EXPANDED/BetterScreen-component.pkg/Payload/Applications/BetterScreen.app/Contents/MacOS/BetterScreen"
test -x "$EXPANDED/BetterScreen-component.pkg/Payload/Applications/BetterScreen.app/Contents/MacOS/BetterScreenRecovery"
if grep -q 'relocatable="true"' "$EXPANDED/BetterScreen-component.pkg/PackageInfo"; then
    echo "错误：PackageInfo 中 BundleIsRelocatable 仍为 true" >&2
    exit 1
fi
if [ -n "$(/usr/bin/find -P "$EXPANDED/BetterScreen-component.pkg/Payload/Applications/BetterScreen.app" -type l -print -quit)" ]; then
    echo "错误：解包后的 BetterScreen.app 包含不允许的符号链接" >&2
    exit 1
fi
/usr/bin/codesign --verify --strict "$EXPANDED/BetterScreen-component.pkg/Payload/Applications/BetterScreen.app/Contents/MacOS/BetterScreenRecovery"
/usr/bin/codesign --verify --strict "$EXPANDED/BetterScreen-component.pkg/Payload/Applications/BetterScreen.app"

PKG_SHA="$(/usr/bin/shasum -a 256 "$OUT_PKG" | /usr/bin/awk '{print $1}')"
PKG_SIZE="$(/usr/bin/stat -f '%z' "$OUT_PKG")"
echo "PKG: $OUT_PKG (${PKG_SIZE} bytes, sha256: ${PKG_SHA})"
