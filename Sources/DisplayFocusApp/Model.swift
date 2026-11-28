import SwiftUI
import AppKit
import CoreGraphics
import DisplayCore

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
    private var recoveryTimer: Timer?
    private var tokens: [NSObjectProtocol] = []
    private var isPopoverVisible = false

    init(observing: Bool = true) {
        refresh()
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
        // 唤醒后系统会重置 gamma；同时若后台免密服务已启用，校验持久化合盖不休眠状态
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            tokens.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    SoftwareLight.reapplyAll()
                    await Task.detached(priority: .utility) {
                        PowerManager.syncPersistedIfNeeded()
                    }.value
                    if self?.isPopoverVisible == true { self?.refreshPowerState() }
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
        KeepAwakeManager.syncWithPreference()
        GlobalHotKeyManager.shared.onHeadlessHotKey = { [weak self] in
            self?.handleHeadlessHotKeyTriggered()
        }
        GlobalHotKeyManager.shared.register(Store.headlessHotKey)
        AutoController.shared.start()
        SoftwareLight.reapplyAll()
    }
    func setPopoverVisible(_ visible: Bool) {
        isPopoverVisible = visible
        if visible {
            syncTrialTimerIfNeeded()
            refresh()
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
    func refreshPowerState() {
        let hs = PrivilegedHelper.status()
        helperInstalled = hs.installed
        helperRunning = hs.running
        helperVersion = hs.version
        helperReassertCount = hs.reassertCount
        persistedLidSleepDisabled = hs.persistedLidSleepDisabled
        lidSleepDisabled = hs.actualLidSleepDisabled ?? PowerManager.isLidSleepDisabled
        powerSource = PowerManager.powerSource
        keepAwakeOn = Store.keepAwakeEnabled
        headlessHotKey = Store.headlessHotKey
        headlessHotKeyDelay = Store.headlessHotKeyCountdown
    }
    func refresh() {
        displays = DisplayManager.displays()
        builtinState = DisplayManager.builtinState
        headlessActive = HeadlessMode.isActive
        headlessSummary = HeadlessMode.statusSummary
        autoOn = AutoController.shared.enabled
        loginOn = LoginAgent.isInstalled
        refreshPowerState()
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
        var parts = [d.isVirtual ? "虚拟显示器（无头模式）" : (d.isBuiltin ? "内建显示器" : "外接显示器")]
        if let c = current {
            parts.append("\(c.width)×\(c.height)")
            parts.append(ModeInfo.hzText(c.refreshRate))
        }
        return parts.joined(separator: " · ")
    }
    var statusLine: String {
        if headlessActive {
            return "全黑无头模式 · 合盖不休眠\(lidSleepDisabled ? "开" : "关")"
        }
        let b: String
        switch builtinState { case .enabled: b = "内建屏开启"; case .disabled: b = "内建屏逻辑停用"; case .mirrored: b = "内建屏镜像中"; case .unknown: b = "内建屏状态未知" }
        return "\(b) · 自动\(autoOn ? "开" : "关") · 合盖不休眠\(lidSleepDisabled ? "开" : "关")"
    }
    var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "开发版"
    }
    var selectedIsBuiltin: Bool { displays.first { $0.id == selected }?.isBuiltin ?? true }
    var selectedName: String { displays.first { $0.id == selected }?.name ?? "Display" }
    func isCurrentScale(_ o: ScaleOption) -> Bool {
        guard let c = current else { return false }
        return c.width == o.width && c.height == o.height && c.isHiDPI == o.hiDPI
    }
    func applyScale(_ o: ScaleOption) {
        guard let id = selected else { return }
        act("已切换到\(o.label)") { try DisplayManager.setScale(display: id, width: o.width, height: o.height, hiDPI: o.hiDPI) }
    }
    func installHiDPI() {
        guard let id = selected else { return }
        let name = selectedName
        act("已写入 HiDPI 设置：\(HiDPIOverride.filePath(id))。请重新插拔显示器或注销/重启后生效") {
            try HiDPIOverride.install(id, name: name, via: .appleScript)
        }
    }
    func removeHiDPI() {
        guard let id = selected else { return }
        act("已移除 HiDPI 设置。请重新插拔显示器或注销/重启后生效") { try HiDPIOverride.remove(id, via: .appleScript) }
    }
    var currentGroup: ResolutionGroup? {
        guard let c = current else { return nil }
        return groups.first { $0.modes.contains(c) }
    }
    func apply(_ mode: ModeInfo) {
        guard let id = selected else { return }
        act("已切换到 \(mode.label)") { try DisplayManager.setMode(display: id, modeID: mode.id) }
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
        !trialPending && !headlessActive && DisplayManager.privateDisableAvailable && DisplayTrial.automaticAllowed
    }
    var canToggleHeadless: Bool {
        busyAction == nil && !trialPending && VirtualDisplay.isAvailable && DisplayManager.privateDisableAvailable
    }
    func toggleHeadless() {
        if headlessActive { exitHeadless() } else { enterHeadless() }
    }
    func enterHeadless() {
        guard busyAction == nil else { return }
        busyAction = "headless"
        message = "正在创建原生分辨率虚拟屏并关闭实体屏幕…"
        Task.detached(priority: .userInitiated) {
            do {
                let t = try HeadlessMode.enter()
                await MainActor.run {
                    self.busyAction = nil
                    self.message = "已开启全黑无头模式（\(t.spec.label)）；退出或重启自动恢复"
                    self.refresh()
                }
            } catch {
                await MainActor.run {
                    self.busyAction = nil
                    self.message = "开启无头模式失败：\(error)"
                    self.refresh()
                }
            }
        }
    }
    func exitHeadless() {
        guard busyAction == nil else { return }
        busyAction = "headless"
        message = "正在恢复物理屏幕并关闭虚拟屏…"
        Task.detached(priority: .userInitiated) {
            do {
                try HeadlessMode.exit()
                await MainActor.run {
                    self.busyAction = nil
                    self.message = "已退出无头模式，物理屏幕已恢复"
                    self.refresh()
                }
            } catch {
                await MainActor.run {
                    self.busyAction = nil
                    self.message = "退出无头模式失败：\(error)"
                    self.refresh()
                }
            }
        }
    }
    func setLidSleepDisabled(_ disabled: Bool) {
        guard busyAction == nil else { return }
        busyAction = "nosleep"
        let alreadyPasswordless = helperRunning
        message = alreadyPasswordless
            ? (disabled ? "正在永久开启合盖不休眠…" : "正在恢复正常合盖休眠…")
            : "首次需授权一次以安装免密后台服务（后续免密且重启保留）…"
        Task.detached(priority: .userInitiated) {
            do {
                try PowerManager.setLidSleepDisabled(disabled, via: .osascript)
                await MainActor.run {
                    self.busyAction = nil
                    self.refreshPowerState()
                    if disabled {
                        self.message = self.helperRunning
                            ? "已永久开启合盖不休眠（重启保留 · 后续免密切换）；装包前记得关闭"
                            : "已开启合盖不休眠 (SleepDisabled = 1)；装包前记得关闭"
                    } else {
                        self.message = self.helperRunning
                            ? "已关闭合盖不休眠（已同步持久化，重启仍保持关闭）"
                            : "已恢复正常合盖休眠 (SleepDisabled = 0)"
                    }
                }
            } catch {
                await MainActor.run {
                    self.busyAction = nil
                    self.message = "\(error)"
                    self.refreshPowerState()
                }
            }
        }
    }
    func installPrivilegedHelper() {
        guard busyAction == nil else { return }
        busyAction = "helper"
        message = "请在弹窗中授权一次以安装管理员后台服务（之后永久免密且重启自动保持合盖不休眠）…"
        Task.detached(priority: .userInitiated) {
            do {
                try PrivilegedHelper.install(initialLidSleepDisabled: nil, via: .osascript)
                PowerManager.postChanged()
                await MainActor.run {
                    self.busyAction = nil
                    self.refreshPowerState()
                    self.message = self.lidSleepDisabled
                        ? "管理员后台服务已就绪：后续切换免密，且当前「合盖不休眠」已设为永久保留"
                        : "管理员后台服务已就绪：后续切换合盖不休眠与 HiDPI 无需再输入密码"
                }
            } catch {
                await MainActor.run {
                    self.busyAction = nil
                    self.message = "\(error)"
                    self.refreshPowerState()
                }
            }
        }
    }
    func uninstallPrivilegedHelper() {
        guard busyAction == nil else { return }
        busyAction = "helper"
        message = "正在卸载管理员后台服务…"
        Task.detached(priority: .userInitiated) {
            do {
                try PrivilegedHelper.uninstall(via: .osascript)
                PowerManager.postChanged()
                await MainActor.run {
                    self.busyAction = nil
                    self.refreshPowerState()
                    self.message = "已卸载管理员后台服务；合盖不休眠将不再在重启后自动恢复"
                }
            } catch {
                await MainActor.run {
                    self.busyAction = nil
                    self.message = "\(error)"
                    self.refreshPowerState()
                }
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
        let enterTarget = !HeadlessMode.isActive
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
        AutoController.shared.enabled = true
        do {
            _ = try DisplayTrial.begin(automatic: true)
            try DisplayTrial.confirmAutomatically()
            message = "已切换为仅外屏，自动模式持续开启"
        } catch { message = "等待显示器就绪后自动切换：\(error)" }
        refresh()
    }
    func confirmDisable() {
        do { try DisplayTrial.confirm(); message = DisplayTrial.lastDetail }
        catch { try? DisplayTrial.revert(); message = "未保留：\(error)" }
        trialPending = DisplayTrial.isPending; refresh()
    }
    func recoverDisplay() {
        AutoController.shared.enabled = false // manual recovery must not immediately close it again
        do {
            try DisplayManager.restoreBuiltin()
            message = "内屏已临时恢复；重新启动应用或登录后自动仅外屏"
        } catch { message = "恢复失败：\(error)" }
        trialPending = DisplayTrial.isPending; refresh()
    }
    func act(_ ok: String, _ f: () throws -> Void) {
        do { try f(); message = ok } catch { message = "错误：\(error)" }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.refresh() }
    }
}

