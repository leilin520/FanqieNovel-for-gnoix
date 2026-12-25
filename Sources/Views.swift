import SwiftUI
import PhotosUI
import UIKit

// MARK: 封面
/// 自定义封面加载（不用 AsyncImage：带不了请求头、失败不重试，
/// 签名封面过期 403 后整排占位）。按 API.coverCandidates
/// 候选链逐个重试（归一化无签名 URL → 原 URL → 去
/// query/tplv → p6 镜像），请求带 UA+Referer；成功图进
/// NSCache 内存缓存（键为归一化 URL，旧缓存/书架里的过期
/// 签名 URL 与新无签名 URL 共享同一份）；全链失败保留占位图，
/// 60 秒内不重复打失败的封面（列表滚动防请求风暴）。
struct CoverView: View {
    let url: String
    @State private var image: UIImage?

    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 300
        c.totalCostLimit = 64 * 1024 * 1024
        return c
    }()
    /// 失败时刻（秒），60 秒负缓存
    private static let failCache = NSCache<NSString, NSNumber>()

    init(url: String) {
        self.url = url
        // 命中缓存直接出图，列表复用/回滚不闪占位
        _image = State(initialValue: Self.cached(url))
    }

    private static func cached(_ url: String) -> UIImage? {
        let key = API.normalizeCover(url)
        guard !key.isEmpty else { return nil }
        return cache.object(forKey: key as NSString)
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Color.secondary.opacity(0.15)
                    Image(systemName: "book.closed")
                        .foregroundColor(.secondary)
                }
            }
        }
        .clipped()
        .task(id: url) { await load() }
    }

    private func load() async {
        let key = API.normalizeCover(url)
        guard !key.isEmpty else { image = nil; return }
        if let hit = Self.cache.object(forKey: key as NSString) {
            image = hit
            return
        }
        // url 已变（列表复用）先清旧图，不串封面
        image = nil
        if let failedAt = Self.failCache.object(forKey: key as NSString),
           Date().timeIntervalSince1970 - failedAt.doubleValue < 60 {
            return
        }
        for cand in API.coverCandidates(url) {
            if Task.isCancelled { return }
            guard let u = URL(string: cand) else { continue }
            var req = URLRequest(url: u)
            req.setValue(API.ua, forHTTPHeaderField: "User-Agent")
            req.setValue(API.web + "/", forHTTPHeaderField: "Referer")
            req.setValue("image/*", forHTTPHeaderField: "Accept")
            req.timeoutInterval = 15
            guard let (data, resp) = try? await URLSession.shared
                    .data(for: req),
                  !Task.isCancelled,
                  (resp as? HTTPURLResponse).map({ $0.statusCode < 400 })
                      ?? true,
                  !data.isEmpty,
                  let img = UIImage(data: data)
            else { continue }
            let cost = img.cgImage.map { $0.bytesPerRow * $0.height } ?? 1
            Self.cache.setObject(img, forKey: key as NSString, cost: cost)
            Self.failCache.removeObject(forKey: key as NSString)
            image = img
            return
        }
        if !Task.isCancelled {
            Self.failCache.setObject(
                NSNumber(value: Date().timeIntervalSince1970),
                forKey: key as NSString)
        }
    }
}

struct WorkCard: View {
    let work: Work
    var percent: Double?
    var showPercent: Bool = true
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CoverView(url: work.cover)
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .cornerRadius(8)
                .overlay(alignment: .bottomTrailing) {
                    if showPercent, let percent, percent > 0 {
                        Text(percent >= 0.999 ? "已读完" : "已读 \(Int(percent * 100))%")
                            .font(.caption2)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.black.opacity(0.55), in: Capsule())
                            .foregroundColor(.white)
                            .padding(6)
                    }
                }
                .overlay(alignment: .topLeading) {
                    Text(work.kind.badge)
                        .font(.caption2)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.black.opacity(0.45), in: Capsule())
                        .foregroundColor(.white)
                        .padding(6)
                }
            Text(work.title)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)
            if !work.author.isEmpty {
                Text(work.author).font(.caption).foregroundColor(.secondary).lineLimit(1)
            }
        }
    }
}

struct WorkRow: View {
    let work: Work
    var rank: Int?
    var body: some View {
        HStack(spacing: 12) {
            if let rank {
                Text("\(rank)")
                    .font(.title3.weight(.bold))
                    .foregroundColor(rank <= 3 ? .orange : .secondary)
                    .frame(width: 28)
            }
            CoverView(url: work.cover)
                .frame(width: 56, height: 75)
                .cornerRadius(6)
            VStack(alignment: .leading, spacing: 4) {
                Text(work.title).font(.body.weight(.medium)).lineLimit(2)
                Text([work.author, work.category,
                      work.score.isEmpty ? "" : "\(work.score) 分"]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundColor(.secondary).lineLimit(1)
                if !work.intro.isEmpty {
                    Text(work.intro).font(.caption).foregroundColor(.secondary).lineLimit(2)
                }
            }
            Spacer()
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

/// 图册/列表切换的书单
struct WorkListView: View {
    let works: [Work]
    @Binding var grid: Bool
    var ranked: Bool = false
    var body: some View {
        if grid {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 14)],
                      spacing: 18) {
                ForEach(works) { w in
                    NavigationLink(value: w) { WorkCard(work: w) }
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        } else {
            LazyVStack(spacing: 4) {
                ForEach(Array(works.enumerated()), id: \.element.id) { i, w in
                    NavigationLink(value: w) {
                        WorkRow(work: w, rank: ranked ? i + 1 : nil)
                    }
                    .buttonStyle(.plain)
                    Divider()
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

struct GridToggle: View {
    @Binding var grid: Bool
    var body: some View {
        Button {
            grid.toggle()
        } label: {
            Image(systemName: grid ? "list.bullet" : "square.grid.2x2")
                .font(.system(size: 17, weight: .medium))
                .frame(width: 36, height: 32)
        }
        .accessibilityLabel(grid ? "切换列表" : "切换图册")
    }
}

struct ChipRow: View {
    let items: [String]
    @Binding var selected: Int
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.offset) { i, t in
                    Button(t) { selected = i }
                        .font(.subheadline.weight(selected == i ? .semibold : .regular))
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(selected == i ? Color.accentColor
                                    : Color.secondary.opacity(0.15), in: Capsule())
                        .foregroundColor(selected == i ? .white : .primary)
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

struct LoadStateView: View {
    let message: String
    var retry: (() -> Void)?
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle).foregroundColor(.orange)
            Text(message).multilineTextAlignment(.center)
                .foregroundColor(.secondary).padding(.horizontal, 32)
            if let retry {
                Button("重试", action: retry)
                    .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}

// MARK: 书架
struct ShelfView: View {
    @ObservedObject var store = Store.shared
    @State private var filter = 0
    @State private var selected = Set<String>()
    // 书架点开直达内容（不经详情）：拉目录后全屏进
    // 阅读器/播放器并恢复上次进度；长按菜单进详情
    @State private var direct: DirectOpen?
    @State private var openingId: String?
    @State private var openError: String?
    // 目录预取任务（书架出现时后台拉前 8 本无缓存的）；
    // token 防旧任务收尾时误清新任务
    @State private var prefetchTask: Task<Void, Never>?
    @State private var prefetchToken = UUID()
    // 长按菜单「查看详情」：直接追加到 Root 的导航 path
    // （iOS 16 无 item 版导航目标 API；走 path 才能
    // 让 Root 顶栏胶囊按 path.isEmpty 隐藏，与书城进详情一致）
    @Binding var path: [Work]
    private var organizing: Bool { store.organizeShelf }

    struct DirectOpen: Identifiable {
        let work: Work
        let chapters: [Chapter]
        // start/position 随阅读进度同步更新（id 稳定不变）：
        // 锁屏后宿主重建层级时按最新章/位置重建阅读器，
        // 不跳回打开时的旧章
        var start: Chapter
        var position: Double
        var seconds: Double
        // 目录来自缓存时的年龄（秒）；nil=刚拉的新目录。
        // 阅读器据此后台刷新并回写新章/新集
        var cacheAge: TimeInterval? = nil
        var id: String { work.kind.rawValue + ":" + work.id }
    }

    private var items: [ShelfItem] {
        let all = store.sortedShelf
        switch filter {
        case 1: return all.filter { $0.percent > 0 && $0.percent < 0.999 }
        case 2: return all.filter { $0.percent == 0 }
        case 3: return all.filter { $0.percent >= 0.999 }
        case 4: return all.filter { $0.work.kind == .manga }
        case 5: return all.filter { $0.work.kind == .drama }
        default: return all
        }
    }

    // body 拆成独立子表达式：整条修饰链 + 无效参数曾让
    // 编译器类型检查超时（1.6.4 CI），拆分后各自推断
    private var filterChips: [String] {
        let shelf: [ShelfItem] = store.shelf
        let reading: Int = shelf.filter {
            $0.percent > 0 && $0.percent < 0.999
        }.count
        let unread: Int = shelf.filter { $0.percent == 0 }.count
        let finished: Int = shelf.filter {
            $0.percent >= 0.999
        }.count
        return ["全部 \(shelf.count)", "在读 \(reading)",
                "未读 \(unread)", "已读完 \(finished)",
                "漫画", "短剧"]
    }

    private var openErrorPresented: Binding<Bool> {
        Binding(get: { openError != nil },
                set: { if !$0 { openError = nil } })
    }

    @ViewBuilder
    private var shelfList: some View {
        if items.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "books.vertical")
                    .font(.largeTitle).foregroundColor(.secondary)
                Text("书架为空，去书城找书加入书架")
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 60)
        } else if store.settings.shelfGrid {
            LazyVGrid(columns: [GridItem(.adaptive(
                minimum: 100 * store.settings.cardScale), spacing: 14)],
                      spacing: 18) {
                ForEach(items) { item in
                    shelfCell(item)
                }
            }
            .padding(.horizontal, 16)
        } else {
            LazyVStack(spacing: 4) {
                ForEach(items) { item in
                    shelfCell(item)
                    Divider()
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var shelfScroll: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ChipRow(items: filterChips, selected: $filter)
                shelfList
            }
            .padding(.top, 8)
            .padding(.bottom, organizing ? 96 : 24)
        }
    }

    @ViewBuilder
    private var organizeBar: some View {
        if organizing {
            HStack(spacing: 16) {
                Button("完成") {
                    store.organizeShelf = false
                    selected = []
                }
                Spacer()
                Text("已选 \(selected.count) 本")
                    .font(.subheadline).foregroundColor(.secondary)
                Spacer()
                Button("删除所选", role: .destructive) {
                    store.removeFromShelf(selected)
                    selected = []
                    store.organizeShelf = false
                }
                .disabled(selected.isEmpty)
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .background(.ultraThinMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
    }

    private func directReader(_ d: DirectOpen) -> ReaderView {
        ReaderView(work: d.work, chapters: d.chapters,
                   start: d.start, startPosition: d.position,
                   startSeconds: d.seconds,
                   chaptersCacheAge: d.cacheAge,
                   onSessionChange: { ch, pos in
                       guard direct?.work.id == d.work.id
                       else { return }
                       direct?.start = ch
                       if d.work.kind == .drama {
                           direct?.seconds = pos
                       } else {
                           direct?.position = pos
                       }
                   })
    }

    var body: some View {
        shelfScroll
        // 前背景删除：不铺不透明白底，透出后面图片背景
        .background {
            BackgroundLayer(image: store.shelfBg,
                            veil: store.settings.veil)
                .ignoresSafeArea()
        }
        // 整理控制放页内底部悬浮条：导航栏隐藏，.toolbar 会被吞
        .overlay(alignment: .bottom) { organizeBar }
        .fullScreenCover(item: $direct) { d in
            directReader(d)
        }
        .alert("打开失败", isPresented: openErrorPresented) {
            Button("好", role: .cancel) {}
        } message: {
            Text(openError ?? "")
        }
        // 出现时后台预取前 8 本目录（点开秒开）；离开书架
        // 停预取，不跟书城/搜索抢签名核心
        .onAppear { startPrefetch() }
        .onDisappear {
            prefetchTask?.cancel()
            prefetchTask = nil
        }
    }

    private func startPrefetch() {
        guard prefetchTask == nil else { return }
        let works = store.sortedShelf
            .filter { !$0.work.id.hasPrefix("local:") }
            .prefix(8).map(\.work)
        guard !works.isEmpty else { return }
        let token = UUID()
        prefetchToken = token
        let task = Task(priority: .utility) {
            await API.prefetchChapters(works)
            if prefetchToken == token { prefetchTask = nil }
        }
        prefetchTask = task
        // 登记到 API：书架搜索（sheet 盖在书架上、书架不
        // disappear）时也能取消预取给搜索让路
        API.registerChapterPrefetch(task)
    }

    /// 点开直达：先查目录缓存，命中直接进内容（秒开，
    /// 后台刷新缓存）；无缓存才等接口（与详情页同一套），
    /// 拉到写缓存。定位上次章/集（id 优先，目录变动 id
    /// 对不上时按序号钳制，位置/秒数只在 id 对上时恢复）。
    @MainActor private func openDirect(_ item: ShelfItem) async {
        // 占锁在查缓存之前：缓存命中秒开原先不占锁，快速
        // 连点两本会串书（后点的覆盖先点的 direct）。
        // direct 非 nil（阅读器已呈现/呈现中）同样挡住
        guard openingId == nil, direct == nil else { return }
        openingId = item.id
        defer { openingId = nil }
        // 点开优先：停预取，不让它排在签名核心队列前面挡路
        // （正拉的若是这本，合并机制让本次直接等它的结果；
        // 拉的是别的书，取消传到在途任务直接跳过）
        prefetchTask?.cancel()
        prefetchTask = nil
        API.cancelChapterPrefetch()
        if let hit = API.cachedChapters(kind: item.work.kind,
                                        id: item.work.id) {
            presentDirect(item, chapters: hit.chapters,
                          cacheAge: hit.age)
            return
        }
        do {
            let chapters: [Chapter]
            do {
                chapters = try await API.fetchChapters(
                    kind: item.work.kind, id: item.work.id)
            } catch is CancellationError {
                // 兜底：coalesced 已挡住加入已取消 flight，
                // 但在途 op 内部（如签名核心取消标记跳过
                // 排队调用）仍可能以 CancellationError 收尾，
                // 而本次点开本身没被取消——不该弹「打开
                // 失败」。此时旧 flight 已被其 defer 清掉，
                // 自动重试一次即是全新拉取；再失败才报错。
                chapters = try await API.fetchChapters(
                    kind: item.work.kind, id: item.work.id)
            }
            presentDirect(item, chapters: chapters)
        } catch {
            openError = "\(error.localizedDescription)\n长按可进详情页重试"
        }
    }

    private func presentDirect(_ item: ShelfItem,
                               chapters: [Chapter],
                               cacheAge: TimeInterval? = nil) {
        guard let first = chapters.first else {
            openError = "目录为空，长按可进详情页重试"
            return
        }
        let matched = chapters.first { $0.id == item.chapterId }
        let start = matched ?? (item.chapterId.isEmpty
            ? first
            : chapters[min(max(item.chapterIndex, 0),
                           chapters.count - 1)])
        direct = DirectOpen(
            work: item.work, chapters: chapters, start: start,
            position: matched != nil ? item.position : 0,
            seconds: matched != nil ? item.playSeconds : 0,
            cacheAge: cacheAge)
    }

    @ViewBuilder
    private func shelfCell(_ item: ShelfItem) -> some View {
        if organizing {
            Button {
                if selected.contains(item.id) { selected.remove(item.id) }
                else { selected.insert(item.id) }
            } label: {
                ZStack(alignment: .topTrailing) {
                    if store.settings.shelfGrid {
                        WorkCard(work: item.work, percent: item.percent,
                                 showPercent: store.settings.showPercent)
                    } else {
                        WorkRow(work: item.work)
                    }
                    Image(systemName: selected.contains(item.id)
                          ? "checkmark.circle.fill" : "circle")
                        .foregroundColor(selected.contains(item.id) ? .accentColor : .secondary)
                        .background(Circle().fill(Color.white))
                        .padding(4)
                }
            }
            .buttonStyle(.plain)
        } else if item.work.id.hasPrefix("local:") {
            // 本地书阅读未支持，点开仍进详情占位页
            NavigationLink(value: item.work) {
                shelfCellLabel(item)
            }
            .buttonStyle(.plain)
            .contextMenu { shelfMenu(item) }
        } else {
            // 点开直达上次进度（小说阅读器/漫画/短剧播放器），
            // 不经详情页；详情入口在长按菜单
            Button {
                Task { await openDirect(item) }
            } label: {
                shelfCellLabel(item)
                    .overlay {
                        if openingId == item.id {
                            ProgressView()
                                .padding(10)
                                .background(.ultraThinMaterial,
                                            in: Circle())
                        }
                    }
            }
            .buttonStyle(.plain)
            // 不加 .disabled：禁用会让全书架变暗；防重复点
            // 靠 openDirect 的 openingId guard，被点那本
            // 有小圈提示
            .contextMenu { shelfMenu(item) }
        }
    }

    @ViewBuilder
    private func shelfCellLabel(_ item: ShelfItem) -> some View {
        if store.settings.shelfGrid {
            WorkCard(work: item.work, percent: item.percent,
                     showPercent: store.settings.showPercent)
        } else {
            WorkRow(work: item.work)
        }
    }

    /// 长按菜单：详情入口保留在这里（点开已改直达内容）
    @ViewBuilder
    private func shelfMenu(_ item: ShelfItem) -> some View {
        Button {
            path.append(item.work)
        } label: {
            Label("查看详情", systemImage: "info.circle")
        }
        Button("移出书架", role: .destructive) {
            store.removeFromShelf([item.id])
        }
    }
}

// MARK: 搜索（只搜小说，含热搜榜）
struct SearchView: View {
    @State private var keyword = ""
    @State private var authorMode = false
    @State private var results: [Work] = []
    @State private var hot: [(word: String, heat: String)] = []
    @State private var loading = false
    @State private var error: String?
    @State private var searched = false
    @State private var searchSeq = 0
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                        TextField(authorMode ? "输入作者名" : "输入书名", text: $keyword)
                            .submitLabel(.search)
                            .onSubmit { Task { await search() } }
                        if !keyword.isEmpty {
                            Button { keyword = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(Color.secondary.opacity(0.12), in: Capsule())
                    Button("搜索") { Task { await search() } }
                        .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 16)

                Picker("", selection: $authorMode) {
                    Text("搜书").tag(false)
                    Text("搜作者").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)

                if loading {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
                } else if let error {
                    LoadStateView(message: error) { Task { await search() } }
                } else if searched {
                    if results.isEmpty {
                        LoadStateView(message: "没有搜到，换个关键词试试")
                    } else {
                        LazyVStack(spacing: 4) {
                            ForEach(results) { w in
                                NavigationLink(value: w) { WorkRow(work: w) }
                                    .buttonStyle(.plain)
                                Divider()
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                } else {
                    Text("热搜榜").font(.title3.weight(.bold))
                        .padding(.horizontal, 16)
                    LazyVStack(spacing: 0) {
                        ForEach(Array(hot.enumerated()), id: \.offset) { i, h in
                            Button {
                                keyword = h.word
                                Task { await search() }
                            } label: {
                                HStack {
                                    Text("\(i + 1)")
                                        .font(.body.weight(.bold))
                                        .foregroundColor(i < 3 ? .orange : .secondary)
                                        .frame(width: 30, alignment: .leading)
                                    Text(h.word).foregroundColor(.primary)
                                    Spacer()
                                    Text(h.heat).font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Divider()
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.top, 12)
        }
        .navigationTitle("搜索小说")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: keyword) { kw in
            if kw.isEmpty { searched = false; error = nil; results = [] }
        }
        .task { if hot.isEmpty { hot = await API.hotSearch() } }
    }

    @MainActor private func search() async {
        let kw = keyword.trimmingCharacters(in: .whitespaces)
        guard !kw.isEmpty else { return }
        // 搜索优先：取消书架目录预取，不排在它后面等签名核心
        API.cancelChapterPrefetch()
        searchSeq += 1
        let seq = searchSeq
        loading = true; error = nil; searched = true
        do {
            let list = try await API.searchNovel(kw, authorMode: authorMode)
            // 慢的旧搜索不得覆盖新搜索结果
            guard seq == searchSeq else { return }
            results = list
        } catch {
            guard seq == searchSeq else { return }
            self.error = error.localizedDescription
            results = []
        }
        if seq == searchSeq { loading = false }
    }
}

// MARK: 详情
struct DetailView: View {
    @State var work: Work
    @ObservedObject var store = Store.shared
    @State private var chapters: [Chapter] = []
    @State private var loading = true
    @State private var error: String?
    // 阅读会话：id 稳定，chapter/position 随进度同步。
    // 原先直接用 Chapter 做 fullScreenCover item，锁屏
    // 重建按打开时的旧章恢复、切章改 item 又会重建封面
    struct ReadingSession: Identifiable {
        let id = UUID()
        var chapter: Chapter
        var position: Double = 0
        var seconds: Double = 0
    }
    @State private var reading: ReadingSession?
    private var isLocal: Bool { work.id.hasPrefix("local:") }

    var body: some View {
        Group {
            if work.kind == .drama {
                dramaBody
            } else {
                normalBody
            }
        }
        .toolbar(.visible, for: .navigationBar)
        .navigationTitle(work.title)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $reading) { session in
            ReaderView(work: work, chapters: chapters,
                       start: session.chapter,
                       startPosition: session.position,
                       startSeconds: session.seconds,
                       onSessionChange: { ch, pos in
                           reading?.chapter = ch
                           if work.kind == .drama {
                               reading?.seconds = pos
                           } else {
                               reading?.position = pos
                           }
                       })
        }
        .task { await load() }
    }

    private func startReading() {
        if let p = store.progress(for: work),
           let ch = chapters.first(where: { $0.id == p.chapterId }) {
            // 继续上次：章/集 + 章内位置/播放秒数一起恢复
            reading = ReadingSession(chapter: ch,
                                     position: p.position,
                                     seconds: p.playSeconds)
        } else if let first = chapters.first {
            reading = ReadingSession(chapter: first)
        }
    }

    /// 目录/选集点选：从该章/集开头开始，不套旧位置
    private func openChapter(_ ch: Chapter) {
        reading = ReadingSession(chapter: ch)
    }

    /// 目录定位目标：已读到的章/集（id 优先，目录变动
    /// id 对不上时按存的 index 近似）；没读过定位第一章
    private var tocTarget: Chapter? {
        if let p = store.progress(for: work), !p.chapterId.isEmpty {
            if let ch = chapters.first(where: { $0.id == p.chapterId }) {
                return ch
            }
            if chapters.indices.contains(p.chapterIndex) {
                return chapters[p.chapterIndex]
            }
        }
        return chapters.first
    }

    /// 打开详情目录自动滚到已读章/集并居中（lei 规格）；
    /// 未读过的书停在顶部看封面简介，不滚到第一章
    /// （第一章仍高亮打勾）。Lazy 列表长目录首帧未排版
    /// 完 scrollTo 可能落空/偏位，延时重试两次校准；
    /// 无动画直接到位
    private func locateToc(_ proxy: ScrollViewProxy) {
        guard let p = store.progress(for: work),
              !p.chapterId.isEmpty,
              let target = tocTarget else { return }
        let id = "toc-" + target.id
        for delay in [0.05, 0.3, 0.7] {
            DispatchQueue.main.asyncAfter(
                deadline: .now() + delay) {
                proxy.scrollTo(id, anchor: .center)
            }
        }
    }

    private func toggleShelf() {
        if store.isOnShelf(work) {
            store.removeFromShelf([work.kind.rawValue + ":" + work.id])
        } else {
            store.addToShelf(work)
        }
    }

    /// 短剧详情（lei 2026-12-21 规格）：上方封面，封面下
    /// 开始播放+加入书架，下面简介，再下面标签/状态等信息，
    /// 再下面集数；无整体毛玻璃，文字后半透明胶囊气泡。
    /// 内容宽度锁死屏宽-32，左右不溢出。
    private var dramaBody: some View {
        GeometryReader { geo in
            ZStack {
                CoverView(url: work.cover)
                    .frame(width: geo.size.width,
                           height: geo.size.height)
                    .blur(radius: 36)
                    .scaleEffect(1.25)
                    .overlay(Color.black.opacity(0.45))
                    .overlay(Color.white.opacity(0.08))
                    .clipped()
                    .ignoresSafeArea()
                ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        CoverView(url: work.cover)
                            .frame(width: 128, height: 171)
                            .cornerRadius(10)
                            .shadow(color: .black.opacity(0.35),
                                    radius: 10, y: 4)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 12)
                        Text(work.title)
                            .font(.title2.weight(.bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity,
                                   alignment: .center)
                            .multilineTextAlignment(.center)
                        // 从开始播放行往下：毛玻璃容器
                        VStack(alignment: .leading, spacing: 16) {
                            HStack(spacing: 12) {
                                Button { startReading() } label: {
                                    Label("开始播放",
                                          systemImage: "play.fill")
                                        .font(.headline)
                                        .foregroundColor(.black)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 13)
                                        .background(Color.white,
                                                    in: Capsule())
                                        .contentShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .disabled(chapters.isEmpty)
                                .opacity(chapters.isEmpty ? 0.5 : 1)
                                Button { toggleShelf() } label: {
                                    Label(store.isOnShelf(work)
                                          ? "已在书架" : "加入书架",
                                          systemImage: store
                                              .isOnShelf(work)
                                              ? "checkmark" : "plus")
                                        .font(.subheadline
                                            .weight(.medium))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 18)
                                        .padding(.vertical, 13)
                                        .background(
                                            Color.white.opacity(0.18),
                                            in: Capsule())
                                        .overlay(Capsule().stroke(
                                            Color.white.opacity(0.35),
                                            lineWidth: 0.5))
                                        .contentShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                            if !work.intro.isEmpty {
                                Text(work.intro)
                                    .font(.body)
                                    .foregroundColor(
                                        .white.opacity(0.92))
                                    .frame(maxWidth: .infinity,
                                           alignment: .leading)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 12)
                                    .background(
                                        Color.white.opacity(0.14),
                                        in: RoundedRectangle(
                                            cornerRadius: 16))
                            }
                            // 标签/状态等信息：文字后半透明胶囊气泡
                            VStack(alignment: .leading, spacing: 10) {
                                infoRow("标签", Self.tagValues(
                                    work.category))
                                infoRow("状态", [
                                    work.finished ? "已完结" : "连载中",
                                    chapters.isEmpty
                                        ? "" : "共 \(chapters.count) 集",
                                ].filter { !$0.isEmpty })
                                if !work.author.isEmpty {
                                    infoRow("作者", [work.author])
                                }
                                if !work.score.isEmpty {
                                    infoRow("评分", ["\(work.score) 分"])
                                }
                                if !work.extra.isEmpty {
                                    infoRow("热度", [work.extra])
                                }
                            }
                            Text("选集")
                                .font(.headline)
                                .foregroundColor(.white)
                            if loading {
                                ProgressView().tint(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 30)
                            } else if let error {
                                VStack(spacing: 12) {
                                    Text(error)
                                        .foregroundColor(
                                            .white.opacity(0.85))
                                        .multilineTextAlignment(
                                            .center)
                                    Button("重试") {
                                        Task { await load() }
                                    }
                                    .buttonStyle(.borderedProminent)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 30)
                            } else {
                                LazyVGrid(columns: Array(
                                    repeating: GridItem(
                                        .flexible(), spacing: 10),
                                    count: 4), spacing: 10) {
                                    ForEach(chapters) { ch in
                                        let isTarget =
                                            ch.id == tocTarget?.id
                                        Button { openChapter(ch) } label: {
                                            Text(ch.title)
                                                .font(.subheadline
                                                    .weight(isTarget
                                                        ? .bold : .regular))
                                                .foregroundColor(isTarget
                                                    ? .black : .white)
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.7)
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 10)
                                                .background(
                                                    Color.white.opacity(
                                                        isTarget
                                                            ? 0.85 : 0.16),
                                                    in: RoundedRectangle(
                                                        cornerRadius: 8))
                                                .overlay(alignment:
                                                    .topTrailing) {
                                                    if isTarget {
                                                        Image(systemName:
                                                            "checkmark")
                                                            .font(.caption2
                                                                .weight(
                                                                    .bold))
                                                            .foregroundColor(
                                                                .blue)
                                                            .padding(3)
                                                    }
                                                }
                                                .contentShape(
                                                    RoundedRectangle(
                                                        cornerRadius: 8))
                                        }
                                        .buttonStyle(.plain)
                                        .id("toc-" + ch.id)
                                    }
                                }
                            }
                        }
                        // 开始播放以下整体毛玻璃已删除（lei），
                        // 只保留简介/信息/选集各自的胶囊气泡
                    }
                    .padding(.horizontal, 16)
                    // 底部留宿主 tab 栏高度，背景连续铺满不露白块
                    .padding(.bottom, 110)
                    .frame(width: geo.size.width)
                }
                .onChange(of: loading) { isLoading in
                    if !isLoading { locateToc(proxy) }
                }
                }
            }
        }
        .toolbarColorScheme(.dark, for: .navigationBar)
        // 毛玻璃容器固定深色：浅色模式下 material 变白透，
        // 白字压上去看不清
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea(.container, edges: .bottom)
    }

    /// 标签串切分：逗号/顿号/斜杠/竖线/空格都算分隔符，
    /// 去空白去重，避免整串长文本成单个超宽气泡溢出
    static func tagValues(_ raw: String) -> [String] {
        var seen = Set<String>()
        return raw
            .components(separatedBy: CharacterSet(
                charactersIn: ",，、/|· \t"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// 信息行：左标签名 + 右半透明胶囊气泡（自动换行不溢出）
    @ViewBuilder
    private func infoRow(_ label: String, _ values: [String]) -> some View {
        if !values.isEmpty {
            HStack(alignment: .top, spacing: 10) {
                Text(label)
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.75))
                    .frame(width: 36, alignment: .leading)
                    .padding(.top, 5)
                FlowLayout(spacing: 8) {
                    ForEach(values, id: \.self) { v in
                        Text(v)
                            .font(.subheadline)
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.16),
                                        in: Capsule())
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var normalBody: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 14) {
                    CoverView(url: work.cover)
                        .frame(width: 104, height: 139)
                        .cornerRadius(8)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(work.title).font(.title3.weight(.bold))
                        if !work.author.isEmpty {
                            Text(work.author).foregroundColor(.secondary)
                        }
                        Text([work.category,
                              work.score.isEmpty ? "" : "\(work.score) 分",
                              isLocal ? "" : (work.finished ? "已完结" : "连载中"),
                              work.wordCount > 0 ? "\(work.wordCount / 10000)万字" : ""]
                            .filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption).foregroundColor(.secondary)
                        if !chapters.isEmpty {
                            Text(work.kind == .drama ? "共 \(chapters.count) 集"
                                 : "共 \(chapters.count) 章")
                                .font(.caption).foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                }
                HStack(spacing: 12) {
                    Button { startReading() } label: {
                        Label(work.kind == .drama ? "开始播放" : "开始阅读",
                              systemImage: work.kind == .drama ? "play.fill" : "book.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(chapters.isEmpty)
                    Button { toggleShelf() } label: {
                        Label(store.isOnShelf(work) ? "已在书架" : "加入书架",
                              systemImage: store.isOnShelf(work) ? "checkmark" : "plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                if !work.intro.isEmpty {
                    Text(work.intro).font(.body).foregroundColor(.primary)
                }
                if isLocal {
                    LoadStateView(message: "本地书阅读后续版本支持")
                } else {
                Text(work.kind == .drama ? "选集" : "目录")
                    .font(.headline)
                if loading {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 30)
                } else if let error {
                    LoadStateView(message: error) { Task { await load() } }
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(chapters) { ch in
                            let isTarget = ch.id == tocTarget?.id
                            Button { openChapter(ch) } label: {
                                HStack {
                                    Text(ch.title).lineLimit(1)
                                        .fontWeight(isTarget
                                            ? .semibold : .regular)
                                        .foregroundColor(isTarget
                                            ? .accentColor : .primary)
                                    Spacer()
                                    if isTarget {
                                        Image(systemName: "checkmark")
                                            .foregroundColor(
                                                .accentColor)
                                    }
                                }
                                .padding(.vertical, 10)
                                .padding(.horizontal, 8)
                                .background(isTarget
                                    ? Color.accentColor.opacity(0.10)
                                    : Color.clear,
                                    in: RoundedRectangle(
                                        cornerRadius: 8))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id("toc-" + ch.id)
                            Divider()
                        }
                    }
                }
                }
            }
            .padding(16)
        }
        .onChange(of: loading) { isLoading in
            if !isLoading { locateToc(proxy) }
        }
        }
    }

    @MainActor private func load() async {
        // 本地导入书不调接口，直接占位
        if isLocal { loading = false; error = nil; chapters = []; return }
        loading = true; error = nil
        do {
            if work.kind == .novel {
                if let detail = try? await API.novelDetail(work.id) {
                    work = detail
                }
                chapters = try await API.novelChapters(work.id)
            } else if work.kind == .drama {
                // 核心 detail 分集（Chapter id=vid）+ 详情字段回填
                // （简介/标签/状态等，列表条目没带的从 detail 补）
                let r = try await API.dramaDetail(seriesId: work.id)
                chapters = r.chapters
                if let d = r.work {
                    if work.intro.isEmpty { work.intro = d.intro }
                    if work.category.isEmpty {
                        work.category = d.category
                    }
                    if work.author.isEmpty { work.author = d.author }
                    if work.score.isEmpty { work.score = d.score }
                    if work.extra.isEmpty { work.extra = d.extra }
                    if work.cover.isEmpty { work.cover = d.cover }
                    if d.finished { work.finished = true }
                }
            } else {
                chapters = try await API.appDirectory(bookId: work.id, kind: work.kind)
            }
        } catch {
            self.error = error.localizedDescription
        }
        // 详情拉到的目录喂缓存，书架点开同书秒开
        if !chapters.isEmpty {
            API.storeChapters(kind: work.kind, id: work.id, chapters)
        }
        loading = false
    }
}

// MARK: 流式布局（胶囊气泡自动换行，iOS 16 Layout）
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews,
                      cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for sub in subviews {
            let ideal = sub.sizeThatFits(.unspecified)
            // 单个子视图超宽时限宽（内部文字截断），不溢出容器
            let size = CGSize(width: min(ideal.width, maxWidth),
                              height: ideal.height)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth == .infinity ? x : maxWidth,
                      height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for sub in subviews {
            let ideal = sub.sizeThatFits(.unspecified)
            let size = CGSize(
                width: min(ideal.width, bounds.width),
                height: ideal.height)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
