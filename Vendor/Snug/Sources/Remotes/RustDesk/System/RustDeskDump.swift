// --dump-remote rustdesk：打印从 RustDesk 读到的东西和此刻的屏幕。推流屏按最近一小时的日志行回放到此刻
// （正式运行还会在没人连着时清掉，这里回放不出那一步：一小时内 RustDesk 崩过、没打停推的，在推的序号会多出旧的）。
// 只读，不碰 RustDesk、不碰屏幕
import Foundation
import RemoteRustDesk
import SnugCore
import SnugSystem

@MainActor
package enum RustDeskDump {
    static let replayHours = 1

    package static func run() -> Int32 {
        print("屏幕：")
        RemoteCheckTools.displayLines().forEach { print($0) }
        if let (url, version) = RemoteCheckTools.installedApp(bundleID: RustDeskRemote.bundleID) {
            print("RustDesk：\(url.path)（版本 \(version ?? "未知")，上次核对的是 \(RustDeskRemote.verifiedVersion)）")
        } else {
            print("RustDesk：没装（按 \(RustDeskRemote.bundleID) 找不到）")
        }
        let connections: Int?
        do {
            let count = try RustDeskIPC.connections()
            if count == nil { print("连接数：IPC 没人听，按 0 算（RustDesk 没在运行？）") }
            connections = count ?? 0
        } catch {
            print("连接数：问不到（\(error)）")
            connections = nil
        }
        var streams = RustDeskStreams()
        let since = Date().addingTimeInterval(-TimeInterval(replayHours) * 3600)
        let lines = (RustDeskLogs.lines(since: since) ?? []).compactMap { RustDeskLogLine($0[...]) }.filter { $0.date >= since }
        lines.forEach { streams.take($0.event) }
        print("日志：\(RustDeskLogs.current.map(\.path).joined(separator: "、"))；最近 \(replayHours) 小时认出 \(lines.count) 行")
        print("在推的序号：" + (streams.active.isEmpty ? "没有" : streams.active.sorted().map(String.init).joined(separator: "、")))
        let observation = RustDeskRemote.observation(connections: connections, streamed: streams.streamed)
        print("在场：\(observation.present ? "是" : "否")（\(observation.evidence)）；推的屏：\(observation.streamedDisplay.map { "#\($0)" } ?? "不知道")")
        return connections == nil ? 1 : 0
    }
}
