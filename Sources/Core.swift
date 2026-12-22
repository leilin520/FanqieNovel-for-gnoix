import Foundation
import LvguoCore

/// lvguo-core（GPL-3.0，静态链接，Vendor 随包提供源码与许可证）
/// C ABI 封装：lvguo_init / lvguo_call / lvguo_free，JSON 进出，
/// 返回统一信封 {"ok":true,"data":...} / {"ok":false,"error":"..."}。
/// 核心是同步接口，所有调用放到后台串行队列，避免阻塞主线程、
/// 也避免并发调用核心内部状态（签名/解密）互相踩；初始化只做一次。
/// 不启动核心本地 HTTP API 服务（lvguo_start_http 不调）；
/// 短剧 play 返回的 127.0.0.1 解密流是核心媒体服务，与 API 服务无关。
struct FanqieCoreError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

final class FanqieCore: @unchecked Sendable {
    static let shared = FanqieCore()

    private let queue = DispatchQueue(
        label: "fanqie.core", qos: .userInitiated)
    private let lock = NSLock()
    private var ready = false

    private init() {}

    /// 取消标记：Swift Task 取消时置位，串行队列执行前检查。
    /// 连点标签时旧聚合任务已被取消，但它已入队的签名调用
    /// 原先取消不掉，新标签首批只能等旧队列排空；现在过期
    /// 调用在队首直接跳过（抛 CancellationError），不占核心。
    private final class CancelBox: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false
        func cancel() {
            lock.lock(); cancelled = true; lock.unlock()
        }
        var isCancelled: Bool {
            lock.lock(); defer { lock.unlock() }; return cancelled
        }
    }

    /// 调用核心动作，返回信封里的 data 本体（字典/数组/字符串等）。
    /// 入队前已取消直接抛错不入队；排队中被取消，轮到执行时
    /// 跳过不调核心；已在执行的那一次同步调用无法打断，照常返回。
    func call(_ action: String, _ params: [String: Any] = [:]) async throws -> Any {
        if Task.isCancelled { throw CancellationError() }
        let box = CancelBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    if box.isCancelled {
                        continuation.resume(throwing: CancellationError())
                        return
                    }
                    do {
                        try self.ensureInit()
                        if action == "play" { lvguo_media_revive() }
                        let paramsJSON = Self.json(params)
                        let raw = action.withCString { actionPointer in
                            paramsJSON.withCString { paramsPointer in
                                lvguo_call(actionPointer, paramsPointer)
                            }
                        }
                        continuation.resume(
                            returning: try Self.parse(Self.take(raw)))
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            box.cancel()
        }
    }

    /// 签名接口直通：fanqie.request {path, query}，
    /// 返回签名接口 JSON 的 data 本体（字典）。
    func fanqieRequest(path: String, query: [String: String]) async throws -> [String: Any] {
        let value = try await call("fanqie.request",
                                   ["path": path, "query": query])
        guard let dict = value as? [String: Any] else {
            throw FanqieCoreError(message: "签名核心返回格式不正确")
        }
        return dict
    }

    /// 章节全文：fanqie.content {item_id, book_id}，
    /// registerkey + batch_full + AES 解密都在核心内完成，
    /// 返回 {items:{<item_id>:{xhtml}}}，这里取出 xhtml 原文。
    /// 小说 xhtml 是 h1/p/blk 正文，漫画 xhtml 是 {picInfos:[...]} JSON。
    func fanqieContent(itemId: String, bookId: String) async throws -> String {
        let value = try await call("fanqie.content",
                                   ["item_id": itemId, "book_id": bookId])
        if let text = value as? String, !text.isEmpty { return text }
        guard let dict = value as? [String: Any] else {
            throw FanqieCoreError(message: "签名核心正文返回格式不正确")
        }
        if let items = dict["items"] as? [String: Any] {
            if let entry = items[itemId] as? [String: Any],
               let xhtml = entry["xhtml"] as? String, !xhtml.isEmpty {
                return xhtml
            }
            // item_id 键对不上时取第一条（单章请求只会回来一条）
            for entry in items.values {
                if let entry = entry as? [String: Any],
                   let xhtml = entry["xhtml"] as? String, !xhtml.isEmpty {
                    return xhtml
                }
            }
        }
        if let xhtml = dict["xhtml"] as? String, !xhtml.isEmpty {
            return xhtml
        }
        throw FanqieCoreError(message: "签名核心未返回正文")
    }

    // MARK: 初始化（只一次，失败不置 ready，下次调用重试）

    private func ensureInit() throws {
        lock.lock()
        defer { lock.unlock() }
        if ready { return }
        // 数据目录放插件目录下的子目录，跟书架/设置数据分开；
        // 插件目录未注入时 FanqieStorage.dir 本身已回退到 Documents/fanqie
        let directory = FanqieStorage.dir
            .appendingPathComponent("FanqieCore", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true)
        let config: [String: Any] = [
            "dataDir": directory.path,
            "hostKind": "ios",
            "updateMode": "disabled",
        ]
        let configJSON = Self.json(config)
        let raw = configJSON.withCString { lvguo_init($0) }
        _ = try Self.parse(Self.take(raw))
        ready = true
    }

    // MARK: JSON / 指针

    private static func json(_ object: [String: Any]) -> String {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object) else {
            return "{}"
        }
        return String(decoding: data, as: UTF8.self)
    }

    private static func take(_ pointer: UnsafeMutablePointer<CChar>?) -> String {
        guard let pointer else { return "" }
        defer { lvguo_free(pointer) }
        return String(cString: pointer)
    }

    private static func parse(_ raw: String) throws -> Any {
        guard let object = (try? JSONSerialization.jsonObject(
            with: Data(raw.utf8))) as? [String: Any] else {
            throw FanqieCoreError(message: "签名核心返回无效数据")
        }
        if object["ok"] as? Bool == true {
            return object["data"] ?? NSNull()
        }
        throw FanqieCoreError(
            message: object["error"] as? String ?? "签名核心暂时不可用，请稍后重试")
    }
}
