// RustDesk 兼容自检（snug dev remote-check rustdesk → Snug --check-remote rustdesk）：RustDesk 一更新，把 Snug 依赖它的几处逐项核对。
// 这里只做判定，事实由系统部分（RemoteRustDeskSystem 的 RustDeskCheckRun）收集：RustDesk 的安装、程序里还有没有 Snug 认的那几句、
// 此刻的连接数、一段时间内被控端的日志和 Snug 自己的日志、ID 服务器设没设。只看、不碰 RustDesk，所以要先用手机照常连一次再回看
import Foundation
import SnugCore

package enum RustDeskCheck {
    /// 停推后隔这么久内又开推，算同一次远程：显示器一变、换编码，在推的那路停了重开，中间只隔一百多毫秒
    static let restartGap: TimeInterval = 2
    /// 设置里「ID 服务器」存在 RustDesk2.toml 的 [options] 下这一项
    static let serverOption = "custom-rendezvous-server"

    /// 系统部分（RustDeskCheckRun）收集到的事实
    package struct Facts: Sendable {
        package var hours: Int
        /// 回看的起点（此刻往前 hours 小时）
        package var since: Date
        /// RustDesk 的版本；没装为 nil
        package var version: String?
        /// 包里的程序（包内路径）
        package var programs: [String]
        /// 在 RustDesk 的程序里找得到的句子（问连接数那一句、日志里认的几句，原文）
        package var foundInProgram: Set<String>
        package var connections: Connections
        /// 被控端日志里回看起点之后写过的几份，原文（旧的在前）；日志目录读不了为 nil
        package var log: [String]?
        /// Snug 日志的原文（滚动过的旧日志在前）
        package var snugLog: [String]
        /// RustDesk 的配置原文（RustDesk2.toml）；读不到为 nil
        package var config: String?

        package init(hours: Int, since: Date, version: String?, programs: [String], foundInProgram: Set<String>,
                     connections: Connections, log: [String]?, snugLog: [String], config: String?) {
            self.hours = hours
            self.since = since
            self.version = version
            self.programs = programs
            self.foundInProgram = foundInProgram
            self.connections = connections
            self.log = log
            self.snugLog = snugLog
            self.config = config
        }
    }

    /// 此刻问到的已授权远程桌面连接数
    package enum Connections: Equatable, Sendable {
        case count(Int)
        /// IPC 没人听（socket 不在）；running：RustDesk 此刻在不在运行
        case notListening(running: Bool)
        /// 问不到，带原因
        case unreadable(String)
    }

    package static func describe(_ connections: Connections) -> String {
        switch connections {
        case .count(let count): "连接数：\(count)"
        case .notListening(let running): "连接数：IPC 没人听（RustDesk \(running ? "在运行" : "没在运行")）"
        case .unreadable(let reason): "连接数：问不到（\(reason)）"
        }
    }

    package static func evaluate(_ f: Facts) -> [RemoteCheck.Item] {
        guard let version = f.version else { return [RemoteCheck.notInstalled(RustDeskRemote.identity, bundleID: RustDeskRemote.bundleID)] }
        let lines = f.log.map { $0.compactMap { RustDeskLogLine($0[...]) }.filter { $0.date >= f.since } }
        let snug = SnugLogDigest(lines: f.snugLog, since: f.since, remote: RustDeskRemote.identity.logName)
        var items = [RemoteCheck.installed(RustDeskRemote.identity, version: version, verified: RustDeskRemote.verifiedVersion, scope: "最近 \(f.hours) 小时"),
                     injector(f), connections(f), phrases(f), server(f), sessions(lines, snug, f)]
        if let lines, let item = displays(lines, snug) { items.append(item) }
        return items
    }

    /// 取证材料里的日志：只放回看起点之后、Snug 认得出的那几行。其余的行里有对方地址、服务器地址和本机 ID
    package static func evidence(_ lines: [String], since: Date) -> [String] {
        lines.filter { RustDeskLogLine($0[...]).map { $0.date >= since } ?? false }
    }

    /// 配置里设没设自建 ID 服务器：只看 [options] 下那一项有没有值，不读值本身
    package static func usesOwnServer(config: String) -> Bool {
        var inOptions = false
        for raw in config.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") { inOptions = line == "[options]"; continue }
            guard inOptions, let equals = line.firstIndex(of: "="),
                  line[..<equals].trimmingCharacters(in: .whitespaces) == serverOption else { continue }
            return !line[line.index(after: equals)...].trimmingCharacters(in: CharacterSet(charactersIn: " '\"")).isEmpty
        }
        return false
    }

    // MARK: 逐项

    /// 手势只接管这个进程注入的事件（和运行时用同一个匹配）：改名后手势全部退成原样放行，别处看不出来
    private static func injector(_ f: Facts) -> RemoteCheck.Item {
        let source = RustDeskRemote.identity.injector
        let found = f.programs.filter { source.matches(executablePath: $0) }
        guard !found.isEmpty else {
            return RemoteCheck.Item(status: .fail, title: "注入进程",
                                    detail: "包里没有叫 \(source.executableName) 的程序：手势只接管它发来的事件，改名后手势全部退成原样放行")
        }
        return RemoteCheck.Item(status: .ok, title: "注入进程", detail: "\(found.joined(separator: "、"))：手势按它认操作来源")
    }

    /// 判在场全靠这一问：程序里没了这一句、或者问不到，连接检测就失效
    private static func connections(_ f: Facts) -> RemoteCheck.Item {
        guard f.foundInProgram.contains(RustDeskWire.query) else {
            return RemoteCheck.Item(status: .fail, title: "会话信号",
                                    detail: "程序里找不到「\(RustDeskWire.query)」：RustDesk 改了本机 IPC，Snug 认不出远程（连接检测全部失效）")
        }
        switch f.connections {
        case .count(let count):
            return RemoteCheck.Item(status: .ok, title: "会话信号",
                                    detail: "本机 IPC 问得到已授权的远程桌面连接数，Snug 按它判在场；此刻 \(count == 0 ? "没人远程" : "\(count) 个连接")")
        case .notListening(running: true):
            return RemoteCheck.Item(status: .fail, title: "会话信号", detail: "RustDesk 开着，本机 IPC 却没人听：换了 socket 路径？Snug 认不出远程（连接检测全部失效）")
        case .notListening(running: false):
            return RemoteCheck.Item(status: .warn, title: "会话信号", detail: "RustDesk 没在运行，本机 IPC 没核对到：打开 RustDesk 再跑")
        case .unreadable(let reason):
            return RemoteCheck.Item(status: .fail, title: "会话信号", detail: "本机 IPC 问不到连接数（\(reason)），Snug 认不出远程")
        }
    }

    /// 日志里认的那几句：只用来认推流屏和自检，判在场不靠它们，所以缺了只需留意
    private static func phrases(_ f: Facts) -> RemoteCheck.Item {
        let missing = RustDeskLogLine.phrases.filter { !f.foundInProgram.contains($0) }
        guard missing.isEmpty else {
            return RemoteCheck.Item(status: .warn, title: "日志写法",
                                    detail: "程序里找不到 \(missing.map { "「\($0)」" }.joined(separator: "、"))：日志改了写法，认推流屏和自检跟着失灵（判在场不受影响）")
        }
        return RemoteCheck.Item(status: .ok, title: "日志写法", detail: "认推流屏和自检要认的 \(RustDeskLogLine.phrases.count) 段程序里都有")
    }

    /// RustDesk 每次从不推到开推（停推超过 restartGap 才算，见上），就是一次远程开始：Snug 有没有记到连入
    private static func sessions(_ lines: [RustDeskLogLine]?, _ snug: SnugLogDigest, _ f: Facts) -> RemoteCheck.Item {
        guard let lines else {
            return RemoteCheck.Item(status: .warn, title: "远程记录", detail: "读不了 RustDesk 的日志目录（~/Library/Logs/RustDesk），远程记录与推流屏无从核对")
        }
        var active: Set<Int> = []
        var idleSince: Date?
        var began: [Date] = []
        for line in lines {
            switch line.event {
            case .streamStarted(let monitor):
                if active.isEmpty, idleSince.map({ line.date.timeIntervalSince($0) > restartGap }) ?? true { began.append(line.date) }
                active.insert(monitor)
            case .streamStopped(let monitor):
                active.remove(monitor)
                if active.isEmpty { idleSince = line.date }
            case .streamDisplay: break
            }
        }
        return RemoteCheck.sessions(began: began, detected: snug.detections.map(\.date), remote: RustDeskRemote.identity, event: "开推",
                                    affects: "认推流屏", retry: "用手机连一次", hours: f.hours)
    }

    /// 日志里推过哪几块屏，其中有没有 Snug 的：屏号认不出来，多屏时资源库刷新、交还键盘就不准
    private static func displays(_ lines: [RustDeskLogLine], _ snug: SnugLogDigest) -> RemoteCheck.Item? {
        var seen: [DisplayID] = []
        for case .streamDisplay(_, let display) in lines.map(\.event) where !seen.contains(display) { seen.append(display) }
        guard !seen.isEmpty else { return nil }
        let list = seen.map { "#\($0)" + (snug.snugDisplays.contains($0) ? "（Snug 的屏）" : "") }.joined(separator: "、")
        guard seen.contains(where: snug.snugDisplays.contains) else {
            return RemoteCheck.Item(status: .info, title: "推流屏", detail: "RustDesk 推过 \(list)；没推过 Snug 的屏，切到 Snug 的屏再跑一次才核对得了")
        }
        return RemoteCheck.Item(status: .ok, title: "推流屏", detail: "RustDesk 推过 \(list)，屏号对得上")
    }

    /// 只支持自建服务器：官方公共服务器在海外，国内基本连不上（见 docs/remotes/rustdesk/self-hosted.md）
    private static func server(_ f: Facts) -> RemoteCheck.Item {
        guard let config = f.config else {
            return RemoteCheck.Item(status: .info, title: "ID 服务器", detail: "读不到 RustDesk 的配置，看不出设没设自建服务器")
        }
        guard usesOwnServer(config: config) else {
            return RemoteCheck.Item(status: .warn, title: "ID 服务器", detail: "没设自建 ID 服务器：Snug 只支持自建服务器，官方公共服务器国内基本连不上")
        }
        return RemoteCheck.Item(status: .ok, title: "ID 服务器", detail: "设了自建 ID 服务器")
    }
}
