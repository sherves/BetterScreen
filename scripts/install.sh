#!/bin/bash
# BetterScreen 零门槛单行终端安装/卸载脚本（零 Gatekeeper 拦截 · 零 Xcode/CLT/Python/Homebrew 依赖）
# 安装/更新：curl -fsSL https://raw.githubusercontent.com/sherves/BetterScreen/main/scripts/install.sh | bash
# 卸载：    curl -fsSL https://raw.githubusercontent.com/sherves/BetterScreen/main/scripts/install.sh | bash -s -- --uninstall
# 指定版本：curl -fsSL https://raw.githubusercontent.com/sherves/BetterScreen/main/scripts/install.sh | BETTERSCREEN_VERSION=0.12.0 bash
set -euo pipefail
umask 022

REPO="sherves/BetterScreen"
APP_DST="/Applications/BetterScreen.app"
CLI_LINK="/usr/local/bin/betterscreen"
BUNDLE_ID="com.betterscreen.app"
AGENT_LABEL="com.betterscreen.app"
LEGACY_AGENT_LABEL="com.holmes.displayfocus"
HELPER_LABEL="com.betterscreen.helper"
LEGACY_HELPER_LABEL="com.holmes.displayfocus.helper"

WORK=""
ROOT_WORK=""
TARGET_USER=""
TARGET_UID=0
TARGET_HOME=""

log() {
    printf '[BetterScreen] %s\n' "$*"
}

warn() {
    printf '[BetterScreen] 警告 / Warning: %s\n' "$*" >&2
}

die() {
    printf '[BetterScreen] 错误 / Error: %s\n' "$*" >&2
    exit 1
}

cleanup() {
    if [ -n "$ROOT_WORK" ]; then
        if [ "${EUID:-$(/usr/bin/id -u)}" -eq 0 ]; then
            /bin/rm -rf "$ROOT_WORK" 2>/dev/null || true
        elif /usr/bin/sudo -n true 2>/dev/null; then
            /usr/bin/sudo /bin/rm -rf "$ROOT_WORK" 2>/dev/null || true
        fi
    fi
    if [ -n "$WORK" ] && [ -d "$WORK" ]; then
        /bin/rm -rf "$WORK" 2>/dev/null || true
    fi
}
trap cleanup EXIT

usage() {
    cat <<'EOF'
BetterScreen Installer / 安装与卸载脚本

Usage / 用法:
  Install / Upgrade (安装或更新):
    curl -fsSL https://raw.githubusercontent.com/sherves/BetterScreen/main/scripts/install.sh | bash

  Install specific version (安装指定版本):
    curl -fsSL https://raw.githubusercontent.com/sherves/BetterScreen/main/scripts/install.sh | BETTERSCREEN_VERSION=0.12.0 bash
    curl -fsSL https://raw.githubusercontent.com/sherves/BetterScreen/main/scripts/install.sh | bash -s -- --version 0.12.0

  Uninstall (完整卸载):
    curl -fsSL https://raw.githubusercontent.com/sherves/BetterScreen/main/scripts/install.sh | bash -s -- --uninstall

Options / 选项:
  --version <ver>   Pin release version (e.g. 0.12.0 or v0.12.0)
  --uninstall       Stop app, remove LaunchAgent, root helper, BetterScreen.app and CLI link
  -h, --help        Show this help message
EOF
}

validate_url() {
    local url="$1"
    if [[ ! "$url" =~ ^https://(api\.github\.com|github\.com|objects\.githubusercontent\.com|release-assets\.githubusercontent\.com)(/[^[:space:]]*)?$ ]]; then
        die "拒绝非白名单或非 HTTPS 地址：$url / Rejected non-allowlisted or non-HTTPS URL: $url"
    fi
}

safe_download() {
    local url="$1"
    local dest="$2"
    local accept="${3:-application/octet-stream}"
    local hops=0

    while [ "$hops" -lt 6 ]; do
        validate_url "$url"
        local hdr="$WORK/hdr.$$.$hops"
        local http_code
        if ! http_code="$(/usr/bin/curl -fsS --proto '=https' --tlsv1.2 \
            --connect-timeout 15 --max-time 180 --max-filesize 104857600 \
            -H "Accept: $accept" \
            -H "User-Agent: BetterScreen-Installer/1.0" \
            -D "$hdr" -o "$dest" -w '%{http_code}' "$url")"; then
            /bin/rm -f "$hdr"
            die "下载失败：$url / Download failed: $url"
        fi
        case "$http_code" in
            200)
                /bin/rm -f "$hdr"
                return 0
                ;;
            301|302|303|307|308)
                local next_url
                next_url="$(/usr/bin/awk 'tolower($0) ~ /^location:[ \t]*/ { sub(/^[^:]+:[ \t]*/, ""); sub(/\r$/, ""); print; exit }' "$hdr")"
                /bin/rm -f "$hdr"
                [ -n "$next_url" ] || die "重定向缺少 Location 头 / Redirect missing Location header"
                url="$next_url"
                hops=$((hops + 1))
                ;;
            *)
                /bin/rm -f "$hdr"
                die "意外 HTTP 状态码 $http_code：$url / Unexpected HTTP status $http_code: $url"
                ;;
        esac
    done
    die "重定向次数过多 / Too many HTTP redirects"
}

resolve_target_user() {
    if [ "${EUID:-$(/usr/bin/id -u)}" -ne 0 ]; then
        TARGET_USER="$(/usr/bin/id -un)"
        TARGET_UID="$(/usr/bin/id -u)"
        TARGET_HOME="${HOME:-}"
    else
        local cand="${SUDO_USER:-}"
        if [ -z "$cand" ] || [ "$cand" = "root" ]; then
            cand="$(/usr/bin/stat -f '%Su' /dev/console 2>/dev/null || true)"
        fi
        case "$cand" in
            ''|root|loginwindow|_*)
                die "请以普通 macOS 管理员账号运行（勿直接以 root 运行）/ Please run as a regular macOS admin user, not root."
                ;;
        esac
        TARGET_USER="$cand"
        TARGET_UID="$(/usr/bin/id -u "$TARGET_USER" 2>/dev/null || echo 0)"
        TARGET_HOME="$(/usr/bin/dscl . -read "/Users/$TARGET_USER" NFSHomeDirectory 2>/dev/null | /usr/bin/sed -n 's/^NFSHomeDirectory: //p' || true)"
    fi

    case "$TARGET_USER" in
        ''|root|loginwindow|_*|*[!A-Za-z0-9._-]*) die "无效用户名：$TARGET_USER / Invalid user name" ;;
    esac
    case "$TARGET_UID" in
        ''|*[!0-9]*) die "无效用户 UID：$TARGET_UID / Invalid UID" ;;
    esac
    if [ "$TARGET_UID" -lt 500 ]; then
        die "请使用普通 macOS 用户账号运行（UID=$TARGET_UID）/ Please run as a standard macOS login user."
    fi
    if [ -z "$TARGET_HOME" ] || [ ! -d "$TARGET_HOME" ] || [ -L "$TARGET_HOME" ]; then
        die "无法确认用户主目录 / Could not resolve user home directory."
    fi
}

check_platform() {
    if [ "$(/usr/bin/uname -s)" != "Darwin" ]; then
        die "仅支持 macOS 系统 / BetterScreen is macOS-only."
    fi

    local os_ver major
    os_ver="$(/usr/bin/sw_vers -productVersion)"
    major="${os_ver%%.*}"
    case "$major" in
        ''|*[!0-9]*) die "无法识别 macOS 版本：$os_ver / Could not detect macOS version" ;;
    esac
    if [ "$major" -lt 14 ]; then
        die "需要 macOS 14.0 或更高版本（当前：$os_ver）/ macOS 14.0+ is required (current: $os_ver)."
    fi
}

detect_arch() {
    local arch
    arch="$(/usr/bin/uname -m)"
    if [ "$arch" = "x86_64" ] && [ "$(/usr/sbin/sysctl -in sysctl.proc_translated 2>/dev/null || echo 0)" = "1" ]; then
        arch="arm64"
    fi
    case "$arch" in
        arm64|x86_64) printf '%s\n' "$arch" ;;
        *) die "不支持的 CPU 架构：$arch / Unsupported architecture: $arch" ;;
    esac
}

ensure_sudo() {
    if [ "${EUID:-$(/usr/bin/id -u)}" -eq 0 ]; then
        return 0
    fi
    if /usr/bin/sudo -n true 2>/dev/null; then
        return 0
    fi
    if [ ! -r /dev/tty ]; then
        die "需要管理员权限（sudo），请在交互式终端中运行 / Administrator privileges (sudo) required; run in an interactive Terminal."
    fi
    log "需要输入一次管理员密码（仅此一次，用于安装应用并启用免密后台服务）..."
    log "Enter your macOS admin password once (installs app + passwordless root helper)..."
    /usr/bin/sudo -v </dev/tty || die "管理员授权失败或已取消 / sudo authentication failed or cancelled."
}

run_root() {
    if [ "${EUID:-$(/usr/bin/id -u)}" -eq 0 ]; then
        "$@"
    else
        /usr/bin/sudo "$@"
    fi
}

rm_as_target_user() {
    local path="$1"
    if [ "${EUID:-$(/usr/bin/id -u)}" -eq 0 ]; then
        /usr/bin/sudo -u "$TARGET_USER" /bin/rm -f "$path" 2>/dev/null || true
    else
        /bin/rm -f "$path" 2>/dev/null || true
    fi
}

stop_running_apps() {
    /bin/launchctl bootout "gui/$TARGET_UID/$AGENT_LABEL" 2>/dev/null || true
    /bin/launchctl bootout "gui/$TARGET_UID/$LEGACY_AGENT_LABEL" 2>/dev/null || true

    if [ ! -L "$TARGET_HOME/Library" ] && [ ! -L "$TARGET_HOME/Library/LaunchAgents" ]; then
        rm_as_target_user "$TARGET_HOME/Library/LaunchAgents/${LEGACY_AGENT_LABEL}.plist"
    fi

    /usr/bin/pkill -x BetterScreen 2>/dev/null || true
    /usr/bin/pkill -x DisplayFocus 2>/dev/null || true
    local i
    for i in $(/usr/bin/seq 1 30); do
        if ! /usr/bin/pgrep -x BetterScreen >/dev/null 2>&1 && ! /usr/bin/pgrep -x DisplayFocus >/dev/null 2>&1; then
            break
        fi
        /bin/sleep 0.2
    done
}

parse_release_json() {
    local json_path="$1"
    local arch="$2"
    local allow_prerelease="$3"

    /usr/bin/osascript -l JavaScript - "$json_path" "$arch" "$allow_prerelease" <<'JXA'
ObjC.import("Foundation");

function run(argv) {
  var path = argv[0];
  var arch = argv[1];
  var allowPre = argv[2] === "1";

  var data = $.NSData.dataWithContentsOfFile(path);
  if (!data) {
    throw new Error("Could not read release JSON");
  }
  var str = ObjC.unwrap($.NSString.alloc.initWithDataEncoding(data, $.NSUTF8StringEncoding));
  var rel = JSON.parse(str);
  if (!rel || typeof rel !== "object") {
    throw new Error("Invalid release JSON");
  }
  if (rel.draft) {
    throw new Error("Release is a draft");
  }
  if (rel.prerelease && !allowPre) {
    throw new Error("Latest release is marked prerelease");
  }

  var tag = String(rel.tag_name || "").trim();
  var ver = tag.replace(/^[vV]/, "");
  if (!/^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$/.test(ver)) {
    throw new Error("Unexpected release version: " + tag);
  }

  var assets = Array.isArray(rel.assets) ? rel.assets : [];
  var preferredName = "BetterScreen-" + ver + "-macOS-" + arch + ".zip";
  var suffix = "-macOS-" + arch + ".zip";
  var zipAsset = null;
  var sumsAsset = null;

  for (var i = 0; i < assets.length; i++) {
    var a = assets[i];
    if (!a || !a.name || !a.browser_download_url) continue;
    if (a.name === preferredName) {
      zipAsset = a;
    } else if (!zipAsset && a.name.indexOf("BetterScreen-") === 0 && a.name.slice(-suffix.length) === suffix) {
      zipAsset = a;
    }
    if (a.name === "SHA256SUMS.txt") {
      sumsAsset = a;
    }
  }

  if (!zipAsset) {
    throw new Error("No macOS " + arch + " zip asset found in release " + tag);
  }
  if (!sumsAsset) {
    throw new Error("SHA256SUMS.txt asset missing in release " + tag);
  }

  return [ver, zipAsset.name, zipAsset.browser_download_url, sumsAsset.browser_download_url].join("\n");
}
JXA
}

extract_expected_sha256() {
    local sums_file="$1"
    local asset_name="$2"
    /usr/bin/awk -v target="$asset_name" '
        /^[0-9A-Fa-f]{64}[ \t]+/ {
            line = $0
            sub(/\r$/, "", line)
            hash = tolower(substr(line, 1, 64))
            name = substr(line, 65)
            sub(/^[ \t]+/, "", name)
            sub(/^\*/, "", name)
            sub(/^\.\//, "", name)
            sub(/[ \t]+$/, "", name)
            if (name == target) {
                if (found && hash != matched) {
                    conflict = 1
                    exit 2
                }
                found = 1
                matched = hash
            }
        }
        END {
            if (conflict) {
                exit 2
            }
            if (found) {
                print matched
            }
        }
    ' "$sums_file"
}

verify_macho_arch() {
    local bin_path="$1"
    local expected_arch="$2"
    local as_root="${3:-0}"
    local info
    if [ "$as_root" = "1" ]; then
        info="$(run_root /usr/bin/file -b "$bin_path")"
    else
        info="$(/usr/bin/file -b "$bin_path")"
    fi
    case "$info" in
        *Mach-O*"$expected_arch"*) return 0 ;;
        *) die "可执行文件架构不匹配：$bin_path（需要 $expected_arch，实际：$info）/ Binary architecture mismatch" ;;
    esac
}

install_betterscreen() {
    check_platform
    resolve_target_user

    local arch
    arch="$(detect_arch)"

    WORK="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/betterscreen-install.XXXXXX")"
    /bin/chmod 700 "$WORK"

    local api_url allow_pre="0"
    if [ -n "${BETTERSCREEN_VERSION:-}" ]; then
        local pin="${BETTERSCREEN_VERSION#[vV]}"
        if ! printf '%s\n' "$pin" | /usr/bin/grep -Eq '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'; then
            die "无效的版本号格式：$BETTERSCREEN_VERSION（示例：0.10.0）/ Invalid version format: $BETTERSCREEN_VERSION"
        fi
        api_url="https://api.github.com/repos/${REPO}/releases/tags/v${pin}"
        allow_pre="1"
        log "正在获取 BetterScreen v${pin}（${arch}）发布信息..."
    else
        api_url="https://api.github.com/repos/${REPO}/releases/latest"
        log "正在查询 BetterScreen 最新正式版（${arch}）..."
    fi

    safe_download "$api_url" "$WORK/release.json" "application/vnd.github+json"

    local parsed
    if ! parsed="$(parse_release_json "$WORK/release.json" "$arch" "$allow_pre")"; then
        die "无法解析 GitHub Release 元数据或未找到 ${arch} 构建 / Failed to parse release metadata for ${arch}."
    fi

    local rel_ver asset_name zip_url sums_url
    rel_ver="$(printf '%s\n' "$parsed" | /usr/bin/sed -n '1p')"
    asset_name="$(printf '%s\n' "$parsed" | /usr/bin/sed -n '2p')"
    zip_url="$(printf '%s\n' "$parsed" | /usr/bin/sed -n '3p')"
    sums_url="$(printf '%s\n' "$parsed" | /usr/bin/sed -n '4p')"

    if ! printf '%s\n' "$asset_name" | /usr/bin/grep -Eq '^[A-Za-z0-9._-]+\.zip$'; then
        die "不安全的安装包文件名：$asset_name / Unsafe asset filename"
    fi
    validate_url "$zip_url"
    validate_url "$sums_url"

    log "正在下载 BetterScreen v${rel_ver}（${asset_name}）与 SHA256SUMS.txt..."
    safe_download "$zip_url" "$WORK/$asset_name"
    safe_download "$sums_url" "$WORK/SHA256SUMS.txt"

    local expected_sha actual_sha
    if ! expected_sha="$(extract_expected_sha256 "$WORK/SHA256SUMS.txt" "$asset_name")"; then
        die "SHA256SUMS.txt 存在冲突或无效校验项：${asset_name} / Conflicting or invalid checksum entries for ${asset_name}."
    fi
    if ! printf '%s\n' "$expected_sha" | /usr/bin/grep -Eq '^[0-9a-f]{64}$'; then
        die "SHA256SUMS.txt 中未找到 ${asset_name} 的有效校验值 / Missing valid SHA-256 entry for ${asset_name}."
    fi

    actual_sha="$(/usr/bin/shasum -a 256 "$WORK/$asset_name" | /usr/bin/awk '{print tolower($1)}')"
    if [ "$actual_sha" != "$expected_sha" ]; then
        die "SHA-256 校验失败（期望 ${expected_sha}，实际 ${actual_sha}）/ SHA-256 checksum mismatch!"
    fi
    log "SHA-256 校验通过 (${actual_sha:0:12}...)"

    # 提权前快速预检（确保下载包有效再请求 sudo 密码）
    local extract_dir="$WORK/extract"
    /bin/mkdir -p "$extract_dir"
    /usr/bin/ditto -xk "$WORK/$asset_name" "$extract_dir"

    local staged_app="$extract_dir/BetterScreen.app"
    if [ -L "$staged_app" ] || [ ! -d "$staged_app" ]; then
        die "压缩包中缺少有效的 BetterScreen.app / Archive does not contain a valid BetterScreen.app."
    fi
    if [ -n "$(/usr/bin/find -P "$staged_app" -type l -print -quit)" ]; then
        die "压缩包内包含不允许的符号链接 / Archive contains disallowed symlinks."
    fi

    /usr/bin/xattr -crs "$staged_app" 2>/dev/null || true

    local bid app_ver
    bid="$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$staged_app/Contents/Info.plist" 2>/dev/null || true)"
    [ "$bid" = "$BUNDLE_ID" ] || die "Bundle ID 不匹配（期望 $BUNDLE_ID，实际：$bid）/ Unexpected CFBundleIdentifier."
    app_ver="$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$staged_app/Contents/Info.plist" 2>/dev/null || true)"
    [ "$app_ver" = "$rel_ver" ] || die "应用版本号不匹配（期望 $rel_ver，实际：$app_ver）/ Bundle version mismatch."

    local gui_bin="$staged_app/Contents/MacOS/BetterScreen"
    local cli_bin="$staged_app/Contents/MacOS/BetterScreenRecovery"
    if [ -L "$gui_bin" ] || [ ! -f "$gui_bin" ] || [ ! -x "$gui_bin" ] || \
       [ -L "$cli_bin" ] || [ ! -f "$cli_bin" ] || [ ! -x "$cli_bin" ]; then
        die "应用包缺少有效可执行文件 / Missing executable binaries in app bundle."
    fi
    if /usr/bin/cmp -s "$gui_bin" "$cli_bin"; then
        die "应用包二进制异常（GUI 与 Recovery 相同）/ Invalid app bundle binaries."
    fi

    verify_macho_arch "$gui_bin" "$arch" 0
    verify_macho_arch "$cli_bin" "$arch" 0
    /usr/bin/codesign --verify --strict "$cli_bin" || die "BetterScreenRecovery 签名校验失败 / Code signature verification failed."
    /usr/bin/codesign --verify --strict "$staged_app" || die "BetterScreen.app 签名校验失败 / App bundle signature verification failed."
    log "应用签名与架构（${arch}）预检通过。"

    if [ -L /Applications ] || [ ! -d /Applications ]; then
        die "/Applications 不是有效目录，拒绝安装 / Refusing to install into invalid /Applications directory."
    fi
    if [ -L "$APP_DST" ]; then
        die "$APP_DST 是符号链接，拒绝覆盖以防安全风险 / Refusing to replace symlink at $APP_DST."
    fi

    ensure_sudo

    # 提权后在 root 独占 0700 目录中重新校验 zip 的 SHA-256 并独立解包验证，彻底消除 sudo 密码等待期间的 TOCTOU
    ROOT_WORK="$(run_root /usr/bin/mktemp -d /Applications/.BetterScreen-stage.XXXXXX)"
    run_root /bin/chmod 700 "$ROOT_WORK"
    run_root /usr/sbin/chown root:wheel "$ROOT_WORK"

    run_root /bin/cp -f "$WORK/$asset_name" "$ROOT_WORK/archive.zip"
    run_root /usr/sbin/chown root:wheel "$ROOT_WORK/archive.zip"
    run_root /bin/chmod 600 "$ROOT_WORK/archive.zip"

    local root_sha
    root_sha="$(run_root /usr/bin/shasum -a 256 "$ROOT_WORK/archive.zip" | /usr/bin/awk '{print tolower($1)}')"
    if [ "$root_sha" != "$expected_sha" ]; then
        die "特权阶段 SHA-256 复验失败（疑似安装期间文件被篡改）/ Privileged SHA-256 re-verification failed!"
    fi

    run_root /bin/mkdir -m 0700 "$ROOT_WORK/extract"
    run_root /usr/bin/ditto -xk "$ROOT_WORK/archive.zip" "$ROOT_WORK/extract"

    local root_stage_app="$ROOT_WORK/extract/BetterScreen.app"
    local backup_app="$ROOT_WORK/backup.app"

    if run_root /bin/test -L "$root_stage_app" || ! run_root /bin/test -d "$root_stage_app"; then
        die "特权解包后缺少有效的 BetterScreen.app / Missing valid BetterScreen.app after privileged extract."
    fi
    if [ -n "$(run_root /usr/bin/find -P "$root_stage_app" -type l -print -quit)" ]; then
        die "特权解包后检测到不允许的符号链接 / Disallowed symlink detected inside privileged stage."
    fi

    run_root /usr/sbin/chown -Rh root:wheel "$root_stage_app"
    run_root /usr/bin/xattr -crs "$root_stage_app" 2>/dev/null || true

    local root_bid root_ver
    root_bid="$(run_root /usr/bin/plutil -extract CFBundleIdentifier raw -o - "$root_stage_app/Contents/Info.plist" 2>/dev/null || true)"
    [ "$root_bid" = "$BUNDLE_ID" ] || die "特权阶段 Bundle ID 校验失败 / Privileged CFBundleIdentifier check failed."
    root_ver="$(run_root /usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$root_stage_app/Contents/Info.plist" 2>/dev/null || true)"
    [ "$root_ver" = "$rel_ver" ] || die "特权阶段版本号校验失败（期望 $rel_ver，实际：$root_ver）/ Privileged bundle version check failed."

    local root_gui="$root_stage_app/Contents/MacOS/BetterScreen"
    local root_cli="$root_stage_app/Contents/MacOS/BetterScreenRecovery"
    if run_root /bin/test -L "$root_gui" || ! run_root /bin/test -f "$root_gui" || ! run_root /bin/test -x "$root_gui" || \
       run_root /bin/test -L "$root_cli" || ! run_root /bin/test -f "$root_cli" || ! run_root /bin/test -x "$root_cli"; then
        die "特权阶段应用包缺少有效可执行文件 / Missing executables in privileged stage."
    fi
    if run_root /usr/bin/cmp -s "$root_gui" "$root_cli"; then
        die "特权阶段应用包二进制异常 / Invalid binaries in privileged stage."
    fi

    verify_macho_arch "$root_gui" "$arch" 1
    verify_macho_arch "$root_cli" "$arch" 1
    run_root /usr/bin/codesign --verify --strict "$root_cli" || die "特权阶段 BetterScreenRecovery 签名校验失败 / Privileged CLI codesign failed."
    run_root /usr/bin/codesign --verify --strict "$root_stage_app" || die "特权阶段 BetterScreen.app 签名校验失败 / Privileged app codesign failed."

    log "正在停止旧版本并原子安装到 $APP_DST..."
    stop_running_apps

    if run_root /bin/test -L "$APP_DST"; then
        die "$APP_DST 是符号链接，拒绝覆盖 / Refusing to replace symlink at $APP_DST."
    fi

    local had_old=0
    if run_root /bin/test -d "$APP_DST"; then
        had_old=1
        run_root /bin/mv "$APP_DST" "$backup_app"
    fi

    if ! run_root /bin/mv "$root_stage_app" "$APP_DST"; then
        if [ "$had_old" -eq 1 ] && run_root /bin/test -d "$backup_app"; then
            run_root /bin/mv "$backup_app" "$APP_DST" || true
        fi
        die "原子替换 $APP_DST 失败，已恢复旧版本 / Atomic swap failed (rolled back)."
    fi

    log "正在安装并启动免密 root 后台服务（$HELPER_LABEL）..."
    if ! run_root "$APP_DST/Contents/MacOS/BetterScreenRecovery" helper install; then
        warn "免密后台服务安装失败，正在回滚应用安装..."
        run_root /bin/rm -rf "$APP_DST" || true
        if [ "$had_old" -eq 1 ] && run_root /bin/test -d "$backup_app"; then
            run_root /bin/mv "$backup_app" "$APP_DST" || true
        fi
        die "后台服务安装失败，已回滚 / Root helper installation failed (rolled back)."
    fi

    # 仅当目标用户确为本机 admin 组成员时才将 .app 归属为 "$TARGET_USER:admin" 支持免密一键自更新；
    # 否则严格保持 root:wheel；helper 始终为 root:wheel 0755
    if /usr/sbin/dseditgroup -o checkmember -m "$TARGET_USER" admin >/dev/null 2>&1; then
        run_root /usr/sbin/chown -Rh "${TARGET_USER}:admin" "$APP_DST"
    fi
    run_root /usr/bin/xattr -crs "$APP_DST" 2>/dev/null || true
    run_root /bin/rm -rf "$ROOT_WORK"
    ROOT_WORK=""

    # 安全链接 CLI 并清理旧版 displayfocus 链接
    if [ -L /usr/local ] || [ -L /usr/local/bin ]; then
        warn "/usr/local 或 /usr/local/bin 为符号链接，跳过创建 $CLI_LINK。"
    else
        run_root /bin/mkdir -p /usr/local/bin
        run_root /bin/chmod 755 /usr/local/bin
        if [ -d "$CLI_LINK" ] && [ ! -L "$CLI_LINK" ]; then
            warn "$CLI_LINK 是目录，跳过创建 CLI 软链接。"
        else
            run_root /bin/ln -sfn "$APP_DST/Contents/MacOS/BetterScreenRecovery" "$CLI_LINK"
        fi
    fi

    if [ ! -L "$TARGET_HOME/.local" ] && [ ! -L "$TARGET_HOME/.local/bin" ]; then
        local legacy_cli="$TARGET_HOME/.local/bin/displayfocus"
        if [ -L "$legacy_cli" ] || [ -f "$legacy_cli" ]; then
            rm_as_target_user "$legacy_cli"
        fi
    fi

    log "正在启动 BetterScreen..."
    if [ "${EUID:-$(/usr/bin/id -u)}" -eq 0 ]; then
        /bin/launchctl asuser "$TARGET_UID" /usr/bin/sudo -u "$TARGET_USER" /usr/bin/open "$APP_DST" </dev/null >/dev/null 2>&1 || true
    else
        /usr/bin/open "$APP_DST" </dev/null >/dev/null 2>&1 || true
    fi

    printf '\n'
    log "✅ BetterScreen v${root_ver} (${arch}) 安装完成并已启动！"
    log "   菜单栏应用：$APP_DST"
    log "   命令行工具：$CLI_LINK（试试：betterscreen status）"
    log "   免密后台守护：$HELPER_LABEL（已运行，合盖不休眠与 HiDPI 永久免密码）"
    log "   如需卸载：curl -fsSL https://raw.githubusercontent.com/${REPO}/main/scripts/install.sh | bash -s -- --uninstall"
}

uninstall_betterscreen() {
    check_platform
    resolve_target_user
    ensure_sudo

    log "正在卸载 BetterScreen..."
    stop_running_apps

    if [ ! -L "$TARGET_HOME/Library" ] && [ ! -L "$TARGET_HOME/Library/LaunchAgents" ]; then
        rm_as_target_user "$TARGET_HOME/Library/LaunchAgents/${AGENT_LABEL}.plist"
    fi

    # 直接以 root 卸载并清理 BetterScreen 及旧版 DisplayFocus 的 LaunchDaemon 与文件（绝不以 root 执行用户可写二进制）
    run_root /bin/launchctl bootout "system/${HELPER_LABEL}" 2>/dev/null || true
    run_root /bin/launchctl bootout "system/${LEGACY_HELPER_LABEL}" 2>/dev/null || true
    run_root /bin/rm -f \
        "/Library/LaunchDaemons/${HELPER_LABEL}.plist" \
        "/Library/PrivilegedHelperTools/${HELPER_LABEL}" \
        "/var/run/${HELPER_LABEL}.sock" \
        "/Library/LaunchDaemons/${LEGACY_HELPER_LABEL}.plist" \
        "/Library/PrivilegedHelperTools/${LEGACY_HELPER_LABEL}" \
        "/var/run/${LEGACY_HELPER_LABEL}.sock"
    if [ ! -L "/Library/Application Support/BetterScreen" ]; then
        run_root /bin/rm -f "/Library/Application Support/BetterScreen/power.json"
        run_root /bin/rmdir "/Library/Application Support/BetterScreen" 2>/dev/null || true
    fi
    if [ ! -L "/Library/Application Support/DisplayFocus" ]; then
        run_root /bin/rm -f "/Library/Application Support/DisplayFocus/power.json"
        run_root /bin/rmdir "/Library/Application Support/DisplayFocus" 2>/dev/null || true
    fi

    if [ -L "$APP_DST" ]; then
        run_root /bin/rm -f "$APP_DST"
    elif [ -d "$APP_DST" ]; then
        run_root /bin/rm -rf "$APP_DST"
    fi

    if [ ! -L /usr/local ] && [ ! -L /usr/local/bin ]; then
        if [ -L "$CLI_LINK" ] || [ -f "$CLI_LINK" ]; then
            run_root /bin/rm -f "$CLI_LINK"
        fi
    fi

    if [ ! -L "$TARGET_HOME/.local" ] && [ ! -L "$TARGET_HOME/.local/bin" ]; then
        local legacy_cli="$TARGET_HOME/.local/bin/displayfocus"
        if [ -L "$legacy_cli" ]; then
            rm_as_target_user "$legacy_cli"
        fi
    fi

    log "✅ BetterScreen 已完整卸载（应用、登录项、免密后台守护与 CLI 软链接均已清理）。"
    if /usr/bin/pmset -g 2>/dev/null | /usr/bin/grep -Eq 'SleepDisabled[[:space:]]+1'; then
        log "提示：当前系统仍处于「合盖不休眠 (SleepDisabled = 1)」，如需恢复正常合盖休眠请运行：sudo pmset -a disablesleep 0"
    fi
}

main() {
    local mode="install"
    while [ "$#" -gt 0 ]; do
        case "$1" in
            --uninstall|-u)
                mode="uninstall"
                shift
                ;;
            --version|-v)
                [ "$#" -ge 2 ] || die "--version 需要提供版本号参数 / --version requires a value"
                BETTERSCREEN_VERSION="$2"
                shift 2
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            *)
                die "未知参数：$1（使用 --help 查看用法）/ Unknown option: $1"
                ;;
        esac
    done

    if [ "$mode" = "uninstall" ]; then
        uninstall_betterscreen
    else
        install_betterscreen
    fi
}

main "$@"
