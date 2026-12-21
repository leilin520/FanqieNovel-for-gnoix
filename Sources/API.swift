import Foundation

/// 番茄接口层（全部重写；上游 Fanqie-novel-Downloader 无许可证、
/// 源码不在公开仓库，只借功能形态，接口为番茄公开 web/app 接口）。
/// 实测（2026-12-21 VM）：web 榜单/top30/分类配置/详情/目录/SSR
/// 正文通；web 搜索与 app 搜索从机房 IP 返回 0 字节（滑块风控），
/// 手机网络可能放行，代码两路都试、失败给明确提示。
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
                return "搜索被番茄风控拦截（滑块验证），请稍后再试或用书城找书"
            case .needSignature:
                return "该接口需要 App 签名，无签名拿不到，后续版本考虑接入签名核心"
            case .mediaBlocked:
                return "漫画/短剧发现接口被风控拦截或返回为空，请稍后再试"
            case .mangaBlocked:
                return "漫画图片接口被风控拦截或需签名，请稍后再试"
            }
        }
    }

    /// 查询参数编码：urlQueryAllowed 不编码 &+=，关键词带这些字符会串参
    static func enc(_ s: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    /// 封面/图片 URL 归一化：协议相对、http、首尾空白、空格
    static func normalizeCover(_ raw: String) -> String {
        var u = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if u.hasPrefix("//") { u = "https:" + u }
        else if u.hasPrefix("http://") { u = "https://" + u.dropFirst(7) }
        return u.replacingOccurrences(of: " ", with: "%20")
    }

    static func json(_ url: String) async throws -> [String: Any] {
        let d = try await get(url)
        guard let o = try? JSONSerialization.jsonObject(with: d),
              let dict = o as? [String: Any] else { throw Err.parse }
        return dict
    }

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

    static func work(_ d: [String: Any], kind: WorkKind) -> Work? {
        let id = str(d, ["bookId", "book_id", "series_id", "seriesId", "id"])
        let title = PUA.decode(str(d, ["bookName", "book_name", "title", "name", "series_name"]))
        guard !id.isEmpty, !title.isEmpty else { return nil }
        var w = Work(id: id, kind: kind, title: title)
        w.author = PUA.decode(str(d, ["author", "authorName", "author_name"]))
        w.cover = normalizeCover(str(d, ["thumbUri", "thumb_url", "cover", "cover_url", "poster", "image_url"]))
        w.intro = PUA.decode(str(d, ["abstract", "intro", "description", "desc"]))
        w.category = PUA.decode(str(d, ["category", "category_name"]))
        let score = str(d, ["score", "rating", "book_score"])
        if !score.isEmpty, score != "0" { w.score = score }
        w.lastChapter = PUA.decode(str(d, ["lastChapterTitle", "last_chapter_title"]))
        if let n = d["wordNumber"] as? NSNumber { w.wordCount = n.intValue }
        if let n = d["chapter_number"] as? NSNumber { w.chapterCount = n.intValue }
        if let n = d["episode_count"] as? NSNumber { w.chapterCount = n.intValue }
        return w
    }

    static func works(_ list: [[String: Any]], kind: WorkKind) -> [Work] {
        var seen = Set<String>()
        return list.compactMap { work($0, kind: kind) }.filter { seen.insert($0.id).inserted }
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
    /// 书城男/女频传 2/3 是对的。
    static func rankRecommend(type: Int) async throws -> [Work] {
        let d = try await json("\(web)/api/rank/recommend/list?type=\(type)&limit=50&offset=0")
        let data = d["data"] as? [String: Any] ?? [:]
        let list = works(data["list"] as? [[String: Any]] ?? [], kind: .novel)
        if list.isEmpty { throw Err.emptyResult }
        return list
    }

    /// 热门 Top30（猜你喜欢/热搜兜底数据）
    static func top30() async throws -> [Work] {
        let d = try await json("\(web)/api/author/misc/top_book_list/v1/?limit=30&offset=0")
        let list = works(d["book_list"] as? [[String: Any]] ?? [], kind: .novel)
        if list.isEmpty { throw Err.emptyResult }
        return list
    }

    struct Category: Identifiable, Hashable {
        var id: String
        var name: String
        var male: Bool
    }

    static func categories() async throws -> [Category] {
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
        return cats
    }

    /// 分类榜 SSR：/rank/{gender}_{rankType}_{categoryId}
    /// 分类书单：rank/category/list 全参数才通（缺 gender/rankMold 返回空），
    /// 标题作者简介为 dc027 字体 PUA 混淆，normalize 里已解码。
    static func categoryBooks(_ cat: Category, rankMold: Int = 2,
                              limit: Int = 100) async throws -> [Work] {
        let gender = cat.male ? 1 : 0
        let url = web + "/api/rank/category/list?app_id=2503&rank_list_type=3"
            + "&offset=0&limit=\(limit)&category_id=\(cat.id)"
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

    /// 经典：出版书单（明文）
    static func publicationBooks() async throws -> [Work] {
        let data = try await json(
            web + "/api/node/publication/list?page_count=50&page_index=0")
        let list = works(dicts((data["data"] as? [String: Any])?["book_list"]
                               ?? data["book_list"]
                               ?? (data["data"] as? [String: Any])?["list"]),
                         kind: .novel)
        if list.isEmpty { throw Err.emptyResult }
        return list
    }

    // MARK: 搜索（小说；web + app 两路）
    /// novel.snssdk 轻量搜索（无签名实测通）：genre 0=小说 1=漫画（4=听书版，过滤）。
    /// 下载器走 app 签名搜索（search/tab 无签名空体，实测），无签名只能用
    /// 轻量搜索：分页拉 4 页（offset 0/10/20/30）合并去重，精确书名排前，
    /// 避免只看第一页漏掉目标书。
    static func snssdkSearch(_ keyword: String, genre: Int) async throws -> [Work] {
        var all: [[String: Any]] = []
        var anyOK = false
        for offset in [0, 10, 20, 30] {
            let url = "https://novel.snssdk.com/api/novel/channel/homepage/search/search/v1/?aid=1967&q=\(enc(keyword))&offset=\(offset)"
            guard let d = try? await json(url) else { continue }
            anyOK = true
            let list = ((d["data"] as? [String: Any])?["ret_data"] as? [[String: Any]]) ?? []
            if list.isEmpty { break }
            all.append(contentsOf: list)
        }
        if !anyOK { throw Err.searchBlocked }
        let kind: WorkKind = genre == 1 ? .manga : .novel
        let wanted: Set<Int> = [genre]
        let filtered = works(all.filter { item in
            let g: Int?
            if let n = item["genre"] as? NSNumber { g = n.intValue }
            else if let str = item["genre"] as? String { g = Int(str) }
            else { g = nil }
            guard let g else { return false }
            return wanted.contains(g)
        }, kind: kind)
        return filtered.sorted { a, b in
            rank(a.title, keyword) < rank(b.title, keyword)
        }
    }

    private static func rank(_ title: String, _ keyword: String) -> Int {
        if title == keyword { return 0 }
        if title.hasPrefix(keyword) { return 1 }
        if title.contains(keyword) { return 2 }
        return 3
    }

    static func searchNovel(_ keyword: String, authorMode: Bool) async throws -> [Work] {
        // 任一路接口成功（含 0 结果）即返回，不把「没搜到」报成风控
        if let list = try? await snssdkSearch(keyword, genre: 0), !list.isEmpty {
            return filterAuthor(list, keyword, authorMode)
        }
        // 1) web 搜索
        if let d = try? await json("\(web)/api/author/search/search_book/v1?query_word=\(enc(keyword))&limit=30&offset=0"),
           let data = d["data"] as? [String: Any],
           let list = data["search_book_data_list"] as? [[String: Any]] {
            return filterAuthor(works(list, kind: .novel), keyword, authorMode)
        }
        // 2) app 搜索 tab（需签名，手机网络或有不同表现）
        if let list = try? await appSearch(keyword, tabType: 3) {
            return filterAuthor(list, keyword, authorMode)
        }
        if let list = try? await snssdkSearch(keyword, genre: 0) {
            return filterAuthor(list, keyword, authorMode)
        }
        throw Err.searchBlocked
    }

    private static func filterAuthor(_ list: [Work], _ keyword: String, _ authorMode: Bool) -> [Work] {
        guard authorMode else { return list }
        // 搜作者无匹配返回空，不兜底成搜书结果
        return list.filter { $0.author.contains(keyword) }
    }

    /// 漫画/短剧发现。实测（2026-12-21）：bookmall/tab 无签名返回的是
    /// 小说推荐（tab_type 被忽略，genre 全是小说），不能当漫画/短剧用；
    /// 下载器的漫画/短剧走 app 签名接口。无签名可行路：
    /// 漫画用轻量搜索 genre=1 按热门词聚合出热门推荐；
    /// 短剧无无签名接口，明确提示需签名（不拿小说冒充）。
    static func mediaDiscovery(kind: WorkKind) async throws -> [Work] {
        if kind == .manga {
            var out: [Work] = []
            var seen = Set<String>()
            for kw in ["漫画", "玄幻", "都市", "恋爱"] {
                if let list = try? await snssdkSearch(kw, genre: 1) {
                    for w in list where seen.insert(w.id).inserted { out.append(w) }
                }
                if out.count >= 30 { break }
            }
            if !out.isEmpty { return Array(out.prefix(40)) }
            throw Err.mediaBlocked
        }
        throw Err.needSignature
    }

    /// 短剧搜索：app search/tab 需签名；无签名时明确报错，不返回小说结果冒充。
    static func searchDrama(_ keyword: String) async throws -> [Work] {
        try await appSearch(keyword, tabType: 11)
    }

    /// app 搜索 tab（需签名，无签名空体；保留尝试，手机网络或有不同表现）
    static func appSearch(_ keyword: String, tabType: Int) async throws -> [Work] {
        let q = enc(keyword)
        let kind: WorkKind = tabType == 8 ? .manga : (tabType == 11 ? .drama : .novel)
        let url = "https://api5-normal-lf.fqnovel.com/reading/bookapi/search/tab/v?aid=1967&iid=466614373180439&version_code=999&tab_type=\(tabType)&q=\(q)"
        let d = try await json(url)
        var found: [Work] = []
        collectBookData(d, kind: kind, into: &found)
        if found.isEmpty { throw Err.needSignature }
        var seen = Set<String>()
        return found.filter { seen.insert($0.id).inserted }
    }

    /// 递归收集 app 响应里的 book_data / series 数据
    static func collectBookData(_ obj: Any, kind: WorkKind, into: inout [Work]) {
        if let dict = obj as? [String: Any] {
            if let bd = dict["book_data"] as? [String: Any], let w = work(bd, kind: kind) {
                into.append(w)
            }
            // series/video 是短剧数据，搜小说时不能重标成小说
            if kind != .novel {
                if let sd = dict["series_data"] as? [String: Any], let w = work(sd, kind: kind) {
                    into.append(w)
                }
                if let vd = dict["video_data"] as? [String: Any], let w = work(vd, kind: kind) {
                    into.append(w)
                }
            }
            if let bl = dict["book_List"] as? [[String: Any]] {
                into.append(contentsOf: bl.compactMap { work($0, kind: kind) })
            }
            for v in dict.values { collectBookData(v, kind: kind, into: &into) }
        } else if let arr = obj as? [Any] {
            for v in arr { collectBookData(v, kind: kind, into: &into) }
        }
    }

    /// 热搜榜：search/cue/v 无签名实测通；取不到以巅峰榜书名兜底（不编造热度）
    static func hotSearch() async -> [(word: String, heat: String)] {
        let urls = [
            "https://api5-normal-sinfonlinea.fqnovel.com/reading/bookapi/search/cue/v/?aid=1967&iid=466614373180439&version_code=73532",
            "https://api5-normal-lf.fqnovel.com/reading/bookapi/search/cue/v/?aid=8662&iid=466614373180439&version_code=73532",
        ]
        for u in urls {
            if let d = try? await json(u) {
                var out: [(String, String)] = []
                collectHot(d, into: &out)
                if out.count >= 5 { return Array(out.prefix(20)) }
            }
        }
        if let top = try? await top30() {
            return top.prefix(20).map { ($0.title, "") }
        }
        return []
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
        let volumes = data["chapterListWithVolume"] as? [[[String: Any]]] ?? []
        for vol in volumes {
            for c in vol {
                let cid = str(c, ["itemId", "item_id"])
                guard !cid.isEmpty else { continue }
                out.append(Chapter(id: cid,
                                   title: PUA.decode(str(c, ["title"])),
                                   locked: (c["isChapterLock"] as? Bool) ?? false,
                                   index: out.count))
            }
        }
        if out.isEmpty, let ids = data["allItemIds"] as? [String] {
            out = ids.enumerated().map { Chapter(id: $0.element, title: "第\($0.offset + 1)章", index: $0.offset) }
        }
        if out.isEmpty { throw Err.emptyResult }
        return out
    }

    /// 正文：先试 app 全文接口（batch_full/full，下载器同路；无签名时
    /// 机房 IP 空体，手机网络可能放行），拿到长文直接用；
    /// 不行再回退 SSR reader.chapterData.content + PUA 解码
    /// （锁定章 SSR 只给约 200 字预览）。
    static func novelContent(itemId: String) async throws -> (title: String, text: String, locked: Bool) {
        if let full = await appFullContent(itemId: itemId), full.text.count > 400 {
            return full
        }
        let s = try await initialState("\(web)/reader/\(itemId)")
        let reader = s["reader"] as? [String: Any] ?? [:]
        let cd = reader["chapterData"] as? [String: Any] ?? [:]
        let raw = cd["content"] as? String ?? ""
        guard !raw.isEmpty else { throw Err.parse }
        let text = cleanChapterText(raw)
        return (PUA.decode(str(cd, ["title"])), text,
                (cd["isChapterLock"] as? Bool) ?? false)
    }

    static func cleanChapterText(_ raw: String) -> String {
        var text = raw
            .replacingOccurrences(of: "</p>", with: "\n")
            .replacingOccurrences(of: "<p>", with: "")
            .replacingOccurrences(of: "<br>", with: "\n")
            .replacingOccurrences(of: "<br/>", with: "\n")
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        text = PUA.decode(text)
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return lines.joined(separator: "\n")
    }

    /// app 全文接口多路尝试；响应结构 data.<item_id>.content 或 data.content
    static func appFullContent(itemId: String) async -> (title: String, text: String, locked: Bool)? {
        let hosts = ["api5-normal-lf.fqnovel.com", "api5-normal-sinfonlineb.fqnovel.com",
                     "api5-normal-sinfonlinea.fqnovel.com", "reading.snssdk.com"]
        var urls: [String] = []
        for host in hosts {
            urls.append("https://\(host)/reading/reader/batch_full/v?aid=1967&version_code=999&item_ids=\(itemId)")
            urls.append("https://\(host)/reading/reader/full/v?aid=1967&version_code=999&item_id=\(itemId)")
        }
        urls.append("\(web)/api/reader/full?itemId=\(itemId)")
        for u in urls {
            guard let d = try? await json(u) else { continue }
            if let found = extractFullContent(d, itemId: itemId) { return found }
        }
        return nil
    }

    private static func extractFullContent(_ obj: Any, itemId: String)
        -> (title: String, text: String, locked: Bool)? {
        if let dict = obj as? [String: Any] {
            if let raw = dict["content"] as? String, raw.count > 400 {
                return (PUA.decode(str(dict, ["title", "chapter_title"])),
                        cleanChapterText(raw), false)
            }
            for v in dict.values {
                if let f = extractFullContent(v, itemId: itemId) { return f }
            }
        } else if let arr = obj as? [Any] {
            for v in arr {
                if let f = extractFullContent(v, itemId: itemId) { return f }
            }
        }
        return nil
    }

    // MARK: 漫画 / 短剧（app 接口，无签名尽力而为）
    static func appDirectory(bookId: String, kind: WorkKind) async throws -> [Chapter] {
        if kind == .manga {
            // 官网目录接口对漫画无签名实测通
            return try await novelChapters(bookId)
        }
        if kind == .drama {
            throw Err.needSignature
        }
        let hosts = ["api5-normal-lf.fqnovel.com", "reading.snssdk.com",
                     "api5-normal-sinfonlineb.fqnovel.com"]
        for host in hosts {
            let url = "https://\(host)/reading/bookapi/directory/all_items/v?aid=1967&iid=466614373180439&version_code=999&book_id=\(bookId)"
            guard let d = try? await json(url) else { continue }
            var out: [Chapter] = []
            collectChapters(d, into: &out)
            if !out.isEmpty {
                for i in out.indices { out[i].index = i }
                return out
            }
        }
        // 小说目录接口对漫画有时也通
        if kind == .manga, let ch = try? await novelChapters(bookId), !ch.isEmpty {
            return ch
        }
        throw Err.needSignature
    }

    private static func collectChapters(_ obj: Any, into: inout [Chapter]) {
        if let dict = obj as? [String: Any] {
            let cid = str(dict, ["item_id", "itemId", "vid", "video_id"])
            let title = str(dict, ["title", "chapter_title", "name"])
            if !cid.isEmpty, !title.isEmpty,
               !into.contains(where: { $0.id == cid }) {
                into.append(Chapter(id: cid, title: PUA.decode(title), index: into.count))
            }
            for v in dict.values { collectChapters(v, into: &into) }
        } else if let arr = obj as? [Any] {
            for v in arr { collectChapters(v, into: &into) }
        }
    }

    /// 漫画图片：官网 reader 页 chapterData.content 为 PUA 混淆 JSON
    /// （pic_0/pic_1…含图片 uri），PUA 反解后提取图片链接；
    /// App batch_full 需签名，仅作后备尝试。
    static func mangaImages(itemId: String) async throws -> [String] {
        if let s = try? await initialState("\(web)/reader/\(itemId)"),
           let reader = s["reader"] as? [String: Any],
           let cd = reader["chapterData"] as? [String: Any],
           let raw = cd["content"] as? String, !raw.isEmpty {
            let imgs = extractImageURLs(PUA.decode(raw))
            if !imgs.isEmpty { return imgs }
        }
        let hosts = ["api5-normal-sinfonlineb.fqnovel.com", "reading.snssdk.com",
                     "api5-normal-lf.fqnovel.com"]
        for host in hosts {
            let urls = [
                "https://\(host)/reading/reader/batch_full/v?aid=1967&iid=466614373180439&version_code=999&item_ids=\(itemId)",
                "https://\(host)/reading/reader/full/v?aid=1967&iid=466614373180439&version_code=999&item_id=\(itemId)",
            ]
            for u in urls {
                guard let d = try? await get(u),
                      let text = String(data: d, encoding: .utf8) else { continue }
                let imgs = extractImageURLs(text)
                if !imgs.isEmpty { return imgs }
            }
        }
        throw Err.mangaBlocked
    }

    static func extractImageURLs(_ text: String) -> [String] {
        var out: [String] = []
        let pattern = "https?://[^\"'\\\\ ]+?\\.(?:jpg|jpeg|png|webp)[^\"'\\\\ ]*"
        if let re = try? NSRegularExpression(pattern: pattern) {
            let ns = text as NSString
            for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let u = normalizeCover(ns.substring(with: m.range)
                    .replacingOccurrences(of: "\\/", with: "/"))
                if !out.contains(u) { out.append(u) }
            }
        }
        return out
    }

    /// 短剧取流：multi_video_model / detail 里找播放地址
    static func dramaPlayURL(seriesId: String, vid: String) async throws -> URL {
        let hosts = ["api5-normal-sinfonlineb.fqnovel.com", "api5-normal-lf.fqnovel.com",
                     "reading.snssdk.com"]
        for host in hosts {
            let urls = [
                "https://\(host)/reading/bookapi/multi_video_model/v?aid=8662&iid=466614373180439&version_code=999&series_id=\(seriesId)&vid=\(vid)",
                "https://\(host)/reading/bookapi/multi_video_detail/v?aid=8662&iid=466614373180439&version_code=999&series_id=\(seriesId)",
            ]
            for u in urls {
                guard let d = try? await get(u),
                      let text = String(data: d, encoding: .utf8) else { continue }
                if let url = extractVideoURL(text) { return url }
            }
        }
        throw Err.needSignature
    }

    static func extractVideoURL(_ text: String) -> URL? {
        let pattern = "https?://[^\"'\\\\ ]+?\\.(?:m3u8|mp4)[^\"'\\\\ ]*"
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let u = ns.substring(with: m.range).replacingOccurrences(of: "\\/", with: "/")
            if let url = URL(string: u) { return url }
        }
        return nil
    }
}
