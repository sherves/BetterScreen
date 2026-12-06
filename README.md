<p align="center">
  <img src="Resources/BrandIcon.png" width="104" height="104" alt="BetterScreen Icon">
</p>

<h1 align="center">BetterScreen</h1>

<p align="center">
  <strong>Replace BetterDisplay + Lunar BlackOut + Clamshell + HDMI Dummy Plugs — in one 2 MB, 0.0% idle-CPU, free &amp; open-source native macOS app.</strong><br>
  <sub>Open-Lid External-Only Switching · All-Black True Headless Mode · Permanent Passwordless Lid-Closed No-Sleep</sub>
</p>

<p align="center"><strong>English</strong> &nbsp;|&nbsp; <a href="README_zh-CN.md"><strong>🇨🇳 简体中文文档（中文介绍 &amp; 一键安装）</strong></a></p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Apple%20Silicon-arm64%20Native-38BDF8" alt="Apple Silicon arm64">
  <img src="https://img.shields.io/badge/Intel-x86__64-6366F1" alt="Intel x86_64">
  <img src="https://img.shields.io/badge/Swift-macOS%20Native-F05138?logo=swift&logoColor=white" alt="Swift macOS Native">
  <img src="https://img.shields.io/badge/Idle%20CPU-0.0%25%20%7C%200%20Wakeups-4A7C59" alt="0.0% Idle CPU">
  <a href="https://github.com/sherves/BetterScreen/releases/tag/v0.12.0"><img src="https://img.shields.io/badge/Release-v0.12.0-C96442" alt="Latest Release v0.12.0"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-22C55E" alt="MIT License"></a>
</p>

<p align="center">
  <a href="#-10-second-zero-friction-install">⚡ 10s Install</a> &nbsp;·&nbsp;
  <a href="#-why-betterscreen">🔥 Why BetterScreen?</a> &nbsp;·&nbsp;
  <a href="#-real-world-workflows">🎯 Workflows</a> &nbsp;·&nbsp;
  <a href="#-cli-reference">⌨️ CLI</a> &nbsp;·&nbsp;
  <a href="#-safety--architecture">🛡️ Security &amp; Architecture</a>
</p>

---

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/light-overview.png" width="380" alt="BetterScreen Eye-Care Light Mode — Warm Cream"><br>
      <sub><strong>Eye-Care Warm Cream — Day Mode</strong></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/dark-overview.png" width="380" alt="BetterScreen Eye-Care Night Mode — Midnight Blue"><br>
      <sub><strong>Eye-Care Midnight Blue — Night Mode</strong></sub>
    </td>
  </tr>
</table>

---

## ⚡ 10-Second Zero-Friction Install

### Option 1 — Recommended One-Line Installer *(Zero Gatekeeper Warnings · Zero Xcode / Homebrew / Python)*

Runs on any stock macOS 14+ Mac using **only built-in Apple binaries**. Enforces a strict 4-host HTTPS allowlist + root-staged SHA-256 & dual `codesign` verification, prompts for your password **once**, installs `/Applications/BetterScreen.app`, starts the passwordless root helper (`com.betterscreen.helper`), links `/usr/local/bin/betterscreen`, and launches **BetterScreen** immediately:

```bash
curl -fsSL https://raw.githubusercontent.com/sherves/BetterScreen/main/scripts/install.sh | bash
```

**Clean 1-line uninstall** (stops LaunchAgent, removes root helper, app, and CLI symlink):

```bash
curl -fsSL https://raw.githubusercontent.com/sherves/BetterScreen/main/scripts/install.sh | bash -s -- --uninstall
```

### Option 2 — Native macOS `.pkg` GUI Installer *(1 Wizard · 1 Password)*

- **Download Apple Silicon (`arm64`, v0.12.0)**: [**`BetterScreen-0.12.0-macOS-arm64.pkg`**](https://github.com/sherves/BetterScreen/releases/latest/download/BetterScreen-0.12.0-macOS-arm64.pkg) · [Repo Mirror](Downloads/0.12.0/BetterScreen-0.12.0-macOS-arm64.pkg) · [SHA256](Downloads/0.12.0/SHA256SUMS.txt)
- One wizard + one admin password installs `/Applications/BetterScreen.app`, configures the passwordless `com.betterscreen.helper` root daemon, links `/usr/local/bin/betterscreen`, and launches automatically.
- *Honest Gatekeeper note*: Because BetterScreen is free open-source software without a paid Apple Developer ID notarization, macOS may ask once on `.pkg` open — **Right-Click → Open** (or **System Settings → Privacy & Security → Open Anyway**). Want zero prompts? Use **Option 1** above.

### Option 3 — Portable `.zip` Archive

- **Apple Silicon (`arm64`, M-series Macs — v0.12.0)**: [**`BetterScreen-0.12.0-macOS-arm64.zip`**](https://github.com/sherves/BetterScreen/releases/latest/download/BetterScreen-0.12.0-macOS-arm64.zip) · [Repo Mirror](Downloads/0.12.0/BetterScreen-0.12.0-macOS-arm64.zip) · [SHA256](Downloads/0.12.0/SHA256SUMS.txt)
- **Intel (`x86_64`, legacy v0.5.0 pre-rebrand)**: [`Downloads/0.5.0/DisplayFocus-0.5.0-macOS-x86_64.zip`](Downloads/0.5.0/DisplayFocus-0.5.0-macOS-x86_64.zip) · [SHA256](Downloads/0.5.0/SHA256SUMS.txt) *(or [build v0.12.0 natively on Intel](#-build-from-source) in seconds)*

Unzip and drag the **complete** `BetterScreen.app` (keeping `Contents/MacOS/BetterScreenRecovery` intact) into `/Applications`, open it, and optionally click **「开启免密管理员服务」** in the menu bar (or run `betterscreen helper install`) once to enable permanent reboot-surviving no-sleep & passwordless toggles.

> **🔄 Built-In Auto-Updates (Zero Background Polling)**  
> BetterScreen checks GitHub Releases once ~8s after launch (plus at most once per 24h after wake; toggleable in Settings for strictly offline operation). When a new release lands, a warm terracotta banner lets you run a **1-click, SHA-256 + dual `codesign` + Mach-O verified, rollback-safe atomic self-update** — or run `betterscreen update install` in Terminal.

---

## 🔥 Why BetterScreen?

Why spend **$45+**, juggle 4 closed-source utilities plus a physical HDMI dummy plug, and burn background battery just to use your MacBook open-lid with a monitor or run it headless?

BetterScreen packs every daily MacBook display & power superpower into **one ~2 MB, zero-dependency, MIT-licensed native Swift app** running at **0.0% idle CPU and 0 idle timer wakeups**.

### BetterScreen vs. Typical $45+ Paid Stack

| Capability | **BetterScreen** *(Free · MIT · ~2 MB)* | **Typical $45+ Paid Combo** *(BetterDisplay Pro + Lunar Pro + Clamshell + HDMI Dummy Plug)* |
| --- | --- | --- |
| **Price & Source** | **$0 · 100% Open-Source (MIT)** | ~$45–$65+ across multiple closed-source licenses + dongle |
| **Bundle Footprint & Deps** | **~2 MB · Pure Swift · Zero Dependencies** | Multiple apps / Electron helpers / hardware dongle |
| **Idle Power & Wakeups** | **0.0% idle CPU · 0 idle timer wakeups** *(Darwin `notify(3)` + `poll(-1)`)* | Multiple background agents & periodic timers |
| **Open-Lid External-Only (144Hz+)** | **Built-in** — auto-off built-in panel, keeps keyboard/Touch ID & 144Hz+, **~1s HDMI unplug recovery** (even Apple Silicon headless fallback) | Requires paid BlackOut / screen-disconnect tier |
| **All-Black True Headless Mode** | **Built-in** — native Retina `CGVirtualDisplay`, **zero dummy plug**, RustDesk/AI-agent ready, **100% reboot-safe** | Requires physical HDMI dongle or paid virtual-display license |
| **Global Hotkey + Anti-Misclick** | **Built-in** — `⌃⌥⌘H` via Carbon (**zero Accessibility permission**), customizable + 3/5/8/10s auto-confirm countdown | Often requires Accessibility permissions or lacks hands-free remote countdown |
| **Permanent Lid-Closed No-Sleep** | **Built-in** — survives shutdown/reboot + **kernel event-driven guard** blocking third-party `pmset` resets on battery | Native `pmset` resets on reboot; battery remote apps silently override it |
| **Passwordless Root Toggles** | **Built-in** — authorize once via locked-down `root` daemon (`0660` Unix socket + `getpeereid` + strict allowlist, zero arbitrary shell) | Repeated `sudo`/password prompts or broad privileged helpers |
| **Display Toolbox** | **Built-in** — zero-password IOKit Keep-Awake, HiDPI & refresh switcher, gamma dimming & scenes, global text size | Split across separate menu bar utilities |
| **Install & Updates** | **1-line zero-Gatekeeper installer**, native `.pkg` wizard, & **1-click SHA-256 verified auto-updater** | Manual downloads or closed-source updaters |

### The 8 Killer Capabilities

1. **Open-Lid External-Only Switching (Apple Silicon & Intel)**  
   Plug in your external monitor → after 4 seconds of stability, BetterScreen turns off your built-in display while keeping your lid **open** for better cooling, keyboard, trackpad, and Touch ID, preserving exact native resolution & high refresh rates (e.g. `2560×1440@144Hz`). Unplug HDMI/DP → the independent `BetterScreenRecovery` watchdog restores the built-in display in **~1 second**, even when Apple Silicon WindowServer enters headless fallback and drops the disabled panel from `CGSGetDisplayList`.
2. **All-Black True Headless Mode (Zero Dummy Plug · 100% Reboot-Safe)**  
   Spawns a native CoreGraphics `CGVirtualDisplay` matching your MacBook's Retina HiDPI resolution (e.g. `1512×982 HiDPI / 3024×1964`), holds IOKit wake assertions, and disables all physical screens at `.forSession` scope. Your MacBook stays pitch-black and private on the desk while RustDesk / remote desktop / AI agents render a crisp Retina workspace — and **rebooting 100% cancels headless mode** so you can never lock yourself out.
3. **Global Hotkey (`⌃⌥⌘H`) + Anti-Misclick Countdown**  
   Powered by Carbon `RegisterEventHotKey` (**zero Accessibility permissions required**, recordable/disableable in Settings). Pressing it locally or over remote desktop opens an always-on-top countdown panel (3 / 5 / 8 / 10s): hands-free auto-confirm for remote use, `Esc` or Cancel to abort locally.
4. **Permanent Lid-Closed No-Sleep + Kernel Anti-Override Guard**  
   Plain `pmset -a disablesleep 1` resets on reboot — and third-party remote apps (such as battery-mode sleep managers) silently overwrite it back to `0`. BetterScreen persists `/Library/Application Support/BetterScreen/power.json`, re-enforces it automatically on every boot, and watches Darwin kernel power notifications to instantaneously re-assert `SleepDisabled = 1` if anything tries to reset it.
5. **Authorize Once, Passwordless Forever**  
   One-time Touch ID / admin password installs the locked-down `com.betterscreen.helper` root daemon (`root:wheel 0755`, `root:admin 0660` Unix socket, `getpeereid` peer check, strict JSON action allowlist, **zero arbitrary shell execution**). After that, toggling lid-closed no-sleep or HiDPI overrides from either the menu bar or Terminal is instant and passwordless.
6. **True Ultra-Low Power (`0.0%` Idle CPU · `0` Idle Wakeups)**  
   The root daemon sleeps inside blocking `poll(-1)` woken only by Darwin kernel `notify_register_file_descriptor` events (`<10ms` reaction, **0 idle timer wakeups/sec**). The menu bar app caches its icon once, performs zero background status-bar redraws, and gates display/IPC refreshes on actual popover window visibility.
7. **Claude-Inspired Warm Editorial UI + Built-In Display Toolbox**  
   Native SwiftUI + AppKit interface adapting seamlessly between warm parchment Light Mode and warm espresso charcoal Dark Mode — packing zero-password IOKit Keep-Awake, per-display refresh-rate & resolution/HiDPI switching, software gamma dimming & color-temperature scenes (`Day` / `Read` / `Movie` / `Night`), and global macOS text size presets.
8. **10-Second Friend Installers & 1-Click Verified Auto-Updater**  
   Share a single `curl | bash` line or `.pkg` file and friends are fully installed — app, passwordless root daemon, and CLI — in 10 seconds, with built-in SHA-256 & `codesign` verified 1-click updates forever after.

---

## 🎯 Real-World Workflows

- **Desk Setup (Open-Lid Clamshell Alternative)**: Plug in your 144Hz external monitor → built-in display shuts off automatically after 4s while keyboard, trackpad, Touch ID, and full airflow stay open. Unplug the cable to grab your laptop → built-in screen lights back up in ~1 second automatically.
- **Remote / RustDesk / Overnight AI Agent Box**: Enable **Permanent Lid-Closed No-Sleep** once (survives reboots and resists third-party battery overrides), then hit `⌃⌥⌘H` or run `betterscreen headless on`. Every physical screen turns completely black while RustDesk / AI agents drive a crisp Retina virtual screen. Exit with `⌃⌥⌘H`, `betterscreen headless off`, or a reboot.
- **Sharing with Friends in 10 Seconds**: Send them the one-line `install.sh` command (zero Gatekeeper warnings, zero Xcode/Homebrew needed) or the `.pkg` installer. One password sets up the app, passwordless root daemon, `betterscreen` CLI, and auto-updates — ready immediately.

---

## ⌨️ CLI Reference

The bundled CLI lives at `/Applications/BetterScreen.app/Contents/MacOS/BetterScreenRecovery` and is automatically symlinked to `/usr/local/bin/betterscreen` by `install.sh` and `.pkg`.

```bash
# Status & read-only diagnostics
betterscreen status
betterscreen diagnose
betterscreen list

# GitHub release update check & SHA-256 verified self-update
betterscreen update check                      # Default when running `betterscreen update`
betterscreen update install [--gui]            # Downloads, verifies SHA-256 + codesign, swaps & relaunches

# All-Black True Headless Mode (session-only; reboot always restores physical screens)
betterscreen headless on [1512x982] [--no-hidpi] [--nosleep]
betterscreen headless off                      # Alias: betterscreen headless-off
betterscreen headless status

# Permanent Lid-Closed No-Sleep & Passwordless Root Helper
betterscreen helper install                    # One-time auth: installs root LaunchDaemon
betterscreen helper status
betterscreen helper uninstall
betterscreen nosleep on                        # Persists across shutdown/reboot when helper is installed
betterscreen nosleep off                       # Alias: betterscreen allowsleep (run before packing in a bag!)
betterscreen nosleep status

# Zero-password Keep-Awake (IOKit assertions)
betterscreen awake on|off|status

# External-only automation, resolution, refresh rate, HiDPI & software dimming
betterscreen auto on|off|status
betterscreen enable-builtin
betterscreen login on|off|status
betterscreen res <displayID> 2560x1440@144
betterscreen hz <displayID> 144
betterscreen scale <displayID> [1920x1080]
betterscreen hidpi <displayID> on|off|status
betterscreen light <displayID> 80              # Software gamma dimming (0-100)
betterscreen temp <displayID> warm             # Color temperature (cool|standard|warm|0-100)
betterscreen scene <displayID> day|read|movie|night
betterscreen light-reset <displayID>
```

To completely disable the login agent and restore the built-in display:

```bash
"/Applications/BetterScreen.app/Contents/MacOS/BetterScreenRecovery" login off
"/Applications/BetterScreen.app/Contents/MacOS/BetterScreenRecovery" enable-builtin
```

---

## 🛠️ Build from Source

Requirements: **macOS 14+**, Xcode or Swift 6 toolchain, and an awake graphical session for fixture checks. Builds target your host architecture (`arm64` or `x86_64`).

```bash
git clone https://github.com/sherves/BetterScreen.git
cd BetterScreen
bash scripts/check.sh       # 45 automated safety, IPC, updater & security checks + 2 live watchdogs + SOURCE-SHA256 verification
swift test                  # 733 Swift Testing unit & remote-adapter contract tests
bash scripts/build.sh       # Produces build/BetterScreen.app and release betterscreen CLI
bash scripts/build-pkg.sh   # Optional: produces build/BetterScreen-<version>-macOS-<arch>.pkg
```

---

## 🛡️ Safety & Architecture

- **Independent Recovery Watchdog**: Before disabling the built-in panel, `DisplayTrial` writes a boot-scoped (`kern.bootsessionuuid`), tokenized ticket and completes a ready handshake with a separate `BetterScreenRecovery` process. Even if the GUI exits or crashes, the watchdog stays alive and restores the built-in screen on external disconnect.
- **Apple Silicon Offline & Headless-Fallback Recovery**: On Apple Silicon, disabling the built-in display turns `CGDisplayCreateUUIDFromDisplayID` into `nil`, and unplugging the last external monitor pushes WindowServer into headless fallback (omitting the disabled panel from `CGSGetDisplayList`). BetterScreen matches the exact physical panel via saved `vendor`/`model`/`serial` and safe non-colliding ID wake-up, then strictly verifies exact UUID readback.
- **Session-Only Headless vs. Persistent No-Sleep**: Headless Mode uses `.forSession` disables + boot-scoped tickets so rebooting **always** restores physical displays. Only Lid-Closed No-Sleep is persisted in `/Library/Application Support/BetterScreen/power.json` and re-applied at boot by the locked-down root daemon.
- **Least-Privilege Helper Security**: The optional root helper binary is staged atomically inside `/Library/PrivilegedHelperTools` with `umask 022`, SHA-256 + `codesign --verify --strict`, and `root:wheel` (`0755`) permissions (never copying plists or configs from user-writable temp dirs). Its Unix socket is created under `umask 0177`, verified with `lstat`/`lchown` (`root:admin 0660`), authenticated via `getpeereid`, strictly validates and re-serializes HiDPI override plists against an explicit key/type allowlist, and **never executes arbitrary shell commands**.
- **Cryptographically Verified Self-Update**: `UpdateManager` enforces a strict 4-host HTTPS allowlist (`api.github.com`, `github.com`, `objects.githubusercontent.com`, `release-assets.githubusercontent.com`) pre-request and on every redirect hop with hard byte caps (2 MB API / 1 MB checksums / 100 MB archive). Downloads are verified via streaming `CryptoKit.SHA256` against `SHA256SUMS.txt`, recursively `lstat`-checked for zero symlinks/special files, validated for `CFBundleIdentifier`, SemVer non-downgrade, pure Swift Mach-O `MH_EXECUTE` slice bounds (zero CLT shim), and dual `codesign --verify --strict` on both `BetterScreen` and `BetterScreenRecovery`, then synchronously atomically swapped (with rollback and root-staged SHA-256 re-verification when elevated) before restarting via `launchctl kickstart -k`.
- **Privacy**: Zero telemetry and zero analytics. The only optional network request is a single toggleable GitHub Releases check (~8s after launch, plus at most once per 24h after wake); disable **「启动时自动检查 GitHub 更新」** in Settings for strictly offline operation. All preferences, tickets, and configs stay strictly local.

Deep-dive docs: [DESIGN.md](DESIGN.md) · [TESTING.md](TESTING.md) · [CHANGELOG.md](CHANGELOG.md) · [CONTRIBUTING.md](CONTRIBUTING.md)

---

## ✅ Validation & Known Boundaries

- **v0.12.0 (`arm64`)**: Low-vision accessible UI redesign (`448pt` layout, `>= 12pt` typography, unified button/card alignment) with **8 WCAG-verified Eye-Care Day/Night themes** (zero `#FFFFFF`/`#000000`, defaulting to **Warm Cream** Day and **Midnight Blue `#3C3F4E`** Night), plus **3-layer offline Headless anti-lockout failsafes** (`<= 10%` low-battery auto-exit, `IORegisterForSystemPower` sleep-wake recovery, and physical lid-open rescue). Passed **47 automated `DisplayCore` checks + 733 Swift Testing tests + `SOURCE-SHA256.json` check** + `pkgutil --expand-full` verification.
- **v0.11.0 (`arm64`)**: Integrated modular **Remote Display & Touch Enhancement** engine (`Vendor/Snug/` v2.15.0, MIT) supporting self-hosted RustDesk, UU Remote, CrossDesk, and AskLink (per-device HiDPI virtual displays, App Library, single-finger scroll & touch gestures, Dock isolation), unified `VirtualDisplay` safety whitelist, **「远控」** menu bar tab, and 17 Codex (`gpt-6.2-astra`) audit hardening fixes. Passed **45 automated `DisplayCore` checks + 733 Swift Testing tests + `SOURCE-SHA256.json` check** + `pkgutil --expand-full` verification.
- **v0.10.0 (`arm64`)**: Boot/launch GitHub auto-update check + 1-click SHA-256/`codesign` verified self-update (`UpdateManager`, `betterscreen update`), zero-Gatekeeper `scripts/install.sh`, and native `.pkg` wizard (`scripts/build-pkg.sh`). Passed **45 automated checks + 2 live watchdog fixtures + `SOURCE-SHA256.json` integrity check** + zero-warning SwiftPM/`swiftc` builds + `pkgutil --expand-full` `.pkg` verification + full adversarial security audit.
- **v0.9.1 (`arm64`)**: Claude-inspired warm editorial Light/Dark UI & icon redesign with zero helper re-auth on upgrade (helper protocol remains `0.9.0`).
- **v0.9.0 (`arm64`)**: Full rebrand to **BetterScreen** with automatic legacy `DisplayFocus` LaunchAgent/LaunchDaemon/`power.json`/recovery-ticket migration.
- **v0.8.3–v0.8.4 (`arm64`)**: Ultra-low-power kernel event-driven root daemon (`0.0%` idle CPU, `0` idle timer wakeups), zero-idle GUI redraws, and 19-finding security/recovery/concurrency hardening pass.
- **v0.6.0–v0.7.0 (`arm64`) & v0.5.0 (`x86_64`)**: Live hardware readback verified open-lid disable/confirm/enable preserving `2560×1440@144Hz`, physical HDMI unplug headless-fallback recovery, and `CGVirtualDisplay` runtime verification.
- **Known Boundaries**: Uses private SkyLight (`CGSConfigureDisplayEnabled` / `SLSConfigureDisplayEnabled`) and CoreGraphics (`CGVirtualDisplay`) APIs whose behavior may change in future macOS releases. **Important**: Always disable **Lid-Closed No-Sleep** (`betterscreen allowsleep`) before placing your MacBook inside a backpack to prevent overheating.

---

## 📄 License

[MIT](LICENSE). Developed with AI assistance and owner-operated testing. Includes vendored MIT-licensed remote display & touch components from [Snug](https://github.com/zephyr4123/snug) (`© 2026 AoyamaShou, © 2026 zephyr4123`) and `PermissionFlow` (`© 2026 小弟调调`). BetterScreen is an independent open-source project, not affiliated with Apple, BetterDisplay, Lunar, RustDesk, or any commercial display utility.
