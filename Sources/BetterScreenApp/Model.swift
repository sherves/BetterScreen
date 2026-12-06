import SwiftUI
import AppKit
import CoreGraphics
import DisplayCore
import SnugRuntime

@MainActor
final class Model: ObservableObject {
    static let shared = Model()
    @Published var displays: [DisplayInfo] = []
    @Published var selected: CGDirectDisplayID?
    @Published var groups: [ResolutionGroup] = []
    @Published var current: ModeInfo?
    @Published var message = ""
    @Published var builtinState: BuiltinState = .enabled
    @Published var autoOn = false
    @Published var loginOn = false
    @Published var scales: [ScaleOption] = []
    @Published var native: (width: Int, height: Int) = (0, 0)
    @Published var hidpiInstalled = false
    @Published var light = LightSetting(scene: .day)
    @Published var allScales: [ScaleOption] = []     // 全部缩放选项（无 HiDPI 时用于“普通分辨率”）
    @Published var showAllScales = false
    @Published var lastAuto = ""
    @Published var textSizeGlobal = "DEFAULT"
    @Published var trialSeconds = 0
    @Published var trialPending = false
    @Published var headlessActive = false
    @Published var headlessRecoverable = false
    @Published var headlessSummary = "未开启"
    @Published var lidSleepDisabled = false
    @Published var persistedLidSleepDisabled: Bool? = nil
    @Published var helperInstalled = false
    @Published var helperRunning = false
    @Published var helperVersion: String? = nil
    @Published var helperReassertCount = 0
    @Published var powerSource: PowerSource = .unknown
    @Published var keepAwakeOn = false
    @Published var headlessHotKey: HotKeyShortcut? = nil
    @Published var headlessHotKeyDelay = 5
    @Published var busyAction: String? = nil
    @Published var autoCheckUpdates = true
    @Published var availableUpdate: ReleaseInfo? = nil
    @Published var updateCheckText = ""
    @Published var isCheckingUpdate = false
    @Published var isInstallingUpdate = false
    @Published var updateInstallStage = ""
    @Published var remoteEnhanceEnabled: Bool = Store.remoteEnhanceEnabled
    @Published var appearance: AppAppearance = Store.appearanceMode
    @Published var dayThemePreset: DayThemePreset = Store.dayThemePreset
    @Published var nightThemePreset: NightThemePreset = Store.nightThemePreset
    @Published var headlessAutoExitOnLowBattery: Bool = Store.headlessAutoExitOnLowBattery
    @Published var headlessAutoExitOnWake: Bool = Store.headlessAutoExitOnWake
    @Published var headlessAutoExitOnLidOpen: Bool = Store.headlessAutoExitOnLidOpen
    @Published var snugStatus: SnugStatusSnapshot = SnugStatusSnapshot()
    private var recoveryTimer: Timer?
    private var tokens: [NSObjectProtocol] = []
    private var isPopoverVisible = false
    private var powerRefreshGeneration: UInt64 = 0
    private var isRestarting = false

    private struct PowerStateSnapshot: Sendable {
        let helper: HelperStatus
        let lidSleepDisabled: Bool
        let powerSource: PowerSource
    }

    init(observing: Bool = true) {
        refresh(syncPower: !observing)
        // Read-only rendering for UI review; no timers, automation or gamma changes.
        guard observing else { return }
        syncTrialTimerIfNeeded()
        for name in [NSApplication.didChangeScreenParametersNotification, AutoController.changedNotification] {
            tokens.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.syncTrialTimerIfNeeded()
                    if self.isPopoverVisible { self.refresh() }
                }
            })
        }
        // CLI 修改了调光设置 → 由本进程应用（gamma 修改在进程退出时会被系统还原）
        tokens.append(DistributedNotificationCenter.default().addObserver(forName: SoftwareLight.changedDistributed, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                SoftwareLight.reapplyAll()
                if self?.isPopoverVisible == true { self?.loadModes() }
            }
        })
        // CLI 修改了无头模式或电源/保持唤醒设置 → 仅在弹窗打开时刷新 UI，避免后台空转重绘
        tokens.append(DistributedNotificationCenter.default().addObserver(forName: HeadlessMode.changedDistributed, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                if self?.isPopoverVisible == true { self?.refresh() }
            }
        })
        tokens.append(DistributedNotificationCenter.default().addObserver(forName: PowerManager.changedDistributed, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                KeepAwakeManager.syncWithPreference()
                if self?.isPopoverVisible == true { self?.refreshPowerState() }
            }
        })
        // 唤醒后系统会重置 gamma；同时若后台免密服务已启用，校验持久化合盖不休眠状态；按 24h 节流自动检查更新
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            tokens.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    SoftwareLight.reapplyAll()
                    await Task.detached(priority: .utility) {
                        PowerManager.syncPersistedIfNeeded()
                    }.value
                    if self?.isPopoverVisible == true { self?.refreshPowerState() }
                    if name == NSWorkspace.didWakeNotification,
                       let self,
                       Store.autoCheckUpdates,
                       UpdateManager.isWakeRecheckDue() {
                        Task.detached(priority: .utility) { [weak self] in
                            try? await Task.sleep(nanoseconds: 5_000_000_000)
                            await MainActor.run { [weak self] in
                                guard let self, Store.autoCheckUpdates, UpdateManager.isWakeRecheckDue() else { return }
                                self.checkForUpdates(manual: false)
                            }
                        }
                    }
                }
            })
        }
        do { try LoginAgent.ensureEnabled() }
        catch { message = "登录启动设置失败：\(error)" }
        Task { @MainActor [weak self] in
            await Task.detached(priority: .utility) {
                PowerManager.syncPersistedIfNeeded()
            }.value
            if self?.isPopoverVisible == true { self?.refreshPowerState() }
        }
        if Store.autoCheckUpdates {
            Task.detached(priority: .utility) { [weak self] in
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                await MainActor.run { [weak self] in
                    guard let self, Store.autoCheckUpdates else { return }
                    self.checkForUpdates(manual: false)
                }
            }
        }
        KeepAwakeManager.syncWithPreference()
        GlobalHotKeyManager.shared.onHeadlessHotKey = { [weak self] in
            self?.handleHeadlessHotKeyTriggered()
        }
        GlobalHotKeyManager.shared.register(Store.headlessHotKey)
        AutoController.shared.start()
        SoftwareLight.reapplyAll()
        remoteEnhanceEnabled = Store.remoteEnhanceEnabled
        SnugHost.shared.isEnhanceEnabled = { Store.remoteEnhanceEnabled }
        SnugHost.shared.onStatusChange = { [weak self] snapshot in
            guard let self else { return }
            if self.snugStatus != snapshot {
                self.snugStatus = snapshot
            }
        }
        if Store.remoteEnhanceEnabled {
            SnugHost.shared.startIfAllowed()
        }
        snugStatus = SnugHost.shared.status
    }
    func setPopoverVisible(_ visible: Bool) {
        let wasVisible = isPopoverVisible
        isPopoverVisible = visible
        if visible && !wasVisible {
            syncTrialTimerIfNeeded()
            refresh()
            SnugHost.shared.refreshPermissions()
        }
    }
    private func syncTrialTimerIfNeeded() {
        let pending = DisplayTrial.isPending
        let secs = pending ? DisplayTrial.secondsLeft : 0
        if trialPending != pending { trialPending = pending }
        if trialSeconds != secs { trialSeconds = secs }
        if pending {
            guard recoveryTimer == nil else { return }
            let timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    let wasPending = self.trialPending
                    let nowPending = DisplayTrial.isPending
                    let nowSecs = nowPending ? DisplayTrial.secondsLeft : 0
                    if self.trialPending != nowPending { self.trialPending = nowPending }
                    if self.trialSeconds != nowSecs { self.trialSeconds = nowSecs }
                    if !nowPending {
                        self.recoveryTimer?.invalidate()
                        self.recoveryTimer = nil
                        if wasPending {
                            self.message = DisplayTrial.lastDetail
                            if self.isPopoverVisible { self.refresh() }
                        }
                    }
                }
            }
            timer.tolerance = 0.1
            recoveryTimer = timer
        } else if let t = recoveryTimer {
            t.invalidate()
            recoveryTimer = nil
        }
    }
    var helperNeedsUpdate: Bool {
        helperRunning && helperVersion != PrivilegedHelper.protocolVersion
    }
    var helperStatusText: String {
        if helperRunning {
            if helperNeedsUpdate {
                return "运行中（建议更新至 \(PrivilegedHelper.protocolVersion) 启用零唤醒事件驱动）"
            }
            return helperReassertCount > 0
                ? "运行中（事件驱动 · 0 空闲唤醒 · 已拦截 \(helperReassertCount) 次）"
                : "运行中（事件驱动 · 免密 · 0 空闲唤醒）"
        }
        return helperInstalled ? "已安装（未运行）" : "未安装"
    }
    var lidSleepPersistenceText: String {
        if helperRunning, let persisted = persistedLidSleepDisabled {
            return persisted ? "永久开启（重启保留 · 防外部覆盖）" : "永久关闭（正常合盖休眠）"
        }
        if let persisted = persistedLidSleepDisabled {
            return persisted ? "已记录开启（需运行后台服务生效）" : "已记录关闭"
        }
        return "未启用持久化（重启会被系统重置）"
    }
    private nonisolated static func loadPowerStateSnapshot() -> PowerStateSnapshot {
        let hs = PrivilegedHelper.status()
        let lidSleep = hs.actualLidSleepDisabled ?? PowerManager.isLidSleepDisabled
        let source = PowerManager.powerSource
        return PowerStateSnapshot(helper: hs, lidSleepDisabled: lidSleep, powerSource: source)
    }

    private func syncLocalPowerPreferences() {
        keepAwakeOn = Store.keepAwakeEnabled
        headlessHotKey = Store.headlessHotKey
        headlessHotKeyDelay = Store.headlessHotKeyCountdown
        autoCheckUpdates = Store.autoCheckUpdates
        let storedAppearance = Store.appearanceMode
        if appearance != storedAppearance {
            appearance = storedAppearance
        }
    }

    private func applyPowerState(_ snap: PowerStateSnapshot) {
        helperInstalled = snap.helper.installed
        helperRunning = snap.helper.running
        helperVersion = snap.helper.version
        helperReassertCount = snap.helper.reassertCount
        persistedLidSleepDisabled = snap.helper.persistedLidSleepDisabled
        lidSleepDisabled = snap.lidSleepDisabled
        powerSource = snap.powerSource
    }

    private func publishPowerState(_ snap: PowerStateSnapshot) {
        powerRefreshGeneration &+= 1
        syncLocalPowerPreferences()
        applyPowerState(snap)
    }

    func refreshPowerState() {
        syncLocalPowerPreferences()
        powerRefreshGeneration &+= 1
        let generation = powerRefreshGeneration
        Task { @MainActor [weak self] in
            let snap = await Task.detached(priority: .userInitiated) {
                Self.loadPowerStateSnapshot()
            }.value
            guard let self, self.powerRefreshGeneration == generation else { return }
            self.applyPowerState(snap)
        }
    }

    func refresh() {
        refresh(syncPower: false)
    }

    private func refresh(syncPower: Bool) {
        displays = DisplayManager.displays()
        builtinState = DisplayManager.builtinState
        headlessActive = HeadlessMode.isActive
        headlessRecoverable = HeadlessMode.hasRecoverableTicket
        headlessSummary = HeadlessMode.statusSummary
        autoOn = AutoController.shared.enabled
        loginOn = LoginAgent.isInstalled
        if syncPower {
            publishPowerState(Self.loadPowerStateSnapshot())
        } else {
            refreshPowerState()
        }
        let previousAuto = lastAuto
        lastAuto = AutoController.shared.lastMessage
        textSizeGlobal = TextSize.currentGlobal()
        if message.isEmpty || message == previousAuto { message = lastAuto }
        if selected == nil || !displays.contains(where: { $0.id == selected }) {
            selected = displays.first(where: { $0.isVirtual })?.id ?? displays.first(where: { !$0.isBuiltin })?.id ?? displays.first?.id
        }
        loadModes()
    }
    func loadModes() {
        groups = selected.map { DisplayManager.resolutionGroups($0) } ?? []
        current = selected.flatMap(DisplayManager.currentMode)
        if let id = selected {
            let n = DisplayManager.nativeSize(id)
            native = n
            // 只显示 HiDPI 档位，外加原生分辨率（方便切回）
            allScales = DisplayManager.scaleOptions(id)
            scales = allScales.filter { $0.hiDPI || ($0.width == n.width && $0.height == n.height) }
            hidpiInstalled = HiDPIOverride.isInstalled(id)
            light = SoftwareLight.setting(for: id)
        } else { scales = []; allScales = []; hidpiInstalled = false }
    }

    // MARK: 外观与护眼主题
    var preferredColorScheme: ColorScheme? {
        appearance.colorScheme
    }
    var nsAppearance: NSAppearance? {
        appearance.nsAppearance
    }
    func setAppearance(_ mode: AppAppearance) {
        Store.appearanceMode = mode
        let resolved = Store.appearanceMode
        if appearance != resolved {
            appearance = resolved
        }
        HeadlessConfirmWindowController.shared.syncTheme(
            appearance: resolved,
            dayPreset: dayThemePreset,
            nightPreset: nightThemePreset
        )
        message = "外观已切换为「\(resolved.title)」"
    }
    func cycleAppearance() {
        setAppearance(appearance.next)
    }
    func setDayThemePreset(_ preset: DayThemePreset) {
        Store.dayThemePreset = preset
        let resolved = Store.dayThemePreset
        if dayThemePreset != resolved {
            dayThemePreset = resolved
        }
        HeadlessConfirmWindowController.shared.syncTheme(
            appearance: appearance,
            dayPreset: resolved,
            nightPreset: nightThemePreset
        )
        message = "日间护眼配色已切换为「\(resolved.title)」"
    }
    func setNightThemePreset(_ preset: NightThemePreset) {
        Store.nightThemePreset = preset
        let resolved = Store.nightThemePreset
        if nightThemePreset != resolved {
            nightThemePreset = resolved
        }
        HeadlessConfirmWindowController.shared.syncTheme(
            appearance: appearance,
            dayPreset: dayThemePreset,
            nightPreset: resolved
        )
        message = "夜间护眼配色已切换为「\(resolved.title)」"
    }
    func setHeadlessAutoExitOnLowBattery(_ on: Bool) {
        Store.headlessAutoExitOnLowBattery = on
        headlessAutoExitOnLowBattery = Store.headlessAutoExitOnLowBattery
        message = on
            ? "已开启低电量（≤ \(Store.headlessLowBatteryThreshold)%）自动退出无头模式保护"
            : "已关闭低电量自动退出无头模式保护"
    }
    func setHeadlessAutoExitOnWake(_ on: Bool) {
        Store.headlessAutoExitOnWake = on
        headlessAutoExitOnWake = Store.headlessAutoExitOnWake
        message = on ? "已开启休眠/耗尽唤醒后自动恢复物理屏幕" : "已关闭唤醒后自动退出无头模式"
    }
    func setHeadlessAutoExitOnLidOpen(_ on: Bool) {
        Store.headlessAutoExitOnLidOpen = on
        headlessAutoExitOnLidOpen = Store.headlessAutoExitOnLidOpen
        message = on ? "已开启合盖再开盖离线急救恢复屏幕" : "已关闭合盖再开盖离线急救"
    }

    // MARK: 系统文字大小
    func setTextSize(_ value: String) {
        if TextSize.setGlobal(value) {
            message = "已写入系统文字大小 · 部分 App 需重新打开才生效"
        } else {
            message = "写入系统文字大小失败，请在系统设置中手动调整"
        }
        textSizeGlobal = TextSize.currentGlobal()
    }
    func openTextSizeSettings() { TextSize.openSystemSettings() }

    // MARK: UI 辅助
    func select(_ id: CGDirectDisplayID) { selected = id; loadModes() }
    var selectedDisplay: DisplayInfo? { displays.first { $0.id == selected } }
    var hasHiDPI: Bool { scales.contains { $0.hiDPI } }
    var hasHiddenNonHiDPI: Bool { hasHiDPI && allScales.count > scales.count }
    /// 有 HiDPI 时默认显示 HiDPI + 原生，可展开查看全部普通分辨率；否则显示全部普通分辨率
    var visibleScales: [ScaleOption] {
        if hasHiDPI { return showAllScales ? allScales : scales }
        return allScales.filter { !$0.hiDPI }
    }
    var architectureLabel: String {
        #if arch(arm64)
        return "Apple Silicon (arm64)"
        #elseif arch(x86_64)
        return "Intel (x86_64)"
        #else
        return "Unknown"
        #endif
    }
    var headerSubtitle: String {
        guard let d = selectedDisplay else { return "未检测到显示器" }
        let kindLabel: String
        if d.isVirtual {
            let isSnug = VirtualDisplay.isSnugVirtual(vendor: CGDisplayVendorNumber(d.id), model: CGDisplayModelNumber(d.id))
            kindLabel = isSnug ? "虚拟显示器（远控增强）" : "虚拟显示器（无头模式）"
        } else {
            kindLabel = d.isBuiltin ? "内建显示器" : "外接显示器"
        }
        var parts = [kindLabel]
        if let c = current {
            parts.append("\(c.width)×\(c.height)")
            parts.append(ModeInfo.hzText(c.refreshRate))
        }
        return parts.joined(separator: " · ")
    }
    var headlessNeedsExit: Bool {
        headlessActive || headlessRecoverable
    }
    var statusLine: String {
        if headlessActive {
            return "全黑无头模式 · 合盖不休眠\(lidSleepDisabled ? "开" : "关")"
        }
        if headlessRecoverable {
            return "无头模式待恢复 · 合盖不休眠\(lidSleepDisabled ? "开" : "关")"
        }
        let b: String
        switch builtinState { case .enabled: b = "内建屏开启"; case .disabled: b = "内建屏逻辑停用"; case .mirrored: b = "内建屏镜像中"; case .unknown: b = "内建屏状态未知" }
        return "\(b) · 自动\(autoOn ? "开" : "关") · 合盖不休眠\(lidSleepDisabled ? "开" : "关")"
    }
    var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "开发版"
    }
    var displayVersion: String {
        version == "开发版" ? version : "v\(version)"
    }
    var displayUpdateStatus: String {
        if isInstallingUpdate {
            return updateInstallStage.isEmpty ? "正在更新…" : updateInstallStage
        }
        if isCheckingUpdate {
            return "正在检查更新…"
        }
        if !updateCheckText.isEmpty {
            return updateCheckText
        }
        if let release = availableUpdate {
            return "有新版本 v\(release.version)"
        }
        return "当前 \(displayVersion) · 尚未检查"
    }

    // MARK: 软件更新（GitHub Releases）
    func setAutoCheckUpdates(_ on: Bool) {
        Store.autoCheckUpdates = on
        autoCheckUpdates = Store.autoCheckUpdates
        message = on ? "已开启启动时自动检查 GitHub 更新" : "已关闭启动时自动检查更新（仍可随时手动检查）"
    }

    func checkForUpdates(manual: Bool) {
        guard !isCheckingUpdate, !isInstallingUpdate else { return }
        isCheckingUpdate = true
        if manual {
            updateCheckText = "正在检查 GitHub 最新版本…"
            message = "正在检查 GitHub 更新…"
        }
        let currentVer = UpdateManager.currentAppVersion
        Task { @MainActor [weak self] in
            let outcome: Result<UpdateCheckResult, Error> = await Task.detached(priority: manual ? .userInitiated : .utility) {
                do {
                    return .success(try await UpdateManager.checkForUpdate(currentVersion: currentVer))
                } catch {
                    return .failure(error)
                }
            }.value
            guard let self else { return }
            self.isCheckingUpdate = false
            switch outcome {
            case .success(.upToDate(let current)):
                Store.lastUpdateCheckAt = Date().timeIntervalSince1970
                self.availableUpdate = nil
                self.updateCheckText = "当前 v\(current) · 已是最新"
                if manual {
                    self.message = "当前已是最新版本（v\(current)）"
                }
            case .success(.updateAvailable(let current, let release)):
                Store.lastUpdateCheckAt = Date().timeIntervalSince1970
                self.availableUpdate = release
                self.updateCheckText = "有新版本 v\(release.version)（当前 v\(current)）"
                if manual {
                    self.message = "发现新版本 v\(release.version)，点击「立即更新」即可一键升级"
                }
            case .failure(let error):
                if manual {
                    self.updateCheckText = "检查失败"
                    self.message = "检查更新失败：\(error.localizedDescription)"
                }
            }
        }
    }

    func installAvailableUpdate() {
        guard let release = availableUpdate, !isInstallingUpdate, busyAction == nil else { return }
        isInstallingUpdate = true
        busyAction = "update"
        updateInstallStage = UpdateProgress.downloading.zh
        message = "正在更新至 v\(release.version)：\(UpdateProgress.downloading.zh)"
        let onProgress: @Sendable (UpdateProgress) -> Void = { [weak self] stage in
            Task { @MainActor in
                guard let self else { return }
                self.updateInstallStage = stage.zh
                self.message = "正在更新至 v\(release.version)：\(stage.zh)"
            }
        }
        Task { @MainActor [weak self] in
            let outcome: Result<UpdateInstallResult, Error> = await Task.detached(priority: .userInitiated) {
                do {
                    let result = try await UpdateManager.downloadAndInstall(
                        release: release,
                        authMode: .osascript,
                        callerIsGUIApp: true,
                        onProgress: onProgress
                    )
                    return .success(result)
                } catch {
                    return .failure(error)
                }
            }.value
            guard let self else { return }
            switch outcome {
            case .success(.replacedPendingRelaunch(let targetAppPath)):
                self.isRestarting = true
                self.updateInstallStage = UpdateProgress.installing.zh
                self.message = "已完成校验与替换，正在重启至 BetterScreen v\(release.version)…"
                try? await Task.sleep(nanoseconds: 150_000_000)
                let launchdManaged = await Task.detached(priority: .userInitiated) {
                    guard LoginAgent.isManagedByLaunchd && targetAppPath == LoginAgent.appPath else {
                        return false
                    }
                    let res = Proc.run("/bin/launchctl", ["kickstart", "-k", "gui/\(getuid())/\(LoginAgent.label)"])
                    return res.status == 0
                }.value
                if !launchdManaged {
                    await Task.detached(priority: .userInitiated) {
                        let proc = Process()
                        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
                        proc.arguments = ["-c", "sleep 0.4; /usr/bin/open -n \"$1\"", "_", targetAppPath]
                        proc.standardInput = FileHandle.nullDevice
                        proc.standardOutput = FileHandle.nullDevice
                        proc.standardError = FileHandle.nullDevice
                        try? proc.run()
                    }.value
                    NSApp.terminate(nil)
                }
            case .success(.replacedAndRelaunched):
                self.isInstallingUpdate = false
                self.busyAction = nil
                self.updateInstallStage = ""
                self.availableUpdate = nil
                self.updateCheckText = "当前 v\(release.version) · 已是最新"
                self.message = "已更新至 BetterScreen v\(release.version)"
            case .failure(let error):
                self.isInstallingUpdate = false
                self.busyAction = nil
                self.updateInstallStage = ""
                self.message = "更新失败：\(error.localizedDescription)"
            }
        }
    }

    func openReleaseNotes() {
        let url = availableUpdate?.htmlURL ?? UpdateManager.releasesPageURL
        guard UpdateManager.isAllowedDownloadURL(url) else { return }
        NSWorkspace.shared.open(url)
    }
    var selectedIsBuiltin: Bool { displays.first { $0.id == selected }?.isBuiltin ?? true }
    var selectedName: String { displays.first { $0.id == selected }?.name ?? "Display" }
    func isCurrentScale(_ o: ScaleOption) -> Bool {
        guard let c = current else { return false }
        return c.width == o.width && c.height == o.height && c.isHiDPI == o.hiDPI
    }
    func applyScale(_ o: ScaleOption) {
        guard let id = selected else { return }
        let width = o.width
        let height = o.height
        let hiDPI = o.hiDPI
        let label = o.label
        act(tag: "scale", pending: "正在切换到\(label)…", ok: "已切换到\(label)") {
            try DisplayManager.setScale(display: id, width: width, height: height, hiDPI: hiDPI)
        }
    }
    func installHiDPI() {
        guard let id = selected else { return }
        let name = selectedName
        let path = HiDPIOverride.filePath(id)
        let pending = helperRunning ? "正在写入 HiDPI 覆盖文件…" : "请在弹窗中授权以写入 HiDPI 覆盖文件…"
        act(tag: "hidpi", pending: pending, ok: "已写入 HiDPI 设置：\(path)。请重新插拔显示器或注销/重启后生效") {
            try HiDPIOverride.install(id, name: name, via: .osascript)
        }
    }
    func removeHiDPI() {
        guard let id = selected else { return }
        let pending = helperRunning ? "正在移除 HiDPI 覆盖文件…" : "请在弹窗中授权以移除 HiDPI 覆盖文件…"
        act(tag: "hidpi", pending: pending, ok: "已移除 HiDPI 设置。请重新插拔显示器或注销/重启后生效") {
            try HiDPIOverride.remove(id, via: .osascript)
        }
    }
    var currentGroup: ResolutionGroup? {
        guard let c = current else { return nil }
        return groups.first { $0.modes.contains(c) }
    }
    func apply(_ mode: ModeInfo) {
        guard let id = selected else { return }
        let modeID = mode.id
        let label = mode.label
        act(tag: "mode", pending: "正在切换到 \(label)…", ok: "已切换到 \(label)") {
            try DisplayManager.setMode(display: id, modeID: modeID)
        }
    }
    func setAuto(_ on: Bool) { AutoController.shared.enabled = on; autoOn = on; message = on ? "已开启登录/接屏自动模式；\(AutomaticDisplayPolicy.status)" : "本次临时恢复内屏；下次启动自动开启" }
    func setLogin(_ on: Bool) {
        do {
            if on {
                let warn = try LoginAgent.enable()
                message = warn ?? "已设置登录时启动（\(LoginAgent.plistURL.path)）"
            } else {
                try LoginAgent.disable()
                message = "已取消登录时启动"
            }
        } catch { message = "登录启动设置失败：\(error.localizedDescription)" }
        loginOn = LoginAgent.isInstalled
    }
    // MARK: 软件调光 / 色温
    func applyScene(_ sc: LightScene) {
        guard let id = selected else { return }
        do { light = try SoftwareLight.applyScene(id, sc); message = "已应用场景：\(sc.zh)" }
        catch { message = "错误：\(error)" }
    }
    func setBrightness(_ v: Int) {
        guard let id = selected, v != light.brightness else { return }
        do { light = try SoftwareLight.update(id, brightness: v) } catch { message = "错误：\(error)" }
    }
    func setTemperature(_ v: Int) {
        guard let id = selected, v != light.temperature else { return }
        do { light = try SoftwareLight.update(id, temperature: v) } catch { message = "错误：\(error)" }
    }
    func resetLight() {
        guard let id = selected else { return }
        light = SoftwareLight.reset(id)
        message = "已恢复软件调整"
    }
    var canUseExternalOnly: Bool {
        busyAction == nil && !trialPending && !headlessNeedsExit && DisplayManager.privateDisableAvailable && DisplayTrial.automaticAllowed
    }
    var canToggleHeadless: Bool {
        if headlessNeedsExit {
            return busyAction == nil && !trialPending
        }
        return busyAction == nil && !trialPending && VirtualDisplay.isAvailable && DisplayManager.privateDisableAvailable
    }
    func toggleHeadless() {
        if HeadlessMode.isActive || HeadlessMode.hasRecoverableTicket || headlessNeedsExit {
            exitHeadless()
        } else {
            enterHeadless()
        }
    }
    func enterHeadless() {
        guard busyAction == nil else { return }
        busyAction = "headless"
        message = "正在创建原生分辨率虚拟屏并关闭实体屏幕…"
        Task { @MainActor [weak self] in
            let resultMessage = await Task.detached(priority: .userInitiated) { () -> String in
                do {
                    let t = try HeadlessMode.enter()
                    return "已开启全黑无头模式（\(t.spec.label)）；退出或重启自动恢复"
                } catch {
                    return "开启无头模式失败：\(error)"
                }
            }.value
            guard let self else { return }
            self.busyAction = nil
            self.message = resultMessage
            self.refresh()
        }
    }
    func exitHeadless() {
        guard busyAction == nil else { return }
        busyAction = "headless"
        message = "正在恢复物理屏幕并关闭虚拟屏…"
        Task { @MainActor [weak self] in
            let resultMessage = await Task.detached(priority: .userInitiated) { () -> String in
                do {
                    try HeadlessMode.exit()
                    return "已退出无头模式，物理屏幕已恢复"
                } catch {
                    return "退出无头模式失败：\(error)"
                }
            }.value
            guard let self else { return }
            self.busyAction = nil
            self.message = resultMessage
            self.refresh()
        }
    }
    func setLidSleepDisabled(_ disabled: Bool) {
        guard busyAction == nil else { return }
        busyAction = "nosleep"
        let alreadyPasswordless = helperRunning
        message = alreadyPasswordless
            ? (disabled ? "正在永久开启合盖不休眠…" : "正在恢复正常合盖休眠…")
            : "首次需授权一次以安装免密后台服务（后续免密且重启保留）…"
        Task { @MainActor [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) { () -> (error: String?, snap: PowerStateSnapshot) in
                var errMsg: String?
                do {
                    try PowerManager.setLidSleepDisabled(disabled, via: .osascript)
                } catch {
                    errMsg = "\(error)"
                }
                return (errMsg, Self.loadPowerStateSnapshot())
            }.value
            guard let self else { return }
            self.busyAction = nil
            self.publishPowerState(outcome.snap)
            if let errMsg = outcome.error {
                self.message = errMsg
            } else if disabled {
                self.message = self.helperRunning
                    ? "已永久开启合盖不休眠（重启保留 · 后续免密切换）；装包前记得关闭"
                    : "已开启合盖不休眠 (SleepDisabled = 1)；装包前记得关闭"
            } else {
                self.message = self.helperRunning
                    ? "已关闭合盖不休眠（已同步持久化，重启仍保持关闭）"
                    : "已恢复正常合盖休眠 (SleepDisabled = 0)"
            }
        }
    }
    func installPrivilegedHelper() {
        guard busyAction == nil else { return }
        busyAction = "helper"
        message = "请在弹窗中授权一次以安装管理员后台服务（之后永久免密且重启自动保持合盖不休眠）…"
        Task { @MainActor [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) { () -> (error: String?, snap: PowerStateSnapshot) in
                var errMsg: String?
                do {
                    try PrivilegedHelper.install(initialLidSleepDisabled: nil, via: .osascript)
                    PowerManager.postChanged()
                } catch {
                    errMsg = "\(error)"
                }
                return (errMsg, Self.loadPowerStateSnapshot())
            }.value
            guard let self else { return }
            self.busyAction = nil
            self.publishPowerState(outcome.snap)
            if let errMsg = outcome.error {
                self.message = errMsg
            } else {
                self.message = self.lidSleepDisabled
                    ? "管理员后台服务已就绪：后续切换免密，且当前「合盖不休眠」已设为永久保留"
                    : "管理员后台服务已就绪：后续切换合盖不休眠与 HiDPI 无需再输入密码"
            }
        }
    }
    func uninstallPrivilegedHelper() {
        guard busyAction == nil else { return }
        busyAction = "helper"
        message = "正在卸载管理员后台服务…"
        Task { @MainActor [weak self] in
            let outcome = await Task.detached(priority: .userInitiated) { () -> (error: String?, snap: PowerStateSnapshot) in
                var errMsg: String?
                do {
                    try PrivilegedHelper.uninstall(via: .osascript)
                    PowerManager.postChanged()
                } catch {
                    errMsg = "\(error)"
                }
                return (errMsg, Self.loadPowerStateSnapshot())
            }.value
            guard let self else { return }
            self.busyAction = nil
            self.publishPowerState(outcome.snap)
            if let errMsg = outcome.error {
                self.message = errMsg
            } else {
                self.message = "已卸载管理员后台服务；合盖不休眠将不再在重启后自动恢复"
            }
        }
    }
    func setKeepAwake(_ on: Bool) {
        KeepAwakeManager.setEnabled(on, applyLocally: true)
        keepAwakeOn = Store.keepAwakeEnabled
        message = on ? "已开启防空闲息屏/休眠（无需管理员密码）" : "已关闭手动防空闲息屏/休眠"
    }
    func setHeadlessHotKey(_ shortcut: HotKeyShortcut?) {
        Store.headlessHotKey = shortcut
        headlessHotKey = Store.headlessHotKey
        GlobalHotKeyManager.shared.register(headlessHotKey)
        if let sc = headlessHotKey {
            message = "无头模式全局快捷键已更新为 \(sc.displayString)"
        } else {
            message = "已停用无头模式全局快捷键"
        }
    }
    func setHeadlessHotKeyDelay(_ seconds: Int) {
        Store.headlessHotKeyCountdown = seconds
        headlessHotKeyDelay = Store.headlessHotKeyCountdown
        message = "快捷键确认倒计时已设为 \(headlessHotKeyDelay) 秒（超时自动生效）"
    }
    func handleHeadlessHotKeyTriggered() {
        guard busyAction == nil, !trialPending else { return }
        let enterTarget = !(HeadlessMode.isActive || HeadlessMode.hasRecoverableTicket)
        HeadlessConfirmWindowController.shared.present(
            targetEnterHeadless: enterTarget,
            seconds: Store.headlessHotKeyCountdown,
            onExecute: { [weak self] in
                guard let self else { return }
                if enterTarget { self.enterHeadless() } else { self.exitHeadless() }
            },
            onCancel: { [weak self] in
                self?.message = enterTarget ? "已取消开启无头模式" : "已取消退出无头模式"
            }
        )
    }
    func useExternalOnly() {
        guard busyAction == nil else { return }
        busyAction = "externalOnly"
        AutoController.shared.enabled = true
        autoOn = true
        message = "正在切换为仅外屏…"
        Task { @MainActor [weak self] in
            let resultMessage = await Task.detached(priority: .userInitiated) { () -> String in
                do {
                    _ = try DisplayTrial.begin(automatic: true)
                    try DisplayTrial.confirmAutomatically()
                    return "已切换为仅外屏，自动模式持续开启"
                } catch {
                    return "等待显示器就绪后自动切换：\(error)"
                }
            }.value
            guard let self else { return }
            self.busyAction = nil
            self.message = resultMessage
            self.syncTrialTimerIfNeeded()
            self.refresh()
        }
    }
    func confirmDisable() {
        guard busyAction == nil else { return }
        busyAction = "confirm"
        message = "正在确认保留仅外屏…"
        Task { @MainActor [weak self] in
            let resultMessage = await Task.detached(priority: .userInitiated) { () -> String in
                do {
                    try DisplayTrial.confirm()
                    return DisplayTrial.lastDetail
                } catch {
                    try? DisplayTrial.revert()
                    return "未保留：\(error)"
                }
            }.value
            guard let self else { return }
            self.busyAction = nil
            self.message = resultMessage
            self.syncTrialTimerIfNeeded()
            self.refresh()
        }
    }
    func recoverDisplay() {
        guard busyAction == nil else { return }
        busyAction = "recover"
        let wasHeadless = HeadlessMode.hasRecoverableTicket || headlessNeedsExit
        AutoController.shared.enabled = false // manual recovery must not immediately close it again
        autoOn = false
        message = wasHeadless ? "正在恢复物理屏幕并关闭虚拟屏…" : "正在恢复内建屏幕…"
        Task { @MainActor [weak self] in
            let resultMessage = await Task.detached(priority: .userInitiated) { () -> String in
                do {
                    try DisplayManager.restoreBuiltin()
                    return wasHeadless
                        ? "已退出无头模式，物理屏幕已恢复"
                        : "内屏已临时恢复；重新启动应用或登录后自动仅外屏"
                } catch {
                    return "恢复失败：\(error)"
                }
            }.value
            guard let self else { return }
            self.busyAction = nil
            self.message = resultMessage
            self.syncTrialTimerIfNeeded()
            self.refresh()
        }
    }
    // MARK: 远控触屏增强（Snug 引擎）
    func setRemoteEnhanceEnabled(_ on: Bool) {
        Store.remoteEnhanceEnabled = on
        remoteEnhanceEnabled = on
        if on {
            SnugHost.shared.startIfAllowed()
            snugStatus = SnugHost.shared.status
            message = snugStatus.standaloneSnugRunning
                ? "检测到独立版远控助手正在运行，可点击下方按钮接管"
                : "已开启远控触屏增强"
        } else {
            message = "正在还原远控窗口并关闭远控增强…"
            SnugHost.shared.stop { [weak self] in
                guard let self else { return }
                self.snugStatus = SnugHost.shared.status
                self.message = "已关闭远控触屏增强（后台已停止轮询）"
            }
        }
    }
    func quitStandaloneSnugAndStart() {
        message = "正在关闭独立版远控助手并启动内置引擎…"
        SnugHost.shared.quitStandaloneSnugAndStart()
    }
    func setSnugScreenEnabled(_ id: String, _ on: Bool) {
        SnugHost.shared.setScreenEnabled(id, on)
    }
    func setSnugGestures(_ on: Bool) {
        SnugHost.shared.setGestures(on)
    }
    func setSnugScreenshot(_ on: Bool) {
        SnugHost.shared.setScreenshot(on)
    }
    func setSnugKeepDockOff(_ on: Bool) {
        SnugHost.shared.setKeepDockOff(on)
    }
    func openSnugSettings() {
        SnugHost.shared.openSettings()
    }
    func openSnugWelcome() {
        SnugHost.shared.openWelcome()
    }
    func resetSnugAccessibilityRecord() {
        message = "正在清除旧的辅助功能授权记录…"
        SnugHost.shared.resetAccessibilityRecord(openSettings: false) { [weak self] ok, detail in
            guard let self else { return }
            if ok {
                self.message = "已清除旧授权记录，请在引导面板点「授权…」重新拖入并勾选 BetterScreen"
            } else {
                let reason = detail.isEmpty ? "请手动移除旧项" : detail
                self.message = "未能自动重置（\(reason)）：请在系统设置列表选中 BetterScreen 点「−」移除后重新授权"
            }
            self.openSnugWelcome()
        }
    }
    func endSnugSessionNow() {
        SnugHost.shared.endRemoteSessionNow()
    }

    func restartApp() {
        guard !isRestarting else { return }
        isRestarting = true
        message = "正在重新启动 BetterScreen…"
        let bundlePath = Bundle.main.bundlePath.hasSuffix(".app") ? Bundle.main.bundlePath : LoginAgent.appPath
        let launchAfterTerminate: @MainActor @Sendable () -> Void = {
            Task { @MainActor in
                await Task.detached(priority: .userInitiated) {
                    if !LoginAgent.isManagedByLaunchd {
                        let proc = Process()
                        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
                        proc.arguments = ["-c", "sleep 0.6; /usr/bin/open -n \"$1\"", "_", bundlePath]
                        proc.standardInput = FileHandle.nullDevice
                        proc.standardOutput = FileHandle.nullDevice
                        proc.standardError = FileHandle.nullDevice
                        try? proc.run()
                    }
                }.value
                NSApp.terminate(nil)
            }
        }
        if SnugHost.shared.isRunning {
            SnugHost.shared.prepareForAppTermination(timeout: 6, done: launchAfterTerminate)
        } else {
            launchAfterTerminate()
        }
    }
    private func act(tag: String, pending: String, ok: String, _ f: @escaping @Sendable () throws -> Void) {
        guard busyAction == nil else { return }
        busyAction = tag
        message = pending
        Task { @MainActor [weak self] in
            let resultMessage = await Task.detached(priority: .userInitiated) { () -> String in
                do {
                    try f()
                    return ok
                } catch {
                    return "错误：\(error)"
                }
            }.value
            guard let self else { return }
            self.busyAction = nil
            self.message = resultMessage
            self.refresh()
        }
    }
}

