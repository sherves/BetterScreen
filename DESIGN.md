# Display automation design

## Policy

0.5.0 evaluates live display records. It requires a usable built-in panel and a real, active, non-mirrored external display with unique identities. It does not read an OS/driver fingerprint or demand a saved confirmation profile. Every application start enables automation and removes legacy confirmation/permanent-pause records.

The controller waits 8 seconds at startup and 4 seconds of stable configuration. Callback notifications and a 2-second poll detect changes. Temporary errors preserve the enabled preference and set a boot-scoped 60-second retry cooldown. A new boot or app start clears obsolete retry state. The controller limits actions to six per minute.

## Transaction and recovery

`DisplayTrial` writes a boot-scoped, tokenized ticket before touching displays. A separate bundled CLI must complete its ready handshake. The app establishes the external as main without changing its mode, requests built-in disable and verifies the active state, external outputs, resolution and refresh rate.

Automatic transactions transition to `monitoring` after readback without user input. Their internal transition deadline is not shown as a manual confirmation countdown. Monitoring continues past that deadline; external loss restores only the panel rather than replaying stale external modes/layout. A pending failed transaction attempts snapshot recovery. An absent helper causes panel restoration and a later automatic retry. API success or PID liveness alone cannot establish physical usability or kernel progress.

The legacy manual CLI trial retains its 25-second confirmation flow for optional diagnostics. It is not part of the automatic startup path, and its confirmation no longer stores an automation profile.

Recovery resolves the recorded physical panel UUID to its current display ID. On Apple Silicon, where `CGDisplayCreateUUIDFromDisplayID` returns `nil` while the internal panel is disabled, recovery falls back strictly to an offline (`!online && !active`), non-synthetic built-in display matching the saved panel's `vendor` / `model` / `serial`. When unplugging the last external monitor pushes WindowServer into headless fallback and omits the disabled panel from `CGSGetDisplayList`, recovery issues `CGSConfigureDisplayEnabled(..., true)` on the saved non-colliding panel ID (from `CGDisplayGetDisplayIDFromUUID` or the current boot's ticket) and still requires exact physical panel UUID readback to confirm completion. It rejects missing/ambiguous targets, synthetic outputs, online externals and virtual placeholders. Emergency recovery when no usable external is present (or when the watchdog exits) is never blocked by the 60-second automatic-disable retry cooldown. Native MacBook clamshell state (`AppleClamshellState` via IOKit) is respected so closed-lid operation does not conflict with macOS. Each panel-enable attempt is bounded to 20 seconds, with requests spaced by three seconds; failed disable operations may be retried in later cooldown periods.

## Process lifetime

Transactions use `kern.bootsessionuuid` and unique tokens so an old helper cannot act on a new boot or ticket. Ready files contain helper PIDs for liveness checks. The GUI and CLI share the preference domain.

The user LaunchAgent runs the installed GUI directly with RunAtLoad and KeepAlive=true, throttled to 10 seconds. The GUI maintains next-login configuration without unloading itself or spawning another copy. Each startup restores automatic mode; explicit manual panel restore/CLI `auto off` pauses only until the next app start/login. To stop entirely, unregister the login agent before restoring the panel. Opening the app again maintains the login item.

## Optional features and permissions

Core display switching and Headless Mode run in the user session. Headless Mode instantiates a CoreGraphics `CGVirtualDisplay` at the MacBook's native built-in resolution inside a detached `DisplayFocusRecovery headless-host` process (holding `IOPMAssertion` keep-awake assertions, ignoring `SIGHUP`) and disables all physical displays with `.forSession` persistence only. Tickets are bound to `kern.bootsessionuuid` so rebooting automatically cancels headless mode, and `DisplaySafety.targets` excludes managed virtual displays (`vendor=0xDF01, product=0x0001`) so normal external-only automation never mistakes the virtual display for a physical monitor. Global hotkey triggering uses Carbon `RegisterEventHotKey` (requiring no Accessibility permission) and opens a floating countdown confirmation panel that auto-executes on timeout unless cancelled.

For permanent Lid-Closed No-Sleep (`pmset -a disablesleep`) and passwordless privileged operations, an optional one-time-authorized root `LaunchDaemon` (`com.holmes.displayfocus.helper`) is installed to `/Library/PrivilegedHelperTools/com.holmes.displayfocus.helper` (`root:wheel`, `0755`) and `/Library/LaunchDaemons/com.holmes.displayfocus.helper.plist` (`root:wheel`, `0644`). It persists the desired lid-sleep policy to `/Library/Application Support/DisplayFocus/power.json`, automatically re-applies `pmset -a disablesleep 1` on every boot (with early-boot `powerd` settle retry) so shutdown/reboot never cancels it, and serves a strictly allowlisted JSON protocol (lid-sleep toggle/sync, validated hex-ID HiDPI override install/remove, uninstall — never arbitrary shell execution) over `/var/run/com.holmes.displayfocus.helper.sock` (`root:admin`, `0660`, verified with `getpeereid`). Gamma adjustment is software-only, keep-awake uses public IOKit assertions, and text size uses an undocumented preference.
