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
        switch self {
        case .day: return "sun.max"
        case .read: return "book"
        case .movie: return "film"
        case .night: return "moon"
        }
    }
}

struct MenuView: View {
    @Environment(\.colorScheme) private var systemColorScheme
    @ObservedObject var m: Model
    @State var tab: MenuTab = .overview

    private var theme: ThemePalette {
        ThemePalette.resolved(
            appearance: m.appearance,
            dayPreset: m.dayThemePreset,
            nightPreset: m.nightThemePreset,
            systemColorScheme: systemColorScheme
        )
    }

    var body: some View {
        let palette = theme
        VStack(alignment: .leading, spacing: 14) {
            header(palette)
            tabBar(palette)
            if let release = m.availableUpdate { updateBanner(release, palette) }
            AutoHeightScroll(maxHeight: Theme.scrollMaxHeight) {
                VStack(alignment: .leading, spacing: 12) {
                    switch tab {
                    case .overview: overviewTab(palette)
                    case .remote: remoteTab(palette)
                    case .picture: pictureTab(palette)
                    case .resolution: resolutionTab(palette)
                    case .settings: settingsTab(palette)
                    }
                }
                .padding(.bottom, 2)
            }
            if m.trialPending { trialBanner(palette) }
            if !m.message.isEmpty && !m.trialPending {
                Text(m.message)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(palette.mutedInk)
                    .lineSpacing(2)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                            .fill(palette.cardFill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                            .strokeBorder(palette.cardStroke, lineWidth: Theme.borderWidth)
                    )
            }
            footer(palette)
        }
        .foregroundColor(palette.ink)
        .padding(18)
        .frame(width: Theme.popoverWidth)
        .background(palette.windowBg)
        .background(
            WindowVisibilityBridge(appearance: m.nsAppearance) { visible in
                m.setPopoverVisible(visible)
            }
            .frame(width: 0, height: 0)
        )
        .tint(palette.accent)
        .environment(\.theme, palette)
        .environment(\.colorScheme, palette.isDark ? .dark : .light)
        .preferredColorScheme(m.preferredColorScheme)
        .onDisappear { m.setPopoverVisible(false) }
    }

    // MARK: - 顶部

    private func header(_ palette: ThemePalette) -> some View {
        HStack(alignment: .center, spacing: 12) {
            BrandIcon().frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text("BetterScreen")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundColor(palette.ink)
                    .lineLimit(1)
                Text("让目光，专注一屏")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(palette.mutedInk)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                if m.displays.count > 1 {
                    Menu {
                        ForEach(m.displays) { d in
                            Button((d.id == m.selected ? "✓ " : "") + d.name + (d.isBuiltin ? "（内建）" : "")) {
                                m.select(d.id)
                            }
                        }
                    } label: {
                        RoundIconLabel(systemName: "chevron.up.chevron.down", size: 32)
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .frame(width: 32, height: 32)
                    .fixedSize()
                    .accessibilityLabel("切换显示器")
                    .help("切换显示器（当前：\(m.selectedDisplay?.name ?? "未连接")）")
                }
                RoundIconButton(
                    systemName: m.appearance.icon,
                    size: 32,
                    help: "外观主题：\(m.appearance.title)（点击切换至\(m.appearance.next.title)）"
                ) {
                    m.cycleAppearance()
                }
                RoundIconButton(systemName: "arrow.clockwise", size: 32, help: "刷新") {
                    m.refresh()
                }
            }
        }
    }

    private func tabBar(_ palette: ThemePalette) -> some View {
        HStack(spacing: 4) {
            ForEach(MenuTab.allCases, id: \.self) { t in
                TabItemButton(tab: t, selected: t == tab) {
                    withAnimation(.easeInOut(duration: 0.15)) { tab = t }
                }
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(palette.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(palette.cardStroke, lineWidth: Theme.borderWidth)
        )
    }

    private func footer(_ palette: ThemePalette) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Circle()
                .fill(m.builtinState == .enabled ? palette.sage : palette.accent)
                .frame(width: 8, height: 8)
            Text(m.statusLine)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(palette.mutedInk)
                .lineLimit(1)
                .minimumScaleFactor(0.9)
            Spacer(minLength: 8)
            RoundIconButton(systemName: "arrow.clockwise.circle", size: 32, help: "重新启动 BetterScreen") {
                m.restartApp()
            }
        }
    }

    // MARK: - 概览

    @ViewBuilder private func overviewTab(_ palette: ThemePalette) -> some View {
        previewCard(palette)
        remoteHeadlessCard(palette)
        Card("内建屏", icon: "laptopcomputer", trailing: m.builtinState.zh) {
            ActionPair {
                PillButton(
                    title: "立即仅外屏",
                    icon: "moon.zzz",
                    selected: true,
                    enabled: m.canUseExternalOnly && !m.trialPending
                ) {
                    m.useExternalOnly()
                }
            } trailing: {
                PillButton(
                    title: m.headlessActive ? "退出无头并恢复" : (m.headlessRecoverable ? "恢复物理屏幕" : "临时恢复内屏"),
                    icon: "sun.max",
                    enabled: m.busyAction == nil
                ) {
                    m.recoverDisplay()
                }
            }
            captionText("登录后自动仅外屏，驱动更新无需重新确认。拔掉外屏时恢复内屏，接回后自动关闭。", palette)
        }
        Card("自动仅外屏", icon: "bolt.shield") {
            Text(AutomaticDisplayPolicy.status)
                .font(.system(size: 13))
                .foregroundColor(palette.mutedInk)
                .lineSpacing(2.5)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .center, spacing: 8) {
                TagLabel(text: m.autoOn ? "自动模式已开启" : "本次临时恢复", color: m.autoOn ? palette.accent : palette.mutedInk)
                Spacer(minLength: 8)
                inlineLinkButton("管理设置", palette) { tab = .settings }
            }
        }
        brightnessCard(compact: true)
    }

    private func remoteHeadlessCard(_ palette: ThemePalette) -> some View {
        Card(
            "远程与电源",
            subtitle: m.helperRunning ? "无头模式重启取消 · 合盖不休眠永久保留" : "适配 RustDesk 远控 · 无头模式重启自动取消",
            icon: "desktopcomputer",
            trailing: m.headlessActive ? "无头运行中" : (m.headlessRecoverable ? "待恢复屏幕" : nil)
        ) {
            WideButton(
                title: m.headlessActive ? "退出无头模式" : (m.headlessRecoverable ? "恢复物理屏幕" : "开启全黑无头"),
                icon: m.headlessNeedsExit ? "eye" : "eye.slash",
                prominent: m.headlessNeedsExit,
                enabled: m.canToggleHeadless
            ) {
                m.toggleHeadless()
            }
            ActionPair {
                PillButton(
                    title: m.lidSleepDisabled ? "合盖不休眠：开" : "合盖不休眠：关",
                    icon: m.lidSleepDisabled ? "bolt.circle.fill" : "powersleep",
                    selected: m.lidSleepDisabled,
                    enabled: m.busyAction == nil
                ) {
                    m.setLidSleepDisabled(!m.lidSleepDisabled)
                }
            } trailing: {
                PillButton(
                    title: m.keepAwakeOn ? "防空闲息屏：开" : "防空闲息屏：关",
                    icon: m.keepAwakeOn ? "sun.max.fill" : "moon",
                    selected: m.keepAwakeOn
                ) {
                    m.setKeepAwake(!m.keepAwakeOn)
                }
            }
            if !m.helperRunning || m.helperNeedsUpdate {
                WideButton(
                    title: m.helperNeedsUpdate ? "更新免密管理员后台服务（开启持续防覆盖）" : "开启免密管理员服务（仅授权一次 · 重启保留）",
                    icon: "lock.shield",
                    enabled: m.busyAction == nil
                ) {
                    m.installPrivilegedHelper()
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        TagLabel(text: "管理员后台免密", color: palette.sage)
                        TagLabel(
                            text: m.persistedLidSleepDisabled == true ? "合盖不休眠：永久防覆盖" : "合盖不休眠：已持久化关闭",
                            color: m.persistedLidSleepDisabled == true ? palette.accent : palette.mutedInk
                        )
                        Spacer(minLength: 4)
                    }
                    if m.helperReassertCount > 0 {
                        TagLabel(text: "已拦截第三方重置 \(m.helperReassertCount) 次", color: palette.warning)
                    }
                }
            }
            captionText(
                m.headlessActive
                    ? "全黑无头运行中：实体屏已关闭，虚拟屏按原生分辨率输出并保持唤醒；点上方按钮、按快捷键、合盖再开盖、休眠唤醒或重启 Mac 均可恢复。"
                    : (m.headlessRecoverable
                       ? "检测到未完成的无头状态（\(m.headlessSummary)）：请点击上方「恢复物理屏幕」、按快捷键、合盖再开盖、运行 betterscreen headless off 或重启 Mac 恢复实体屏幕。"
                       : (m.helperRunning
                          ? (m.helperNeedsUpdate
                             ? "当前管理员后台服务为旧版，建议点上方按钮更新至 \(PrivilegedHelper.protocolVersion)：升级为纯内核事件驱动（0 空闲定时唤醒），毫秒级拦截第三方重置。"
                             : "免密管理员服务已在后台运行：切换「合盖不休眠」免输密码，开启后关机重启自动恢复，并以纯内核事件驱动（0 空闲唤醒）实时拦截第三方软件或电源切换重置。")
                          : "开启无头模式将按内建屏原生分辨率创建虚拟屏并关闭全部实体屏；已内置低电量、休眠唤醒与开盖三重离线防锁死保护。")),
                palette
            )
            HStack(alignment: .center, spacing: 8) {
                TagLabel(
                    text: m.headlessHotKey.map { "快捷键：\($0.displayString)（\(m.headlessHotKeyDelay)s 自动生效）" } ?? "快捷键：未启用",
                    color: m.headlessHotKey != nil ? palette.accent : palette.mutedInk
                )
                Spacer(minLength: 8)
                inlineLinkButton("修改快捷键", palette) { tab = .settings }
            }
            SectionDivider()
            HStack(alignment: .center, spacing: 8) {
                TagLabel(
                    text: m.snugStatus.running
                        ? (m.snugStatus.connection == .idle ? "远控增强：待命中" : "远控增强：\(m.snugStatus.remoteName ?? m.snugStatus.connection.label)")
                        : (m.remoteEnhanceEnabled ? "远控增强：等待独立版退出" : "远控增强：已关闭"),
                    color: m.snugStatus.connection == .connected ? palette.sage : (m.snugStatus.running ? palette.accent : palette.mutedInk)
                )
                Spacer(minLength: 8)
                inlineLinkButton("管理远控屏 →", palette) {
                    withAnimation(.easeInOut(duration: 0.15)) { tab = .remote }
                }
            }
        }
    }

    private func updateBanner(_ release: ReleaseInfo, _ palette: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(palette.accent)
                Text("发现新版本 v\(release.version.description)")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(palette.ink)
                Spacer(minLength: 8)
                inlineLinkButton("查看详情", palette) { m.openReleaseNotes() }
            }
            if m.isInstallingUpdate {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(palette.accent)
                    Text(m.updateInstallStage.isEmpty ? "正在更新…" : m.updateInstallStage)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(palette.mutedInk)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("当前 \(m.displayVersion) · SHA-256 与签名校验后原子替换")
                    .font(.system(size: 12.5))
                    .foregroundColor(palette.mutedInk)
                    .lineLimit(1)
                WideButton(
                    title: "立即更新",
                    icon: "arrow.down.circle",
                    prominent: true,
                    enabled: m.busyAction == nil && !m.isInstallingUpdate
                ) {
                    m.installAvailableUpdate()
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(palette.accentSoft)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(palette.accentBorder, lineWidth: Theme.borderWidth)
        )
    }

    private func trialBanner(_ palette: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(palette.warning)
                Text("外屏显示正常吗？")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(palette.ink)
                Spacer(minLength: 8)
                Text("\(m.trialSeconds) 秒")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(palette.warning)
                    .monospacedDigit()
            }
            captionText("确认画面、鼠标和远控可用。超时将尝试恢复内屏。", palette)
            ActionPair {
                PillButton(
                    title: "外屏正常，保留",
                    icon: "checkmark",
                    selected: true,
                    enabled: m.busyAction == nil
                ) {
                    m.confirmDisable()
                }
            } trailing: {
                PillButton(
                    title: "立即恢复",
                    icon: "arrow.uturn.backward",
                    enabled: m.busyAction == nil
                ) {
                    m.recoverDisplay()
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(palette.warningSoft)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(palette.warningBorder, lineWidth: Theme.borderWidth)
        )
    }

    private func previewCard(_ palette: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: m.selectedIsBuiltin ? "laptopcomputer" : "display")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(palette.heroGlow)
                Text(m.selectedDisplay?.name ?? "未连接显示器")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(palette.heroInk)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if m.selectedDisplay?.isMain == true {
                    TagLabel(text: "主显示器", color: palette.heroInk)
                }
            }
            if let c = m.current {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(String(c.width))
                        .font(.system(size: 38, weight: .bold, design: .rounded))
                        .foregroundColor(palette.heroInk)
                    Text("×")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundColor(palette.heroMuted)
                    Text(String(c.height))
                        .font(.system(size: 38, weight: .bold, design: .rounded))
                        .foregroundColor(palette.heroInk)
                }
                .monospacedDigit()
                .minimumScaleFactor(0.85)
                .lineLimit(1)
                HStack(alignment: .center, spacing: 8) {
                    Label(ModeInfo.hzText(c.refreshRate), systemImage: "waveform.path")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(palette.heroInk)
                    Spacer(minLength: 8)
                    Text(c.isHiDPI ? "HiDPI · 清晰显示" : "标准像素显示")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(palette.heroMuted)
                }
            } else {
                Text("等待显示器连接")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(palette.heroInk)
                Text("连接后即可查看画面与显示设置")
                    .font(.system(size: 13))
                    .foregroundColor(palette.heroMuted)
            }
        }
        .foregroundColor(palette.heroInk)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack(alignment: .topTrailing) {
                LinearGradient(
                    colors: [palette.heroTop, palette.heroBottom],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [palette.heroGlow.opacity(0.24), palette.heroGlow.opacity(0.08), Color.clear],
                            center: .center,
                            startRadius: 8,
                            endRadius: 105
                        )
                    )
                    .frame(width: 210, height: 210)
                    .offset(x: 68, y: -68)
                Circle()
                    .strokeBorder(palette.heroInk.opacity(0.10), lineWidth: 1)
                    .frame(width: 220, height: 220)
                    .offset(x: 70, y: -80)
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(palette.heroStroke, lineWidth: Theme.borderWidth)
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - 远控

    @ViewBuilder private func remoteTab(_ palette: ThemePalette) -> some View {
        remoteEngineCard(palette)
        remoteScreensCard(palette)
        remoteTouchCard(palette)
        remoteLinkCard(palette)
    }

    private func remoteEngineCard(_ palette: ThemePalette) -> some View {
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
            toggleRow(
                "启用远控触屏增强",
                subtitle: "支持 RustDesk（自建）、UU远程、CrossDesk、连连控；关闭后 0 后台唤醒",
                isOn: Binding(get: { m.remoteEnhanceEnabled }, set: { m.setRemoteEnhanceEnabled($0) }),
                disabled: s.stopping,
                palette: palette
            )

            if m.remoteEnhanceEnabled && s.standaloneSnugRunning {
                VStack(alignment: .leading, spacing: 10) {
                    Text("检测到独立版远控虚拟屏助手正在运行，为避免虚拟屏冲突，内置引擎已暂停接管。")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(palette.warning)
                        .lineSpacing(2.5)
                        .fixedSize(horizontal: false, vertical: true)
                    WideButton(
                        title: "退出独立版并由 BetterScreen 接管",
                        icon: "arrow.triangle.2.circlepath",
                        prominent: true
                    ) {
                        m.quitStandaloneSnugAndStart()
                    }
                }
            } else if m.remoteEnhanceEnabled && !s.accessibilityTrusted {
                VStack(alignment: .leading, spacing: 10) {
                    Text("缺少辅助功能权限（macOS 27 系统设置中名为「设备控制和数据访问」），暂时无法铺满窗口与转换单指滚动手势。若开关已是打开状态仍未生效，因更新导致旧签名记录失效，请先点「重置旧记录」再重新勾选。")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(palette.warning)
                        .lineSpacing(2.5)
                        .fixedSize(horizontal: false, vertical: true)
                    ActionPair {
                        PillButton(title: "打开权限引导", icon: "hand.raised", selected: true) {
                            m.openSnugWelcome()
                        }
                    } trailing: {
                        PillButton(title: "重置旧记录", icon: "arrow.counterclockwise") {
                            m.resetSnugAccessibilityRecord()
                        }
                    }
                }
            } else if s.running {
                HStack(spacing: 6) {
                    TagLabel(
                        text: s.accessibilityTrusted ? "权限已就绪" : "待授权",
                        color: s.accessibilityTrusted ? palette.sage : palette.warning
                    )
                    if s.hasActiveVirtualScreens {
                        TagLabel(text: "虚拟屏在线", color: palette.accent)
                    }
                    if let unseen = s.screensUnseenByName {
                        TagLabel(text: "请重连 \(unseen)", color: palette.warning)
                    }
                    if s.gesturesFailed {
                        TagLabel(text: "手势监听异常", color: palette.warning)
                    }
                    Spacer(minLength: 4)
                }
            }
        }
    }

    private func remoteScreensCard(_ palette: ThemePalette) -> some View {
        let s = m.snugStatus
        return Card(
            "专属虚拟屏",
            subtitle: s.running ? "已加载专属虚拟屏配置" : "开启远控增强后自动加载屏幕配置",
            icon: "rectangle.on.rectangle",
            trailing: s.screens.isEmpty ? nil : "\(s.screens.filter(\.enabled).count)/\(s.screens.count) 启用"
        ) {
            if s.screens.isEmpty {
                captionText(
                    m.remoteEnhanceEnabled
                        ? "尚未添加手机/平板专属屏，点击下方「屏幕与触控设置…」即可从 785+ 机型中添加。"
                        : "开启上方「远控触屏增强」后可在此管理手机/平板专属虚拟屏。",
                    palette
                )
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(s.screens.enumerated()), id: \.element.id) { index, screen in
                        if index > 0 { SectionDivider(verticalPadding: 0) }
                        HStack(alignment: .center, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(screen.name)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(palette.ink)
                                        .lineLimit(1)
                                    if screen.watching {
                                        TagLabel(text: "在看", color: palette.sage)
                                    } else if screen.online {
                                        TagLabel(text: "在线", color: palette.accent)
                                    }
                                    if screen.isMainScreen {
                                        TagLabel(text: "主屏", color: palette.sand)
                                    }
                                }
                                Text("\(screen.summary) · \(screen.behaviorTitle) · 适配 \(screen.fitRemoteName)")
                                    .font(.system(size: 12))
                                    .foregroundColor(palette.mutedInk)
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Toggle("", isOn: Binding(
                                get: { screen.enabled },
                                set: { m.setSnugScreenEnabled(screen.id, $0) }
                            ))
                            .labelsHidden()
                            .accessibilityLabel("启用 \(screen.name)")
                            .toggleStyle(.switch)
                            .controlSize(.regular)
                            .tint(palette.accent)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            ActionPair {
                PillButton(
                    title: "屏幕与触控设置…",
                    icon: "slider.horizontal.3",
                    selected: true,
                    enabled: m.remoteEnhanceEnabled && s.running
                ) {
                    m.openSnugSettings()
                }
            } trailing: {
                PillButton(
                    title: "使用引导",
                    icon: "sparkles",
                    enabled: m.remoteEnhanceEnabled && s.running
                ) {
                    m.openSnugWelcome()
                }
            }
        }
    }

    private func remoteTouchCard(_ palette: ThemePalette) -> some View {
        let s = m.snugStatus
        return Card("触控与防打扰", icon: "hand.point.up.left") {
            toggleRow(
                "触屏手势映射",
                subtitle: "单指滑动滚动 · 长按右键（仅作用于触摸模式屏幕）",
                isOn: Binding(get: { s.gesturesEnabled }, set: { m.setSnugGestures($0) }),
                disabled: !s.running,
                palette: palette
            )
            SectionDivider(verticalPadding: 0)
            toggleRow(
                "程序坞不移入远控屏幕",
                subtitle: "程序坞保留在本机屏幕（设为主屏的远控屏除外）",
                isOn: Binding(get: { s.keepDockOff }, set: { m.setSnugKeepDockOff($0) }),
                disabled: !s.running,
                palette: palette
            )
            SectionDivider(verticalPadding: 0)
            toggleRow(
                "底部相机截图键",
                subtitle: "截取当前铺满窗口原画到 Mac 剪贴板（需录屏权限）",
                isOn: Binding(get: { s.screenshotEnabled }, set: { m.setSnugScreenshot($0) }),
                disabled: !s.running,
                palette: palette
            )

            if s.connection == .reconnecting {
                WideButton(title: "立即结束本次远程并撤回虚拟屏", icon: "xmark.circle") {
                    m.endSnugSessionNow()
                }
            }
        }
    }

    private func remoteLinkCard(_ palette: ThemePalette) -> some View {
        Card("与全黑无头 / 电源联动", subtitle: "远控虚拟屏已纳入 BetterScreen 安全白名单，不会误触发仅外屏", icon: "bolt.shield") {
            ActionPair {
                PillButton(
                    title: m.headlessActive ? "退出无头模式" : (m.headlessRecoverable ? "恢复物理屏幕" : "开启全黑无头"),
                    icon: m.headlessNeedsExit ? "eye" : "eye.slash",
                    selected: m.headlessNeedsExit,
                    enabled: m.canToggleHeadless
                ) {
                    m.toggleHeadless()
                }
            } trailing: {
                PillButton(
                    title: m.lidSleepDisabled ? "合盖不休眠：开" : "合盖不休眠：关",
                    icon: m.lidSleepDisabled ? "bolt.circle.fill" : "powersleep",
                    selected: m.lidSleepDisabled,
                    enabled: m.busyAction == nil
                ) {
                    m.setLidSleepDisabled(!m.lidSleepDisabled)
                }
            }
            captionText("RustDesk 手机端提示：连接后在工具栏手形图标切换为「触屏模式」，再在显示器菜单选最后一个序号即可进入专属远控屏。", palette)
        }
    }

    // MARK: - 画面

    @ViewBuilder private func pictureTab(_ palette: ThemePalette) -> some View {
        scenesCard
        brightnessCard(compact: false)
        Card {
            ValueSlider(
                title: "色温",
                caption: "向右更暖，减少蓝光",
                icon: "thermometer.medium",
                valueText: tempText,
                value: m.light.temperature,
                leftLabel: "冷",
                rightLabel: "暖"
            ) {
                m.setTemperature($0)
            }
            PillGrid(items: SoftwareLight.temperaturePresets, columns: 3, spacing: 8) { p in
                PillButton(title: p.name, selected: m.light.temperature == p.value) {
                    m.setTemperature(p.value)
                }
            }
        }
        WideButton(title: "恢复软件调整", icon: "arrow.counterclockwise") { m.resetLight() }
        captionText("软件调光通过 gamma 实现，不改变显示器背光；需保持本 App 运行。", palette)
    }

    private var tempText: String {
        let t = m.light.temperature
        return t < 40 ? "偏冷" : (t > 60 ? "偏暖" : "标准")
    }

    private var scenesCard: some View {
        Card("场景", icon: "sparkles", trailing: m.light.scene.map { "当前：\($0.zh)" } ?? "自定义") {
            PillGrid(items: LightScene.allCases, columns: 4, spacing: 8) { sc in
                PillButton(title: sc.zh, icon: sc.symbol, selected: m.light.scene == sc, vertical: true) {
                    m.applyScene(sc)
                }
            }
        }
    }

    private func brightnessCard(compact: Bool) -> some View {
        Card {
            ValueSlider(
                title: "软件调光",
                caption: compact
                    ? "Gamma 软件压暗"
                    : "在硬件亮度基础上再压暗（低于 \(SoftwareLight.minEffective)% 按 \(SoftwareLight.minEffective)% 处理）",
                icon: "sun.min",
                valueText: "\(m.light.brightness)%",
                value: m.light.brightness
            ) {
                m.setBrightness($0)
            }
        }
    }

    // MARK: - 分辨率

    @ViewBuilder private func resolutionTab(_ palette: ThemePalette) -> some View {
        if m.selectedIsBuiltin {
            Card("提示", icon: "info.circle") {
                Text("请在右上角切换到外接显示器。")
                    .font(.system(size: 13))
                    .foregroundColor(palette.mutedInk)
            }
        }
        refreshCard(palette)
        resolutionListCard(palette)
        hidpiCard(palette)
    }

    private func refreshCard(_ palette: ThemePalette) -> some View {
        Card("刷新率", icon: "speedometer", trailing: m.current.map { "\($0.width) × \($0.height)" }) {
            if let g = m.currentGroup, !g.modes.isEmpty {
                PillGrid(items: g.modes, columns: min(4, max(1, g.modes.count)), spacing: 8) { mode in
                    PillButton(
                        title: ModeInfo.hzText(mode.refreshRate).replacingOccurrences(of: "Hz", with: " Hz"),
                        selected: mode.id == m.current?.id,
                        enabled: m.busyAction == nil
                    ) {
                        if mode.id != m.current?.id { m.apply(mode) }
                    }
                }
                if g.modes.count == 1 {
                    captionText("当前分辨率只有一个刷新率", palette)
                }
            } else {
                captionText("无法读取刷新率", palette)
            }
        }
    }

    private func resolutionListCard(_ palette: ThemePalette) -> some View {
        let rows = m.visibleScales
        let title = m.hasHiDPI ? (m.showAllScales ? "全部分辨率" : "HiDPI（清晰）") : "普通分辨率"
        let sub = m.hasHiDPI
            ? (m.showAllScales ? "包含 HiDPI 与普通分辨率；以读回结果为准" : "看起来像（另含原生分辨率）")
            : "仅列出系统上报模式，不保证切换生效；以读回结果为准"
        return Card(title, subtitle: sub, icon: "plus.magnifyingglass", trailing: "\(rows.count) 种") {
            if rows.isEmpty {
                captionText("当前显示器暂无可用缩放分辨率", palette)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(rows) { o in
                            ResolutionRowButton(
                                option: o,
                                isCurrent: m.isCurrentScale(o),
                                isNative: o.width == m.native.width && o.height == m.native.height && !o.hiDPI,
                                disabled: m.busyAction != nil
                            ) {
                                if !m.isCurrentScale(o) { m.applyScale(o) }
                            }
                        }
                    }
                }
                .frame(height: min(CGFloat(rows.count) * 44, 280))
            }
            if m.hasHiddenNonHiDPI {
                SectionDivider(verticalPadding: 0)
                inlineLinkButton(
                    m.showAllScales ? "仅显示 HiDPI 与原生" : "显示全部普通分辨率（共 \(m.allScales.count) 种）",
                    palette
                ) {
                    m.showAllScales.toggle()
                }
            }
        }
    }

    private func hidpiCard(_ palette: ThemePalette) -> some View {
        Card("HiDPI 覆盖文件", subtitle: m.hidpiInstalled ? "已安装" : "未安装", icon: "wand.and.stars") {
            ActionPair {
                PillButton(
                    title: m.hidpiInstalled ? "重新写入" : "启用 HiDPI",
                    icon: "plus.circle",
                    enabled: !m.selectedIsBuiltin && m.busyAction == nil
                ) {
                    m.installHiDPI()
                }
            } trailing: {
                PillButton(
                    title: "移除",
                    icon: "trash",
                    enabled: m.hidpiInstalled && !m.selectedIsBuiltin && m.busyAction == nil
                ) {
                    m.removeHiDPI()
                }
            }
            captionText(
                m.helperRunning
                    ? "免密管理员服务运行中，写入/移除无需再输密码；重新插拔显示器或注销/重启后生效。"
                    : "需要管理员密码，重新插拔显示器或注销/重启后生效。部分显示器或驱动可能不识别高于原生的 HiDPI 档位。",
                palette
            )
        }
    }

    // MARK: - 设置

    @ViewBuilder private func settingsTab(_ palette: ThemePalette) -> some View {
        appearanceCard(palette)
        textSizeCard(palette)
        Card("自动仅外屏", icon: "bolt.fill", trailing: "持续开启") {
            Text("登录后自动运行，外屏连接稳定后关闭内屏。驱动更新、重新登录和外屏重连均无需点击确认。")
                .font(.system(size: 13))
                .foregroundColor(palette.mutedInk)
                .lineSpacing(2.5)
                .fixedSize(horizontal: false, vertical: true)
            SectionDivider()
            VStack(alignment: .leading, spacing: 4) {
                InfoRow("登录时启动", m.loginOn ? "已开启" : "正在设置", valueColor: m.loginOn ? palette.sage : palette.warning)
                InfoRow("自动切换", m.autoOn ? "已开启" : "本次临时恢复内屏", valueColor: m.autoOn ? palette.sage : palette.mutedInk)
            }
            if !m.autoOn {
                WideButton(title: "恢复自动仅外屏", icon: "display", prominent: true) { m.setAuto(true) }
            }
        }
        Card(
            "免密管理员后台服务",
            subtitle: "开机以 root 权限守护「合盖不休眠」，切换设置免输密码",
            icon: "lock.shield",
            trailing: m.helperRunning ? (m.helperNeedsUpdate ? "需更新" : "运行中") : "未安装"
        ) {
            VStack(alignment: .leading, spacing: 4) {
                InfoRow("后台服务状态", m.helperStatusText)
                InfoRow("合盖不休眠持久化", m.lidSleepPersistenceText)
            }
            if (!m.helperRunning || m.helperNeedsUpdate) && (m.helperInstalled || m.helperRunning) {
                ActionPair {
                    PillButton(
                        title: m.helperNeedsUpdate ? "更新后台服务" : "安装服务（授权一次）",
                        icon: "checkmark.shield",
                        selected: true,
                        enabled: m.busyAction == nil
                    ) {
                        m.installPrivilegedHelper()
                    }
                } trailing: {
                    PillButton(
                        title: "卸载后台服务",
                        icon: "trash",
                        enabled: m.busyAction == nil
                    ) {
                        m.uninstallPrivilegedHelper()
                    }
                }
            } else if !m.helperRunning || m.helperNeedsUpdate {
                WideButton(
                    title: m.helperNeedsUpdate ? "更新后台服务" : "安装服务（授权一次）",
                    icon: "checkmark.shield",
                    prominent: true,
                    enabled: m.busyAction == nil
                ) {
                    m.installPrivilegedHelper()
                }
            } else if m.helperInstalled || m.helperRunning {
                WideButton(
                    title: "卸载后台服务",
                    icon: "trash",
                    enabled: m.busyAction == nil
                ) {
                    m.uninstallPrivilegedHelper()
                }
            }
            captionText("系统 LaunchDaemon（root）在开机时自动重新应用「合盖不休眠」，并以纯内核事件驱动（监听 powerd 偏好与供电事件，0 空闲定时唤醒）即时拦截第三方软件重置；后续切换合盖不休眠与 HiDPI 均免输密码。", palette)
        }
        Card(
            "无头模式快捷键",
            subtitle: "按下弹出确认窗，倒计时结束未取消将自动开启/退出无头模式",
            icon: "keyboard",
            trailing: m.headlessHotKey?.displayString ?? "已停用"
        ) {
            HotKeyRecorderView(
                shortcut: m.headlessHotKey,
                onRecord: { m.setHeadlessHotKey($0) },
                onInvalid: { m.message = $0 }
            )
            ActionPair {
                PillButton(title: "恢复默认 (\(HotKeyShortcut.defaultHeadless.displayString))", icon: "arrow.counterclockwise") {
                    m.setHeadlessHotKey(.defaultHeadless)
                }
            } trailing: {
                PillButton(title: "停用快捷键", icon: "nosign", enabled: m.headlessHotKey != nil) {
                    m.setHeadlessHotKey(nil)
                }
            }
            SectionDivider()
            HStack(alignment: .center) {
                Text("弹窗自动生效等待")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(palette.mutedInk)
                Spacer()
                Text("\(m.headlessHotKeyDelay) 秒")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundColor(palette.ink)
                    .monospacedDigit()
            }
            PillGrid(items: [3, 5, 8, 10], columns: 4, spacing: 8) { sec in
                PillButton(title: "\(sec) 秒", selected: m.headlessHotKeyDelay == sec) {
                    m.setHeadlessHotKeyDelay(sec)
                }
            }
            captionText("基于系统全局热键，无需辅助功能权限；弹窗出现时按 Esc 或点击「取消」即可阻止切换。", palette)
        }
        headlessFailsafeCard(palette)
        Card("远程与电源状态", icon: "terminal") {
            VStack(alignment: .leading, spacing: 4) {
                InfoRow("无头模式", m.headlessSummary)
                InfoRow("合盖不休眠", m.lidSleepDisabled ? "已开启 (SleepDisabled = 1)" : "未开启 (SleepDisabled = 0)")
                InfoRow("持久化守护", m.helperRunning ? "已开启（重启保留 · 免密）" : "未安装后台服务")
                InfoRow("当前供电", m.powerSource.zh)
                InfoRow("防空闲息屏", m.keepAwakeOn ? "已开启（手动）" : (m.headlessActive ? "已开启（无头联动）" : "未开启"))
                InfoRow("虚拟屏接口", VirtualDisplay.isAvailable ? "可用（CGVirtualDisplay）" : "不可用")
            }
            SectionDivider()
            captionText("终端命令：betterscreen headless on|off · betterscreen nosleep on|off · betterscreen allowsleep · betterscreen helper status", palette)
        }
        Card("最近自动操作", icon: "clock.arrow.circlepath") {
            Text(m.lastAuto.isEmpty ? "暂无" : m.lastAuto)
                .font(.system(size: 13))
                .foregroundColor(palette.mutedInk)
                .lineSpacing(2.5)
                .fixedSize(horizontal: false, vertical: true)
        }
        Card("显示器", icon: "display.2", trailing: "\(m.displays.count) 台") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(m.displays) { d in
                    HStack(alignment: .center, spacing: 8) {
                        Image(systemName: d.isVirtual ? "rectangle.dashed" : (d.isBuiltin ? "laptopcomputer" : "display"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(palette.mutedInk)
                            .frame(width: 18)
                        Text(d.name)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(palette.ink)
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        Text("ID \(String(d.id))")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(palette.mutedInk)
                            .monospacedDigit()
                        if d.isVirtual { TagLabel(text: "虚拟屏", color: palette.sand) }
                        if d.isMain { TagLabel(text: "主屏", color: palette.accent) }
                    }
                }
            }
        }
        softwareUpdateCard(palette)
        Card("关于", icon: "info.circle") {
            VStack(alignment: .leading, spacing: 4) {
                InfoRow("版本", m.version)
                InfoRow("架构", m.architectureLabel)
                InfoRow("系统", ProcessInfo.processInfo.operatingSystemVersionString)
                InfoRow("关闭内建屏接口", DisplayManager.privateDisableAvailable ? "可用（SkyLight）" : "不可用")
            }
            SectionDivider()
            VStack(alignment: .leading, spacing: 4) {
                Text("第三方开源版权声明")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(palette.ink)
                Text("远程显示与触控模块基于开源项目 Snug（MIT License），原作者版权所有：© 2026 AoyamaShou · © 2026 zephyr4123")
                    .font(.system(size: 12))
                    .foregroundColor(palette.mutedInk)
                    .lineSpacing(2.5)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func appearanceCard(_ palette: ThemePalette) -> some View {
        let activePresetSubtitle = palette.isDark ? m.nightThemePreset.subtitle : m.dayThemePreset.subtitle
        return Card(
            "外观与护眼主题",
            subtitle: m.appearance == .system ? "跟随系统 · \(activePresetSubtitle)" : activePresetSubtitle,
            icon: "eye",
            trailing: m.appearance.title
        ) {
            PillGrid(items: AppAppearance.allCases, columns: 3, spacing: 8) { mode in
                PillButton(
                    title: mode.title,
                    icon: mode.icon,
                    selected: m.appearance == mode
                ) {
                    m.setAppearance(mode)
                }
            }
            SectionDivider()
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center) {
                    Text("日间护眼配色")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(palette.ink)
                    Spacer()
                    Text(m.dayThemePreset.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(palette.mutedInk)
                }
                PillGrid(items: DayThemePreset.allCases, columns: 2, spacing: 8) { preset in
                    ThemeSwatchButton(
                        title: preset.title,
                        preview: ThemePalette.day(for: preset),
                        selected: m.dayThemePreset == preset
                    ) {
                        m.setDayThemePreset(preset)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center) {
                    Text("夜间护眼配色")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(palette.ink)
                    Spacer()
                    Text(m.nightThemePreset.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(palette.mutedInk)
                }
                PillGrid(items: NightThemePreset.allCases, columns: 2, spacing: 8) { preset in
                    ThemeSwatchButton(
                        title: preset.title,
                        preview: ThemePalette.night(for: preset),
                        selected: m.nightThemePreset == preset
                    ) {
                        m.setNightThemePreset(preset)
                    }
                }
            }
            captionText("日间默认柔和米白暖纸，夜间默认静谧深蓝，全部配色均去除纯白眩光与纯黑光晕，兼顾低视力高对比阅读。", palette)
        }
    }

    private func headlessFailsafeCard(_ palette: ThemePalette) -> some View {
        let activeCount = [
            m.headlessAutoExitOnLowBattery,
            m.headlessAutoExitOnWake,
            m.headlessAutoExitOnLidOpen
        ].filter { $0 }.count
        return Card(
            "无头模式防锁死保护",
            subtitle: "断网或停留在锁屏界面时，自动恢复内建屏防止黑屏失联",
            icon: "shield.checkered",
            trailing: "\(activeCount)/3 项保护"
        ) {
            toggleRow(
                "低电量自动退出（≤ 10%）",
                subtitle: "未插电降至 10% 以下提前亮屏并退出无头模式，防止耗尽休眠后黑屏",
                isOn: Binding(get: { m.headlessAutoExitOnLowBattery }, set: { m.setHeadlessAutoExitOnLowBattery($0) }),
                palette: palette
            )
            SectionDivider(verticalPadding: 0)
            toggleRow(
                "休眠 / 唤醒自动退出",
                subtitle: "低电深度休眠或插电唤醒回到锁屏页时，自动点亮物理屏幕（无需网络）",
                isOn: Binding(get: { m.headlessAutoExitOnWake }, set: { m.setHeadlessAutoExitOnWake($0) }),
                palette: palette
            )
            SectionDivider(verticalPadding: 0)
            toggleRow(
                "合盖再开盖物理急救",
                subtitle: "在锁屏页/无网络无法按快捷键时，合盖 2 秒再开盖即可立刻恢复亮屏",
                isOn: Binding(get: { m.headlessAutoExitOnLidOpen }, set: { m.setHeadlessAutoExitOnLidOpen($0) }),
                palette: palette
            )
        }
    }

    private func softwareUpdateCard(_ palette: ThemePalette) -> some View {
        Card(
            "软件更新",
            subtitle: "通过 GitHub Releases 校验 SHA-256 与代码签名后安全替换",
            icon: "arrow.triangle.2.circlepath",
            trailing: m.availableUpdate.map { "v\($0.version)" } ?? (m.isCheckingUpdate ? "检查中" : nil)
        ) {
            InfoRow("版本状态", m.displayUpdateStatus)
            SectionDivider(verticalPadding: 0)
            toggleRow(
                "启动时自动检查 GitHub 更新",
                subtitle: "仅在启动后延迟检查一次，零后台轮询",
                isOn: Binding(get: { m.autoCheckUpdates }, set: { m.setAutoCheckUpdates($0) }),
                palette: palette
            )
            if let release = m.availableUpdate {
                ActionPair {
                    PillButton(
                        title: m.isCheckingUpdate ? "正在检查…" : "检查更新",
                        icon: "arrow.clockwise",
                        enabled: !m.isCheckingUpdate && !m.isInstallingUpdate
                    ) {
                        m.checkForUpdates(manual: true)
                    }
                } trailing: {
                    PillButton(
                        title: m.isInstallingUpdate ? "正在更新…" : "一键更新 v\(release.version)",
                        icon: "arrow.down.circle",
                        selected: true,
                        enabled: m.busyAction == nil && !m.isInstallingUpdate
                    ) {
                        m.installAvailableUpdate()
                    }
                }
            } else {
                ActionPair {
                    PillButton(
                        title: m.isCheckingUpdate ? "正在检查…" : "检查更新",
                        icon: "arrow.clockwise",
                        enabled: !m.isCheckingUpdate && !m.isInstallingUpdate
                    ) {
                        m.checkForUpdates(manual: true)
                    }
                } trailing: {
                    PillButton(title: "查看发布说明", icon: "safari") {
                        m.openReleaseNotes()
                    }
                }
            }
            if m.isInstallingUpdate && !m.updateInstallStage.isEmpty {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(palette.accent)
                    Text(m.updateInstallStage)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(palette.mutedInk)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if m.availableUpdate != nil {
                HStack {
                    captionText("升级前自动验证 SHA-256 与代码签名。", palette)
                    Spacer(minLength: 8)
                    inlineLinkButton("发布说明", palette) { m.openReleaseNotes() }
                }
            }
        }
    }

    private func textSizeCard(_ palette: ThemePalette) -> some View {
        Card(
            "文字大小",
            subtitle: "对应 系统设置 → 辅助功能 → 显示 → 文字大小（全局）",
            icon: "textformat.size",
            trailing: TextSize.option(for: m.textSizeGlobal).map { $0.title } ?? m.textSizeGlobal
        ) {
            PillGrid(items: TextSizeOption.curated, columns: 5, spacing: 8) { o in
                PillButton(title: o.title, selected: m.textSizeGlobal == o.rawValue) {
                    if m.textSizeGlobal != o.rawValue { m.setTextSize(o.rawValue) }
                }
                .help("\(o.rawValue) · 约 \(o.pointLabel)")
            }
            WideButton(title: "在系统设置中打开", icon: "gearshape") { m.openTextSizeSettings() }
            captionText("写入后访达/邮件等支持的 App 会跟进；部分软件要重新打开。", palette)
        }
    }

    // MARK: - 通用行辅助组件

    private func toggleRow(
        _ title: String,
        subtitle: String,
        isOn: Binding<Bool>,
        disabled: Bool = false,
        palette: ThemePalette
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(palette.ink)
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundColor(palette.mutedInk)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .accessibilityLabel(title)
                .toggleStyle(.switch)
                .controlSize(.regular)
                .tint(palette.accent)
                .disabled(disabled)
        }
        .padding(.vertical, 2)
        .opacity(disabled ? 0.55 : 1.0)
    }

    private func captionText(_ text: String, _ palette: ThemePalette) -> some View {
        Text(text)
            .font(.system(size: 12.5))
            .foregroundColor(palette.mutedInk)
            .lineSpacing(2.5)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func inlineLinkButton(_ title: String, _ palette: ThemePalette, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(palette.accent)
                .padding(.vertical, 3)
                .padding(.horizontal, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 顶部标签按钮与分辨率行（独立悬停态）

private struct TabItemButton: View {
    @Environment(\.theme) private var theme
    @State private var isHovered = false

    let tab: MenuTab
    let selected: Bool
    let action: () -> Void

    var body: some View {
        let fill: Color = {
            if selected { return isHovered ? theme.accentHover : theme.accent }
            return isHovered ? theme.subtleFill : Color.clear
        }()
        let border: Color = {
            if selected { return theme.accent }
            return isHovered ? theme.cardStroke : Color.clear
        }()

        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: tab.icon)
                    .font(.system(size: 13.5, weight: selected ? .bold : .semibold))
                Text(tab.title)
                    .font(.system(size: 12.5, weight: selected ? .bold : .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.92)
            }
            .frame(maxWidth: .infinity, minHeight: 38)
            .padding(.horizontal, 4)
            .foregroundColor(selected ? theme.accentText : (isHovered ? theme.ink : theme.mutedInk))
            .background(
                RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                    .fill(fill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                    .strokeBorder(border, lineWidth: Theme.borderWidth)
            )
            .contentShape(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

private struct ResolutionRowButton: View {
    @Environment(\.theme) private var theme
    @State private var isHovered = false

    let option: ScaleOption
    let isCurrent: Bool
    let isNative: Bool
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        let fill: Color = {
            if isCurrent { return theme.accentSoft }
            return (isHovered && !disabled) ? theme.subtleFill : Color.clear
        }()
        let border: Color = {
            if isCurrent { return theme.accentBorder }
            return (isHovered && !disabled) ? theme.cardStroke : Color.clear
        }()

        Button(action: action) {
            HStack(spacing: 8) {
                (Text("看起来像 ").foregroundColor(theme.mutedInk).font(.system(size: 12.5))
                 + Text(verbatim: "\(option.width) × \(option.height)").foregroundColor(theme.ink).font(.system(size: 14, weight: isCurrent ? .bold : .semibold)))
                    .monospacedDigit()
                Spacer(minLength: 6)
                Text(verbatim: isNative ? "原生" : "\(option.percent)%")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(theme.mutedInk)
                    .monospacedDigit()
                TagLabel(text: option.hiDPI ? "清晰" : "普通", color: option.hiDPI ? theme.sage : theme.mutedInk)
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(theme.accent)
                    .opacity(isCurrent ? 1 : 0)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(
                RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                    .fill(fill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                    .strokeBorder(border, lineWidth: Theme.borderWidth)
            )
            .contentShape(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.55 : 1)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isCurrent ? [.isSelected] : [])
    }
}

/// 监听 MenuBarExtra(.window) 实际宿主窗口可见性并同步 AppKit 护眼外观，
/// 避免 SwiftUI .onAppear/.onDisappear 在 orderOut 复用宿主视图时失准，
/// 同时确保原生 AppKit 控件（Switch / Slider / Menu / ScrollView）即时切换明暗。
private struct WindowVisibilityBridge: NSViewRepresentable {
    let appearance: NSAppearance?
    let onVisibilityChange: (Bool) -> Void

    func makeNSView(context: Context) -> VisibilityTrackingView {
        let view = VisibilityTrackingView()
        view.onVisibilityChange = onVisibilityChange
        view.setAppearance(appearance)
        return view
    }

    func updateNSView(_ nsView: VisibilityTrackingView, context: Context) {
        nsView.onVisibilityChange = onVisibilityChange
        nsView.setAppearance(appearance)
    }
}

private final class VisibilityTrackingView: NSView {
    var onVisibilityChange: ((Bool) -> Void)?
    private var desiredAppearance: NSAppearance?
    private weak var observedWindow: NSWindow?
    private nonisolated(unsafe) var tokens: [NSObjectProtocol] = []
    private var lastDelivered: Bool?
    private var pendingVisible: Bool?
    private var scheduledDelivery = false

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func setAppearance(_ appearance: NSAppearance?) {
        desiredAppearance = appearance
        applyAppearance(to: window)
    }

    private func applyAppearance(to win: NSWindow?) {
        guard let win else { return }
        if win.appearance?.name != desiredAppearance?.name {
            win.appearance = desiredAppearance
        }
    }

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
        applyAppearance(to: win)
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
                    self.applyAppearance(to: win)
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
            self.applyAppearance(to: win)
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
