// 问 RustDesk 已授权的远程桌面连接数（报文见 RustDeskWire）。每拍在主线程同步问一次：实测 200 次中位 0.16ms、最长 0.56ms，
// 读写各带超时，RustDesk 卡住时一拍最多耽误这么久（连着问不到就退避，见 RustDeskBackoff）。只读：不改 socket，不碰 RustDesk 的配置
import Darwin
import Foundation
import RemoteRustDesk

enum RustDeskIPC {
    static let timeout: TimeInterval = 0.1
    /// 跑着被控端的进程建的 socket，按用户分（hbb_common config.rs 的 ipc_path）
    static let socketPath = "/tmp/RustDesk-\(geteuid())/ipc"

    enum Failure: Error, CustomStringConvertible {
        case timedOut
        /// 回完整的一帧之前对端关了
        case closed
        case system(String, Int32)

        var description: String {
            switch self {
            case .timedOut: "等了 \(Int(RustDeskIPC.timeout * 1000))ms 没回"
            case .closed: "没回完就断了"
            case .system(let step, let code): "\(step)失败：\(String(cString: strerror(code)))"
            }
        }
    }

    /// 已授权的远程桌面连接数；没人听（socket 不在、拒绝连接）为 nil：RustDesk 没在运行，或者换了 socket 路径
    static func connections() throws -> Int? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw Failure.system("建 socket", errno) }
        defer { close(fd) }
        var wait = timeval(tv_sec: 0, tv_usec: Int32(timeout * 1_000_000))
        var noSignal: Int32 = 1
        guard setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size)) == 0,
              setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size)) == 0,
              setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
            throw Failure.system("设超时", errno)
        }
        guard try connect(fd) else { return nil }
        try send(fd, RustDeskWire.request)
        return try RustDeskWire.connections(in: receive(fd))
    }

    /// 连上为 true；没人听为 false
    private static func connect(_ fd: Int32) throws -> Bool {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: socketPath.utf8.prefix($0.count - 1)) }
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard result == 0 else {
            if errno == ENOENT || errno == ECONNREFUSED { return false }
            throw Failure.system("连接", errno)
        }
        return true
    }

    private static func send(_ fd: Int32, _ data: Data) throws {
        try data.withUnsafeBytes { bytes in
            var sent = 0
            while sent < bytes.count {
                let count = Darwin.send(fd, bytes.baseAddress! + sent, bytes.count - sent, 0)
                guard count > 0 else { throw failure(of: "发送") }
                sent += count
            }
        }
    }

    private static func receive(_ fd: Int32) throws -> Data {
        var received = Data()
        var buffer = [UInt8](repeating: 0, count: 256)
        while true {
            if let body = try RustDeskWire.body(of: received) { return body }
            let count = recv(fd, &buffer, buffer.count, 0)
            guard count > 0 else { throw count == 0 ? Failure.closed : failure(of: "接收") }
            received.append(contentsOf: buffer.prefix(count))
        }
    }

    private static func failure(of step: String) -> Failure {
        errno == EAGAIN ? .timedOut : .system(step, errno)
    }
}
