import Foundation
import CryptoKit
import Darwin

/// 严格语义化版本号（major.minor.patch，兼容可选前缀 v）
public struct SemanticVersion: Comparable, Equatable, Hashable, Codable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public var description: String { "\(major).\(minor).\(patch)" }

    public init(major: Int, minor: Int, patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public init?(_ raw: String) {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if s.first == "v" || s.first == "V" {
            s.removeFirst()
        }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var nums: [Int] = []
        nums.reserveCapacity(3)
        for part in parts {
            guard !part.isEmpty else { return nil }
            if part.count > 1 && part.first == "0" { return nil }
            guard part.allSatisfy({ ch in
                guard let ascii = ch.asciiValue else { return false }
                return ascii >= 48 && ascii <= 57
            }) else {
                return nil
            }
            guard let val = Int(part), val >= 0 else { return nil }
            nums.append(val)
        }
        self.major = nums[0]
        self.minor = nums[1]
        self.patch = nums[2]
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }
}

/// GitHub Release 更新信息
public struct ReleaseInfo: Equatable, Sendable {
    public let version: SemanticVersion
    public let tagName: String
    public let title: String
    public let notes: String
    public let htmlURL: URL
    public let assetName: String
    public let assetURL: URL
    public let checksumsURL: URL?

    public init(
        version: SemanticVersion,
        tagName: String,
        title: String,
        notes: String,
        htmlURL: URL,
        assetName: String,
        assetURL: URL,
        checksumsURL: URL?
    ) {
        self.version = version
        self.tagName = tagName
        self.title = title
        self.notes = notes
        self.htmlURL = htmlURL
        self.assetName = assetName
        self.assetURL = assetURL
        self.checksumsURL = checksumsURL
    }
}

/// 检查更新结果
public enum UpdateCheckResult: Equatable, Sendable {
    case upToDate(current: SemanticVersion)
    case updateAvailable(current: SemanticVersion, release: ReleaseInfo)
}

/// 下载与安装进度阶段
public enum UpdateProgress: Equatable, Sendable {
    case downloading
    case verifying
    case installing

    public var zh: String {
        switch self {
        case .downloading: return "正在下载…"
        case .verifying: return "正在校验 SHA-256…"
        case .installing: return "正在替换并重启…"
        }
    }
}

/// 自更新执行结果
public enum UpdateInstallResult: Equatable, Sendable {
    /// 已同步完成原子替换，GUI 调用方应立即重启切换至新版本
    case replacedPendingRelaunch(targetAppPath: String)
    /// 已同步完成替换并重新启动新版本（CLI 模式）
    case replacedAndRelaunched(targetAppPath: String)
}

/// 更新检查与安装错误
public enum UpdateError: Error, CustomStringConvertible, LocalizedError, Sendable {
    case invalidCurrentVersion(String)
    case disallowedURL(String)
    case httpError(Int, String)
    case networkError(String)
    case invalidResponse(String)
    case missingChecksums
    case missingChecksumEntry(String)
    case checksumMismatch(expected: String, actual: String)
    case extractionFailed(String)
    case verificationFailed(String)
    case installFailed(String)
    case cancelled

    public var description: String {
        switch self {
        case .invalidCurrentVersion(let v):
            return "当前版本号无效：\(v)"
        case .disallowedURL(let u):
            return "拒绝访问非白名单下载源：\(u)"
        case .httpError(let code, let detail):
            return detail.isEmpty ? "GitHub 请求失败（HTTP \(code)）" : "GitHub 请求失败（HTTP \(code)）：\(detail)"
        case .networkError(let msg):
            return "网络连接失败：\(msg)"
        case .invalidResponse(let msg):
            return "更新信息解析失败：\(msg)"
        case .missingChecksums:
            return "该发布版本缺少 SHA256SUMS.txt 校验文件，已拒绝安装"
        case .missingChecksumEntry(let name):
            return "SHA256SUMS.txt 中缺少 \(name) 的校验条目，已拒绝安装"
        case .checksumMismatch(let expected, let actual):
            return "SHA-256 校验不匹配（期望 \(expected.prefix(12))…，实际 \(actual.prefix(12))…），已拒绝安装"
        case .extractionFailed(let msg):
            return "解压更新包失败：\(msg)"
        case .verificationFailed(let msg):
            return "更新包安全校验失败：\(msg)"
        case .installFailed(let msg):
            return "替换应用失败：\(msg)"
        case .cancelled:
            return "已取消管理员授权"
        }
    }

    public var errorDescription: String? { description }
}

/// 流式下载代理：逐跳强制 HTTPS 4 域名白名单 + 重定向次数限制 + 跨主机剥离敏感头 + 分块强制字节上限（防 OOM / 磁盘打满）
private final class BoundedAllowlistedSessionDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    enum Sink {
        case memory
        case file(URL)
    }

    private let lock = NSLock()
    private let maxBytes: Int64
    private let maxRedirects: Int
    private let sink: Sink

    private var redirectCount = 0
    private var receivedBytes: Int64 = 0
    private var memoryBuffer = Data()
    private var fileHandle: FileHandle?
    private var createdFileURL: URL?
    private var failure: UpdateError?
    private var continuation: CheckedContinuation<Data, Error>?
    private var finished = false

    init(maxBytes: Int64, maxRedirects: Int = 10, sink: Sink) {
        self.maxBytes = maxBytes
        self.maxRedirects = maxRedirects
        self.sink = sink
    }

    func run(request: URLRequest, session: URLSession) async throws -> Data {
        try await withCheckedThrowingContinuation { cont in
            lock.lock()
            self.continuation = cont
            lock.unlock()
            let task = session.dataTask(with: request)
            task.resume()
        }
    }

    private func recordFailureLocked(_ err: UpdateError, cancel task: URLSessionTask?) {
        if failure == nil {
            failure = err
        }
        closeAndRemovePartialFileLocked()
        task?.cancel()
    }

    private func closeAndRemovePartialFileLocked() {
        if let fh = fileHandle {
            try? fh.close()
            fileHandle = nil
        }
        if let url = createdFileURL {
            _ = Darwin.unlink(url.path)
            createdFileURL = nil
        }
    }

    private func finishLocked(result: Result<Data, Error>) {
        guard !finished else { return }
        finished = true
        if let fh = fileHandle {
            try? fh.close()
            fileHandle = nil
        }
        if case .failure = result, let url = createdFileURL {
            _ = Darwin.unlink(url.path)
            createdFileURL = nil
        }
        let cont = continuation
        continuation = nil
        lock.unlock()
        switch result {
        case .success(let data): cont?.resume(returning: data)
        case .failure(let err): cont?.resume(throwing: err)
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        lock.lock()
        if failure != nil {
            lock.unlock()
            completionHandler(nil)
            return
        }
        redirectCount += 1
        if redirectCount > maxRedirects {
            recordFailureLocked(.invalidResponse("HTTP 重定向次数过多"), cancel: task)
            lock.unlock()
            completionHandler(nil)
            return
        }
        guard let targetURL = request.url, UpdateManager.isAllowedDownloadURL(targetURL) else {
            recordFailureLocked(.disallowedURL(request.url?.absoluteString ?? "(empty)"), cancel: task)
            lock.unlock()
            completionHandler(nil)
            return
        }
        lock.unlock()

        var sanitized = request
        if targetURL.host?.lowercased() != task.originalRequest?.url?.host?.lowercased() {
            sanitized.setValue(nil, forHTTPHeaderField: "Authorization")
            sanitized.setValue(nil, forHTTPHeaderField: "Cookie")
        }
        completionHandler(sanitized)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        lock.lock()
        if failure != nil {
            lock.unlock()
            completionHandler(.cancel)
            return
        }
        guard let http = response as? HTTPURLResponse else {
            recordFailureLocked(.invalidResponse("非 HTTP 响应"), cancel: dataTask)
            lock.unlock()
            completionHandler(.cancel)
            return
        }
        if let finalURL = http.url, !UpdateManager.isAllowedDownloadURL(finalURL) {
            recordFailureLocked(.disallowedURL(finalURL.absoluteString), cancel: dataTask)
            lock.unlock()
            completionHandler(.cancel)
            return
        }
        guard (200...299).contains(http.statusCode) else {
            let detail: String
            if http.statusCode == 403 && http.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0" {
                detail = "GitHub API 访问频率受限，请稍后再试"
            } else {
                detail = HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            }
            recordFailureLocked(.httpError(http.statusCode, detail), cancel: dataTask)
            lock.unlock()
            completionHandler(.cancel)
            return
        }
        if http.expectedContentLength > maxBytes {
            recordFailureLocked(.invalidResponse("响应体积超出上限（\(maxBytes) 字节）"), cancel: dataTask)
            lock.unlock()
            completionHandler(.cancel)
            return
        }

        if case .file(let destURL) = sink {
            _ = Darwin.unlink(destURL.path)
            let fd = Darwin.open(destURL.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
            guard fd >= 0 else {
                recordFailureLocked(.installFailed("无法创建临时下载文件（errno=\(errno)）"), cancel: dataTask)
                lock.unlock()
                completionHandler(.cancel)
                return
            }
            createdFileURL = destURL
            fileHandle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        }

        lock.unlock()
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        if failure != nil || finished {
            lock.unlock()
            return
        }
        let chunkLen = Int64(data.count)
        if chunkLen > maxBytes - receivedBytes {
            recordFailureLocked(.invalidResponse("响应体积超出上限（\(maxBytes) 字节）"), cancel: dataTask)
            lock.unlock()
            return
        }
        receivedBytes += chunkLen

        switch sink {
        case .memory:
            memoryBuffer.append(data)
        case .file:
            guard let fh = fileHandle else {
                recordFailureLocked(.installFailed("下载文件句柄未就绪"), cancel: dataTask)
                lock.unlock()
                return
            }
            do {
                try fh.write(contentsOf: data)
            } catch {
                recordFailureLocked(.installFailed("写入下载文件失败：\(error.localizedDescription)"), cancel: dataTask)
                lock.unlock()
                return
            }
        }
        lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        if let recorded = failure {
            finishLocked(result: .failure(recorded))
            return
        }
        if let error {
            finishLocked(result: .failure(UpdateError.networkError(error.localizedDescription)))
            return
        }
        let out = memoryBuffer
        finishLocked(result: .success(out))
    }
}

private struct GitHubReleasePayload: Decodable {
    struct Asset: Decodable {
        let name: String
        let browserDownloadURL: String

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }
    }

    let tagName: String
    let name: String?
    let body: String?
    let htmlURL: String
    let draft: Bool?
    let prerelease: Bool?
    let assets: [Asset]?

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case htmlURL = "html_url"
        case draft
        case prerelease
        case assets
    }
}

/// GitHub Release 自动检查更新与校验后同步原子自替换
public enum UpdateManager {
    public static let latestReleaseAPIURL = URL(string: "https://api.github.com/repos/sherves/BetterScreen/releases/latest")!
    public static let releasesPageURL = URL(string: "https://github.com/sherves/BetterScreen/releases")!
    public static let fallbackVersion = "0.10.0"

    public static let maxAPIResponseBytes: Int64 = 2 * 1024 * 1024
    public static let maxChecksumsBytes: Int64 = 1 * 1024 * 1024
    public static let maxArchiveBytes: Int64 = 100 * 1024 * 1024

    public static let allowedDownloadHosts: Set<String> = [
        "api.github.com",
        "github.com",
        "objects.githubusercontent.com",
        "release-assets.githubusercontent.com",
    ]

    public static var hostArch: String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unknown"
        #endif
    }

    public static var isRunningFromAppBundle: Bool {
        Bundle.main.bundlePath.hasSuffix(".app")
            && Bundle.main.bundleIdentifier == Store.suite
    }

    public static var currentAppVersion: String {
        if let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
           SemanticVersion(v) != nil {
            return v
        }
        if let execURL = Bundle.main.executableURL?.resolvingSymlinksInPath() {
            let macosDir = execURL.deletingLastPathComponent()
            let contentsDir = macosDir.deletingLastPathComponent()
            if macosDir.lastPathComponent == "MacOS", contentsDir.lastPathComponent == "Contents" {
                let plistURL = contentsDir.appendingPathComponent("Info.plist")
                if let v = readBundleShortVersion(at: plistURL), SemanticVersion(v) != nil {
                    return v
                }
            }
        }
        let appPlist = URL(fileURLWithPath: "/Applications/BetterScreen.app/Contents/Info.plist")
        if let v = readBundleShortVersion(at: appPlist), SemanticVersion(v) != nil {
            return v
        }
        return fallbackVersion
    }

    private static func readBundleShortVersion(at plistURL: URL) -> String? {
        guard let data = try? Data(contentsOf: plistURL),
              let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let ver = dict["CFBundleShortVersionString"] as? String else {
            return nil
        }
        return ver
    }

    /// 唤醒后是否已超过最小自动检查间隔（默认 24 小时）
    public static func isWakeRecheckDue(
        lastCheckAt: TimeInterval? = Store.lastUpdateCheckAt,
        now: TimeInterval = Date().timeIntervalSince1970,
        interval: TimeInterval = 24 * 60 * 60
    ) -> Bool {
        guard let last = lastCheckAt else { return true }
        return (now - last) >= interval
    }

    /// 严格 HTTPS + 精确主机名白名单校验
    public static func isAllowedDownloadURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" else { return false }
        guard url.user == nil && url.password == nil else { return false }
        if let port = url.port, port != 443 { return false }
        guard let host = url.host?.lowercased(), allowedDownloadHosts.contains(host) else { return false }
        return true
    }

    /// 校验发布 zip 文件名：必须为裸 `BetterScreen-*-macOS-<arch>.zip`（禁止路径分隔符、.. 与空白控制字符）
    public static func isValidReleaseAssetName(_ name: String, arch: String) -> Bool {
        guard name.hasPrefix("BetterScreen-"),
              name.hasSuffix("-macOS-\(arch).zip"),
              !name.contains("/"),
              !name.contains("\\"),
              !name.contains(".."),
              name.utf8.allSatisfy({ $0 >= 0x21 && $0 <= 0x7E }) else {
            return false
        }
        return true
    }

    /// 解析 GitHub `/releases/latest` JSON 响应，跳过 draft/prerelease，选择对应架构 zip 与 SHA256SUMS.txt
    public static func parseRelease(from data: Data, arch: String = hostArch) throws -> ReleaseInfo? {
        let payload: GitHubReleasePayload
        do {
            payload = try JSONDecoder().decode(GitHubReleasePayload.self, from: data)
        } catch {
            throw UpdateError.invalidResponse("JSON 格式无效：\(error.localizedDescription)")
        }

        if payload.draft == true || payload.prerelease == true {
            return nil
        }

        guard let version = SemanticVersion(payload.tagName) else {
            throw UpdateError.invalidResponse("发布版本号无法解析：\(payload.tagName)")
        }

        guard let htmlURL = URL(string: payload.htmlURL), isAllowedDownloadURL(htmlURL) else {
            throw UpdateError.disallowedURL(payload.htmlURL)
        }

        let assets = payload.assets ?? []
        let preferredName = "BetterScreen-\(version.description)-macOS-\(arch).zip"
        let validArchAssets = assets.filter { isValidReleaseAssetName($0.name, arch: arch) }
        guard let zipAsset = validArchAssets.first(where: { $0.name == preferredName })
                ?? validArchAssets.first else {
            return nil
        }

        guard let assetURL = URL(string: zipAsset.browserDownloadURL), isAllowedDownloadURL(assetURL) else {
            throw UpdateError.disallowedURL(zipAsset.browserDownloadURL)
        }

        var checksumsURL: URL? = nil
        if let sumAsset = assets.first(where: { $0.name == "SHA256SUMS.txt" }) {
            guard let parsedSumURL = URL(string: sumAsset.browserDownloadURL), isAllowedDownloadURL(parsedSumURL) else {
                throw UpdateError.disallowedURL(sumAsset.browserDownloadURL)
            }
            checksumsURL = parsedSumURL
        }

        let rawTitle = (payload.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let title = rawTitle.isEmpty ? payload.tagName : rawTitle
        let notes = (payload.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        return ReleaseInfo(
            version: version,
            tagName: payload.tagName,
            title: title,
            notes: notes,
            htmlURL: htmlURL,
            assetName: zipAsset.name,
            assetURL: assetURL,
            checksumsURL: checksumsURL
        )
    }

    /// 从 SHA256SUMS.txt 提取指定文件名的精确 64 位小写十六进制 SHA-256（支持 `hash  name` 与 `hash *name`）
    public static func parseExpectedSHA256(for assetName: String, from checksumsText: String) -> String? {
        let target = assetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return nil }

        var matched: String?
        for rawLine in checksumsText.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard let wsIdx = line.firstIndex(where: { $0 == " " || $0 == "\t" }) else { continue }
            let hashPart = String(line[..<wsIdx])
            guard isValidSHA256Hex(hashPart) else { continue }
            let rest = line[wsIdx...].drop(while: { $0 == " " || $0 == "\t" })
            var namePart = String(rest).trimmingCharacters(in: .whitespaces)
            if namePart.hasPrefix("*") {
                namePart.removeFirst()
            }
            guard namePart == target else { continue }
            let lower = hashPart.lowercased()
            if let prev = matched, prev != lower {
                return nil
            }
            matched = lower
        }
        return matched
    }

    private static func isValidSHA256Hex(_ s: String) -> Bool {
        guard s.count == 64 else { return false }
        return s.utf8.allSatisfy { b in
            (b >= 48 && b <= 57) || (b >= 65 && b <= 70) || (b >= 97 && b <= 102)
        }
    }

    /// 流式计算文件 SHA-256（拒绝符号链接，低内存占用）
    public static func sha256Hex(ofFileAt url: URL) throws -> String {
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else {
            throw UpdateError.verificationFailed("无法读取文件计算 SHA-256（errno=\(errno)）")
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var hasher = SHA256()
        while true {
            guard let chunk = try handle.read(upToCount: 256 * 1024), !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// 检查 GitHub 最新正式发布版本
    public static func checkForUpdate(currentVersion: String = currentAppVersion) async throws -> UpdateCheckResult {
        guard let current = SemanticVersion(currentVersion) else {
            throw UpdateError.invalidCurrentVersion(currentVersion)
        }
        let data = try await fetchAllowlistedData(
            from: latestReleaseAPIURL,
            accept: "application/vnd.github+json",
            userAgentVersion: current.description,
            maxBytes: maxAPIResponseBytes
        )
        guard let release = try parseRelease(from: data, arch: hostArch),
              release.version > current else {
            return .upToDate(current: current)
        }
        return .updateAvailable(current: current, release: release)
    }

    /// 递归 lstat 遍历目录，严格拒绝任何符号链接（S_IFLNK）与特殊设备/管道/套接字文件
    public static func verifyNoSymlinksOrSpecialFiles(under rootURL: URL) throws {
        var rootStat = stat()
        guard Darwin.lstat(rootURL.path, &rootStat) == 0,
              (rootStat.st_mode & S_IFMT) == S_IFDIR else {
            throw UpdateError.verificationFailed("暂存目录无效或为符号链接：\(rootURL.lastPathComponent)")
        }
        var stack: [(path: String, depth: Int)] = [(rootURL.path, 0)]
        var visitedCount = 0
        let maxEntries = 20_000
        let maxDepth = 64

        while let current = stack.popLast() {
            guard current.depth <= maxDepth else {
                throw UpdateError.verificationFailed("解压目录层级过深，已拒绝")
            }
            guard let dir = Darwin.opendir(current.path) else {
                throw UpdateError.verificationFailed("无法遍历目录：\(current.path)")
            }
            defer { Darwin.closedir(dir) }

            while let entryPtr = Darwin.readdir(dir) {
                let name = withUnsafePointer(to: entryPtr.pointee.d_name) { ptr -> String in
                    ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) {
                        String(cString: $0)
                    }
                }
                if name == "." || name == ".." { continue }
                visitedCount += 1
                guard visitedCount <= maxEntries else {
                    throw UpdateError.verificationFailed("解压文件数量超出安全上限，已拒绝")
                }

                let childPath = current.path + "/" + name
                var st = stat()
                guard Darwin.lstat(childPath, &st) == 0 else {
                    throw UpdateError.verificationFailed("无法检查解压条目：\(name)")
                }
                let fileType = st.st_mode & S_IFMT
                if fileType == S_IFLNK {
                    throw UpdateError.verificationFailed("更新包内包含禁止的符号链接：\(name)")
                }
                if fileType == S_IFDIR {
                    stack.append((childPath, current.depth + 1))
                } else if fileType != S_IFREG {
                    throw UpdateError.verificationFailed("更新包内包含禁止的特殊文件：\(name)")
                }
            }
        }
    }

    /// 原生解析 Mach-O / Universal Fat 文件头架构（零 Xcode/CLT 依赖；完整边界与 MH_EXECUTE 校验）
    public static func machOArchitectures(at executableURL: URL) throws -> [String] {
        let fd = Darwin.open(executableURL.path, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else {
            throw UpdateError.verificationFailed("无法打开可执行文件（errno=\(errno)）")
        }
        defer { Darwin.close(fd) }

        var st = stat()
        guard Darwin.fstat(fd, &st) == 0,
              (st.st_mode & S_IFMT) == S_IFREG else {
            throw UpdateError.verificationFailed("可执行文件不是普通文件")
        }
        guard st.st_size >= 32 else {
            throw UpdateError.verificationFailed("可执行文件过短（少于 32 字节），非有效 64 位 Mach-O")
        }
        let fileSize = UInt64(st.st_size)

        func preadExact(offset: off_t, count: Int) -> [UInt8]? {
            var buf = [UInt8](repeating: 0, count: count)
            var total = 0
            while total < count {
                let n = buf.withUnsafeMutableBytes { raw -> Int in
                    let base = raw.baseAddress!.advanced(by: total)
                    return Darwin.pread(fd, base, count - total, offset + off_t(total))
                }
                if n <= 0 {
                    if n < 0 && errno == EINTR { continue }
                    return nil
                }
                total += n
            }
            return buf
        }

        func u32LE(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
            UInt32(bytes[offset])
                | (UInt32(bytes[offset + 1]) << 8)
                | (UInt32(bytes[offset + 2]) << 16)
                | (UInt32(bytes[offset + 3]) << 24)
        }
        func u32BE(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
            (UInt32(bytes[offset]) << 24)
                | (UInt32(bytes[offset + 1]) << 16)
                | (UInt32(bytes[offset + 2]) << 8)
                | UInt32(bytes[offset + 3])
        }
        func u64BE(_ bytes: [UInt8], _ offset: Int) -> UInt64 {
            (UInt64(u32BE(bytes, offset)) << 32) | UInt64(u32BE(bytes, offset + 4))
        }
        func archName(for cpuType: UInt32) -> String? {
            switch cpuType {
            case 0x0100_000c: return "arm64"   // CPU_TYPE_ARM64
            case 0x0100_0007: return "x86_64"  // CPU_TYPE_X86_64
            default: return nil
            }
        }

        let mhMagic64: UInt32 = 0xfeed_facf
        let mhExecute: UInt32 = 2
        let fatMagic32: UInt32 = 0xcafe_babe
        let fatMagic64: UInt32 = 0xcafe_babf

        let headerCount = Int(min(fileSize, 4096))
        guard let header = preadExact(offset: 0, count: headerCount), header.count >= 32 else {
            throw UpdateError.verificationFailed("无法读取 Mach-O 文件头")
        }

        let magicLE = u32LE(header, 0)
        let magicBE = u32BE(header, 0)

        // 64-bit thin Mach-O (little-endian: arm64 / x86_64)
        if magicLE == mhMagic64 {
            let cpu = u32LE(header, 4)
            let fileType = u32LE(header, 12)
            guard fileType == mhExecute else {
                throw UpdateError.verificationFailed("Mach-O 文件类型不是可执行文件（filetype=\(fileType)）")
            }
            guard let name = archName(for: cpu) else {
                throw UpdateError.verificationFailed("未知 Mach-O CPU 类型：0x\(String(cpu, radix: 16))")
            }
            return [name]
        }

        // Universal Fat binary (32-bit or 64-bit fat header, big-endian)
        if magicBE == fatMagic32 || magicBE == fatMagic64 {
            let isFat64 = (magicBE == fatMagic64)
            let stride = isFat64 ? 32 : 20
            let count = Int(u32BE(header, 4))
            guard count > 0, count <= 64 else {
                throw UpdateError.verificationFailed("Universal Mach-O slice 数量无效（\(count)）")
            }
            let tableEnd = 8 + count * stride
            guard tableEnd <= header.count else {
                throw UpdateError.verificationFailed("Universal Mach-O 头部被截断")
            }

            var result: [String] = []
            for i in 0..<count {
                let base = 8 + i * stride
                let cpu = u32BE(header, base)
                let sliceOffset: UInt64 = isFat64 ? u64BE(header, base + 8) : UInt64(u32BE(header, base + 8))
                let sliceSize: UInt64 = isFat64 ? u64BE(header, base + 16) : UInt64(u32BE(header, base + 12))

                guard sliceOffset >= UInt64(tableEnd),
                      sliceSize >= 32,
                      sliceOffset <= fileSize,
                      sliceSize <= fileSize - sliceOffset,
                      sliceOffset <= UInt64(Int64.max) else {
                    throw UpdateError.verificationFailed("Universal Mach-O slice \(i) 偏移或长度越界")
                }

                if let name = archName(for: cpu) {
                    guard let sliceHeader = preadExact(offset: off_t(sliceOffset), count: 32) else {
                        throw UpdateError.verificationFailed("无法读取 Universal Mach-O slice \(i) 头部")
                    }
                    guard u32LE(sliceHeader, 0) == mhMagic64,
                          u32LE(sliceHeader, 4) == cpu,
                          u32LE(sliceHeader, 12) == mhExecute else {
                        throw UpdateError.verificationFailed("Universal Mach-O slice \(i) 不是有效的 64 位可执行映像")
                    }
                    if !result.contains(name) {
                        result.append(name)
                    }
                }
            }
            guard !result.isEmpty else {
                throw UpdateError.verificationFailed("Universal Mach-O 不包含受支持的 macOS 架构")
            }
            return result
        }

        throw UpdateError.verificationFailed("文件不是有效的 64 位 Mach-O 可执行文件")
    }

    /// 校验解压后的 staged BetterScreen.app（零符号链接 / Info.plist / 双可执行体与架构 / 双严格 codesign）
    public static func verifyStagedApp(
        at stagedApp: URL,
        expectedVersion: SemanticVersion,
        arch: String = hostArch
    ) throws {
        var st = stat()
        guard Darwin.lstat(stagedApp.path, &st) == 0 else {
            throw UpdateError.verificationFailed("解压后未找到 BetterScreen.app")
        }
        guard (st.st_mode & S_IFMT) == S_IFDIR else {
            throw UpdateError.verificationFailed("BetterScreen.app 不是有效应用目录")
        }

        try verifyNoSymlinksOrSpecialFiles(under: stagedApp)

        let infoPlistURL = stagedApp.appendingPathComponent("Contents/Info.plist")
        guard let plistData = try? Data(contentsOf: infoPlistURL),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any] else {
            throw UpdateError.verificationFailed("缺少或无法读取 Contents/Info.plist")
        }

        let bundleID = plist["CFBundleIdentifier"] as? String
        guard bundleID == Store.suite else {
            throw UpdateError.verificationFailed("CFBundleIdentifier 不匹配（期望 \(Store.suite)，实际 \(bundleID ?? "无")）")
        }

        guard let versionString = plist["CFBundleShortVersionString"] as? String,
              let bundleVersion = SemanticVersion(versionString) else {
            throw UpdateError.verificationFailed("CFBundleShortVersionString 无效（\(plist["CFBundleShortVersionString"] ?? "无")）")
        }
        guard bundleVersion >= expectedVersion else {
            throw UpdateError.verificationFailed("安装包版本 v\(bundleVersion) 低于预期版本 v\(expectedVersion)")
        }

        let execURL = stagedApp.appendingPathComponent("Contents/MacOS/BetterScreen")
        var execStat = stat()
        guard Darwin.lstat(execURL.path, &execStat) == 0,
              (execStat.st_mode & S_IFMT) == S_IFREG,
              FileManager.default.isExecutableFile(atPath: execURL.path) else {
            throw UpdateError.verificationFailed("缺少可执行文件 Contents/MacOS/BetterScreen")
        }

        let guiArchs = try machOArchitectures(at: execURL)
        guard guiArchs.contains(arch) else {
            throw UpdateError.verificationFailed("安装包不支持当前架构 \(arch)（仅包含 \(guiArchs.joined(separator: ", "))）")
        }

        let cliURL = stagedApp.appendingPathComponent("Contents/MacOS/BetterScreenRecovery")
        var cliStat = stat()
        guard Darwin.lstat(cliURL.path, &cliStat) == 0,
              (cliStat.st_mode & S_IFMT) == S_IFREG,
              FileManager.default.isExecutableFile(atPath: cliURL.path) else {
            throw UpdateError.verificationFailed("缺少恢复组件 Contents/MacOS/BetterScreenRecovery")
        }

        let cliArchs = try machOArchitectures(at: cliURL)
        guard cliArchs.contains(arch) else {
            throw UpdateError.verificationFailed("恢复组件不支持当前架构 \(arch)（仅包含 \(cliArchs.joined(separator: ", "))）")
        }

        let guiHash = try sha256Hex(ofFileAt: execURL)
        let cliHash = try sha256Hex(ofFileAt: cliURL)
        guard guiHash != cliHash else {
            throw UpdateError.verificationFailed("GUI 与 BetterScreenRecovery 可执行体异常相同")
        }

        let cliSign = Proc.run("/usr/bin/codesign", ["--verify", "--strict", cliURL.path])
        guard cliSign.status == 0 else {
            throw UpdateError.verificationFailed("CLI 组件签名校验未通过：\(cliSign.output)")
        }

        let signRes = Proc.run("/usr/bin/codesign", ["--verify", "--strict", stagedApp.path])
        guard signRes.status == 0 else {
            throw UpdateError.verificationFailed("codesign 严格校验未通过：\(signRes.output)")
        }
    }

    /// 计算待替换的目标 .app 路径（位于 /Applications 且以 .app 结尾则原地替换，否则使用 /Applications/BetterScreen.app）
    public static func resolveTargetAppURL(bundleURL: URL = Bundle.main.bundleURL) -> URL {
        let std = bundleURL.standardizedFileURL
        if std.pathExtension == "app", std.path.hasPrefix("/Applications/") {
            return std
        }
        return URL(fileURLWithPath: "/Applications/BetterScreen.app")
    }

    /// 校验目标 .app 与其父目录均不是符号链接（防止 symlink 劫持与悬空链接漏检）
    private static func validateTargetAppPath(_ targetApp: URL) throws {
        guard targetApp.pathExtension == "app", targetApp.path != "/" else {
            throw UpdateError.installFailed("目标应用路径无效：\(targetApp.path)")
        }
        let parentDir = targetApp.deletingLastPathComponent()
        var parentStat = stat()
        guard Darwin.lstat(parentDir.path, &parentStat) == 0,
              (parentStat.st_mode & S_IFMT) == S_IFDIR else {
            throw UpdateError.installFailed("目标父目录无效或为符号链接：\(parentDir.path)")
        }
        var targetStat = stat()
        if Darwin.lstat(targetApp.path, &targetStat) == 0 {
            guard (targetStat.st_mode & S_IFMT) == S_IFDIR else {
                throw UpdateError.installFailed("目标应用路径为符号链接或非目录，已拒绝替换：\(targetApp.path)")
            }
        } else if errno != ENOENT {
            throw UpdateError.installFailed("无法检查目标应用路径（errno=\(errno)）")
        }
    }

    /// 递归 lstat 检查当前用户是否对目标应用及父目录拥有完整归属与写权限（防止内部含 root:wheel 文件导致备份残留）
    public static func isWritableByCurrentUser(targetApp: URL) -> Bool {
        let parentDir = targetApp.deletingLastPathComponent()
        var parentStat = stat()
        guard Darwin.lstat(parentDir.path, &parentStat) == 0,
              (parentStat.st_mode & S_IFMT) == S_IFDIR,
              Darwin.access(parentDir.path, W_OK | X_OK) == 0 else {
            return false
        }

        var targetStat = stat()
        if Darwin.lstat(targetApp.path, &targetStat) != 0 {
            return errno == ENOENT
        }
        guard (targetStat.st_mode & S_IFMT) == S_IFDIR else {
            return false
        }

        let euid = geteuid()
        if euid == 0 { return true }
        guard targetStat.st_uid == euid, Darwin.access(targetApp.path, W_OK | X_OK) == 0 else {
            return false
        }

        var stack: [String] = [targetApp.path]
        var inspected = 0
        let maxEntries = 20_000
        while let current = stack.popLast() {
            guard let dir = Darwin.opendir(current) else { return false }
            defer { Darwin.closedir(dir) }
            while let entryPtr = Darwin.readdir(dir) {
                let name = withUnsafePointer(to: entryPtr.pointee.d_name) { ptr -> String in
                    ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) {
                        String(cString: $0)
                    }
                }
                if name == "." || name == ".." { continue }
                inspected += 1
                if inspected > maxEntries { return false }
                let child = current + "/" + name
                var st = stat()
                guard Darwin.lstat(child, &st) == 0 else { return false }
                guard st.st_uid == euid else { return false }
                if (st.st_mode & S_IFMT) == S_IFDIR {
                    guard Darwin.access(child, W_OK | X_OK) == 0 else { return false }
                    stack.append(child)
                }
            }
        }
        return true
    }

    /// 静态零插值 root 同步替换脚本（严格通过 `/bin/sh -c <script> _ "$1".."$6"` 传入，绝不执行用户可写目录中的脚本或信任用户态解压产物）
    /// $1 = zipSrcPath
    /// $2 = expectedSHA256
    /// $3 = targetAppPath
    /// $4 = expectedVersion
    /// $5 = targetArch (arm64|x86_64)
    /// $6 = targetUID
    public static let privilegedSwapScript: String = """
    set -eu
    umask 022

    ZIP_SRC="$1"
    EXPECTED_SHA="$2"
    TARGET_APP="$3"
    EXPECTED_VER="$4"
    TARGET_ARCH="$5"
    TARGET_UID="$6"

    case "$TARGET_APP" in
        /*.app) ;;
        *) echo "Invalid target app path" >&2; exit 1 ;;
    esac
    case "$EXPECTED_SHA" in
        [0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) ;;
        *) echo "Invalid expected SHA-256" >&2; exit 1 ;;
    esac
    case "$TARGET_ARCH" in
        arm64|x86_64) ;;
        *) echo "Unsupported target arch" >&2; exit 1 ;;
    esac
    case "$TARGET_UID" in
        ''|*[!0-9]*) echo "Invalid target UID" >&2; exit 1 ;;
    esac
    [ ! -L "$ZIP_SRC" ] && [ -f "$ZIP_SRC" ]

    PARENT_DIR="$(/usr/bin/dirname "$TARGET_APP")"
    [ ! -L "$PARENT_DIR" ] && [ -d "$PARENT_DIR" ]
    [ ! -L "$TARGET_APP" ]
    if [ -e "$TARGET_APP" ] && [ ! -d "$TARGET_APP" ]; then
        echo "Target app path is not a directory" >&2
        exit 1
    fi

    ROOT_STAGE="${PARENT_DIR}/.BetterScreen-stage.$$"
    /bin/rm -rf "$ROOT_STAGE"
    /bin/mkdir -m 0700 "$ROOT_STAGE"
    trap '/bin/rm -rf "$ROOT_STAGE" 2>/dev/null || true' EXIT

    /bin/cp "$ZIP_SRC" "$ROOT_STAGE/update.zip"
    /usr/sbin/chown root:wheel "$ROOT_STAGE/update.zip"
    /bin/chmod 0600 "$ROOT_STAGE/update.zip"

    ACTUAL_SHA="$(/usr/bin/shasum -a 256 "$ROOT_STAGE/update.zip" | /usr/bin/awk '{print $1}')"
    if [ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]; then
        echo "Root SHA-256 verification failed" >&2
        exit 1
    fi

    /bin/mkdir -m 0700 "$ROOT_STAGE/extracted"
    /usr/bin/ditto -xk "$ROOT_STAGE/update.zip" "$ROOT_STAGE/extracted"
    STAGED_APP="$ROOT_STAGE/extracted/BetterScreen.app"
    [ ! -L "$STAGED_APP" ] && [ -d "$STAGED_APP" ]

    if [ -n "$(/usr/bin/find -P "$ROOT_STAGE/extracted" \\( -type l -o ! \\( -type f -o -type d \\) \\) -print -quit)" ]; then
        echo "Disallowed symlink or special file in extracted update" >&2
        exit 1
    fi

    /usr/bin/xattr -crs "$STAGED_APP" 2>/dev/null || true

    BUNDLE_ID="$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$STAGED_APP/Contents/Info.plist")"
    if [ "$BUNDLE_ID" != "com.betterscreen.app" ]; then
        echo "Bundle identifier mismatch" >&2
        exit 1
    fi
    BUNDLE_VER="$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$STAGED_APP/Contents/Info.plist")"
    OLD_IFS="$IFS"
    IFS=.
    set -- $BUNDLE_VER
    B_CNT="$#"; B_MAJ="${1:-}"; B_MIN="${2:-}"; B_PAT="${3:-}"
    set -- $EXPECTED_VER
    E_CNT="$#"; E_MAJ="${1:-}"; E_MIN="${2:-}"; E_PAT="${3:-}"
    IFS="$OLD_IFS"
    if [ "$B_CNT" -ne 3 ] || [ "$E_CNT" -ne 3 ]; then
        echo "Invalid SemVer format" >&2
        exit 1
    fi
    case "${B_MAJ}${B_MIN}${B_PAT}${E_MAJ}${E_MIN}${E_PAT}" in
        ''|*[!0-9]*) echo "Non-numeric SemVer component" >&2; exit 1 ;;
    esac
    if [ "$B_MAJ" -lt "$E_MAJ" ] || \
       { [ "$B_MAJ" -eq "$E_MAJ" ] && [ "$B_MIN" -lt "$E_MIN" ]; } || \
       { [ "$B_MAJ" -eq "$E_MAJ" ] && [ "$B_MIN" -eq "$E_MIN" ] && [ "$B_PAT" -lt "$E_PAT" ]; }; then
        echo "Bundle version lower than expected" >&2
        exit 1
    fi

    GUI_BIN="$STAGED_APP/Contents/MacOS/BetterScreen"
    CLI_BIN="$STAGED_APP/Contents/MacOS/BetterScreenRecovery"
    [ -f "$GUI_BIN" ] && [ -x "$GUI_BIN" ]
    [ -f "$CLI_BIN" ] && [ -x "$CLI_BIN" ]
    if /usr/bin/cmp -s "$GUI_BIN" "$CLI_BIN"; then
        echo "GUI and recovery binaries unexpectedly identical" >&2
        exit 1
    fi
    case "$(/usr/bin/file -b "$GUI_BIN")" in
        *Mach-O*"$TARGET_ARCH"*) ;;
        *) echo "GUI binary architecture mismatch" >&2; exit 1 ;;
    esac
    case "$(/usr/bin/file -b "$CLI_BIN")" in
        *Mach-O*"$TARGET_ARCH"*) ;;
        *) echo "CLI binary architecture mismatch" >&2; exit 1 ;;
    esac

    /usr/bin/codesign --verify --strict "$CLI_BIN"
    /usr/bin/codesign --verify --strict "$STAGED_APP"

    /usr/sbin/chown -Rh root:wheel "$STAGED_APP"
    if [ "$TARGET_UID" -ge 500 ] 2>/dev/null; then
        USER_NAME="$(/usr/bin/id -nu "$TARGET_UID" 2>/dev/null || true)"
        case "$USER_NAME" in
            ''|root|_*) ;;
            *)
                if /usr/sbin/dseditgroup -o checkmember -m "$USER_NAME" admin >/dev/null 2>&1; then
                    /usr/sbin/chown -Rh "${TARGET_UID}:admin" "$STAGED_APP"
                fi
                ;;
        esac
    fi

    BAK="${ROOT_STAGE}/backup.app"
    HAD_TARGET=0
    if [ -e "$TARGET_APP" ]; then
        HAD_TARGET=1
        /bin/mv "$TARGET_APP" "$BAK"
    fi
    if ! /bin/mv "$STAGED_APP" "$TARGET_APP"; then
        if [ "$HAD_TARGET" -eq 1 ] && [ -e "$BAK" ]; then
            /bin/mv "$BAK" "$TARGET_APP" 2>/dev/null || true
        fi
        exit 1
    fi

    if [ ! -L "/usr/local/bin" ] && [ -d "/usr/local/bin" ] && [ -L "/usr/local/bin/betterscreen" ]; then
        /bin/ln -sfn "${TARGET_APP}/Contents/MacOS/BetterScreenRecovery" "/usr/local/bin/betterscreen" 2>/dev/null || true
    fi
    """

    /// 下载、严格校验 SHA-256 与代码签名并同步原子替换 BetterScreen.app
    @discardableResult
    public static func downloadAndInstall(
        release: ReleaseInfo,
        authMode: PowerManager.AuthMode = .osascript,
        callerIsGUIApp: Bool = isRunningFromAppBundle,
        targetAppURL: URL? = nil,
        onProgress: (@Sendable (UpdateProgress) -> Void)? = nil
    ) async throws -> UpdateInstallResult {
        guard isAllowedDownloadURL(release.assetURL) else {
            throw UpdateError.disallowedURL(release.assetURL.absoluteString)
        }
        guard let checksumsURL = release.checksumsURL else {
            throw UpdateError.missingChecksums
        }
        guard isAllowedDownloadURL(checksumsURL) else {
            throw UpdateError.disallowedURL(checksumsURL.absoluteString)
        }

        let targetApp = (targetAppURL ?? resolveTargetAppURL()).standardizedFileURL
        try validateTargetAppPath(targetApp)

        let fm = FileManager.default
        let stageRoot = fm.temporaryDirectory
            .appendingPathComponent("BetterScreen-update-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stageRoot, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        _ = Darwin.chmod(stageRoot.path, 0o700)
        defer { try? fm.removeItem(at: stageRoot) }

        onProgress?(.downloading)

        let checksumsData = try await fetchAllowlistedData(
            from: checksumsURL,
            accept: "text/plain, */*",
            userAgentVersion: currentAppVersion,
            maxBytes: maxChecksumsBytes
        )
        guard let checksumsText = String(data: checksumsData, encoding: .utf8) else {
            throw UpdateError.invalidResponse("SHA256SUMS.txt 编码无效")
        }
        guard let expectedSHA256 = parseExpectedSHA256(for: release.assetName, from: checksumsText) else {
            throw UpdateError.missingChecksumEntry(release.assetName)
        }

        let zipURL = stageRoot.appendingPathComponent("update.zip")
        try await downloadAllowlistedFile(
            from: release.assetURL,
            to: zipURL,
            userAgentVersion: currentAppVersion,
            maxBytes: maxArchiveBytes
        )

        onProgress?(.verifying)

        let actualSHA256 = try sha256Hex(ofFileAt: zipURL)
        guard actualSHA256 == expectedSHA256 else {
            throw UpdateError.checksumMismatch(expected: expectedSHA256, actual: actualSHA256)
        }

        let isRoot = (geteuid() == 0)
        let rootTargetUser = isRoot ? resolveTargetUserForRoot() : nil
        let targetUID: uid_t = isRoot ? (rootTargetUser?.uid ?? 0) : getuid()
        let writable = !isRoot && isWritableByCurrentUser(targetApp: targetApp)

        if writable {
            // 同卷 0700 暂存目录，保证 Darwin.rename 原子同卷替换与失败即时回滚
            let parentDir = targetApp.deletingLastPathComponent()
            let sameVolStage = parentDir.appendingPathComponent(".BetterScreen-stage-\(UUID().uuidString)", isDirectory: true)
            guard Darwin.mkdir(sameVolStage.path, 0o700) == 0 else {
                throw UpdateError.installFailed("无法创建同卷暂存目录（errno=\(errno)）")
            }
            defer { try? fm.removeItem(at: sameVolStage) }

            let extractDir = sameVolStage.appendingPathComponent("extracted", isDirectory: true)
            guard Darwin.mkdir(extractDir.path, 0o700) == 0 else {
                throw UpdateError.extractionFailed("无法创建解压目录（errno=\(errno)）")
            }
            let dittoRes = Proc.run("/usr/bin/ditto", ["-xk", zipURL.path, extractDir.path])
            guard dittoRes.status == 0 else {
                throw UpdateError.extractionFailed(dittoRes.output)
            }
            try verifyNoSymlinksOrSpecialFiles(under: extractDir)

            let stagedApp = extractDir.appendingPathComponent("BetterScreen.app", isDirectory: true)
            _ = Proc.run("/usr/bin/xattr", ["-crs", stagedApp.path])
            try verifyStagedApp(at: stagedApp, expectedVersion: release.version, arch: hostArch)

            onProgress?(.installing)

            if !callerIsGUIApp {
                stopRunningGUIAppForCLI(uid: targetUID)
            }

            try atomicSwapAppSynchronously(stagedApp: stagedApp, targetApp: targetApp)
            refreshUserCLISymlinks(targetApp: targetApp, includeSystemLocalBin: true)
        } else {
            // 非当前用户可写（或以 sudo/root 运行）：先校验防误弹密码窗，再由 root 私密暂存复核 SHA-256 + 签名并同步替换
            let preExtract = stageRoot.appendingPathComponent("extracted", isDirectory: true)
            guard Darwin.mkdir(preExtract.path, 0o700) == 0 else {
                throw UpdateError.extractionFailed("无法创建校验目录（errno=\(errno)）")
            }
            let dittoRes = Proc.run("/usr/bin/ditto", ["-xk", zipURL.path, preExtract.path])
            guard dittoRes.status == 0 else {
                throw UpdateError.extractionFailed(dittoRes.output)
            }
            try verifyNoSymlinksOrSpecialFiles(under: preExtract)
            let preStagedApp = preExtract.appendingPathComponent("BetterScreen.app", isDirectory: true)
            try verifyStagedApp(at: preStagedApp, expectedVersion: release.version, arch: hostArch)

            onProgress?(.installing)

            if !callerIsGUIApp {
                stopRunningGUIAppForCLI(uid: targetUID)
            }

            let rootArgs = [
                zipURL.path,
                expectedSHA256,
                targetApp.path,
                release.version.description,
                hostArch,
                String(targetUID),
            ]
            try runPrivilegedRootSwapSync(args: rootArgs, authMode: authMode)
            refreshUserCLISymlinks(targetApp: targetApp, includeSystemLocalBin: false)
        }

        if callerIsGUIApp {
            return .replacedPendingRelaunch(targetAppPath: targetApp.path)
        } else {
            relaunchAfterCLISwap(targetApp: targetApp, targetUser: rootTargetUser)
            return .replacedAndRelaunched(targetAppPath: targetApp.path)
        }
    }

    /// 同卷同步原子替换（失败立即回滚，绝不静默丢应用）
    public static func atomicSwapAppSynchronously(stagedApp: URL, targetApp: URL) throws {
        try validateTargetAppPath(targetApp)
        let parentDir = targetApp.deletingLastPathComponent()
        let backupApp = parentDir.appendingPathComponent(".\(targetApp.lastPathComponent).bak.\(getpid()).\(UUID().uuidString.prefix(8))")
        _ = try? FileManager.default.removeItem(at: backupApp)

        var st = stat()
        let hadTarget: Bool
        if Darwin.lstat(targetApp.path, &st) == 0 {
            guard (st.st_mode & S_IFMT) == S_IFDIR else {
                throw UpdateError.installFailed("目标应用不是目录（已拒绝替换）：\(targetApp.path)")
            }
            hadTarget = true
            guard Darwin.rename(targetApp.path, backupApp.path) == 0 else {
                throw UpdateError.installFailed("备份现有应用失败：\(String(cString: strerror(errno)))")
            }
        } else if errno == ENOENT {
            hadTarget = false
        } else {
            throw UpdateError.installFailed("无法检查目标应用状态（errno=\(errno)）")
        }

        if Darwin.rename(stagedApp.path, targetApp.path) != 0 {
            let errCode = errno
            if hadTarget {
                _ = Darwin.rename(backupApp.path, targetApp.path)
            }
            throw UpdateError.installFailed("原子替换应用失败（已自动回滚）：\(String(cString: strerror(errCode)))")
        }

        if hadTarget {
            try? FileManager.default.removeItem(at: backupApp)
        }
    }

    /// 当以 root（如 `sudo betterscreen update install`）运行时，从 SUDO_USER 或 /dev/console 解析实际桌面用户（>= 500，拒绝 root/loginwindow/_*）
    private static func resolveTargetUserForRoot() -> (uid: uid_t, name: String)? {
        func isValidConsoleUserName(_ name: String) -> Bool {
            guard !name.isEmpty, name != "root", name != "loginwindow", !name.hasPrefix("_") else {
                return false
            }
            return name.utf8.allSatisfy { b in
                (b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || b == 45 || b == 46 || b == 95
            }
        }
        func lookupByName(_ name: String) -> (uid: uid_t, name: String)? {
            guard isValidConsoleUserName(name) else { return nil }
            var pwd = passwd()
            var result: UnsafeMutablePointer<passwd>?
            var buf = [CChar](repeating: 0, count: 4096)
            guard Darwin.getpwnam_r(name, &pwd, &buf, buf.count, &result) == 0,
                  result != nil,
                  pwd.pw_uid >= 500,
                  let cName = pwd.pw_name else {
                return nil
            }
            let resolved = String(cString: cName)
            guard isValidConsoleUserName(resolved) else { return nil }
            return (pwd.pw_uid, resolved)
        }
        func lookupByUID(_ uid: uid_t) -> (uid: uid_t, name: String)? {
            guard uid >= 500 else { return nil }
            var pwd = passwd()
            var result: UnsafeMutablePointer<passwd>?
            var buf = [CChar](repeating: 0, count: 4096)
            guard Darwin.getpwuid_r(uid, &pwd, &buf, buf.count, &result) == 0,
                  result != nil,
                  pwd.pw_uid >= 500,
                  let cName = pwd.pw_name else {
                return nil
            }
            let resolved = String(cString: cName)
            guard isValidConsoleUserName(resolved) else { return nil }
            return (pwd.pw_uid, resolved)
        }

        if let sudoUser = ProcessInfo.processInfo.environment["SUDO_USER"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           let resolved = lookupByName(sudoUser) {
            return resolved
        }
        var consoleStat = stat()
        if Darwin.lstat("/dev/console", &consoleStat) == 0,
           let resolved = lookupByUID(consoleStat.st_uid) {
            return resolved
        }
        return nil
    }

    /// 仅以当前非特权用户身份安全刷新已存在的符号链接（严格校验父目录非符号链接并使用 ln -sfn；root 下跳过用户目录）
    private static func refreshUserCLISymlinks(targetApp: URL, includeSystemLocalBin: Bool) {
        guard geteuid() != 0 else { return }
        let cliBin = targetApp.appendingPathComponent("Contents/MacOS/BetterScreenRecovery")
        var cliStat = stat()
        guard Darwin.lstat(cliBin.path, &cliStat) == 0,
              (cliStat.st_mode & S_IFMT) == S_IFREG,
              FileManager.default.isExecutableFile(atPath: cliBin.path) else {
            return
        }

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let localDir = home + "/.local"
        let localBin = localDir + "/bin"
        let localLink = localBin + "/betterscreen"
        if isRealDirectory(localDir), isRealDirectory(localBin), isSymlink(localLink) {
            _ = Proc.run("/bin/ln", ["-sfn", cliBin.path, localLink])
        }

        if includeSystemLocalBin,
           isRealDirectory("/usr/local/bin"),
           Darwin.access("/usr/local/bin", W_OK | X_OK) == 0,
           isSymlink("/usr/local/bin/betterscreen") {
            _ = Proc.run("/bin/ln", ["-sfn", cliBin.path, "/usr/local/bin/betterscreen"])
        }
    }

    private static func isRealDirectory(_ path: String) -> Bool {
        var st = stat()
        return Darwin.lstat(path, &st) == 0 && (st.st_mode & S_IFMT) == S_IFDIR
    }

    private static func isSymlink(_ path: String) -> Bool {
        var st = stat()
        return Darwin.lstat(path, &st) == 0 && (st.st_mode & S_IFMT) == S_IFLNK
    }

    /// CLI 替换前停止全部运行中的 GUI BetterScreen 进程并等待退出（最多 5 秒）
    private static func stopRunningGUIAppForCLI(uid: uid_t) {
        guard uid >= 500 else { return }
        let domainTarget = "gui/\(uid)/\(LoginAgent.label)"
        if Proc.run("/bin/launchctl", ["print", domainTarget]).status == 0 {
            Proc.run("/bin/launchctl", ["bootout", domainTarget])
        }
        let pgrep = Proc.run("/usr/bin/pgrep", ["-u", String(uid), "-x", "BetterScreen"])
        guard pgrep.status == 0 else { return }
        let selfPID = getpid()
        let pids = pgrep.output
            .split(whereSeparator: \.isWhitespace)
            .compactMap { pid_t($0) }
            .filter { $0 > 0 && $0 != selfPID }
        guard !pids.isEmpty else { return }
        for pid in pids {
            _ = Darwin.kill(pid, SIGTERM)
        }
        for _ in 0..<25 {
            let anyAlive = pids.contains { pid in
                Darwin.kill(pid, 0) == 0 || errno == EPERM
            }
            if !anyAlive { break }
            Thread.sleep(forTimeInterval: 0.2)
        }
    }

    private static func relaunchAfterCLISwap(targetApp: URL, targetUser: (uid: uid_t, name: String)?) {
        if geteuid() == 0 {
            if let user = targetUser, user.uid >= 500 {
                _ = Proc.run("/bin/launchctl", [
                    "asuser", String(user.uid),
                    "/usr/bin/sudo", "-u", user.name,
                    "/usr/bin/open", "-n", targetApp.path,
                ])
            }
            return
        }
        if LoginAgent.isInstalled && targetApp.path == LoginAgent.appPath {
            do {
                if try LoginAgent.enable() == nil {
                    return
                }
            } catch {}
        }
        _ = Proc.run("/usr/bin/open", ["-n", targetApp.path])
    }

    private static func runPrivilegedRootSwapSync(args: [String], authMode: PowerManager.AuthMode) throws {
        if geteuid() == 0 {
            let res = Proc.run("/bin/sh", ["-c", privilegedSwapScript, "_"] + args)
            guard res.status == 0 else {
                throw UpdateError.installFailed(res.output.isEmpty ? "root 替换退出码 \(res.status)" : res.output)
            }
            return
        }
        switch authMode {
        case .sudoOrPrompt where isatty(STDIN_FILENO) != 0:
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
            p.arguments = ["/bin/sh", "-c", privilegedSwapScript, "_"] + args
            do {
                try p.run()
                p.waitUntilExit()
            } catch {
                throw UpdateError.installFailed("\(error)")
            }
            guard p.terminationStatus == 0 else {
                throw UpdateError.installFailed("sudo 替换退出码 \(p.terminationStatus)")
            }
        default:
            let cmd = (["/bin/sh", "-c", Proc.q(privilegedSwapScript), "_"] + args.map(Proc.q)).joined(separator: " ")
            let runner: HiDPIOverride.Runner = (authMode == .appleScript) ? .appleScript : .osascript
            do {
                try HiDPIOverride.runPrivileged(cmd, via: runner)
            } catch let err as ScaleError {
                switch err {
                case .cancelled: throw UpdateError.cancelled
                case .privileged(let msg): throw UpdateError.installFailed(msg)
                default: throw UpdateError.installFailed("\(err)")
                }
            } catch {
                throw UpdateError.installFailed("\(error)")
            }
        }
    }

    // MARK: - Bounded Allowlisted Networking

    private static func makeEphemeralSession(
        requestTimeout: TimeInterval,
        resourceTimeout: TimeInterval,
        delegate: URLSessionDataDelegate
    ) -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = requestTimeout
        cfg.timeoutIntervalForResource = resourceTimeout
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.urlCache = nil
        cfg.httpCookieAcceptPolicy = .never
        cfg.httpShouldSetCookies = false
        return URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
    }

    private static func fetchAllowlistedData(
        from url: URL,
        accept: String,
        userAgentVersion: String,
        maxBytes: Int64
    ) async throws -> Data {
        guard isAllowedDownloadURL(url) else {
            throw UpdateError.disallowedURL(url.absoluteString)
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("BetterScreen/\(userAgentVersion)", forHTTPHeaderField: "User-Agent")

        let delegate = BoundedAllowlistedSessionDelegate(maxBytes: maxBytes, sink: .memory)
        let session = makeEphemeralSession(requestTimeout: 20, resourceTimeout: 60, delegate: delegate)
        defer { session.finishTasksAndInvalidate() }
        return try await delegate.run(request: request, session: session)
    }

    private static func downloadAllowlistedFile(
        from url: URL,
        to destination: URL,
        userAgentVersion: String,
        maxBytes: Int64
    ) async throws {
        guard isAllowedDownloadURL(url) else {
            throw UpdateError.disallowedURL(url.absoluteString)
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("BetterScreen/\(userAgentVersion)", forHTTPHeaderField: "User-Agent")

        let delegate = BoundedAllowlistedSessionDelegate(maxBytes: maxBytes, sink: .file(destination))
        let session = makeEphemeralSession(requestTimeout: 30, resourceTimeout: 180, delegate: delegate)
        defer { session.finishTasksAndInvalidate() }
        _ = try await delegate.run(request: request, session: session)
    }
}
