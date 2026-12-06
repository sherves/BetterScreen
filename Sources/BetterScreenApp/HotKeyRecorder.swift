import SwiftUI
import AppKit
import Carbon.HIToolbox
import DisplayCore

// MARK: - 快捷键录制控件（应用内点击后按任意组合键即可设置）

@MainActor
private final class HotKeyRecorderController: ObservableObject {
    @Published private(set) var isRecording = false
    private nonisolated(unsafe) var monitor: Any?
    private nonisolated(unsafe) var observers: [NSObjectProtocol] = []
    private nonisolated(unsafe) var pausedGlobalHotKey = false
    private var onRecord: ((HotKeyShortcut) -> Void)?
    private var onInvalid: ((String) -> Void)?

    func startRecording(
        onRecord: @escaping (HotKeyShortcut) -> Void,
        onInvalid: @escaping (String) -> Void
    ) {
        stopRecording()
        self.onRecord = onRecord
        self.onInvalid = onInvalid
        isRecording = true
        pausedGlobalHotKey = true
        GlobalHotKeyManager.shared.setPaused(true)
        NSApp.activate(ignoringOtherApps: true)

        let nc = NotificationCenter.default
        let targetWindow = NSApp.keyWindow
        observers.append(
            nc.addObserver(forName: NSWindow.didResignKeyNotification, object: targetWindow, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.stopRecording() }
            }
        )
        observers.append(
            nc.addObserver(forName: NSWindow.willCloseNotification, object: targetWindow, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.stopRecording() }
            }
        )
        observers.append(
            nc.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: targetWindow, queue: .main) { [weak self] note in
                let win = note.object as? NSWindow
                Task { @MainActor [weak self] in
                    if let win, !win.isVisible || !win.occlusionState.contains(.visible) {
                        self?.stopRecording()
                    }
                }
            }
        )
        observers.append(
            nc.addObserver(forName: NSApplication.didResignActiveNotification, object: NSApp, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.stopRecording() }
            }
        )

        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let code = UInt32(event.keyCode)
            let mods = HotKeyShortcut.carbonModifiers(from: event.modifierFlags)
            if code == UInt32(kVK_Escape) && mods == 0 {
                self.stopRecording()
                return nil
            }
            if HotKeyShortcut.isModifierOnlyKey(code) {
                return nil
            }
            let candidate = HotKeyShortcut(keyCode: code, modifiers: mods)
            if candidate.isValid {
                let recordHandler = self.onRecord
                self.stopRecording()
                recordHandler?(candidate)
            } else {
                self.onInvalid?("请搭配 ⌘ / ⌥ / ⌃ 修饰键（或使用 F1–F12 功能键）")
            }
            return nil
        }
    }

    func stopRecording() {
        if let m = monitor {
            NSEvent.removeMonitor(m)
            monitor = nil
        }
        if !observers.isEmpty {
            let nc = NotificationCenter.default
            for token in observers {
                nc.removeObserver(token)
            }
            observers.removeAll()
        }
        onRecord = nil
        onInvalid = nil
        if isRecording || pausedGlobalHotKey {
            isRecording = false
            pausedGlobalHotKey = false
            GlobalHotKeyManager.shared.setPaused(false)
        }
    }

    deinit {
        if let m = monitor {
            NSEvent.removeMonitor(m)
        }
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
        if pausedGlobalHotKey {
            Task { @MainActor in
                GlobalHotKeyManager.shared.setPaused(false)
            }
        }
    }
}

struct HotKeyRecorderView: View {
    @Environment(\.theme) private var theme
    @State private var isHovered = false

    let shortcut: HotKeyShortcut?
    let onRecord: (HotKeyShortcut) -> Void
    let onInvalid: (String) -> Void

    @StateObject private var controller = HotKeyRecorderController()

    var body: some View {
        let fillColor: Color = {
            if controller.isRecording {
                return isHovered ? theme.accentHover : theme.accent
            }
            return isHovered ? theme.subtleHover : theme.subtleFill
        }()
        let borderColor: Color = {
            if controller.isRecording {
                return theme.accent
            }
            return isHovered ? theme.strongStroke : theme.cardStroke
        }()

        Button {
            if controller.isRecording {
                controller.stopRecording()
            } else {
                controller.startRecording(onRecord: onRecord, onInvalid: onInvalid)
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: controller.isRecording ? "record.circle" : "keyboard")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(controller.isRecording ? theme.accentText : theme.accent)
                if controller.isRecording {
                    Text("请按下新快捷键…（Esc 取消）")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(theme.accentText)
                } else if let shortcut {
                    Text(shortcut.displayString)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(theme.ink)
                    Spacer()
                    Text("点击修改")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(theme.mutedInk)
                } else {
                    Text("未设置快捷键")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(theme.mutedInk)
                    Spacer()
                    Text("点击录制")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(theme.accent)
                }
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                    .fill(fillColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: Theme.borderWidth)
            )
            .contentShape(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .onDisappear { controller.stopRecording() }
    }
}

// MARK: - 快捷键触发的倒计时自动确认弹窗

@MainActor
private final class ConfirmDialogState: ObservableObject {
    let targetEnterHeadless: Bool
    let totalSeconds: Int
    @Published var remaining: Int
    @Published var progress: Double = 1.0
    @Published var appearance: AppAppearance
    @Published var dayPreset: DayThemePreset
    @Published var nightPreset: NightThemePreset

    init(
        targetEnterHeadless: Bool,
        totalSeconds: Int,
        appearance: AppAppearance = Store.appearanceMode,
        dayPreset: DayThemePreset = Store.dayThemePreset,
        nightPreset: NightThemePreset = Store.nightThemePreset
    ) {
        self.targetEnterHeadless = targetEnterHeadless
        self.totalSeconds = max(1, totalSeconds)
        self.remaining = max(1, totalSeconds)
        self.appearance = appearance
        self.dayPreset = dayPreset
        self.nightPreset = nightPreset
    }
}

private struct HeadlessConfirmContentView: View {
    @Environment(\.colorScheme) private var systemColorScheme
    @ObservedObject var state: ConfirmDialogState
    @State private var cancelHovered = false
    @State private var confirmHovered = false
    let onCancel: () -> Void
    let onConfirmNow: () -> Void

    var body: some View {
        let theme = ThemePalette.resolved(
            appearance: state.appearance,
            dayPreset: state.dayPreset,
            nightPreset: state.nightPreset,
            systemColorScheme: systemColorScheme
        )
        let tone = state.targetEnterHeadless ? theme.accent : theme.sand
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(tone.opacity(theme.isDark ? 0.22 : 0.14))
                        .frame(width: 48, height: 48)
                        .overlay(
                            Circle().strokeBorder(tone.opacity(theme.isDark ? 0.42 : 0.32), lineWidth: Theme.borderWidth)
                        )
                    Image(systemName: state.targetEnterHeadless ? "eye.slash.fill" : "eye.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(tone)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(state.targetEnterHeadless ? "即将开启全黑无头模式" : "即将退出无头模式")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(theme.ink)
                    Text("\(state.remaining) 秒后自动生效，点击取消可阻止")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(theme.warning)
                        .monospacedDigit()
                }
                Spacer(minLength: 8)
                Text("\(state.remaining)s")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundColor(tone)
                    .monospacedDigit()
            }

            Text(state.targetEnterHeadless
                 ? "将按内建屏原生分辨率创建虚拟屏并关闭全部实体屏幕（供 RustDesk 远控）。随时可再次按快捷键、运行 betterscreen headless off 或重启 Mac 恢复。"
                 : "将优先恢复所有物理屏幕（内建屏及已连外接屏），确认点亮后关闭虚拟显示器。")
                .font(.system(size: 13))
                .foregroundColor(theme.mutedInk)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(theme.subtleFill)
                        .overlay(Capsule().strokeBorder(theme.cardStroke, lineWidth: 1))
                    Capsule()
                        .fill(tone)
                        .frame(width: max(0, geo.size.width * state.progress))
                        .animation(.linear(duration: 0.1), value: state.progress)
                }
            }
            .frame(height: 8)

            ActionPair(spacing: 12) {
                Button(action: onCancel) {
                    HStack(spacing: 6) {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                        Text("取消 (Esc)")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundColor(theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .padding(.horizontal, 12)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                            .fill(cancelHovered ? theme.subtleHover : theme.subtleFill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                            .strokeBorder(cancelHovered ? theme.strongStroke : theme.cardStroke, lineWidth: Theme.borderWidth)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { cancelHovered = $0 }
                .keyboardShortcut(.cancelAction)
            } trailing: {
                Button(action: onConfirmNow) {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .bold))
                        Text("立即执行")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundColor(theme.accentText)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .padding(.horizontal, 12)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                            .fill(confirmHovered && state.targetEnterHeadless ? theme.accentHover : tone)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                            .strokeBorder(tone, lineWidth: Theme.borderWidth)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { confirmHovered = $0 }
                .keyboardShortcut(.defaultAction)
            }
        }
        .foregroundColor(theme.ink)
        .padding(22)
        .frame(width: 424)
        .background(theme.windowBg)
        .tint(theme.accent)
        .environment(\.theme, theme)
        .environment(\.colorScheme, theme.isDark ? .dark : .light)
        .preferredColorScheme(state.appearance.colorScheme)
    }
}

/// 置顶浮动确认窗口控制器：超时无操作自动生效，点击取消或按 Esc 阻止切换
@MainActor
final class HeadlessConfirmWindowController {
    static let shared = HeadlessConfirmWindowController()

    private var panel: NSPanel?
    private var timer: Timer?
    private var keyMonitor: Any?
    private var state: ConfirmDialogState?
    private var deadline: TimeInterval = 0
    private var onExecute: (() -> Void)?
    private var onCancelCallback: (() -> Void)?

    private init() {}

    var isShowing: Bool { panel?.isVisible == true }

    func syncAppearance(_ mode: AppAppearance) {
        syncTheme(
            appearance: mode,
            dayPreset: Store.dayThemePreset,
            nightPreset: Store.nightThemePreset
        )
    }

    func syncTheme(appearance: AppAppearance, dayPreset: DayThemePreset, nightPreset: NightThemePreset) {
        state?.appearance = appearance
        state?.dayPreset = dayPreset
        state?.nightPreset = nightPreset
        panel?.appearance = appearance.nsAppearance
    }

    func present(targetEnterHeadless: Bool, seconds: Int,
                 onExecute: @escaping () -> Void,
                 onCancel: @escaping () -> Void) {
        let currentAppearance = Store.appearanceMode
        let currentDay = Store.dayThemePreset
        let currentNight = Store.nightThemePreset
        if isShowing {
            syncTheme(appearance: currentAppearance, dayPreset: currentDay, nightPreset: currentNight)
            panel?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let safeSeconds = max(1, seconds)
        let dialogState = ConfirmDialogState(
            targetEnterHeadless: targetEnterHeadless,
            totalSeconds: safeSeconds,
            appearance: currentAppearance,
            dayPreset: currentDay,
            nightPreset: currentNight
        )
        self.state = dialogState
        self.onExecute = onExecute
        self.onCancelCallback = onCancel
        self.deadline = ProcessInfo.processInfo.systemUptime + Double(safeSeconds)

        let root = HeadlessConfirmContentView(
            state: dialogState,
            onCancel: { [weak self] in self?.cancel() },
            onConfirmNow: { [weak self] in self?.confirmNow() }
        )

        let hosting = NSHostingController(rootView: root)
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 424, height: 236),
            styleMask: [.titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        p.standardWindowButton(.closeButton)?.isHidden = true
        p.standardWindowButton(.miniaturizeButton)?.isHidden = true
        p.standardWindowButton(.zoomButton)?.isHidden = true
        p.isFloatingPanel = true
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isReleasedWhenClosed = false
        p.appearance = currentAppearance.nsAppearance
        p.contentViewController = hosting
        p.setContentSize(hosting.view.fittingSize)

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let vf = screen.visibleFrame
            let size = p.frame.size
            let origin = NSPoint(
                x: vf.midX - size.width / 2,
                y: vf.midY - size.height / 2 + 40
            )
            p.setFrameOrigin(origin)
        } else {
            p.center()
        }

        self.panel = p
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == UInt16(kVK_Escape) {
                self?.cancel()
                return nil
            }
            if event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter) {
                self?.confirmNow()
                return nil
            }
            return event
        }

        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        guard let st = state else { return }
        let left = deadline - ProcessInfo.processInfo.systemUptime
        if left <= 0 {
            confirmNow()
            return
        }
        st.remaining = max(1, Int(ceil(left)))
        st.progress = min(1.0, max(0.0, left / Double(st.totalSeconds)))
    }

    func cancel() {
        let cb = onCancelCallback
        dismiss()
        cb?()
    }

    func confirmNow() {
        let cb = onExecute
        dismiss()
        cb?()
    }

    private func dismiss() {
        timer?.invalidate()
        timer = nil
        if let m = keyMonitor {
            NSEvent.removeMonitor(m)
            keyMonitor = nil
        }
        panel?.orderOut(nil)
        panel = nil
        state = nil
        onExecute = nil
        onCancelCallback = nil
    }
}
