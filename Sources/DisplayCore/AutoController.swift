import Foundation
import CoreGraphics
import AppKit
import notify

/// Login and hotplug automation never restores a stored mode or uses mirroring.
@MainActor
public final class AutoController {
    public static let shared = AutoController()
    public static let changedNotification = Notification.Name("BetterScreen.stateChanged")
    public private(set) var lastMessage = ""
    private var registered = false
    private var reconfigCallbackAvailable = false
    private var clamshellNotifyToken: Int32 = NOTIFY_TOKEN_INVALID
    private var pending: Task<Void, Never>?
    private var poll: Timer?
    private var currentPollInterval: TimeInterval = 0
    private var wakeTokens: [NSObjectProtocol] = []
    private var stability = DisplayStabilityGate()
    private var notBefore: TimeInterval = 0
    private var actionsInWindow: [TimeInterval] = []
    private var lastEmergencyRecovery: TimeInterval = -100
    private var lastNotifiedFingerprint = ""
    private var isMutating = false
    private init() {}
    public var enabled: Bool {
        get { Store.autoEnabled }
        set {
            Store.autoEnabled = newValue
            if newValue { AutomaticDisplayPolicy.resume() }
            _ = stability.observe(nil, now: ProcessInfo.processInfo.systemUptime)
            schedule(delay: 0.3)
        }
    }
    public func start() {
        guard !registered else { return }
        registered = true
        DisplayTrial.migrateLegacyIfNeeded()
        HeadlessMode.migrateLegacyIfNeeded()
        HeadlessMode.cleanupStaleBootTickets()
        HeadlessMode.captureNativeSpecIfAvailable()
        KeepAwakeManager.syncWithPreference()
        AutomaticDisplayPolicy.resume()
        notBefore = ProcessInfo.processInfo.systemUptime + 8
        lastMessage = "自动仅外屏已开启，等待显示器连接稳定"
        let err = CGDisplayRegisterReconfigurationCallback({ _, flags, _ in
            if flags.contains(.beginConfigurationFlag) { return }
            Task { @MainActor in
                SoftwareLight.reapplyAll()
                AutoController.shared.schedule()
            }
        }, nil)
        reconfigCallbackAvailable = (err == .success)
        if !reconfigCallbackAvailable { lastMessage = "显示器回调不可用，使用定时检查（\(err.rawValue)）" }
        // 监听内核合盖/开盖事件，稳态下无需 2 秒高频轮询也能即时响应开盖接管
        var token: Int32 = NOTIFY_TOKEN_INVALID
        if notify_register_dispatch("com.apple.system.powermanagement.clamshellstate", &token, DispatchQueue.main, { _ in
            Task { @MainActor in
                let needsQuickRecovery = DisplayTrial.hasRecoverableTicket || HeadlessMode.hasRecoverableTicket
                AutoController.shared.schedule(delay: needsQuickRecovery ? 0.5 : 1.5)
            }
        }) == NOTIFY_STATUS_OK {
            clamshellNotifyToken = token
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            wakeTokens.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in
                    AutoController.shared.schedule(delay: 1.5)
                }
            })
        }
        setPollInterval(2.0)
        schedule(delay: 0.5)
    }
    private func setPollInterval(_ interval: TimeInterval) {
        guard abs(currentPollInterval - interval) > 0.1 || poll == nil else { return }
        poll?.invalidate()
        currentPollInterval = interval
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in
            Task { @MainActor in AutoController.shared.evaluate() }
        }
        // 允许系统进行定时器合并（Timer Coalescing），大幅降低稳态空闲唤醒功耗
        timer.tolerance = interval >= 10 ? 5.0 : 0.25
        poll = timer
    }
    public func schedule(delay: Double = 1.5) {
        pending?.cancel()
        pending = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.evaluate()
        }
    }
    private func allowAction() -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        actionsInWindow = actionsInWindow.filter { now - $0 < 60 }
        guard actionsInWindow.count < 6 else {
            AutomaticDisplayPolicy.pause("显示器频繁变化，稍后自动重试")
            lastMessage = "显示器频繁变化，稍后自动重试"
            return false
        }
        actionsInWindow.append(now)
        return true
    }
    private func allowEmergencyRecovery(now: TimeInterval) -> Bool {
        guard now - lastEmergencyRecovery >= 4 else { return false }
        lastEmergencyRecovery = now
        return true
    }
    private func postChangedIfNeeded(records: [DisplayRecord], lidClosed: Bool) {
        let stateSig = records.sorted { $0.id < $1.id }.map {
            "\($0.id):\($0.active):\($0.online):\($0.mirror):\($0.width)x\($0.height):\($0.hz)"
        }.joined(separator: ",")
        let headlessState = HeadlessMode.currentBootTicket?.state ?? "none"
        let fp = "\(stateSig)|\(lidClosed)|\(headlessState)|\(DisplayTrial.isPending)|\(lastMessage)"
        if fp != lastNotifiedFingerprint {
            lastNotifiedFingerprint = fp
            NotificationCenter.default.post(name: Self.changedNotification, object: nil)
        }
    }
    private func runMutation(
        inProgressMessage: String? = nil,
        recordEmergencyCooldownOnFailure: Bool = false,
        work: @escaping @Sendable () -> (message: String, failed: Bool)
    ) {
        guard !isMutating else { return }
        isMutating = true
        if let msg = inProgressMessage {
            lastMessage = msg
        }
        Task.detached(priority: .userInitiated) {
            let outcome = work()
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isMutating = false
                if recordEmergencyCooldownOnFailure && outcome.failed {
                    self.lastEmergencyRecovery = ProcessInfo.processInfo.systemUptime
                }
                self.lastMessage = outcome.message
                self.postChangedIfNeeded(
                    records: DisplaySafety.records(),
                    lidClosed: DisplaySafety.isLidClosed
                )
            }
        }
    }
    public func evaluate() {
        if isMutating {
            setPollInterval(2.0)
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        let records = DisplaySafety.records()
        HeadlessMode.captureNativeSpecIfAvailable(records: records)
        let usableExternal = records.contains { !$0.builtin && !$0.isVirtual && $0.usable && $0.mirror == 0 }
        let panelActive = records.contains { $0.builtin && $0.active }
        let panelOff = records.contains { $0.builtin && !$0.active } ||
            (!panelActive && (DisplayTrial.hasRecoverableTicket || HeadlessMode.hasRecoverableTicket))
        let lidClosed = DisplaySafety.isLidClosed
        var needsFastPoll = !reconfigCallbackAvailable
        defer {
            setPollInterval(needsFastPoll ? 2.0 : 30.0)
            postChangedIfNeeded(records: records, lidClosed: lidClosed)
        }
        let headlessTicket = HeadlessMode.currentBootTicket
        if headlessTicket?.state == "recoveryFailed" || HeadlessMode.isStaleStartingOrExiting {
            needsFastPoll = true
            _ = stability.observe(nil, now: now)
            if allowEmergencyRecovery(now: now) {
                runMutation(
                    inProgressMessage: "无头模式状态异常，正在尝试恢复物理屏幕…",
                    recordEmergencyCooldownOnFailure: true
                ) {
                    do {
                        try HeadlessMode.exit()
                        return ("无头模式异常状态已自动恢复物理屏幕", false)
                    } catch {
                        return ("无头模式恢复暂未完成，稍后重试：\(error)", true)
                    }
                }
            } else if lastMessage.isEmpty || !lastMessage.contains("恢复") {
                lastMessage = "无头模式恢复暂未完成，稍后重试"
            }
            return
        }
        if HeadlessMode.isStarting {
            needsFastPoll = true
            _ = stability.observe(nil, now: now)
            lastMessage = "正在切换至全黑无头模式…"
            return
        }
        if headlessTicket?.state == "exiting" {
            needsFastPoll = true
            _ = stability.observe(nil, now: now)
            lastMessage = "正在退出无头模式…"
            return
        }
        if HeadlessMode.isActive {
            needsFastPoll = true
            _ = stability.observe(nil, now: now)
            if HeadlessMode.isHostAlive {
                lastMessage = "无头模式运行中（全黑实体屏 + 原生虚拟屏）；退出或重启自动恢复"
                return
            }
            if allowEmergencyRecovery(now: now) {
                runMutation(
                    inProgressMessage: "无头虚拟屏进程已退出，正在恢复物理屏幕…",
                    recordEmergencyCooldownOnFailure: true
                ) {
                    do {
                        try HeadlessMode.exit()
                        return ("无头虚拟屏进程已退出，已自动恢复物理屏幕", false)
                    } catch {
                        return ("无头模式恢复暂未完成，稍后重试：\(error)", true)
                    }
                }
            }
            return
        }
        if lidClosed {
            _ = stability.observe(nil, now: now)
            lastMessage = usableExternal ? "合盖外屏模式中，开盖后自动接管" : "合盖状态，等待唤醒"
            return
        }
        // Safety recovery paths must never be delayed by a disable-retry cooldown.
        if panelOff && ((DisplayTrial.hasManagedTicket && !DisplayTrial.guardianAlive) || DisplayTrial.isOrphanedHandoff) {
            needsFastPoll = true
            _ = stability.observe(nil, now: now)
            if allowEmergencyRecovery(now: now) {
                AutomaticDisplayPolicy.pause("连接监控已退出，恢复内屏后自动重试")
                runMutation(
                    inProgressMessage: "连接监控已退出，正在恢复内屏…",
                    recordEmergencyCooldownOnFailure: true
                ) {
                    do {
                        try DisplayManager.restoreBuiltin()
                        return ("已恢复内屏，稍后自动重新连接", false)
                    } catch {
                        return ("监控退出，恢复内屏未确认：\(error)", true)
                    }
                }
            }
            return
        }
        if !usableExternal && panelOff && !DisplayTrial.transactionPending {
            needsFastPoll = true
            _ = stability.observe(nil, now: now)
            if allowEmergencyRecovery(now: now) {
                runMutation(
                    inProgressMessage: "外屏不可用，正在恢复内屏…",
                    recordEmergencyCooldownOnFailure: true
                ) {
                    do {
                        try DisplayManager.restoreBuiltin()
                        return ("外屏不可用，已恢复内屏；重新接入稳定后再自动关闭", false)
                    } catch {
                        AutomaticDisplayPolicy.pause("恢复内屏未通过：\(error)")
                        return ("恢复内屏暂未完成，稍后自动重试：\(error)", true)
                    }
                }
            }
            return
        }
        if panelOff && usableExternal && DisplayTrial.isMonitoring {
            lastMessage = "已自动仅外屏，保持原分辨率与刷新率"
            return
        }
        guard AutomaticDisplayPolicy.retryAllowed else {
            needsFastPoll = true
            lastMessage = (AutomaticDisplayPolicy.retry?.reason ?? "显示器配置暂不可用") + "；稍后自动重试"
            _ = stability.observe(nil, now: now)
            return
        }
        guard enabled, !DisplayTrial.transactionPending, records.contains(where: { $0.builtin && $0.usable }) else {
            if DisplayTrial.transactionPending { needsFastPoll = true }
            _ = stability.observe(nil, now: now)
            return
        }
        guard DisplayTrial.automaticAllowed else {
            _ = stability.observe(nil, now: now)
            lastMessage = usableExternal ? "等待可用的扩展桌面配置，随后自动关闭内屏" : "等待可用外屏，保留内屏"
            return
        }
        let signature = records.sorted { $0.identity < $1.identity }.map {
            "\($0.identity):\($0.active):\($0.online):\($0.asleep):\($0.main):\($0.mirror):\($0.width)x\($0.height):\($0.pixelWidth)x\($0.pixelHeight):\($0.hz):\($0.x),\($0.y)"
        }.joined(separator: "|")
        guard stability.observe(signature, now: now), now >= notBefore else {
            needsFastPoll = true
            lastMessage = "等待外屏连接与桌面配置稳定，保持当前刷新率"
            return
        }
        guard allowAction() else { return }
        needsFastPoll = true
        _ = stability.observe(nil, now: now)
        runMutation(inProgressMessage: "正在切换为自动仅外屏…") {
            do {
                _ = try DisplayTrial.begin(automatic: true)
                try DisplayTrial.confirmAutomatically()
                return ("已自动仅外屏，保持原分辨率与刷新率", false)
            } catch {
                AutomaticDisplayPolicy.pause("自动关闭失败：\(error)")
                try? DisplayTrial.revert()
                return ("自动关闭暂未完成，恢复后稍后自动重试：\(error)", true)
            }
        }
    }
}
