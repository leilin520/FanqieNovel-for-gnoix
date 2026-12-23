import Foundation

/// 番茄接口层（全部重写；开发灵感来自 Fanqie-novel-Downloader，
/// 该仓库无许可证、源码不在公开仓库，未使用其代码）。
/// v1.2.0 接入 lvguo-core 签名核心（见 Core.swift）：签名搜索/
/// bookmall 发现/签名目录/解密全文（小说+漫画）/短剧搜索详情取流
/// 走核心；web 接口（榜单/top30/分类/详情/目录/SSR 正文）与
/// novel.snssdk 轻量搜索保留作回退。实测（2026-12-21 VM）核心
/// fanqie.request / fanqie.content 与短剧 search/detail/play/
/// rank/home 均通。
enum API {
    static let web = "https://fanqienovel.com"
    static let ua = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    static func get(_ url: String, referer: String? = nil) async throws -> Data {
        guard let u = URL(string: url) else { throw Err.badURL }
        var req = URLRequest(url: u)
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.setValue(referer ?? web + "/", forHTTPHeaderField: "Referer")
        req.timeoutInterval = 20
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            throw Err.http(http.statusCode)
        }
        if data.isEmpty { throw Err.empty }
        return data
    }

    enum Err: LocalizedError {
        case badURL, empty, http(Int), parse, emptyResult
        case searchBlocked, needSignature, mediaBlocked, mangaBlocked
        var errorDescription: String? {
            switch self {
            case .badURL: return "地址无效"
            case .empty: return "接口返回空（可能被风控拦截，换网络再试）"
            case .http(let c): return "HTTP \(c)"
            case .parse: return "解析失败"
            case .emptyResult: return "接口返回为空，请下拉刷新或点重试"
            case .searchBlocked:
                return "搜索暂时不可用（接口被风控拦截），请稍后再试或用书城找书"
            case .needSignature:
                return "签名核心暂时不可用，请稍后重试"
            case .mediaBlocked:
                return "发现接口被风控拦截或返回为空，请稍后再试"
            case .mangaBlocked:
                return "漫画图片暂时取不到，请稍后再试"
            }
        }
    }

    /// 查询参数编码：urlQueryAllowed 不编码 &+=，关键词带这些字符会串参
    static func enc(_ s: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    /// 封面/图片 URL 基础归一化：协议相对、http、首尾空白、空格
    static func basicCoverURL(_ raw: String) -> String {
        var u = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if u.hasPrefix("//") { u = "https:" + u }
        else if u.hasPrefix("http://") { u = "https://" + u.dropFirst(7) }
        return u.replacingOccurrences(of: " ", with: "%20")
    }

    /// 从 novel-pic URL 提取图片 id：/novel-pic/<id>~tplv-…?签名
    /// 只取 id 本体（去 ~tplv 后缀、query、图片扩展名）。
    /// id 含非常规字符时返回 nil，不乱改原 URL。
    static func novelPicId(_ url: String) -> String? {
        guard let r = url.range(of: "/novel-pic/") else { return nil }
        var id = String(url[r.upperBound...])
        for sep: Character in ["~", "?", "#", "/", "&"] {
            if let i = id.firstIndex(of: sep) {
                id = String(id[..<i])
            }
        }
        for ext in [".jpg", ".jpeg", ".png", ".webp"] {
            if id.lowercased().hasSuffix(ext) {
                id = String(id.dropLast(ext.count))
                break
            }
        }
        guard !id.isEmpty,
              id.allSatisfy({ $0.isLetter || $0.isNumber
                              || $0 == "_" || $0 == "-" })
        else { return nil }
        return id
    }

    /// 封面 URL 归一化。接口给的封面是签名 URL
    /// （p3-reading-sign.fqnovelpic.com/novel-pic/<id>~tplv-resize:225
    /// 带签名参数），签名过期即 403——缓存列表（works-cache
    /// 1h~24h）里存的全是过期封面，表现为前几本新拉的有封面、
    /// 后面整排占位。实测无签名路径可用：
    /// https://p6-novel.byteimg.com/large/novel-pic/<id> 返回
    /// 200 JPEG。故凡含 /novel-pic/ 的 URL 一律提取 id 重写为
    /// 无签名 large 路径；work() 入库与 CoverView 显示都走这里，
    /// 旧缓存/书架里存的过期签名 URL 显示时自动修复。
    /// 例外：/origin/novel-pic/ 是漫画原图无签名路径（本身可用），
    /// 重写成 large 会降分辨率，保持原样。
    static func normalizeCover(_ raw: String) -> String {
        let u = basicCoverURL(raw)
        if !u.contains("/origin/novel-pic/"),
           let id = novelPicId(u) {
            return "https://p3-novel.byteimg.com/large/novel-pic/\(id)"
        }
        return u
    }

    /// 封面加载候选链（CoverView 逐个重试）：
    /// 归一化无签名 URL → 原 URL（签名未过期时可用）→
    /// 原 URL 去 query/tplv → p6 无签名镜像兜底。
    static func coverCandidates(_ raw: String) -> [String] {
        let original = basicCoverURL(raw)
        guard !original.isEmpty else { return [] }
        var stripped = original
        if let i = stripped.firstIndex(where: { $0 == "?" || $0 == "#" }) {
            stripped = String(stripped[..<i])
        }
        if let i = stripped.firstIndex(of: "~") {
            stripped = String(stripped[..<i])
        }
        var out: [String] = []
        for cand in [normalizeCover(raw), original, stripped] {
            if !cand.isEmpty, !out.contains(cand) { out.append(cand) }
        }
        if let id = novelPicId(original) {
            let mirror = "https://p6-novel.byteimg.com/large/novel-pic/\(id)"
            if !out.contains(mirror) { out.append(mirror) }
        }
        return out
    }

    static func json(_ url: String) async throws -> [String: Any] {
        let d = try await get(url)
        guard let o = try? JSONSerialization.jsonObject(with: d),
              let dict = o as? [String: Any] else { throw Err.parse }
        return dict
    }

    // MARK: 结果缓存（内存+磁盘，带过期）/ 聚合合并 / 扩词
    /// 分类/搜索结果缓存：内存 + 磁盘 JSON（插件目录
    /// works-cache.json）。新鲜期内直接返回不再发请求；过期但
    /// 未超 24h 的旧结果先渐进显示、后台刷新替换（SWR）；
    /// 弱结果（<20 条）TTL 缩到 5 分钟，避免弱分类被缓存钉死。
    /// 条目上限 80，超限删最旧；新结果明显更弱时不覆盖旧缓存
    /// （部分接口挂掉的刷新不把好列表刷没）。
    final class WorksCache: @unchecked Sendable {
        static let shared = WorksCache()
        private struct Entry: Codable {
            var at: Double
            var works: [Work]
            // 弱结果标记（垫底热门补齐的分类）：条数被垫到
            // 20+ 也不算强结果，TTL 仍按弱结果算。旧缓存
            // 文件无此键，Optional 解码为 nil 按强结果处理，
            // 过期一轮后即被新标记覆盖。
            var weak: Bool?
        }
        private let lock = NSLock()
        private var mem: [String: Entry] = [:]
        private var loaded = false
        private var saveGen = 0
        private let saveQueue = DispatchQueue(
            label: "fanqie.works-cache", qos: .utility)
        private init() {}
        private var file: URL {
            FanqieStorage.dir
                .appendingPathComponent("works-cache.json")
        }
        private func loadDiskLocked() {
            if loaded { return }
            loaded = true
            guard let d = try? Data(contentsOf: file),
                  let dict = try? JSONDecoder().decode(
                      [String: Entry].self, from: d) else { return }
            for (k, v) in dict where mem[k] == nil { mem[k] = v }
        }
        /// 返回 (结果, 是否新鲜)；超 24h 视为无缓存
        func get(_ key: String,
                 baseTTL: TimeInterval) -> (works: [Work], fresh: Bool)? {
            lock.lock(); defer { lock.unlock() }
            loadDiskLocked()
            guard let e = mem[key], !e.works.isEmpty else { return nil }
            let age = Date().timeIntervalSince1970 - e.at
            if age > 24 * 3600 { mem[key] = nil; return nil }
            let ttl = (e.works.count >= 20 && e.weak != true)
                ? baseTTL : min(baseTTL, 300)
            return (e.works, age < ttl)
        }
        /// weak：垫底补齐的弱结果，TTL 缩短（见 get）。
        /// force：下拉刷新真拉到的结果强制覆盖，哪怕条数
        /// 比旧的垫底强缓存少——否则刷新换出的新内容
        /// 存不进去，下次进来又变回旧列表。
        func set(_ key: String, _ works: [Work],
                 weak: Bool = false, force: Bool = false) {
            guard !works.isEmpty else { return }
            lock.lock()
            loadDiskLocked()
            if !force, let old = mem[key], old.works.count >= 20,
               old.weak != true, works.count < 20 {
                lock.unlock(); return
            }
            mem[key] = Entry(at: Date().timeIntervalSince1970,
                             works: Array(works.prefix(150)),
                             weak: weak ? true : nil)
            if mem.count > 80 {
                let sorted = mem.sorted { $0.value.at < $1.value.at }
                for (k, _) in sorted.prefix(mem.count - 80) {
                    mem[k] = nil
                }
            }
            saveGen += 1
            let gen = saveGen
            let snapshot = mem
            lock.unlock()
            saveQueue.async { [weak self] in
                guard let self else { return }
                self.lock.lock()
                let latest = self.saveGen == gen
                self.lock.unlock()
                guard latest,
                      let d = try? JSONEncoder().encode(snapshot)
                else { return }
                try? d.write(to: self.file, options: .atomic)
            }
        }
    }

    /// 去重补齐：同一 id 的两条记录互补空字段——已有条目
    /// 封面/author/intro 为空时用新条目的补上（反之已有
    /// 非空则保留，不被空值冲掉）。已有封面是过期签名形态
    /// （fqnovelpic/~tplv，多来自旧缓存先入合并器）且新条目
    /// 有封面时直接换新封面。返回是否有字段被补/换。
    @discardableResult
    static func fillMissing(_ base: inout Work, from other: Work) -> Bool {
        var changed = false
        let otherCover = other.cover.isEmpty
            ? "" : normalizeCover(other.cover)
        if base.cover.isEmpty, !otherCover.isEmpty {
            base.cover = otherCover; changed = true
        } else if !otherCover.isEmpty,
                  base.cover.contains("fqnovelpic")
                    || base.cover.contains("~tplv") {
            base.cover = otherCover; changed = true
        }
        if base.author.isEmpty, !other.author.isEmpty {
            base.author = other.author; changed = true
        }
        if base.intro.isEmpty, !other.intro.isEmpty {
            base.intro = other.intro; changed = true
        }
        return changed
    }

    // MARK: 目录缓存（书架秒开）
    /// 书架点开直达的目录缓存：内存 + 磁盘 JSON（插件目录
    /// chapters-cache.json），key=kind:id，TTL 24h。命中直接
    /// 进阅读器、后台刷新（见 refreshChaptersInBackground）；
    /// 无缓存才等接口。条目上限 50，超限删最旧（长篇目录
    /// 一本可达上千章，不设上限磁盘会一直涨）。
    final class ChaptersCache: @unchecked Sendable {
        static let shared = ChaptersCache()
        private struct Entry: Codable {
            var at: Double
            var chapters: [Chapter]
        }
        private let lock = NSLock()
        private var mem: [String: Entry] = [:]
        private var loaded = false
        private var saveGen = 0
        /// 在途目录拉取：protected=false 表示只有预取在等，
        /// 预取被取消时可连带取消它（签名调用排队中会被
        /// Core 的取消标记跳过）；一旦有用户点开加入等待，
        /// protected 置 true，预取取消不得带走它。
        /// cancelRequested 在锁内先于 task.cancel() 置位：
        /// 取消决定与新加入者同锁串行化，加入者看到标记
        /// 就换新 flight，不会加入一个已决定取消、只是
        /// cancel() 还没落地的任务（protected/isCancelled
        /// 单独查都有这个窗口）。protected 与
        /// cancelRequested 只在 ChaptersCache.lock 内读写。
        private final class Flight: @unchecked Sendable {
            let token = UUID()
            var task: Task<[Chapter], Error>!
            var protected: Bool
            var cancelRequested = false
            init(protected: Bool) { self.protected = protected }
        }
        private var inFlight: [String: Flight] = [:]
        private let saveQueue = DispatchQueue(
            label: "fanqie.chapters-cache", qos: .utility)
        private init() {}
        private var file: URL {
            FanqieStorage.dir
                .appendingPathComponent("chapters-cache.json")
        }
        private func loadDiskLocked() {
            if loaded { return }
            loaded = true
            guard let d = try? Data(contentsOf: file),
                  let dict = try? JSONDecoder().decode(
                      [String: Entry].self, from: d) else { return }
            for (k, v) in dict where mem[k] == nil { mem[k] = v }
        }
        /// 书架出现时后台预载：磁盘解码（可达数 MB）不压在
        /// 用户点开那一刻的主线程上
        func preload() {
            lock.lock(); defer { lock.unlock() }
            loadDiskLocked()
        }
        /// 返回 (目录, 缓存年龄秒)；超 24h 视为无缓存
        func get(_ key: String)
            -> (chapters: [Chapter], age: TimeInterval)? {
            lock.lock(); defer { lock.unlock() }
            loadDiskLocked()
            guard let e = mem[key], !e.chapters.isEmpty else { return nil }
            let age = Date().timeIntervalSince1970 - e.at
            if age > 24 * 3600 { mem[key] = nil; return nil }
            return (e.chapters, max(age, 0))
        }
        func set(_ key: String, _ chapters: [Chapter]) {
            guard !chapters.isEmpty else { return }
            lock.lock()
            loadDiskLocked()
            mem[key] = Entry(at: Date().timeIntervalSince1970,
                             chapters: chapters)
            if mem.count > 50 {
                let sorted = mem.sorted { $0.value.at < $1.value.at }
                for (k, _) in sorted.prefix(mem.count - 50) {
                    mem[k] = nil
                }
            }
            saveGen += 1
            let gen = saveGen
            let snapshot = mem
            lock.unlock()
            saveQueue.async { [weak self] in
                guard let self else { return }
                self.lock.lock()
                let latest = self.saveGen == gen
                self.lock.unlock()
                guard latest,
                      let d = try? JSONEncoder().encode(snapshot)
                else { return }
                try? d.write(to: self.file, options: .atomic)
            }
        }
        /// 同一本书并发拉目录合并成一次：预取与点开撞上时
        /// 点开直接等预取那次的结果，不再往签名串行核心
        /// 队列里塞一份重复调用。skippable=true（预取）被
        /// 取消时，若没有用户点开在等同一本，连带取消在途
        /// 任务——否则取消传不到签名串行队列，点开别的书/
        /// 搜索还要排在预取后面等一次；用户点开
        /// （skippable=false）加入即把在途任务置 protected，
        /// 预取取消带不走它。
        /// 例外：openDirect 是先取消预取、再 fetchChapters
        /// 加入的，预取的取消可能先于加入落地——此时在途
        /// flight 已决定取消（cancelRequested/isCancelled），
        /// 不能再加入等它（await 会直接抛 CancellationError
        /// 弹「打开失败」），换一个新 flight 顶替它。旧
        /// flight 的等待者（预取）照常收到取消，其 defer
        /// 靠 token 校验不会删掉新条目。
        func coalesced(_ key: String, skippable: Bool = false,
                       _ op: @escaping @Sendable () async throws
                           -> [Chapter]) async throws -> [Chapter] {
            lock.lock()
            let flight: Flight
            if let existing = inFlight[key],
               !existing.cancelRequested,
               !existing.task.isCancelled {
                if !skippable { existing.protected = true }
                flight = existing
            } else {
                flight = Flight(protected: !skippable)
                flight.task = Task { try await op() }
                inFlight[key] = flight
            }
            lock.unlock()
            defer {
                lock.lock()
                if inFlight[key]?.token == flight.token {
                    inFlight[key] = nil
                }
                lock.unlock()
            }
            return try await withTaskCancellationHandler {
                try await flight.task.value
            } onCancel: { [weak self] in
                guard skippable else { return }
                self?.cancelFlightIfSkippable(key, token: flight.token)
            }
        }
        private func cancelFlightIfSkippable(_ key: String,
                                             token: UUID) {
            lock.lock()
            let flight = inFlight[key]
            var toCancel: Flight?
            if let flight, flight.token == token,
               !flight.protected {
                // 标记必须在锁内、cancel() 之前置位：之后
                // 加入者要么先于本决定加入（已置 protected，
                // 走不到这里），要么看到标记换新 flight，
                // 不存在「加入后才被这次取消带走」的窗口。
                // cancel() 本身放锁外，避免取消处理链同步
                // 回调时与本锁纠缠。
                flight.cancelRequested = true
                toCancel = flight
            }
            lock.unlock()
            toCancel?.task.cancel()
        }
    }

    static func chaptersKey(kind: WorkKind, id: String) -> String {
        kind.rawValue + ":" + id
    }

    /// 查目录缓存（24h 内），命中返回目录与年龄
    static func cachedChapters(kind: WorkKind, id: String)
        -> (chapters: [Chapter], age: TimeInterval)? {
        ChaptersCache.shared.get(chaptersKey(kind: kind, id: id))
    }

    /// 拉目录并写缓存：小说走 web 目录接口，漫画走签名
    /// 目录，短剧走核心 detail 分集（与详情页同一套接口）。
    /// 并发同书合并（见 ChaptersCache.coalesced）。
    static func fetchChapters(kind: WorkKind, id: String,
                              skippable: Bool = false)
        async throws -> [Chapter] {
        let key = chaptersKey(kind: kind, id: id)
        return try await ChaptersCache.shared.coalesced(
            key, skippable: skippable) {
            let chapters: [Chapter]
            switch kind {
            case .novel:
                chapters = try await novelChapters(id)
            case .manga:
                chapters = try await appDirectory(bookId: id, kind: .manga)
            case .drama:
                chapters = try await dramaDetail(seriesId: id).chapters
            }
            ChaptersCache.shared.set(key, chapters)
            return chapters
        }
    }

    /// 详情页拉到的目录喂缓存：之后书架点开同书直接秒开，
    /// 不用等预取/再拉一次
    static func storeChapters(kind: WorkKind, id: String,
                              _ chapters: [Chapter]) {
        ChaptersCache.shared.set(
            chaptersKey(kind: kind, id: id), chapters)
    }

    /// 缓存命中秒开后的后台刷新：拉到新目录返回给阅读器
    /// 回写（追更的新章/新集当次就能看到，不用退出重进），
    /// 同时更新缓存供下次用；失败返回 nil 静默。缓存还很
    /// 新（<5 分钟）不刷；延迟 3 秒再拉，让阅读器首章/
    /// 首集的请求先进签名核心队列，不跟它抢。
    static func refreshChaptersInBackground(kind: WorkKind, id: String,
                                            age: TimeInterval)
        async -> [Chapter]? {
        guard age >= 300 else { return nil }
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        if Task.isCancelled { return nil }
        return try? await fetchChapters(kind: kind, id: id)
    }

    // MARK: 预取任务登记（搜索/点开时可取消让路）
    private final class PrefetchBox: @unchecked Sendable {
        static let shared = PrefetchBox()
        private let lock = NSLock()
        private var task: Task<Void, Never>?
        func register(_ t: Task<Void, Never>) {
            lock.lock(); task = t; lock.unlock()
        }
        func cancel() {
            lock.lock(); let t = task; task = nil; lock.unlock()
            t?.cancel()
        }
    }
    static func registerChapterPrefetch(_ t: Task<Void, Never>) {
        PrefetchBox.shared.register(t)
    }
    /// 取消书架目录预取给前台请求让路：取消经 coalesced
    /// 传到在途签名调用，排队中的直接跳过不占核心
    static func cancelChapterPrefetch() {
        PrefetchBox.shared.cancel()
    }

    /// 书架目录预取（调用方给前 8 本）：只预取无缓存的，
    /// 失败静默。小说 web 接口并行；漫画/短剧走签名串行
    /// 核心，逐个低优先级拉、间隔 400ms，给搜索/点开的
    /// 请求留插队窗口，不把核心队列堵满。开头先等 800ms：
    /// 用户进书架马上点书/搜书时先让路（期间任务被取消
    /// 就整批停下；已入队未执行的签名调用靠 Core 的取消
    /// 标记跳过，合并中的那一次除外，见 coalesced）。
    static func prefetchChapters(_ works: [Work]) async {
        ChaptersCache.shared.preload()
        try? await Task.sleep(nanoseconds: 800_000_000)
        if Task.isCancelled { return }
        let todo = works.filter {
            cachedChapters(kind: $0.kind, id: $0.id) == nil
        }
        if todo.isEmpty { return }
        let novels = todo.filter { $0.kind == .novel }
        let signed = todo.filter { $0.kind != .novel }
        await withTaskGroup(of: Void.self) { group in
            for w in novels {
                group.addTask(priority: .utility) {
                    _ = try? await fetchChapters(
                        kind: w.kind, id: w.id, skippable: true)
                }
            }
            if !signed.isEmpty {
                group.addTask(priority: .background) {
                    for w in signed {
                        if Task.isCancelled { break }
                        _ = try? await fetchChapters(
                            kind: w.kind, id: w.id, skippable: true)
                        try? await Task.sleep(nanoseconds: 400_000_000)
                    }
                }
            }
        }
    }

    /// 聚合合并器：多路并发结果去重累积，每有新增就把累计
    /// 快照推给 onProgress（先出第一批、后台补量渐进显示）。
    /// add 在锁内串行化并推送，快照顺序即推送顺序；
    /// rankKeyword 非空时快照按书名匹配度排序（搜索用）。
    final class WorksMerger: @unchecked Sendable {
        private let lock = NSLock()
        private var indexById: [String: Int] = [:]
        private var out: [Work] = []
        private let cap: Int
        private let rankKeyword: String?
        private let onProgress: (@Sendable ([Work]) -> Void)?
        init(cap: Int = 150, rankKeyword: String? = nil,
             onProgress: (@Sendable ([Work]) -> Void)? = nil) {
            self.cap = cap
            self.rankKeyword = rankKeyword
            self.onProgress = onProgress
        }
        var count: Int {
            lock.lock(); defer { lock.unlock() }; return out.count
        }
        var snapshot: [Work] {
            lock.lock(); defer { lock.unlock() }
            return sortedLocked()
        }
        private func sortedLocked() -> [Work] {
            guard let kw = rankKeyword else { return out }
            return out.sorted {
                rank($0.title, kw) < rank($1.title, kw)
            }
        }
        /// 合并一批，返回真正新增的条目（去重后）。
        /// 重复 id 不直接丢弃：用新条目补齐已有条目的
        /// 封面/author/intro 空缺（见 fillMissing），补齐
        /// 也触发 onProgress 让界面把占位封面换成真封面；
        /// 达到 cap 后新条目不再入列，但对已有条目的
        /// 补齐照常进行。
        @discardableResult
        func add(_ list: [Work]) -> [Work] {
            lock.lock()
            var fresh: [Work] = []
            var filled = false
            for w in list {
                if let i = indexById[w.id] {
                    if API.fillMissing(&out[i], from: w) {
                        filled = true
                    }
                } else if out.count < cap {
                    var w = w
                    if !w.cover.isEmpty {
                        w.cover = API.normalizeCover(w.cover)
                    }
                    indexById[w.id] = out.count
                    out.append(w); fresh.append(w)
                }
            }
            if !fresh.isEmpty || filled {
                onProgress?(sortedLocked())
            }
            lock.unlock()
            return fresh
        }
    }

    final class ErrorBox: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Error?
        func set(_ e: Error) {
            lock.lock(); stored = e; lock.unlock()
        }
        var error: Error? {
            lock.lock(); defer { lock.unlock() }; return stored
        }
    }

    /// 一波并行任务：各路完成即由任务内部合并推送；累计达到
    /// target 后取消剩余。注意签名核心是串行队列（Core.swift），
    /// 已入队未执行的调用在轮到时按取消标记跳过（见 Core），
    /// 但签名路仍靠分波控制提交量，真并行只对网络路
    /// （轻量搜索/分类榜/web）有效。
    /// 返回各路是否成功（成功含 0 结果，搜索报错语义靠它）。
    @discardableResult
    static func runWave(_ jobs: [@Sendable () async -> Bool],
                        merger: WorksMerger,
                        target: Int) async -> [Bool] {
        if jobs.isEmpty { return [] }
        var results: [Bool] = []
        await withTaskGroup(of: Bool.self) { group in
            for job in jobs { group.addTask { await job() } }
            for await ok in group {
                results.append(ok)
                if merger.count >= target { group.cancelAll() }
            }
        }
        return results
    }

    /// 渐进结果流（书城用）：中间批次 finished=false，
    /// 最后一包 finished=true（works 为权威全量，或 error）。
    /// 消费端取消/退出迭代会取消生产任务，聚合在波次/分页
    /// 边界停下，不再往签名串行队列塞新请求。
    struct WorksUpdate {
        var works: [Work]
        var finished: Bool
        var error: String? = nil
    }

    private static func worksStream(
        _ body: @escaping @Sendable (
            @escaping @Sendable ([Work]) -> Void
        ) async throws -> [Work]
    ) -> AsyncStream<WorksUpdate> {
        AsyncStream { continuation in
            let task = Task {
                do {
                    let list = try await body { batch in
                        continuation.yield(WorksUpdate(
                            works: batch, finished: false))
                    }
                    continuation.yield(WorksUpdate(
                        works: list, finished: true))
                } catch {
                    continuation.yield(WorksUpdate(
                        works: [], finished: true,
                        error: error.localizedDescription))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func tagWorksStream(kind: WorkKind, group: String,
                               tag: String,
                               forceRefresh: Bool = false)
        -> AsyncStream<WorksUpdate> {
        worksStream { progress in
            try await tagWorks(kind: kind, group: group, tag: tag,
                               page: 0, forceRefresh: forceRefresh,
                               onProgress: progress)
        }
    }

    static func searchStream(kind: WorkKind, keyword: String,
                             forceRefresh: Bool = false)
        -> AsyncStream<WorksUpdate> {
        worksStream { progress in
            switch kind {
            case .novel:
                return try await searchNovel(
                    keyword, authorMode: false,
                    forceRefresh: forceRefresh, onProgress: progress)
            case .manga:
                return try await searchManga(
                    keyword, forceRefresh: forceRefresh,
                    onProgress: progress)
            case .drama:
                return try await searchDrama(
                    keyword, forceRefresh: forceRefresh,
                    onProgress: progress)
            }
        }
    }

    /// 条目是否与任一词相关（标题/简介/分类含词）
    static func matches(_ w: Work, _ words: [String]) -> Bool {
        words.contains {
            w.title.contains($0) || w.intro.contains($0)
                || w.category.contains($0)
        }
    }

    /// 弱分类扩词：近义词表 + 复合标签拆分 + 前后缀剥离 +
    /// 版块名组合。顺序即优先级（主词在前），分波按序消费，
    /// 结果 <20 时自动吃到后面的词。
    static func expandKeywords(kind: WorkKind, group: String,
                               query: String) -> [String] {
        var out: [String] = []
        func push(_ s: String) {
            let t = s.trimmingCharacters(in: .whitespaces)
            if t.count >= 2, !out.contains(t) { out.append(t) }
        }
        push(query)
        for s in synonyms[query] ?? [] { push(s) }
        for part in query.split(separator: "/") {
            push(String(part))
        }
        push(query + kind.title)
        if !group.isEmpty, group != query,
           !query.contains(group) {
            push(group + query)
        }
        for pre in ["都市", "玄幻", "古风", "现代", "古代", "豪门",
                    "校园", "悬疑", "奇幻", "民国", "年代", "乡村",
                    "职场"] where query.hasPrefix(pre) {
            push(String(query.dropFirst(pre.count)))
        }
        for suf in ["脑洞", "爱情", "日常", "系统", "流"]
        where query.hasSuffix(suf) {
            push(String(query.dropLast(suf.count)))
        }
        push("热门" + query)
        push(query + "热门")
        if kind == .manga, !group.isEmpty {
            push(group + "漫画")
        }
        return out
    }

    /// 近义/相关词表（漫画标签全覆盖，小说/短剧弱标签为主）。
    /// 单标签词在签名/轻量搜索里命中太少（如漫画「异能」
    /// 只有 2-3 条），靠这些同类词把内容拉齐。
    static let synonyms: [String: [String]] = [
        // 漫画·幻想
        "玄幻": ["东方玄幻", "修仙", "玄幻脑洞", "异世大陆", "传统玄幻"],
        "系统": ["系统流", "开挂", "签到系统", "神豪系统"],
        "重生": ["重生复仇", "逆袭重生", "前世今生"],
        "穿越": ["穿越古代", "异世穿越", "穿书"],
        "末世": ["末日求生", "废土", "丧尸", "末世求生"],
        "无限流": ["副本", "惊悚游戏", "规则怪谈", "无限副本"],
        "星际": ["星际机甲", "科幻", "未来星际"],
        "异能": ["都市异能", "超能力", "异能觉醒", "觉醒",
                 "高武", "都市高武", "灵气复苏"],
        "都市脑洞": ["都市异能", "都市高武", "脑洞", "灵气复苏"],
        "西幻": ["西方奇幻", "魔法", "异世界", "精灵"],
        "开挂": ["系统", "无敌", "开挂人生"],
        "妖怪": ["妖族", "灵异", "捉妖", "山海经"],
        // 漫画·古风
        "公主": ["公主逆袭", "王妃", "宫廷", "女帝"],
        "宫斗宅斗": ["宫斗", "宅斗", "后宫", "嫡女"],
        "医术": ["神医", "医妃", "毒医", "妙手神医"],
        "武侠仙侠": ["武侠", "仙侠", "江湖", "修仙"],
        "王公贵族": ["王爷", "侯府", "权臣", "皇子"],
        "虐恋情深": ["虐恋", "追妻", "破镜重圆", "替身"],
        // 漫画·恋爱
        "替身": ["替身新娘", "替嫁", "白月光", "虐恋"],
        "校园": ["校园恋爱", "青春校园", "学霸", "校花"],
        "萌宝": ["萌宝归来", "团宠", "奶爸", "福宝"],
        "娱乐圈": ["影后", "明星", "顶流", "综艺"],
        "甜宠": ["甜蜜", "宠妻", "闪婚", "豪门总裁"],
        "职场": ["职场逆袭", "业界精英", "办公室恋情"],
        "逆袭": ["逆袭人生", "打脸", "复仇逆袭"],
        "豪门总裁": ["总裁", "豪门", "霸道总裁", "闪婚"],
        "大女主": ["女强", "女王", "大女主逆袭"],
        "现言": ["现代言情", "都市言情", "甜宠"],
        "男神": ["男神恋爱", "校草", "总裁男神"],
        // 漫画·日常/其他
        "种田": ["种田经营", "田园", "农家", "乡村种田"],
        "美食": ["美食治愈", "厨神", "开店美食"],
        "都市日常": ["都市生活", "温馨日常", "日常"],
        "历史百科": ["历史", "古代历史", "百科"],
        "治愈/萌系": ["治愈", "萌系", "治愈系", "萌宠"],
        "搞笑轻松": ["搞笑", "沙雕", "喜剧", "轻松"],
        "正能量": ["励志", "成长", "奋斗"],
        "剧情": ["剧情向", "故事", "热门剧情"],
        "影视": ["影视漫改", "小说漫改", "漫改"],
        "推理": ["悬疑推理", "侦探", "破案", "悬疑"],
        "恐怖": ["灵异", "惊悚", "鬼怪", "悬疑灵异"],
        "真人漫": ["真人漫画", "漫剧", "真人"],
        // 小说弱标签
        "都市高武": ["高武世界", "灵气复苏", "异能", "武道"],
        "都市异能": ["异能", "都市高武", "灵气复苏", "高武世界"],
        "规则怪谈": ["怪谈", "惊悚游戏", "副本", "悬疑脑洞"],
        "悬疑脑洞": ["悬疑", "脑洞", "推理", "灵异"],
        "末日求生": ["末世", "废土", "求生", "丧尸"],
        "悬疑灵异": ["灵异", "悬疑", "捉鬼", "风水秘术"],
        "克苏鲁": ["诡秘", "神秘", "悬疑"],
        "副本": ["无限流", "惊悚游戏", "副本流"],
        "动漫衍生": ["综漫", "同人", "二次元"],
        "多女主": ["后宫", "爽文"],
        "游戏体育": ["电竞", "游戏", "体育竞技"],
        "东方玄幻": ["玄幻", "修仙", "东方仙侠"],
        "玄幻脑洞": ["玄幻", "脑洞", "系统", "修仙"],
        "轻小说": ["二次元", "综漫", "动漫衍生"],
        "东方仙侠": ["仙侠", "修仙", "玄幻仙侠"],
        "灵气复苏": ["都市高武", "异能", "高武世界", "觉醒"],
        "高武世界": ["都市高武", "高武", "武道", "异能"],
        "异世大陆": ["玄幻", "异世界", "穿越异世"],
        "西方奇幻": ["西幻", "魔法", "奇幻", "异世界"],
        "都市种田": ["种田", "都市生活", "田园"],
        "宝可梦": ["宠物小精灵", "神奇宝贝", "精灵宝可梦"],
        "赛博朋克": ["科幻", "未来", "机甲", "末世"],
        "历史脑洞": ["历史", "古代", "架空历史"],
        "国运": ["国运求生", "禁地", "国运游戏"],
        "修仙": ["仙侠", "玄幻修仙", "修真", "东方仙侠"],
        "惊悚游戏": ["副本", "无限流", "规则怪谈", "恐怖游戏"],
        "灵异": ["悬疑灵异", "捉鬼", "风水", "鬼怪"],
        "诸天万界": ["诸天", "万界", "穿越诸天"],
        "仙侠": ["修仙", "东方仙侠", "玄幻仙侠"],
        "盗墓": ["探险", "风水秘术", "墓"],
        "求生": ["荒野求生", "末日求生", "生存"],
        "山海经": ["异兽", "神话", "妖怪", "洪荒"],
        "火影": ["火影忍者同人", "忍者", "木叶"],
        "三国": ["三国争霸", "历史三国"],
        "黑化": ["反派黑化", "病娇", "复仇"],
        "双系统": ["系统", "系统流"],
        "宠物": ["萌宠", "御兽", "宠物进化"],
        "奥特同人": ["奥特曼同人", "奥特曼", "光之巨人"],
        "风水秘术": ["风水", "捉鬼", "灵异", "相术"],
        "卡牌": ["卡牌游戏", "抽卡", "卡牌进化"],
        "电竞": ["游戏竞技", "电竞选手", "网游"],
        "无敌": ["无敌流", "天下无敌", "开挂"],
        "二次元": ["动漫", "综漫", "轻小说"],
        "传统玄幻": ["玄幻", "东方玄幻", "修仙"],
        "捉鬼": ["灵异", "风水秘术", "鬼怪", "道士"],
        "升级流": ["升级", "系统升级", "成长"],
        // 短剧弱标签
        "都市爱情": ["都市言情", "甜宠", "豪门总裁", "闪婚", "先婚后爱"],
        "女性成长": ["大女主", "女强", "逆袭", "成长"],
        "家庭伦理": ["家长里短", "婆媳", "家庭", "婚姻生活"],
        "奇幻脑洞": ["奇幻", "脑洞", "玄幻脑洞"],
        "奇幻爱情": ["奇幻", "仙侠爱情", "古风爱情"],
        "都市玄幻": ["都市异能", "玄幻", "灵气复苏"],
        "古风爱情": ["古代爱情", "王爷王妃", "宫廷爱情"],
        "玄幻仙侠": ["仙侠", "玄幻", "修仙"],
        "青春": ["校园青春", "青春爱情", "校园"],
        "种田经营": ["种田", "经营", "开店", "田园"],
        "年代爱情": ["年代", "知青", "八零年代"],
        "无敌神医": ["神医", "医术", "下山神医"],
        "悬疑推理": ["推理", "悬疑", "刑侦破案", "侦探"],
        "志怪": ["灵异志怪", "妖怪", "聊斋"],
        "民国爱情": ["民国", "军阀", "少帅"],
        "悬疑情感": ["悬疑", "情感", "虐恋"],
        "婚姻生活": ["婚姻", "夫妻", "家庭伦理"],
        "乡村爱情": ["乡村", "农村爱情", "田园"],
        "仙侠爱情": ["仙侠", "古风爱情", "玄幻仙侠"],
        "刑侦破案": ["刑侦", "破案", "警察", "推理"],
        "抗战谍战": ["抗战", "谍战", "军旅"],
        "江湖武侠": ["武侠", "江湖", "侠客"],
        "民国传奇": ["民国", "传奇", "军阀"],
        "马甲": ["马甲文", "掉马", "大佬马甲"],
        "先婚后爱": ["闪婚", "契约婚姻", "豪门总裁"],
        "闪婚": ["闪婚总裁", "先婚后爱", "契约婚姻"],
        "暗恋成真": ["暗恋", "青梅竹马", "校园暗恋"],
        "穿书": ["穿书逆袭", "女配", "炮灰逆袭"],
        "破镜重圆": ["追妻", "虐恋", "重逢"],
        "追妻": ["追妻火葬场", "虐恋", "破镜重圆"],
        "传承觉醒": ["觉醒", "传承", "血脉觉醒"],
        "读心术": ["读心", "心声", "听心声"],
        "玄学": ["风水", "算命", "捉鬼", "灵异"],
        "灰姑娘": ["豪门", "逆袭", "替嫁"],
        "替嫁": ["替身", "替嫁新娘", "豪门"],
        "直播": ["直播带货", "主播", "网红"],
        "前世今生": ["重生", "前世", "轮回"],
        "现代": ["都市", "现代言情", "现代都市"],
        "乡村": ["农村", "田园", "乡村爱情", "种田"],
        "古代": ["古风", "古代言情", "宫廷"],
        "年代": ["八零", "九零", "知青", "年代文"],
        "架空": ["架空历史", "古代架空", "异世界"],
        "民国": ["民国爱情", "军阀", "少帅"],
        "宫廷": ["宫斗", "皇后", "公主", "王妃"],
        "异界": ["异世界", "穿越异界", "玄幻"],
        "大男主": ["男主逆袭", "战神", "赘婿逆袭"],
        "女强": ["大女主", "女王", "女强逆袭"],
        "医生": ["神医", "医术", "医院"],
        "神医": ["医术", "无敌神医", "下山"],
        "皇帝": ["帝王", "皇子", "朝堂"],
        "婆媳": ["家庭伦理", "家长里短", "婚姻"],
        "王妃": ["王爷", "公主", "替嫁王妃"],
        "天才": ["天才少年", "学霸", "神童"],
        "福宝": ["萌宝", "团宠", "锦鲤"],
        "太子": ["皇子", "皇帝", "宫廷"],
        "女帝": ["女王", "大女主", "皇帝"],
        "萌宠": ["宠物", "萌宝", "团宠"],
        "世子": ["王爷", "侯府", "皇子"],
    ]

    // MARK: 通用字段提取（web/app 字段名不一，统一归一）
    static func str(_ d: [String: Any], _ keys: [String]) -> String {
        for k in keys {
            if let v = d[k] as? String, !v.isEmpty { return v }
            if let v = d[k] as? NSNumber { return v.stringValue }
        }
        return ""
    }

    static func dicts(_ v: Any?) -> [[String: Any]] {
        v as? [[String: Any]] ?? []
    }

    /// 封面字段名全集（web/app/核心各路命名不一，逐个试）。
    /// 值可能是字符串，也可能是 {url/uri/src: …} 字典或
    /// 字符串数组，coverString 一并容忍。
    private static let coverKeys = [
        "thumbUri", "thumb_uri", "thumbUrl", "thumb_url",
        "cover", "coverUrl", "cover_url", "coverUri", "cover_uri",
        "book_cover", "bookCover", "cover_image", "coverImage",
        "vertical_cover", "verticalCover",
        "horizontal_cover", "horizontalCover",
        "pic_url", "picUrl", "img_url", "imgUrl",
        "poster", "poster_url", "image_url", "imageUrl",
        "series_cover", "seriesCover",
    ]

    private static func coverString(_ d: [String: Any]) -> String {
        for k in coverKeys {
            switch d[k] {
            case let s as String where !s.isEmpty:
                return s
            case let dict as [String: Any]:
                let s = str(dict, ["url", "uri", "src", "thumb_uri",
                                   "thumbUri"])
                if !s.isEmpty { return s }
            case let arr as [Any]:
                for item in arr {
                    if let s = item as? String, !s.isEmpty { return s }
                    if let dict = item as? [String: Any] {
                        let s = str(dict, ["url", "uri", "src"])
                        if !s.isEmpty { return s }
                    }
                }
            default:
                continue
            }
        }
        return ""
    }

    static func work(_ d: [String: Any], kind: WorkKind) -> Work? {
        // 部分接口把书信息嵌在 book_info/bookInfo/detail 里，
        // 顶层只有 id 或干脆全在嵌套层；顶层取不到时查嵌套。
        let nested: [[String: Any]] = ["book_info", "bookInfo", "detail"]
            .compactMap { d[$0] as? [String: Any] }
        // 按字段优先级逐个查（顶层→嵌套），避免顶层泛用
        // id/name 抢在嵌套层真正的 book_id/bookName 前面
        func field(_ keys: [String]) -> String {
            for k in keys {
                let top = str(d, [k])
                if !top.isEmpty { return top }
                for n in nested {
                    let v = str(n, [k])
                    if !v.isEmpty { return v }
                }
            }
            return ""
        }
        let id = kind == .drama
            ? field(["series_id", "seriesId", "bookId", "book_id", "id"])
            : field(["bookId", "book_id", "series_id", "seriesId", "id"])
        let title = PUA.decode(field(["bookName", "book_name", "title",
                                      "name", "series_name",
                                      "series_title"]))
        guard !id.isEmpty, !title.isEmpty else { return nil }
        var w = Work(id: id, kind: kind, title: title)
        w.author = PUA.decode(field(["author", "authorName",
                                     "author_name"]))
        var cover = coverString(d)
        if cover.isEmpty {
            for n in nested {
                cover = coverString(n)
                if !cover.isEmpty { break }
            }
        }
        w.cover = normalizeCover(cover)
        w.intro = PUA.decode(field(["abstract", "intro", "description",
                                    "desc", "series_intro"]))
        w.category = PUA.decode(str(d, ["category", "category_name"]))
        if w.category.isEmpty {
            // 标签可能是数组（tags/category_list），拼成逗号串
            for k in ["tags", "tag_list", "category_list", "labels"] {
                if let arr = d[k] as? [String], !arr.isEmpty {
                    w.category = PUA.decode(arr.joined(separator: ","))
                    break
                }
                if let arr = d[k] as? [[String: Any]], !arr.isEmpty {
                    let names = arr.map {
                        str($0, ["name", "tag_name", "label"])
                    }.filter { !$0.isEmpty }
                    if !names.isEmpty {
                        w.category = PUA.decode(
                            names.joined(separator: ","))
                        break
                    }
                }
            }
        }
        // 完结状态 / 热度（短剧详情状态行、热度行靠这两个字段，
        // 之前 work() 从不赋值，状态永远「连载中」、热度永不显示）
        let statusText = str(d, ["status", "creation_status_text",
                                 "series_status", "update_status"])
        if statusText.contains("完结") || statusText.contains("完本") {
            w.finished = true
        }
        if let n = d["creationStatus"] as? NSNumber, n.intValue == 0 {
            w.finished = true
        }
        if let b = d["is_finished"] as? Bool, b { w.finished = true }
        if let b = d["finished"] as? Bool, b { w.finished = true }
        w.extra = str(d, ["heat", "hot_value", "play_count_text",
                          "view_count_text", "popularity"])
        let score = str(d, ["score", "rating", "book_score"])
        if !score.isEmpty, score != "0" { w.score = score }
        w.lastChapter = PUA.decode(str(d, ["lastChapterTitle", "last_chapter_title"]))
        if let n = d["wordNumber"] as? NSNumber { w.wordCount = n.intValue }
        if let n = d["chapter_number"] as? NSNumber { w.chapterCount = n.intValue }
        if let n = d["episode_count"] as? NSNumber { w.chapterCount = n.intValue }
        if let n = d["episode_cnt"] as? NSNumber { w.chapterCount = n.intValue }
        // 核心短剧条目 episodes 是集数（数字）；个别形状可能是数组，不误读
        if let n = d["episodes"] as? NSNumber { w.chapterCount = n.intValue }
        return w
    }

    /// 数字字段容错读取（NSNumber / 数字字符串）
    static func intValue(_ v: Any?) -> Int? {
        if let n = v as? NSNumber { return n.intValue }
        if let s = v as? String { return Int(s) }
        return nil
    }

    static func works(_ list: [[String: Any]], kind: WorkKind) -> [Work] {
        var indexById: [String: Int] = [:]
        var out: [Work] = []
        for d in list {
            guard var w = work(d, kind: kind) else { continue }
            if let i = indexById[w.id] {
                // 重复条目补齐已有条目的封面/author/intro
                fillMissing(&out[i], from: w)
            } else {
                if !w.cover.isEmpty {
                    w.cover = normalizeCover(w.cover)
                }
                indexById[w.id] = out.count
                out.append(w)
            }
        }
        return out
    }

    /// SSR 页面 __INITIAL_STATE__ 结构化提取
    static func initialState(_ url: String) async throws -> [String: Any] {
        let d = try await get(url)
        guard let html = String(data: d, encoding: .utf8),
              let marker = html.range(of: "__INITIAL_STATE__"),
              let brace = html[marker.upperBound...].firstIndex(of: "{") else { throw Err.parse }
        var depth = 0, inStr = false, esc = false
        var idx = brace
        while idx < html.endIndex {
            let c = html[idx]
            if inStr {
                if esc { esc = false }
                else if c == "\\" { esc = true }
                else if c == "\"" { inStr = false }
            } else {
                if c == "\"" { inStr = true }
                else if c == "{" { depth += 1 }
                else if c == "}" {
                    depth -= 1
                    if depth == 0 {
                        let jsonStr = String(html[brace...idx])
                        guard let jd = jsonStr.data(using: .utf8),
                              let o = try? JSONSerialization.jsonObject(with: jd),
                              let dict = o as? [String: Any] else { throw Err.parse }
                        return dict
                    }
                }
            }
            idx = html.index(after: idx)
        }
        throw Err.parse
    }

    // MARK: 小说书城
    struct HomeLists {
        var editor: [Work] = []
        var week: [Work] = []
        var boy: [Work] = []
        var girl: [Work] = []
        var update: [Work] = []
    }

    static func homeLists() async throws -> HomeLists {
        let s = try await initialState(web + "/")
        let home = s["home"] as? [String: Any] ?? [:]
        func list(_ k: String) -> [Work] {
            works(home[k] as? [[String: Any]] ?? [], kind: .novel)
        }
        let lists = HomeLists(editor: list("editorList"), week: list("weekList"),
                              boy: list("boyList"), girl: list("girlList"),
                              update: list("updateList"))
        if lists.editor.isEmpty, lists.week.isEmpty, lists.boy.isEmpty,
           lists.girl.isEmpty, lists.update.isEmpty { throw Err.emptyResult }
        return lists
    }

    /// 推荐榜 type 实测（2026-12-21 curl 四组全通，type>=4 报「榜单类型错误」）：
    /// 0=编辑推荐（与首页 SSR editorList 逐本同序，9 本男女混排）、
    /// 1=本周热门（与 weekList 逐本同序，8 本混排）、
    /// 2=男频推荐（6 本纯男频）、3=女频推荐（6 本女频）。
    /// 书城男/女频传 2/3 是对的。两页并行拉，结果缓存 1 小时。
    static func rankRecommend(type: Int) async throws -> [Work] {
        let cacheKey = "rankRec|\(type)"
        let cached = WorksCache.shared.get(cacheKey, baseTTL: 3600)
        if let cached, cached.fresh { return cached.works }
        let merger = WorksMerger()
        let jobs: [@Sendable () async -> Bool] = [0, 50].map { offset in
            {
                guard let d = try? await json(
                    "\(web)/api/rank/recommend/list?type=\(type)&limit=50&offset=\(offset)")
                else { return false }
                let data = d["data"] as? [String: Any] ?? [:]
                merger.add(works(data["list"] as? [[String: Any]] ?? [],
                                 kind: .novel))
                return true
            }
        }
        _ = await runWave(jobs, merger: merger, target: 200)
        let out = merger.snapshot
        if out.isEmpty {
            if let cached { return cached.works }
            throw Err.emptyResult
        }
        WorksCache.shared.set(cacheKey, out)
        return out
    }

    /// 热门 Top30（猜你喜欢/热搜兜底/弱分类补齐数据），缓存 1 小时
    static func top30() async throws -> [Work] {
        let cacheKey = "top30"
        let cached = WorksCache.shared.get(cacheKey, baseTTL: 3600)
        if let cached, cached.fresh { return cached.works }
        do {
            let d = try await json("\(web)/api/author/misc/top_book_list/v1/?limit=100&offset=0")
            let list = works(d["book_list"] as? [[String: Any]] ?? [], kind: .novel)
            if list.isEmpty { throw Err.emptyResult }
            WorksCache.shared.set(cacheKey, list)
            return list
        } catch {
            if let cached { return cached.works }
            throw error
        }
    }

    struct Category: Identifiable, Hashable {
        var id: String
        var name: String
        var male: Bool
    }

    // 分类表/筛选选项/热搜的内存缓存（结构非 Codable 或量小，
    // 不进磁盘缓存；分类表旧版每个小说标签都重拉一遍）
    private static let metaCacheLock = NSLock()
    private static var categoriesCache: (at: Date, list: [Category])?
    private static var dramaFilterCache: [String: (at: Date, filter: DramaFilter)] = [:]
    private static var hotCache: (at: Date, list: [(word: String, heat: String)])?

    static func categories() async throws -> [Category] {
        metaCacheLock.lock()
        if let c = categoriesCache,
           Date().timeIntervalSince(c.at) < 6 * 3600 {
            metaCacheLock.unlock()
            return c.list
        }
        metaCacheLock.unlock()
        let d = try await json("\(web)/api/config/list?config_key=serial_rank_category_list_common")
        let data = d["data"] as? [String: Any] ?? [:]
        let list = data["list"] as? [[String: Any]] ?? []
        let cats = list.compactMap { c -> Category? in
            let id = str(c, ["id"]), name = str(c, ["name"])
            guard !id.isEmpty, !name.isEmpty else { return nil }
            let groups = c["group"] as? [String] ?? []
            return Category(id: id, name: name, male: groups.contains("male"))
        }
        if cats.isEmpty { throw Err.emptyResult }
        metaCacheLock.lock()
        categoriesCache = (Date(), cats)
        metaCacheLock.unlock()
        return cats
    }

    /// 分类榜 SSR：/rank/{gender}_{rankType}_{categoryId}
    /// 分类书单：rank/category/list 全参数才通（缺 gender/rankMold 返回空），
    /// 标题作者简介为 dc027 字体 PUA 混淆，normalize 里已解码。
    static func categoryBooks(_ cat: Category, rankMold: Int = 2,
                              limit: Int = 100,
                              offset: Int = 0) async throws -> [Work] {
        let gender = cat.male ? 1 : 0
        let url = web + "/api/rank/category/list?app_id=2503&rank_list_type=3"
            + "&offset=\(offset)&limit=\(limit)&category_id=\(cat.id)"
            + "&rank_version=&gender=\(gender)&rankMold=\(rankMold)"
        let data = try await json(url)
        let list = works(dicts((data["data"] as? [String: Any])?["book_list"]),
                         kind: .novel)
        if list.isEmpty { throw Err.emptyResult }
        return list
    }

    /// 新书榜：分类榜 rankMold=1（取该性别第一个分类）
    static func newBookRank(male: Bool) async throws -> [Work] {
        let cats = try await categories().filter { $0.male == male }
        guard let first = cats.first else { throw Err.emptyResult }
        return try await categoryBooks(first, rankMold: 1)
    }

    /// 完结榜：web 无独立接口，用书库 creation_status=0 拼；
    /// 书库标题是另一套未知 PUA 映射，逐本调 book/info 补明文（前 20 本）。
    static func finishedBooks(male: Bool) async throws -> [Work] {
        let url = web + "/api/author/library/book_list/v0/?page_count=20"
            + "&page_index=0&gender=\(male ? 1 : 0)&category_id=-1"
            + "&creation_status=0&word_count=-1&book_type=-1&sort=0"
        let data = try await json(url)
        let list = dicts((data["data"] as? [String: Any])?["book_list"]
                         ?? data["book_list"])
        var out: [Work] = []
        for raw in list.prefix(20) {
            let id = str(raw, ["book_id", "bookId"])
            if id.isEmpty { continue }
            if let detail = try? await novelDetail(id) {
                out.append(detail)
            }
        }
        if out.isEmpty { throw Err.emptyResult }
        return out
    }

    /// 经典：出版书单（明文）。实测字段 data.publication_list，
    /// 书名 book_name、封面 thumb_url（work() 已覆盖）；旧键只作兜底。
    static func publicationBooks() async throws -> [Work] {
        var out: [Work] = []
        var seen = Set<String>()
        for page in 0...2 {
            guard let data = try? await json(
                web + "/api/node/publication/list?page_count=50&page_index=\(page)")
            else { break }
            let inner = data["data"] as? [String: Any]
            let fresh = works(dicts(inner?["publication_list"]
                                    ?? data["publication_list"]
                                    ?? inner?["book_list"]
                                    ?? data["book_list"]
                                    ?? inner?["list"]),
                              kind: .novel)
                .filter { seen.insert($0.id).inserted }
            if fresh.isEmpty { break }
            out.append(contentsOf: fresh)
        }
        if out.isEmpty { throw Err.emptyResult }
        return out
    }

    // MARK: 搜索（签名核心优先，轻量/web 回退）
    /// 签名搜索：核心 fanqie.request 直通 search/tab。
    /// tab_type=1 是小说 tab，book_data 为数组，genre 0=小说 1=漫画，
    /// 按 genre 过滤后小说/漫画共用；tab_type=11 是短剧综合，
    /// 行内含 book_id/series 数据，递归收集。
    /// 分页逐页 onBatch 推送（核心串行队列，页与页之间没有
    /// 并行可言，渐进显示是主要提速）；量够 stopAt 或已有
    /// 精确书名且 >=40 条就停，不占队列拖慢后续请求；
    /// 某页无新增且不是第一页就停，避免接口忽略 offset 时空转。
    static func signedSearch(_ keyword: String, genre: Int,
                             pages: Int = 5,
                             startPage: Int = 0,
                             stopAt: Int = 120,
                             onBatch: (@Sendable ([Work]) -> Void)? = nil)
        async throws -> [Work] {
        let kind: WorkKind = genre == 1 ? .manga : .novel
        var found: [Work] = []
        var seen = Set<String>()
        for page in startPage..<(startPage + max(1, pages)) {
            if Task.isCancelled { break }
            let data: [String: Any]
            do {
                data = try await FanqieCore.shared.fanqieRequest(
                    path: "/reading/bookapi/search/tab/v1/",
                    query: ["version_code": "73532",
                            "version_name": "7.3.5.32",
                            "query": keyword, "count": "20",
                            "tab_type": "1",
                            "offset": String(page * 20),
                            "search_source": "0",
                            "user_is_login": "0"])
            } catch {
                if page == startPage { throw error }
                break
            }
            var pageFound: [Work] = []
            collectBookData(data, kind: kind, genre: genre,
                            into: &pageFound)
            let fresh = pageFound.filter { seen.insert($0.id).inserted }
            if fresh.isEmpty, page > startPage { break }
            found.append(contentsOf: fresh)
            if !fresh.isEmpty { onBatch?(fresh) }
            if found.count >= stopAt { break }
            if found.count >= 40,
               found.contains(where: { $0.title == keyword }) { break }
        }
        return found.sorted { a, b in
            rank(a.title, keyword) < rank(b.title, keyword)
        }
    }

    /// novel.snssdk 轻量搜索（回退/补量路）：genre 0=小说 1=漫画
    /// （4=听书版，过滤）。第一页先出（空页直接返回，不空转），
    /// 其余页并行拉、完成即 onBatch 推送，合并去重精确书名排前。
    static func snssdkSearch(_ keyword: String, genre: Int,
                             startOffset: Int = 0,
                             onBatch: (@Sendable ([Work]) -> Void)? = nil)
        async throws -> [Work] {
        let kind: WorkKind = genre == 1 ? .manga : .novel
        let pageWorks: @Sendable (Int) async -> (ok: Bool, list: [Work], raw: Int) = { offset in
            let url = "https://novel.snssdk.com/api/novel/channel/homepage/search/search/v1/?aid=1967&q=\(enc(keyword))&offset=\(offset)"
            guard let d = try? await json(url) else {
                return (false, [], 0)
            }
            let list = ((d["data"] as? [String: Any])?["ret_data"]
                        as? [[String: Any]]) ?? []
            let filtered = works(list.filter { item in
                intValue(item["genre"]) == genre
            }, kind: kind)
            return (true, filtered, list.count)
        }
        var seen = Set<String>()
        var all: [Work] = []
        func absorb(_ list: [Work]) {
            let fresh = list.filter { seen.insert($0.id).inserted }
            if !fresh.isEmpty {
                all.append(contentsOf: fresh)
                onBatch?(fresh)
            }
        }
        let first = await pageWorks(startOffset)
        var anyOK = first.ok
        absorb(first.list)
        // 第一页满页才有后续；第一页挂了也并行试其余页
        if first.raw >= 10 || !first.ok {
            let offsets = Array(stride(from: startOffset + 10,
                                       through: startOffset + 90,
                                       by: 10))
            await withTaskGroup(
                of: (ok: Bool, list: [Work], raw: Int).self
            ) { group in
                for offset in offsets {
                    group.addTask { await pageWorks(offset) }
                }
                for await r in group {
                    if r.ok { anyOK = true }
                    absorb(r.list)
                }
            }
        }
        if !anyOK { throw Err.searchBlocked }
        return all.sorted { a, b in
            rank(a.title, keyword) < rank(b.title, keyword)
        }
    }

    private static func rank(_ title: String, _ keyword: String) -> Int {
        if title == keyword { return 0 }
        if title.hasPrefix(keyword) { return 1 }
        if title.contains(keyword) { return 2 }
        return 3
    }

    /// 小说搜索：签名（核心串行）与轻量（网络）并行，谁先回
    /// 谁先显示、后台合并补量；两路都空才走 web 三页并行回退。
    /// 结果缓存 10 分钟（弱结果 5 分钟），过期先显旧再刷新。
    static func searchNovel(_ keyword: String, authorMode: Bool,
                            forceRefresh: Bool = false,
                            onProgress: (@Sendable ([Work]) -> Void)? = nil)
        async throws -> [Work] {
        let cacheKey = "search|novel|\(authorMode)|\(keyword)"
        let merger = WorksMerger(rankKeyword: keyword) { list in
            onProgress?(filterAuthor(list, keyword, authorMode))
        }
        var seedIds = Set<String>()
        if !forceRefresh,
           let cached = WorksCache.shared.get(cacheKey, baseTTL: 600) {
            if cached.fresh { return cached.works }
            seedIds = Set(cached.works.map(\.id))
            merger.add(cached.works)
        }
        let jobs: [@Sendable () async -> Bool] = [
            {
                do {
                    _ = try await signedSearch(
                        keyword, genre: 0, pages: 8,
                        onBatch: { _ = merger.add($0) })
                    return true
                } catch { return false }
            },
            {
                do {
                    _ = try await snssdkSearch(
                        keyword, genre: 0,
                        onBatch: { _ = merger.add($0) })
                    return true
                } catch { return false }
            },
        ]
        var oks = await runWave(jobs, merger: merger, target: 140)
        var result = filterAuthor(merger.snapshot, keyword, authorMode)
        if result.isEmpty, !Task.isCancelled {
            // web 搜索回退（三页并行；成功含 0 结果即算搜过，
            // 不把「没搜到」报成风控）
            let webJobs: [@Sendable () async -> Bool] = [0, 30, 60].map { offset in
                {
                    guard let d = try? await json(
                        "\(web)/api/author/search/search_book/v1?query_word=\(enc(keyword))&limit=30&offset=\(offset)"),
                          let data = d["data"] as? [String: Any],
                          let list = data["search_book_data_list"]
                              as? [[String: Any]] else { return false }
                    merger.add(works(list, kind: .novel))
                    return true
                }
            }
            oks += await runWave(webJobs, merger: merger, target: 140)
            result = filterAuthor(merger.snapshot, keyword, authorMode)
            if result.isEmpty {
                if oks.contains(true) { return [] }
                throw Err.searchBlocked
            }
        }
        // 无新条目不续命过期种子（同 tagWorks）；强制刷新
        // 真拉到的结果强制覆盖旧缓存
        if !Task.isCancelled, oks.contains(true),
           result.contains(where: { !seedIds.contains($0.id) }) {
            WorksCache.shared.set(cacheKey, result,
                                  force: forceRefresh)
        }
        return result
    }

    /// 漫画搜索：签名 genre=1 与轻量 genre=1 并行合并去重
    /// （旧版串行且签名非空就可能只剩 1 条），渐进显示。
    static func searchManga(_ keyword: String,
                            forceRefresh: Bool = false,
                            onProgress: (@Sendable ([Work]) -> Void)? = nil)
        async throws -> [Work] {
        let cacheKey = "search|manga|\(keyword)"
        let merger = WorksMerger(rankKeyword: keyword,
                                 onProgress: onProgress)
        var seedIds = Set<String>()
        if !forceRefresh,
           let cached = WorksCache.shared.get(cacheKey, baseTTL: 600) {
            if cached.fresh { return cached.works }
            seedIds = Set(cached.works.map(\.id))
            merger.add(cached.works)
        }
        let lastError = ErrorBox()
        let jobs: [@Sendable () async -> Bool] = [
            {
                do {
                    _ = try await signedSearch(
                        keyword, genre: 1, pages: 8,
                        onBatch: { _ = merger.add($0) })
                    return true
                } catch { lastError.set(error); return false }
            },
            {
                do {
                    _ = try await snssdkSearch(
                        keyword, genre: 1,
                        onBatch: { _ = merger.add($0) })
                    return true
                } catch { lastError.set(error); return false }
            },
        ]
        let oks = await runWave(jobs, merger: merger, target: 140)
        let result = merger.snapshot
        if result.isEmpty, !oks.contains(true),
           let error = lastError.error {
            throw error
        }
        if !Task.isCancelled, oks.contains(true),
           result.contains(where: { !seedIds.contains($0.id) }) {
            WorksCache.shared.set(cacheKey, result,
                                  force: forceRefresh)
        }
        return result
    }

    /// 分类标签聚合（书城内容补量）：分波并行 + 渐进显示 +
    /// 结果缓存（page0 1 小时、弱结果 5 分钟、过期先显旧）。
    /// 第一波主词多路并行先出第一批；不够 48 条按近义词分批
    /// 补量（签名路每批只提交 2 个词，不塞满串行队列）；
    /// 仍 <20 条自动扩词到底，并以 bookmall/榜单相关条目
    /// （实在不够时热门条目垫底，相关在前）补齐到约 40 条。
    /// page>0 为加载更多的下一批（更深分页，不做热门垫底）。
    static func tagWorks(kind: WorkKind, group: String,
                         tag: String, page: Int = 0,
                         forceRefresh: Bool = false,
                         onProgress: (@Sendable ([Work]) -> Void)? = nil)
        async throws -> [Work] {
        let query = tag == "全部" ? group : tag
        let cacheKey = "tag|\(kind.rawValue)|\(group)|\(tag)|\(page)"
        let merger = WorksMerger(onProgress: onProgress)
        // 过期缓存只作渐进显示的种子；记下种子 id，聚合完
        // 若一条新条目都没有（源全挂/只回种子本身），不写
        // 缓存续命——否则过期条目每轮被种子自己刷新时间戳，
        // 永远钉死换不出新内容，下次进来继续后台真拉。
        var seedIds = Set<String>()
        if !forceRefresh,
           let cached = WorksCache.shared.get(
               cacheKey, baseTTL: page == 0 ? 3600 : 1800) {
            if cached.fresh { return cached.works }
            seedIds = Set(cached.works.map(\.id))
            merger.add(cached.works)
        }
        let keywords = expandKeywords(kind: kind, group: group,
                                      query: query)
        let padded: Bool
        switch kind {
        case .novel:
            padded = await fillNovelTag(merger: merger,
                                        keywords: keywords,
                                        query: query, page: page)
        case .manga:
            padded = await fillMangaTag(merger: merger,
                                        keywords: keywords,
                                        query: query, page: page)
        case .drama:
            padded = await fillDramaTag(merger: merger,
                                        keywords: keywords,
                                        query: query, page: page)
        }
        if Task.isCancelled { return merger.snapshot }
        let result = Array(merger.snapshot.prefix(150))
        if result.isEmpty { throw Err.emptyResult }
        if result.contains(where: { !seedIds.contains($0.id) }) {
            WorksCache.shared.set(cacheKey, result, weak: padded,
                                  force: forceRefresh)
        }
        return result
    }

    /// 近义词分批补量：每批 2 个词并行（签名串行队列友好），
    /// 累计达到 stopAt 或词用完/取消即停。返回下一个词下标。
    private static func keywordWaves(
        merger: WorksMerger, keywords: [String], from start: Int,
        stopAt: Int, limit: Int,
        makeJobs: @escaping @Sendable (String) -> [@Sendable () async -> Bool]
    ) async -> Int {
        var idx = start
        while merger.count < stopAt, idx < min(keywords.count, limit),
              !Task.isCancelled {
            let chunk = Array(keywords[idx..<min(idx + 2, keywords.count)])
            idx += chunk.count
            _ = await runWave(chunk.flatMap(makeJobs),
                              merger: merger, target: 100)
        }
        return idx
    }

    /// 返回是否动用了热门垫底补齐（弱结果，缓存 TTL 缩短）
    private static func fillNovelTag(merger: WorksMerger,
                                     keywords: [String],
                                     query: String,
                                     page: Int) async -> Bool {
        // 第一波：分类榜（网络）+ 签名主词（核心）+ 轻量主词
        // （网络）并行，先回的先显示
        let rankJob: @Sendable () async -> Bool = {
            guard let cats = try? await categories() else {
                return false
            }
            let exact = cats.filter { $0.name == query }
            let fuzzy = exact.isEmpty ? cats.filter {
                $0.name.contains(query) || query.contains($0.name)
            } : []
            let picked = Array((exact + fuzzy)
                .sorted { $0.male && !$1.male }.prefix(3))
            var jobs: [@Sendable () async -> Bool] = []
            for cat in picked {
                for mold in [2, 1] {
                    jobs.append {
                        guard let list = try? await categoryBooks(
                            cat, rankMold: mold, limit: 60,
                            offset: page * 60) else { return false }
                        merger.add(list)
                        return true
                    }
                }
            }
            _ = await runWave(jobs, merger: merger, target: 100)
            return true
        }
        _ = await runWave([
            rankJob,
            {
                _ = try? await signedSearch(
                    keywords[0], genre: 0, pages: 2,
                    startPage: page * 2, stopAt: 40,
                    onBatch: { _ = merger.add($0) })
                return true
            },
            {
                _ = try? await snssdkSearch(
                    keywords[0], genre: 0, startOffset: page * 100,
                    onBatch: { _ = merger.add($0) })
                return true
            },
        ], merger: merger, target: 100)
        // 近义词补量（签名每词 2 页 + 每批首词轻量）
        var idx = await keywordWaves(
            merger: merger, keywords: keywords, from: 1,
            stopAt: 48, limit: 7) { kw in
            [
                {
                    _ = try? await signedSearch(
                        kw, genre: 0, pages: 2, startPage: page * 2,
                        stopAt: 30, onBatch: { _ = merger.add($0) })
                    return true
                },
                {
                    _ = try? await snssdkSearch(
                        kw, genre: 0, startOffset: page * 100,
                        onBatch: { _ = merger.add($0) })
                    return true
                },
            ]
        }
        // 弱分类扩词到底
        if merger.count < 20 {
            idx = await keywordWaves(
                merger: merger, keywords: keywords, from: idx,
                stopAt: 40, limit: keywords.count) { kw in
                [
                    {
                        _ = try? await signedSearch(
                            kw, genre: 0, pages: 2,
                            startPage: page * 2, stopAt: 30,
                            onBatch: { _ = merger.add($0) })
                        return true
                    },
                    {
                        _ = try? await snssdkSearch(
                            kw, genre: 0, startOffset: page * 100,
                            onBatch: { _ = merger.add($0) })
                        return true
                    },
                ]
            }
        }
        // 仍 <20：热门榜相关条目补齐，实在不够热门垫底到约 40
        var padded = false
        if merger.count < 20, page == 0, !Task.isCancelled {
            padded = true
            let pool = WorksMerger(cap: 300)
            _ = await runWave([
                {
                    if let list = try? await top30() {
                        pool.add(list); return true
                    }
                    return false
                },
                {
                    if let list = try? await rankRecommend(type: 2) {
                        pool.add(list); return true
                    }
                    return false
                },
                {
                    if let list = try? await rankRecommend(type: 3) {
                        pool.add(list); return true
                    }
                    return false
                },
            ], merger: pool, target: 300)
            let words = Array(keywords.prefix(8))
            merger.add(pool.snapshot.filter { matches($0, words) })
            if merger.count < 20 {
                merger.add(Array(pool.snapshot.prefix(40)))
            }
        }
        return padded
    }

    private static func fillMangaTag(merger: WorksMerger,
                                     keywords: [String],
                                     query: String,
                                     page: Int) async -> Bool {
        // 第一波：签名主词（核心，弱标签多拉一页）+ 轻量主词
        // （网络）+ bookmall 相关过滤（缓存命中时零请求）并行
        let bookmallJob: @Sendable () async -> Bool = {
            guard let list = try? await bookmallWorks(
                tabType: 9, kind: .manga, genre: nil)
            else { return false }
            merger.add(list.filter {
                matches($0, Array(keywords.prefix(8)))
            })
            return true
        }
        _ = await runWave([
            bookmallJob,
            {
                _ = try? await signedSearch(
                    keywords[0], genre: 1, pages: 3,
                    startPage: page * 3, stopAt: 40,
                    onBatch: { _ = merger.add($0) })
                return true
            },
            {
                _ = try? await snssdkSearch(
                    keywords[0], genre: 1, startOffset: page * 100,
                    onBatch: { _ = merger.add($0) })
                return true
            },
        ], merger: merger, target: 100)
        // 近义词补量：每词签名 2 页 + 轻量（漫画尤其靠这个，
        // 如「异能」单词只有 2-3 条，近义词逐个拉齐）
        var idx = await keywordWaves(
            merger: merger, keywords: keywords, from: 1,
            stopAt: 48, limit: 9) { kw in
            [
                {
                    _ = try? await signedSearch(
                        kw, genre: 1, pages: 2, startPage: page * 2,
                        stopAt: 30, onBatch: { _ = merger.add($0) })
                    return true
                },
                {
                    _ = try? await snssdkSearch(
                        kw, genre: 1, startOffset: page * 100,
                        onBatch: { _ = merger.add($0) })
                    return true
                },
            ]
        }
        // 弱分类扩词到底 + 主词更深分页
        if merger.count < 20 {
            idx = await keywordWaves(
                merger: merger, keywords: keywords, from: idx,
                stopAt: 40, limit: keywords.count) { kw in
                [
                    {
                        _ = try? await signedSearch(
                            kw, genre: 1, pages: 2,
                            startPage: page * 2, stopAt: 30,
                            onBatch: { _ = merger.add($0) })
                        return true
                    },
                    {
                        _ = try? await snssdkSearch(
                            kw, genre: 1, startOffset: page * 100,
                            onBatch: { _ = merger.add($0) })
                        return true
                    },
                ]
            }
            if merger.count < 20, !Task.isCancelled {
                _ = await runWave([
                    {
                        _ = try? await signedSearch(
                            query, genre: 1, pages: 3,
                            startPage: page * 3 + 3, stopAt: 40,
                            onBatch: { _ = merger.add($0) })
                        return true
                    },
                    {
                        _ = try? await snssdkSearch(
                            query, genre: 1,
                            startOffset: page * 100 + 100,
                            onBatch: { _ = merger.add($0) })
                        return true
                    },
                ], merger: merger, target: 100)
            }
        }
        // 仍 <20：bookmall 全量垫底补齐到约 40（相关条目已在前）
        var padded = false
        if merger.count < 20, page == 0, !Task.isCancelled,
           let list = try? await bookmallWorks(
               tabType: 9, kind: .manga, genre: nil) {
            padded = true
            merger.add(Array(list.prefix(40)))
        }
        return padded
    }

    private static func fillDramaTag(merger: WorksMerger,
                                     keywords: [String],
                                     query: String,
                                     page: Int) async -> Bool {
        // 第一波：筛选真接口（选项精确/近义/模糊匹配标签，
        // 旧版只认精确同名，弱分类直接落空）与主词轻量搜索并行
        let filterJob: @Sendable () async -> Bool = {
            guard let filter = try? await dramaFilterOptions(type: "")
            else { return false }
            var matched: [(group: String, id: String)] = []
            for word in keywords.prefix(6) {
                for g in filter.groups {
                    if let opt = g.items.first(where: {
                        $0.label == word
                    }), !matched.contains(where: { $0.id == opt.id }) {
                        matched.append((g.name, opt.id))
                    }
                }
                if matched.count >= 3 { break }
            }
            if matched.isEmpty {
                for g in filter.groups {
                    for opt in g.items
                    where opt.label.contains(query)
                        || query.contains(opt.label) {
                        if !matched.contains(where: {
                            $0.id == opt.id
                        }) {
                            matched.append((g.name, opt.id))
                        }
                        if matched.count >= 3 { break }
                    }
                    if matched.count >= 3 { break }
                }
            }
            let jobs: [@Sendable () async -> Bool] = matched.map { pair in
                {
                    _ = try? await dramaFilterList(
                        type: "", selected: [pair.group: pair.id],
                        startOffset: page * 40,
                        onBatch: { _ = merger.add($0) })
                    return true
                }
            }
            _ = await runWave(jobs, merger: merger, target: 100)
            return true
        }
        _ = await runWave([
            filterJob,
            {
                _ = try? await searchDrama(
                    keywords[0], startPage: page * 2 + 1, light: true,
                    onBatch: { _ = merger.add($0) })
                return true
            },
        ], merger: merger, target: 100)
        // 近义词轻量搜索补量（每词核心 2 页，不再每词 12 次调用）
        var idx = await keywordWaves(
            merger: merger, keywords: keywords, from: 1,
            stopAt: 48, limit: 7) { kw in
            [
                {
                    _ = try? await searchDrama(
                        kw, startPage: page * 2 + 1, light: true,
                        onBatch: { _ = merger.add($0) })
                    return true
                },
            ]
        }
        // 弱分类扩词到底
        if merger.count < 20 {
            idx = await keywordWaves(
                merger: merger, keywords: keywords, from: idx,
                stopAt: 40, limit: keywords.count) { kw in
                [
                    {
                        _ = try? await searchDrama(
                            kw, startPage: page * 2 + 1, light: true,
                            onBatch: { _ = merger.add($0) })
                        return true
                    },
                ]
            }
        }
        // 仍 <20：排行榜相关条目补齐，实在不够热门垫底到约 40
        var padded = false
        if merger.count < 20, page == 0, !Task.isCancelled,
           let list = try? await dramaRank() {
            padded = true
            merger.add(list.filter {
                matches($0, Array(keywords.prefix(8)))
            })
            if merger.count < 20 {
                merger.add(Array(list.prefix(40)))
            }
        }
        return padded
    }

    private static func filterAuthor(_ list: [Work], _ keyword: String, _ authorMode: Bool) -> [Work] {
        guard authorMode else { return list }
        // 搜作者无匹配返回空，不兜底成搜书结果
        return list.filter { $0.author.contains(keyword) }
    }

    // MARK: 漫画 / 短剧发现（签名 bookmall + 核心短剧动作）
    /// bookmall 发现：签名 bookmall/tab，tab_type=9 漫画 / 8 短剧，
    /// data.tab_item 里对应 tab_type 项的 cell_data 递归收集 book_data。
    /// fanqie.request 返回 data 本体，但也容忍多包一层 data。
    /// 结果缓存 30 分钟（各漫画标签共用一份，不再逐标签拉核心）；
    /// 拉取失败有旧缓存就返回旧的。
    static func bookmallWorks(tabType: Int, kind: WorkKind,
                              genre: Int?) async throws -> [Work] {
        let cacheKey = "bookmall|\(tabType)|\(kind.rawValue)|"
            + (genre.map(String.init) ?? "all")
        let cached = WorksCache.shared.get(cacheKey, baseTTL: 1800)
        if let cached, cached.fresh { return cached.works }
        do {
            let data = try await FanqieCore.shared.fanqieRequest(
                path: "/reading/bookapi/bookmall/tab/v1/",
                query: ["version_code": "73532", "version_name": "7.3.5.32",
                        "tab_type": String(tabType), "user_is_login": "0"])
            let root = (data["data"] as? [String: Any]) ?? data
            var found: [Work] = []
            if let tabs = root["tab_item"] as? [[String: Any]], !tabs.isEmpty {
                for tab in tabs where intValue(tab["tab_type"]) == tabType {
                    collectBookData(tab, kind: kind, genre: genre, into: &found)
                }
            } else {
                collectBookData(root, kind: kind, genre: genre, into: &found)
            }
            var seen = Set<String>()
            let list = found.filter { seen.insert($0.id).inserted }
            if list.isEmpty { throw Err.emptyResult }
            WorksCache.shared.set(cacheKey, list)
            return list
        } catch {
            if let cached { return cached.works }
            throw error
        }
    }

    /// 漫画/短剧热门推荐：漫画走 bookmall tab 9（缓存）+ 热门词
    /// 分批补量，短剧走核心 home 热门推荐（见 dramaDiscovery）。
    static func mediaDiscovery(kind: WorkKind) async throws -> [Work] {
        if kind == .drama {
            return try await dramaDiscovery()
        }
        if kind == .manga {
            // 已按 tab_type=9 选漫画 tab，不再按 genre 过滤防误杀
            let merger = WorksMerger()
            if let list = try? await bookmallWorks(tabType: 9, kind: .manga,
                                                   genre: nil) {
                merger.add(list)
            }
            let words = ["漫画", "玄幻", "都市", "恋爱", "重生", "系统"]
            _ = await keywordWaves(
                merger: merger, keywords: words, from: 0,
                stopAt: 60, limit: words.count) { kw in
                [
                    {
                        _ = try? await signedSearch(
                            kw, genre: 1, pages: 2, stopAt: 30,
                            onBatch: { _ = merger.add($0) })
                        return true
                    },
                ]
            }
            if merger.count > 0 {
                return Array(merger.snapshot.prefix(80))
            }
            throw Err.mediaBlocked
        }
        throw Err.emptyResult
    }

    /// 漫画排行榜：签名搜索热门词分批聚合（真实结果，非假榜单）；
    /// 聚合不到时回退 bookmall 发现。
    static func mangaRank() async throws -> [Work] {
        let merger = WorksMerger()
        let words = ["热门漫画", "漫画", "玄幻漫画", "都市漫画", "恋爱漫画"]
        _ = await keywordWaves(
            merger: merger, keywords: words, from: 0,
            stopAt: 80, limit: words.count) { kw in
            [
                {
                    _ = try? await signedSearch(
                        kw, genre: 1, pages: 3, stopAt: 40,
                        onBatch: { _ = merger.add($0) })
                    return true
                },
            ]
        }
        if merger.count > 0 {
            return Array(merger.snapshot.prefix(100))
        }
        return try await mediaDiscovery(kind: .manga)
    }

    /// 漫画分类：分类词签名搜索（genre=1）
    static func mangaCategory(_ word: String) async throws -> [Work] {
        let list = try await searchManga(word)
        if list.isEmpty { throw Err.emptyResult }
        return list
    }

    /// 核心短剧条目 {id,title,cover,episodes,firstVid,intro,category}
    /// 统一归一成 Work（work() 已覆盖这些键，episodes 进 chapterCount）
    static func dramaWorks(_ items: [[String: Any]]) -> [Work] {
        works(items, kind: .drama)
    }

    /// 短剧搜索：核心 search {q,page} 逐页渐进推送；量不够时
    /// 签名 search/tab tab_type=11 分页补量合并（按 id+标题去重）。
    /// light=true 为分类聚合用轻量版（核心 2 页、签名 tab 至多
    /// 1 页，旧版每词最多 12 次核心串行调用是书城慢的主因）。
    /// 完整搜索结果缓存 10 分钟，过期先显旧再刷新。
    /// 核心成功但 0 结果返回空数组，界面显示「没有搜到」。
    static func searchDrama(_ keyword: String,
                            startPage: Int = 1,
                            light: Bool = false,
                            forceRefresh: Bool = false,
                            onProgress: (@Sendable ([Work]) -> Void)? = nil,
                            onBatch: (@Sendable ([Work]) -> Void)? = nil)
        async throws -> [Work] {
        let cacheable = startPage == 1 && !light
        let cacheKey = "search|drama|\(keyword)"
        let merger = WorksMerger(rankKeyword: keyword,
                                 onProgress: onProgress)
        var seedIds = Set<String>()
        if cacheable, !forceRefresh,
           let cached = WorksCache.shared.get(cacheKey, baseTTL: 600) {
            if cached.fresh { return cached.works }
            seedIds = Set(cached.works.map(\.id))
            let fresh = merger.add(cached.works)
            if !fresh.isEmpty { onBatch?(fresh) }
        }
        var titles = Set(merger.snapshot.map(\.title))
        func absorb(_ list: [Work]) -> Int {
            let deduped = list.filter { titles.insert($0.title).inserted }
            let fresh = merger.add(deduped)
            if !fresh.isEmpty { onBatch?(fresh) }
            return fresh.count
        }
        var coreOK = false
        let corePages = light ? 2 : 8
        for page in startPage..<(startPage + corePages) {
            if Task.isCancelled { break }
            guard let value = try? await FanqieCore.shared.call(
                "search", ["q": keyword, "page": page]),
                  let root = value as? [String: Any],
                  let items = root["items"] as? [[String: Any]] else {
                break
            }
            coreOK = true
            if items.isEmpty { break }
            if absorb(dramaWorks(items)) == 0 { break }
            if merger.count >= (light ? 60 : 100) { break }
        }
        // 签名 tab 补量：完整搜索量 <60、轻量版量 <10 才拉
        if merger.count < (light ? 10 : 60), !Task.isCancelled {
            let offsets = (light ? [0] : [0, 20, 40, 60])
                .map { $0 + (startPage - 1) * 20 }
            for (i, offset) in offsets.enumerated() {
                if Task.isCancelled { break }
                guard let data = try? await FanqieCore.shared.fanqieRequest(
                    path: "/reading/bookapi/search/tab/v1/",
                    query: ["version_code": "73532",
                            "version_name": "7.3.5.32",
                            "query": keyword, "count": "20",
                            "tab_type": "11",
                            "offset": String(offset),
                            "search_source": "0",
                            "user_is_login": "0"]) else { break }
                var found: [Work] = []
                collectBookData(data, kind: .drama, into: &found)
                if absorb(found) == 0, i > 0 { break }
                if merger.count >= 120 { break }
            }
        }
        let result = merger.snapshot
        if !result.isEmpty {
            if cacheable, !Task.isCancelled,
               result.contains(where: { !seedIds.contains($0.id) }) {
                WorksCache.shared.set(cacheKey, result,
                                      force: forceRefresh)
            }
            return result
        }
        if coreOK { return [] }
        throw Err.needSignature
    }

    /// 短剧排行榜：核心 rank {board,offset}，逐页合并；
    /// 首页结果缓存 30 分钟（弱分类补齐共用）。
    static func dramaRank(board: String = "ranklist_hot_sc",
                          offset: Int = 0) async throws -> [Work] {
        let cacheKey = "dramaRank|\(board)"
        let cached = offset == 0
            ? WorksCache.shared.get(cacheKey, baseTTL: 1800) : nil
        if let cached, cached.fresh { return cached.works }
        var out: [Work] = []
        var seen = Set<String>()
        for off in [offset, offset + 20, offset + 40, offset + 60] {
            if Task.isCancelled { break }
            let value: Any
            do {
                value = try await FanqieCore.shared.call(
                    "rank", ["board": board, "offset": off])
            } catch {
                if out.isEmpty {
                    if let cached { return cached.works }
                    throw error
                }
                break
            }
            guard let root = value as? [String: Any],
                  let items = root["items"] as? [[String: Any]] else {
                if out.isEmpty {
                    if let cached { return cached.works }
                    throw Err.parse
                }
                break
            }
            let fresh = dramaWorks(items).filter {
                seen.insert($0.id).inserted
            }
            if fresh.isEmpty { break }
            out.append(contentsOf: fresh)
            if out.count >= 80 { break }
        }
        if out.isEmpty {
            if let cached { return cached.works }
            throw Err.emptyResult
        }
        if offset == 0 { WorksCache.shared.set(cacheKey, out) }
        return out
    }

    /// 短剧热门推荐：核心 home 的 forYou.items（缓存 30 分钟），
    /// 取不到回退排行榜
    static func dramaDiscovery() async throws -> [Work] {
        let cacheKey = "dramaDiscovery"
        let cached = WorksCache.shared.get(cacheKey, baseTTL: 1800)
        if let cached, cached.fresh { return cached.works }
        if let value = try? await FanqieCore.shared.call("home", [:]),
           let root = value as? [String: Any],
           let forYou = root["forYou"] as? [String: Any],
           let items = forYou["items"] as? [[String: Any]] {
            let list = dramaWorks(items)
            if !list.isEmpty {
                WorksCache.shared.set(cacheKey, list)
                return list
            }
        }
        if let cached { return cached.works }
        return try await dramaRank()
    }

    /// 短剧分类：分类词走核心 search（分类词搜索是真实结果）
    static func dramaCategory(_ word: String) async throws -> [Work] {
        let list = try await searchDrama(word)
        if list.isEmpty { throw Err.emptyResult }
        return list
    }

    /// 短剧筛选选项：核心 category.options {type}，types=全部/漫剧/
    /// 真人剧/AI剧，groups 取首个榜单（推荐榜）的筛选组
    /// （综合/时代背景/主题情节/角色设定…）。实测 2026-12-21 通。
    struct DramaFilterOption: Identifiable, Hashable {
        var id: String
        var label: String
    }
    struct DramaFilterGroup: Identifiable {
        var name: String
        var items: [DramaFilterOption]
        var id: String { name }
    }
    struct DramaFilter {
        var types: [DramaFilterOption]
        var groups: [DramaFilterGroup]
    }

    static func dramaFilterOptions(type: String) async throws -> DramaFilter {
        metaCacheLock.lock()
        if let c = dramaFilterCache[type],
           Date().timeIntervalSince(c.at) < 3600 {
            metaCacheLock.unlock()
            return c.filter
        }
        metaCacheLock.unlock()
        let value = try await FanqieCore.shared.call(
            "category.options", ["type": type])
        guard let root = value as? [String: Any] else { throw Err.parse }
        func options(_ raw: Any?) -> [DramaFilterOption] {
            (raw as? [[String: Any]] ?? []).compactMap { d in
                let id = str(d, ["id"])
                let label = str(d, ["label"])
                return id.isEmpty || label.isEmpty
                    ? nil : DramaFilterOption(id: id, label: label)
            }
        }
        let types = options(root["types"])
        var groups: [DramaFilterGroup] = []
        if let boards = root["boards"] as? [[String: Any]],
           let first = boards.first,
           let rawGroups = first["groups"] as? [[String: Any]] {
            groups = rawGroups.compactMap { g in
                let name = str(g, ["name"])
                let items = options(g["items"])
                return name.isEmpty || items.isEmpty
                    ? nil : DramaFilterGroup(name: name, items: items)
            }
        }
        if types.isEmpty && groups.isEmpty { throw Err.emptyResult }
        let filter = DramaFilter(types: types, groups: groups)
        metaCacheLock.lock()
        dramaFilterCache[type] = (Date(), filter)
        metaCacheLock.unlock()
        return filter
    }

    /// 短剧筛选列表：核心 category.list {type,board,selected}，
    /// selected 为组名→选项 id；无筛选时即推荐榜数据。
    /// 默认只拉 2 页（40 条，旧版 4 页串行核心调用），逐页推送。
    static func dramaFilterList(type: String,
                                selected: [String: String],
                                startOffset: Int = 0,
                                pages: Int = 2,
                                onBatch: (@Sendable ([Work]) -> Void)? = nil)
        async throws -> [Work] {
        var out: [Work] = []
        var seen = Set<String>()
        for i in 0..<max(1, pages) {
            if Task.isCancelled { break }
            let off = startOffset + i * 20
            let value: Any
            do {
                value = try await FanqieCore.shared.call(
                    "category.list",
                    ["type": type, "board": "", "offset": off,
                     "selected": selected])
            } catch {
                if out.isEmpty { throw error }
                break
            }
            guard let root = value as? [String: Any],
                  let items = root["items"] as? [[String: Any]] else {
                if out.isEmpty { throw Err.parse }
                break
            }
            let fresh = dramaWorks(items).filter {
                seen.insert($0.id).inserted
            }
            if fresh.isEmpty { break }
            out.append(contentsOf: fresh)
            onBatch?(fresh)
        }
        if out.isEmpty { throw Err.emptyResult }
        return out
    }

    /// 短剧新剧：核心 rank 新剧榜 ranklist_new_rank_sc（实测有数据）
    static func dramaNew() async throws -> [Work] {
        try await dramaRank(board: "ranklist_new_rank_sc")
    }

    /// 递归收集签名/app 响应里的 book_data / series 数据。
    /// 实测 book_data 是数组（不是字典），series_data/video_data
    /// 数组、字典两种形状都容忍；genre 非 nil 时按条目 genre
    /// 过滤（字段缺失不误杀）。短剧综合 tab 的行本身带
    /// book_id/series_id + 标题，直接成条，靠调用方去重。
    static func collectBookData(_ obj: Any, kind: WorkKind,
                                genre: Int? = nil, into: inout [Work]) {
        func genreOK(_ d: [String: Any]) -> Bool {
            guard let genre else { return true }
            guard let g = intValue(d["genre"]) else { return true }
            return g == genre
        }
        func appendEntry(_ d: [String: Any]) {
            if genreOK(d), let w = work(d, kind: kind) { into.append(w) }
        }
        if let dict = obj as? [String: Any] {
            if let bd = dict["book_data"] as? [[String: Any]] {
                for entry in bd { appendEntry(entry) }
            } else if let bd = dict["book_data"] as? [String: Any] {
                appendEntry(bd)
            }
            // series/video 是短剧数据，搜小说时不能重标成小说
            if kind != .novel {
                for key in ["series_data", "video_data"] {
                    if let sd = dict[key] as? [[String: Any]] {
                        for entry in sd { appendEntry(entry) }
                    } else if let sd = dict[key] as? [String: Any] {
                        appendEntry(sd)
                    }
                }
            }
            if let bl = dict["book_List"] as? [[String: Any]] {
                for entry in bl { appendEntry(entry) }
            }
            if kind == .drama,
               dict["book_data"] == nil,
               !str(dict, ["series_id", "book_id"]).isEmpty,
               !str(dict, ["series_name", "series_title",
                           "book_name", "title"]).isEmpty {
                appendEntry(dict)
            }
            for v in dict.values {
                collectBookData(v, kind: kind, genre: genre, into: &into)
            }
        } else if let arr = obj as? [Any] {
            for v in arr {
                collectBookData(v, kind: kind, genre: genre, into: &into)
            }
        }
    }

    /// 热搜榜：search/cue/v 无签名实测通；两域名并行竞速
    /// （旧版串行等第一个超时 20s），结果缓存 30 分钟；
    /// 取不到以巅峰榜书名兜底（不编造热度）
    private struct HotEntry: Sendable {
        var word: String
        var heat: String
    }

    static func hotSearch() async -> [(word: String, heat: String)] {
        metaCacheLock.lock()
        if let c = hotCache, Date().timeIntervalSince(c.at) < 1800 {
            metaCacheLock.unlock()
            return c.list
        }
        metaCacheLock.unlock()
        let urls = [
            "https://api5-normal-sinfonlinea.fqnovel.com/reading/bookapi/search/cue/v/?aid=1967&iid=466614373180439&version_code=73532",
            "https://api5-normal-lf.fqnovel.com/reading/bookapi/search/cue/v/?aid=8662&iid=466614373180439&version_code=73532",
        ]
        var best: [HotEntry] = []
        await withTaskGroup(of: [HotEntry].self) { group in
            for u in urls {
                group.addTask {
                    guard let d = try? await json(u) else { return [] }
                    var out: [(String, String)] = []
                    collectHot(d, into: &out)
                    return out.map { HotEntry(word: $0.0, heat: $0.1) }
                }
            }
            for await r in group {
                if r.count > best.count { best = r }
                if best.count >= 5 { group.cancelAll(); break }
            }
        }
        var result: [(word: String, heat: String)] = []
        if best.count >= 5 {
            result = best.prefix(20).map { ($0.word, $0.heat) }
        } else if let top = try? await top30() {
            result = top.prefix(20).map { ($0.title, "") }
        }
        if !result.isEmpty {
            metaCacheLock.lock()
            hotCache = (Date(), result)
            metaCacheLock.unlock()
        }
        return result
    }

    private static func collectHot(_ obj: Any, into: inout [(String, String)]) {
        if let dict = obj as? [String: Any] {
            let word = str(dict, ["text", "word", "keyword", "query"])
            if !word.isEmpty, !into.contains(where: { $0.0 == word }) {
                into.append((word, str(dict, ["heat", "hot_value", "search_count"])))
            }
            for v in dict.values { collectHot(v, into: &into) }
        } else if let arr = obj as? [Any] {
            for v in arr { collectHot(v, into: &into) }
        }
    }

    // MARK: 详情 / 目录 / 正文（小说）
    static func novelDetail(_ id: String) async throws -> Work {
        let d = try await json("\(web)/api/book/info?bookId=\(id)")
        guard let data = d["data"] as? [String: Any],
              var w = work(data, kind: .novel) else { throw Err.parse }
        w.author = PUA.decode(str(data, ["authorName", "author"]))
        if let catStr = data["categoryV2"] as? String,
           let cd = catStr.data(using: .utf8),
           let arr = try? JSONSerialization.jsonObject(with: cd) as? [[String: Any]],
           let first = arr.first {
            w.category = PUA.decode(str(first, ["Name", "name"]))
        }
        if let n = data["wordNumber"] as? NSNumber { w.wordCount = n.intValue }
        w.finished = (data["creationStatus"] as? NSNumber)?.intValue == 0
            || str(data, ["status"]) == "完结"
        return w
    }

    static func novelChapters(_ id: String) async throws -> [Chapter] {
        let d = try await json("\(web)/api/reader/directory/detail?bookId=\(id)")
        guard let data = d["data"] as? [String: Any] else { throw Err.parse }
        var out: [Chapter] = []
        var seen = Set<String>()
        let volumes = data["chapterListWithVolume"] as? [[[String: Any]]] ?? []
        for vol in volumes {
            for c in vol {
                let cid = str(c, ["itemId", "item_id"])
                // 目录重复 itemId 会让 ForEach/List 重复 id 行错乱，去重
                guard !cid.isEmpty, seen.insert(cid).inserted else { continue }
                out.append(Chapter(id: cid,
                                   title: PUA.decode(str(c, ["title"])),
                                   locked: (c["isChapterLock"] as? Bool) ?? false,
                                   index: out.count))
            }
        }
        if out.isEmpty, let ids = data["allItemIds"] as? [String] {
            var seenIds = Set<String>()
            out = ids.filter { !$0.isEmpty && seenIds.insert($0).inserted }
                .enumerated().map { Chapter(id: $0.element, title: "第\($0.offset + 1)章", index: $0.offset) }
        }
        if out.isEmpty { throw Err.emptyResult }
        return out
    }

    // MARK: 章节全文缓存（锁屏不降级）
    /// 已取到的全文缓存：内存 + 磁盘 JSON（插件目录
    /// content-cache.json），只存全文、永不存试读预览，
    /// 存原文（xhtml / SSR content）每次命中重新清洗，
    /// 清洗规则升级后旧缓存不留旧乱码。条目上限 60。
    /// 长时间锁屏后宿主可能重建阅读器重新拉正文，签名
    /// 核心一时失败（网络刚醒/registerkey 过期）旧版就
    /// 降级成试读预览（lei 真机）；有缓存直接读全文，
    /// 拉取失败/只拿到预览时也回退缓存，永不降级。
    final class ContentCache: @unchecked Sendable {
        static let shared = ContentCache()
        struct Entry: Codable {
            var at: Double
            var title: String
            var raw: String
            var xhtml: Bool
        }
        private let lock = NSLock()
        private var mem: [String: Entry] = [:]
        private var loaded = false
        private var refreshing: Set<String> = []
        private var saveGen = 0
        private let saveQueue = DispatchQueue(
            label: "fanqie.content-cache", qos: .utility)
        private init() {}
        private var file: URL {
            FanqieStorage.dir
                .appendingPathComponent("content-cache.json")
        }
        private func loadDiskLocked() {
            if loaded { return }
            loaded = true
            guard let d = try? Data(contentsOf: file),
                  let dict = try? JSONDecoder().decode(
                      [String: Entry].self, from: d) else { return }
            for (k, v) in dict where mem[k] == nil { mem[k] = v }
        }
        /// 返回缓存与年龄秒；不过期删除（旧全文也比
        /// 试读预览强，刷新失败时靠它兜底）
        func get(_ key: String) -> (entry: Entry, age: TimeInterval)? {
            lock.lock(); defer { lock.unlock() }
            loadDiskLocked()
            guard let e = mem[key], !e.raw.isEmpty else { return nil }
            return (e, max(Date().timeIntervalSince1970 - e.at, 0))
        }
        func set(_ key: String, title: String, raw: String,
                 xhtml: Bool) {
            guard !raw.isEmpty else { return }
            lock.lock()
            loadDiskLocked()
            mem[key] = Entry(at: Date().timeIntervalSince1970,
                             title: title, raw: raw, xhtml: xhtml)
            if mem.count > 60 {
                let sorted = mem.sorted { $0.value.at < $1.value.at }
                for (k, _) in sorted.prefix(mem.count - 60) {
                    mem[k] = nil
                }
            }
            saveGen += 1
            let gen = saveGen
            let snapshot = mem
            lock.unlock()
            saveQueue.async { [weak self] in
                guard let self else { return }
                self.lock.lock()
                let latest = self.saveGen == gen
                self.lock.unlock()
                guard latest,
                      let d = try? JSONEncoder().encode(snapshot)
                else { return }
                try? d.write(to: self.file, options: .atomic)
            }
        }
        /// 后台刷新去重：同一章同时只跑一份
        func beginRefresh(_ key: String) -> Bool {
            lock.lock(); defer { lock.unlock() }
            return refreshing.insert(key).inserted
        }
        func endRefresh(_ key: String) {
            lock.lock(); refreshing.remove(key); lock.unlock()
        }
    }

    static func contentKey(itemId: String, bookId: String) -> String {
        bookId.isEmpty ? itemId : bookId + ":" + itemId
    }

    private static func parseCachedContent(
        _ e: ContentCache.Entry) -> (title: String, text: String) {
        if e.xhtml { return parseXHTMLChapter(e.raw) }
        return (PUA.decode(e.title), cleanChapterText(e.raw))
    }

    /// 正文：先读全文缓存（7 天内直接返回，超 24h 后台
    /// 刷新供下次用；超 7 天先拉新、失败回退旧缓存），
    /// 无缓存走签名核心解密全文，核心失败回退 SSR
    /// （锁定章只给试读预览，locked=true）。bookId 即 work.id。
    static func novelContent(itemId: String, bookId: String)
        async throws -> (title: String, text: String, locked: Bool) {
        let key = contentKey(itemId: itemId, bookId: bookId)
        if let (entry, age) = ContentCache.shared.get(key) {
            let parsed = parseCachedContent(entry)
            if !parsed.text.isEmpty, age <= 7 * 24 * 3600 {
                if age > 24 * 3600 {
                    refreshContentInBackground(
                        key: key, itemId: itemId, bookId: bookId)
                }
                return (parsed.title, parsed.text, false)
            }
        }
        return try await fetchNovelContent(itemId: itemId,
                                           bookId: bookId)
    }

    private static func refreshContentInBackground(
        key: String, itemId: String, bookId: String) {
        guard ContentCache.shared.beginRefresh(key) else { return }
        Task {
            defer { ContentCache.shared.endRefresh(key) }
            _ = try? await fetchNovelContent(itemId: itemId,
                                             bookId: bookId)
        }
    }

    /// 真拉正文并写全文缓存：签名核心重试三次（长锁屏
    /// 解锁后网络/核心会话刚醒，第一次常失败，旧版一次
    /// 失败就降级试读）；SSR 只拿到预览或拉取失败时，
    /// 有旧全文缓存就回退它，永不把全文降级成预览。
    private static func fetchNovelContent(itemId: String,
                                          bookId: String)
        async throws -> (title: String, text: String, locked: Bool) {
        let key = contentKey(itemId: itemId, bookId: bookId)
        if !bookId.isEmpty {
            for attempt in 0..<3 {
                if Task.isCancelled { throw CancellationError() }
                if attempt > 0 {
                    try await Task.sleep(
                        nanoseconds: UInt64(attempt) * 800_000_000)
                }
                guard let xhtml = try? await FanqieCore.shared
                    .fanqieContent(itemId: itemId, bookId: bookId),
                      !xhtml.isEmpty else { continue }
                let parsed = parseXHTMLChapter(xhtml)
                if !parsed.text.isEmpty {
                    ContentCache.shared.set(
                        key, title: "", raw: xhtml, xhtml: true)
                    return (parsed.title, parsed.text, false)
                }
            }
            if Task.isCancelled { throw CancellationError() }
        }
        do {
            let s = try await initialState("\(web)/reader/\(itemId)")
            let reader = s["reader"] as? [String: Any] ?? [:]
            let cd = reader["chapterData"] as? [String: Any] ?? [:]
            let raw = cd["content"] as? String ?? ""
            guard !raw.isEmpty else { throw Err.parse }
            let text = cleanChapterText(raw)
            // 清洗后整章为空（纯样式/图片章）不能返回空文本让
            // 阅读页空白无重试，抛错走错误页重试
            guard !text.isEmpty else { throw Err.parse }
            let locked = (cd["isChapterLock"] as? Bool) ?? false
            if locked {
                // 只拿到试读预览：有旧全文就读旧全文
                if let (entry, _) = ContentCache.shared.get(key) {
                    let parsed = parseCachedContent(entry)
                    if !parsed.text.isEmpty {
                        return (parsed.title, parsed.text, false)
                    }
                }
            } else {
                ContentCache.shared.set(
                    key, title: str(cd, ["title"]), raw: raw,
                    xhtml: false)
            }
            return (PUA.decode(str(cd, ["title"])), text, locked)
        } catch {
            if error is CancellationError { throw error }
            if let (entry, _) = ContentCache.shared.get(key) {
                let parsed = parseCachedContent(entry)
                if !parsed.text.isEmpty {
                    return (parsed.title, parsed.text, false)
                }
            }
            throw error
        }
    }

    /// 解密 xhtml（h1 标题 + p/blk 段落）：h1 抽作标题并从正文
    /// 移除，避免阅读页标题重复显示
    static func parseXHTMLChapter(_ xhtml: String) -> (title: String, text: String) {
        var body = xhtml
        var title = ""
        if let re = try? NSRegularExpression(
            pattern: "<h1[^>]*>(.*?)</h1>",
            options: [.caseInsensitive, .dotMatchesLineSeparators]) {
            let ns = body as NSString
            if let m = re.firstMatch(
                in: body, range: NSRange(location: 0, length: ns.length)),
               m.numberOfRanges > 1 {
                title = cleanChapterText(ns.substring(with: m.range(at: 1)))
                body = ns.replacingCharacters(in: m.range, with: "")
            }
        }
        return (title, cleanChapterText(body))
    }

    static func cleanChapterText(_ raw: String) -> String {
        // 先剥 <style>/<script> 整块：解密 xhtml 常带整段 CSS，
        // 只删标签会把 .pageBg { background-image: ... } 之类
        // 样式文本泄漏进正文（lei 真机：正文前一大段乱码）
        var text = stripStyleBlocks(raw)
        text = text
            .replacingOccurrences(of: "</p>", with: "\n")
            .replacingOccurrences(of: "<p>", with: "")
            .replacingOccurrences(of: "</blk>", with: "\n")
            .replacingOccurrences(of: "<br>", with: "\n")
            .replacingOccurrences(of: "<br/>", with: "\n")
            .replacingOccurrences(of: "<br />", with: "\n")
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        // HTML 实体全解码：&#34; / &#x22; / &quot; 及
        // 双重编码 &amp;#34;（旧版只解几个命名实体，
        // &#34; 原样留在正文里，lei 真机截图）
        text = PUA.decodeEntities(text)
        text = PUA.decode(text)
        // 试读预览在标签中间截断会剩孤立 < / 半截标签
        // （lei 真机：预览末尾一行孤立「<」）；实体解码
        // 出来的 &lt; 也可能拼出这种残片，一并清掉
        text = stripTagFragments(text)
        // 标签剥完后仍可能剩裸 CSS（style 内容没被标签包住、
        // 或 SSR content 直接混入样式）：再清一遍 CSS 规则块
        // 与声明行，正文行不受影响
        text = stripBareCSS(text)
        let lines = text.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter {
                !$0.isEmpty && !isCSSLine($0)
                    && !["<", ">", "</", "<>", "< >"].contains($0)
            }
        return lines.joined(separator: "\n")
    }

    /// 清截断残片：行尾/文末的半截已知标签（<p class=…）、
    /// 行尾孤立的单个 <、文末半截实体（&#3）。只认已知
    /// 标签名，正文里 <系统提示> 之类尖括号写法不误删；
    /// << 强调写法也不动（只删单个 <）。
    static func stripTagFragments(_ raw: String) -> String {
        var text = raw
        text = text.replacingOccurrences(
            of: "(?im)<\\/?(p|blk|div|span|br|img|h1|h2|h3|h4"
                + "|a|b|i|em|strong|font|table|tr|td|ul|ol|li"
                + "|section|article|header|footer|style|script)"
                + "\\b[^>\\n]*$",
            with: "", options: .regularExpression)
        text = text.replacingOccurrences(
            of: "(?m)(?<![<])[ \\t]*<[ \\t]*$",
            with: "", options: .regularExpression)
        // 文末半截数字实体/孤立 &；不碰 &T 之类正文写法
        text = text.replacingOccurrences(
            of: "&(#[0-9a-zA-Z]{0,8})?$",
            with: "", options: .regularExpression)
        return text
    }

    /// 剥 <style>...</style> / <script>...</script> / HTML 注释整块
    static func stripStyleBlocks(_ raw: String) -> String {
        var text = raw
        for pattern in ["(?is)<style[^>]*>.*?</style>",
                        "(?is)<script[^>]*>.*?</script>",
                        "(?s)<!--.*?-->"] {
            text = text.replacingOccurrences(of: pattern, with: "\n",
                                             options: .regularExpression)
        }
        return text
    }

    /// 清裸 CSS：/* 注释 */、选择器 { 声明 } 规则块（含
    /// @media 嵌套，平衡花括号扫描）、孤立的 }。
    /// 只删「选择器像 CSS 且块内像声明」的块，正文里的
    /// 花括号（如对话/系统提示）不误删。
    static func stripBareCSS(_ raw: String) -> String {
        var text = raw.replacingOccurrences(
            of: "(?s)/\\*.*?\\*/", with: "",
            options: .regularExpression)
        // 反复扫描：删掉一个规则块后继续，直到没有可删的
        for _ in 0..<200 {
            guard let range = cssRuleRange(in: text) else { break }
            text.replaceSubrange(range, with: "\n")
        }
        // 规则块删完后行首可能剩孤立 }（如「}黑夜将近…」）
        text = text.replacingOccurrences(
            of: "(?m)^[ \\t]*\\}+[ \\t]*", with: "",
            options: .regularExpression)
        return text
    }

    /// 找第一个 CSS 规则块的范围（选择器起点到配平的 }）
    private static func cssRuleRange(in text: String) -> Range<String.Index>? {
        var searchFrom = text.startIndex
        while let open = text[searchFrom...].firstIndex(of: "{") {
            // 选择器 = 上一个 } 或换行之后、{ 之前的文本
            let head = text[..<open]
            let cut = [head.lastIndex(of: "}"), head.lastIndex(of: "\n")].compactMap { $0 }.max()
            let selStart = cut.map { text.index(after: $0) } ?? text.startIndex
            let selector = String(text[selStart..<open])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            // 配平花括号找块尾
            var depth = 0
            var idx = open
            var close: String.Index?
            while idx < text.endIndex {
                if text[idx] == "{" { depth += 1 }
                if text[idx] == "}" {
                    depth -= 1
                    if depth == 0 { close = idx; break }
                }
                idx = text.index(after: idx)
            }
            guard let close else {
                // 花括号不配平（正文里的 {）：跳过这个继续找，
                // 不能停扫让后面的真 CSS 残留
                searchFrom = text.index(after: open)
                continue
            }
            let block = String(text[text.index(after: open)..<close])
            if isCSSSelector(selector) && isCSSBlock(block) {
                return selStart..<text.index(after: close)
            }
            searchFrom = text.index(after: open)
        }
        return nil
    }

    private static func isCJK(_ ch: Character) -> Bool {
        ch.unicodeScalars.contains {
            (0x4E00...0x9FFF).contains($0.value)
                || (0x3400...0x4DBF).contains($0.value)
        }
    }

    private static func isCSSSelector(_ s: String) -> Bool {
        guard !s.isEmpty, s.count <= 160 else { return false }
        // 含中文的不是番茄 xhtml 的 CSS 选择器（正文如
        // 「#系统提示 { HP: 100; }」不能整块误删）
        if s.contains(where: { isCJK($0) }) { return false }
        if s.hasPrefix(".") || s.hasPrefix("#") || s.hasPrefix("@") {
            return true
        }
        // .a .b / div.x / img / body p 之类；含中文的不是选择器
        if s.contains(".") || s.contains("#") || s.contains(":") {
            return !s.contains(where: { isCJK($0) })
        }
        let tags: Set<String> = ["body", "html", "p", "div", "span",
                                 "img", "a", "h1", "h2", "h3"]
        return s.split(separator: " ").allSatisfy {
            tags.contains(String($0).lowercased())
        }
    }

    private static func isCSSBlock(_ s: String) -> Bool {
        // 声明特征：属性: 值; 或 bd- 私有属性或嵌套规则
        if s.contains("bd-") { return true }
        if s.contains("{") { return true }  // @media 嵌套
        let decl = s.range(
            of: "[a-zA-Z-]+\\s*:\\s*[^;{}]+;",
            options: .regularExpression)
        return decl != nil
    }

    /// 单行 CSS 残留：声明行 / 孤立花括号 / 选择器行。
    /// 收紧匹配避免误删正文：「...」省略号段、「#1」排名、
    /// 「HP: 100;」系统面板行都不是 CSS
    private static func isCSSLine(_ line: String) -> Bool {
        if line == "}" || line == "{" { return true }
        if line.contains(where: { isCJK($0) }) { return false }
        // 声明行：属性名是已知 CSS 属性形态（小写连字符词）
        // 且值里带 CSS 单位/函数/颜色等特征
        if line.range(
            of: "^[a-z][a-z-]*\\s*:\\s*[^;]*(px|em|rem|%|#|rgb|url\\(|!important)[^;]*;$",
            options: .regularExpression) != nil {
            return true
        }
        if line.range(
            of: "^(color|background|background-color|font|font-size|font-family|font-weight|font-style|line-height|text-align|text-indent|margin|margin-top|margin-bottom|margin-left|margin-right|padding|padding-top|padding-bottom|padding-left|padding-right|width|height|max-width|min-height|display|position|top|left|right|bottom|border|opacity|overflow|white-space|word-break|letter-spacing|vertical-align|float|clear|z-index|content|cursor|visibility)\\s*:\\s*[^;]+;$",
            options: .regularExpression) != nil {
            return true
        }
        // 选择器行：.类名 / #id / @media 等，后跟标识符字符，
        // 且整行像选择器（无句末标点、无空格分句）
        if line.range(
            of: "^[.#][A-Za-z_-][A-Za-z0-9_-]*(\\s*[>+~]\\s*[.#]?[A-Za-z_-][A-Za-z0-9_-]*)*\\s*\\{?$",
            options: .regularExpression) != nil {
            return true
        }
        if line.range(of: "^@(media|font-face|keyframes|import|charset)\\b",
                      options: .regularExpression) != nil {
            return true
        }
        return false
    }

    // MARK: 目录（签名目录 / 核心短剧分集）
    /// 小说/漫画：签名目录 all_items（明文 item_data_list），
    /// 失败回退官网目录接口；短剧：核心 detail 的 episodes，
    /// Chapter id=vid、标题「第N集」。
    static func appDirectory(bookId: String, kind: WorkKind) async throws -> [Chapter] {
        if kind == .drama {
            return try await dramaEpisodes(seriesId: bookId)
        }
        if let chapters = try? await signedDirectory(bookId: bookId),
           !chapters.isEmpty {
            return chapters
        }
        return try await novelChapters(bookId)
    }

    static func signedDirectory(bookId: String) async throws -> [Chapter] {
        let data = try await FanqieCore.shared.fanqieRequest(
            path: "/reading/bookapi/directory/all_items/v1/",
            query: ["version_code": "73532", "version_name": "7.3.5.32",
                    "book_id": bookId, "user_is_login": "0"])
        let root = (data["data"] as? [String: Any]) ?? data
        let list = dicts(root["item_data_list"] ?? data["item_data_list"])
        var out: [Chapter] = []
        var seen = Set<String>()
        for c in list {
            let cid = str(c, ["item_id", "itemId"])
            guard !cid.isEmpty, seen.insert(cid).inserted else { continue }
            let title = PUA.decode(str(c, ["title", "chapter_title"]))
            out.append(Chapter(
                id: cid,
                title: title.isEmpty ? "第\(out.count + 1)章" : title,
                locked: (c["isChapterLock"] as? Bool)
                    ?? (c["locked"] as? Bool) ?? false,
                index: out.count))
        }
        if out.isEmpty { throw Err.emptyResult }
        return out
    }

    static func dramaEpisodes(seriesId: String) async throws -> [Chapter] {
        try await dramaDetail(seriesId: seriesId).chapters
    }

    /// 短剧详情：分集 + detail 本体归一的 Work（简介/标签/
    /// 状态/热度回填详情页；detail 缺 id/title 时 work 为 nil，
    /// 界面只用列表带入的字段）
    static func dramaDetail(seriesId: String) async throws
        -> (chapters: [Chapter], work: Work?) {
        let value = try await FanqieCore.shared.call(
            "detail", ["id": seriesId])
        guard let root = value as? [String: Any],
              let detail = root["detail"] as? [String: Any],
              let episodes = detail["episodes"] as? [[String: Any]] else {
            throw Err.parse
        }
        var out: [Chapter] = []
        var seen = Set<String>()
        for (offset, ep) in episodes.enumerated() {
            let vid = str(ep, ["vid", "video_id", "id"])
            guard !vid.isEmpty, seen.insert(vid).inserted else { continue }
            let number = intValue(ep["index"]) ?? (offset + 1)
            out.append(Chapter(id: vid, title: "第\(number)集",
                               index: out.count))
        }
        if out.isEmpty { throw Err.emptyResult }
        var detailWork = work(detail, kind: .drama)
        if detailWork == nil {
            // detail 本体可能不带 id/title，借 seriesId 拼一个
            // 只取展示字段
            var merged = detail
            if str(merged, ["series_id", "id"]).isEmpty {
                merged["series_id"] = seriesId
            }
            if str(merged, ["title", "series_title", "name"]).isEmpty {
                merged["title"] = "短剧"
            }
            detailWork = work(merged, kind: .drama)
        }
        return (out, detailWork)
    }

    /// 漫画一页：图片 URL（可多个候选）+ AES-GCM 解密密钥。
    /// 实测/公开资料：picInfos 的 picUrl 下载下来是 AES-GCM
    /// 加密字节 [IV 12][密文][tag 16]，密钥在 JSON 的
    /// encrypt_key（顶层或每图），直接喂 AsyncImage 必然
    /// 「图片加载失败」——Reader 里下载后解密再显示。
    struct MangaPage: Hashable {
        var urls: [String]
        var key: String
        var id: String { urls.first ?? "" }
    }

    static func mangaImages(itemId: String, bookId: String)
        async throws -> [MangaPage] {
        if !bookId.isEmpty,
           let xhtml = try? await FanqieCore.shared.fanqieContent(
               itemId: itemId, bookId: bookId),
           !xhtml.isEmpty {
            let pages = parsePicInfos(xhtml)
            if !pages.isEmpty { return pages }
            let extracted = extractImageURLs(xhtml)
            if !extracted.isEmpty {
                return extracted.map { MangaPage(urls: [$0], key: "") }
            }
        }
        if let s = try? await initialState("\(web)/reader/\(itemId)"),
           let reader = s["reader"] as? [String: Any],
           let cd = reader["chapterData"] as? [String: Any],
           let raw = cd["content"] as? String, !raw.isEmpty {
            let decoded = PUA.decode(raw)
            let pages = parsePicInfos(decoded)
            if !pages.isEmpty { return pages }
            let imgs = extractImageURLs(decoded)
            if !imgs.isEmpty {
                return imgs.map { MangaPage(urls: [$0], key: "") }
            }
        }
        throw Err.mangaBlocked
    }

    /// 递归找 picInfos（顶层/嵌套都容忍），encrypt_key 取
    /// 每图优先、顶层兜底；无 picUrl 时用 md5 拼 byteimg
    /// 两种已知路径作候选（novel-images / novel-pic）。
    static func parsePicInfos(_ xhtml: String) -> [MangaPage] {
        guard let data = xhtml.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data)
        else { return [] }
        var out: [MangaPage] = []
        var seen = Set<String>()
        func keyOf(_ d: [String: Any]) -> String {
            str(d, ["encrypt_key", "encryptKey", "key", "aes_key"])
        }
        func walk(_ node: Any, inheritedKey: String) {
            if let dict = node as? [String: Any] {
                let dictKey = keyOf(dict)
                let key = dictKey.isEmpty ? inheritedKey : dictKey
                if let infos = dict["picInfos"] as? [[String: Any]] {
                    for info in infos {
                        let infoKey = keyOf(info)
                        let k = infoKey.isEmpty ? key : infoKey
                        var urls: [String] = []
                        // 页图不是封面：绝不能走 normalizeCover
                        // （会把 /novel-pic/ 页图改写成 large
                        // 封面路径，降清晰度且加密字节对不上
                        // 整页解密失败）；只做基础归一化，
                        // 原始 picUrl 原样排第一候选
                        let u = basicCoverURL(str(
                            info, ["picUrl", "pic_url", "url",
                                   "image_url", "img_url"]))
                        if !u.isEmpty { urls.append(u) }
                        let md5 = str(info, ["md5", "pic_md5"])
                        if !md5.isEmpty {
                            for path in ["novel-images", "novel-pic"] {
                                let cand = "https://p6-novel.byteimg.com/origin/\(path)/\(md5)"
                                if !urls.contains(cand) { urls.append(cand) }
                            }
                        }
                        guard let first = urls.first,
                              seen.insert(first).inserted else { continue }
                        out.append(MangaPage(urls: urls, key: k))
                    }
                }
                for v in dict.values { walk(v, inheritedKey: key) }
            } else if let arr = node as? [Any] {
                for v in arr { walk(v, inheritedKey: inheritedKey) }
            }
        }
        walk(obj, inheritedKey: "")
        return out
    }

    static func extractImageURLs(_ text: String) -> [String] {
        var out: [String] = []
        let pattern = "https?://[^\"'\\\\ ]+?\\.(?:jpg|jpeg|png|webp)[^\"'\\\\ ]*"
        if let re = try? NSRegularExpression(pattern: pattern) {
            let ns = text as NSString
            for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                // 同 parsePicInfos：页图只做基础归一化，
                // 不走封面 large 改写
                let u = basicCoverURL(ns.substring(with: m.range)
                    .replacingOccurrences(of: "\\/", with: "/"))
                if !out.contains(u) { out.append(u) }
            }
        }
        return out
    }

    /// 短剧取流：核心 play {vid,q} 返回 mediaUrl，
    /// 是核心在 127.0.0.1 上提供的本地解密流，AVPlayer 可播；
    /// 取不到直接抛错（界面给重试），不回退无签名接口。
    static func dramaPlayURL(seriesId: String, vid: String) async throws -> URL {
        _ = seriesId
        let value = try await FanqieCore.shared.call(
            "play", ["vid": vid, "q": "1080p"])
        guard let root = value as? [String: Any],
              let media = root["mediaUrl"] as? String,
              !media.isEmpty,
              let url = URL(string: media) else {
            throw Err.needSignature
        }
        return url
    }
}
