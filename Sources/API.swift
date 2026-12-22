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
        let id = kind == .drama
            ? str(d, ["series_id", "seriesId", "bookId", "book_id", "id"])
            : str(d, ["bookId", "book_id", "series_id", "seriesId", "id"])
        let title = PUA.decode(str(d, ["bookName", "book_name", "title", "name",
                                       "series_name", "series_title"]))
        guard !id.isEmpty, !title.isEmpty else { return nil }
        var w = Work(id: id, kind: kind, title: title)
        w.author = PUA.decode(str(d, ["author", "authorName", "author_name"]))
        w.cover = normalizeCover(str(d, ["thumbUri", "thumb_url", "cover",
                                         "cover_url", "poster", "image_url",
                                         "series_cover"]))
        w.intro = PUA.decode(str(d, ["abstract", "intro", "description", "desc",
                                     "series_intro"]))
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
        var out: [Work] = []
        var seen = Set<String>()
        for offset in [0, 50] {
            guard let d = try? await json(
                "\(web)/api/rank/recommend/list?type=\(type)&limit=50&offset=\(offset)")
            else { break }
            let data = d["data"] as? [String: Any] ?? [:]
            let fresh = works(data["list"] as? [[String: Any]] ?? [],
                              kind: .novel)
                .filter { seen.insert($0.id).inserted }
            if fresh.isEmpty { break }
            out.append(contentsOf: fresh)
        }
        if out.isEmpty { throw Err.emptyResult }
        return out
    }

    /// 热门 Top30（猜你喜欢/热搜兜底数据）
    static func top30() async throws -> [Work] {
        let d = try await json("\(web)/api/author/misc/top_book_list/v1/?limit=100&offset=0")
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
    /// 签名搜索分页：offset 0/20/40/60/80 多页合并去重
    /// （只拉第一页 count=20 会漏掉大半结果，lei 实测搜不全）。
    /// 某页无新增且不是第一页就停，避免接口忽略 offset 时空转。
    static func signedSearch(_ keyword: String, genre: Int,
                             pages: Int = 5,
                             startPage: Int = 0) async throws -> [Work] {
        let kind: WorkKind = genre == 1 ? .manga : .novel
        var found: [Work] = []
        var seen = Set<String>()
        for page in startPage..<(startPage + max(1, pages)) {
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
            if found.count >= 120 { break }
        }
        return found.sorted { a, b in
            rank(a.title, keyword) < rank(b.title, keyword)
        }
    }

    /// novel.snssdk 轻量搜索（回退路）：genre 0=小说 1=漫画（4=听书版，过滤）。
    /// 分页拉多页（offset 0…90）合并去重，精确书名排前，
    /// 避免只看第一页漏掉目标书。
    static func snssdkSearch(_ keyword: String, genre: Int,
                             startOffset: Int = 0) async throws -> [Work] {
        var all: [[String: Any]] = []
        var anyOK = false
        for offset in stride(from: startOffset,
                             through: startOffset + 90, by: 10) {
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
        // 1) 签名搜索 genre=0
        var signedEmpty = false
        if let list = try? await signedSearch(keyword, genre: 0,
                                              pages: 8) {
            if !list.isEmpty {
                var merged = list
                // 签名结果偏少时再合并轻量搜索补量，不直接返回
                if merged.count < 40,
                   let extra = try? await snssdkSearch(keyword,
                                                       genre: 0) {
                    var seen = Set(merged.map(\.id))
                    merged.append(contentsOf: extra.filter {
                        seen.insert($0.id).inserted
                    })
                }
                let filtered = filterAuthor(merged, keyword, authorMode)
                if !filtered.isEmpty || !authorMode { return filtered }
                // 搜作者且签名结果无 author 字段被滤空：继续试下面两路，不直接死路
            }
            signedEmpty = true
        }
        // 2) 轻量搜索
        if let list = try? await snssdkSearch(keyword, genre: 0), !list.isEmpty {
            return filterAuthor(list, keyword, authorMode)
        }
        // 3) web 搜索（成功含 0 结果即返回，不把「没搜到」报成风控）
        var webAll: [[String: Any]] = []
        var webOK = false
        for offset in [0, 30, 60] {
            guard let d = try? await json(
                "\(web)/api/author/search/search_book/v1?query_word=\(enc(keyword))&limit=30&offset=\(offset)"),
                  let data = d["data"] as? [String: Any],
                  let list = data["search_book_data_list"]
                      as? [[String: Any]] else { break }
            webOK = true
            if list.isEmpty { break }
            webAll.append(contentsOf: list)
        }
        if webOK {
            return filterAuthor(works(webAll, kind: .novel),
                                keyword, authorMode)
        }
        if let list = try? await snssdkSearch(keyword, genre: 0) {
            return filterAuthor(list, keyword, authorMode)
        }
        if signedEmpty { return [] }
        throw Err.searchBlocked
    }

    /// 漫画搜索：签名 genre=1 与轻量搜索 genre=1 合并去重。
    /// 旧版签名只要非空就直接返回，搜「玄幻」签名只剩 1 条
    /// 漫画（其余被 genre 过滤）就只显示 1 条；现在两路都拉。
    static func searchManga(_ keyword: String) async throws -> [Work] {
        var out: [Work] = []
        var seen = Set<String>()
        var lastError: Error?
        do {
            let list = try await signedSearch(keyword, genre: 1,
                                              pages: 8)
            for w in list where seen.insert(w.id).inserted {
                out.append(w)
            }
        } catch { lastError = error }
        if out.count < 60 {
            do {
                let extra = try await snssdkSearch(keyword, genre: 1)
                for w in extra where seen.insert(w.id).inserted {
                    out.append(w)
                }
            } catch { if out.isEmpty { lastError = error } }
        }
        if out.isEmpty, let lastError { throw lastError }
        return out.sorted { a, b in
            rank(a.title, keyword) < rank(b.title, keyword)
        }
    }

    /// 分类标签聚合（书城内容补量，lei 2026-12-22：短剧 21 条、
    /// 小说 17 条、漫画 1 条太少）。单标签词一轮搜索不够：
    /// 多关键词（标签/标签+版块名/一级+标签/近义词）× 签名多页
    /// + 轻量搜索 + bookmall/分类榜/筛选列表多接口合并去重；
    /// page>0 为下拉加载更多的下一批（更深分页+更多关键词）。
    static func tagWorks(kind: WorkKind, group: String,
                         tag: String, page: Int = 0) async throws -> [Work] {
        let query = tag == "全部" ? group : tag
        var out: [Work] = []
        var seen = Set<String>()
        func add(_ list: [Work]) {
            for w in list where seen.insert(w.id).inserted {
                out.append(w)
            }
        }
        // 近义/扩展词：标签词太窄时靠这些把同类内容拉进来
        let synonyms: [String: [String]] = [
            "玄幻": ["玄幻", "修仙", "东方玄幻", "玄幻脑洞", "异世大陆"],
            "都市爱情": ["都市爱情", "都市言情", "甜宠", "豪门总裁", "闪婚"],
            "都市异能": ["都市异能", "异能", "都市高武", "灵气复苏", "高武世界"],
            "全部": [group, group + kind.title],
        ]
        var keywords = synonyms[query] ?? [query]
        for extra in [query + kind.title, group + query,
                      query + "热门", "热门" + query]
        where !keywords.contains(extra) {
            keywords.append(extra)
        }
        switch kind {
        case .novel:
            // 分类榜（精确匹配分类，男/女频 + 两种 rankMold）
            if let cats = try? await categories() {
                let exact = cats.filter { $0.name == query }
                let fuzzy = exact.isEmpty ? cats.filter {
                    $0.name.contains(query) || query.contains($0.name)
                } : []
                for cat in (exact + fuzzy)
                    .sorted(by: { $0.male && !$1.male }).prefix(3) {
                    for mold in [2, 1] {
                        if let list = try? await categoryBooks(
                            cat, rankMold: mold,
                            offset: page * 100) { add(list) }
                    }
                }
            }
            for kw in keywords {
                if out.count >= 120 { break }
                if let list = try? await signedSearch(
                    kw, genre: 0, pages: 4,
                    startPage: page * 4) { add(list) }
            }
            if out.count < 60,
               let list = try? await snssdkSearch(
                   query, genre: 0,
                   startOffset: page * 100) { add(list) }
        case .manga:
            for kw in keywords {
                if out.count >= 120 { break }
                if let list = try? await signedSearch(
                    kw, genre: 1, pages: 4,
                    startPage: page * 4) { add(list) }
                if out.count < 60,
                   let list = try? await snssdkSearch(
                       kw, genre: 1,
                       startOffset: page * 100) { add(list) }
            }
            // bookmall 漫画发现里与标签相关的也并进来
            if page == 0,
               let list = try? await bookmallWorks(
                   tabType: 9, kind: .manga, genre: nil) {
                add(list.filter {
                    $0.title.contains(query)
                        || $0.intro.contains(query)
                        || $0.category.contains(query)
                })
            }
        case .drama:
            // 核心 category.list 筛选：选项 label 与标签同名时
            // 走真筛选接口分页拉（比搜标签词全得多）
            if let filter = try? await dramaFilterOptions(type: "") {
                for g in filter.groups {
                    if let opt = g.items.first(where: {
                        $0.label == query
                    }), let list = try? await dramaFilterList(
                        type: "", selected: [g.name: opt.id],
                        startOffset: page * 80) {
                        add(list)
                    }
                }
            }
            for kw in keywords {
                if out.count >= 120 { break }
                if let list = try? await searchDrama(
                    kw, startPage: page * 4 + 1) { add(list) }
            }
            if page == 0, out.count < 40,
               let list = try? await dramaRank() {
                add(list.filter {
                    $0.title.contains(query)
                        || $0.intro.contains(query)
                        || $0.category.contains(query)
                })
            }
        }
        if out.isEmpty { throw Err.emptyResult }
        return Array(out.prefix(150))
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
    static func bookmallWorks(tabType: Int, kind: WorkKind,
                              genre: Int?) async throws -> [Work] {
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
        return list
    }

    /// 漫画/短剧热门推荐：漫画走 bookmall tab 9（失败回退热门词聚合），
    /// 短剧走核心 home 热门推荐（见 dramaDiscovery）。
    static func mediaDiscovery(kind: WorkKind) async throws -> [Work] {
        if kind == .drama {
            return try await dramaDiscovery()
        }
        if kind == .manga {
            // 已按 tab_type=9 选漫画 tab，不再按 genre 过滤防误杀
            var out: [Work] = []
            var seen = Set<String>()
            if let list = try? await bookmallWorks(tabType: 9, kind: .manga,
                                                   genre: nil) {
                for w in list where seen.insert(w.id).inserted { out.append(w) }
            }
            // bookmall 一屏太少，热门词搜索聚合补量合并
            for kw in ["漫画", "玄幻", "都市", "恋爱", "重生", "系统"] {
                if out.count >= 60 { break }
                if let list = try? await signedSearch(kw, genre: 1, pages: 2) {
                    for w in list where seen.insert(w.id).inserted { out.append(w) }
                }
            }
            if !out.isEmpty { return Array(out.prefix(80)) }
            throw Err.mediaBlocked
        }
        throw Err.emptyResult
    }

    /// 漫画排行榜：签名搜索热门词聚合（真实结果，非假榜单）；
    /// 聚合不到时回退 bookmall 发现。
    static func mangaRank() async throws -> [Work] {
        var out: [Work] = []
        var seen = Set<String>()
        for kw in ["热门漫画", "漫画", "玄幻漫画", "都市漫画", "恋爱漫画"] {
            if let list = try? await signedSearch(kw, genre: 1, pages: 3) {
                for w in list where seen.insert(w.id).inserted { out.append(w) }
            }
            if out.count >= 80 { break }
        }
        if !out.isEmpty { return Array(out.prefix(100)) }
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

    /// 短剧搜索：核心 search {q,page}；失败回退签名 search/tab
    /// tab_type=11 递归收集，再不行才报错（不拿小说冒充）。
    /// 核心成功但 0 结果返回空数组，界面显示「没有搜到」。
    static func searchDrama(_ keyword: String,
                            startPage: Int = 1) async throws -> [Work] {
        var out: [Work] = []
        var seen = Set<String>()
        var coreOK = false
        // 核心 search 多页合并（只拉 page 1 时搜「萌」只有 5 条，
        // 官方很多）；某页无新增即停，防接口忽略 page 空转
        for page in startPage...(startPage + 7) {
            guard let value = try? await FanqieCore.shared.call(
                "search", ["q": keyword, "page": page]),
                  let root = value as? [String: Any],
                  let items = root["items"] as? [[String: Any]] else {
                break
            }
            coreOK = true
            if items.isEmpty { break }
            let fresh = dramaWorks(items).filter {
                seen.insert($0.id).inserted
            }
            if fresh.isEmpty { break }
            out.append(contentsOf: fresh)
            if out.count >= 120 { break }
        }
        // 签名 search/tab tab_type=11 分页补量合并（按 id+标题去重）
        var titles = Set(out.map(\.title))
        for offset in [0, 20, 40, 60].map({ $0 + (startPage - 1) * 20 }) {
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
            let fresh = found.filter {
                seen.insert($0.id).inserted
                    && titles.insert($0.title).inserted
            }
            if fresh.isEmpty, offset > (startPage - 1) * 20 { break }
            out.append(contentsOf: fresh)
            if out.count >= 150 { break }
        }
        if !out.isEmpty {
            return out.sorted { a, b in
                rank(a.title, keyword) < rank(b.title, keyword)
            }
        }
        if coreOK { return [] }
        throw Err.needSignature
    }

    /// 短剧排行榜：核心 rank {board,offset}
    static func dramaRank(board: String = "ranklist_hot_sc",
                          offset: Int = 0) async throws -> [Work] {
        var out: [Work] = []
        var seen = Set<String>()
        for off in [offset, offset + 20, offset + 40, offset + 60] {
            let value: Any
            do {
                value = try await FanqieCore.shared.call(
                    "rank", ["board": board, "offset": off])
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
        }
        if out.isEmpty { throw Err.emptyResult }
        return out
    }

    /// 短剧热门推荐：核心 home 的 forYou.items，取不到回退排行榜
    static func dramaDiscovery() async throws -> [Work] {
        if let value = try? await FanqieCore.shared.call("home", [:]),
           let root = value as? [String: Any],
           let forYou = root["forYou"] as? [String: Any],
           let items = forYou["items"] as? [[String: Any]] {
            let list = dramaWorks(items)
            if !list.isEmpty { return list }
        }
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
        return DramaFilter(types: types, groups: groups)
    }

    /// 短剧筛选列表：核心 category.list {type,board,selected}，
    /// selected 为组名→选项 id；无筛选时即推荐榜数据。
    static func dramaFilterList(type: String,
                                selected: [String: String],
                                startOffset: Int = 0) async throws -> [Work] {
        var out: [Work] = []
        var seen = Set<String>()
        for off in [0, 20, 40, 60].map({ $0 + startOffset }) {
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

    /// 正文：先走签名核心 fanqie.content 解密全文（锁定章也可读），
    /// xhtml 清洗后返回；核心失败回退 SSR reader.chapterData.content
    /// + PUA 解码（锁定章 SSR 只给试读预览，此时 locked=true，
    /// 界面提示稍后重试读全文）。bookId 即 work.id。
    static func novelContent(itemId: String, bookId: String)
        async throws -> (title: String, text: String, locked: Bool) {
        if !bookId.isEmpty,
           let xhtml = try? await FanqieCore.shared.fanqieContent(
               itemId: itemId, bookId: bookId),
           !xhtml.isEmpty {
            let parsed = parseXHTMLChapter(xhtml)
            if !parsed.text.isEmpty {
                return (parsed.title, parsed.text, false)
            }
        }
        let s = try await initialState("\(web)/reader/\(itemId)")
        let reader = s["reader"] as? [String: Any] ?? [:]
        let cd = reader["chapterData"] as? [String: Any] ?? [:]
        let raw = cd["content"] as? String ?? ""
        guard !raw.isEmpty else { throw Err.parse }
        let text = cleanChapterText(raw)
        // 清洗后整章为空（纯样式/图片章）不能返回空文本让
        // 阅读页空白无重试，抛错走错误页重试
        guard !text.isEmpty else { throw Err.parse }
        return (PUA.decode(str(cd, ["title"])), text,
                (cd["isChapterLock"] as? Bool) ?? false)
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
        // HTML 实体（&amp; 最后解，避免二次展开）
        text = text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
        text = PUA.decode(text)
        // 标签剥完后仍可能剩裸 CSS（style 内容没被标签包住、
        // 或 SSR content 直接混入样式）：再清一遍 CSS 规则块
        // 与声明行，正文行不受影响
        text = stripBareCSS(text)
        let lines = text.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !isCSSLine($0) }
        return lines.joined(separator: "\n")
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
                        let u = normalizeCover(str(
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
                let u = normalizeCover(ns.substring(with: m.range)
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
