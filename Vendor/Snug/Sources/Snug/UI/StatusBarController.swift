// 菜单栏：顶上一行说清此刻的状态（远程中 · 设备 · 正在看哪块屏）；设置、关于（摆到点的那块屏）、退出。
// 触摸模式的屏上的操作在屏上的面板里，桌面模式的屏的 App 资源库在屏幕左边缘的小竖条里。每次展开都按 AppState 现做，和设置窗口永远一致
import AppKit
import Observation
import SnugCore
import SwiftUI

@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let state: AppState
    private let intents: any AppIntents
    private let navigation: any Navigation

    init(state: AppState, intents: any AppIntents, navigation: any Navigation) {
        self.state = state
        self.intents = intents
        self.navigation = navigation
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        item.button?.image = Self.icon
        refreshButton()
    }

    /// 菜单栏图标：SF Symbols，同原型（系统图标本身就是模板图，深色菜单栏自动反白）
    private static let icon: NSImage? = NSImage(systemSymbolName: "iphone.radiowaves.left.and.right", accessibilityDescription: "远程触控")?
        .withSymbolConfiguration(.init(pointSize: 14, weight: .medium))

    /// 屏都关着、没有权限时图标变灰；提示文字随状态变
    private func refreshButton() {
        withObservationTracking {
            item.button?.appearsDisabled = !state.config.screens.contains(where: \.enabled) || !state.accessibilityTrusted
            item.button?.toolTip = "BetterScreen 远控：\(StatusText(state).headline)"
        } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.refreshButton() } }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(status())
        // 断开了还在等重连的 15 秒里给个出口，不用干等（issue #29）
        if state.connection == .reconnecting { menu.addItem(action("立即结束本次远程", #selector(endSessionNow), symbol: "xmark.circle")) }
        if state.legacyAppRunning { menu.addItem(action("退出旧版 UU远程伴侣", #selector(quitLegacy), symbol: "xmark.circle")) }
        // 主屏常驻、本机看不到时，菜单栏是回到 Mac 前最好找的出口
        if state.config.mainScreen != nil { menu.addItem(action("取消设为主屏", #selector(cancelMain), symbol: "menubar.rectangle")) }
        menu.addItem(.separator())
        let settings = action("设置…", #selector(openSettings), key: ",", symbol: "gearshape")
        // 有新版本：系统的菜单角标，更新在设置的通用页里
        if state.update.hasNewVersion { settings.badge = NSMenuItemBadge(string: "新版本") }
        menu.addItem(settings)
        menu.addItem(action("关于远程触控", #selector(openAbout), symbol: "info.circle"))
        menu.addItem(.separator())
        menu.addItem(action("退出 BetterScreen", #selector(quit), key: "q", symbol: "power"))
    }

    /// 最上面一行：状态图标块 + 此刻的状态和一行说明。只看不点，所以用自定义视图（不会高亮）
    private func status() -> NSMenuItem {
        let view = NSHostingView(rootView: MenuStatusView(text: StatusText(state), status: state.status))
        view.frame.size = view.fittingSize
        view.autoresizingMask = [.width]
        let it = NSMenuItem()
        it.view = view
        return it
    }

    private func action(_ title: String, _ sel: Selector, key: String = "", symbol: String) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        it.target = self
        it.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        return it
    }

    @objc private func quitLegacy() { intents.quitLegacyApp() }
    @objc private func cancelMain() { intents.setMainScreen(nil) }
    @objc private func endSessionNow() { intents.endSessionNow() }
    @objc private func openSettings() { navigation.openSettings(on: clickedScreen?.displayID) }
    @objc private func openAbout() { navigation.openAbout(on: clickedScreen?.displayID) }
    @objc private func quit() { intents.quit() }

    /// 点的是哪块屏的菜单栏：菜单栏图标跟着活动的那块屏走
    private var clickedScreen: NSScreen? { item.button?.window?.screen }
}

struct MenuStatusView: View {
    let text: StatusText
    let status: StatusToken

    var body: some View {
        HStack(spacing: MacTokens.Space.s) {
            Image(systemName: status.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: MacTokens.Size.iconTile, height: MacTokens.Size.iconTile)
                .background(status.color.gradient, in: RoundedRectangle(cornerRadius: MacTokens.Radius.iconTile, style: .continuous))
            VStack(alignment: .leading, spacing: MacTokens.Space.xxs) {
                Text(text.headline).font(.system(size: MacTokens.Font.body.size, weight: .medium))
                if let detail = text.detail { Text(detail).font(.system(size: MacTokens.Font.callout.size)).foregroundStyle(.secondary) }
            }
        }
        .fixedSize()
        .padding(.horizontal, 14)
        .padding(.vertical, MacTokens.Space.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
