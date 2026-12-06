// RustDesk 被控端日志里 Snug 认的几句（源码依据 1.5.3）。日志在 ~/Library/Logs/RustDesk/，装了服务的在 server/ 下（目录按进程参数命名，
// src/core_main.rs）；正在写的是 RustDesk_rCURRENT.log，满 16MB 或过一天改名加时间戳、再开新的（hbb_common src/lib.rs）。
// 级别写死 debug、每行直接写盘，所以 DEBUG 行也一定有、不晚到。
// 一行：[yyyy-MM-dd HH:mm:ss.ffffff ±hh:mm] 级别 [源文件:行] 内容。时间带时区，读出来就是时刻。
// 只认几句的固定写法，不看源文件和行号（版本一变就挪）；认不出的行一律忽略
import Foundation
import SnugCore

package struct RustDeskLogLine: Equatable, Sendable {
    package enum Event: Equatable, Sendable {
        /// 开推第 monitor 块屏（src/server/video_service.rs 的 Raii::new）
        case streamStarted(monitor: Int)
        /// 停推（Raii 释放）：断开、换屏、显示器变了重开都会打
        case streamStopped(monitor: Int)
        /// 第 monitor 路推的是哪块屏：每次开推时打（run 里那句 debug），name 就是 CGDirectDisplayID。
        /// 显示器一变，在推的那路停了重开（switch to refresh），再打一遍；「Displays changed」那句只是把屏的列表发给新来的控制端，不看
        case streamDisplay(monitor: Int, display: DisplayID)
    }

    package var date: Date
    package var event: Event

    /// 认的几句的固定写法。前两句的屏名是 monitor 加序号（get_service_name），摄像头那路是 camera，不认
    static let streamStarted = "new video service: monitor"
    static let streamStopped = "stop video service: monitor"
    static let streamDisplay = "#displays="
    static let displayName = ", name:"
    static let currentMonitor = ", current="
    /// 自检拿它们去 RustDesk 的程序里找（格式串在程序里是断开的几段），找不到就是改了写法
    package static let phrases = ["new video service: ", "stop video service: ", streamDisplay, currentMonitor, displayName]

    /// 认不出的行（别的句子、没写完的半行）为 nil
    package init?(_ line: Substring) {
        guard let date = Self.date(ofLine: line), let close = line.firstIndex(of: "]"),
              let event = Self.event(line[line.index(after: close)...]) else { return nil }
        self.date = date
        self.event = event
    }

    /// 行首时间戳的时刻；不以时间戳开头的行（多行报错的续行）为 nil
    private static func date(ofLine line: Substring) -> Date? {
        guard line.first == "[", let close = line.firstIndex(of: "]") else { return nil }
        return date(line[line.index(after: line.startIndex)..<close])
    }

    private static func event(_ rest: Substring) -> Event? {
        if let monitor = number(after: streamStarted, in: rest) { return .streamStarted(monitor: monitor) }
        if let monitor = number(after: streamStopped, in: rest) { return .streamStopped(monitor: monitor) }
        if rest.contains(streamDisplay), let monitor = number(after: currentMonitor, in: rest),
           let name = number(after: displayName, in: rest), let display = DisplayID(exactly: name) {
            return .streamDisplay(monitor: monitor, display: display)
        }
        return nil
    }

    /// marker 后面紧跟的十进制数
    private static func number(after marker: String, in text: Substring) -> Int? {
        guard let range = text.range(of: marker) else { return nil }
        return Int(text[range.upperBound...].prefix { $0.isASCII && $0.isNumber })
    }

    /// 「2026-12-03 19:00:16.252200 -08:00」
    private static func date(_ stamp: Substring) -> Date? {
        let parts = stamp.split(separator: " ")
        guard parts.count == 3, let sign = parts[2].first, sign == "+" || sign == "-" else { return nil }
        let day = parts[0].split(separator: "-").compactMap { Int($0) }
        let time = parts[1].split(whereSeparator: { ":.".contains($0) })
        let offset = parts[2].dropFirst().split(separator: ":").compactMap { Int($0) }
        let clock = time.compactMap { Int($0) }
        guard day.count == 3, clock.count == 4, offset.count == 2,
              let zone = TimeZone(secondsFromGMT: (sign == "-" ? -1 : 1) * (offset[0] * 3600 + offset[1] * 60)) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let components = DateComponents(year: day[0], month: day[1], day: day[2], hour: clock[0], minute: clock[1], second: clock[2])
        return calendar.date(from: components).map { $0 + Double(clock[3]) / pow(10, Double(time[3].count)) }
    }
}
