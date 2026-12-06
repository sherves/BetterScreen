import Foundation
import CoreGraphics
import CryptoKit
import notify

final class DisplaySafetyTests {
    func panel(_ id: UInt32 = 1, identity: String = "builtin", builtin: Bool = true,
               active: Bool = true, online: Bool = true, asleep: Bool = false,
               main: Bool = false, mirror: UInt32 = 0, hz: Double = 165) -> DisplayRecord {
        DisplayRecord(identity: identity, id: id, builtin: builtin, active: active, online: online,
                      asleep: asleep, main: main, mirror: mirror, x: 0, y: 0,
                      width: 2560, height: 1440, pixelWidth: 2560, pixelHeight: 1440, hz: hz)
    }
    var external: DisplayRecord { panel(2, identity: "external", builtin: false, main: true, hz: 144.049) }
    func testRefusesOnlyBuiltinAndGhostExternal() {
        expectThrows(try DisplaySafety.targets([panel()]))
        let ghost = panel(2, identity: "external", builtin: false, active: false)
        expectThrows(try DisplaySafety.targets([panel(), ghost]))
    }
    func testRefusesSleepingExternalAndMirror() {
        expectThrows(try DisplaySafety.targets([panel(), panel(2, identity: "ext", builtin: false, asleep: true)]))
        expectThrows(try DisplaySafety.targets([panel(mirror: 2), external]))
    }
    func testRefusesAmbiguousIdentity() {
        expectThrows(try DisplaySafety.targets([panel(), external, panel(3, identity: "external", builtin: false)]))
    }
    func testTargetsFreshBuiltinAndMainExternal() throws {
        let pair = try DisplaySafety.targets([panel(99), external])
        expectEqual(pair.0.id, 99)
        expectEqual(pair.1.identity, "external")
    }
    func testSilentDisableFailureIsRejected() {
        let before = [panel(), external]
        expectThrows(try DisplaySafety.validateDisabled(before, builtin: "builtin", external: "external", now: before))
    }
    func testSuccessfulLogicalDisablePreserves144Hz() {
        let before = [panel(), external]
        expectNoThrow(try DisplaySafety.validateDisabled(before, builtin: "builtin", external: "external",
                            now: [panel(active: false), external]))
    }
    func testExternalBlackoutOrRefreshDowngradeFails() {
        let before = [panel(), external]
        for ext in [panel(2, identity: "external", builtin: false, active: false, main: true, hz: 144.049),
                    panel(2, identity: "external", builtin: false, main: true, hz: 60),
                    panel(2, identity: "external", builtin: false, main: false, hz: 144.049)] {
            expectThrows(try DisplaySafety.validateDisabled(before, builtin: "builtin", external: "external",
                                now: [panel(active: false), ext]))
        }
    }
    func testPhysicalUnplugTriggersRecoveryImmediately() {
        expectTrue(DisplayTrial.shouldRecover(deadline: 25, uptime: 1, before: [panel(), external], external: "external", now: [panel()]))
    }
    func testDeadlineTriggersRecoveryEvenIfCGReportsHealthy() {
        expectTrue(DisplayTrial.shouldRecover(deadline: 25, uptime: 25, before: [panel(), external], external: "external", now: [panel(active: false), external]))
        expectFalse(DisplayTrial.shouldRecover(deadline: 25, uptime: 24.9, before: [panel(), external], external: "external", now: [panel(active: false), external]))
    }
    func testModeReadbackDoesNotTrustModeID() {
        let desired = ModeInfo(id: 15, width: 1920, height: 1080, pixelWidth: 1920, pixelHeight: 1080, refreshRate: 144, isUsable: true)
        let ignored = ModeInfo(id: 15, width: 2560, height: 1440, pixelWidth: 2560, pixelHeight: 1440, refreshRate: 144, isUsable: true)
        expectFalse(ignored.matches(desired))
        let alias = ModeInfo(id: 16, width: 1920, height: 1080, pixelWidth: 1920, pixelHeight: 1080, refreshRate: 144.049, isUsable: true)
        expectTrue(alias.matches(desired))
        let hidpi = ModeInfo(id: 17, width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160, refreshRate: 144, isUsable: true)
        expectFalse(hidpi.matches(desired))
    }
    func testAutomationNeedsNoSavedProfileOrDriverFingerprint() {
        // This models a clean install or a driver update with an obsolete saved profile.
        let suite = "BetterScreen-AutoChecks-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        Store.defaultsOverride = defaults
        defer { Store.defaultsOverride = nil; defaults.removePersistentDomain(forName: suite) }
        expectTrue(AutomaticDisplayPolicy.allows([panel(), external]))
        defaults.set(Data("obsolete driver and profile".utf8), forKey: "BetterScreen.automaticProfile.v1")
        expectTrue(AutomaticDisplayPolicy.allows([panel(90), panel(200, identity: "new-external", builtin: false, main: true, hz: 60)]))
        expectTrue(AutomaticDisplayPolicy.allows([panel(identity: "new-panel"), external]))
    }
    func testAutomationWaitsForRealExternalWithoutChangingItsMode() {
        expectFalse(AutomaticDisplayPolicy.allows([panel()]))
        expectTrue(AutomaticDisplayPolicy.allows([panel(), panel(2, identity: "external", builtin: false, main: true, hz: 60)]))
        expectFalse(AutomaticDisplayPolicy.allows([panel(), panel(2, identity: "external", builtin: false, asleep: true)]))
        expectFalse(AutomaticDisplayPolicy.allows([panel(mirror: 2), external]))
        expectFalse(AutomaticDisplayPolicy.allows([panel(), external, external]))
        var placeholder = external; placeholder.synthetic = true
        expectFalse(AutomaticDisplayPolicy.allows([panel(), placeholder]))
    }
    func testStartupResumesLegacyDisabledSettingsAndRemovesConfirmation() {
        let suite = "BetterScreen-StartupChecks-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        Store.defaultsOverride = defaults
        defer { Store.defaultsOverride = nil; defaults.removePersistentDomain(forName: suite) }
        expectTrue(Store.autoEnabled) // new installs default on
        Store.autoEnabled = false
        defaults.set("old permanent pause", forKey: "BetterScreen.autoPauseReason")
        defaults.set(Data("old profile".utf8), forKey: "BetterScreen.automaticProfile.v1")
        AutomaticDisplayPolicy.resume()
        expectTrue(Store.autoEnabled)
        expectTrue(defaults.object(forKey: "BetterScreen.autoPauseReason") == nil)
        expectTrue(defaults.object(forKey: "BetterScreen.automaticProfile.v1") == nil)
        AutomaticDisplayPolicy.pause("temporary failure")
        expectTrue(Store.autoEnabled) // errors must never turn the feature off
        expectFalse(AutomaticDisplayPolicy.retryAllowed)
        AutomaticDisplayPolicy.resume()
        expectTrue(AutomaticDisplayPolicy.retryAllowed)
    }
    func testRetryCooldownExpiresAndNeverBlocksNextBoot() {
        let retry = AutomaticRetryState(boot: "A", until: 100, reason: "temporary")
        expectFalse(retry.ready(boot: "A", uptime: 99.9))
        expectTrue(retry.ready(boot: "A", uptime: 100))
        expectTrue(retry.ready(boot: "A", uptime: 1000))
        expectTrue(retry.ready(boot: "B", uptime: 1))
    }
    func testAutomaticTransactionNeverShowsManualConfirmation() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("BetterScreenPendingChecks-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        DisplayTrial.recoveryFolderOverride = root
        defer { DisplayTrial.recoveryFolderOverride = nil; try? FileManager.default.removeItem(at: root) }
        var ticket = DisplayTrial.Ticket(token: "test", boot: DisplayTrial.bootIdentity,
            before: [panel(), external], builtin: "builtin", external: "external", deadline: 100,
            changed: false, state: "armed", detail: "fixture", automatic: true)
        let file = root.appendingPathComponent("trial.json")
        try JSONEncoder().encode(ticket).write(to: file, options: .atomic)
        expectFalse(DisplayTrial.isPending)
        expectEqual(DisplayTrial.secondsLeft, 0)
        expectTrue(DisplayTrial.transactionPending)
        ticket.automatic = false
        try JSONEncoder().encode(ticket).write(to: file, options: .atomic)
        expectTrue(DisplayTrial.isPending)
        ticket.state = "restored"
        try JSONEncoder().encode(ticket).write(to: file, options: .atomic)
        expectFalse(DisplayTrial.transactionPending)
    }
    func testStabilityRequiresContinuousPresenceAndRestartsAfterChange() {
        var gate = DisplayStabilityGate()
        expectFalse(gate.observe("A", now: 0))
        expectFalse(gate.observe("A", now: 3.9))
        expectTrue(gate.observe("A", now: 4))
        expectFalse(gate.observe(nil, now: 5))
        expectFalse(gate.observe("A", now: 6))
        expectFalse(gate.observe("B", now: 9))
        expectFalse(gate.observe("B", now: 12.9))
        expectTrue(gate.observe("B", now: 13))
    }
    func testConfirmedMonitorRecoversLossButDoesNotRevertUserModeChanges() {
        expectFalse(DisplayTrial.monitoringShouldRecover(external: "external", now: [external]))
        expectFalse(DisplayTrial.monitoringShouldRecover(external: "external", now: [panel(2, identity: "external", builtin: false, hz: 60)]))
        expectTrue(DisplayTrial.monitoringShouldRecover(external: "external", now: [panel()]))
        expectTrue(DisplayTrial.monitoringShouldRecover(external: "external", now: [panel(2, identity: "external", builtin: false, asleep: true)]))
        expectTrue(DisplayTrial.monitoringShouldRecover(external: "external", now: [external, external]))
    }
    func testLateConfirmationRemembersOnlyRecentSuccessfullyRestoredManualTests() {
        var t = DisplayTrial.Ticket(token: "t", boot: "boot-A", before: [panel(), external], builtin: "builtin",
            external: "external", deadline: 25, changed: true, state: "restored", detail: "已恢复切换前的显示配置", automatic: false)
        expectTrue(DisplayTrial.canRememberRestoredTest(t, boot: "boot-A", uptime: 26))
        expectFalse(DisplayTrial.canRememberRestoredTest(t, boot: "boot-B", uptime: 26))
        expectFalse(DisplayTrial.canRememberRestoredTest(t, boot: "boot-A", uptime: 326))
        t.state = "recoveryFailed"; expectFalse(DisplayTrial.canRememberRestoredTest(t, boot: "boot-A", uptime: 26))
        t.state = "restored"; t.automatic = true; expectFalse(DisplayTrial.canRememberRestoredTest(t, boot: "boot-A", uptime: 26))
        t.automatic = false; t.changed = false; expectFalse(DisplayTrial.canRememberRestoredTest(t, boot: "boot-A", uptime: 26))
    }
    func testRecoveryUsesPanelUUIDWhenExternalIsMislabelledBuiltin() throws {
        let virtualExternal = panel(1104977153, identity: "external", builtin: true, main: true, hz: 60)
        let renumberedPanel = panel(1104977152, identity: "builtin", builtin: true, active: false, online: false)
        let selected = try DisplaySafety.recoveryPanel([virtualExternal, renumberedPanel], expectedIdentity: "builtin")
        expectEqual(selected.id, UInt32(1104977152))
        expectThrows(try DisplaySafety.recoveryPanel([virtualExternal], expectedIdentity: "builtin"))
        expectThrows(try DisplaySafety.recoveryPanel([virtualExternal, renumberedPanel], expectedIdentity: nil))
        var fakeExternal = virtualExternal; fakeExternal.synthetic = true
        expectFalse(fakeExternal.usable)
        expectTrue(DisplayTrial.monitoringShouldRecover(external: "external", now: [fakeExternal]))
    }
    func testAppleSiliconOfflinePanelRecoversWithoutUUID() throws {
        let beforePanel = DisplayRecord(identity: "00000000-0000-4000-8000-000000000001", id: 1, builtin: true,
            active: true, online: true, asleep: false, main: false, mirror: 0, x: 0, y: 0,
            width: 1512, height: 982, pixelWidth: 3024, pixelHeight: 1964, hz: 120,
            synthetic: false, vendor: 0x610, model: 0xa05c, serial: 1234567890, hasUUID: true)
        let disabledPanel = DisplayRecord(identity: "true-1552-41052-1234567890", id: 1, builtin: true,
            active: false, online: false, asleep: false, main: false, mirror: 0, x: 0, y: 0,
            width: 1512, height: 982, pixelWidth: 3024, pixelHeight: 1964, hz: 120,
            synthetic: false, vendor: 0x610, model: 0xa05c, serial: 1234567890, hasUUID: false)
        let selected = try DisplaySafety.recoveryPanel([external, disabledPanel],
            expectedIdentity: beforePanel.identity, expectedPanel: beforePanel)
        expectEqual(selected.id, UInt32(1))
        var zeroSerialPanel = disabledPanel; zeroSerialPanel.serial = 0
        let selectedZero = try DisplaySafety.recoveryPanel([external, zeroSerialPanel],
            expectedIdentity: beforePanel.identity, expectedPanel: beforePanel)
        expectEqual(selectedZero.id, UInt32(1))
        expectNoThrow(try DisplaySafety.validateDisabled([beforePanel, external],
            builtin: beforePanel.identity, external: external.identity, now: [disabledPanel, external]))
        // Wrong vendor/model or online status must never match as the offline Apple Silicon panel.
        var wrongHardware = disabledPanel; wrongHardware.vendor = 0x20a3; wrongHardware.model = 0x107a
        expectThrows(try DisplaySafety.recoveryPanel([external, wrongHardware],
            expectedIdentity: beforePanel.identity, expectedPanel: beforePanel))
        var wrongSerial = disabledPanel; wrongSerial.serial = 9999
        expectThrows(try DisplaySafety.recoveryPanel([external, wrongSerial],
            expectedIdentity: beforePanel.identity, expectedPanel: beforePanel))
        let onlineImpostor = DisplayRecord(identity: "true-1552-41052-1234567890", id: 9, builtin: true,
            active: true, online: true, asleep: false, main: false, mirror: 0, x: 0, y: 0,
            width: 2560, height: 1440, pixelWidth: 2560, pixelHeight: 1440, hz: 60,
            synthetic: false, vendor: 0x610, model: 0xa05c, serial: 1234567890, hasUUID: false)
        expectThrows(try DisplaySafety.recoveryPanel([external, onlineImpostor],
            expectedIdentity: beforePanel.identity, expectedPanel: beforePanel))
    }
    func testAppleSiliconLegacyTicketWithoutHardwareFieldsStillRequiresUUID() {
        let legacyBefore = panel(1, identity: "00000000-0000-4000-8000-000000000001")
        let offlineNoUUID = DisplayRecord(identity: "true-1552-41052-0", id: 1, builtin: true,
            active: false, online: false, asleep: false, main: false, mirror: 0, x: 0, y: 0,
            width: 1512, height: 982, pixelWidth: 3024, pixelHeight: 1964, hz: 120,
            synthetic: false, vendor: 0x610, model: 0xa05c, serial: 0, hasUUID: false)
        expectThrows(try DisplaySafety.recoveryPanel([external, offlineNoUUID],
            expectedIdentity: legacyBefore.identity, expectedPanel: legacyBefore))
    }
    func testAppleSiliconHeadlessFallbackRecoversOmittedBuiltinSafely() {
        let beforePanel = DisplayRecord(identity: "00000000-0000-4000-8000-000000000001", id: 1, builtin: true,
            active: true, online: true, asleep: false, main: true, mirror: 0, x: 0, y: 0,
            width: 1512, height: 982, pixelWidth: 3024, pixelHeight: 1964, hz: 120,
            synthetic: false, vendor: 0x610, model: 0xa05c, serial: 1234567890, hasUUID: true)
        let headlessVirtual = DisplayRecord(identity: "00000000-0000-4000-8000-000000000006", id: 6, builtin: false,
            active: true, online: true, asleep: false, main: true, mirror: 0, x: 0, y: 0,
            width: 1920, height: 1080, pixelWidth: 1920, pixelHeight: 1080, hz: 60,
            synthetic: true, vendor: 0x756e6b6e, model: 0x76697274, serial: 0, hasUUID: true)
        // Exact headless unplug state: WindowServer omits id=1 and exposes only synthetic id=6.
        let idsFromTicket = DisplaySafety.headlessRecoveryCandidateIDs(
            records: [headlessVirtual], expectedIdentity: beforePanel.identity, expectedPanel: beforePanel,
            savedBuiltinID: 1, uuidLookup: { _ in nil })
        expectEqual(idsFromTicket, [1])
        // When UUID lookup returns a distinct ID, both non-colliding IDs are candidates, UUID lookup first.
        let idsWithUUID = DisplaySafety.headlessRecoveryCandidateIDs(
            records: [headlessVirtual], expectedIdentity: beforePanel.identity, expectedPanel: beforePanel,
            savedBuiltinID: 1, uuidLookup: { _ in 4 })
        expectEqual(idsWithUUID, [4, 1])
        // Must NEVER target an ID currently occupied by an external or synthetic display.
        let collidingExternal = panel(1, identity: "external", builtin: false, main: true, hz: 144)
        let blocked = DisplaySafety.headlessRecoveryCandidateIDs(
            records: [collidingExternal], expectedIdentity: beforePanel.identity, expectedPanel: beforePanel,
            savedBuiltinID: 1, uuidLookup: { _ in 1 })
        expectEqual(blocked, [])
        // Must NOT trigger when a built-in record is already present in CGSGetDisplayList.
        let present = DisplaySafety.headlessRecoveryCandidateIDs(
            records: [beforePanel], expectedIdentity: beforePanel.identity, expectedPanel: beforePanel,
            savedBuiltinID: 1, uuidLookup: { _ in 1 })
        expectEqual(present, [])
        // Saved builtinID fallback works without a ticket ONLY in true headless state (no usable displays).
        let savedHeadless = DisplaySafety.headlessRecoveryCandidateIDs(
            records: [headlessVirtual], expectedIdentity: nil, expectedPanel: nil,
            savedBuiltinID: 1, uuidLookup: { _ in nil })
        expectEqual(savedHeadless, [1])
        let savedNotHeadless = DisplaySafety.headlessRecoveryCandidateIDs(
            records: [external], expectedIdentity: nil, expectedPanel: nil,
            savedBuiltinID: 1, uuidLookup: { _ in nil })
        expectEqual(savedNotHeadless, [])
    }
    func testRecoverableTicketIncludesRecoveryFailed() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("BetterScreenRecoverableChecks-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        DisplayTrial.recoveryFolderOverride = root
        defer { DisplayTrial.recoveryFolderOverride = nil; try? FileManager.default.removeItem(at: root) }
        var ticket = DisplayTrial.Ticket(token: "t", boot: DisplayTrial.bootIdentity,
            before: [panel(), external], builtin: "builtin", external: "external", deadline: 100,
            changed: true, state: "recoveryFailed", detail: "fixture", automatic: true)
        let file = root.appendingPathComponent("trial.json")
        try JSONEncoder().encode(ticket).write(to: file, options: .atomic)
        expectTrue(DisplayTrial.hasRecoverableTicket)
        expectFalse(DisplayTrial.hasManagedTicket)
        ticket.state = "restored"
        try JSONEncoder().encode(ticket).write(to: file, options: .atomic)
        expectFalse(DisplayTrial.hasRecoverableTicket)
    }
    func testPowerManagerParsesSleepDisabledAndPowerSource() {
        let onOutput = """
        System-wide power settings:
         SleepDisabled\t\t1
        Currently in use:
         sleep                0
        """
        let offOutput = """
        System-wide power settings:
         SleepDisabled\t\t0
        """
        expectEqual(PowerManager.parseSleepDisabled(from: onOutput), true)
        expectEqual(PowerManager.parseSleepDisabled(from: offOutput), false)
        expectEqual(PowerManager.parseSleepDisabled(from: "Currently in use:\n sleep 1"), nil)
        expectEqual(PowerManager.parsePowerSource(from: "Now drawing from 'AC Power'\n -InternalBattery-0 100%"), .ac)
        expectEqual(PowerManager.parsePowerSource(from: "Now drawing from 'Battery Power'\n -InternalBattery-0 84%"), .battery)
        expectEqual(PowerManager.parsePowerSource(from: "Unknown"), .unknown)
    }
    func testVirtualDisplaySpecPreservesNativeResolutionAndParsesCustom() {
        let builtin = DisplayRecord(identity: "00000000-0000-4000-8000-000000000001", id: 1, builtin: true,
            active: true, online: true, asleep: false, main: true, mirror: 0, x: 0, y: 0,
            width: 1512, height: 982, pixelWidth: 3024, pixelHeight: 1964, hz: 120,
            synthetic: false, vendor: 0x610, model: 0xa05c, serial: 1234567890, hasUUID: true)
        let spec = VirtualDisplaySpec.fromBuiltinRecord(builtin, sizeMM: CGSize(width: 301.2, height: 195.6))
        expectEqual(spec.logicalWidth, 1512)
        expectEqual(spec.logicalHeight, 982)
        expectEqual(spec.pixelWidth, 3024)
        expectEqual(spec.pixelHeight, 1964)
        expectTrue(spec.hiDPI)
        expectEqual(spec.candidateLogicalModes().first?.width, 1512)
        expectEqual(spec.candidateLogicalModes().first?.height, 982)
        let custom = VirtualDisplaySpec.parseCustom("1920x1080@60", hiDPI: true)
        expectEqual(custom?.logicalWidth, 1920)
        expectEqual(custom?.logicalHeight, 1080)
        expectEqual(custom?.pixelWidth, 3840)
        expectEqual(custom?.pixelHeight, 2160)
        expectTrue(VirtualDisplaySpec.parseCustom("bad-input") == nil)
    }
    func testManagedVirtualDisplayNeverTriggersExternalOnlyAutomation() {
        expectEqual(VirtualDisplay.vendorID, 0xB501)
        expectEqual(VirtualDisplay.productID, 0x0001)
        expectEqual(VirtualDisplay.displayName, "BetterScreen Virtual Display")
        let managedVirtual = DisplayRecord(identity: "VIRTUAL-UUID", id: 8, builtin: false,
            active: true, online: true, asleep: false, main: true, mirror: 0, x: 0, y: 0,
            width: 1512, height: 982, pixelWidth: 3024, pixelHeight: 1964, hz: 60,
            synthetic: false, vendor: VirtualDisplay.vendorID, model: VirtualDisplay.productID,
            serial: VirtualDisplay.serialNumber, hasUUID: true)
        expectTrue(managedVirtual.isVirtual)
        expectThrows(try DisplaySafety.targets([panel(), managedVirtual]))
        expectFalse(AutomaticDisplayPolicy.allows([panel(), managedVirtual]))
        // Saved builtinID recovery still works when only our managed virtual display is present.
        let ids = DisplaySafety.headlessRecoveryCandidateIDs(
            records: [managedVirtual], expectedIdentity: nil, expectedPanel: nil,
            savedBuiltinID: 1, uuidLookup: { _ in nil })
        expectEqual(ids, [1])
    }
    func testSnugVirtualDisplaysAreExcludedFromPhysicalExternalTargets() {
        expectEqual(VirtualDisplay.snugVendorID, 0x534E)
        expectEqual(VirtualDisplay.snugPortraitProductID, 0x00F0)
        expectEqual(VirtualDisplay.snugLandscapeProductID, 0x00F1)
        let snugPortrait = DisplayRecord(identity: "SNUG-PORTRAIT-UUID", id: 9, builtin: false,
            active: true, online: true, asleep: false, main: true, mirror: 0, x: 0, y: 0,
            width: 402, height: 874, pixelWidth: 804, pixelHeight: 1748, hz: 60,
            synthetic: false, vendor: VirtualDisplay.snugVendorID, model: VirtualDisplay.snugPortraitProductID,
            serial: 1, hasUUID: true)
        let snugLandscape = DisplayRecord(identity: "SNUG-LANDSCAPE-UUID", id: 10, builtin: false,
            active: true, online: true, asleep: false, main: false, mirror: 0, x: 402, y: 0,
            width: 1194, height: 834, pixelWidth: 2388, pixelHeight: 1668, hz: 60,
            synthetic: false, vendor: VirtualDisplay.snugVendorID, model: VirtualDisplay.snugLandscapeProductID,
            serial: 2, hasUUID: true)
        expectTrue(VirtualDisplay.isSnugVirtual(vendor: snugPortrait.vendor, model: snugPortrait.model))
        expectTrue(VirtualDisplay.isSnugVirtual(vendor: snugLandscape.vendor, model: snugLandscape.model))
        expectTrue(snugPortrait.isVirtual)
        expectTrue(snugLandscape.isVirtual)
        expectThrows(try DisplaySafety.targets([panel(), snugPortrait]))
        expectThrows(try DisplaySafety.targets([panel(), snugLandscape]))
        expectFalse(AutomaticDisplayPolicy.allows([panel(), snugPortrait]))
        expectFalse(AutomaticDisplayPolicy.allows([panel(), snugLandscape]))
    }
    func testHeadlessTicketExpiresOnRebootAndSupportsBuiltinRecovery() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("BetterScreenHeadlessChecks-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        HeadlessMode.recoveryFolderOverride = root
        defer { HeadlessMode.recoveryFolderOverride = nil; try? FileManager.default.removeItem(at: root) }
        let beforePanel = DisplayRecord(identity: "00000000-0000-4000-8000-000000000001", id: 1, builtin: true,
            active: true, online: true, asleep: false, main: true, mirror: 0, x: 0, y: 0,
            width: 1512, height: 982, pixelWidth: 3024, pixelHeight: 1964, hz: 120,
            synthetic: false, vendor: 0x610, model: 0xa05c, serial: 1234567890, hasUUID: true)
        let activeTicket = HeadlessTicket(token: "tok1", boot: DisplayTrial.bootIdentity, state: "active",
            detail: "fixture", hostPID: nil, virtualDisplayID: 8, virtualIdentity: "VIRTUAL-UUID",
            spec: .defaultFallback, disabledPhysicals: [beforePanel], beforeRecords: [beforePanel])
        try HeadlessMode.writeTicket(activeTicket)
        expectTrue(HeadlessMode.isActive)
        expectTrue(HeadlessMode.hasRecoverableTicket)
        expectEqual(HeadlessMode.recoveryBuiltinRecord?.identity, beforePanel.identity)
        // After a reboot (different boot UUID), headless mode must automatically be inactive and cleaned up.
        let staleRebootTicket = HeadlessTicket(token: "tok-old", boot: "PREVIOUS-BOOT-UUID", state: "active",
            detail: "fixture", hostPID: 99999, virtualDisplayID: 8, virtualIdentity: "VIRTUAL-UUID",
            spec: .defaultFallback, disabledPhysicals: [beforePanel], beforeRecords: [beforePanel])
        try HeadlessMode.writeTicket(staleRebootTicket)
        expectFalse(HeadlessMode.isActive)
        expectFalse(HeadlessMode.hasRecoverableTicket)
        expectTrue(HeadlessMode.recoveryBuiltinRecord == nil)
        HeadlessMode.cleanupStaleBootTickets()
        expectFalse(FileManager.default.fileExists(atPath: HeadlessMode.ticketURL.path))
    }
    func testHotKeyValidationFormattingAndStorePersistence() {
        let suite = "BetterScreen-HotKeyChecks-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        Store.defaultsOverride = defaults
        defer { Store.defaultsOverride = nil; defaults.removePersistentDomain(forName: suite) }
        expectEqual(Store.headlessHotKey, .defaultHeadless)
        expectEqual(HotKeyShortcut.defaultHeadless.displayString, "⌃⌥⌘H")
        expectTrue(HotKeyShortcut.defaultHeadless.isValid)
        // Plain letter without Cmd/Opt/Ctrl must be rejected; F-key without modifier is allowed.
        expectFalse(HotKeyShortcut(keyCode: 0, modifiers: 0).isValid)
        expectFalse(HotKeyShortcut(keyCode: 0, modifiers: 512).isValid) // Shift+A only
        expectTrue(HotKeyShortcut(keyCode: 111, modifiers: 0).isValid) // F12
        let custom = HotKeyShortcut(keyCode: 0, modifiers: HotKeyShortcut.defaultHeadless.modifiers)
        Store.headlessHotKey = custom
        expectEqual(Store.headlessHotKey, custom)
        Store.headlessHotKey = nil
        expectTrue(Store.headlessHotKey == nil)
        expectEqual(Store.headlessHotKeyCountdown, 5)
        Store.headlessHotKeyCountdown = 8
        expectEqual(Store.headlessHotKeyCountdown, 8)
        Store.headlessHotKeyCountdown = 99
        expectEqual(Store.headlessHotKeyCountdown, 30)
    }
    private func makeHelperTempDir(prefix: String) throws -> (root: URL, sockPath: String) {
        let base = FileManager.default.temporaryDirectory
        let candidateDir = base.appendingPathComponent("\(prefix)-\(UUID().uuidString.prefix(8))")
        let candidateSock = candidateDir.appendingPathComponent("h.sock").path
        if candidateSock.utf8.count < 100 {
            try FileManager.default.createDirectory(at: candidateDir, withIntermediateDirectories: true)
            return (candidateDir, candidateSock)
        }
        let minimalDir = base.appendingPathComponent(String(UUID().uuidString.prefix(6)))
        let minimalSock = minimalDir.appendingPathComponent("s").path
        try FileManager.default.createDirectory(at: minimalDir, withIntermediateDirectories: true)
        return (minimalDir, minimalSock)
    }

    func testPrivilegedHelperHexValidationAndDaemonPlist() throws {
        expectEqual(PrivilegedHelper.label, "com.betterscreen.helper")
        expectEqual(PrivilegedHelper.protocolVersion, "0.9.0")
        expectTrue(PrivilegedHelper.isValidHexID("20a3"))
        expectTrue(PrivilegedHelper.isValidHexID("107a"))
        expectTrue(PrivilegedHelper.isValidHexID("610"))
        expectFalse(PrivilegedHelper.isValidHexID(""))
        expectFalse(PrivilegedHelper.isValidHexID("20A3")) // must be lowercase
        expectFalse(PrivilegedHelper.isValidHexID("../etc"))
        expectFalse(PrivilegedHelper.isValidHexID("123456789"))
        expectFalse(PrivilegedHelper.isValidHexID("10/20"))

        // P3 #19: makeSockAddr must reject empty or >=104-byte paths instead of truncating sun_path
        expectNoThrow(try PrivilegedHelper.makeSockAddr("/var/run/test.sock"))
        expectNoThrow(try PrivilegedHelper.makeSockAddr(String(repeating: "a", count: 103)))
        expectThrows(try PrivilegedHelper.makeSockAddr(""))
        expectThrows(try PrivilegedHelper.makeSockAddr(String(repeating: "a", count: 104)))

        let plistData = try PrivilegedHelper.launchDaemonPlistData()
        let obj = try PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any]
        expectEqual(obj?["Label"] as? String, PrivilegedHelper.label)
        expectEqual(obj?["RunAtLoad"] as? Bool, true)
        expectEqual(obj?["KeepAlive"] as? Bool, true)
        let args = obj?["ProgramArguments"] as? [String]
        expectEqual(args, [PrivilegedHelper.binaryPath, "privileged-daemon"])

        // P0 #1 + 0.8.1 + 0.9.0 regression checks: install script must never copy plist/config from user-writable temp dirs,
        // must enforce umask 022, stage + codesign verify + atomic mv -f, retire legacy helper & migrate power.json,
        // apply pmset immediately, never invoke kickstart -k, and pass bash -n syntax validation.
        let installOn = PrivilegedHelper.buildInstallShell(
            srcBin: "/tmp/bin", tmpPlistPath: "/var/folders/evil/a.plist", tmpConfigPath: "/var/folders/evil/p.json",
            overwriteConfig: true, initialLidSleepDisabled: true)
        expectTrue(installOn.contains("umask 022"))
        expectTrue(installOn.contains("/Library/PrivilegedHelperTools/.helper.tmp.$$"))
        expectTrue(installOn.contains("/usr/bin/codesign --verify --strict"))
        expectTrue(installOn.contains("mv -f"))
        expectTrue(installOn.contains("/usr/bin/base64 -D"))
        expectFalse(installOn.contains("/var/folders/"))
        expectFalse(installOn.contains("a.plist"))
        expectFalse(installOn.contains("p.json"))
        expectTrue(installOn.contains("/bin/launchctl bootout system/\(PrivilegedHelper.legacyLabel)"))
        expectTrue(installOn.contains(PrivilegedHelper.legacyPlistPath))
        expectTrue(installOn.contains(PrivilegedHelper.legacyBinaryPath))
        expectTrue(installOn.contains(PrivilegedHelper.legacySocketPath))
        expectTrue(installOn.contains("/usr/bin/pmset -a disablesleep 1"))
        expectTrue(installOn.contains("/bin/launchctl bootstrap system"))
        expectFalse(installOn.contains("kickstart -k"))
        expectEqual(Proc.run("/bin/bash", ["-n", "-c", installOn]).status, 0)

        let cfgData = try JSONEncoder().encode(PersistentPowerConfig(lidSleepDisabled: false, updatedAt: 1))
        let installWithHash = PrivilegedHelper.buildInstallShell(
            srcBin: "/Applications/BetterScreen.app/Contents/MacOS/BetterScreenRecovery",
            plistData: plistData,
            configData: cfgData,
            overwriteConfig: false,
            initialLidSleepDisabled: nil,
            expectedSrcSHA256: String(repeating: "a", count: 64)
        )
        expectTrue(installWithHash.contains("/usr/bin/shasum -a 256"))
        expectTrue(installWithHash.contains("if [ -L \(Proc.q(PrivilegedHelper.defaultConfigDir)) ]"))
        expectTrue(installWithHash.contains("if [ -L \(Proc.q(PrivilegedHelper.defaultConfigPath)) ]"))
        expectTrue(installWithHash.contains("[ ! -L \(Proc.q(PrivilegedHelper.legacyConfigDir)) ]"))
        expectTrue(installWithHash.contains("/usr/bin/plutil -extract lidSleepDisabled raw -expect bool"))
        expectFalse(installWithHash.contains("/usr/bin/pmset -a disablesleep"))
        expectFalse(installWithHash.contains("kickstart -k"))
        expectEqual(Proc.run("/bin/bash", ["-n", "-c", installWithHash]).status, 0)
    }
    func testPrivilegedHelperUnixSocketRoundtripAndHiDPI() throws {
        let (root, sockPath) = try makeHelperTempDir(prefix: "bs-ipc")
        let cfgPath = root.appendingPathComponent("power.json").path
        let hidpiRoot = root.appendingPathComponent("Overrides").path

        var mockSleepDisabled = false
        let stateLock = NSLock()
        PrivilegedHelper.socketPathOverride = sockPath
        PrivilegedHelper.configPathOverride = cfgPath
        PrivilegedHelper.hidpiBaseDirOverride = hidpiRoot
        PrivilegedHelper.pmsetQueryOverride = {
            stateLock.lock(); defer { stateLock.unlock() }
            return mockSleepDisabled
        }
        PrivilegedHelper.pmsetApplyOverride = { val in
            stateLock.lock(); mockSleepDisabled = val; stateLock.unlock()
            return .success(val)
        }
        defer {
            PrivilegedHelper.requestDaemonStop()
            PrivilegedHelper.socketPathOverride = nil
            PrivilegedHelper.configPathOverride = nil
            PrivilegedHelper.hidpiBaseDirOverride = nil
            PrivilegedHelper.pmsetApplyOverride = nil
            PrivilegedHelper.pmsetQueryOverride = nil
            try? FileManager.default.removeItem(at: root)
        }

        let readySem = DispatchSemaphore(value: 0)
        let doneSem = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            try? PrivilegedHelper.runDaemon(enforceBootConfig: false, onReady: { readySem.signal() })
            doneSem.signal()
        }
        expectEqual(readySem.wait(timeout: .now() + 3), .success)

        // 1. Ping over real AF_UNIX socket
        let pingResp = PrivilegedHelper.ping(timeoutSeconds: 2)
        expectTrue(pingResp?.ok == true)
        expectEqual(pingResp?.version, PrivilegedHelper.protocolVersion)
        expectEqual(pingResp?.actualLidSleepDisabled, false)

        // 2. Enable lidSleepDisabled -> persists to power.json and updates mock pmset
        try PrivilegedHelper.setLidSleepDisabled(true)
        expectEqual(PrivilegedHelper.readPersistedConfig()?.lidSleepDisabled, true)
        expectEqual(PrivilegedHelper.ping()?.actualLidSleepDisabled, true)

        // 3. Simulate macOS reboot resetting SleepDisabled to 0 while power.json remains true
        stateLock.lock(); mockSleepDisabled = false; stateLock.unlock()
        let synced = try PrivilegedHelper.syncLidSleep()
        expectTrue(synced)
        stateLock.lock(); let afterSync = mockSleepDisabled; stateLock.unlock()
        expectTrue(afterSync)

        // 4. Disable lidSleepDisabled -> persists false and resets mock pmset
        try PrivilegedHelper.setLidSleepDisabled(false)
        expectEqual(PrivilegedHelper.readPersistedConfig()?.lidSleepDisabled, false)
        stateLock.lock(); let afterOff = mockSleepDisabled; stateLock.unlock()
        expectFalse(afterOff)

        // 5. HiDPI install/remove via socket + strict P1 #8 schema & path-traversal rejection
        let validEntry = Data([0x00, 0x00, 0x0f, 0x00, 0x00, 0x00, 0x08, 0x70, 0x00, 0x00, 0x00, 0x01, 0x00, 0x20, 0x00, 0x00])
        let validPlist = try PropertyListSerialization.data(
            fromPropertyList: [
                "DisplayProductName": "Test27G5",
                "DisplayVendorID": 0x20a3,
                "DisplayProductID": 0x107a,
                "scale-resolutions": [validEntry],
            ], format: .xml, options: 0)
        try PrivilegedHelper.installHiDPI(vendorHex: "20a3", productHex: "107a", plistData: validPlist)
        let expectedFile = "\(hidpiRoot)/DisplayVendorID-20a3/DisplayProductID-107a"
        expectTrue(FileManager.default.fileExists(atPath: expectedFile))
        let writtenObj = try PropertyListSerialization.propertyList(from: Data(contentsOf: URL(fileURLWithPath: expectedFile)), format: nil) as? [String: Any]
        expectEqual(writtenObj?["DisplayProductName"] as? String, "Test27G5")
        expectEqual(writtenObj?["DisplayVendorID"] as? Int, 0x20a3)
        expectEqual(writtenObj?["DisplayProductID"] as? Int, 0x107a)
        try PrivilegedHelper.removeHiDPI(vendorHex: "20a3", productHex: "107a")
        expectFalse(FileManager.default.fileExists(atPath: expectedFile))

        // Reject path traversal
        expectThrows(try PrivilegedHelper.installHiDPI(vendorHex: "../bad", productHex: "107a", plistData: validPlist))
        // Reject incomplete dictionary missing required keys
        let partialPlist = try PropertyListSerialization.data(
            fromPropertyList: ["DisplayProductName": "Test27G5"], format: .xml, options: 0)
        expectThrows(try PrivilegedHelper.installHiDPI(vendorHex: "20a3", productHex: "107a", plistData: partialPlist))
        // Reject arbitrary extra keys (e.g. IODisplayEDID injection)
        let injectedPlist = try PropertyListSerialization.data(
            fromPropertyList: [
                "DisplayProductName": "Test27G5",
                "DisplayVendorID": 0x20a3,
                "DisplayProductID": 0x107a,
                "scale-resolutions": [validEntry],
                "IODisplayEDID": Data([1, 2, 3, 4]),
            ], format: .xml, options: 0)
        expectThrows(try PrivilegedHelper.installHiDPI(vendorHex: "20a3", productHex: "107a", plistData: injectedPlist))
        // Reject mismatched DisplayVendorID / DisplayProductID
        let wrongVendorPlist = try PropertyListSerialization.data(
            fromPropertyList: [
                "DisplayProductName": "Test27G5",
                "DisplayVendorID": 0x9999,
                "DisplayProductID": 0x107a,
                "scale-resolutions": [validEntry],
            ], format: .xml, options: 0)
        expectThrows(try PrivilegedHelper.installHiDPI(vendorHex: "20a3", productHex: "107a", plistData: wrongVendorPlist))
        // Reject invalid scale-resolutions byte length (must be 8 or 16 bytes)
        let badScalePlist = try PropertyListSerialization.data(
            fromPropertyList: [
                "DisplayProductName": "Test27G5",
                "DisplayVendorID": 0x20a3,
                "DisplayProductID": 0x107a,
                "scale-resolutions": [Data(count: 12)],
            ], format: .xml, options: 0)
        expectThrows(try PrivilegedHelper.installHiDPI(vendorHex: "20a3", productHex: "107a", plistData: badScalePlist))

        PrivilegedHelper.requestDaemonStop()
        expectEqual(doneSem.wait(timeout: .now() + 3), .success)
    }
    func testPrivilegedHelperBootEnforcementReappliesPersistedNoSleep() throws {
        let (root, sockPath) = try makeHelperTempDir(prefix: "bs-boot")
        let cfgPath = root.appendingPathComponent("power.json").path

        var mockSleepDisabled = false // freshly booted macOS resets SleepDisabled to 0
        let stateLock = NSLock()
        PrivilegedHelper.socketPathOverride = sockPath
        PrivilegedHelper.configPathOverride = cfgPath
        PrivilegedHelper.pmsetQueryOverride = {
            stateLock.lock(); defer { stateLock.unlock() }
            return mockSleepDisabled
        }
        PrivilegedHelper.pmsetApplyOverride = { val in
            stateLock.lock(); mockSleepDisabled = val; stateLock.unlock()
            return .success(val)
        }
        defer {
            PrivilegedHelper.requestDaemonStop()
            PrivilegedHelper.socketPathOverride = nil
            PrivilegedHelper.configPathOverride = nil
            PrivilegedHelper.pmsetApplyOverride = nil
            PrivilegedHelper.pmsetQueryOverride = nil
            try? FileManager.default.removeItem(at: root)
        }

        // Seed persistent config = true BEFORE daemon boots
        try PrivilegedHelper.writePersistedConfig(PersistentPowerConfig(lidSleepDisabled: true, updatedAt: 1))

        let readySem = DispatchSemaphore(value: 0)
        let doneSem = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            try? PrivilegedHelper.runDaemon(enforceBootConfig: true, onReady: { readySem.signal() })
            doneSem.signal()
        }
        expectEqual(readySem.wait(timeout: .now() + 3), .success)

        // Wait up to 2s for boot enforcement async task to re-apply SleepDisabled = 1
        var restored = false
        for _ in 0..<40 {
            stateLock.lock(); restored = mockSleepDisabled; stateLock.unlock()
            if restored { break }
            Thread.sleep(forTimeInterval: 0.05)
        }
        expectTrue(restored)

        PrivilegedHelper.requestDaemonStop()
        expectEqual(doneSem.wait(timeout: .now() + 3), .success)
    }

    func testPrivilegedHelperActiveGuardRecoversExternalResetOnlyWhenPersistedTrue() throws {
        let (root, sock) = try makeHelperTempDir(prefix: "bs-guard")
        let cfg = root.appendingPathComponent("power.json").path

        let stateLock = NSLock()
        var mockSleepDisabled = false

        PrivilegedHelper.socketPathOverride = sock
        PrivilegedHelper.configPathOverride = cfg
        PrivilegedHelper.pmsetQueryOverride = {
            stateLock.lock(); defer { stateLock.unlock() }
            return mockSleepDisabled
        }
        PrivilegedHelper.pmsetApplyOverride = { desired in
            stateLock.lock(); mockSleepDisabled = desired; stateLock.unlock()
            return .success(desired)
        }
        defer {
            PrivilegedHelper.requestDaemonStop()
            PrivilegedHelper.socketPathOverride = nil
            PrivilegedHelper.configPathOverride = nil
            PrivilegedHelper.pmsetApplyOverride = nil
            PrivilegedHelper.pmsetQueryOverride = nil
            _ = Darwin.unlink(sock)
            try? FileManager.default.removeItem(at: root)
        }

        let readySem = DispatchSemaphore(value: 0)
        let doneSem = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            try? PrivilegedHelper.runDaemon(enforceBootConfig: false, guardInterval: 0.05, onReady: { readySem.signal() })
            doneSem.signal()
        }
        expectEqual(readySem.wait(timeout: .now() + 3), .success)

        // 1. Enable persisted lid-closed no-sleep via IPC
        try PrivilegedHelper.setLidSleepDisabled(true)
        let before = PrivilegedHelper.status()
        expectEqual(before.actualLidSleepDisabled, true)
        expectEqual(before.persistedLidSleepDisabled, true)
        expectEqual(before.reassertCount, 0)

        // 2. Simulate third-party tool (e.g. remote desktop power policy on battery) resetting SleepDisabled = 0
        stateLock.lock(); mockSleepDisabled = false; stateLock.unlock()

        // 3. Active guard must automatically detect and restore SleepDisabled = 1
        var recovered = false
        for _ in 0..<40 {
            stateLock.lock(); recovered = mockSleepDisabled; stateLock.unlock()
            if recovered { break }
            Thread.sleep(forTimeInterval: 0.05)
        }
        expectTrue(recovered)
        let afterGuard = PrivilegedHelper.status()
        expectTrue(afterGuard.reassertCount >= 1)
        expectTrue(afterGuard.lastReassertAt != nil)

        // 4. Turn off persisted lid-closed no-sleep -> counter resets and guard stays passive
        try PrivilegedHelper.setLidSleepDisabled(false)
        let disabledStatus = PrivilegedHelper.status()
        expectEqual(disabledStatus.persistedLidSleepDisabled, false)
        expectEqual(disabledStatus.actualLidSleepDisabled, false)
        expectEqual(disabledStatus.reassertCount, 0)

        Thread.sleep(forTimeInterval: 0.2)
        stateLock.lock()
        let stayedFalse = !mockSleepDisabled
        stateLock.unlock()
        expectTrue(stayedFalse)

        PrivilegedHelper.requestDaemonStop()
        expectEqual(doneSem.wait(timeout: .now() + 3), .success)
    }

    func testPrivilegedHelperKernelEventDrivenGuardZeroPolling() throws {
        let (root, sock) = try makeHelperTempDir(prefix: "bs-ev")
        let cfg = root.appendingPathComponent("power.json").path
        let notifyName = "com.betterscreen.test.\(UUID().uuidString.prefix(8))"

        let stateLock = NSLock()
        var mockSleepDisabled = false

        PrivilegedHelper.socketPathOverride = sock
        PrivilegedHelper.configPathOverride = cfg
        PrivilegedHelper.pmsetQueryOverride = {
            stateLock.lock(); defer { stateLock.unlock() }
            return mockSleepDisabled
        }
        PrivilegedHelper.pmsetApplyOverride = { desired in
            stateLock.lock(); mockSleepDisabled = desired; stateLock.unlock()
            return .success(desired)
        }
        defer {
            PrivilegedHelper.requestDaemonStop()
            PrivilegedHelper.socketPathOverride = nil
            PrivilegedHelper.configPathOverride = nil
            PrivilegedHelper.pmsetApplyOverride = nil
            PrivilegedHelper.pmsetQueryOverride = nil
            _ = Darwin.unlink(sock)
            try? FileManager.default.removeItem(at: root)
        }

        let readySem = DispatchSemaphore(value: 0)
        let doneSem = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            // guardInterval = 0 => true blocking poll(-1), 0 idle timer wakeups
            try? PrivilegedHelper.runDaemon(
                enforceBootConfig: false,
                guardInterval: 0,
                powerNotifyNames: [notifyName],
                onReady: { readySem.signal() }
            )
            doneSem.signal()
        }
        expectEqual(readySem.wait(timeout: .now() + 3), .success)

        try PrivilegedHelper.setLidSleepDisabled(true)
        expectEqual(PrivilegedHelper.status().reassertCount, 0)

        // Flip externally without posting a notification -> stays false because there is zero polling
        stateLock.lock(); mockSleepDisabled = false; stateLock.unlock()
        Thread.sleep(forTimeInterval: 0.12)
        stateLock.lock()
        let stillFalseBeforeEvent = !mockSleepDisabled
        stateLock.unlock()
        expectTrue(stillFalseBeforeEvent)

        // Now deliver a real Darwin kernel notification -> poll(-1) wakes instantaneously and restores true
        let postStatus = notifyName.withCString { notify_post($0) }
        expectEqual(postStatus, UInt32(NOTIFY_STATUS_OK))

        var recovered = false
        for _ in 0..<40 {
            stateLock.lock(); recovered = mockSleepDisabled; stateLock.unlock()
            if recovered { break }
            Thread.sleep(forTimeInterval: 0.025)
        }
        expectTrue(recovered)
        expectTrue(PrivilegedHelper.status().reassertCount >= 1)

        // Self-pipe must wake blocking poll(-1) immediately on stop request
        let stopStart = ProcessInfo.processInfo.systemUptime
        PrivilegedHelper.requestDaemonStop()
        expectEqual(doneSem.wait(timeout: .now() + 2), .success)
        expectTrue(ProcessInfo.processInfo.systemUptime - stopStart < 1.0)
    }

    func testPrivilegedHelperPasswordlessUninstallSyncCleanup() throws {
        let (root, sock) = try makeHelperTempDir(prefix: "bs-uninst")
        let cfg = root.appendingPathComponent("power.json").path

        let stateLock = NSLock()
        var mockSleepDisabled = false

        PrivilegedHelper.socketPathOverride = sock
        PrivilegedHelper.configPathOverride = cfg
        PrivilegedHelper.pmsetQueryOverride = {
            stateLock.lock(); defer { stateLock.unlock() }
            return mockSleepDisabled
        }
        PrivilegedHelper.pmsetApplyOverride = { desired in
            stateLock.lock(); mockSleepDisabled = desired; stateLock.unlock()
            return .success(desired)
        }
        defer {
            PrivilegedHelper.requestDaemonStop()
            PrivilegedHelper.socketPathOverride = nil
            PrivilegedHelper.configPathOverride = nil
            PrivilegedHelper.pmsetApplyOverride = nil
            PrivilegedHelper.pmsetQueryOverride = nil
            try? FileManager.default.removeItem(at: root)
        }

        let readySem = DispatchSemaphore(value: 0)
        let doneSem = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            try? PrivilegedHelper.runDaemon(
                enforceBootConfig: false,
                guardInterval: 0,
                powerNotifyNames: [],
                onReady: { readySem.signal() }
            )
            doneSem.signal()
        }
        expectEqual(readySem.wait(timeout: .now() + 3), .success)

        try PrivilegedHelper.setLidSleepDisabled(true)
        expectTrue(FileManager.default.fileExists(atPath: cfg))
        expectTrue(FileManager.default.fileExists(atPath: sock))

        // Passwordless uninstall IPC must respond ok, synchronously remove config & socket, and stop runDaemon cleanly
        try PrivilegedHelper.uninstall()
        expectEqual(doneSem.wait(timeout: .now() + 3), .success)
        expectFalse(FileManager.default.fileExists(atPath: cfg))
        expectFalse(FileManager.default.fileExists(atPath: sock))
    }

    func testPrivilegedHelperPollHupEofRecoveryNoSpin() throws {
        // Direct drainNonBlocking unit check: EAGAIN -> false, EOF -> true
        var directPipe: [Int32] = [-1, -1]
        expectEqual(Darwin.pipe(&directPipe), 0)
        let flags = Darwin.fcntl(directPipe[0], F_GETFL, 0)
        _ = Darwin.fcntl(directPipe[0], F_SETFL, flags | O_NONBLOCK)
        expectFalse(PrivilegedHelper.drainNonBlocking(directPipe[0]))
        Darwin.close(directPipe[1])
        expectTrue(PrivilegedHelper.drainNonBlocking(directPipe[0]))
        Darwin.close(directPipe[0])

        let (root, sock) = try makeHelperTempDir(prefix: "bs-hup")
        let cfg = root.appendingPathComponent("power.json").path

        var pipeFDs: [Int32] = [-1, -1]
        expectEqual(Darwin.pipe(&pipeFDs), 0)
        let readFD = pipeFDs[0]
        let writeFD = pipeFDs[1]
        var readFDClosed = false
        var writeFDClosed = false

        let hookLock = NSLock()
        var registerCalls = 0
        var canceledTokens: [Int32] = []
        let canceledSem = DispatchSemaphore(value: 0)

        PrivilegedHelper.socketPathOverride = sock
        PrivilegedHelper.configPathOverride = cfg
        PrivilegedHelper.pmsetQueryOverride = { true }
        PrivilegedHelper.pmsetApplyOverride = { .success($0) }
        PrivilegedHelper.notifyRegisterOverride = { _ in
            hookLock.lock(); defer { hookLock.unlock() }
            registerCalls += 1
            if registerCalls == 1 {
                return (token: 42, fd: readFD)
            }
            return nil
        }
        PrivilegedHelper.notifyCancelOverride = { token in
            hookLock.lock()
            canceledTokens.append(token)
            if token == 42 && !readFDClosed {
                readFDClosed = true
                Darwin.close(readFD)
            }
            hookLock.unlock()
            canceledSem.signal()
        }
        defer {
            PrivilegedHelper.requestDaemonStop()
            PrivilegedHelper.socketPathOverride = nil
            PrivilegedHelper.configPathOverride = nil
            PrivilegedHelper.pmsetApplyOverride = nil
            PrivilegedHelper.pmsetQueryOverride = nil
            PrivilegedHelper.notifyRegisterOverride = nil
            PrivilegedHelper.notifyCancelOverride = nil
            if !writeFDClosed { Darwin.close(writeFD) }
            if !readFDClosed { Darwin.close(readFD) }
            try? FileManager.default.removeItem(at: root)
        }

        let readySem = DispatchSemaphore(value: 0)
        let doneSem = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            try? PrivilegedHelper.runDaemon(
                enforceBootConfig: false,
                guardInterval: 0,
                powerNotifyNames: ["com.betterscreen.test.hup"],
                onReady: { readySem.signal() }
            )
            doneSem.signal()
        }
        expectEqual(readySem.wait(timeout: .now() + 3), .success)

        // Closing the write end produces genuine kernel POLLHUP/EOF on readFD
        writeFDClosed = true
        Darwin.close(writeFD)

        expectEqual(canceledSem.wait(timeout: .now() + 2), .success)
        hookLock.lock()
        let cancelled = canceledTokens
        hookLock.unlock()
        expectEqual(cancelled, [42])

        // Daemon must remain healthy (not spinning or dead) and stop cleanly
        expectTrue(PrivilegedHelper.ping(timeoutSeconds: 2)?.ok == true)
        PrivilegedHelper.requestDaemonStop()
        expectEqual(doneSem.wait(timeout: .now() + 3), .success)
    }

    func testHeadlessRecoveryFailedStaleAndOrphanedHandoff() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("BetterScreenP0Recovery-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        HeadlessMode.recoveryFolderOverride = root
        DisplayTrial.recoveryFolderOverride = root
        defer {
            HeadlessMode.recoveryFolderOverride = nil
            DisplayTrial.recoveryFolderOverride = nil
            try? FileManager.default.removeItem(at: root)
        }

        let beforePanel = panel()
        let now = Date().timeIntervalSince1970

        // 1. HeadlessMode recoveryFailed must remain recoverable so AutoController/hotkey retry exit instead of re-entering
        let failedRecoveryTicket = HeadlessTicket(
            token: "tok-recfail", boot: DisplayTrial.bootIdentity, state: "recoveryFailed",
            detail: "timeout", hostPID: nil, virtualDisplayID: 8, virtualIdentity: "VIRTUAL-UUID",
            spec: .defaultFallback, disabledPhysicals: [beforePanel], beforeRecords: [beforePanel],
            createdAt: now - 5, updatedAt: now - 5
        )
        try HeadlessMode.writeTicket(failedRecoveryTicket)
        expectFalse(HeadlessMode.isActive)
        expectTrue(HeadlessMode.hasRecoverableTicket)
        expectEqual(HeadlessMode.recoveryBuiltinRecord?.identity, beforePanel.identity)
        expectTrue(HeadlessMode.shouldKeepHostAlive(state: "starting"))
        expectTrue(HeadlessMode.shouldKeepHostAlive(state: "active"))
        expectTrue(HeadlessMode.shouldKeepHostAlive(state: "recoveryFailed"))
        expectFalse(HeadlessMode.shouldKeepHostAlive(state: "exiting"))
        expectFalse(HeadlessMode.shouldKeepHostAlive(state: "stopped"))
        expectFalse(HeadlessMode.shouldKeepHostAlive(state: "failed"))
        expectTrue(HeadlessMode.shouldAttemptHostRecoveryOnSignal(state: "active"))
        expectTrue(HeadlessMode.shouldAttemptHostRecoveryOnSignal(state: "recoveryFailed"))
        expectFalse(HeadlessMode.shouldAttemptHostRecoveryOnSignal(state: "exiting"))

        // 2. Stale "starting" / "exiting" detection (dead host > 15s, or any state > 30s)
        let freshStarting = HeadlessTicket(
            token: "tok-start-fresh", boot: DisplayTrial.bootIdentity, state: "starting",
            detail: "booting", hostPID: nil, virtualDisplayID: nil, virtualIdentity: nil,
            spec: .defaultFallback, disabledPhysicals: [beforePanel], beforeRecords: [beforePanel],
            createdAt: now - 3, updatedAt: now - 3
        )
        expectFalse(HeadlessMode.isTicketStaleStartingOrExiting(freshStarting, hostAlive: false, now: now))

        let staleStarting = HeadlessTicket(
            token: "tok-start-stale", boot: DisplayTrial.bootIdentity, state: "starting",
            detail: "crashed", hostPID: nil, virtualDisplayID: nil, virtualIdentity: nil,
            spec: .defaultFallback, disabledPhysicals: [beforePanel], beforeRecords: [beforePanel],
            createdAt: now - 20, updatedAt: now - 20
        )
        try HeadlessMode.writeTicket(staleStarting)
        expectTrue(HeadlessMode.hasRecoverableTicket)
        expectTrue(HeadlessMode.isTicketStaleStartingOrExiting(staleStarting, hostAlive: false, now: now))
        expectTrue(HeadlessMode.isStaleStartingOrExiting)

        let staleExiting = HeadlessTicket(
            token: "tok-exit-stale", boot: DisplayTrial.bootIdentity, state: "exiting",
            detail: "hung", hostPID: nil, virtualDisplayID: 8, virtualIdentity: "VIRTUAL-UUID",
            spec: .defaultFallback, disabledPhysicals: [beforePanel], beforeRecords: [beforePanel],
            createdAt: now - 35, updatedAt: now - 35
        )
        expectTrue(HeadlessMode.isTicketStaleStartingOrExiting(staleExiting, hostAlive: true, now: now))

        // 3. Orphaned DisplayTrial "handedOff" ticket recovery when HeadlessMode fails
        let handedOffTrial = DisplayTrial.Ticket(
            token: "trial-ho", boot: DisplayTrial.bootIdentity, before: [beforePanel, external],
            builtin: beforePanel.identity, external: external.identity, deadline: 0,
            changed: true, state: "handedOff", detail: "handoff", automatic: true
        )
        expectFalse(DisplayTrial.isRecoverableTicket(handedOffTrial, boot: DisplayTrial.bootIdentity, headlessRecoverable: true, records: { [external] }))
        expectTrue(DisplayTrial.isRecoverableTicket(handedOffTrial, boot: DisplayTrial.bootIdentity, headlessRecoverable: false, records: { [external] }))
        expectFalse(DisplayTrial.isRecoverableTicket(handedOffTrial, boot: DisplayTrial.bootIdentity, headlessRecoverable: false, records: { [beforePanel, external] }))

        try JSONEncoder().encode(handedOffTrial).write(to: root.appendingPathComponent("trial.json"), options: .atomic)
        let failedHeadless = HeadlessTicket(
            token: "tok-fail", boot: DisplayTrial.bootIdentity, state: "failed",
            detail: "vd timeout", hostPID: nil, virtualDisplayID: nil, virtualIdentity: nil,
            spec: .defaultFallback, disabledPhysicals: [], beforeRecords: [beforePanel, external],
            createdAt: now, updatedAt: now
        )
        try HeadlessMode.writeTicket(failedHeadless)
        expectFalse(HeadlessMode.hasRecoverableTicket)
        expectTrue(DisplayTrial.isOrphanedHandoff)
    }

    func testPrivilegedHelperLogCappingAndGuardRateLimiting() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("BetterScreenLogRate-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        // 1. In-place log capping preserves inode while truncating oversized log to <= keepBytes
        let logFile = root.appendingPathComponent("helper.log").path
        let line = "2026-11-28 BetterScreenHelper sample log line\n"
        let bigText = String(repeating: line, count: 4000) + "TAIL-SENTINEL\n"
        try Data(bigText.utf8).write(to: URL(fileURLWithPath: logFile))
        var beforeStat = stat()
        expectEqual(Darwin.lstat(logFile, &beforeStat), 0)
        expectTrue(beforeStat.st_size > 100_000)

        PrivilegedHelper.capLogFileIfNeeded(at: logFile, maxBytes: 100_000, keepBytes: 4_096)
        var afterStat = stat()
        expectEqual(Darwin.lstat(logFile, &afterStat), 0)
        expectEqual(afterStat.st_ino, beforeStat.st_ino)
        expectTrue(afterStat.st_size <= 4_096 && afterStat.st_size > 0)
        let cappedText = try String(contentsOfFile: logFile, encoding: .utf8)
        expectTrue(cappedText.hasSuffix("TAIL-SENTINEL\n"))

        // 2. Guard rate limiting caps pmset reassertions at guardMaxReassertsPerWindow per 60s window
        let cfg = root.appendingPathComponent("power.json").path
        var applyCount = 0
        PrivilegedHelper.configPathOverride = cfg
        PrivilegedHelper.pmsetQueryOverride = { false }
        PrivilegedHelper.pmsetApplyOverride = { desired in
            applyCount += 1
            return .success(desired)
        }
        defer {
            PrivilegedHelper.configPathOverride = nil
            PrivilegedHelper.pmsetQueryOverride = nil
            PrivilegedHelper.pmsetApplyOverride = nil
        }
        // Reset guard counters cleanly via processRequest("set_lid_sleep_disabled", false -> true)
        _ = PrivilegedHelper.processRequest(HelperRequest(action: "set_lid_sleep_disabled", disabled: false))
        _ = PrivilegedHelper.processRequest(HelperRequest(action: "set_lid_sleep_disabled", disabled: true))
        applyCount = 0

        for _ in 0..<10 {
            PrivilegedHelper.guardPersistedLidSleepIfNeeded(bypassCoalesce: true)
        }
        expectEqual(applyCount, PrivilegedHelper.guardMaxReassertsPerWindow)
    }

    func testLegacyRecoveryAndHeadlessUpgradeMigration() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("BetterScreenLegacyUpgrade-" + UUID().uuidString)
        let newDir = root.appendingPathComponent("new-app/Recovery")
        let legacyBase = root.appendingPathComponent("legacy-app")
        let legacyDir = legacyBase.appendingPathComponent("Recovery")
        try FileManager.default.createDirectory(at: newDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: legacyDir, withIntermediateDirectories: true)

        let newSuite = "BetterScreen-MigNew-" + UUID().uuidString
        let legacySuite = "BetterScreen-MigOld-" + UUID().uuidString
        let newDefaults = UserDefaults(suiteName: newSuite)!
        let legacyDefaults = UserDefaults(suiteName: legacySuite)!

        Store.defaultsOverride = newDefaults
        Store.legacyDefaultsOverride = legacyDefaults
        DisplayTrial.recoveryFolderOverride = newDir
        DisplayTrial.legacyRecoveryFolderOverride = legacyDir
        HeadlessMode.recoveryFolderOverride = newDir
        HeadlessMode.legacyRecoveryFolderOverride = legacyDir
        defer {
            Store.defaultsOverride = nil
            Store.legacyDefaultsOverride = nil
            DisplayTrial.recoveryFolderOverride = nil
            DisplayTrial.legacyRecoveryFolderOverride = nil
            HeadlessMode.recoveryFolderOverride = nil
            HeadlessMode.legacyRecoveryFolderOverride = nil
            newDefaults.removePersistentDomain(forName: newSuite)
            legacyDefaults.removePersistentDomain(forName: legacySuite)
            try? FileManager.default.removeItem(at: root)
        }

        // 1. Legacy 0xDF01 virtual display remains recognized as managed during live upgrade
        expectTrue(VirtualDisplay.isManaged(vendor: 0xDF01, model: VirtualDisplay.productID))

        // 2. Migrate legacy disabledBuiltinID + active monitoring trial.json atomically and remove legacy file
        legacyDefaults.set(NSNumber(value: UInt32(77)), forKey: DisplayManager.legacyIDKey)
        let beforePanel = DisplayRecord(identity: "00000000-0000-4000-8000-000000000077", id: 77, builtin: true,
            active: true, online: true, asleep: false, main: true, mirror: 0, x: 0, y: 0,
            width: 1512, height: 982, pixelWidth: 3024, pixelHeight: 1964, hz: 120,
            synthetic: false, vendor: 0x610, model: 0xa05c, serial: 12345, hasUUID: true)
        let legacyTrial = DisplayTrial.Ticket(
            token: "legacy-tok", boot: DisplayTrial.bootIdentity, before: [beforePanel, external],
            builtin: beforePanel.identity, external: external.identity, deadline: 0,
            changed: true, state: "monitoring", detail: "legacy", automatic: true
        )
        let legacyTrialURL = legacyDir.appendingPathComponent("trial.json")
        try JSONEncoder().encode(legacyTrial).write(to: legacyTrialURL, options: .atomic)

        DisplayTrial.migrateLegacyIfNeeded()
        expectEqual(DisplayManager.builtinID, UInt32(77))
        expectTrue(DisplayTrial.hasManagedTicket)
        expectTrue(DisplayTrial.hasRecoverableTicket)
        expectFalse(DisplayTrial.guardianAlive) // forces BetterScreen to recover & re-arm under BetterScreenRecovery
        expectEqual(DisplayTrial.recoveryBuiltinRecord?.identity, beforePanel.identity)
        expectFalse(FileManager.default.fileExists(atPath: legacyTrialURL.path))

        // 3. Reject symlinked legacy trial.json & corrupt JSON
        try? FileManager.default.removeItem(at: newDir.appendingPathComponent("trial.json"))
        let outsideFile = root.appendingPathComponent("secret.json")
        try JSONEncoder().encode(legacyTrial).write(to: outsideFile, options: .atomic)
        try FileManager.default.createSymbolicLink(at: legacyTrialURL, withDestinationURL: outsideFile)
        DisplayTrial.migrateLegacyIfNeeded()
        expectFalse(DisplayTrial.hasManagedTicket)
        expectTrue(FileManager.default.fileExists(atPath: outsideFile.path))
        _ = Darwin.unlink(legacyTrialURL.path)

        try Data("{not valid json".utf8).write(to: legacyTrialURL, options: .atomic)
        DisplayTrial.migrateLegacyIfNeeded()
        expectFalse(DisplayTrial.hasManagedTicket)
        _ = Darwin.unlink(legacyTrialURL.path)

        // 4. Migrate legacy headless.json (absorbing hostPID from .ready) and reject symlinked headless.json
        let legacyHeadless = HeadlessTicket(
            token: "hl-legacy", boot: DisplayTrial.bootIdentity, state: "active",
            detail: "legacy-hl", hostPID: nil, virtualDisplayID: 9, virtualIdentity: "LEGACY-VD",
            spec: .defaultFallback, disabledPhysicals: [beforePanel], beforeRecords: [beforePanel]
        )
        let legacyHeadlessURL = legacyDir.appendingPathComponent("headless.json")
        let legacyReadyURL = legacyDir.appendingPathComponent("headless-hl-legacy.ready")
        try JSONEncoder().encode(legacyHeadless).write(to: legacyHeadlessURL, options: .atomic)
        try Data("999999".utf8).write(to: legacyReadyURL, options: .atomic)

        HeadlessMode.migrateLegacyIfNeeded()
        expectTrue(HeadlessMode.hasRecoverableTicket)
        expectEqual(HeadlessMode.currentBootTicket?.hostPID, Int32(999999))
        expectEqual(HeadlessMode.recoveryBuiltinRecord?.identity, beforePanel.identity)
        expectFalse(FileManager.default.fileExists(atPath: legacyHeadlessURL.path))
        expectFalse(FileManager.default.fileExists(atPath: legacyReadyURL.path))

        try? FileManager.default.removeItem(at: newDir.appendingPathComponent("headless.json"))
        try FileManager.default.createSymbolicLink(at: legacyHeadlessURL, withDestinationURL: outsideFile)
        HeadlessMode.migrateLegacyIfNeeded()
        expectFalse(HeadlessMode.hasRecoverableTicket)
    }

    func testPrivilegedHelperLegacyPowerMigrationSecurity() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("BetterScreenPowerMig-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let seedFalseB64 = try JSONEncoder().encode(PersistentPowerConfig(lidSleepDisabled: false, updatedAt: 1)).base64EncodedString()

        func runMigrationCase(_ name: String, overwrite: Bool = false, setup: (URL, URL) throws -> Void) throws -> (cfgDir: URL, cfgPath: URL, legacyDir: URL, legacyPath: URL) {
            let sub = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
            let cfgDir = sub.appendingPathComponent("BetterScreen")
            let cfgPath = cfgDir.appendingPathComponent("power.json")
            let legacyDir = sub.appendingPathComponent("LegacyDir")
            let legacyPath = legacyDir.appendingPathComponent("power.json")
            try setup(cfgDir, legacyDir)
            let sh = "set -e; umask 022; " + PrivilegedHelper.buildConfigMigrationShell(
                configDir: cfgDir.path,
                configPath: cfgPath.path,
                legacyDir: legacyDir.path,
                legacyPath: legacyPath.path,
                configB64: seedFalseB64,
                overwriteConfig: overwrite,
                setOwnership: false
            )
            let res = Proc.run("/bin/bash", ["-c", sh])
            expectEqual(res.status, 0)
            return (cfgDir, cfgPath, legacyDir, legacyPath)
        }

        // 1. Valid legacy power.json (lidSleepDisabled: true) migrates cleanly & removes legacy file/dir
        let c1 = try runMigrationCase("valid") { _, legacyDir in
            try FileManager.default.createDirectory(at: legacyDir, withIntermediateDirectories: true)
            try Data("{\"lidSleepDisabled\":true,\"updatedAt\":42}".utf8).write(to: legacyDir.appendingPathComponent("power.json"))
        }
        let d1 = try JSONDecoder().decode(PersistentPowerConfig.self, from: Data(contentsOf: c1.cfgPath))
        expectEqual(d1.lidSleepDisabled, true)
        expectFalse(FileManager.default.fileExists(atPath: c1.legacyPath.path))

        // 2. Malformed legacy power.json falls back cleanly to seedConfig (false) & removes corrupt legacy file
        let c2 = try runMigrationCase("malformed") { _, legacyDir in
            try FileManager.default.createDirectory(at: legacyDir, withIntermediateDirectories: true)
            try Data("{not valid json".utf8).write(to: legacyDir.appendingPathComponent("power.json"))
        }
        let d2 = try JSONDecoder().decode(PersistentPowerConfig.self, from: Data(contentsOf: c2.cfgPath))
        expectEqual(d2.lidSleepDisabled, false)
        expectFalse(FileManager.default.fileExists(atPath: c2.legacyPath.path))

        // 3. Wrong-type lidSleepDisabled ("true" string) rejected by plutil -> falls back to seedConfig (false)
        let c3 = try runMigrationCase("wrong-type") { _, legacyDir in
            try FileManager.default.createDirectory(at: legacyDir, withIntermediateDirectories: true)
            try Data("{\"lidSleepDisabled\":\"true\"}".utf8).write(to: legacyDir.appendingPathComponent("power.json"))
        }
        let d3 = try JSONDecoder().decode(PersistentPowerConfig.self, from: Data(contentsOf: c3.cfgPath))
        expectEqual(d3.lidSleepDisabled, false)
        expectFalse(FileManager.default.fileExists(atPath: c3.legacyPath.path))

        // 4. Symlinked legacy power.json is unlinked without copying its target -> falls back to seedConfig (false)
        let secretTarget = root.appendingPathComponent("secret-true.json")
        try Data("{\"lidSleepDisabled\":true}".utf8).write(to: secretTarget)
        let c4 = try runMigrationCase("symlink-legacy-file") { _, legacyDir in
            try FileManager.default.createDirectory(at: legacyDir, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(at: legacyDir.appendingPathComponent("power.json"), withDestinationURL: secretTarget)
        }
        let d4 = try JSONDecoder().decode(PersistentPowerConfig.self, from: Data(contentsOf: c4.cfgPath))
        expectEqual(d4.lidSleepDisabled, false)
        expectTrue(FileManager.default.fileExists(atPath: secretTarget.path))

        // 5. Symlinked legacy directory is never traversed or deleted -> falls back to seedConfig (false)
        let decoyDir = root.appendingPathComponent("decoy-dir")
        try FileManager.default.createDirectory(at: decoyDir, withIntermediateDirectories: true)
        let decoyPower = decoyDir.appendingPathComponent("power.json")
        try Data("{\"lidSleepDisabled\":true}".utf8).write(to: decoyPower)
        let c5 = try runMigrationCase("symlink-legacy-dir") { _, legacyDir in
            try FileManager.default.createSymbolicLink(at: legacyDir, withDestinationURL: decoyDir)
        }
        let d5 = try JSONDecoder().decode(PersistentPowerConfig.self, from: Data(contentsOf: c5.cfgPath))
        expectEqual(d5.lidSleepDisabled, false)
        expectTrue(FileManager.default.fileExists(atPath: decoyPower.path))

        // 6. Symlinked destination dir & destination power.json are replaced safely without modifying targets
        let victimDir = root.appendingPathComponent("victim-dir")
        try FileManager.default.createDirectory(at: victimDir, withIntermediateDirectories: true)
        let c6 = try runMigrationCase("symlink-dest-dir") { cfgDir, _ in
            try FileManager.default.createSymbolicLink(at: cfgDir, withDestinationURL: victimDir)
        }
        var dirSt = stat()
        expectEqual(Darwin.lstat(c6.cfgDir.path, &dirSt), 0)
        expectEqual(dirSt.st_mode & S_IFMT, S_IFDIR)
        expectFalse(FileManager.default.fileExists(atPath: victimDir.appendingPathComponent("power.json").path))

        let victimFile = root.appendingPathComponent("victim-file.json")
        try Data("{\"lidSleepDisabled\":true}".utf8).write(to: victimFile)
        let c7 = try runMigrationCase("symlink-dest-file") { cfgDir, _ in
            try FileManager.default.createDirectory(at: cfgDir, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(at: cfgDir.appendingPathComponent("power.json"), withDestinationURL: victimFile)
        }
        var fileSt = stat()
        expectEqual(Darwin.lstat(c7.cfgPath.path, &fileSt), 0)
        expectEqual(fileSt.st_mode & S_IFMT, S_IFREG)
        let d7 = try JSONDecoder().decode(PersistentPowerConfig.self, from: Data(contentsOf: c7.cfgPath))
        expectEqual(d7.lidSleepDisabled, false)
        let victimData = try JSONDecoder().decode(PersistentPowerConfig.self, from: Data(contentsOf: victimFile))
        expectEqual(victimData.lidSleepDisabled, true)
    }

    func testUpdateManagerSemVerParsingAndComparison() throws {
        let v091 = SemanticVersion("0.9.1")
        let v0100 = SemanticVersion("v0.10.0")
        let v0100Upper = SemanticVersion("V0.10.0")
        let v100 = SemanticVersion("1.0.0")
        expectEqual(v091, SemanticVersion(major: 0, minor: 9, patch: 1))
        expectEqual(v0100, SemanticVersion(major: 0, minor: 10, patch: 0))
        expectEqual(v0100Upper, v0100)
        expectEqual(v0100?.description, "0.10.0")
        expectTrue(v091! < v0100!)
        expectTrue(v0100! < v100!)
        expectFalse(v0100! < v091!)

        let encoded = try JSONEncoder().encode(v0100!)
        let decoded = try JSONDecoder().decode(SemanticVersion.self, from: encoded)
        expectEqual(decoded, v0100!)

        for malformed in ["", " ", "v", "0.10", "0.10.0.1", "vv0.10.0", "0.10.0-beta.1", "0.10.0+1", "0.-1.0", "0.+1.0", "01.2.3", "abc", "0.10.a"] {
            expectTrue(SemanticVersion(malformed) == nil)
        }
    }

    func testUpdateManagerStrictHTTPSAllowlist() {
        for allowed in [
            "https://api.github.com/repos/sherves/BetterScreen/releases/latest",
            "https://API.GITHUB.COM:443/repos/sherves/BetterScreen/releases/latest",
            "https://github.com/sherves/BetterScreen/releases/download/v0.10.0/BetterScreen-0.10.0-macOS-arm64.zip",
            "https://objects.githubusercontent.com/github-production-release-asset/12345",
            "https://release-assets.githubusercontent.com/github-production-release-asset/67890",
        ] {
            expectTrue(UpdateManager.isAllowedDownloadURL(URL(string: allowed)!))
        }
        for rejected in [
            "http://api.github.com/repos/sherves/BetterScreen/releases/latest",
            "http://github.com/sherves/BetterScreen/releases/latest",
            "https://evil.example/BetterScreen.zip",
            "https://github.com.evil.com/BetterScreen.zip",
            "https://notgithub.com/BetterScreen.zip",
            "https://raw.githubusercontent.com/sherves/BetterScreen/main/scripts/install.sh",
            "https://gist.github.com/sherves/123",
            "https://api.github.com:8443/repos/sherves/BetterScreen/releases/latest",
            "https://user@github.com/sherves/BetterScreen/releases",
            "file:///tmp/BetterScreen.zip",
        ] {
            expectFalse(UpdateManager.isAllowedDownloadURL(URL(string: rejected)!))
        }
    }

    func testUpdateManagerParseReleaseFilteringAndSecurity() throws {
        let validJSON = """
        {
          "tag_name": "v0.10.0",
          "name": "",
          "body": "  Notes here  ",
          "html_url": "https://github.com/sherves/BetterScreen/releases/tag/v0.10.0",
          "draft": false,
          "prerelease": false,
          "assets": [
            {"name": "BetterScreen-extra-macOS-arm64.zip", "browser_download_url": "https://github.com/sherves/BetterScreen/releases/download/v0.10.0/BetterScreen-extra-macOS-arm64.zip"},
            {"name": "BetterScreen-0.10.0-macOS-arm64.zip", "browser_download_url": "https://github.com/sherves/BetterScreen/releases/download/v0.10.0/BetterScreen-0.10.0-macOS-arm64.zip"},
            {"name": "BetterScreen-0.10.0-macOS-x86_64.zip", "browser_download_url": "https://objects.githubusercontent.com/assets/BetterScreen-0.10.0-macOS-x86_64.zip"},
            {"name": "SHA256SUMS.txt", "browser_download_url": "https://github.com/sherves/BetterScreen/releases/download/v0.10.0/SHA256SUMS.txt"}
          ]
        }
        """.data(using: .utf8)!

        let armRel = try UpdateManager.parseRelease(from: validJSON, arch: "arm64")
        expectEqual(armRel?.version, SemanticVersion(major: 0, minor: 10, patch: 0))
        expectEqual(armRel?.title, "v0.10.0")
        expectEqual(armRel?.notes, "Notes here")
        expectEqual(armRel?.assetName, "BetterScreen-0.10.0-macOS-arm64.zip")
        expectTrue(armRel?.checksumsURL != nil)

        let intelRel = try UpdateManager.parseRelease(from: validJSON, arch: "x86_64")
        expectEqual(intelRel?.assetName, "BetterScreen-0.10.0-macOS-x86_64.zip")

        let missingArchRel = try UpdateManager.parseRelease(from: validJSON, arch: "riscv64")
        expectTrue(missingArchRel == nil)

        let draftJSON = """
        {"tag_name":"v0.10.0","html_url":"https://github.com/sherves/BetterScreen/releases/tag/v0.10.0","draft":true,"prerelease":false,"assets":[]}
        """.data(using: .utf8)!
        expectTrue(try UpdateManager.parseRelease(from: draftJSON, arch: "arm64") == nil)

        let prereleaseJSON = """
        {"tag_name":"v0.10.0","html_url":"https://github.com/sherves/BetterScreen/releases/tag/v0.10.0","draft":false,"prerelease":true,"assets":[]}
        """.data(using: .utf8)!
        expectTrue(try UpdateManager.parseRelease(from: prereleaseJSON, arch: "arm64") == nil)

        let evilHTMLJSON = """
        {"tag_name":"v0.10.0","html_url":"https://evil.example/tag/v0.10.0","draft":false,"prerelease":false,"assets":[{"name":"BetterScreen-0.10.0-macOS-arm64.zip","browser_download_url":"https://github.com/sherves/BetterScreen/releases/download/v0.10.0/BetterScreen-0.10.0-macOS-arm64.zip"}]}
        """.data(using: .utf8)!
        expectThrows(try UpdateManager.parseRelease(from: evilHTMLJSON, arch: "arm64"))

        let evilAssetJSON = """
        {"tag_name":"v0.10.0","html_url":"https://github.com/sherves/BetterScreen/releases/tag/v0.10.0","draft":false,"prerelease":false,"assets":[{"name":"BetterScreen-0.10.0-macOS-arm64.zip","browser_download_url":"https://evil.example/BetterScreen.zip"}]}
        """.data(using: .utf8)!
        expectThrows(try UpdateManager.parseRelease(from: evilAssetJSON, arch: "arm64"))

        let evilSumJSON = """
        {"tag_name":"v0.10.0","html_url":"https://github.com/sherves/BetterScreen/releases/tag/v0.10.0","draft":false,"prerelease":false,"assets":[{"name":"BetterScreen-0.10.0-macOS-arm64.zip","browser_download_url":"https://github.com/sherves/BetterScreen/releases/download/v0.10.0/BetterScreen-0.10.0-macOS-arm64.zip"},{"name":"SHA256SUMS.txt","browser_download_url":"http://github.com/sherves/BetterScreen/releases/download/v0.10.0/SHA256SUMS.txt"}]}
        """.data(using: .utf8)!
        expectThrows(try UpdateManager.parseRelease(from: evilSumJSON, arch: "arm64"))

        expectThrows(try UpdateManager.parseRelease(from: Data("not-json".utf8), arch: "arm64"))
        let badTagJSON = """
        {"tag_name":"v0.10.0-rc1","html_url":"https://github.com/sherves/BetterScreen/releases/tag/v0.10.0-rc1","draft":false,"prerelease":false,"assets":[]}
        """.data(using: .utf8)!
        expectThrows(try UpdateManager.parseRelease(from: badTagJSON, arch: "arm64"))

        // Reject path-traversal / non-BetterScreen zip asset names
        let traversalAssetJSON = """
        {"tag_name":"v0.10.0","html_url":"https://github.com/sherves/BetterScreen/releases/tag/v0.10.0","draft":false,"prerelease":false,"assets":[
          {"name":"../BetterScreen-0.10.0-macOS-arm64.zip","browser_download_url":"https://github.com/sherves/BetterScreen/releases/download/v0.10.0/a.zip"},
          {"name":"evil-macOS-arm64.zip","browser_download_url":"https://github.com/sherves/BetterScreen/releases/download/v0.10.0/b.zip"}
        ]}
        """.data(using: .utf8)!
        expectTrue(try UpdateManager.parseRelease(from: traversalAssetJSON, arch: "arm64") == nil)
        expectFalse(UpdateManager.isValidReleaseAssetName("../BetterScreen-0.10.0-macOS-arm64.zip", arch: "arm64"))
        expectFalse(UpdateManager.isValidReleaseAssetName("BetterScreen 0.10.0-macOS-arm64.zip", arch: "arm64"))
        expectTrue(UpdateManager.isValidReleaseAssetName("BetterScreen-0.10.0-macOS-arm64.zip", arch: "arm64"))
    }

    func testUpdateManagerChecksumParsingAndStreamingSHA256() throws {
        let h1 = String(repeating: "a", count: 64)
        let h2 = String(repeating: "B", count: 64)
        let h3 = String(repeating: "c", count: 64)
        let checksums = """
        # SHA-256 sums
        \(h1)  BetterScreen-0.10.0-macOS-arm64.zip
        \(h2) *BetterScreen-0.10.0-macOS-x86_64.zip
        \(h3)  subdir/BetterScreen-0.10.0-macOS-arm64.zip
        """
        expectEqual(UpdateManager.parseExpectedSHA256(for: "BetterScreen-0.10.0-macOS-arm64.zip", from: checksums), h1)
        expectEqual(UpdateManager.parseExpectedSHA256(for: "BetterScreen-0.10.0-macOS-x86_64.zip", from: checksums), h2.lowercased())
        expectTrue(UpdateManager.parseExpectedSHA256(for: "missing.zip", from: checksums) == nil)
        expectTrue(UpdateManager.parseExpectedSHA256(for: "BetterScreen-0.10.0-macOS-arm64.zip", from: "deadbeef  BetterScreen-0.10.0-macOS-arm64.zip") == nil)
        expectTrue(UpdateManager.parseExpectedSHA256(for: "BetterScreen-0.10.0-macOS-arm64.zip", from: "\(String(repeating: "z", count: 64))  BetterScreen-0.10.0-macOS-arm64.zip") == nil)

        let conflicting = """
        \(h1)  BetterScreen-0.10.0-macOS-arm64.zip
        \(h3)  BetterScreen-0.10.0-macOS-arm64.zip
        """
        expectTrue(UpdateManager.parseExpectedSHA256(for: "BetterScreen-0.10.0-macOS-arm64.zip", from: conflicting) == nil)

        // Multi-chunk streaming SHA-256 (> 512 KB to exercise multiple 256 KB read chunks)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("BetterScreen-sha256-\(UUID().uuidString).bin")
        defer { try? FileManager.default.removeItem(at: tmp) }
        var payload = Data(repeating: 0x5A, count: 600_000)
        payload.append(contentsOf: "BetterScreen-0.10.0".utf8)
        try payload.write(to: tmp, options: .atomic)
        let expectedDigest = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        let streamedDigest = try UpdateManager.sha256Hex(ofFileAt: tmp)
        expectEqual(streamedDigest, expectedDigest)
    }

    func testUpdateManagerMachOArchAndSwapScriptSafety() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("BetterScreen-UpdaterSec-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let selfExec = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        let selfArchs = try UpdateManager.machOArchitectures(at: selfExec)
        expectTrue(selfArchs.contains(UpdateManager.hostArch))

        let universalArchs = try UpdateManager.machOArchitectures(at: URL(fileURLWithPath: "/usr/bin/codesign"))
        expectTrue(universalArchs.contains("arm64") && universalArchs.contains("x86_64"))

        // Reject non-Mach-O, truncated <32B thin Mach-O, non-MH_EXECUTE thin Mach-O, and out-of-bounds Fat slice
        let nonMachO = root.appendingPathComponent("nonmacho.txt")
        try Data("not a mach-o binary at all — padding over 32 bytes".utf8).write(to: nonMachO, options: .atomic)
        expectThrows(try UpdateManager.machOArchitectures(at: nonMachO))

        let truncatedThin = root.appendingPathComponent("trunc-thin.bin")
        try Data([0xcf, 0xfa, 0xed, 0xfe, 0x0c, 0x00, 0x00, 0x01]).write(to: truncatedThin, options: .atomic)
        expectThrows(try UpdateManager.machOArchitectures(at: truncatedThin))

        var dylibHeader = [UInt8](repeating: 0, count: 64)
        dylibHeader[0] = 0xcf; dylibHeader[1] = 0xfa; dylibHeader[2] = 0xed; dylibHeader[3] = 0xfe // MH_MAGIC_64
        dylibHeader[4] = 0x0c; dylibHeader[5] = 0x00; dylibHeader[6] = 0x00; dylibHeader[7] = 0x01 // CPU_TYPE_ARM64
        dylibHeader[12] = 0x06 // MH_DYLIB (not MH_EXECUTE = 2)
        let dylibURL = root.appendingPathComponent("fake-dylib.bin")
        try Data(dylibHeader).write(to: dylibURL, options: .atomic)
        expectThrows(try UpdateManager.machOArchitectures(at: dylibURL))

        var badFat = [UInt8](repeating: 0, count: 64)
        badFat[0] = 0xca; badFat[1] = 0xfe; badFat[2] = 0xba; badFat[3] = 0xbe // FAT_MAGIC
        badFat[7] = 1 // nfat_arch = 1
        badFat[8] = 0x01; badFat[9] = 0x00; badFat[10] = 0x00; badFat[11] = 0x0c // CPU_TYPE_ARM64
        badFat[16] = 0x00; badFat[17] = 0x00; badFat[18] = 0x10; badFat[19] = 0x00 // offset = 4096 (out of bounds!)
        badFat[20] = 0x00; badFat[21] = 0x00; badFat[22] = 0x00; badFat[23] = 0x40 // size = 64
        let badFatURL = root.appendingPathComponent("oob-fat.bin")
        try Data(badFat).write(to: badFatURL, options: .atomic)
        expectThrows(try UpdateManager.machOArchitectures(at: badFatURL))

        // Symlink rejection inside extracted stage + atomic swap & symlink target rejection
        let symDir = root.appendingPathComponent("sym-stage")
        try FileManager.default.createDirectory(at: symDir, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: symDir.appendingPathComponent("escape"), withDestinationURL: URL(fileURLWithPath: "/etc"))
        expectThrows(try UpdateManager.verifyNoSymlinksOrSpecialFiles(under: symDir))

        let cleanStage = root.appendingPathComponent("Clean.app")
        try FileManager.default.createDirectory(at: cleanStage, withIntermediateDirectories: true)
        try Data("new".utf8).write(to: cleanStage.appendingPathComponent("marker.txt"))
        try UpdateManager.verifyNoSymlinksOrSpecialFiles(under: cleanStage)

        let symlinkTarget = root.appendingPathComponent("LinkTarget.app")
        try FileManager.default.createSymbolicLink(at: symlinkTarget, withDestinationURL: URL(fileURLWithPath: "/tmp/nonexistent-dangling-target"))
        expectFalse(UpdateManager.isWritableByCurrentUser(targetApp: symlinkTarget))
        expectThrows(try UpdateManager.atomicSwapAppSynchronously(stagedApp: cleanStage, targetApp: symlinkTarget))

        let realTarget = root.appendingPathComponent("RealTarget.app")
        try FileManager.default.createDirectory(at: realTarget, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: realTarget.appendingPathComponent("marker.txt"))
        expectTrue(UpdateManager.isWritableByCurrentUser(targetApp: realTarget))
        try UpdateManager.atomicSwapAppSynchronously(stagedApp: cleanStage, targetApp: realTarget)
        expectEqual(try String(contentsOf: realTarget.appendingPathComponent("marker.txt"), encoding: .utf8), "new")

        // Privileged root swap script syntax + TOCTOU & symlink hardening assertions
        let script = UpdateManager.privilegedSwapScript
        expectTrue(script.contains("set -eu"))
        expectTrue(script.contains("umask 022"))
        expectTrue(script.contains("ZIP_SRC=\"$1\""))
        expectTrue(script.contains("EXPECTED_SHA=\"$2\""))
        expectTrue(script.contains("TARGET_APP=\"$3\""))
        expectTrue(script.contains("TARGET_UID=\"$6\""))
        expectTrue(script.contains("/usr/bin/shasum -a 256 \"$ROOT_STAGE/update.zip\""))
        expectTrue(script.contains("/usr/bin/find -P \"$ROOT_STAGE/extracted\""))
        expectTrue(script.contains("/usr/bin/xattr -crs"))
        expectTrue(script.contains("/usr/bin/codesign --verify --strict \"$CLI_BIN\""))
        expectTrue(script.contains("/usr/bin/codesign --verify --strict \"$STAGED_APP\""))
        expectTrue(script.contains("dseditgroup -o checkmember -m \"$USER_NAME\" admin"))
        expectTrue(script.contains("/usr/sbin/chown -Rh \"${TARGET_UID}:admin\""))
        expectTrue(script.contains("/bin/ln -sfn"))
        expectTrue(script.contains("/bin/mv \"$BAK\" \"$TARGET_APP\""))
        expectFalse(script.contains(".local/bin/betterscreen"))
        expectFalse(script.contains("/Applications/BetterScreen.app"))

        let scriptFile = root.appendingPathComponent("root-swap.sh")
        try Data(script.utf8).write(to: scriptFile, options: .atomic)
        let syntax = Proc.run("/bin/sh", ["-n", scriptFile.path])
        expectEqual(syntax.status, 0)

        expectEqual(
            UpdateManager.resolveTargetAppURL(bundleURL: URL(fileURLWithPath: "/Applications/BetterScreen.app")).path,
            "/Applications/BetterScreen.app"
        )
        expectEqual(
            UpdateManager.resolveTargetAppURL(bundleURL: URL(fileURLWithPath: "/tmp/BetterScreen.app")).path,
            "/Applications/BetterScreen.app"
        )
    }

    func testStoreAutoCheckUpdatesAndWakeThrottle() {
        let suite = "BetterScreen-UpdatePrefs-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        Store.defaultsOverride = defaults
        defer { Store.defaultsOverride = nil; defaults.removePersistentDomain(forName: suite) }

        expectTrue(Store.autoCheckUpdates)
        expectTrue(Store.lastUpdateCheckAt == nil)

        Store.autoCheckUpdates = false
        expectFalse(Store.autoCheckUpdates)
        expectEqual(defaults.object(forKey: "BetterScreen.autoCheckUpdates") as? Bool, false)

        Store.autoCheckUpdates = true
        expectTrue(Store.autoCheckUpdates)

        let ts: TimeInterval = 1_760_000_000
        Store.lastUpdateCheckAt = ts
        expectEqual(Store.lastUpdateCheckAt, ts)
        expectTrue(UpdateManager.isWakeRecheckDue(lastCheckAt: nil, now: ts))
        expectFalse(UpdateManager.isWakeRecheckDue(lastCheckAt: ts, now: ts + 3600))
        expectTrue(UpdateManager.isWakeRecheckDue(lastCheckAt: ts, now: ts + 86_400))

        Store.lastUpdateCheckAt = -1
        expectTrue(Store.lastUpdateCheckAt == nil)
        Store.lastUpdateCheckAt = .nan
        expectTrue(Store.lastUpdateCheckAt == nil)
    }

    func testStoreThemePresetsAndHeadlessFailsafeFlags() {
        let suite = "BetterScreen-ThemeAndFailsafe-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        Store.defaultsOverride = defaults
        defer { Store.defaultsOverride = nil; defaults.removePersistentDomain(forName: suite) }

        expectEqual(Store.dayThemePreset, .warmCream)
        expectEqual(Store.nightThemePreset, .midnightBlue)
        for p in DayThemePreset.allCases {
            Store.dayThemePreset = p
            expectEqual(Store.dayThemePreset, p)
        }
        for p in NightThemePreset.allCases {
            Store.nightThemePreset = p
            expectEqual(Store.nightThemePreset, p)
        }

        expectTrue(Store.headlessAutoExitOnLowBattery)
        expectTrue(Store.headlessAutoExitOnWake)
        expectTrue(Store.headlessAutoExitOnLidOpen)
        expectEqual(Store.headlessLowBatteryThreshold, 10)

        Store.headlessLowBatteryThreshold = 2
        expectEqual(Store.headlessLowBatteryThreshold, 5)
        Store.headlessLowBatteryThreshold = 90
        expectEqual(Store.headlessLowBatteryThreshold, 30)
        Store.headlessLowBatteryThreshold = 15
        expectEqual(Store.headlessLowBatteryThreshold, 15)

        Store.headlessAutoExitOnLowBattery = false
        Store.headlessAutoExitOnWake = false
        Store.headlessAutoExitOnLidOpen = false
        expectFalse(Store.headlessAutoExitOnLowBattery)
        expectFalse(Store.headlessAutoExitOnWake)
        expectFalse(Store.headlessAutoExitOnLidOpen)
    }

    func testHeadlessOfflineFailsafeEvaluation() {
        let lowBattery = BatteryStatus(hasBattery: true, percent: 9, isCharging: false, isPluggedIn: false)
        expectEqual(
            HeadlessMode.evaluateFailsafe(
                battery: lowBattery, autoExitOnLowBattery: true, lowBatteryThreshold: 10,
                systemWoke: false, autoExitOnWake: true,
                wasLidClosed: false, isLidClosed: false, autoExitOnLidOpen: true
            ),
            .lowBattery(percent: 9)
        )

        // Do not trigger when plugged in, charging, desktop Mac, above threshold, or disabled
        expectTrue(HeadlessMode.evaluateFailsafe(
            battery: BatteryStatus(hasBattery: true, percent: 9, isCharging: false, isPluggedIn: true),
            autoExitOnLowBattery: true, lowBatteryThreshold: 10,
            systemWoke: false, autoExitOnWake: true, wasLidClosed: false, isLidClosed: false, autoExitOnLidOpen: true
        ) == nil)
        expectTrue(HeadlessMode.evaluateFailsafe(
            battery: BatteryStatus(hasBattery: true, percent: 9, isCharging: true, isPluggedIn: false),
            autoExitOnLowBattery: true, lowBatteryThreshold: 10,
            systemWoke: false, autoExitOnWake: true, wasLidClosed: false, isLidClosed: false, autoExitOnLidOpen: true
        ) == nil)
        expectTrue(HeadlessMode.evaluateFailsafe(
            battery: BatteryStatus(hasBattery: false, percent: 5, isCharging: false, isPluggedIn: false),
            autoExitOnLowBattery: true, lowBatteryThreshold: 10,
            systemWoke: false, autoExitOnWake: true, wasLidClosed: false, isLidClosed: false, autoExitOnLidOpen: true
        ) == nil)
        expectTrue(HeadlessMode.evaluateFailsafe(
            battery: BatteryStatus(hasBattery: true, percent: 11, isCharging: false, isPluggedIn: false),
            autoExitOnLowBattery: true, lowBatteryThreshold: 10,
            systemWoke: false, autoExitOnWake: true, wasLidClosed: false, isLidClosed: false, autoExitOnLidOpen: true
        ) == nil)
        expectTrue(HeadlessMode.evaluateFailsafe(
            battery: lowBattery, autoExitOnLowBattery: false, lowBatteryThreshold: 10,
            systemWoke: false, autoExitOnWake: true, wasLidClosed: false, isLidClosed: false, autoExitOnLidOpen: true
        ) == nil)

        // System wake recovery
        expectEqual(
            HeadlessMode.evaluateFailsafe(
                battery: nil, autoExitOnLowBattery: true, lowBatteryThreshold: 10,
                systemWoke: true, autoExitOnWake: true,
                wasLidClosed: true, isLidClosed: true, autoExitOnLidOpen: true
            ),
            .systemWake
        )
        expectTrue(HeadlessMode.evaluateFailsafe(
            battery: nil, autoExitOnLowBattery: true, lowBatteryThreshold: 10,
            systemWoke: true, autoExitOnWake: false,
            wasLidClosed: false, isLidClosed: false, autoExitOnLidOpen: true
        ) == nil)

        // Physical lid-open rescue only on true -> false edge
        expectEqual(
            HeadlessMode.evaluateFailsafe(
                battery: nil, autoExitOnLowBattery: true, lowBatteryThreshold: 10,
                systemWoke: false, autoExitOnWake: true,
                wasLidClosed: true, isLidClosed: false, autoExitOnLidOpen: true
            ),
            .lidOpened
        )
        for (was, now) in [(false, false), (false, true), (true, true)] {
            expectTrue(HeadlessMode.evaluateFailsafe(
                battery: nil, autoExitOnLowBattery: true, lowBatteryThreshold: 10,
                systemWoke: false, autoExitOnWake: true,
                wasLidClosed: was, isLidClosed: now, autoExitOnLidOpen: true
            ) == nil)
        }
        expectTrue(HeadlessMode.evaluateFailsafe(
            battery: nil, autoExitOnLowBattery: true, lowBatteryThreshold: 10,
            systemWoke: false, autoExitOnWake: true,
            wasLidClosed: true, isLidClosed: false, autoExitOnLidOpen: false
        ) == nil)
    }
}

func expectThrows<T>(_ body: @autoclosure () throws -> T) {
    do { _ = try body() } catch { return }
    fatalError("Expected a rejected unsafe operation")
}
func expectNoThrow<T>(_ body: @autoclosure () throws -> T) {
    do { _ = try body() } catch { fatalError("Unexpected error: \(error)") }
}
func expectEqual<T: Equatable>(_ a: T, _ b: T) { if a != b { fatalError("Values differ") } }
func expectTrue(_ value: Bool) { if !value { fatalError("Expected true") } }
func expectFalse(_ value: Bool) { if value { fatalError("Expected false") } }

@main
struct RunSafetyChecks {
    static func main() throws {
        let args = CommandLine.arguments
        if args.count == 4, args[1] == "watchdog-fixture" {
            DisplayTrial.recoveryFolderOverride = URL(fileURLWithPath: args[2])
            try DisplayTrial.watchdog(token: args[3])
            return
        }
        let checks = DisplaySafetyTests()
        checks.testRefusesOnlyBuiltinAndGhostExternal()
        checks.testRefusesSleepingExternalAndMirror()
        checks.testRefusesAmbiguousIdentity()
        try checks.testTargetsFreshBuiltinAndMainExternal()
        checks.testSilentDisableFailureIsRejected()
        checks.testSuccessfulLogicalDisablePreserves144Hz()
        checks.testExternalBlackoutOrRefreshDowngradeFails()
        checks.testPhysicalUnplugTriggersRecoveryImmediately()
        checks.testDeadlineTriggersRecoveryEvenIfCGReportsHealthy()
        checks.testModeReadbackDoesNotTrustModeID()
        checks.testAutomationNeedsNoSavedProfileOrDriverFingerprint()
        checks.testAutomationWaitsForRealExternalWithoutChangingItsMode()
        checks.testStartupResumesLegacyDisabledSettingsAndRemovesConfirmation()
        checks.testRetryCooldownExpiresAndNeverBlocksNextBoot()
        try checks.testAutomaticTransactionNeverShowsManualConfirmation()
        checks.testStabilityRequiresContinuousPresenceAndRestartsAfterChange()
        checks.testConfirmedMonitorRecoversLossButDoesNotRevertUserModeChanges()
        checks.testLateConfirmationRemembersOnlyRecentSuccessfullyRestoredManualTests()
        try checks.testRecoveryUsesPanelUUIDWhenExternalIsMislabelledBuiltin()
        try checks.testAppleSiliconOfflinePanelRecoversWithoutUUID()
        checks.testAppleSiliconLegacyTicketWithoutHardwareFieldsStillRequiresUUID()
        checks.testAppleSiliconHeadlessFallbackRecoversOmittedBuiltinSafely()
        try checks.testRecoverableTicketIncludesRecoveryFailed()
        checks.testPowerManagerParsesSleepDisabledAndPowerSource()
        checks.testVirtualDisplaySpecPreservesNativeResolutionAndParsesCustom()
        checks.testManagedVirtualDisplayNeverTriggersExternalOnlyAutomation()
        checks.testSnugVirtualDisplaysAreExcludedFromPhysicalExternalTargets()
        try checks.testHeadlessTicketExpiresOnRebootAndSupportsBuiltinRecovery()
        checks.testHotKeyValidationFormattingAndStorePersistence()
        try checks.testPrivilegedHelperHexValidationAndDaemonPlist()
        try checks.testPrivilegedHelperUnixSocketRoundtripAndHiDPI()
        try checks.testPrivilegedHelperBootEnforcementReappliesPersistedNoSleep()
        try checks.testPrivilegedHelperActiveGuardRecoversExternalResetOnlyWhenPersistedTrue()
        try checks.testPrivilegedHelperKernelEventDrivenGuardZeroPolling()
        try checks.testPrivilegedHelperPasswordlessUninstallSyncCleanup()
        try checks.testPrivilegedHelperPollHupEofRecoveryNoSpin()
        try checks.testHeadlessRecoveryFailedStaleAndOrphanedHandoff()
        try checks.testPrivilegedHelperLogCappingAndGuardRateLimiting()
        try checks.testLegacyRecoveryAndHeadlessUpgradeMigration()
        try checks.testPrivilegedHelperLegacyPowerMigrationSecurity()
        try checks.testUpdateManagerSemVerParsingAndComparison()
        checks.testUpdateManagerStrictHTTPSAllowlist()
        try checks.testUpdateManagerParseReleaseFilteringAndSecurity()
        try checks.testUpdateManagerChecksumParsingAndStreamingSHA256()
        try checks.testUpdateManagerMachOArchAndSwapScriptSafety()
        checks.testStoreAutoCheckUpdatesAndWakeThrottle()
        checks.testStoreThemePresetsAndHeadlessFailsafeFlags()
        checks.testHeadlessOfflineFailsafeEvaluation()
        let live = DisplaySafety.records()
        expectTrue(UUID(uuidString: DisplayTrial.bootIdentity) != nil)
        expectFalse(live.contains { $0.identity == "FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF" })
        expectTrue(live.allSatisfy { CGDisplayVendorNumber($0.id) != UInt32.max && CGDisplayModelNumber($0.id) != UInt32.max })
        try checkIndependentWatchdog()
        try checkConfirmedMonitor()
        print("PASS: 47 display automation, headless, power, hotkey, migration, updater & hardened helper checks + independent deadline and persistent monitor processes (no display configuration or real preferences changed)")
    }
}

func checkConfirmedMonitor() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("BetterScreenMonitorChecks-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    guard let screen = DisplaySafety.records().first(where: { $0.usable && $0.mirror == 0 }) else {
        throw SafetyError.refused("Read-only fixture needs one awake screen")
    }
    let token = UUID().uuidString
    // changed=false prevents this helper from ever applying a display transaction or changing preferences.
    let t = DisplayTrial.Ticket(token: token, boot: DisplayTrial.bootIdentity, before: [screen],
        builtin: screen.identity, external: screen.identity, deadline: 0, changed: false,
        state: "monitoring", detail: "fixture")
    let file = root.appendingPathComponent("trial.json")
    try JSONEncoder().encode(t).write(to: file, options: .atomic)
    let worker = Process()
    worker.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
    worker.arguments = ["watchdog-fixture", root.path, token]
    worker.standardInput = FileHandle.nullDevice; worker.standardOutput = FileHandle.nullDevice; worker.standardError = FileHandle.nullDevice
    try worker.run()
    var ready = false
    for _ in 0..<100 {
        if FileManager.default.fileExists(atPath: root.appendingPathComponent(token + ".ready").path) { ready = true; break }
        if !worker.isRunning { break }
        Thread.sleep(forTimeInterval: 0.025)
    }
    expectTrue(ready)
    Thread.sleep(forTimeInterval: 0.25)
    expectTrue(worker.isRunning) // confirmed monitoring must survive the expired confirmation deadline
    let lost = DisplayTrial.Ticket(token: token, boot: t.boot, before: t.before,
        builtin: t.builtin, external: "fixture-unplugged", deadline: 0, changed: false, state: "monitoring", detail: "fixture")
    try JSONEncoder().encode(lost).write(to: file, options: .atomic)
    for _ in 0..<120 {
        if !worker.isRunning { break }
        Thread.sleep(forTimeInterval: 0.025)
    }
    if worker.isRunning { worker.terminate(); fatalError("Persistent monitor fixture timed out") }
    worker.waitUntilExit(); expectEqual(worker.terminationStatus, 0)
    let result = try JSONDecoder().decode(DisplayTrial.Ticket.self, from: Data(contentsOf: file))
    expectEqual(result.state, "restored"); expectFalse(result.changed)
}

func checkIndependentWatchdog() throws {
    // changed=false is essential: this fixture MUST NEVER execute a display configuration transaction.
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("BetterScreenChecks-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    guard let screen = DisplaySafety.records().first(where: { $0.usable && $0.mirror == 0 }) else {
        throw SafetyError.refused("Read-only fixture needs one awake screen")
    }
    let token = UUID().uuidString
    let ticket = DisplayTrial.Ticket(token: token, boot: DisplayTrial.bootIdentity, before: [screen],
        builtin: screen.identity, external: screen.identity,
        deadline: ProcessInfo.processInfo.systemUptime + 1, changed: false, state: "armed", detail: "fixture")
    let file = root.appendingPathComponent("trial.json")
    try JSONEncoder().encode(ticket).write(to: file)
    let worker = Process()
    worker.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
    worker.arguments = ["watchdog-fixture", root.path, token]
    worker.standardInput = FileHandle.nullDevice
    worker.standardOutput = FileHandle.nullDevice
    worker.standardError = FileHandle.nullDevice
    try worker.run()
    var sawReady = false
    for _ in 0..<200 {
        if FileManager.default.fileExists(atPath: root.appendingPathComponent(token + ".ready").path) { sawReady = true }
        if !worker.isRunning { break }
        Thread.sleep(forTimeInterval: 0.025)
    }
    if worker.isRunning { worker.terminate(); fatalError("Watchdog fixture timed out") }
    worker.waitUntilExit()
    expectTrue(sawReady)
    expectEqual(worker.terminationStatus, 0)
    let result = try JSONDecoder().decode(DisplayTrial.Ticket.self, from: Data(contentsOf: file))
    expectEqual(result.state, "restored")
    expectFalse(result.changed)
}
