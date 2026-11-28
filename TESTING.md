# Validation and remaining work

## 0.10.0 — 2026-11-28 (GitHub Auto-Update, Safe Self-Update & One-Step Installers)

- Expanded `scripts/check.sh` from 39 to **45 automated fixture checks** + 2 independent live watchdog processes + regenerated `SOURCE-SHA256.json` manifest verification:
  - Added #40 verifying `SemanticVersion` parsing, `Codable` roundtrip, ordering, and malformed-string rejection.
  - Added #41 verifying `UpdateManager.isAllowedDownloadURL` strict 4-host HTTPS allowlist and rejection of HTTP, evil subdomains, non-443 ports, userinfo, `raw.githubusercontent.com`, and `file://` URLs.
  - Added #42 verifying `UpdateManager.parseRelease` preferred architecture zip matching, `draft`/`prerelease` skipping, missing-architecture `nil`, and rejection of non-allowlisted `html_url`/asset/`SHA256SUMS.txt` URLs and malformed JSON/tags.
  - Added #43 verifying `UpdateManager.parseExpectedSHA256` (two-space, `*filename`, missing/short/non-hex/conflicting rejection) and multi-chunk streaming `CryptoKit.SHA256` (`sha256Hex(ofFileAt:)`).
  - Added #44 verifying hardened Mach-O / Universal Fat `MH_EXECUTE` architecture & slice-bounds validation (`machOArchitectures(at:)` rejecting truncated thin headers, `MH_DYLIB`, out-of-bounds Fat slices, and non-Mach-O files), recursive symlink rejection (`verifyNoSymlinksOrSpecialFiles`), synchronous `Darwin.rename` atomic swap + dangling-symlink target rejection, `privilegedSwapScript` `/bin/sh -n` syntax + root SHA-256 / zero-symlink / dual-`codesign` / `dseditgroup` admin-gating / `ln -sfn` / rollback assertions, and `resolveTargetAppURL`.
  - Added #45 verifying isolated `Store.autoCheckUpdates` (default `true` + persistence), `Store.lastUpdateCheckAt`, and 24-hour wake recheck throttling (`isWakeRecheckDue`).
- Verified `bash scripts/check.sh`, `bash scripts/build.sh` (SwiftPM release build, `0.10.0` / `20261128.8`, zero warnings, strict `codesign`), `bash scripts/build-swiftc.sh` (standalone `swiftc` fallback build, zero warnings, strict `codesign`), and `bash scripts/build-pkg.sh` (`build/BetterScreen-0.10.0-macOS-arm64.pkg` + `pkgutil --check-signature` + `pkgutil --expand-full` verifying non-relocatable install, macOS 13.0+ & `arm64` requirements, executable `postinstall`, and strict-signed app payload).
- Verified `bash -n` on all shell scripts (`scripts/build.sh`, `scripts/build-swiftc.sh`, `scripts/build-pkg.sh`, `scripts/install.sh`), zero-CLT stock-macOS binary audit on `scripts/install.sh` and `UpdateManager.swift`, and `MenuView.swift` warm-theme color token audit (0 disallowed system color tokens).

## 0.9.1 — 2026-11-28 (Warm Editorial Theme & Icon Redesign)

- Rebuilt the BetterScreen UI palette (`Components.swift`, `MenuView.swift`, `HotKeyRecorder.swift`) and icon set (`scripts/make-icons.swift`, `Resources/`) into an adaptive Anthropic / Claude warm editorial aesthetic without modifying `DisplayCore` or `PrivilegedHelper.protocolVersion` (`0.9.0`).
- Rendered offscreen 2× Retina AppKit/SwiftUI previews of `MenuView(m: Model(observing: false))` in both Light Mode (`NSAppearance.Name.aqua`) and Dark Mode (`NSAppearance.Name.darkAqua`) plus `Resources/AppIcon-preview.png`, and visually inspected all screenshots for warm palette cohesion, text contrast, legibility, and spacing.
- Regenerated `SOURCE-SHA256.json` and verified `bash scripts/check.sh` (**39 automated fixture checks** + 2 independent live watchdog processes + `SOURCE-SHA256.json` match) and clean `bash scripts/build.sh` (zero-warning native release build + `codesign --verify --strict build/BetterScreen.app`).

## 0.9.0 — 2026-11-28 (BetterScreen Full Rebrand & Legacy Migration)

- Completed end-to-end rebrand to **BetterScreen** (`BetterScreen.app`, `betterscreen`, `BetterScreenRecovery`, `com.betterscreen.app`, `com.betterscreen.helper` protocol `0.9.0`, `BETTERSCREEN_FIXTURES`, `'BSHK'` hotkey signature, `0xB501:0x0001` `"BetterScreen Virtual Display"`, `/Library/Application Support/BetterScreen/power.json`).
- Expanded `scripts/check.sh` to **39 automated fixture checks** + 2 independent live watchdog processes + regenerated `SOURCE-SHA256.json` manifest verification:
  - Added #38 verifying live upgrade migration of legacy `trial.json`, `headless.json`, `disabledBuiltinID`, symlink/corrupt rejection, and legacy `0xDF01` virtual-display exclusion.
  - Added #39 live-executing `PrivilegedHelper.buildConfigMigrationShell()` in isolated temp directories to verify valid legacy `power.json` migration, `plutil` rejection/fallback on malformed & wrong-type configs, and symlink safety across source/destination directories and files.
- Verified `bash scripts/check.sh`, `bash scripts/build.sh` (SwiftPM release build + strict ad-hoc signature verification on `build/BetterScreen.app`), and `bash scripts/build-swiftc.sh` (standalone `swiftc` fallback build + strict ad-hoc signature verification), plus full-tree grep audit confirming zero unintentional legacy brand identifiers.

## 0.8.4 — 2026-11-28 (Security, Recovery & Concurrency Hardening Audit)

- Conducted a full adversarial security, concurrency, and macOS systems audit of the v0.8.3 codebase and remediated all 19 P0–P3 findings across the root LaunchDaemon helper, display/headless recovery state machines, SwiftUI/AppKit popover lifecycle, CLI, and source manifest.
- Expanded `scripts/check.sh` from 33 to **37 automated fixture checks** + 2 independent live watchdog processes + **`SOURCE-SHA256.json` manifest integrity verification**:
  - Updated HiDPI IPC test to valid strict P1 #8 schema and added negative IPC assertions rejecting path traversal, missing required fields, arbitrary key injection (`IODisplayEDID`), mismatched vendor/product IDs, and malformed `scale-resolutions` byte lengths.
  - Moved all helper Unix socket fixture paths into `FileManager.default.temporaryDirectory` (`< 100` bytes) and added `makeSockAddr` `>= 104`-byte rejection plus `buildInstallShell` root-staging / `umask 022` / `codesign --verify --strict` / `mv -f` / `shasum -a 256` / no-`/var/folders` assertions.
  - Added #34 passwordless `"uninstall"` IPC synchronous cleanup & daemon exit check.
  - Added #35 real-pipe `POLLHUP`/EOF recovery check (`drainNonBlocking` + `notifyRegisterOverride`/`notifyCancelOverride`) verifying dead-fd cancellation without busy-spin.
  - Added #36 `HeadlessMode` `recoveryFailed` / stale `"starting"` & `"exiting"` detection and orphaned `DisplayTrial` `"handedOff"` ticket recovery checks.
  - Added #37 in-place log capping (preserving inode `st_ino`) and `guardPersistedLidSleepIfNeeded` 6-per-60s rate-limit backoff checks.
- Verified `bash scripts/check.sh` (37 checks + 2 watchdog fixtures + `SOURCE-SHA256.json` match) and `bash scripts/build.sh` (zero-warning native `arm64` release build + strict ad-hoc signature verification) cleanly without mutating live displays or real preferences.

## 0.8.3 — 2026-11-28 (Ultra-Low-Power Kernel Event-Driven Architecture)

- Profiled live `DisplayFocus.app` (`0.8.2`) via `top` and `sample` on Apple M6 / macOS 27.2.1 and identified continuous 2.5%–4.9% background CPU caused by unconditional 2 Hz `recoveryTimer` assignments + 2s `AutoController` notification broadcasts invalidating `DisplayFocusApp.body` and triggering `NSStatusItem _redrawReplicantSnapshot`.
- Fixed all GUI idle redraws (static cached menu icon, decoupled root `App` observation, on-demand `recoveryTimer`, popover-gated `Model.refresh()`, adaptive 30s coalesced `AutoController` fallback + `clamshellstate` kernel notify) and converted `com.holmes.displayfocus.helper` (`protocolVersion = 0.8.3`) to true blocking `poll(-1)` + Darwin `notify_register_file_descriptor` (`prefschange` & `poweradapter`) with 0 idle timer wakeups.
- Added unit test #33 exercising live `notify_post` kernel wakeup on `poll(-1)` (33 checks + 2 independent watchdog fixtures passing) and verified post-install live CPU/idle-wakeup reduction on Apple M6.

## 0.8.2 — 2026-11-28 (Continuous Active Guard Against External `pmset` Resets)

- Diagnosed real-world `Clamshell Sleep` on Apple M6 / macOS 27.2.1 while on battery power: 42 seconds after DisplayFocus set `SleepDisabled = 1` and persisted `power.json`, a third-party root XPC helper (`UURemoteHelper`, invoked by `UURemote`'s periodic `PreventSleepChecker` on battery) ran `/usr/bin/pmset disablesleep 0`, silently clearing `SleepDisabled` before the lid was closed.
- Added continuous 2-second zero-subprocess IOKit active guard to `com.holmes.displayfocus.helper` (`protocolVersion = 0.8.2`) with `reassertCount` telemetry, `/var/log/com.holmes.displayfocus.helper.log` audit logging, and unit test #32 confirming both automatic re-enforcement when `lidSleepDisabled = true` and strict passivity when `lidSleepDisabled = false`.
- All 32 automated checks + independent deadline/persistent-monitor fixtures, native `arm64` release build, and strict ad-hoc signature verification pass.

## 0.8.1 — 2026-11-28 (First-Click Helper Install Fix & Zero-Subprocess Power Readback)

- Diagnosed real-world first-click delay from unified system logs on Apple M6 / macOS 27.2.1: `launchctl kickstart -k` killed the newly bootstrapped helper 2ms after launch, triggering a 5-second `ThrottleInterval` delay right after Touch ID / password authentication.
- Removed `kickstart -k`, applied `pmset -a disablesleep` directly inside the root install script, switched `PowerManager` status reads to IOKit (`IOPMrootDomain` / `IOPSCopyPowerSourcesInfo`), added install-script regression assertions to the 31 automated checks, and verified live passwordless IPC with the running `com.holmes.displayfocus.helper` LaunchDaemon (`root:admin 0660`).

## 0.8.0 — 2026-11-28 (Permanent Lid No-Sleep & Passwordless Root LaunchDaemon Helper)

- Added 3 new unit test suites for `PrivilegedHelper`: strict lowercase-hex HiDPI ID validation and LaunchDaemon plist generation, full real POSIX `AF_UNIX` client↔daemon IPC roundtrip (`ping`, `set_lid_sleep_disabled`, `sync_lid_sleep`, HiDPI install/remove, path-traversal rejection, `getpeereid` authorization), and simulated-reboot boot enforcement verifying the daemon automatically re-applies `SleepDisabled = 1` from `power.json`.
- 31 automated checks + independent deadline/persistent-monitor fixtures, native `arm64` release build (SwiftPM + `swiftc`), and strict ad-hoc signature verification passed on Apple M6 / macOS 27.2.1.
- Live root LaunchDaemon installation requires one-time owner Touch ID/password authorization; real reboot persistence should be confirmed by the owner after authorizing once.

## 0.7.0 — 2026-11-26 (All-Black True Headless Mode, Lid No-Sleep, Global Hotkey)

- Added 5 unit test suites (`PowerManager`, `VirtualDisplaySpec`, managed virtual display isolation from external-only automation, reboot-scoped `HeadlessTicket` expiry & builtin recovery, and `HotKeyShortcut` validation/formatting/persistence) — 28 automated checks + independent deadline/persistent-monitor process fixtures pass without mutating live displays or real preferences.
- Verified `CGVirtualDisplay`, `CGVirtualDisplayDescriptor`, `CGVirtualDisplaySettings`, and `CGVirtualDisplayMode` Objective-C runtime class availability and exact method type encodings on Apple M6 / macOS 27.2.1 (`arm64`), and verified native `arm64` release build + strict ad-hoc signature.

## 0.6.1 — 2026-11-25 (Apple Silicon physical HDMI unplug fix)

- Reproduced and diagnosed live on Apple M6 / macOS 27.2.1 after owner physically unplugged HDMI while built-in display was disabled:
  - WindowServer entered headless fallback mode (`CGSGetDisplayList` returned only a single synthetic virtual display `0x756e6b6e`/`0x76697274`, omitting the disabled built-in panel ID completely and returning `-1` for direct `CGDisplay*` attribute queries on it).
  - Verified live in that exact headless state that `CGSConfigureDisplayEnabled(cfg, savedBuiltinID, true)` (`.forSession`) returned `0` and immediately restored the built-in Liquid Retina XDR panel (`online=true, active=true, 1512×982@120Hz`, UUID restored) and removed the synthetic virtual placeholder.
- Updated `enableBuiltin()`, `builtinState`, `restoreBuiltin()`, and `AutoController` to handle headless-omitted built-in panels safely and verified all 23 automated safety checks + independent watchdog fixtures + native `arm64` release build.

## 0.6.0 — 2026-11-24 (Apple Silicon)

- Test machine: Apple M6 MacBook Pro (`arm64`), macOS 27.2.1 (26B7131), built-in Liquid Retina XDR 1512×982 (3024×1964) @ 120Hz and external 27G5 2560×1440 @ 144Hz.
- Native `arm64` release build (both `scripts/build.sh` via SwiftPM and `scripts/build-swiftc.sh`), strict ad-hoc signature verification, and 21 automation checks plus independent deadline/persistent-monitor fixtures passed.
- Verified root cause of 0.5.0 failure on Apple Silicon: while `CGSConfigureDisplayEnabled(..., false)` succeeds, `CGDisplayCreateUUIDFromDisplayID` returns `nil` for the offline built-in display while `CGDisplayVendorNumber`, `CGDisplayModelNumber`, `CGDisplaySerialNumber`, and `CGDisplayIsBuiltin` remain intact.
- Live CLI readback on Apple M6 verified:
  - `disable-builtin` promoted 27G5 to main at 2560×1440@144Hz, disabled the built-in panel (`online=false, active=false, hasUUID=false`), and reported `内建屏：逻辑停用`.
  - `confirm-disable` transitioned the independent `DisplayFocusRecovery recovery-watchdog` process into `monitoring` state (`独立失联监控：true`).
  - `enable-builtin` recovered the offline UUID-less built-in panel back to `online=true, active=true, 1512×982@120Hz, hasUUID=true` and exited the watchdog cleanly.
  - `disable-builtin` followed by `revert-disable` restored the prior layout snapshot (built-in back as main, 27G5 preserved at 2560×1440@144Hz).
  - Software gamma transfer table read/write (`CGGetDisplayTransferByTable` / `CGSetDisplayTransferByTable`, 1024 entries) succeeded on both displays.
  - GUI app bundle launched cleanly on macOS 27.2.1 `arm64` in a 2-second smoke test before the 8-second automation timer.
- Still unverified by owner observation: full reboot/login LaunchAgent cycle, repeated physical cable hot-plug, real clamshell close/open transitions, and long-duration sleep/wake cycles on Apple Silicon.

## 0.5.0 — 2026-11-08

- Release build, complete bundle packaging and strict ad-hoc signature verification passed.
- 19 automation checks plus independent deadline/persistent-monitor process fixtures passed without modifying live displays or real preferences. Added coverage includes no/malformed/obsolete confirmation profiles, a newly encountered external/mode, default-enabled and old-disabled setting migration, cooldown expiry across boot sessions, and no manual countdown for automatic transactions.
- In the existing graphical login session, deployment through the actual LaunchAgent automatically disabled the built-in panel without a test/confirmation click. Readback showed external 2560×1440@144Hz active/main/non-mirrored and panel inactive.
- Observation continued beyond the old 25-second confirmation window with automatic monitoring active.
- Sending TERM to the GUI led launchd to start a new PID. Readback still showed panel inactive, external 144Hz, automation enabled and monitor alive.
- Driver binaries and the auxiliary kernel collection matched their pre-deployment checksums. Existing mode preferences were retained.
- Version 0.4.0 introduced new icons and a refreshed UI; its four pages were rendered in light/dark appearances and visually reviewed.

These 0.5.0 observations are program readback/process evidence, not new owner-observed hot-plug or backlight tests. No reboot, graphics-driver installation, fresh physical HDMI cycle or long-duration qualification was performed in this update. Startup testing used the real login agent inside an existing login session. Native Macs, Apple Silicon, multiple external outputs and sleep/wake remain unqualified.

## Suggested validation

On a suitable test machine, distinguish physical observations from readback. Check login startup, no external present, external connection/disconnection, app restart, helper loss and a real driver upgrade. Verify external image/input and preserved refresh rate. Opening 0.5.0 enables automation; use `login off` then `enable-builtin` to stop it completely. Do not deliberately hang a kernel/driver to test recovery.

---

# Historical 0.3.2 evidence

The following is historical. Its manual-confirmation, profile-invalidation and permanent-pause behavior was replaced in 0.5.0.

# Validation and remaining work

Snapshot: **0.3.2**, 2026-10-28. Observations below distinguish program readback from the owner's physical reports. No automatic reboot was performed.

## Test machine

- ASUS ROG GU603ZM, Intel Core i7-12700H, x86_64.
- NVIDIA RTX 3060 Laptop, 6 GiB VRAM, NullMoth driver 2.6.3.
- macOS 26.7.1 (25G241).
- Built-in 2560×1600@165Hz and HDMI 27G5 2560×1440@144Hz.

No actual display UUIDs, serials, raw logs, profiles or EFI are published.

## Completed checks

- Release build, complete app packaging and strict ad-hoc code-signature verification succeeded locally.
- `bash scripts/check.sh`: 16 safety/policy checks plus independent deadline and persistent-monitor process fixtures passed. Fixtures read live display state but do not configure displays or modify real preferences; child tickets use `changed=false`.
- Manual protected disable: owner saw builtin become black while external image/mouse remained usable; external mode read back at 144Hz.
- Unconfirmed test: helper initiated restoration at the 25-second deadline; owner confirmed both screens usable afterward. The deadline starts recovery, not a guaranteed completion time.
- Confirmed disable: external-only remained usable with 144Hz preserved.
- Direct LaunchAgent startup was exercised in the running login session; automatic disable and external mode were read back.
- First automatic unplug recovery failed. It was paused and manually restored. A later test after identity/re-enumeration changes was reported by the owner as a complete built-in recovery, followed by HDMI reinsertion.
- Final 0.3.2 fixed boot-session identity and helper-liveness checks; after deployment, the helper was observed alive beyond the old 25-second deadline while the external remained active at 144Hz.

## Limits — not yet established

- The second unplug report confirms the owner's observation; the recorded observation window does not establish the complete timing/cause of every step or a full automated reconnect cycle.
- The final 0.3.2 boot-UUID/liveness change was not followed by another full physical hot-plug cycle or a real reboot/login acceptance test.
- No overnight reliability, repeated rapid hot-plug, sleep/wake, remote-session continuity, multiple-external-monitor, native Mac or Apple Silicon qualification.
- A black physical panel does not prove backlight power-off or reduced energy consumption.
- HiDPI override/scaling support depends on the driver; an override file is not evidence that a requested mode exists.

## Manual test plan for contributors

1. Build and run fixture checks without changing display configuration.
2. Keep auto off and a recovery/control path available; connect the real external display.
3. Verify extended desktop, unique identities, active non-mirrored outputs and the intended mode.
4. Test a protected close without confirmation and verify actual restoration.
5. Test close with physical confirmation, then disconnect and reconnect the external while observing both physical screens.
6. Check that refresh rate is preserved, auto pauses on failure and `enable-builtin` restores the intended panel.
7. Separately test app quit/crash, helper failure, driver update/profile invalidation and true login startup. Do not deliberately crash a kernel/driver to test recovery.
8. Report hardware, versions, exact steps, physical observations and readback separately. Do not label a path verified solely because a command returned success.
