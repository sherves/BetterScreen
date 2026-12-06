# Vendored Snug Upstream Attribution & Notes

- **Repository**: https://github.com/zephyr4123/snug
- **Tag**: `v2.15.0`
- **Commit SHA**: `d18e1dce605a6755180dbd5e4d2346c8f00a0102`
- **License**: MIT License (see `Vendor/Snug/LICENSE`, © 2026 AoyamaShou, © 2026 zephyr4123)
- **Bundled Dependency**: `PermissionFlow` under `Vendor/Snug/Vendor/PermissionFlow` (MIT License)

## Embedded Integration Adjustments in BetterScreen
1. `Sources/Snug` is compiled as library target `SnugRuntime` (excluding standalone-only files `main.swift`, `AppDelegate.swift`, `StatusBarController.swift`, `Debug/`, `Update/`, `UI/UpdateViews.swift`, `UI/AboutView.swift`, `UI/LegacyNotice.swift`).
2. Added `Sources/Snug/App/SnugHost.swift` as the `@MainActor` facade bridging `BetterScreenApp` (`Model`, `MenuView`, `BetterScreenAppDelegate`).
3. `Sources/Snug/App/AppController.swift` accepts an explicit `helperURL` pointing to `BetterScreenRecovery` (`--set-mode` / `--restore-mode`) and defers launch-at-login / app updates to BetterScreen.
4. `Sources/Snug/UI/SettingsWindow.swift` keeps「屏幕」and「触控」pages intact and scopes「通用」to permissions (Accessibility / Screen Recording) since launch-at-login, updates, and quit belong to BetterScreen.
