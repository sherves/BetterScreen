import Foundation
import CoreGraphics
import DisplayCore
import SnugCore
import SnugSystem
import RemoteUUSystem
import RemoteCrossDeskSystem
import RemoteAskLinkSystem
import RemoteRustDeskSystem

func usage() {
    print("""
    用法: betterscreen <命令>
      list                       列出所有显示器
      modes <displayID> [--all]  列出指定显示器可用模式
      modes <displayID> --flat   按 modeID 平铺列出（不分组）
      set <displayID> <modeID> [--session]  按 modeID 设置模式（默认永久）
      res <displayID> <宽x高[@Hz]> [--hidpi|--no-hidpi] [--session]
                                 按分辨率(+刷新率)设置，如 res 2 2560x1440@144
      hz <displayID> <Hz> [--session]  保持当前分辨率，只切换刷新率，如 hz 2 120
      mirror-off-builtin         已停用（本机曾造成外屏黑屏）
      unmirror                   取消所有镜像
      disable-builtin            [受保护测试] 停用内屏，25 秒未确认自动尝试恢复
      confirm-disable            确认外屏可操作后保留此次关闭
      revert-disable             立即恢复此次关闭前的配置
      diagnose                   只读枚举在线/活动/镜像/身份/模式状态
      enable-builtin             重新开启内建屏（自动处理“关闭”、“镜像”或“无头模式”）
      headless on [宽x高] [--no-hidpi] [--nosleep]
                                 开启全黑真无头模式（默认与内建屏原生分辨率一致，重启自动取消）
      headless off               退出无头模式并恢复所有物理屏幕（无需重启；别名：headless-off）
      headless-off               同 headless off（快捷退出无头模式）
      headless status            查看当前无头模式与虚拟屏状态
      nosleep on|off|status [--gui]
                                 永久开启/关闭/查看合盖不休眠（安装免密后台服务后重启自动保持）
      allowsleep [--gui]         同 nosleep off（恢复正常合盖休眠，装包携带前使用）
      helper install|uninstall|status [--gui]
                                 安装/卸载/查看 root 免密后台服务（仅需授权一次）
      awake on|off|status        开启/关闭/查看防空闲息屏与休眠（无需管理员密码）
      status                     显示内建屏、无头模式、电源及自动模式状态
      auto on|off|status         开启/本次暂停自动模式；应用启动自动开启
      forget <displayID>         忘记该外接屏记住的模式
      restore <displayID>        立即恢复该外接屏记住的模式
      scale <displayID>          列出缩放选项（看起来像 W×H、百分比、是否 HiDPI）
      scale <displayID> <宽x高> [--hidpi|--no-hidpi]
                                 切换缩放（默认优先 HiDPI，保持当前刷新率）
      hidpi <displayID> on|off|status  写入/移除 HiDPI 覆盖文件（需管理员密码）
      login on|off|status        登录时启动（LaunchAgent）
      update [check|install] [--gui]
                                 检查 GitHub 最新版本，或下载校验并原地替换重启应用
      remote dump <uu|crossdesk|asklink|rustdesk>
                                 打印远控适配器读到的原始信号
      remote check <uu|crossdesk|asklink|rustdesk> [小时]
                                 执行远控兼容性自检
      light <displayID> [0-100] [--hold]       软件调光（gamma，在硬件亮度基础上再压暗）
      temp <displayID> [cool|standard|warm|0-100] [--hold]  色温（0 冷，50 标准，100 暖）
      scene <displayID> <day|read|movie|night|日间|阅读|观影|夜间> [--hold]
      light-reset <displayID>    恢复软件调整（还原原始 gamma）
        注：gamma 修改在设置它的进程退出时会被系统还原。菜单栏 App 运行时由 App 负责应用；
            否则可加 --hold 让 CLI 保持运行（Ctrl-C 结束后还原）。
    """)
}
/// 设置已保存后：App 在运行则通知 App 应用；否则本进程应用（退出即还原，可 --hold）
func deliverLight(_ id: CGDirectDisplayID, _ s: LightSetting, hold: Bool) {
    print("[\(id)] \(s.summary)")
    if SoftwareLight.appIsRunning {
        SoftwareLight.postChanged()
        print("已通知菜单栏 App 应用 ✅")
        return
    }
    do { try SoftwareLight.apply(id, s) } catch { fputs("错误: \(error)\n", stderr); exit(1) }
    if hold {
        print("已应用，保持中…按 Ctrl-C 结束（结束后系统会还原 gamma）")
        RunLoop.main.run()
    } else {
        print("提示：菜单栏 App 未运行，CLI 退出后系统会自动还原 gamma。请启动 BetterScreen.app（会自动套用已保存的设置），或加 --hold。")
    }
}
func run(_ f: () throws -> Void) { do { try f(); print("完成 ✅") } catch { fputs("错误: \(error)\n", stderr); exit(1) } }
final class AsyncResultBox<T: Sendable>: @unchecked Sendable {
    var result: Result<T, Error>?
}
func runAsync<T: Sendable>(_ f: @escaping @Sendable () async throws -> T) throws -> T {
    let box = AsyncResultBox<T>()
    let sem = DispatchSemaphore(value: 0)
    Task.detached {
        do {
            box.result = .success(try await f())
        } catch {
            box.result = .failure(error)
        }
        sem.signal()
    }
    sem.wait()
    return try box.result!.get()
}
func requireOnlineDisplay(_ id: CGDirectDisplayID) {
    let online = DisplayManager.onlineDisplayIDs()
    guard online.contains(id) else {
        let ids = online.map(String.init).joined(separator: ", ")
        fputs("错误: 找不到在线显示器 ID \(id)（当前在线：\(ids.isEmpty ? "无" : ids)；请运行 betterscreen list 查看）\n", stderr)
        exit(1)
    }
}

let a = Array(CommandLine.arguments.dropFirst())
if a.first == "--set-mode" || a.first == "--restore-mode" {
    do {
        let mode = try LaunchMode.parse(a)
        if case .setMode(let display, let target) = mode {
            Log.setSink(FileLogSink(url: SnugPaths.standard.logFile, processTag: "帮手"))
            let outcome = DisplayMode.apply(target, to: display)
            Log.info("切屏幕 #\(display) 到 \(target)：\(outcome)")
            Log.flush()
            exit(outcome == .switched ? 0 : 1)
        }
    } catch {
        fputs("参数错误: \(error)\n", stderr)
        exit(2)
    }
}
if a.isEmpty || a.contains("-h") || a.contains("--help") || a.first == "help" {
    usage()
    exit(0)
}
switch a.first {
case "recovery-watchdog":
    guard a.count == 2 else { exit(2) }
    do { try DisplayTrial.watchdog(token: a[1]) } catch { fputs("恢复保护错误: \(error)\n", stderr); exit(1) }
case "headless-host":
    guard a.count == 2 else { exit(2) }
    do { try HeadlessMode.runHost(token: a[1]) } catch { fputs("无头虚拟屏错误: \(error)\n", stderr); exit(1) }
case "privileged-daemon":
    do { try PrivilegedHelper.runDaemon() } catch { fputs("免密后台服务错误: \(error)\n", stderr); exit(1) }
case "helper":
    let sub = a.count > 1 ? a[1].lowercased() : "status"
    let mode: PowerManager.AuthMode = a.contains("--gui") ? .osascript : .sudoOrPrompt
    switch sub {
    case "install", "on", "enable", "update":
        do {
            try PrivilegedHelper.install(initialLidSleepDisabled: nil, via: mode)
            PowerManager.postChanged()
            let hs = PrivilegedHelper.status()
            print("✅ 管理员免密后台服务已安装并启动（版本 \(hs.version ?? PrivilegedHelper.protocolVersion)）")
            if hs.persistedLidSleepDisabled == true {
                print("   当前「合盖不休眠」已记录为永久开启，关机重启后会自动恢复生效。")
            }
            print("   后续在菜单栏或终端切换合盖不休眠与 HiDPI 均无需再次输入密码。")
        } catch { fputs("错误: \(error)\n", stderr); exit(1) }
    case "uninstall", "off", "remove":
        do {
            try PrivilegedHelper.uninstall(via: mode)
            PowerManager.postChanged()
            print("✅ 已卸载管理员免密后台服务")
        } catch { fputs("错误: \(error)\n", stderr); exit(1) }
    case "status":
        let hs = PrivilegedHelper.status()
        let verNote = hs.needsUpdate ? "（建议运行 betterscreen helper install 更新至 \(PrivilegedHelper.protocolVersion)）" : ""
        print("管理员免密后台服务：\(hs.running ? "运行中（版本 \(hs.version ?? "未知")）\(verNote)" : (hs.installed ? "已安装（未运行）" : "未安装"))")
        print("持久化配置（\(PrivilegedHelper.configPath)）：\(hs.persistedLidSleepDisabled.map { $0 ? "永久开启合盖不休眠（重启保留 · 防外部覆盖）" : "永久关闭合盖不休眠" } ?? "无")")
        if hs.running && !hs.needsUpdate {
            let guardInfo = hs.reassertCount > 0 ? "已启用（纯内核事件驱动 · 已拦截外部重置 \(hs.reassertCount) 次）" : "已启用（纯内核事件驱动 · 0 空闲定时唤醒）"
            print("持续防覆盖守护：\(guardInfo)")
        }
        print("当前生效状态：\(PowerManager.isLidSleepDisabled ? "合盖不休眠已开启 (SleepDisabled = 1)" : "正常合盖休眠 (SleepDisabled = 0)")")
    default:
        usage(); exit(2)
    }
case "headless":
    let sub = a.count > 1 ? a[1].lowercased() : "status"
    switch sub {
    case "on", "start":
        let extra = Array(a.dropFirst(2))
        let noHiDPI = extra.contains("--no-hidpi")
        let alsoNoSleep = extra.contains("--nosleep")
        let useGUIAuth = extra.contains("--gui")
        let resArg = extra.first { !$0.hasPrefix("--") }
        var customSpec: VirtualDisplaySpec? = nil
        if let resArg {
            guard let parsed = VirtualDisplaySpec.parseCustom(resArg, hiDPI: !noHiDPI) else {
                fputs("错误: 无法解析分辨率参数 \"\(resArg)\"（示例：1512x982 或 1920x1080）\n", stderr)
                exit(2)
            }
            customSpec = parsed
        }
        do {
            if alsoNoSleep {
                try PowerManager.setLidSleepDisabled(true, via: useGUIAuth ? .osascript : .sudoOrPrompt)
            }
            let ticket = try HeadlessMode.enter(spec: customSpec)
            let vdLabel = ticket.virtualDisplayID.flatMap { DisplayManager.currentMode($0)?.label } ?? ticket.spec.label
            print("✅ 全黑真无头模式已开启")
            print("   虚拟屏：ID \(ticket.virtualDisplayID.map(String.init) ?? "-") · \(vdLabel)")
            print("   已停用物理屏：\(ticket.disabledPhysicals.count) 台（会话级，重启 Mac 自动取消无头模式）")
            print("   防空闲息屏：已自动开启（适配 RustDesk / 远控）")
            if alsoNoSleep {
                print("   合盖不休眠：已同步开启 (SleepDisabled = 1)")
            } else if !PowerManager.isLidSleepDisabled {
                print("   提示：当前未开启合盖不休眠；若需合盖继续运行，请运行 betterscreen nosleep on")
            }
            print("   退出方式：运行 betterscreen headless off / betterscreen headless-off（或直接重启 Mac）")
        } catch {
            fputs("开启无头模式失败: \(error)\n", stderr)
            exit(1)
        }
    case "off", "stop", "exit":
        do {
            try HeadlessMode.exit()
            print("✅ 已退出无头模式，物理屏幕已恢复")
        } catch {
            fputs("退出无头模式失败: \(error)\n", stderr)
            exit(1)
        }
    case "status":
        HeadlessMode.cleanupStaleBootTickets()
        print("无头模式：\(HeadlessMode.statusSummary) · 快捷键：\(Store.headlessHotKey?.displayString ?? "未启用")（\(Store.headlessHotKeyCountdown)秒自动生效）")
        if let t = HeadlessMode.currentBootTicket {
            print("  状态：\(t.state) · 虚拟屏 ID：\(t.virtualDisplayID.map(String.init) ?? "-") · 宿主进程存活：\(HeadlessMode.isHostAlive)")
            print("  目标规格：\(t.spec.label)")
            print("  说明：\(t.detail)")
        }
        print("合盖不休眠：\(PowerManager.isLidSleepDisabled ? "已开启 (SleepDisabled = 1)" : "未开启 (SleepDisabled = 0)") · 电源：\(PowerManager.powerSource.zh)")
    default:
        usage(); exit(2)
    }
case "headless-off":
    guard a.count == 1 else { usage(); exit(2) }
    do {
        try HeadlessMode.exit()
        print("✅ 已退出无头模式，物理屏幕已恢复")
    } catch {
        fputs("退出无头模式失败: \(error)\n", stderr)
        exit(1)
    }
case "allowsleep":
    guard a.dropFirst().allSatisfy({ $0 == "--gui" }) else { usage(); exit(2) }
    let mode: PowerManager.AuthMode = a.contains("--gui") ? .osascript : .sudoOrPrompt
    do {
        try PowerManager.setLidSleepDisabled(false, via: mode)
        let hs = PrivilegedHelper.status()
        print("✅ 已恢复正常合盖休眠 (SleepDisabled = 0)\(hs.running ? "（已同步持久化，重启仍保持关闭）" : "")。")
    } catch { fputs("错误: \(error)\n", stderr); exit(1) }
case "nosleep":
    let sub = a.count > 1 ? a[1].lowercased() : "status"
    let mode: PowerManager.AuthMode = a.contains("--gui") ? .osascript : .sudoOrPrompt
    switch sub {
    case "on", "1", "enable":
        do {
            try PowerManager.setLidSleepDisabled(true, via: mode)
            let hs = PrivilegedHelper.status()
            print("✅ 已开启合盖不休眠 (SleepDisabled = 1)，合盖后屏幕熄灭但系统与 AI/远控会继续运行。")
            if hs.running {
                print("   持久化守护：已开启（已写入系统配置，关机重启后自动保持，后续切换免输密码）。")
            }
            print("   注意：装包携带前请运行 betterscreen allowsleep 或 betterscreen nosleep off。")
        } catch { fputs("错误: \(error)\n", stderr); exit(1) }
    case "off", "0", "disable":
        do {
            try PowerManager.setLidSleepDisabled(false, via: mode)
            let hs = PrivilegedHelper.status()
            print("✅ 已恢复正常合盖休眠 (SleepDisabled = 0)\(hs.running ? "（已同步持久化，重启仍保持关闭）" : "")。")
        } catch { fputs("错误: \(error)\n", stderr); exit(1) }
    case "status":
        let hs = PrivilegedHelper.status()
        let disabled = hs.actualLidSleepDisabled ?? PowerManager.isLidSleepDisabled
        let persistText = hs.running
            ? (hs.persistedLidSleepDisabled == true ? " · 永久开启（重启保留）" : " · 永久关闭")
            : " · 未安装后台守护（重启会被系统重置）"
        print("合盖不休眠：\(disabled ? "已开启 (SleepDisabled = 1)" : "未开启 (SleepDisabled = 0)")\(persistText) · 电源：\(PowerManager.powerSource.zh)")
    default:
        usage(); exit(2)
    }
case "awake":
    let sub = a.count > 1 ? a[1].lowercased() : "status"
    switch sub {
    case "on", "1":
        KeepAwakeManager.setEnabled(true, applyLocally: false)
        print("✅ 已开启防空闲息屏/休眠（菜单栏 BetterScreen.app 生效，无需管理员密码）")
    case "off", "0":
        KeepAwakeManager.setEnabled(false, applyLocally: false)
        print("✅ 已关闭手动防空闲息屏/休眠")
    case "status":
        print("防空闲息屏/休眠：\(Store.keepAwakeEnabled ? "已开启" : "未开启")\(HeadlessMode.isActive ? "（无头模式同时自动保持唤醒）" : "")")
    default:
        usage(); exit(2)
    }
case "confirm-disable":
    guard a.count == 1 else { usage(); exit(2) }
    run { try DisplayTrial.confirm() }
case "revert-disable":
    guard a.count == 1 else { usage(); exit(2) }
    run { try DisplayTrial.revert() }
case "diagnose":
    for d in DisplaySafety.records() {
        let hw = "vendor=\(d.vendor.map { String(format: "0x%x", $0) } ?? "nil") model=\(d.model.map { String(format: "0x%x", $0) } ?? "nil") serial=\(d.serial.map(String.init) ?? "nil") hasUUID=\(d.hasUUID.map(String.init) ?? "nil")"
        print("id=\(d.id) identity=\(d.identity) builtin=\(d.builtin) online=\(d.online) active=\(d.active) asleep=\(d.asleep) main=\(d.main) mirror=\(d.mirror) origin=\(d.x),\(d.y) mode=\(d.width)x\(d.height) pixels=\(d.pixelWidth)x\(d.pixelHeight) hz=\(d.hz) \(hw)")
    }
    print("合盖=\(DisplaySafety.isLidClosed) 无头模式=\(HeadlessMode.isActive) 合盖不休眠=\(PowerManager.isLidSleepDisabled) 待确认=\(DisplayTrial.isPending) 剩余秒数=\(DisplayTrial.secondsLeft)")
case "list":
    for d in DisplayManager.displays() {
        var t = [d.isVirtual ? "虚拟屏" : (d.isBuiltin ? "内建" : "外接")]
        if d.isMain { t.append("主屏") }
        if d.mirrorsDisplay != kCGNullDirectDisplay { t.append("镜像→\(d.mirrorsDisplay)") }
        print("[\(d.id)] \(d.name)  \(d.width)×\(d.height) (像素 \(d.pixelWidth)×\(d.pixelHeight)) @ \(ModeInfo.hzText(d.refreshRate))  \(t.joined(separator: ","))")
    }
    print("内建屏：\(DisplayManager.builtinState.zh) · 无头模式：\(HeadlessMode.statusSummary)")
case "modes":
    guard a.count >= 2, let id = UInt32(a[1]) else { usage(); exit(2) }
    let cur = DisplayManager.currentModeID(id)
    let all = a.contains("--all")
    if a.contains("--flat") {
        for m in DisplayManager.modes(id, includeUnusable: all) {
            print("\(m.id == cur ? "*" : " ") modeID=\(m.id)\t\(m.label)\(m.isUsable ? "" : " [不可用于桌面]")")
        }
    } else {
        for g in DisplayManager.resolutionGroups(id, includeUnusable: all) {
            let hidpi = g.isHiDPI ? " (HiDPI 像素 \(g.pixelWidth)×\(g.pixelHeight))" : ""
            print("\(g.width)x\(g.height)\(hidpi)  可选: \(g.ratesLabel)")
            for m in g.modes {
                print("   \(m.id == cur ? "*" : " ") \(ModeInfo.hzText(m.refreshRate))\tmodeID=\(m.id)\(m.isUsable ? "" : " [不可用于桌面]")")
            }
        }
        print("（* 为当前模式；用 set <ID> <modeID>、res 或 hz 切换）")
    }
case "set":
    guard a.count >= 3, let id = UInt32(a[1]), let mid = Int32(a[2]) else { usage(); exit(2) }
    run { try DisplayManager.setMode(display: id, modeID: mid, permanent: !a.contains("--session")) }
case "res":
    guard a.count >= 3, let id = UInt32(a[1]) else { usage(); exit(2) }
    let parts = a[2].lowercased().replacingOccurrences(of: "hz", with: "").split(separator: "@")
    let wh = parts[0].split(whereSeparator: { $0 == "x" || $0 == "×" })
    guard wh.count == 2, let w = Int(wh[0]), let h = Int(wh[1]) else { usage(); exit(2) }
    let hz = parts.count > 1 ? Double(parts[1]) : nil
    let hidpi: Bool? = a.contains("--hidpi") ? true : (a.contains("--no-hidpi") ? false : nil)
    run { try DisplayManager.setMode(display: id, width: w, height: h, hz: hz, hiDPI: hidpi, permanent: !a.contains("--session")) }
case "hz":
    guard a.count >= 3, let id = UInt32(a[1]), let hz = Double(a[2].lowercased().replacingOccurrences(of: "hz", with: "")) else { usage(); exit(2) }
    run { try DisplayManager.setRefreshRate(display: id, hz: hz, permanent: !a.contains("--session")) }
case "mirror-off-builtin": run { try DisplayManager.mirrorBuiltinToExternal() }
case "unmirror":
    guard a.count == 1 else { usage(); exit(2) }
    run { try DisplayManager.stopMirroring() }
case "disable-builtin":
    guard a.count == 1 else { usage(); exit(2) }
    do {
        try DisplayManager.disableBuiltin()
        print("关闭测试已启动，25 秒未确认将尝试恢复。确认实体外屏与鼠标正常后运行 betterscreen confirm-disable；立即恢复用 betterscreen revert-disable。")
    } catch { fputs("关闭测试失败: \(error)\n", stderr); exit(1) }
case "enable-builtin":
    guard a.count == 1 else { usage(); exit(2) }
    run { Store.autoEnabled = false; try DisplayManager.restoreBuiltin() }
case "status":
    #if arch(arm64)
    let archName = "Apple Silicon (arm64)"
    #elseif arch(x86_64)
    let archName = "Intel (x86_64)"
    #else
    let archName = "Unknown"
    #endif
    print("架构：\(archName) · 合盖：\(DisplaySafety.isLidClosed ? "是" : "否") · 电源：\(PowerManager.powerSource.zh)")
    print("内建屏：\(DisplayManager.builtinState.zh)\(DisplayManager.builtinID.map { "（ID \($0)）" } ?? "")")
    print("无头模式：\(HeadlessMode.statusSummary) · 快捷键：\(Store.headlessHotKey?.displayString ?? "未启用")（\(Store.headlessHotKeyCountdown)秒自动生效）")
    let hs = PrivilegedHelper.status()
    let sleepActive = hs.actualLidSleepDisabled ?? PowerManager.isLidSleepDisabled
    let persistDesc = hs.running
        ? (hs.persistedLidSleepDisabled == true ? "永久开启·重启保留·防覆盖" : "永久关闭")
        : "未安装后台服务"
    let reassertDesc = hs.reassertCount > 0 ? " · 已拦截外部重置 \(hs.reassertCount) 次" : ""
    print("合盖不休眠：\(sleepActive ? "已开启 (SleepDisabled = 1)" : "未开启 (SleepDisabled = 0)") [\(persistDesc)\(reassertDesc)] · 防空闲息屏：\(Store.keepAwakeEnabled ? "开" : "关")")
    let updateHint = hs.needsUpdate ? " · 可更新至 v\(PrivilegedHelper.protocolVersion)" : ""
    print("管理员后台服务：\(hs.running ? "运行中（免密 · v\(hs.version ?? "?")\(updateHint)）" : (hs.installed ? "已安装（未运行）" : "未安装（运行 betterscreen helper install 开启免密与重启保留）"))")
    print("自动模式：\(Store.autoEnabled ? "开" : "关")")
    print("自动配置：\(AutomaticDisplayPolicy.status)；独立失联监控：\(DisplayTrial.isMonitoring)")
    print("私有 API 符号：\(DisplayManager.privateDisableAvailable ? "可用（SkyLight）" : "不存在")")
    for e in DisplayManager.externals() {
        print("[\(e.id)] \(e.name) 记住的模式：\(ModeMemory.saved(for: e.id)?.label ?? "无")")
        print("    \(SoftwareLight.setting(for: e.id).summary)")
    }
case "auto":
    switch a.count > 1 ? a[1] : "status" {
    case "on": AutomaticDisplayPolicy.resume(); print("自动模式：开；\(AutomaticDisplayPolicy.status)（需菜单栏 App 运行）")
    case "off": Store.autoEnabled = false; print("自动模式：本次暂停；重新启动应用或登录后自动开启")
    default: print("自动模式：\(Store.autoEnabled ? "开" : "关")")
    }
case "forget":
    guard a.count >= 2, let id = UInt32(a[1]) else { usage(); exit(2) }
    ModeMemory.forget(id); print("已忘记")
case "restore":
    guard a.count >= 2, let id = UInt32(a[1]) else { usage(); exit(2) }
    run { if try ModeMemory.restore(id) == nil { print("无需恢复（无记录或已是该模式）") } }
case "scale":
    guard a.count >= 2, let id = UInt32(a[1]) else { usage(); exit(2) }
    if a.count >= 3, !a[2].hasPrefix("--") {
        let wh = a[2].lowercased().split(whereSeparator: { $0 == "x" || $0 == "×" })
        guard wh.count == 2, let w = Int(wh[0]), let h = Int(wh[1]) else { usage(); exit(2) }
        let hd: Bool? = a.contains("--hidpi") ? true : (a.contains("--no-hidpi") ? false : nil)
        run {
            let m = try DisplayManager.setScale(display: id, width: w, height: h, hiDPI: hd, permanent: !a.contains("--session"))
            print("已切换：\(m.label)")
        }
    } else {
        let n = DisplayManager.nativeSize(id)
        let cur = DisplayManager.currentScale(id)
        print("原生分辨率：\(n.width)×\(n.height)")
        let opts = DisplayManager.scaleOptions(id)
        for o in opts {
            let isCur = cur.map { $0.width == o.width && $0.height == o.height && $0.hiDPI == o.hiDPI } ?? false
            print("\(isCur ? "*" : " ") \(o.width)x\(o.height)\t\(o.label)  [\(o.tag)]  \(o.ratesLabel)")
        }
        if !opts.contains(where: { $0.hiDPI }) { print("提示：没有 HiDPI 模式，可运行 betterscreen hidpi \(id) on") }
    }
case "hidpi":
    guard a.count >= 2, let id = UInt32(a[1]) else { usage(); exit(2) }
    let path = HiDPIOverride.filePath(id)
    switch a.count > 2 ? a[2] : "status" {
    case "on":
        print("覆盖文件：\(path)")
        run { try HiDPIOverride.install(id, name: DisplayManager.name(of: id), via: .osascript) }
        print("请重新插拔显示器或注销/重启后生效，然后运行 betterscreen scale \(id) 查看 HiDPI 选项")
    case "off":
        run { try HiDPIOverride.remove(id, via: .osascript) }
        print("已移除 \(path)，重新插拔显示器或注销/重启后生效")
    default:
        print("覆盖文件：\(path)（\(HiDPIOverride.isInstalled(id) ? "已安装" : "未安装")）")
    }
case "login":
    switch a.count > 1 ? a[1] : "status" {
    case "on": run { if let w = try LoginAgent.enable() { print(w) } }
    case "off": run { try LoginAgent.disable() }
    default: print("登录时启动：\(LoginAgent.isInstalled ? "开" : "关")（\(LoginAgent.plistURL.path)）")
    }
case "update":
    let rest = Array(a.dropFirst())
    var action = "check"
    var seenAction = false
    var useGUIAuth = false
    for arg in rest {
        switch arg {
        case "--gui":
            useGUIAuth = true
        case "check", "install":
            if seenAction {
                fputs("错误: 重复的子命令参数 \"\(arg)\"\n", stderr)
                usage()
                exit(2)
            }
            action = arg
            seenAction = true
        default:
            fputs("错误: 未知参数 \"\(arg)\"\n", stderr)
            usage()
            exit(2)
        }
    }
    if action == "check" && useGUIAuth {
        fputs("错误: update check 不支持 --gui 参数\n", stderr)
        usage()
        exit(2)
    }
    switch action {
    case "check":
        do {
            let result = try runAsync { try await UpdateManager.checkForUpdate() }
            Store.lastUpdateCheckAt = Date().timeIntervalSince1970
            switch result {
            case .upToDate(let current):
                print("✅ 当前已是最新版本：BetterScreen v\(current)（\(UpdateManager.hostArch)）")
            case .updateAvailable(let current, let release):
                print("🆕 发现新版本：BetterScreen v\(release.version)（当前 v\(current)）")
                print("   标题：\(release.title)")
                print("   安装包：\(release.assetName)")
                print("   发布页：\(release.htmlURL.absoluteString)")
                print("   运行 betterscreen update install 即可下载、校验并更新应用。")
            }
        } catch {
            fputs("检查更新失败: \(error)\n", stderr)
            exit(1)
        }
    case "install":
        do {
            let check = try runAsync { try await UpdateManager.checkForUpdate() }
            Store.lastUpdateCheckAt = Date().timeIntervalSince1970
            switch check {
            case .upToDate(let current):
                print("✅ 当前已是最新版本：BetterScreen v\(current)，无需更新。")
            case .updateAvailable(let current, let release):
                print("发现新版本 v\(release.version)（当前 v\(current)），开始安全更新…")
                fflush(stdout)
                let mode: PowerManager.AuthMode = useGUIAuth ? .osascript : .sudoOrPrompt
                let outcome = try runAsync {
                    try await UpdateManager.downloadAndInstall(
                        release: release,
                        authMode: mode,
                        callerIsGUIApp: false
                    ) { stage in
                        print("  → \(stage.zh)")
                        fflush(stdout)
                    }
                }
                switch outcome {
                case .replacedAndRelaunched(let path), .replacedPendingRelaunch(let path):
                    print("✅ 已更新至 BetterScreen v\(release.version) 并重新启动（\(path)）")
                }
            }
        } catch {
            fputs("更新失败: \(error)\n", stderr)
            exit(1)
        }
    default:
        usage()
        exit(2)
    }
case "light":
    guard a.count >= 2, let id = UInt32(a[1]) else { usage(); exit(2) }
    requireOnlineDisplay(id)
    if a.count >= 3, let v = Int(a[2].replacingOccurrences(of: "%", with: "")) {
        let st = (try? SoftwareLight.update(id, brightness: v, applyNow: false)) ?? SoftwareLight.setting(for: id)
        deliverLight(id, st, hold: a.contains("--hold"))
    } else {
        print("[\(id)] \(SoftwareLight.setting(for: id).summary)")
    }
case "temp":
    guard a.count >= 2, let id = UInt32(a[1]) else { usage(); exit(2) }
    requireOnlineDisplay(id)
    if a.count >= 3, !a[2].hasPrefix("--") {
        let v: Int?
        switch a[2].lowercased() {
        case "cool", "cold", "冷": v = 20
        case "standard", "neutral", "标准": v = 50
        case "warm", "暖": v = 80
        default: v = Int(a[2])
        }
        guard let t = v else { usage(); exit(2) }
        let st = (try? SoftwareLight.update(id, temperature: t, applyNow: false)) ?? SoftwareLight.setting(for: id)
        deliverLight(id, st, hold: a.contains("--hold"))
    } else {
        print("[\(id)] \(SoftwareLight.setting(for: id).summary)")
    }
case "scene":
    guard a.count >= 3, let id = UInt32(a[1]), let sc = LightScene(arg: a[2]) else { usage(); exit(2) }
    requireOnlineDisplay(id)
    let st = (try? SoftwareLight.applyScene(id, sc, applyNow: false)) ?? SoftwareLight.setting(for: id)
    deliverLight(id, st, hold: a.contains("--hold"))
case "light-reset":
    guard a.count >= 2, let id = UInt32(a[1]) else { usage(); exit(2) }
    requireOnlineDisplay(id)
    if SoftwareLight.appIsRunning {
        _ = SoftwareLight.reset(id, applyNow: false)
        SoftwareLight.postChanged()
        print("已通知菜单栏 App 恢复 ✅")
    } else {
        _ = SoftwareLight.reset(id)
        print("已恢复软件调整 ✅")
    }
case "remote":
    let sub = a.count > 1 ? a[1].lowercased() : ""
    let name = a.count > 2 ? a[2].lowercased() : ""
    let hours = a.count > 3 ? (Int(a[3]) ?? 24) : 24
    let code: Int32 = MainActor.assumeIsolated {
        switch (sub, name) {
        case ("dump", "uu"): return UUDump.run()
        case ("dump", "crossdesk"): return CrossDeskDump.run()
        case ("dump", "asklink"): return AskLinkDump.run()
        case ("dump", "rustdesk"): return RustDeskDump.run()
        case ("check", "uu"): return UUCheckRun.run(hours: hours)
        case ("check", "crossdesk"): return CrossDeskCheckRun.run(hours: hours)
        case ("check", "asklink"): return AskLinkCheckRun.run(hours: hours)
        case ("check", "rustdesk"): return RustDeskCheckRun.run(hours: hours)
        default:
            fputs("用法: betterscreen remote <dump|check> <uu|crossdesk|asklink|rustdesk> [小时]\n", stderr)
            return 2
        }
    }
    exit(code)
default: usage()
}
