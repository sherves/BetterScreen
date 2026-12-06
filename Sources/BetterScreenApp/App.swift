import SwiftUI
import AppKit
import Darwin
import DisplayCore
import SnugCore
import SnugRuntime

@main
struct BetterScreenApp: App {
    @NSApplicationDelegateAdaptor(BetterScreenAppDelegate.self) private var appDelegate
    // 不在 App 根层级使用 @StateObject，避免 Model 后台状态变更触发 MenuBarExtra.label 反复重绘状态栏图标
    private let model = Model.shared
    private static let cachedMenuIcon: NSImage? = {
        guard let url = Bundle.main.url(forResource: "MenuIcon", withExtension: "png"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.size = NSSize(width: 22, height: 22)
        image.isTemplate = true
        return image
    }()
    init() { NSApplication.shared.setActivationPolicy(.accessory) } // 仅菜单栏，无 Dock 图标
    var body: some Scene {
        MenuBarExtra { MenuView(m: model) } label: {
            if let image = Self.cachedMenuIcon {
                Image(nsImage: image)
                    .accessibilityLabel("BetterScreen")
            } else {
                Image(systemName: "display").accessibilityLabel("BetterScreen")
            }
        }
            .menuBarExtraStyle(.window)
    }
}

@MainActor
final class BetterScreenAppDelegate: NSObject, NSApplicationDelegate {
    private var signalSources: [DispatchSourceSignal] = []
    private var terminationDone = false
    private var terminationPending = false
    private var appKitTerminationWaitingReply = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    self?.handleTerminationSignal()
                }
            }
            src.resume()
            signalSources.append(src)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if terminationDone || !SnugHost.shared.isRunning {
            SoftwareLight.flushPendingSaves()
            Log.flush()
            return .terminateNow
        }
        appKitTerminationWaitingReply = true
        beginTerminationCleanupIfNeeded()
        return .terminateLater
    }

    private func handleTerminationSignal() {
        guard !terminationDone else { return }
        if !SnugHost.shared.isRunning {
            SoftwareLight.flushPendingSaves()
            Log.flush()
            terminationDone = true
            if appKitTerminationWaitingReply {
                appKitTerminationWaitingReply = false
                NSApp.reply(toApplicationShouldTerminate: true)
            } else {
                NSApp.terminate(nil)
            }
            return
        }
        beginTerminationCleanupIfNeeded()
    }

    private func beginTerminationCleanupIfNeeded() {
        guard !terminationPending else { return }
        terminationPending = true
        SoftwareLight.flushPendingSaves()
        SnugHost.shared.prepareForAppTermination(timeout: 8) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                SoftwareLight.flushPendingSaves()
                Log.flush()
                self.terminationDone = true
                self.terminationPending = false
                if self.appKitTerminationWaitingReply {
                    self.appKitTerminationWaitingReply = false
                    NSApp.reply(toApplicationShouldTerminate: true)
                } else {
                    NSApp.terminate(nil)
                }
            }
        }
    }
}
