import SwiftUI
import AppKit
import CoreGraphics
import DisplayCore
import SnugRuntime

enum MenuTab: String, CaseIterable, Hashable {
    case overview, remote, picture, resolution, settings
    var title: String {
        switch self {
        case .overview: return "概览"
        case .remote: return "远控"
        case .picture: return "画面"
        case .resolution: return "分辨率"
        case .settings: return "设置"
        }
    }
    var icon: String {
        switch self {
        case .overview: return "display"
        case .remote: return "ipad.and.iphone"
        case .picture: return "slider.horizontal.3"
        case .resolution: return "aspectratio"
        case .settings: return "gearshape"
        }
    }
}

extension LightScene {
    var symbol: String {
        switch self { case .day: return "sun.max"; case .read: return "book"; case .movie: return "film"; case .night: return "moon" }
    }
}

struct MenuView: View {
    @ObservedObject var m: Model
    @State var tab: MenuTab = .overview

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            tabBar
            if let release = m.availableUpdate { updateBanner(release) }
            AutoHeightScroll(maxHeight: 440) {
                VStack(alignment: .leading, spacing: 12) {
                    switch tab {
                    case .overview: overviewTab
                    case .remote: remoteTab
                    case .picture: pictureTab
                    case .resolution: resolutionTab
                    case .settings: settingsTab
                    }
                }
                .padding(.bottom, 2)
            }
            if m.trialPending { trialBanner }
            if !m.message.isEmpty && !m.trialPending {
                Text(m.message)
                    .font(.system(size: 11)).foregroundColor(Theme.mutedInk)
                    .lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.cardFill))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.cardStroke, lineWidth: 1))
            }
            footer
        }
        .foregroundColor(Theme.ink)
        .padding(18)
        .frame(width: 408)
        .background(Theme.windowBg)
        .background(
            WindowVisibilityBridge { visible in
                m.setPopoverVisible(visible)
            }
            .frame(width: 0, height: 0)
        )
        .tint(Theme.accent)
        .onDisappear { m.setPopoverVisible(false) }
    }

    // MARK: - 顶部

    private var header: some View {
        HStack(spacing: 12) {
            BrandIcon().frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text("BetterScreen").font(.system(size: 18, weight: .bold, design: .rounded)).foregroundColor(Theme.ink)
                Text("让目光，专注一屏").font(.system(size: 11)).foregroundColor(Theme.mutedInk)
            }
            Spacer(minLength: 4)
            if m.displays.count > 1 {
                Menu {
                    ForEach(m.displays) { d in
                        Button((d.id == m.selected ? "✓ " : "") + d.name + (d.isBuiltin ? "（内建）" : "")) { m.select(d.id) }
                    }
                } label: {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Theme.ink)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("切换显示器")
            }
            RoundIconButton(systemName: "arrow.clockwise", size: 28, help: "刷新") { m.refresh() }
        }
    }

    private var tabBar: some View {
        HStack(spacing: 3) {
            ForEach(MenuTab.allCases, id: \.self) { t in
                let sel = t == tab
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) { tab = t }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: t.icon).font(.system(size: 13, weight: .medium))
                        Text(t.title).font(.system(size: 10.5, weight: sel ? .semibold : .regular)).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .foregroundColor(sel ? Theme.accent : Theme.mutedInk)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(sel ? Theme.accent.opacity(0.14) : Color.clear))
                    .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.cardFill))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.cardStroke, lineWidth: 1))
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Circle().fill(m.builtinState == .enabled ? Theme.sage : Theme.accent).frame(width: 6, height: 6)
            Text(m.statusLine).font(.system(size: 11)).foregroundColor(Theme.mutedInk).lineLimit(1)
            Spacer()
            RoundIconButton(systemName: "arrow.clockwise.circle", size: 28, help: "重新启动 BetterScreen") { m.restartApp() }
        }
    }

    // MARK: - 概览

    @ViewBuilder private var overviewTab: some View {
        previewCard
        remoteHeadlessCard
        Card("内建屏", icon: "laptopcomputer", trailing: m.builtinState.zh) {
            HStack(spacing: 8) {
                PillButton(title: "立即仅外屏", icon: "moon.zzz", selected: true,
                           enabled: m.canUseExternalOnly && !m.trialPending) { m.useExternalOnly() }
                PillButton(
                    title: m.headlessActive ? "退出无头并恢复" : (m.headlessRecoverable ? "恢复物理屏幕" : "临时恢复内屏"),
                    icon: "sun.max",
                    enabled: m.busyAction == nil
                ) { m.recoverDisplay() }
            }
            Text("登录后自动仅外屏，驱动更新无需重新确认。拔掉外屏时恢复内屏，接回后自动关闭。")
                .font(.system(size: 11)).foregroundColor(Theme.mutedInk).fixedSize(horizontal: false, vertical: true)
        }
        Card("自动仅外屏", icon: "bolt.shield") {
            Text(AutomaticDisplayPolicy.status)
                .font(.system(size: 12)).foregroundColor(Theme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                TagLabel(text: m.autoOn ? "自动模式已开启" : "本次临时恢复", color: m.autoOn ? Theme.accent : Theme.mutedInk)
                Spacer()
                Button("管理设置") { tab = .settings }.buttonStyle(.plain).font(.system(size: 11, weight: .medium)).foregroundColor(Theme.accent)
            }
        }
        brightnessCard(compact: true)
    }

    private var remoteHeadlessCard: some View {
        Card("远程与电源", subtitle: m.helperRunning ? "无头模式重启取消 · 合盖不休眠永久保留" : "适配 RustDesk 远控 · 无头模式重启自动取消", icon: "desktopcomputer",
             trailing: m.headlessActive ? "无头运行中" : (m.headlessRecoverable ? "待恢复屏幕" : nil)) {
            HStack(spacing: 8) {
                PillButton(
                    title: m.headlessActive ? "退出无头模式" : (m.headlessRecoverable ? "恢复物理屏幕" : "开启全黑无头"),
                    icon: m.headlessNeedsExit ? "eye" : "eye.slash",
                    selected: m.headlessNeedsExit,
                    enabled: m.canToggleHeadless
                ) { m.toggleHeadless() }
                PillButton(
                    title: m.lidSleepDisabled ? "合盖不休眠：开" : "合盖不休眠：关",
                    icon: m.lidSleepDisabled ? "bolt.circle.fill" : "powersleep",
                    selected: m.lidSleepDisabled,
                    enabled: m.busyAction == nil
                ) { m.setLidSleepDisabled(!m.lidSleepDisabled) }
            }
            HStack(spacing: 8) {
                PillButton(
                    title: m.keepAwakeOn ? "防空闲息屏：开" : "防空闲息屏：关",
                    icon: m.keepAwakeOn ? "sun.max.fill" : "moon",
                    selected: m.keepAwakeOn
                ) { m.setKeepAwake(!m.keepAwakeOn) }
            }
            if !m.helperRunning || m.helperNeedsUpdate {
                WideButton(
                    title: m.helperNeedsUpdate ? "更新免密管理员后台服务（开启持续防覆盖）" : "开启免密管理员服务（仅授权一次 · 重启保留）",
                    icon: "lock.shield"
                ) { m.installPrivilegedHelper() }
                    .disabled(m.busyAction != nil)
            } else {
                HStack(spacing: 6) {
                    TagLabel(text: "管理员后台免密", color: Theme.sage)
                    TagLabel(text: m.persistedLidSleepDisabled == true ? "合盖不休眠：永久防覆盖" : "合盖不休眠：已持久化关闭",
                             color: m.persistedLidSleepDisabled == true ? Theme.accent : Theme.mutedInk)
                    if m.helperReassertCount > 0 {
                        TagLabel(text: "已拦截重置 \(m.helperReassertCount) 次", color: Theme.warning)
                    }
                    Spacer()
                }
            }
            Text(m.headlessActive
                 ? "全黑无头运行中：实体屏已关闭，虚拟屏按原生分辨率输出并保持唤醒；点上方按钮、按快捷键、运行 betterscreen headless off 或重启 Mac 均可恢复。"
                 : (m.headlessRecoverable
                    ? "检测到未完成的无头状态（\(m.headlessSummary)）：请点击上方「恢复物理屏幕」、按快捷键、运行 betterscreen headless off 或重启 Mac 恢复实体屏幕。"
                    : (m.helperRunning
                       ? (m.helperNeedsUpdate
                          ? "当前管理员后台服务为旧版，建议点上方按钮更新至 \(PrivilegedHelper.protocolVersion)：升级为纯内核事件驱动（0 空闲定时唤醒），毫秒级拦截第三方重置。"
                          : "免密管理员服务已在后台运行：切换「合盖不休眠」免输密码，开启后关机重启自动恢复，并以纯内核事件驱动（0 空闲唤醒）实时拦截第三方软件或电源切换重置。")
                       : "开启无头模式将按内建屏原生分辨率创建虚拟屏并关闭全部实体屏；首次切换「合盖不休眠」或点击上方按钮授权一次后，后续永久免密、重启不失效且零功耗防第三方覆盖。")))
                .font(.system(size: 11)).foregroundColor(Theme.mutedInk).fixedSize(horizontal: false, vertical: true)
            HStack {
                TagLabel(
                    text: m.headlessHotKey.map { "快捷键：\($0.displayString)（\(m.headlessHotKeyDelay)s 自动生效）" } ?? "快捷键：未启用",
                    color: m.headlessHotKey != nil ? Theme.accent : Theme.mutedInk
                )
                Spacer()
                Button("修改快捷键") { tab = .settings }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Theme.accent)
            }
            Divider()
            HStack(spacing: 8) {
                TagLabel(
                    text: m.snugStatus.running
                        ? (m.snugStatus.connection == .idle ? "远控增强：待命中" : "远控增强：\(m.snugStatus.remoteName ?? m.snugStatus.connection.label)")
                        : (m.remoteEnhanceEnabled ? "远控增强：等待独立版退出" : "远控增强：已关闭"),
                    color: m.snugStatus.connection == .connected ? Theme.sage : (m.snugStatus.running ? Theme.accent : Theme.mutedInk)
                )
                Spacer()
                Button("管理远控屏 →") { withAnimation(.easeInOut(duration: 0.15)) { tab = .remote } }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Theme.accent)
            }
        }
    }

    private func updateBanner(_ release: ReleaseInfo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Theme.accent)
                Text("发现新版本 v\(release.version.description)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Theme.ink)
                Spacer(minLength: 4)
                Button("查看详情") { m.openReleaseNotes() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Theme.accent)
            }
            if m.isInstallingUpdate {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Theme.accent)
                    Text(m.updateInstallStage.isEmpty ? "正在更新…" : m.updateInstallStage)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Theme.mutedInk)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                HStack(spacing: 8) {
                    Text("当前 \(m.displayVersion) · SHA-256 与签名校验后原子替换")
                        .font(.system(size: 11))
                        .foregroundColor(Theme.mutedInk)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                }
                PillButton(
                    title: "立即更新",
                    icon: "arrow.down.circle",
                    selected: true,
                    enabled: m.busyAction == nil && !m.isInstallingUpdate
                ) { m.installAvailableUpdate() }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.accent.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.accent.opacity(0.32), lineWidth: 1))
    }

    private var trialBanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "clock.arrow.circlepath").foregroundColor(Theme.warning)
                Text("外屏显示正常吗？").font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ink)
                Spacer()
                Text("\(m.trialSeconds) 秒").font(.system(size: 16, weight: .bold, design: .rounded)).foregroundColor(Theme.warning).monospacedDigit()
            }
            Text("确认画面、鼠标和远控可用。超时将尝试恢复内屏。")
                .font(.system(size: 11)).foregroundColor(Theme.mutedInk)
            HStack {
                PillButton(title: "外屏正常，保留", icon: "checkmark", selected: true, enabled: m.busyAction == nil) { m.confirmDisable() }
                PillButton(title: "立即恢复", icon: "arrow.uturn.backward", enabled: m.busyAction == nil) { m.recoverDisplay() }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.warning.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.warning.opacity(0.30), lineWidth: 1))
    }

    private var previewCard: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 8) {
                Image(systemName: m.selectedIsBuiltin ? "laptopcomputer" : "display")
                    .foregroundColor(Theme.heroGlow)
                Text(m.selectedDisplay?.name ?? "未连接显示器").font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Spacer()
                if m.selectedDisplay?.isMain == true { TagLabel(text: "主显示器", color: Theme.heroInk) }
            }
            if let c = m.current {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(String(c.width)).font(.system(size: 34, weight: .semibold, design: .rounded))
                    Text("×").font(.system(size: 20, weight: .light)).opacity(0.55)
                    Text(String(c.height)).font(.system(size: 34, weight: .semibold, design: .rounded))
                }.monospacedDigit().minimumScaleFactor(0.8).lineLimit(1)
                HStack {
                    Label(ModeInfo.hzText(c.refreshRate), systemImage: "waveform.path").font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text(c.isHiDPI ? "HiDPI · 清晰显示" : "标准像素显示").font(.system(size: 11)).opacity(0.78)
                }
            } else {
                Text("等待显示器连接").font(.system(size: 22, weight: .semibold))
                Text("连接后即可查看画面与显示设置").font(.system(size: 12)).opacity(0.78)
            }
        }
        .foregroundColor(Theme.heroInk)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack(alignment: .topTrailing) {
                LinearGradient(colors: [Theme.heroTop, Theme.heroBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Theme.heroGlow.opacity(0.24), Theme.heroGlow.opacity(0.08), Color.clear],
                            center: .center,
                            startRadius: 8,
                            endRadius: 105
                        )
                    )
                    .frame(width: 210, height: 210)
                    .offset(x: 68, y: -68)
                Circle().strokeBorder(Theme.heroInk.opacity(0.09), lineWidth: 1).frame(width: 220, height: 220).offset(x: 70, y: -80)
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Theme.heroInk.opacity(0.08), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func previewDetail(_ c: ModeInfo) -> String {
        let hz = ModeInfo.hzText(c.refreshRate).replacingOccurrences(of: "Hz", with: " Hz")
        return c.isHiDPI ? "HiDPI · 渲染 \(c.pixelWidth)×\(c.pixelHeight) · \(hz)" : "非 HiDPI · \(hz)"
    }

    // MARK: - 远控

    @ViewBuilder private var remoteTab: some View {
        remoteEngineCard
        remoteScreensCard
        remoteTouchCard
        remoteLinkCard
    }

    private var remoteEngineCard: some View {
        let s = m.snugStatus
        let statusTag: String = {
            if !m.remoteEnhanceEnabled { return "已关闭" }
            if s.standaloneSnugRunning { return "冲突：独立版运行中" }
            if !s.running { return "未启动" }
            if let remote = s.remoteName, s.connection != .idle { return "\(s.connection.label) · \(remote)" }
            return s.connection.label
        }()
        return Card(
            "远控触屏增强",
            subtitle: "手机/平板远程时自动建立专属屏、铺满窗口并映射触控手势",
            icon: "ipad.and.iphone",
            trailing: statusTag
        ) {
            Toggle(isOn: Binding(get: { m.remoteEnhanceEnabled }, set: { m.setRemoteEnhanceEnabled($0) })) {
                toggleLabel("启用远控触屏增强", "支持 RustDesk（自建）、UU远程、CrossDesk、连连控；关闭后 0 后台唤醒")
            }
            .toggleStyle(.switch)
            .tint(Theme.accent)
            .disabled(s.stopping)

            if m.remoteEnhanceEnabled && s.standaloneSnugRunning {
                VStack(alignment: .leading, spacing: 8) {
                    Text("检测到独立版远控虚拟屏助手正在运行，为避免虚拟屏冲突，内置引擎已暂停接管。")
                        .font(.system(size: 11))
                        .foregroundColor(Theme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                    PillButton(title: "退出独立版并由 BetterScreen 接管", icon: "arrow.triangle.2.circlepath", selected: true) {
                        m.quitStandaloneSnugAndStart()
                    }
                }
            } else if m.remoteEnhanceEnabled && !s.accessibilityTrusted {
                VStack(alignment: .leading, spacing: 8) {
                    Text("缺少辅助功能权限（macOS 27 系统设置中名为「设备控制和数据访问」），暂时无法铺满窗口与转换单指滚动手势。若开关已是打开状态仍未生效，因更新导致旧签名记录失效，请先点「重置旧记录」再重新勾选。")
                        .font(.system(size: 11))
                        .foregroundColor(Theme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        PillButton(title: "打开权限引导", icon: "hand.raised", selected: true) {
                            m.openSnugWelcome()
                        }
                        PillButton(title: "重置旧记录", icon: "arrow.counterclockwise") {
                            m.resetSnugAccessibilityRecord()
                        }
                    }
                }
            } else if s.running {
                HStack(spacing: 6) {
                    TagLabel(text: s.accessibilityTrusted ? "权限已就绪" : "待授权", color: s.accessibilityTrusted ? Theme.sage : Theme.warning)
                    if s.hasActiveVirtualScreens {
                        TagLabel(text: "虚拟屏在线", color: Theme.accent)
                    }
                    if let unseen = s.screensUnseenByName {
                        TagLabel(text: "请重连 \(unseen)", color: Theme.warning)
                    }
                    if s.gesturesFailed {
                        TagLabel(text: "手势监听异常", color: Theme.warning)
                    }
                    Spacer()
                }
            }
        }
    }

    private var remoteScreensCard: some View {
        let s = m.snugStatus
        return Card(
            "专属虚拟屏",
            subtitle: s.running ? "已加载专属虚拟屏配置" : "开启远控增强后自动加载屏幕配置",
            icon: "rectangle.on.rectangle",
            trailing: s.screens.isEmpty ? nil : "\(s.screens.filter(\.enabled).count)/\(s.screens.count) 启用"
        ) {
            if s.screens.isEmpty {
                Text(m.remoteEnhanceEnabled ? "尚未添加手机/平板专属屏，点击下方「屏幕与触控详细设置…」即可从 785+ 机型中添加。" : "开启上方「远控触屏增强」后可在此管理手机/平板专属虚拟屏。")
                    .font(.system(size: 11))
                    .foregroundColor(Theme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(s.screens) { screen in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(screen.name)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(Theme.ink)
                                        .lineLimit(1)
                                    if screen.watching {
                                        TagLabel(text: "在看", color: Theme.sage)
                                    } else if screen.online {
                                        TagLabel(text: "在线", color: Theme.accent)
                                    }
                                    if screen.isMainScreen {
                                        TagLabel(text: "主屏", color: Theme.sand)
                                    }
                                }
                                Text("\(screen.summary) · \(screen.behaviorTitle) · 适配 \(screen.fitRemoteName)")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(Theme.mutedInk)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Toggle("", isOn: Binding(
                                get: { screen.enabled },
                                set: { m.setSnugScreenEnabled(screen.id, $0) }
                            ))
                            .labelsHidden()
                            .accessibilityLabel("启用 \(screen.name)")
                            .toggleStyle(.switch)
                            .tint(Theme.accent)
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                PillButton(title: "屏幕与触控详细设置…", icon: "slider.horizontal.3", selected: true, enabled: m.remoteEnhanceEnabled && s.running) {
                    m.openSnugSettings()
                }
                PillButton(title: "使用引导", icon: "sparkles", enabled: m.remoteEnhanceEnabled && s.running) {
                    m.openSnugWelcome()
                }
            }
        }
    }

    private var remoteTouchCard: some View {
        let s = m.snugStatus
        return Card("触控与防打扰", icon: "hand.point.up.left") {
            Toggle(isOn: Binding(get: { s.gesturesEnabled }, set: { m.setSnugGestures($0) })) {
                toggleLabel("触屏手势映射", "单指滑动滚动 · 长按右键（仅作用于触摸模式屏幕）")
            }
            .toggleStyle(.switch)
            .tint(Theme.accent)
            .disabled(!s.running)

            Toggle(isOn: Binding(get: { s.keepDockOff }, set: { m.setSnugKeepDockOff($0) })) {
                toggleLabel("程序坞不移入远控屏幕", "程序坞保留在本机屏幕（设为主屏的远控屏除外）")
            }
            .toggleStyle(.switch)
            .tint(Theme.accent)
            .disabled(!s.running)

            Toggle(isOn: Binding(get: { s.screenshotEnabled }, set: { m.setSnugScreenshot($0) })) {
                toggleLabel("底部相机截图键", "截取当前铺满窗口原画到 Mac 剪贴板（需录屏权限）")
            }
            .toggleStyle(.switch)
            .tint(Theme.accent)
            .disabled(!s.running)

            if s.connection == .reconnecting {
                WideButton(title: "立即结束本次远程并撤回虚拟屏", icon: "xmark.circle") {
                    m.endSnugSessionNow()
                }
            }
        }
    }

    private var remoteLinkCard: some View {
        Card("与全黑无头 / 电源联动", subtitle: "远控虚拟屏已纳入 BetterScreen 安全白名单，不会误触发仅外屏", icon: "bolt.shield") {
            HStack(spacing: 8) {
                PillButton(
                    title: m.headlessActive ? "退出无头模式" : (m.headlessRecoverable ? "恢复物理屏幕" : "开启全黑无头"),
                    icon: m.headlessNeedsExit ? "eye" : "eye.slash",
                    selected: m.headlessNeedsExit,
                    enabled: m.canToggleHeadless
                ) { m.toggleHeadless() }
                PillButton(
                    title: m.lidSleepDisabled ? "合盖不休眠：开" : "合盖不休眠：关",
                    icon: m.lidSleepDisabled ? "bolt.circle.fill" : "powersleep",
                    selected: m.lidSleepDisabled,
                    enabled: m.busyAction == nil
                ) { m.setLidSleepDisabled(!m.lidSleepDisabled) }
            }
            Text("RustDesk 手机端提示：连接后在工具栏手形图标切换为「触屏模式」，再在显示器菜单选最后一个序号即可进入专属远控屏。")
                .font(.system(size: 11))
                .foregroundColor(Theme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 画面

    @ViewBuilder private var pictureTab: some View {
        scenesCard
        brightnessCard(compact: false)
        Card {
            ValueSlider(title: "色温", caption: "向右更暖，减少蓝光", icon: "thermometer.medium",
                        valueText: tempText, value: m.light.temperature,
                        leftLabel: "冷", rightLabel: "暖") { m.setTemperature($0) }
            PillGrid(items: SoftwareLight.temperaturePresets, columns: 3) { p in
                PillButton(title: p.name, selected: m.light.temperature == p.value) { m.setTemperature(p.value) }
            }
        }
        WideButton(title: "恢复软件调整", icon: "arrow.counterclockwise") { m.resetLight() }
        Text("软件调光通过 gamma 实现，不改变显示器背光；需保持本 App 运行。")
            .font(.system(size: 11)).foregroundColor(Theme.mutedInk).fixedSize(horizontal: false, vertical: true)
    }

    private var tempText: String {
        let t = m.light.temperature
        return t < 40 ? "偏冷" : (t > 60 ? "偏暖" : "标准")
    }

    private var scenesCard: some View {
        Card("场景", icon: "sparkles", trailing: m.light.scene.map { "当前：\($0.zh)" } ?? "自定义") {
            PillGrid(items: LightScene.allCases, columns: 4) { sc in
                PillButton(title: sc.zh, icon: sc.symbol, selected: m.light.scene == sc, vertical: true) { m.applyScene(sc) }
            }
        }
    }

    private func brightnessCard(compact: Bool) -> some View {
        Card {
            ValueSlider(title: "软件调光", caption: compact ? "Gamma 软件压暗" : "在硬件亮度基础上再压暗（低于 \(SoftwareLight.minEffective)% 按 \(SoftwareLight.minEffective)% 处理）",
                        icon: "sun.min", valueText: "\(m.light.brightness)%", value: m.light.brightness) { m.setBrightness($0) }
        }
    }

    // MARK: - 分辨率

    @ViewBuilder private var resolutionTab: some View {
        if m.selectedIsBuiltin {
            Card("提示", icon: "info.circle") {
                Text("请在右上角切换到外接显示器。").font(.system(size: 12)).foregroundColor(Theme.mutedInk)
            }
        }
        refreshCard
        resolutionListCard
        hidpiCard
    }

    private var refreshCard: some View {
        Card("刷新率", icon: "speedometer", trailing: m.current.map { "\($0.width) × \($0.height)" }) {
            if let g = m.currentGroup, !g.modes.isEmpty {
                PillGrid(items: g.modes, columns: 4) { mode in
                    PillButton(title: ModeInfo.hzText(mode.refreshRate).replacingOccurrences(of: "Hz", with: " Hz"),
                               selected: mode.id == m.current?.id,
                               enabled: m.busyAction == nil) {
                        if mode.id != m.current?.id { m.apply(mode) }
                    }
                }
                if g.modes.count == 1 {
                    Text("当前分辨率只有一个刷新率").font(.system(size: 11)).foregroundColor(Theme.mutedInk)
                }
            } else {
                Text("无法读取刷新率").font(.system(size: 11)).foregroundColor(Theme.mutedInk)
            }
        }
    }

    private var resolutionListCard: some View {
        let rows = m.visibleScales
        let title = m.hasHiDPI ? (m.showAllScales ? "全部分辨率" : "HiDPI（清晰）") : "普通分辨率"
        let sub = m.hasHiDPI
            ? (m.showAllScales ? "包含 HiDPI 与普通分辨率；以读回结果为准" : "看起来像（另含原生分辨率）")
            : "仅列出系统上报模式，不保证切换生效；以读回结果为准"
        return Card(title, subtitle: sub, icon: "plus.magnifyingglass", trailing: "\(rows.count) 种") {
            ScrollView(.vertical, showsIndicators: rows.count > 7) {
                VStack(spacing: 2) {
                    ForEach(rows) { o in resolutionRow(o) }
                }
            }
            .frame(height: min(CGFloat(rows.count) * 36, 260))
            if m.hasHiddenNonHiDPI {
                Button(m.showAllScales ? "仅显示 HiDPI 与原生" : "显示全部普通分辨率（共 \(m.allScales.count) 种）") {
                    m.showAllScales.toggle()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(Theme.accent)
            }
        }
    }

    private func resolutionRow(_ o: ScaleOption) -> some View {
        let isCur = m.isCurrentScale(o)
        let isNative = o.width == m.native.width && o.height == m.native.height && !o.hiDPI
        return Button {
            if !isCur { m.applyScale(o) }
        } label: {
            HStack(spacing: 8) {
                (Text("看起来像 ").foregroundColor(Theme.mutedInk).font(.system(size: 11))
                 + Text("\(o.width) × \(o.height)").foregroundColor(Theme.ink).font(.system(size: 13, weight: isCur ? .semibold : .medium)))
                    .monospacedDigit()
                Spacer(minLength: 4)
                Text(isNative ? "原生" : "\(o.percent)%").font(.system(size: 11)).foregroundColor(Theme.mutedInk).monospacedDigit()
                TagLabel(text: o.hiDPI ? "清晰" : "普通", color: o.hiDPI ? Theme.sage : Theme.mutedInk)
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                    .foregroundColor(Theme.accent).opacity(isCur ? 1 : 0)
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(isCur ? Theme.accent.opacity(0.14) : Color.clear))
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(m.busyAction != nil)
        .opacity(m.busyAction == nil ? 1 : 0.55)
    }

    private var hidpiCard: some View {
        Card("HiDPI 覆盖文件", subtitle: m.hidpiInstalled ? "已安装" : "未安装", icon: "wand.and.stars") {
            HStack(spacing: 8) {
                PillButton(title: m.hidpiInstalled ? "重新写入" : "启用 HiDPI", icon: "plus.circle",
                           enabled: !m.selectedIsBuiltin && m.busyAction == nil) { m.installHiDPI() }
                PillButton(title: "移除", icon: "trash", enabled: m.hidpiInstalled && !m.selectedIsBuiltin && m.busyAction == nil) { m.removeHiDPI() }
            }
            Text(m.helperRunning
                 ? "免密管理员服务运行中，写入/移除无需再输密码；重新插拔显示器或注销/重启后生效。"
                 : "需要管理员密码，重新插拔显示器或注销/重启后生效。部分显示器或驱动可能不识别高于原生的 HiDPI 档位。")
                .font(.system(size: 11)).foregroundColor(Theme.mutedInk).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 设置

    @ViewBuilder private var settingsTab: some View {
        textSizeCard
        Card("自动仅外屏", icon: "bolt.fill", trailing: "持续开启") {
            Text("登录后自动运行，外屏连接稳定后关闭内屏。驱动更新、重新登录和外屏重连均无需点击确认。")
                .font(.system(size: 12)).foregroundColor(Theme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
            Rectangle().fill(Theme.cardStroke).frame(height: 1)
            infoRow("登录时启动", m.loginOn ? "已开启" : "正在设置")
            infoRow("自动切换", m.autoOn ? "已开启" : "本次临时恢复内屏")
            if !m.autoOn {
                WideButton(title: "恢复自动仅外屏", icon: "display") { m.setAuto(true) }
            }
        }
        Card("免密管理员后台服务", subtitle: "开机以 root 权限守护「合盖不休眠」，切换设置免输密码", icon: "lock.shield",
             trailing: m.helperRunning ? (m.helperNeedsUpdate ? "需更新" : "运行中") : "未安装") {
            VStack(alignment: .leading, spacing: 6) {
                infoRow("后台服务状态", m.helperStatusText)
                infoRow("合盖不休眠持久化", m.lidSleepPersistenceText)
            }
            HStack(spacing: 8) {
                if !m.helperRunning || m.helperNeedsUpdate {
                    PillButton(
                        title: m.helperNeedsUpdate ? "更新后台服务" : "安装服务（授权一次）",
                        icon: "checkmark.shield",
                        selected: true,
                        enabled: m.busyAction == nil
                    ) { m.installPrivilegedHelper() }
                }
                if m.helperInstalled || m.helperRunning {
                    PillButton(
                        title: "卸载后台服务",
                        icon: "trash",
                        enabled: m.busyAction == nil
                    ) { m.uninstallPrivilegedHelper() }
                }
            }
            Text("系统 LaunchDaemon（root）在开机时自动重新应用「合盖不休眠」，并以纯内核事件驱动（监听 powerd 偏好与供电事件，0 空闲定时唤醒）即时拦截第三方软件重置；后续切换合盖不休眠与 HiDPI 均免输密码。")
                .font(.system(size: 11)).foregroundColor(Theme.mutedInk).fixedSize(horizontal: false, vertical: true)
        }
        Card("无头模式快捷键", subtitle: "按下弹出确认窗，倒计时结束未取消将自动开启/退出无头模式", icon: "keyboard",
             trailing: m.headlessHotKey?.displayString ?? "已停用") {
            HotKeyRecorderView(
                shortcut: m.headlessHotKey,
                onRecord: { m.setHeadlessHotKey($0) },
                onInvalid: { m.message = $0 }
            )
            HStack(spacing: 8) {
                PillButton(title: "恢复默认 (\(HotKeyShortcut.defaultHeadless.displayString))", icon: "arrow.counterclockwise") {
                    m.setHeadlessHotKey(.defaultHeadless)
                }
                PillButton(title: "停用快捷键", icon: "nosign", enabled: m.headlessHotKey != nil) {
                    m.setHeadlessHotKey(nil)
                }
            }
            Rectangle().fill(Theme.cardStroke).frame(height: 1)
            HStack {
                Text("弹窗自动生效等待").font(.system(size: 12)).foregroundColor(Theme.mutedInk)
                Spacer()
                Text("\(m.headlessHotKeyDelay) 秒").font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.ink).monospacedDigit()
            }
            PillGrid(items: [3, 5, 8, 10], columns: 4) { sec in
                PillButton(title: "\(sec) 秒", selected: m.headlessHotKeyDelay == sec) {
                    m.setHeadlessHotKeyDelay(sec)
                }
            }
            Text("基于系统全局热键，无需辅助功能权限；弹窗出现时按 Esc 或点击「取消」即可阻止切换。")
                .font(.system(size: 11)).foregroundColor(Theme.mutedInk).fixedSize(horizontal: false, vertical: true)
        }
        Card("远程与电源状态", icon: "terminal") {
            VStack(alignment: .leading, spacing: 6) {
                infoRow("无头模式", m.headlessSummary)
                infoRow("合盖不休眠", m.lidSleepDisabled ? "已开启 (SleepDisabled = 1)" : "未开启 (SleepDisabled = 0)")
                infoRow("持久化守护", m.helperRunning ? "已开启（重启保留 · 免密）" : "未安装后台服务")
                infoRow("当前供电", m.powerSource.zh)
                infoRow("防空闲息屏", m.keepAwakeOn ? "已开启（手动）" : (m.headlessActive ? "已开启（无头联动）" : "未开启"))
                infoRow("虚拟屏接口", VirtualDisplay.isAvailable ? "可用（CGVirtualDisplay）" : "不可用")
            }
            Text("终端命令：betterscreen headless on|off · betterscreen nosleep on|off · betterscreen allowsleep · betterscreen helper status")
                .font(.system(size: 11)).foregroundColor(Theme.mutedInk).fixedSize(horizontal: false, vertical: true)
        }
        Card("最近自动操作", icon: "clock.arrow.circlepath") {
            Text(m.lastAuto.isEmpty ? "暂无" : m.lastAuto)
                .font(.system(size: 12)).foregroundColor(Theme.mutedInk).fixedSize(horizontal: false, vertical: true)
        }
        Card("显示器", icon: "display.2", trailing: "\(m.displays.count) 台") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(m.displays) { d in
                    HStack(spacing: 6) {
                        Image(systemName: d.isVirtual ? "rectangle.dashed" : (d.isBuiltin ? "laptopcomputer" : "display")).foregroundColor(Theme.mutedInk).frame(width: 16)
                        Text(d.name).font(.system(size: 12, weight: .medium)).foregroundColor(Theme.ink).lineLimit(1)
                        Spacer(minLength: 4)
                        Text("ID \(String(d.id))").font(.system(size: 10)).foregroundColor(Theme.mutedInk).monospacedDigit()
                        if d.isVirtual { TagLabel(text: "虚拟屏", color: Theme.sand) }
                        if d.isMain { TagLabel(text: "主屏", color: Theme.accent) }
                    }
                }
            }
        }
        softwareUpdateCard
        Card("关于", icon: "info.circle") {
            VStack(alignment: .leading, spacing: 4) {
                infoRow("版本", m.version)
                infoRow("架构", m.architectureLabel)
                infoRow("系统", ProcessInfo.processInfo.operatingSystemVersionString)
                infoRow("关闭内建屏接口", DisplayManager.privateDisableAvailable ? "可用（SkyLight）" : "不可用")
            }
            Divider()
            VStack(alignment: .leading, spacing: 3) {
                Text("第三方开源版权声明")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Theme.ink)
                Text("远程显示与触控模块基于开源项目 Snug（MIT License），原作者版权所有：© 2026 AoyamaShou · © 2026 zephyr4123")
                    .font(.system(size: 10.5))
                    .foregroundColor(Theme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var softwareUpdateCard: some View {
        Card(
            "软件更新",
            subtitle: "通过 GitHub Releases 校验 SHA-256 与代码签名后安全替换",
            icon: "arrow.triangle.2.circlepath",
            trailing: m.availableUpdate.map { "v\($0.version)" } ?? (m.isCheckingUpdate ? "检查中" : nil)
        ) {
            VStack(alignment: .leading, spacing: 6) {
                infoRow("版本状态", m.displayUpdateStatus)
            }
            HStack(spacing: 8) {
                PillButton(
                    title: m.autoCheckUpdates ? "启动时自动检查 GitHub 更新：开" : "启动时自动检查 GitHub 更新：关",
                    icon: m.autoCheckUpdates ? "checkmark.circle.fill" : "circle",
                    selected: m.autoCheckUpdates
                ) { m.setAutoCheckUpdates(!m.autoCheckUpdates) }
            }
            HStack(spacing: 8) {
                PillButton(
                    title: m.isCheckingUpdate ? "正在检查…" : "检查更新",
                    icon: "arrow.clockwise",
                    enabled: !m.isCheckingUpdate && !m.isInstallingUpdate
                ) { m.checkForUpdates(manual: true) }
                if let release = m.availableUpdate {
                    PillButton(
                        title: m.isInstallingUpdate ? "正在更新…" : "一键更新至 v\(release.version)",
                        icon: "arrow.down.circle",
                        selected: true,
                        enabled: m.busyAction == nil && !m.isInstallingUpdate
                    ) { m.installAvailableUpdate() }
                }
            }
            if m.isInstallingUpdate && !m.updateInstallStage.isEmpty {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Theme.accent)
                    Text(m.updateInstallStage)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Theme.mutedInk)
                }
            }
            HStack {
                Text("仅在启动后延迟检查一次，零后台轮询。")
                    .font(.system(size: 11))
                    .foregroundColor(Theme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button("发布说明") { m.openReleaseNotes() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Theme.accent)
            }
        }
    }

    private var textSizeCard: some View {
        Card("文字大小", subtitle: "对应 系统设置 → 辅助功能 → 显示 → 文字大小（全局）", icon: "textformat.size",
             trailing: TextSize.option(for: m.textSizeGlobal).map { $0.title } ?? m.textSizeGlobal) {
            PillGrid(items: TextSizeOption.curated, columns: 5) { o in
                PillButton(title: o.title, selected: m.textSizeGlobal == o.rawValue) {
                    if m.textSizeGlobal != o.rawValue { m.setTextSize(o.rawValue) }
                }
                .help("\(o.rawValue) · 约 \(o.pointLabel)")
            }
            WideButton(title: "在系统设置中打开", icon: "gearshape") { m.openTextSizeSettings() }
            Text("写入后访达/邮件等支持的 App 会跟进；部分软件要重新打开")
                .font(.system(size: 11)).foregroundColor(Theme.mutedInk).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func toggleLabel(_ title: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ink)
            Text(sub).font(.system(size: 11)).foregroundColor(Theme.mutedInk)
        }
    }

    private func infoRow(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).font(.system(size: 12)).foregroundColor(Theme.mutedInk)
            Spacer()
            Text(v).font(.system(size: 12)).foregroundColor(Theme.ink).lineLimit(1)
        }
    }
}

/// 监听 MenuBarExtra(.window) 实际宿主窗口可见性，避免 SwiftUI .onAppear/.onDisappear 在 orderOut 复用宿主视图时失准
private struct WindowVisibilityBridge: NSViewRepresentable {
    let onVisibilityChange: (Bool) -> Void

    func makeNSView(context: Context) -> VisibilityTrackingView {
        let view = VisibilityTrackingView()
        view.onVisibilityChange = onVisibilityChange
        return view
    }

    func updateNSView(_ nsView: VisibilityTrackingView, context: Context) {
        nsView.onVisibilityChange = onVisibilityChange
    }
}

private final class VisibilityTrackingView: NSView {
    var onVisibilityChange: ((Bool) -> Void)?
    private weak var observedWindow: NSWindow?
    private nonisolated(unsafe) var tokens: [NSObjectProtocol] = []
    private var lastDelivered: Bool?
    private var pendingVisible: Bool?
    private var scheduledDelivery = false

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            detachObservers()
            report(false)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        attach(to: window)
    }

    deinit {
        for token in tokens {
            NotificationCenter.default.removeObserver(token)
        }
    }

    private func detachObservers() {
        for token in tokens {
            NotificationCenter.default.removeObserver(token)
        }
        tokens.removeAll()
        observedWindow = nil
    }

    private func attach(to win: NSWindow?) {
        if win === observedWindow {
            evaluateVisibility()
            return
        }
        detachObservers()
        guard let win else {
            report(false)
            return
        }
        observedWindow = win
        let nc = NotificationCenter.default
        tokens.append(
            nc.addObserver(forName: NSWindow.didBecomeKeyNotification, object: win, queue: .main) { [weak self, weak win] _ in
                Task { @MainActor [weak self, weak win] in
                    guard let self, let win, self.window === win else { return }
                    self.report(win.isVisible)
                }
            }
        )
        tokens.append(
            nc.addObserver(forName: NSWindow.didResignKeyNotification, object: win, queue: .main) { [weak self, weak win] _ in
                Task { @MainActor [weak self, weak win] in
                    guard let self, let win, self.window === win else { return }
                    self.report(Self.isWindowVisible(win))
                    DispatchQueue.main.async { [weak self, weak win] in
                        guard let self, let win, self.window === win else { return }
                        self.report(Self.isWindowVisible(win))
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self, weak win] in
                        guard let self, let win, self.window === win else { return }
                        self.report(Self.isWindowVisible(win))
                    }
                }
            }
        )
        tokens.append(
            nc.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: win, queue: .main) { [weak self, weak win] _ in
                Task { @MainActor [weak self, weak win] in
                    guard let self, let win, self.window === win else { return }
                    self.report(Self.isWindowVisible(win))
                }
            }
        )
        tokens.append(
            nc.addObserver(forName: NSWindow.willCloseNotification, object: win, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.report(false)
                }
            }
        )
        evaluateVisibility()
        DispatchQueue.main.async { [weak self, weak win] in
            guard let self, let win, self.window === win else { return }
            self.evaluateVisibility()
        }
    }

    private func evaluateVisibility() {
        guard let win = window else {
            report(false)
            return
        }
        report(Self.isWindowVisible(win))
    }

    private static func isWindowVisible(_ win: NSWindow) -> Bool {
        win.isVisible && (win.isKeyWindow || win.occlusionState.contains(.visible))
    }

    private func report(_ visible: Bool) {
        pendingVisible = visible
        guard !scheduledDelivery else { return }
        scheduledDelivery = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.scheduledDelivery = false
            guard let target = self.pendingVisible, self.lastDelivered != target else { return }
            self.lastDelivered = target
            self.onVisibilityChange?(target)
        }
    }
}
