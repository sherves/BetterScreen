import AppKit
import Foundation
import Observation
import SnugCore
import SnugSystem

public enum SnugConnectionPhase: String, Equatable, Sendable {
    case idle
    case connected
    case reconnecting

    public var label: String {
        switch self {
        case .idle: "空闲待命"
        case .connected: "已连接"
        case .reconnecting: "等待重连"
        }
    }
}

public struct SnugScreenSummary: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let summary: String
    public let enabled: Bool
    public let behaviorTitle: String
    public let fitRemoteName: String
    public let watching: Bool
    public let online: Bool
    public let isMainScreen: Bool
}

public struct SnugStatusSnapshot: Equatable, Sendable {
    public var running: Bool = false
    public var stopping: Bool = false
    public var standaloneSnugRunning: Bool = false
    public var connection: SnugConnectionPhase = .idle
    public var remoteName: String? = nil
    public var controllers: [String] = []
    public var accessibilityTrusted: Bool = false
    public var screenRecordingTrusted: Bool = false
    public var gesturesEnabled: Bool = true
    public var screenshotEnabled: Bool = false
    public var keepDockOff: Bool = false
    public var keepScreensReady: Bool = false
    public var screens: [SnugScreenSummary] = []
    public var screensUnseenByName: String? = nil
    public var gesturesFailed: Bool = false
    public var hasActiveVirtualScreens: Bool = false
    public var configSaveFailed: Bool = false
    public var mainScreenName: String? = nil

    public init() {}
}

@MainActor
public final class SnugHost {
    public static let shared = SnugHost()
    nonisolated private static let standaloneBundleIDs = ["com.zephyr4123.snug", "com.zephyrxiang.snug"]

    public var isEnhanceEnabled: (@MainActor () -> Bool)?
    public var onStatusChange: ((SnugStatusSnapshot) -> Void)?
    public private(set) var status = SnugStatusSnapshot()

    private var controller: AppController?
    private var router: WindowRouter?
    private var panels: ScreenPanels?
    private var desktops: DesktopScreens?
    private var isStopping = false
    private var logInitialized = false
    private var pendingStopCallbacks: [@MainActor () -> Void] = []
    private var standaloneObservers: [any NSObjectProtocol] = []
    private var observationGeneration: UInt64 = 0
    private var takeoverGeneration: UInt64 = 0

    public var isRunning: Bool { controller != nil }
    private var isEnhanceAllowed: Bool { isEnhanceEnabled?() ?? false }

    private init() {
        let center = NSWorkspace.shared.notificationCenter
        let launchToken = center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let bid = app?.bundleIdentifier, Self.standaloneBundleIDs.contains(bid) else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                self.takeoverGeneration &+= 1
                if self.controller != nil {
                    self.stop()
                } else {
                    self.publishSnapshot()
                }
            }
        }
        standaloneObservers.append(launchToken)

        let terminateToken = center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let bid = app?.bundleIdentifier, Self.standaloneBundleIDs.contains(bid) else { return }
            let terminatedPID = app?.processIdentifier
            MainActor.assumeIsolated {
                guard let self else { return }
                if !Self.isStandaloneSnugRunning(excludingPID: terminatedPID) && self.isEnhanceAllowed {
                    self.startIfAllowed()
                } else {
                    self.publishSnapshot()
                }
            }
        }
        standaloneObservers.append(terminateToken)
    }

    public static func isStandaloneSnugRunning() -> Bool {
        isStandaloneSnugRunning(excludingPID: nil)
    }

    private static func isStandaloneSnugRunning(excludingPID: pid_t?) -> Bool {
        standaloneBundleIDs.contains { bid in
            NSRunningApplication.runningApplications(withBundleIdentifier: bid).contains { app in
                excludingPID.map { app.processIdentifier != $0 } ?? true
            }
        }
    }

    public func startIfAllowed() {
        guard isEnhanceAllowed, controller == nil, !isStopping else {
            publishSnapshot()
            return
        }
        if Self.isStandaloneSnugRunning() {
            publishSnapshot()
            return
        }

        let paths = SnugPaths.standard
        if !logInitialized {
            Log.setSink(FileLogSink(url: paths.logFile))
            logInitialized = true
        }

        let helper = resolveModeHelperURL()
        let ctrl = AppController(paths: paths, preview: false, helperURL: helper)
        let rtr = WindowRouter(controller: ctrl)
        let pnls = ScreenPanels(state: ctrl.state, catalog: ctrl.catalog) { ScreenIntents(id: $0, app: ctrl) }
        let dsks = DesktopScreens(state: ctrl.state, catalog: ctrl.catalog) { DesktopScreenIntents(id: $0, app: ctrl) }

        self.controller = ctrl
        self.router = rtr
        self.panels = pnls
        self.desktops = dsks

        ctrl.start()
        ctrl.refreshRemoteInstalls()
        observationGeneration &+= 1
        followState(generation: observationGeneration)
        publishSnapshot()
    }

    public func quitStandaloneSnugAndStart() {
        guard isEnhanceAllowed else {
            publishSnapshot()
            return
        }
        let apps = Self.standaloneBundleIDs.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0) }
        if apps.isEmpty {
            startIfAllowed()
            return
        }
        for app in apps {
            if !app.terminate() {
                Log.warn("独立版远控助手（\(app.bundleIdentifier ?? "unknown")）未能响应退出请求，等待其退出…")
            }
        }
        takeoverGeneration &+= 1
        waitForStandaloneExit(remainingAttempts: 43, generation: takeoverGeneration)
    }

    private func waitForStandaloneExit(remainingAttempts: Int, generation: UInt64) {
        guard generation == takeoverGeneration, isEnhanceAllowed, !isStopping else {
            publishSnapshot()
            return
        }
        if !Self.isStandaloneSnugRunning() {
            startIfAllowed()
            return
        }
        guard remainingAttempts > 0 else {
            Log.warn("等待独立版远控助手退出超时，暂不启动内置引擎")
            publishSnapshot()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            MainActor.assumeIsolated {
                self.waitForStandaloneExit(remainingAttempts: remainingAttempts - 1, generation: generation)
            }
        }
    }

    public func stop(completion: (@MainActor () -> Void)? = nil) {
        takeoverGeneration &+= 1
        observationGeneration &+= 1
        guard let ctrl = controller else {
            publishSnapshot()
            completion?()
            return
        }
        if let completion { pendingStopCallbacks.append(completion) }
        guard !isStopping else { return }
        isStopping = true
        publishSnapshot()

        ctrl.finishForQuit(timeout: nil) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.teardownEngine()
                self.publishSnapshot()
                let callbacks = self.pendingStopCallbacks
                self.pendingStopCallbacks.removeAll()
                callbacks.forEach { $0() }
            }
        }
    }

    public func prepareForAppTermination(timeout: TimeInterval, done: @escaping @MainActor () -> Void) {
        takeoverGeneration &+= 1
        observationGeneration &+= 1
        guard let ctrl = controller else {
            done()
            return
        }
        if isStopping {
            pendingStopCallbacks.append(done)
            return
        }
        isStopping = true
        pendingStopCallbacks.append(done)
        publishSnapshot()

        ctrl.finishForQuit(timeout: timeout) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.teardownEngine()
                self.publishSnapshot()
                let callbacks = self.pendingStopCallbacks
                self.pendingStopCallbacks.removeAll()
                callbacks.forEach { $0() }
            }
        }
    }

    private func teardownEngine() {
        observationGeneration &+= 1
        panels?.closeAll()
        desktops?.closeAll()
        router?.closeAll()
        panels = nil
        desktops = nil
        router = nil
        controller = nil
        isStopping = false
    }

    public func openSettings() {
        guard isEnhanceAllowed else { return }
        startIfAllowed()
        controller?.refreshRemoteInstalls()
        controller?.refreshScreenRecording(force: true)
        router?.openSettings()
    }

    public func openWelcome() {
        guard isEnhanceAllowed else { return }
        startIfAllowed()
        router?.openWelcome()
    }

    public func setScreenEnabled(_ id: String, _ on: Bool) {
        controller?.setScreenEnabled(ScreenID(id), on)
    }

    public func setGestures(_ on: Bool) {
        controller?.setGestures(on)
    }

    public func setScreenshot(_ on: Bool) {
        controller?.setScreenshot(on)
    }

    public func setKeepDockOff(_ on: Bool) {
        controller?.setKeepDockOff(on)
    }

    public func endRemoteSessionNow() {
        controller?.endSessionNow()
    }

    public func refreshPermissions() {
        controller?.refreshTrust()
        controller?.refreshScreenRecording(force: true)
        publishSnapshot()
    }

    /// 仅清理本 App 自身失效的辅助功能旧授权记录（常见于自签名版本更新后 CDHash 变化），不会绕过系统授权流程。
    public func resetAccessibilityRecord(openSettings: Bool = true, completion: (@MainActor @Sendable (Bool, String) -> Void)? = nil) {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.betterscreen.app"
        Task { @MainActor in
            let (ok, detail): (Bool, String) = await Task.detached(priority: .userInitiated) {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
                proc.arguments = ["reset", "Accessibility", bundleID]
                let pipe = Pipe()
                proc.standardOutput = pipe
                proc.standardError = pipe
                do {
                    try proc.run()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    proc.waitUntilExit()
                    let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    return (proc.terminationStatus == 0, text)
                } catch {
                    return (false, error.localizedDescription)
                }
            }.value
            if ok {
                Log.info("已重置本应用辅助功能旧授权记录（\(bundleID)）")
            } else {
                Log.warn("重置辅助功能旧授权记录未完成（\(bundleID)）：\(detail)")
            }
            self.controller?.refreshTrust()
            self.publishSnapshot()
            if openSettings, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
            completion?(ok, detail)
        }
    }

    private func resolveModeHelperURL() -> URL? {
        var dirs: [URL] = []
        if let exe = Bundle.main.executableURL {
            dirs.append(exe.deletingLastPathComponent())
        }
        let arg0 = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        dirs.append(arg0.deletingLastPathComponent())
        for dir in dirs {
            for name in ["BetterScreenRecovery", "betterscreen"] {
                let candidate = dir.appendingPathComponent(name)
                if FileManager.default.isExecutableFile(atPath: candidate.path) {
                    return candidate
                }
            }
        }
        Log.error("未找到独立的 BetterScreenRecovery 或 betterscreen 可执行文件")
        return nil
    }

    private func followState(generation: UInt64) {
        guard generation == observationGeneration, let state = controller?.state else { return }
        withObservationTracking {
            _ = state.connection
            _ = state.remoteName
            _ = state.controllers
            _ = state.accessibilityTrusted
            _ = state.screenRecordingTrusted
            _ = state.config
            _ = state.desks
            _ = state.streamedDisplay
            _ = state.screensUnseenBy
            _ = state.gesturesFailed
            _ = state.configSaveFailed
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.observationGeneration == generation else { return }
                    self.publishSnapshot()
                    self.followState(generation: generation)
                }
            }
        }
    }

    private func publishSnapshot() {
        var next = SnugStatusSnapshot()
        next.standaloneSnugRunning = Self.isStandaloneSnugRunning()
        next.stopping = isStopping
        if let ctrl = controller {
            let st = ctrl.state
            next.running = true
            next.connection = switch st.connection {
            case .idle: .idle
            case .connected: .connected
            case .reconnecting: .reconnecting
            }
            next.remoteName = st.remoteName
            next.controllers = st.controllers
            next.accessibilityTrusted = st.accessibilityTrusted
            next.screenRecordingTrusted = st.screenRecordingTrusted
            next.gesturesEnabled = st.config.gestures
            next.screenshotEnabled = st.config.screenshot
            next.keepDockOff = st.config.keepDockOff
            next.keepScreensReady = st.config.keepScreensReady
            next.screensUnseenByName = st.screensUnseenBy?.displayName
            next.gesturesFailed = st.gesturesFailed
            next.hasActiveVirtualScreens = !st.desks.desks.isEmpty
            next.configSaveFailed = st.configSaveFailed
            next.mainScreenName = st.config.mainScreen.flatMap { st.screen($0)?.name }
            next.screens = st.config.screens.map { screen in
                let behavior = ScreenPlan.behavior(of: screen)
                let fitRemote = st.fitRemotes.remote(for: screen)
                return SnugScreenSummary(
                    id: screen.id.rawValue,
                    name: screen.name,
                    summary: screen.summary,
                    enabled: screen.enabled,
                    behaviorTitle: behavior == .touch ? "触摸" : "桌面",
                    fitRemoteName: fitRemote.displayName,
                    watching: st.watchedScreen == screen.id,
                    online: st.desks.desks[screen.id]?.display != nil,
                    isMainScreen: st.config.mainScreen == screen.id
                )
            }
        } else {
            next.accessibilityTrusted = AX.isTrusted
        }

        if next != status {
            status = next
            onStatusChange?(next)
        }
    }
}
