# Changelog

## 0.12.0 — 2026-12-06

- **Low-Vision Friendly Eye-Care UI Redesign & 8-Theme Selector (`Components.swift`, `MenuView.swift`, `HotKeyRecorder.swift`, `Store.swift`, `Model.swift`)**:
  - Upgraded the entire menu bar UI for effortless readability and visual comfort: eliminated all `< 12pt` labels (`>= 12pt` badges/captions, `13–14pt` body/rows/buttons, `15pt` card titles, `20pt` app header), widened the popover to `448pt`, and equalized button grids, toggle rows, and card edges across all 5 tabs (`MenuView.swift`, `Components.swift`).
  - Replaced stark white/black surfaces with **8 WCAG-verified Eye-Care palettes** (zero `#FFFFFF`, zero `#000000`), featuring **Warm Cream (米白暖纸)** as the Day default (`#EFEAE0` canvas / `#F7F4EC` cards) and **Midnight Blue (静谧深蓝)** as the Night default (`#323544` canvas / `#3C3F4E` cards).
  - Added an explicit **Follow System / Eye-Care Day / Eye-Care Night** switcher (`Store.appearanceMode`, synced across `MenuBarExtra` via `WindowVisibilityBridge` and `HeadlessConfirmPanel`), a 1-click Header theme button, and independent 4-Day × 4-Night swatch pickers (`Store.dayThemePreset`, `Store.nightThemePreset`) in Settings.
- **Headless Mode 3-Layer Offline Anti-Lockout Protection (`HeadlessMode.swift`, `PowerManager.swift`, `DisplaySafetyTests.swift`)**:
  - Added zero-subprocess IOKit battery monitoring (`PowerManager.batteryStatus`) and `IORegisterForSystemPower` + clamshell state watchers directly inside `BetterScreenRecovery headless-host` so physical screens automatically recover even on the macOS Lock Screen with zero WiFi:
    1. **Low-Battery Preemptive Exit (`<= 10%` unplugged, default ON)**: exits Headless Mode and restores physical displays before macOS enters critical-battery hibernation.
    2. **Sleep / Hibernation Wake Recovery (default ON)**: detects `kIOMessageSystemHasPoweredOn` (plus wall-clock sleep-gap fallback) and restores physical displays immediately upon waking.
    3. **Physical Lid-Open Rescue (default ON)**: closing the lid for 2 seconds and opening it triggers immediate Headless exit and display restoration, bypassing Lock Screen hotkey limits.
  - Added **「无头模式防锁死保护」** switches in Settings and expanded automated verification to **47 `DisplayCore` checks + 733 `swift test` tests**.

## 0.11.0 — 2026-12-06

- **Built-In Remote Display & Touch Enhancement Engine (`Vendor/Snug/` v2.15.0, MIT)**:
  - Integrated modular Swift 6 remote display & touch subsystem (`CGVirtualDisplayBridge`, `SnugCore`, `SnugSystem`, `Dock`, `DockSystem`, `SnugRuntime`, plus all 4 adapters: self-hosted **RustDesk**, **UU Remote**, **CrossDesk**, and **AskLink**).
  - Supports per-device HiDPI virtual screens (853 built-in phone/tablet/computer models + custom aspect/resolution), **Touch** and **Desktop** modes, App Library window placement & automatic restore on disconnect, single-finger scrolling & touch gestures, Dock isolation, and screenshot capture.
  - Unified `VirtualDisplay.isManaged` / `isSnugVirtual` (`0x534E` / `0x00F0`, `0x00F1`) safety whitelist across `DisplayCore` so remote virtual displays are never mistaken for physical external monitors by Auto External-Only or Headless Mode.
  - Added **「远控」** menu bar tab (`MenuView.swift`, `Model.swift`) with an opt-in engine toggle (`Store.remoteEnhanceEnabled` — stopping the remote engine stops its timers & watchers for 0 remote background wakeups), standalone remote assistant conflict detection & takeover, and `betterscreen remote dump|check` + `--set-mode`/`--restore-mode` CLI support.
  - Updated minimum supported macOS version to **macOS 14.0+**.
  - Added single MIT third-party copyright notice for Snug (`© 2026 AoyamaShou · © 2026 zephyr4123`) in BetterScreen Settings → About, and bundled full MIT license texts (`Snug-LICENSE.txt`, `PermissionFlow-LICENSE.txt`) in `Contents/Resources/Licenses/`.
  - Added one-click stale Accessibility record reset (`tccutil reset Accessibility <bundleID>`) and upgrade guidance in the Remote tab, Welcome guide, and Settings permission pane so users upgrading ad-hoc builds can clear outdated macOS TCC CDHash entries without getting stuck.
- **Codex (`gpt-6.2-astra`) Parallel Audit & 17 Hardening Fixes**:
  - **P0**: Preserved `HeadlessMode.runHost` alive on `"recoveryFailed"` so failing to restore physical monitors never tears down the last usable virtual display.
  - **P1/P2**: Fixed standalone bundle ID detection & launch/terminate ownership reconciliation, gated settings/welcome entrypoints on `remoteEnhanceEnabled`, prevented premature `stop()` ownership release before `desks.shutdown()`, broke `WindowRouter` ↔ `SettingsWindowController` retain cycle, removed GUI self-launch fallback in `resolveModeHelperURL()`, pinned embedded migration version (`2.15.0`) for `dropRemoteOnlyMain`, tightened `HeadlessMode` locking/token checks & physical display re-resolution, added `DockFenceTap` / `DisplayWatcher` cleanup, unified `SIGTERM` / `SIGINT` / AppKit termination handling with `SoftwareLight` & `Log` flush, and added accessibility labels.

## 0.10.0 — 2026-11-28

- **Boot/Launch GitHub Auto-Update Check & One-Click Safe Self-Update**:
  - Added `Sources/DisplayCore/UpdateManager.swift` (pure `Foundation`, `CryptoKit`, `Darwin` — zero third-party deps and zero Xcode/CLT shims):
    - Strict `SemanticVersion` (`major.minor.patch`, optional `v` prefix) parsing/comparison and `ReleaseInfo` / `UpdateCheckResult` / `UpdateProgress` / `UpdateInstallResult` / `UpdateError` types.
    - Strict HTTPS 4-host allowlist (`api.github.com`, `github.com`, `objects.githubusercontent.com`, `release-assets.githubusercontent.com`) enforced before every request and on every HTTP redirect hop via a streaming `URLSessionDataDelegate` (stripping cross-host `Authorization`/`Cookie` headers and enforcing hard byte caps on both `expectedContentLength` and received chunks: 2 MB API, 1 MB checksums, 100 MB archive).
    - Parses GitHub `/releases/latest` JSON while skipping drafts/prereleases and non-bare filenames, prefers `BetterScreen-<ver>-macOS-<arch>.zip`, validates every URL, requires `SHA256SUMS.txt`, and verifies streaming `CryptoKit.SHA256` before extraction.
    - Stages into a private `0700` same-volume directory, extracts with `/usr/bin/ditto -xk`, recursively `lstat`-walks to reject any symlinks or special files, validates `Info.plist` (`CFBundleIdentifier == com.betterscreen.app`, SemVer `>= release.version`), checks Mach-O / Universal Fat `MH_EXECUTE` slice bounds directly in Swift (`machOArchitectures(at:)`, avoiding `/usr/bin/lipo` CLT popups on stock Macs), and verifies `/usr/bin/codesign --verify --strict` on both `BetterScreen` and distinct `BetterScreenRecovery`.
    - Performs synchronous rollback-safe atomic replacement (`Darwin.rename` for user-owned installs; static zero-interpolation root-staged SHA-256 + zero-symlink + `codesign` re-verification script for `root:wheel` installs with admin-group-gated `chown -Rh` and unprivileged `ln -sfn` symlink refresh), then restarts cleanly via `launchctl kickstart -k` when `launchd`-managed (or detached `open -n` + `NSApp.terminate(nil)`), keeping errors visible in the live GUI and never dropping `launchd` supervision.
  - Added `Store.autoCheckUpdates` (default `true`, `BetterScreen.autoCheckUpdates`) and `Store.lastUpdateCheckAt` (`BetterScreen.lastUpdateCheckAt`).
  - Integrated into `BetterScreenApp` (`Model.swift`, `MenuView.swift`): one delayed background check ~8s after launch (zero periodic polling) plus at-most-once-per-24h wake recheck, prominent warm terracotta update banner with 1-click **「立即更新」** + **「查看详情」** + live stage progress, and a new Settings **「软件更新」** card (auto-check toggle, status, manual check, 1-click install, release notes).
  - Added `betterscreen update [check|install] [--gui]` CLI subcommand with strict argument validation.
- **Zero-Friction Friend Installers**:
  - Added `scripts/install.sh` (zero-Gatekeeper, zero-Xcode/CLT/Python/Homebrew one-line curl installer + `--uninstall` support): strictly uses stock macOS binaries (`/usr/bin/curl`, `/usr/bin/osascript -l JavaScript`, `/usr/bin/shasum`, `/usr/bin/ditto`, `/usr/bin/codesign`, `/usr/bin/file`, `/usr/bin/plutil`, `/usr/bin/sudo`, `/bin/launchctl`, `/usr/bin/open`), enforces HTTPS 4-host allowlist + SHA-256 + codesign verification, prompts `sudo` once to atomically install `/Applications/BetterScreen.app` (`$USER:admin` for passwordless future updates), installs & starts `com.betterscreen.helper`, symlinks `/usr/local/bin/betterscreen`, and opens the app immediately.
  - Added `scripts/build-pkg.sh` (native `pkgbuild` + `productbuild`, non-relocatable `/Applications/BetterScreen.app`, bilingual Claude-themed `welcome.html`/`conclusion.html`, macOS 13.0+ & arch checks, symlink-safe root `postinstall` installing the app + `com.betterscreen.helper` + `/usr/local/bin/betterscreen` + transferring `.app` ownership to `$CONSOLE_USER:admin` + opening the app in the user GUI session, with built-in `pkgutil --expand-full` verification).
  - Bumped `scripts/build.sh` to `0.10.0` (`20261128.8`) and aligned `scripts/build-swiftc.sh` to `xcrun swiftc -swift-version 5`.
- Added 6 new automated regression checks covering `UpdateManager` and `Store` (**45 checks + 2 watchdog fixtures + `SOURCE-SHA256.json` verification**).

## 0.9.1 — 2026-11-28

- **Warm Editorial Visual Redesign (Anthropic / Claude Aesthetic)**:
  - Rebuilt `Theme` in `Sources/BetterScreenApp/Components.swift` with `NSAppearance`-adaptive warm parchment Light Mode (`#F5F2EB` window, `#FDFCF9` cards, `#1F1E1B` ink) and warm espresso charcoal Dark Mode (`#1C1B18` window, `#262522` cards, `#F4F1EA` ink).
  - Replaced electric blue-violet, neon cyan, and raw system `.green`/`.orange` colors across `Components.swift`, `MenuView.swift`, and `HotKeyRecorder.swift` with signature terracotta clay (`#C96442` light / `#D97757` dark, `#FFFDF9` accent ink) and cohesive warm semantic tones (`sand` `#B8864B`/`#D4A373`, `sage` `#4A7C59`/`#76A885`, `warning` `#C47527`/`#E29B4F`, `mutedInk` `#6B655C`/`#A8A298`).
  - Redesigned the Overview display preview hero card with a warm espresso gradient (`#2E2824` → `#1B1815`), soft terracotta radial accent glow (`#D97757`), subtle warm cream hairline ring, and warm editorial ink (`#FAF7F2`).
- **Redesigned App & Brand Icons**:
  - Updated `scripts/make-icons.swift` and regenerated `Resources/AppIcon.icns`, `Resources/BrandIcon.png`, and `Resources/AppIcon-preview.png` with a deep warm espresso squircle (`#322B26` → `#171412`), warm cream hairline border, espresso-clay inner panel (`#4A332A` → `#1E1916`), warm parchment monitor frame & stand (`#FAF6EE`), terracotta focus brackets (`#D97757`), and luminous warm peach-terracotta center dot (`#EE9B7B`). Preserved pure template-black `Resources/MenuIcon.png` for native macOS menu bar adaptation.
- **Seamless Upgrade**: `DisplayCore` and root helper protocol (`0.9.0`) remain unchanged so existing `0.9.0` helper installs require zero re-authorization.

## 0.9.0 — 2026-11-28

- **Full Rebrand to BetterScreen**:
  - Rebranded package, menu bar app, recovery helper, and CLI from `MacDisplaySwitch` / `DisplayFocus` to **`BetterScreen`** (`BetterScreen.app`, executable `BetterScreen`, bundled recovery helper `BetterScreenRecovery`, SwiftPM package `BetterScreen` with targets `BetterScreenApp`, `betterscreen`, and `DisplayCore`).
  - Migrated all system identifiers, notifications, preferences, and hardware markers cleanly to the `BetterScreen` namespace:
    - Bundle ID & user LaunchAgent: `com.betterscreen.app` (`~/Library/LaunchAgents/com.betterscreen.app.plist`)
    - Root LaunchDaemon helper: `com.betterscreen.helper` (protocol `0.9.0`), binary `/Library/PrivilegedHelperTools/com.betterscreen.helper`, plist `/Library/LaunchDaemons/com.betterscreen.helper.plist`, Unix socket `/var/run/com.betterscreen.helper.sock`, log `/var/log/com.betterscreen.helper.log` (`BetterScreenHelper:` prefix), persistent power config `/Library/Application Support/BetterScreen/power.json`
    - User recovery tickets & preferences: `~/Library/Application Support/BetterScreen/Recovery`, UserDefaults suite `com.betterscreen.app` (`BetterScreen.*` keys), distributed notifications `com.betterscreen.{powerChanged,headlessChanged,lightChanged}` & `BetterScreen.stateChanged`
    - Global hotkey Carbon signature `'BSHK'` (`0x4253484B`), managed virtual display `"BetterScreen Virtual Display"` (`vendor=0xB501, product=0x0001`), IOKit keep-awake assertion reasons `"BetterScreen KeepAwake"` / `"BetterScreen Headless"`, fixture compile flag `BETTERSCREEN_FIXTURES`, and updated `scripts/build.sh`, `scripts/build-swiftc.sh`, `scripts/check.sh`, and `SOURCE-SHA256.json`.
- **Automatic Legacy `DisplayFocus` Migration**:
  - `PrivilegedHelper.buildInstallShell()` now unlinks symlinked target config paths/dirs, stages & verifies the new binary first, cleanly retires any legacy `com.holmes.displayfocus.helper` LaunchDaemon before bootstrapping `system/com.betterscreen.helper`, validates legacy `/Library/Application Support/DisplayFocus/power.json` via `plutil` (inside non-symlink directories, re-serializing clean JSON or falling back to `seedConfig` on corrupt/symlinked files), and synchronously calls `syncLidSleep()` after install.
  - `LoginAgent.enable()` / `ensureEnabled()` migrate any active legacy `DisplayFocus/Recovery/{trial,headless}.json` tickets and `disabledBuiltinID` (with symlink protection) **before** booting out and unlinking legacy `com.holmes.displayfocus` (also detected via `lstat` or `launchctl print`), preventing orphaned disabled-panel black screens during live upgrades; `HeadlessMode.exit()` and `VirtualDisplay.isManaged` also cleanly handle legacy `DisplayFocusRecovery headless-host` / `0xDF01` virtual displays during upgrade teardown.
- Updated documentation (`README.md`, `DESIGN.md`, `CHANGELOG.md`, `TESTING.md`) for `https://github.com/sherves/BetterScreen` and added 2 new regression test suites covering live legacy recovery/headless upgrade migration and symlink/malformed `power.json` migration security (**39 checks + 2 watchdog fixtures + `SOURCE-SHA256.json` verification**).

## 0.8.4 — 2026-11-28

- **Security Hardening — Root LaunchDaemon Helper (`com.holmes.displayfocus.helper`, protocol `0.8.4`) & HiDPI Override**:
  - **Eliminate local privilege-escalation TOCTOU during `install()`**: `PrivilegedHelper.install()` and `buildInstallShell()` no longer write LaunchDaemon plists or `power.json` to user-writable `/var/folders/...` temp files. Inside the root shell, `umask 022` is enforced; the helper binary is staged into root-owned `/Library/PrivilegedHelperTools/.helper.tmp.$$` with `trap` cleanup, `chown root:wheel`, `chmod 755`, SHA-256 verification, `/usr/bin/codesign --verify --strict`, and atomic `mv -f` (never truncating a running binary in-place); the static LaunchDaemon plist and `power.json` are decoded directly as root via `base64 -D` into root-owned `.tmp.$$` files and atomically moved into place. `HiDPIOverride` now uses `UUID()` temp filenames with `defer` cleanup, `/usr/bin/install -o root -g wheel -m 0644`, and escapes `\r`/`\n` in AppleScript shell strings.
  - **Fix passwordless `uninstall` race**: Removed `DispatchQueue.global().asyncAfter(0.1s)` in `handleClient(fd:)`. The daemon now flushes/closes the client socket once, synchronously deletes `plistPath`, `binaryPath`, `configPath`, and `socketPath`, and synchronously executes `/bin/launchctl bootout system/com.holmes.displayfocus.helper` so `launchd` (`KeepAlive: true`) unloads the job cleanly and never resurrects it.
  - **Fix 100% CPU busy-spin on `notifyd` restart / `POLLHUP` / EOF**: `drainNonBlocking(_:)` now detects EOF and unrecoverable errors; `runDaemon` handles `POLLHUP | POLLERR | POLLNVAL` and EOF on `notifyFDs`, cancels dead tokens (`notify_cancel`), retries re-registration with 5s backoff, and dynamically switches to a 5000ms fallback interval when no notify channels are active.
  - **Fix boot-enforcement race, `pmset` fork-storms, and log growth**: Synchronized config read/write, `pmset` query/apply, and guard counters behind `daemonStateLock` (`NSLock`), re-verifying `lidSleepDisabled == true` under lock immediately before every `pmset -a disablesleep 1`. Added 150ms event coalescing (bypassed on first event and explicit intervals), 6-per-60s rate limiting with 15s backoff, and startup in-place log capping (`> 1 MB` truncated to last 64 KB while preserving `launchd`'s open `STDERR_FILENO` inode).
  - **Harden `hidpi_install`, socket creation, signal teardown & C interop**: `hidpi_install` now strictly allowlists only `DisplayProductName` (<=128 chars), matching `DisplayVendorID`/`DisplayProductID` integers, and 1–64 `scale-resolutions` entries of 8 or 16 bytes, re-serializing clean XML instead of writing raw client bytes. Socket `bind()` runs under `umask 0177`, verifies `lstat` `S_IFSOCK`, uses `lchown`, and checks `lchown`/`chmod` return codes when root. `requestDaemonStop()` saves/restores `errno`, `runDaemon` resets `SIGTERM`/`SIGINT` to `SIG_DFL` before closing the self-pipe, `isAuthorizedPeer` copies `pw_name` before `getgrouplist` and caps `ngroups` at 1024, and `makeSockAddr` rejects paths `>= 104` bytes.
- **Black-Screen Recovery, Headless Safety & PID-Reuse Hardening**:
  - **Eliminate black-screen deadlocks (`HeadlessMode` & `AutoController`)**: `AutoController` now includes `HeadlessMode.hasRecoverableTicket` in `panelOff`, automatically retries recovery on `recoveryFailed` and stale `"starting"`/`"exiting"` tickets (`(!isHostAlive && age > 15s) || age > 30s`), and UI/global hotkey `⌃⌥⌘H` always trigger exit/recovery instead of re-entering headless mode whenever a recoverable ticket exists.
  - **Defer `DisplayTrial.handoffToHeadless()`**: Handoff now runs only after the virtual display is online and main, with physical-display rollback on failure plus orphaned `"handedOff"` ticket recovery in `DisplayTrial` and `AutoController`.
  - **Prevent PID-reuse hazards & improve desktop/CLI headless teardown**: Verified helper PIDs with Darwin `proc_pidpath` (`DisplaySafety.isManagedHelperProcess`) before trusting liveness or sending `SIGTERM`/`SIGKILL`; `headless-host` restores physical displays on direct `SIGTERM`/`SIGINT` if the ticket is still `"active"`; `HeadlessMode.exit()` accurately detects desktop Macs without a built-in panel and polls up to 6s for slow DP/HDMI external link training; `displayfocus headless on --nosleep` prompts for `nosleep` auth *before* blacking out physical displays.
  - **Respect lid-open wake timing**: `AutoController` waits `1.5s` on `clamshellstate` when no recoverable ticket exists so native lid-open wake is not raced.
- **UI Lifecycle, Non-Blocking Main Thread, SoftwareLight & CLI Hygiene**:
  - Replaced unreliable SwiftUI popover `.onAppear`/`.onDisappear` with an AppKit `NSViewRepresentable` window-visibility bridge (`WindowVisibilityBridge`), fixed `HotKeyRecorder` monitor leaks and stuck-paused global hotkeys on popover dismissal/focus loss, offloaded blocking display/helper/HiDPI operations in `Model` and `AutoController` onto `Task.detached` with generation-gated state publishing, and fixed the footer "重新启动 DisplayFocus" button when not yet managed by `launchd`.
  - Hardened `SoftwareLight` (keyed `originals` by `ModeMemory.displayKey`, stopped caching synthetic identity LUTs on read failure, re-applied remaining displays after `CGDisplayRestoreColorSyncSettings`, debounced `UserDefaults` slider writes at ~150ms, and removed dead `notifySelfChange`/`lastSelfChange`).
  - Added `displayfocus allowsleep` and `displayfocus headless-off` CLI aliases, updated UI/CLI/README command hints to full `displayfocus ...` invocations, validated online display IDs in `light`/`temp`/`scene`/`light-reset`, guarded `AutoHeightScroll` against subpixel layout churn, and added `SOURCE-SHA256.json` integrity verification in `scripts/check.sh`.
- Add 4 new automated regression checks (passwordless `uninstall`, `POLLHUP`/EOF recovery, `recoveryFailed`/stale/orphaned-handoff recovery, log capping & guard rate limiting, plus `makeSockAddr`/`buildInstallShell`/HiDPI schema assertions; **37 checks + 2 watchdog fixtures + `SOURCE-SHA256.json` verification**).

## 0.8.3 — 2026-11-28

- **Ultra-Low-Power Event-Driven Architecture (超低功耗 · 纯内核事件驱动 + 零空转重绘)**:
  - **Root LaunchDaemon (`com.holmes.displayfocus.helper`, protocol `0.8.3`)**:
    - Replaced `poll(..., 500ms)` + 2-second periodic checking with true blocking `poll(-1)` on Unix socket + async-signal-safe self-pipe + Darwin kernel `notify_register_file_descriptor` on `com.apple.system.powermanagement.prefschange` and `com.apple.system.powermanagement.poweradapter`.
    - Achieves **0 idle timer wakeups/sec** and **0.0% idle CPU**, while cutting reaction latency against external `pmset` resets from 2 seconds down to **<10ms**.
  - **Menu Bar App (`DisplayFocus.app`)**:
    - Eliminated the root cause of continuous 2.5%–4.9% background CPU usage discovered via live `sample` profiling:
      1. Removed `@StateObject` observation from the root `DisplayFocusApp: App` scene and cached `MenuIcon.png` once so background state changes never invalidate `MenuBarExtra.label` or trigger `NSStatusItem _redrawReplicantSnapshot` bitmap renders.
      2. Stopped `Model.recoveryTimer` (previously running at 2 Hz forever and firing `objectWillChange` on unchanged values) whenever no manual trial confirmation is pending.
      3. Added popover visibility tracking (`onAppear`/`onDisappear`) so `Model` performs zero CoreGraphics mode scans or helper IPC pings while the menu bar popover is closed, refreshing immediately on open.
  - **`AutoController`**:
    - Only posts `AutoController.changedNotification` when observed display/automation state actually changes.
    - Registers Darwin `com.apple.system.powermanagement.clamshellstate` kernel notifications for instant lid-open/close response, and adapts fallback timer cadence between `2s` (active transitions only) and `30s` with `5s` timer-coalescing tolerance in steady state.
- Add unit test #33 verifying true `poll(-1)` kernel `notify_post` wakeup and immediate self-pipe shutdown (33 checks total).

## 0.8.2 — 2026-11-28

- Add **Continuous Active No-Sleep Guard (持续防覆盖守护)** inside the root LaunchDaemon (`com.holmes.displayfocus.helper`, protocol `0.8.2`):
  - Root cause solved: third-party remote-desktop / power utilities (such as NetEase UURemote's `PreventSleepManager` / `UURemoteHelper`) periodically run `/usr/bin/pmset disablesleep 0` when running on battery power, silently overwriting DisplayFocus's `SleepDisabled = 1` and causing unexpected `Clamshell Sleep`.
  - When `/Library/Application Support/DisplayFocus/power.json` has `lidSleepDisabled = true`, the root daemon now checks IOKit `IOPMrootDomain.SleepDisabled` every 2 seconds (zero subprocesses when intact) and immediately re-applies `/usr/bin/pmset -a disablesleep 1` if an external app or power transition resets it, logging the recovery to `/var/log/com.holmes.displayfocus.helper.log` and exposing `reassertCount` in both the menu bar UI and CLI (`displayfocus helper status` / `displayfocus status`).
  - Stays 100% passive whenever `lidSleepDisabled = false` so normal sleep or other tools are never interfered with once you turn Lid-Closed No-Sleep off.
- Re-check `power.json` on each boot-retry iteration inside `enforcePersistedPowerOnBootAsync()` to eliminate any early-boot toggle race.
- Add unit test #32 verifying live active-guard recovery after simulated external `SleepDisabled = 0` reset and passive non-interference when disabled (32 checks total).

## 0.8.1 — 2026-11-28

- Fix first-click lag/miss when enabling **Lid-Closed No-Sleep (`合盖不休眠`)** before the root helper is installed:
  - Remove `launchctl kickstart -k` after `launchctl bootstrap system`, which previously killed the freshly spawned daemon 2ms after startup and caused a 5-second `ThrottleInterval` hang right after password entry.
  - Apply `/usr/bin/pmset -a disablesleep 1|0` directly inside the root install transaction so the very first click activates immediately (~0.3s) without needing a second click.
  - Skip redundant boot `pmset` call when `SleepDisabled` already matches `power.json`.
- Switch `PowerManager.isLidSleepDisabled` and `PowerManager.powerSource` to fast zero-subprocess IOKit readback (`IOPMrootDomain` / `IOPSCopyPowerSourcesInfo`) with `pmset` fallback, eliminating repeated background `pmset` process spawns, and refresh power state on menu bar popover `.onAppear`.

## 0.8.0 — 2026-11-28

- Add **Passwordless Root LaunchDaemon Helper (`com.holmes.displayfocus.helper`)**: one-time administrator authorization installs a locked-down `root:wheel` privileged helper at `/Library/PrivilegedHelperTools/com.holmes.displayfocus.helper` + `/Library/LaunchDaemons/com.holmes.displayfocus.helper.plist` communicating over a `root:admin` (`0660`) Unix domain socket with `getpeereid` peer-UID verification and a strict JSON action allowlist (no arbitrary shell execution).
- Make **Lid-Closed No-Sleep (`合盖不休眠`) truly permanent across shutdown and reboot**: toggling `合盖不休眠` persists `/Library/Application Support/DisplayFocus/power.json`, and the root LaunchDaemon automatically re-applies `pmset -a disablesleep 1` at every boot (with early-boot `powerd` settle retry) and on app start/wake, while keeping All-Black True Headless Mode strictly session-only so reboot always recovers screens.
- Make subsequent **Lid-Closed No-Sleep (`nosleep` / `allowsleep` / menu bar toggle)** and **HiDPI override (`install` / `remove`)** operations completely passwordless once the helper service is installed.
- Add `displayfocus helper install|uninstall|status` CLI commands, in-app one-click install/update/uninstall controls in Overview and Settings, and 3 new unit tests verifying Unix socket IPC, HiDPI path validation, and boot-time persistence enforcement (31 checks total).

## 0.7.0 — 2026-11-26

- Add **All-Black True Headless Mode** (`headless on|off|status` CLI + menu bar toggle + global hotkey): spawns a native CoreGraphics `CGVirtualDisplay` matching the MacBook's native built-in resolution (e.g., `1512×982 HiDPI / 3024×1964` for RustDesk remote control), sets it as main, holds system keep-awake assertions, and disables all physical displays (built-in + connected externals) at `.forSession` scope.
- Guarantee **reboot-cancels-headless**: headless tickets are bound to `kern.bootsessionuuid`, `headless-host` runs as a non-persistent detached process (`setsid()` + `SIGHUP` ignored so closing Terminal/SSH keeps it alive), and `.forSession` display disables automatically vanish on reboot. Exiting via `headless off`, menu bar, or hotkey restores physical displays first before destroying the virtual display.
- Integrate **Lid-Closed No-Sleep (`pmset SleepDisabled`)** and **Zero-Password Keep-Awake (`IOPMAssertion`)** into both `DisplayFocus.app` and `displayfocus` CLI (`nosleep on|off|status`, `awake on|off|status`).
- Add **Global Hotkey + Auto-Confirm Countdown Dialog**: Carbon `RegisterEventHotKey` global shortcut (default `⌃⌥⌘H`, customizable & recordable inside Settings, zero Accessibility permission needed) pops up an always-on-top countdown confirmation window (default 5s, configurable 3/5/8/10s) that auto-executes if left untouched or blocks cleanly when clicking Cancel / pressing `Esc`.
- Add 5 new unit test suites covering `PowerManager`, `VirtualDisplaySpec`, virtual-display isolation from external-only automation, reboot-scoped headless tickets, and hotkey validation/persistence (28 checks total).

## 0.6.1 — 2026-11-25

- Fix Apple Silicon physical HDMI unplug recovery when WindowServer enters headless fallback mode: when the last active external monitor is unplugged while the built-in display is disabled, macOS spawns a synthetic virtual display (`0x756e6b6e`/`0x76697274`) and temporarily omits the built-in display ID from `CGSGetDisplayList`.
- Add `headlessRecoveryCandidateIDs` (via `CGDisplayGetDisplayIDFromUUID` and the boot-scoped ticket's saved physical panel ID, strictly excluding occupied external/synthetic IDs) so `enableBuiltin()` issues `CGSConfigureDisplayEnabled(panelID, true)` to exit headless fallback and then verifies the exact physical panel UUID returns online and usable.
- Recognize an omitted built-in panel after a disable ticket (`armed` / `monitoring` / `recoveryFailed`) in `builtinState`, `restoreBuiltin()`, and `AutoController`, preventing missed recovery if the panel is absent from `CGSGetDisplayList`.
- Add 2 new unit tests covering Apple Silicon headless-fallback recovery and `recoveryFailed` ticket recovery (23 checks total).

## 0.6.0 — 2026-11-24

- Add native Apple Silicon (`arm64`) build and compatibility.
- Fix Apple Silicon built-in recovery when `CGDisplayCreateUUIDFromDisplayID` returns `nil` while the built-in display is disabled, matching the exact offline built-in panel by saved `vendor` / `model` / `serial` while rejecting online/virtual/external outputs.
- Add `SLSConfigureDisplayEnabled` and `SLSGetDisplayList` symbol fallbacks alongside `CGS*`.
- Prioritize emergency built-in recovery (external loss or missing watchdog) ahead of the 60-second automatic-disable retry cooldown.
- Add IOKit `AppleClamshellState` detection to avoid fighting native MacBook clamshell mode, plus sleep/wake re-evaluation and display-sleep-safe recovery checks.
- Add a Resolution tab toggle to show all standard non-HiDPI resolutions when native HiDPI modes are present, and display architecture and clamshell status in CLI/GUI diagnostics.
- Pass 21 automation checks (including Apple Silicon offline-panel recovery tests), release builds, GUI smoke test, and live CLI disable/monitor/enable/revert readback on Apple M6 / macOS 27.2.1.

## 0.5.0 — 2026-11-08 (published 2026-11-13)

- Default to persistent automatic external-only operation after login/app start.
- Remove OS/driver fingerprint and stored-confirmation prerequisites; driver changes no longer ask for a manual test.
- Replace permanent failure pauses with boot-scoped 60-second retry cooldowns.
- Keep the user login agent running with RunAtLoad and KeepAlive, with a 10-second restart throttle.
- Show direct external-only and temporary panel-restore actions; automatic switching requires no confirmation countdown.
- Retain stable-identity recovery, actual mode readback, external-loss monitoring and refresh-rate preservation.
- Pass 19 automation checks and real login-agent/relaunch readback checks; true reboot/driver-upgrade acceptance remains unverified.

## 0.4.0 — 2026-10-31

- Add app/menu icons and a shared blue-violet/teal visual identity.
- Refresh all four pages for light/dark appearances and expose automation state in the overview.

## 0.3.2 — 2026-10-28

Initial public source snapshot, published as **MacDisplaySwitch for macOS**. The app bundle, executables and preference domain retain the original DisplayFocus name for compatibility.

- Persist physically verified external/display-mode/OS-driver profiles across logins.
- Add startup delay, stable-configuration gate and bounded automatic actions.
- Keep an independent recovery process after manual or automatic confirmation.
- Resolve builtin recovery by saved UUID across hot-plug display-ID changes; reject ambiguous/synthetic targets.
- Use a stable boot-session UUID and monitor actual helper liveness.
- Start the real GUI executable from a user LaunchAgent with throttled crash restarts.
- Preserve external modes and remove mirroring as a panel-disable fallback.

Earlier private prototypes led to the current guarded design. See TESTING.md for the failed recovery and the limits of final-version hardware validation. The public export does not include private handoff material or device-specific settings.
