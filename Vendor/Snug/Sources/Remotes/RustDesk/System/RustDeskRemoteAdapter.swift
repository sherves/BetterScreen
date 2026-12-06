// RustDesk 的适配器：每拍问一次 IPC 判在场，同步（见 RustDeskIPC），问不到就退避（RustDeskBackoff）；
// 再看一眼被控端日志新长出来的行，跟着它在推哪块屏（RustDeskStreams）
import Foundation
import RemoteRustDesk
import SnugCore
import SnugSystem

@MainActor
package final class RustDeskRemoteAdapter: RemoteAdapter {
    package static let identity = RustDeskRemote.identity
    /// 上一拍问不到连接数的原因：只在开始问不到、原因变了、恢复时记，不每拍刷日志
    private var ipcFailure: String?
    private var backoff = RustDeskBackoff()
    private var tails = RustDeskLogs.current.map { LogTail(url: $0) }
    /// 上一拍读不了的日志和原因，同上
    private var logFailure: String?
    private var streams = RustDeskStreams()

    package init() {}

    package func start() {}
    package func stop() {}

    package func sample(wallClock: Date) -> RemoteObservation {
        let connections = self.connections()
        // 没人连着时清掉记的推流：被控端崩溃没打停推的、Snug 启动时从日志末尾读到的旧会话，都说明不了下一次。
        // 问不到（nil）不清：只是这一拍没问到，清了要等下次换屏才认得回来
        if connections == 0 { streams = RustDeskStreams() }
        let before = streams.streamed
        readLogs()
        if streams.streamed != before, let display = streams.streamed { Log.info("RustDesk 推的屏：#\(display)") }
        return RustDeskRemote.observation(connections: connections, streamed: streams.streamed)
    }

    /// 问不到（含退避中跳过的拍）为 nil；RustDesk 没在运行为 0
    private func connections() -> Int? {
        guard backoff.shouldAsk() else { return nil }
        var failure: String?
        var count: Int?
        do {
            count = try RustDeskIPC.connections() ?? 0
        } catch {
            failure = "\(error)"
        }
        backoff.record(succeeded: failure == nil)
        if failure != ipcFailure {
            if let failure { Log.error("问不到 RustDesk 的连接数（\(failure)）：认不出它的远程，之后隔几拍再问，最长约 16 秒") }
            else { Log.info("RustDesk 的连接数又问得到了") }
        }
        ipcFailure = failure
        return count
    }

    /// 两份各读各的：一份读不了（比如目录被 sudo 建成了 root 的）不耽误另一份
    private func readLogs() {
        var failures: [String] = []
        for index in tails.indices {
            do {
                for line in try tails[index].poll() {
                    if let event = RustDeskLogLine(line)?.event { streams.take(event) }
                }
            } catch {
                failures.append("\(tails[index].url.path)：\(error)")
            }
        }
        let failure = failures.isEmpty ? nil : failures.joined(separator: "；")
        if failure != logFailure {
            if let failure { Log.error("读不了 RustDesk 的日志（\(failure)）：跑着被控端的若是这份，就看不出它在推哪块屏") }
            else { Log.info("RustDesk 的日志又读得到了") }
        }
        logFailure = failure
    }
}
