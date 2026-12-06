// RustDesk 的日志文件（格式见 RustDeskLogLine）。被控端在哪个进程跑，推流的几行就写在哪个目录：
// 没装服务时是界面进程，写 ~/Library/Logs/RustDesk/；装了服务是 `RustDesk --server`，写同目录下的 server/（src/core_main.rs）。
// 两处都跟着读：不跑被控端的那份不会有推流的行
import Foundation

enum RustDeskLogs {
    static let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/RustDesk")
    static let directories = [directory, directory.appendingPathComponent("server")]
    /// 正在写的那几份：运行时跟着读新追加的行（LogTail）
    static let current = directories.map { $0.appendingPathComponent("RustDesk_rCURRENT.log") }

    /// 自检回看：since 之后写过的几份（滚动出去的改名加了时间戳，RustDesk_r2026-12-03_07-13-53.log），原文按时间顺序拼起来。
    /// 这段时间 RustDesk 没写过日志为空；两个目录都读不了（没装过、没权限）为 nil。有却读不了的文件在标准错误说明
    static func lines(since: Date) -> [String]? {
        var files: [(url: URL, modified: Date)] = []
        var listed = false
        for directory in directories {
            guard let urls = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey]) else { continue }
            listed = true
            for url in urls where url.lastPathComponent.hasPrefix("RustDesk_r") && url.pathExtension == "log" {
                guard let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                      modified >= since else { continue }
                files.append((url, modified))
            }
        }
        guard listed else { return nil }
        var lines: [String] = []
        for file in files.sorted(by: { $0.modified < $1.modified }) {
            do {
                // 末尾可能有写了一半的多字节字符：按字节解码，不让它连累前面的行
                lines += String(decoding: try Data(contentsOf: file.url), as: UTF8.self).split(separator: "\n").map(String.init)
            } catch {
                FileHandle.standardError.write(Data("读不了 \(file.url.path)：\(error)\n".utf8))
            }
        }
        return lines
    }
}
