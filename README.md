<p align="center">
  <img src="Resources/BrandIcon.png" width="96" height="96" alt="BetterScreen Icon">
</p>

<h1 align="center">BetterScreen</h1>

<p align="center">
  <strong>Lightweight, zero-dependency, open-source macOS alternative to BetterDisplay / Lunar BlackOut / Clamshell.</strong><br>
  <strong>Open-lid external-only switching, All-Black True Headless Mode, and permanent passwordless lid-closed no-sleep.</strong><br>
  <strong>轻量零依赖开源 macOS 显示与电源工具（BetterDisplay / Lunar BlackOut / Clamshell 开源替代）：开盖仅外屏 · 全黑真无头远控 · 永久免密合盖不休眠</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-13%2B-000000?logo=apple" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Apple%20Silicon-arm64%20Native-38BDF8" alt="Apple Silicon Native">
  <img src="https://img.shields.io/badge/Intel-x86__64-6366F1" alt="Intel x86_64">
  <img src="https://img.shields.io/badge/Swift-Zero%20Dependencies-F05138?logo=swift&logoColor=white" alt="Pure Swift">
  <img src="https://img.shields.io/badge/License-MIT-22C55E" alt="MIT License">
</p>

---

> **English** · **[中文说明](#-中文介绍)** · **[Downloads](#-download--install)** · **[CLI Reference](#-cli-reference)** · **[Architecture & Safety](#-safety--architecture)**

## Why BetterScreen?

Want to keep your MacBook lid **open** for better cooling, keyboard, trackpad, and Touch ID while working exclusively on an external monitor? Or turn your MacBook into an **all-black, privacy-safe remote workstation** for RustDesk / AI agents — without buying a physical HDMI dummy plug, paying for closed-source apps, or re-typing your admin password every single time?

**BetterScreen** is a lightweight, zero-dependency, open-source macOS alternative to BetterDisplay / Lunar BlackOut / Clamshell, packing five daily MacBook display & power workflows into a single **~2 MB, MIT-licensed native Swift** menu bar app + CLI:

| Feature | What it solves | Highlights |
| --- | --- | --- |
| **Auto External-Only (Open-Lid)** | Shut off the built-in display automatically when plugged into an external monitor — keep lid open for thermals, keyboard & Touch ID | Native **Apple Silicon (`arm64`)** & Intel support; preserves native resolution & high refresh rate (e.g. `2560×1440@144Hz`); **~1s auto-recovery on HDMI unplug** including Apple Silicon headless-fallback recovery |
| **All-Black True Headless Mode** | Keep every physical screen completely dark while RustDesk / remote desktop renders a crisp Retina desktop | Spawns native `CGVirtualDisplay` matching your MacBook's built-in HiDPI resolution (e.g. `1512×982 HiDPI / 3024×1964`), holds wake assertions, disables all physical screens at `.forSession` scope — **reboot 100% cancels headless** |
| **Global Hotkey + Anti-Misclick Countdown** | Toggle headless mode from any app or remote session without Accessibility permissions | Carbon `RegisterEventHotKey` (default `⌃⌥⌘H`, customizable in Settings) pops an always-on-top countdown confirmation panel (3/5/8/10s): hands-free auto-confirm for remote use, `Esc` / Cancel to abort locally |
| **Permanent Lid-Closed No-Sleep** | Run closed-lid AI tasks, builds, or remote sessions without macOS or third-party apps resetting `SleepDisabled` | Persists `/Library/Application Support/BetterScreen/power.json`; root `LaunchDaemon` re-applies `pmset -a disablesleep 1` on boot **and** uses kernel event-driven `notify(3)` + `poll(-1)` (**0 idle timer wakeups**) to instantaneously block external resets |
| **One-Time Auth, Passwordless Forever** | Stop typing your admin password every time you toggle lid-sleep or HiDPI overrides | Optional locked-down `root` helper (`com.betterscreen.helper`) over a `root:admin` (`0660`) Unix socket with `getpeereid` verification & strict JSON allowlist (**no arbitrary shell execution**) |
| **Built-In Display Toolbox** | Everyday screen tweaks without installing 4 separate utilities | Zero-password IOKit Keep-Awake, per-display refresh-rate & resolution/HiDPI switcher, software gamma dimming & warm/cool scenes (Day/Read/Movie/Night), and global macOS text size presets |
| **Auto-Update & Safe Self-Update** | Stay current with GitHub Releases without manual redownloads or broken installs | Toggleable once-on-launch check (zero background polling, at most once per 24h after wake), strict 4-host HTTPS allowlist + redirect validation, mandatory SHA-256 & `codesign --verify --strict` + Mach-O arch verification, atomic rollback-safe self-replace via menu bar or `betterscreen update` |

---

## Real-World Workflows

- **Desk Setup (Open-Lid Clamshell Alternative)**: Plug in your external monitor → after 4 seconds of stability, the built-in panel turns off while keeping your external monitor's exact resolution and 144Hz refresh rate. Unplug the cable → the independent `BetterScreenRecovery` watchdog restores the built-in screen in ~1 second (even when Apple Silicon WindowServer enters headless fallback and drops the disabled display from `CGSGetDisplayList`).
- **Remote Control / AI Agent / Overnight Workstation**: Enable **Permanent Lid-Closed No-Sleep** once (survives reboots!), then trigger **All-Black True Headless Mode** via menu bar, `⌃⌥⌘H`, or `betterscreen headless on` in Terminal. Your physical MacBook stays pitch-black and private while RustDesk / remote clients see a sharp native Retina screen. Exit via `⌃⌥⌘H`, `betterscreen headless off` (`betterscreen headless-off`), or simply rebooting the Mac.
- **Zero-Friction Daily Toggles**: Authorize the `root` background helper once via Touch ID/password; after that, toggling `betterscreen nosleep on` / `betterscreen allowsleep` / HiDPI overrides from either the menu bar or Terminal is instant and completely passwordless.

---

## Download & Install

### Option 1 — Fastest One-Line Installer (Zero Gatekeeper Warning · Zero Xcode/CLT Required)

Runs on any stock macOS 13+ Mac using only built-in Apple utilities. Prompts for `sudo` **once** to verify SHA-256 + `codesign`, install `/Applications/BetterScreen.app` (user-owned for passwordless future updates), install & start the passwordless root helper (`com.betterscreen.helper`), symlink `/usr/local/bin/betterscreen`, and open **BetterScreen** immediately:

```bash
curl -fsSL https://raw.githubusercontent.com/sherves/BetterScreen/main/scripts/install.sh | bash
```

To completely uninstall (stops LaunchAgent, uninstalls root helper, removes app and CLI symlink):

```bash
curl -fsSL https://raw.githubusercontent.com/sherves/BetterScreen/main/scripts/install.sh | bash -s -- --uninstall
```

### Option 2 — One-Step GUI `.pkg` Installer (1 Password Does Everything)

- **Apple Silicon (`arm64`, v0.10.0)**: [`Downloads/0.10.0/BetterScreen-0.10.0-macOS-arm64.pkg`](Downloads/0.10.0/BetterScreen-0.10.0-macOS-arm64.pkg) ([SHA256](Downloads/0.10.0/SHA256SUMS.txt))
- Installs `/Applications/BetterScreen.app`, configures the passwordless `com.betterscreen.helper` root daemon, symlinks `/usr/local/bin/betterscreen`, and launches **BetterScreen** automatically on completion.
- *Note*: Because the `.pkg` is open-source / unsigned (no paid Apple Developer ID), macOS Gatekeeper may ask you once to **Right-Click → Open** or allow it in **System Settings → Privacy & Security → Open Anyway**.

### Option 3 — Portable `.zip` Bundle

Prebuilt ad-hoc signed app bundles (with SHA-256 checksums) are available in `Downloads/`:

- **Apple Silicon (`arm64`, M-series Macs — v0.10.0)**:
  - [`Downloads/0.10.0/BetterScreen-0.10.0-macOS-arm64.zip`](Downloads/0.10.0/BetterScreen-0.10.0-macOS-arm64.zip) ([SHA256](Downloads/0.10.0/SHA256SUMS.txt))
- **Intel (`x86_64`, legacy v0.5.0 pre-rebrand build)**:
  - [`Downloads/0.5.0/DisplayFocus-0.5.0-macOS-x86_64.zip`](Downloads/0.5.0/DisplayFocus-0.5.0-macOS-x86_64.zip) ([SHA256](Downloads/0.5.0/SHA256SUMS.txt))

1. Unzip and move the **complete** `BetterScreen.app` bundle (keep `Contents/MacOS/BetterScreenRecovery` intact) into `/Applications/BetterScreen.app`.
2. Open **BetterScreen**. It appears in the menu bar, maintains its login LaunchAgent (`com.betterscreen.app`, automatically retiring any legacy pre-0.9.0 LaunchAgent), and starts automatic external-only switching when a real extended external display is connected.
3. *(Optional, one-time)* Click **「开启免密管理员服务（仅授权一次 · 重启保留）」** in the menu bar (or run `betterscreen helper install`) to enable permanent reboot-surviving Lid-Closed No-Sleep and passwordless toggling (automatically migrating any legacy pre-0.9.0 root helper and `power.json`).

### Build from Source

Requirements: macOS 13+, Swift Command Line Tools or Xcode, and an awake graphical session for fixture checks. **Zero external Swift packages.** Builds target the host architecture (`arm64` or `x86_64`).

```bash
git clone https://github.com/sherves/BetterScreen.git
cd BetterScreen
bash scripts/check.sh       # 45 automated safety, IPC, updater, kernel-event guard, migration & watchdog checks + SOURCE-SHA256 verification
bash scripts/build.sh       # Produces build/BetterScreen.app and .build/release/betterscreen
bash scripts/build-pkg.sh   # Optional: produces build/BetterScreen-<version>-macOS-<arch>.pkg
```

If SwiftPM is unavailable, run `bash scripts/build-swiftc.sh`.

---

## CLI Reference

The bundled CLI lives at `/Applications/BetterScreen.app/Contents/MacOS/BetterScreenRecovery` (symlinked automatically to `/usr/local/bin/betterscreen` by `install.sh` and `.pkg`, or manually to `~/.local/bin/betterscreen`).

```bash
# Status & read-only diagnostics
betterscreen status
betterscreen diagnose
betterscreen list

# GitHub release update check & SHA-256 verified self-update
betterscreen update check            # Default when running `betterscreen update`
betterscreen update install [--gui]  # Downloads, verifies SHA-256 + codesign, replaces & relaunches

# All-Black True Headless Mode (session-only; reboot always restores physical screens)
betterscreen headless on [1512x982] [--no-hidpi] [--nosleep]
betterscreen headless off            # Alias: betterscreen headless-off
betterscreen headless status

# Permanent Lid-Closed No-Sleep & Passwordless Root Helper
betterscreen helper install          # One-time auth: installs root LaunchDaemon
betterscreen helper status
betterscreen helper uninstall
betterscreen nosleep on              # Persists across shutdown/reboot when helper is installed
betterscreen nosleep off             # Alias: betterscreen allowsleep
betterscreen nosleep status

# Zero-password Keep-Awake (IOKit assertions)
betterscreen awake on|off|status

# External-only automation, resolution, refresh rate, HiDPI & software dimming
betterscreen auto on|off|status
betterscreen enable-builtin
betterscreen login on|off|status
betterscreen res <displayID> 2560x1440@144
betterscreen hz <displayID> 144
betterscreen scale <displayID>
betterscreen hidpi <displayID> on|off|status
betterscreen scene <displayID> day|read|movie|night
```

To completely stop the app and restore the built-in panel:

```bash
"/Applications/BetterScreen.app/Contents/MacOS/BetterScreenRecovery" login off
"/Applications/BetterScreen.app/Contents/MacOS/BetterScreenRecovery" enable-builtin
```

---

## Safety & Architecture

- **Independent Recovery Watchdog**: Before disabling the built-in display, `DisplayTrial` writes a boot-scoped (`kern.bootsessionuuid`), tokenized ticket and completes a ready handshake with a separate `BetterScreenRecovery` process. Even if the GUI exits or crashes, the watchdog stays alive and restores the built-in display on external disconnect.
- **Apple Silicon Offline & Headless Recovery**: On Apple Silicon, disabling the built-in display clears `CGDisplayCreateUUIDFromDisplayID` to `nil`, and unplugging the last external monitor pushes WindowServer into headless fallback (omitting the disabled panel from `CGSGetDisplayList`). BetterScreen matches the exact physical panel via saved `vendor`/`model`/`serial` and safe non-colliding ID wake-up, then strictly verifies exact UUID readback.
- **Session-Only Headless vs. Persistent No-Sleep**: Headless Mode uses `.forSession` disables + boot-scoped tickets so rebooting **always** brings back physical displays. Only Lid-Closed No-Sleep is persisted in `/Library/Application Support/BetterScreen/power.json` and re-applied at boot by the locked-down root daemon.
- **Least-Privilege Helper Security**: The optional root helper binary is staged atomically inside `/Library/PrivilegedHelperTools` with `umask 022`, SHA-256 + `codesign --verify --strict`, and `root:wheel` (`0755`) permissions (never copying LaunchDaemon plists/configs from user-writable temp directories). Its Unix socket is created under `umask 0177`, verified with `lstat`/`lchown` (`root:admin 0660`), authenticated via `getpeereid`, strictly validates and re-serializes HiDPI override plists against an explicit key/type allowlist, and **never executes arbitrary shell commands**.
- **SHA-256 & Codesign Verified Self-Update**: `UpdateManager` uses a streaming `URLSessionDataDelegate` enforcing a strict HTTPS 4-host allowlist (`api.github.com`, `github.com`, `objects.githubusercontent.com`, `release-assets.githubusercontent.com`) pre-request and on every redirect hop with hard download byte caps (2 MB API / 1 MB checksums / 100 MB archive). Downloads are verified against `SHA256SUMS.txt` using streaming `CryptoKit.SHA256`, recursively `lstat`-checked for zero symlinks/special files, validated for `CFBundleIdentifier`, SemVer non-downgrade, pure Mach-O `MH_EXECUTE` slice bounds (no CLT shim), and dual `codesign --verify --strict` on both `BetterScreen` and `BetterScreenRecovery`, then synchronously atomically swapped (with rollback and root-staged SHA-256 re-verification when elevated) before restarting via `launchctl kickstart -k`.
- **Privacy**: Zero telemetry and zero analytics. The only optional network request is a single toggleable GitHub Releases check (~8s after launch, plus at most once per 24h after wake); disable **「启动时自动检查 GitHub 更新」** in Settings for strictly offline operation. All preferences, tickets, and configs stay strictly on your Mac.

See [DESIGN.md](DESIGN.md), [TESTING.md](TESTING.md), [CHANGELOG.md](CHANGELOG.md), and [CONTRIBUTING.md](CONTRIBUTING.md).

---

## Validation & Known Boundaries

- **0.10.0 (Apple Silicon `arm64`)**: Added Boot/Launch GitHub Auto-Update Check + One-Click Safe Self-Update (`UpdateManager`, strict 4-host HTTPS allowlist + redirect guard, mandatory `SHA256SUMS.txt` streaming `CryptoKit.SHA256` + `codesign --verify --strict` + pure Mach-O arch verification, rollback-safe atomic swap, warm terracotta update banner + Settings update card, `betterscreen update [check|install]`) alongside two zero-friction friend installers (`scripts/install.sh` zero-Gatekeeper / zero-CLT one-liner + `scripts/build-pkg.sh` one-step GUI `.pkg` installer). Passed **45 automated checks** + 2 watchdog fixtures + `SOURCE-SHA256.json` verification + zero-warning SwiftPM/`swiftc` builds + `pkgutil --expand-full` `.pkg` verification.
- **0.9.1 (Apple Silicon `arm64`)**: Redesigned the menu bar UI and app/brand icons into a cohesive adaptive warm editorial aesthetic (warm parchment Light Mode, warm espresso charcoal Dark Mode, terracotta clay accent, muted sage/ochre semantic colors, and matching espresso-terracotta icon) while keeping `DisplayCore` and `com.betterscreen.helper` protocol `0.9.0` untouched (zero re-auth on upgrade). Visually verified Light & Dark offscreen renders plus **39 automated checks** + 2 watchdog fixtures + `SOURCE-SHA256.json` verification + zero-warning release build & strict ad-hoc signature.
- **0.9.0 (Apple Silicon `arm64`)**: Full rebrand to **BetterScreen** (`BetterScreen.app`, `betterscreen` CLI, `BetterScreenRecovery`, `com.betterscreen.app`, `com.betterscreen.helper` protocol `0.9.0`, `BETTERSCREEN_FIXTURES`, `'BSHK'` hotkey signature, `0xB501:0x0001` virtual display) plus clean automatic retirement & `power.json`/recovery-ticket migration from legacy pre-0.9.0 LaunchAgent/LaunchDaemon installs. Passed **39 automated checks** + 2 independent watchdog fixtures + `SOURCE-SHA256.json` integrity verification + zero-warning SwiftPM & `swiftc` release builds + strict ad-hoc signature verification.
- **0.8.4 (Apple Silicon `arm64`)**: Full security, black-screen recovery, and concurrency hardening pass: atomic root-staged `codesign`-verified helper install, synchronous passwordless `uninstall` + `launchctl bootout`, `POLLHUP`/EOF dead-fd recovery, `NSLock`-synchronized boot/guard `pmset` enforcement with 150ms coalescing + 6/60s rate limit + 1 MB startup log cap, strict HiDPI plist schema allowlist + re-serialization, `recoveryFailed`/stale/orphaned-handoff black-screen deadlock fixes, `proc_pidpath` PID-reuse protection, AppKit window-visibility popover bridge, non-blocking `@MainActor` mutations, and `SoftwareLight` LUT/debounce hardening.
- **0.8.3 (Apple Silicon `arm64`)**: Ultra-low-power event-driven architecture (0 idle timer wakeups in root daemon via Darwin `notify_register_file_descriptor` + `poll(-1)`, zero idle status-bar redraws & popover-gated UI refresh in the menu bar app).
- **0.6.x–0.7.0 (Apple Silicon `arm64`)**: Live hardware readback verified open-lid disable/confirm/enable/revert preserving `2560×1440@144Hz`, physical HDMI unplug headless-fallback recovery, and `CGVirtualDisplay` runtime verification.
- **0.5.0 (Intel `x86_64`, legacy pre-rebrand)**: Validated on Intel/OpenCore RTX 3060 Laptop (macOS 26.7.1) with LaunchAgent auto-switch and `2560×1440@144Hz` preservation.
- **Boundaries**: Uses private SkyLight (`CGSConfigureDisplayEnabled` / `SLSConfigureDisplayEnabled`) and CoreGraphics (`CGVirtualDisplay`) APIs whose behavior may change in future macOS releases. Please remember to disable **Lid-Closed No-Sleep** before putting your MacBook into a backpack to prevent overheating.

---

## 中文介绍

**BetterScreen** 是一款轻量、零依赖、MIT 开源的 macOS 显示与电源管理工具（BetterDisplay / Lunar BlackOut / Clamshell 开源替代，**Apple Silicon `arm64` 原生 + Intel `x86_64`**）——体积约 2 MB、无遥测，一站式解决 MacBook 外接显示器与远程操控的五大高频痛点：

### 核心卖点

1. **开盖自动仅外屏 · 拔线 1 秒自动恢复内屏**
   - 插上外接显示器稳定 4 秒后自动停用 MacBook 内建屏，**保持开盖散热、键盘、触控板与 Touch ID 完整可用**，原样保留外屏原生分辨率与高刷新率（如 `2560×1440@144Hz`）。
   - 专门攻克 Apple Silicon 两大底层坑：停用内屏后 UUID 变 `nil` 的硬件标识匹配，以及拔掉最后一个外屏触发 WindowServer 无头兜底导致内屏从 `CGSGetDisplayList` 消失的秒级唤醒恢复；由独立守护进程 `BetterScreenRecovery` 监控，即使主界面退出也能在拔线后自动亮回内屏。
2. **全黑真无头模式 · 远程办公 / RustDesk / AI 挂机神器**
   - 无需购买 HDMI 显卡欺骗器！一键或快捷键即可创建与 MacBook 内建屏**原生 Retina 分辨率一致**的软件虚拟显示器（如 `1512×982 HiDPI / 3024×1964`），自动保持系统唤醒并关闭全部实体屏幕（内屏 + 外屏），让物理机身全黑防窥、远控画面清晰流畅。
   - **重启 100% 自动取消**：虚拟屏与物理屏停用均严格限定在当前会话（`.forSession` + `kern.bootsessionuuid`），随时可通过菜单栏、快捷键、`betterscreen headless off`（或 `betterscreen headless-off`）或直接重启 Mac 恢复所有物理屏幕，绝不锁死黑屏。
3. **全局快捷键 + 防误触倒计时弹窗**
   - 基于系统 Carbon 全局热键（默认 `⌃⌥⌘H`，**无需辅助功能权限**，设置页可自由录制或停用），任意界面或远控中按下即弹出置顶确认窗：默认 5 秒（支持 3/5/8/10 秒）无操作自动生效，按 `Esc` 或点「取消」即可阻止误切。
4. **真正永久的「合盖不休眠」· 重启保留 + 零功耗内核级防覆盖**
   - macOS 原生 `pmset -a disablesleep 1` 在关机/重启后会被系统重置，且部分远控软件在电池供电下还会定期把它悄悄改回 `0`。BetterScreen 通过系统级 `root` 后台服务（`LaunchDaemon`）将配置持久化至 `/Library/Application Support/BetterScreen/power.json`，**每次开机自动重新生效**，并以**纯内核事件驱动（`notify(3)` + `poll(-1)`，空闲 0 定时唤醒、0.0% CPU，带 `POLLHUP` 自愈与防风暴限流）**毫秒级拦截第三方软件或电源切换引发的意外重置（装包携带前请运行 `betterscreen allowsleep` 关闭，防止闷热）。
5. **一次授权，后续永久免输密码**
   - 首次通过 macOS Touch ID / 密码授权安装受限的 `root` 后台服务（root 目录下原子暂存 + SHA-256/`codesign` 校验、`root:wheel 0755`，本地 `umask 0177` 创建的 `root:admin 0660` Unix Socket + `getpeereid` 管理员校验，严格字段白名单、禁止任意 shell）后，以后无论在菜单栏还是终端切换 **合盖不休眠（`betterscreen nosleep on` / `betterscreen allowsleep`）** 或 **写入/移除 HiDPI 覆盖文件**，全部零弹窗秒切。
6. **内置实用显示工具箱**
   - 免密码防空闲息屏/休眠（IOKit 电源断言）、刷新率与分辨率/HiDPI 快捷切换、Gamma 软件调光与日间/阅读/观影/夜间色温场景、全局系统文字大小快捷调节。
7. **开机/启动自动检查更新 · 一键校验安全自更新**
   - 启动约 8 秒后低优先级静默检查一次 GitHub Releases（零后台轮询；唤醒后最多 24 小时检查一次，设置页可随时关闭实现纯离线运行）。
   - 发现新版本时在顶部展示陶土红提示条，一键完成 4 域名 HTTPS 白名单下载、强制 `SHA256SUMS.txt` 流式哈希校验、`codesign --verify --strict` 与原生 Mach-O 架构校验，以及带回滚保护的原子替换并自动重启；亦支持终端 `betterscreen update check|install`。

### 快速安装与使用

- **方式一（最快推荐 · 零 Gatekeeper 拦截 · 零 Xcode/CLT 依赖 · 一条命令一次密码）**：
  ```bash
  curl -fsSL https://raw.githubusercontent.com/sherves/BetterScreen/main/scripts/install.sh | bash
  ```
  自动校验 SHA-256 与签名，安装 `/Applications/BetterScreen.app`（归属当前用户以便后续免密自更新）、自动部署 root 免密后台服务、链接 `/usr/local/bin/betterscreen` 并立即打开菜单栏图标。卸载只需运行：
  ```bash
  curl -fsSL https://raw.githubusercontent.com/sherves/BetterScreen/main/scripts/install.sh | bash -s -- --uninstall
  ```
- **方式二（一步式图形 `.pkg` 安装包 · Apple Silicon `arm64`，v0.10.0）**：下载 [`BetterScreen-0.10.0-macOS-arm64.pkg`](Downloads/0.10.0/BetterScreen-0.10.0-macOS-arm64.pkg)（[SHA256](Downloads/0.10.0/SHA256SUMS.txt)），一次密码自动装好 App、免密后台服务与 CLI 并自动启动（因开源包未做付费公证，首次打开若遇系统提示可**右键 → 打开**或在「系统设置 → 隐私与安全性」点击「仍要打开」）。
- **方式三（绿色 `.zip` 包）**：
  - **Apple Silicon（M 系列 Mac，v0.10.0）**：下载 [`BetterScreen-0.10.0-macOS-arm64.zip`](Downloads/0.10.0/BetterScreen-0.10.0-macOS-arm64.zip)，解压后把完整 `BetterScreen.app` 拖入「应用程序」打开。
  - **Intel Mac（x86_64，旧版 v0.5.0 历史包）**：下载 [`DisplayFocus-0.5.0-macOS-x86_64.zip`](Downloads/0.5.0/DisplayFocus-0.5.0-macOS-x86_64.zip)。
- 打开应用后点击菜单栏 **BetterScreen** 图标：
  - 若通过 `.zip` 手动安装，可点击 **「开启免密管理员服务（仅授权一次 · 重启保留）」**（或终端运行 `betterscreen helper install`），授权一次后即可永久免密并跨重启保持合盖不休眠（如机器曾装过旧版后台服务与登录启动项，将自动迁移配置并清理旧服务）。
  - 按 `⌃⌥⌘H` 或点击 **「开启全黑无头」** 即可进入/退出全黑真无头远控模式；有新版本时点击顶部 **「立即更新」** 或运行 `betterscreen update install` 即可一键安全升级。

## License

[MIT](LICENSE). Developed with AI assistance and owner-operated testing. This is an independent project, not an official component of Apple, NVIDIA, NullMoth, RustDesk, or any commercial display utility.
