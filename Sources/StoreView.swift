import SwiftUI

// MARK: 分类标签（官方二级标签全表，lei 2026-12-21 截图原文录入）
struct TagGroup {
    let name: String
    let tags: [String]
}

enum CategoryTags {
    /// 小说（男生）：热门标签/主题/角色/情节
    static let novel: [TagGroup] = [
        TagGroup(name: "热门标签", tags: [
            "无限流", "都市高武", "规则怪谈", "都市异能", "玄幻", "第四天灾",
            "悬疑脑洞", "末日求生", "悬疑灵异", "末世", "克苏鲁", "副本",
            "都市脑洞", "动漫衍生", "多女主", "游戏体育", "都市", "网游",
            "东方玄幻", "玄幻脑洞", "轻小说",
        ]),
        TagGroup(name: "主题", tags: [
            "东方仙侠", "悬疑", "搞笑轻松", "灵气复苏", "异能", "游戏动漫",
            "都市生活", "高武世界", "异世大陆", "天灾", "西方奇幻", "武侠",
            "都市种田", "宝可梦", "赛博朋克", "历史古代", "综漫", "影视小说",
            "古代", "架空", "男频衍生", "国运", "开局", "综影视",
            "都市日常", "抗战谍战", "历史脑洞", "仕途", "断层", "清朝",
        ]),
        TagGroup(name: "角色", tags: [
            "群像", "反派", "无女主", "扮猪吃虎", "腹黑", "单女主",
            "女帝", "游戏主播", "特种兵", "校花", "天才", "大佬",
            "皇帝", "全能", "大小姐", "神探", "神医", "贵族",
            "特工", "学霸", "奶爸", "战神赘婿", "赘婿",
        ]),
        TagGroup(name: "情节", tags: [
            "修仙", "惊悚游戏", "系统", "灵异", "诸天万界", "仙侠",
            "斩神", "无脑爽", "废土", "盗墓", "推理", "求生",
            "山海经", "重生", "火影", "三国", "星际", "黑化",
            "双系统", "宠物", "奥特同人", "风水秘术", "卡牌", "电竞",
            "无敌", "二次元", "传统玄幻", "穿越", "捉鬼", "升级流",
        ]),
    ]

    /// 短剧：情节/主题/背景/角色
    static let drama: [TagGroup] = [
        TagGroup(name: "情节", tags: [
            "都市爱情", "都市日常", "女性成长", "都市脑洞", "家庭伦理", "奇幻脑洞",
            "剧情", "奇幻爱情", "都市玄幻", "古风爱情", "玄幻仙侠", "青春",
            "种田经营", "年代爱情", "历史古代", "无敌神医", "悬疑推理", "志怪",
            "民国爱情", "悬疑情感", "婚姻生活", "乡村爱情", "仙侠爱情", "搞笑轻松",
            "刑侦破案", "抗战谍战", "江湖武侠", "民国传奇", "动作", "体育竞技",
        ]),
        TagGroup(name: "主题", tags: [
            "马甲", "日久生情", "系统", "亲情", "反转", "先婚后爱",
            "家长里短", "闪婚", "暗恋成真", "穿书", "破镜重圆", "追妻",
            "异能", "传承觉醒", "意难平", "喜剧", "欢喜冤家", "奇幻",
            "甜蜜", "读心术", "天下无敌", "青梅竹马", "玄学",
            "一见钟情", "灰姑娘", "替嫁", "双向奔赴", "直播", "前世今生",
        ]),
        TagGroup(name: "背景", tags: [
            "现代", "都市", "乡村", "古代", "年代", "架空",
            "职场", "民国", "校园", "宫廷", "星光", "异界",
            "方言", "末世", "朝堂", "史诗奇幻", "幻想空间", "荒岛",
            "海岛",
        ]),
        TagGroup(name: "角色", tags: [
            "大男主", "大女主", "女强", "萌宝", "群像", "小人物",
            "医生", "古灵精怪", "强强联合", "王爷", "神医", "皇帝",
            "婆媳", "王妃", "业界精英", "天才", "福宝", "另辟蹊径",
            "太子", "女帝", "律师", "公主", "反转", "常胜",
            "皇后", "替身", "萌宠", "乖乖女", "世子", "皇子",
        ]),
    ]

    /// 漫画：幻想/古风/恋爱/日常/小说漫改/悬疑灵异/真人漫
    static let manga: [TagGroup] = [
        TagGroup(name: "幻想", tags: [
            "玄幻", "系统", "重生", "穿越", "末世", "无限流",
            "星际", "异能", "都市脑洞", "西幻", "开挂", "妖怪",
        ]),
        TagGroup(name: "古风", tags: [
            "全部", "公主", "宫斗宅斗", "医术", "武侠仙侠", "王公贵族",
            "虐恋情深",
        ]),
        TagGroup(name: "恋爱", tags: [
            "全部", "替身", "校园", "萌宝", "娱乐圈", "甜宠",
            "职场", "逆袭", "豪门总裁", "大女主", "现言", "男神",
        ]),
        TagGroup(name: "日常", tags: [
            "种田", "美食", "都市日常", "历史百科", "治愈/萌系", "搞笑轻松",
            "正能量", "剧情",
        ]),
        TagGroup(name: "小说漫改", tags: ["影视"]),
        TagGroup(name: "悬疑灵异", tags: ["全部", "推理", "恐怖"]),
        TagGroup(name: "真人漫", tags: ["真人漫"]),
    ]

    static func groups(for kind: WorkKind) -> [TagGroup] {
        switch kind {
        case .novel: return novel
        case .drama: return drama
        case .manga: return manga
        }
    }
}

/// 分类按钮（网格图标）：放一级/二级分类行最右边，
/// 点开底部面板三列分类。
struct CategoryGridButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "square.grid.3x3")
                .font(.system(size: 17, weight: .medium))
                .frame(width: 36, height: 34)
                .background(Color.secondary.opacity(0.12), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("分类")
    }
}

/// 底部三列分类面板：从屏幕中下方弹出（medium/large），
/// 按一级分组标题 + 三列标签网格，点标签即选并关闭。
struct CategorySheet: View {
    let title: String
    let groups: [TagGroup]
    let selected: String
    /// 选中项所在一级下标：同名标签（如漫画三组「全部」、
    /// 短剧主题/角色都有「反转」）只高亮当前一级那一个
    var selectedGroup: Int = 0
    let onPick: (Int, String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(Array(groups.enumerated()), id: \.offset) { gi, g in
                        VStack(alignment: .leading, spacing: 10) {
                            if groups.count > 1 || !g.name.isEmpty {
                                Text(g.name).font(.headline)
                            }
                            LazyVGrid(columns: Array(
                                repeating: GridItem(.flexible(), spacing: 10),
                                count: 3), spacing: 10) {
                                ForEach(g.tags, id: \.self) { tag in
                                    Button {
                                        onPick(gi, tag)
                                        dismiss()
                                    } label: {
                                        Text(tag)
                                            .font(.system(
                                                size: 14,
                                                weight: selected == tag && selectedGroup == gi
                                                    ? .semibold : .regular))
                                            .foregroundColor(
                                                selected == tag && selectedGroup == gi
                                                    ? .orange : .primary)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.75)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 11)
                                            .background(
                                                selected == tag && selectedGroup == gi
                                                    ? Color.orange.opacity(0.14)
                                                    : Color.secondary
                                                        .opacity(0.12),
                                                in: RoundedRectangle(
                                                    cornerRadius: 8))
                                            .contentShape(RoundedRectangle(
                                                cornerRadius: 8))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

/// 书城（lei 2026-12-21 规格，三版块统一）：
/// 导航条下一行 = 小说/短剧/漫画循环切换按钮 + 二级分类胶囊
/// （横向滚动）+ 最右分类按钮（一级分类行删除，一级切换在
/// 分类面板里）；
/// 下一行 = 横版搜索框（搜当前版块）；
/// 下面 = 对应二级分类的内容。分类按钮点开底部三列面板。
/// 图册/列表切换与刷新在导航栏（RootView）。
struct StoreView: View {
    @ObservedObject var store = Store.shared
    @Binding var kind: WorkKind
    let refreshToken: Int

    private var grid: Binding<Bool> {
        Binding(
            get: {
                switch kind {
                case .novel: return store.settings.storeGridNovel
                case .drama: return store.settings.storeGridDrama
                case .manga: return store.settings.storeGridManga
                }
            },
            set: { value in
                switch kind {
                case .novel: store.settings.storeGridNovel = value
                case .drama: store.settings.storeGridDrama = value
                case .manga: store.settings.storeGridManga = value
                }
                store.saveSettings()
            })
    }

    var body: some View {
        // .id(kind)：三版块同为 CategoryStoreView，不加 id 会复用
        // @State 把上一版块的分类/列表带过来且 .task 不重跑；
        // 各版块状态靠切换时重新加载（默认一级第一个标签）
        CategoryStoreView(kind: kind, grid: grid,
                          refreshToken: refreshToken,
                          onSwitchKind: {
                              withAnimation(.easeInOut(duration: 0.18)) {
                                  switch kind {
                                  case .novel: kind = .drama
                                  case .drama: kind = .manga
                                  case .manga: kind = .novel
                                  }
                              }
                          })
            .id(kind.rawValue)
    }
}

// MARK: 单版块分类页（二级行 / 搜索行 / 内容）
struct CategoryStoreView: View {
    @ObservedObject var store = Store.shared
    let kind: WorkKind
    @Binding var grid: Bool
    let refreshToken: Int
    let onSwitchKind: () -> Void

    @State private var groupIndex = 0
    @State private var selectedTag: String?
    @State private var keyword = ""
    @State private var searching = false
    @State private var works: [Work] = []
    @State private var loading = false
    @State private var error: String?
    @State private var showTagSheet = false
    // 请求序号：连点标签/搜索时慢请求后完成不得覆盖新选择
    @State private var loadSeq = 0
    // 下拉加载更多：已加载批数 / 是否还有更多 / 加载中
    @State private var loadedPage = 0
    @State private var hasMore = true
    @State private var loadingMore = false
    // 渐进显示：第一批已出、后台还在补量
    @State private var supplementing = false
    // 当前聚合任务：连点标签/搜索取消上一轮，聚合在波次/
    // 分页边界停下，不往签名串行队列继续塞请求
    @State private var activeTask: Task<Void, Never>?
    @FocusState private var searchFocused: Bool

    private var groups: [TagGroup] { CategoryTags.groups(for: kind) }
    private var group: TagGroup {
        groups[min(groupIndex, groups.count - 1)]
    }
    /// 默认选中当前一级的第一个二级标签
    private var effectiveTag: String {
        if let selectedTag, group.tags.contains(selectedTag) {
            return selectedTag
        }
        return group.tags.first ?? ""
    }
    /// 「全部」按所属一级名搜（如古风全部→搜「古风」）
    private var effectiveQuery: String {
        effectiveTag == "全部" ? group.name : effectiveTag
    }

    var body: some View {
        VStack(spacing: 0) {
            // 第一行：切换按钮 + 二级分类 + 最右分类按钮
            // （一级分类行已删除，一级切换在分类面板里）
            HStack(spacing: 8) {
                Button(action: onSwitchKind) {
                    Text("\(kind.title) ⇄")
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Color.accentColor, in: Capsule())
                        .foregroundColor(.white)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("当前\(kind.title)，点按切换")

                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(group.tags, id: \.self) { tag in
                                capsule(tag, active: effectiveTag == tag
                                        && !searching) {
                                    pickTag(tag)
                                }
                                .id("tag-\(tag)")
                            }
                        }
                    }
                    .onChange(of: effectiveTag) { tag in
                        withAnimation {
                            proxy.scrollTo("tag-\(tag)", anchor: .center)
                        }
                    }
                    .onChange(of: groupIndex) { _ in
                        withAnimation {
                            proxy.scrollTo("tag-\(effectiveTag)",
                                           anchor: .center)
                        }
                    }
                }
                CategoryGridButton { showTagSheet = true }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            // 第二行：横版搜索框
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                    TextField("搜索\(kind.title)", text: $keyword)
                        .submitLabel(.search)
                        .focused($searchFocused)
                        .onSubmit { submitSearch() }
                    if !keyword.isEmpty {
                        Button { keyword = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(Color.secondary.opacity(0.12), in: Capsule())
                Button("搜索") { submitSearch() }
                    .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)

            // 内容
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if loading {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 50)
                    } else if let error {
                        LoadStateView(message: error) {
                            run { await reload() }
                        }
                    } else if works.isEmpty {
                        LoadStateView(message: searching
                                      ? "没有搜到，换个关键词试试"
                                      : "暂无内容，下拉刷新试试") {
                            run { await reload() }
                        }
                    } else {
                        HStack(spacing: 6) {
                            Text(searching
                                 ? "搜索 · \(works.count) 条结果"
                                 : "\(group.name) · \(effectiveTag) · \(works.count)条")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                            if supplementing {
                                ProgressView()
                                    .controlSize(.small)
                                Text("补量中")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.horizontal, 16)
                        WorkListView(works: works, grid: $grid)
                        if !searching && hasMore && !supplementing {
                            Button {
                                startLoadMore()
                            } label: {
                                if loadingMore {
                                    ProgressView()
                                } else {
                                    Text("加载更多")
                                        .font(.subheadline)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .onAppear {
                                startLoadMore()
                            }
                        }
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
            .refreshable { await reload(cancelActive: true) }
        }
        // 前背景删除：不铺不透明白底，透出后面图片背景
        .background {
            BackgroundLayer(image: store.shelfBg,
                            veil: store.settings.veil)
                .ignoresSafeArea()
        }
        .task { if works.isEmpty { run { await load() } } }
        .onChange(of: keyword) { value in
            if value.isEmpty && searching {
                searching = false
                run { await load() }
            }
        }
        .onChange(of: refreshToken) { _ in run { await reload() } }
        .sheet(isPresented: $showTagSheet) {
            CategorySheet(title: "\(kind.title)分类",
                          groups: groups,
                          selected: effectiveTag,
                          selectedGroup: groupIndex) { gi, tag in
                groupIndex = gi
                pickTag(tag)
            }
        }
    }

    private func capsule(_ title: String, active: Bool,
                         action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.system(size: 14,
                          weight: active ? .semibold : .medium))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(active ? Color.accentColor.opacity(0.18)
                        : Color.secondary.opacity(0.12),
                        in: Capsule())
            .contentShape(Capsule())
            .foregroundColor(active ? .accentColor : .primary)
            .buttonStyle(.plain)
    }

    private func pickTag(_ tag: String) {
        searchFocused = false
        selectedTag = tag
        searching = false
        keyword = ""
        run { await load() }
    }

    /// 启动一轮聚合并取消上一轮（下拉刷新不走这里，
    /// 它要等聚合完成才收起刷新指示）
    private func run(_ op: @escaping @MainActor () async -> Void) {
        activeTask?.cancel()
        activeTask = Task { await op() }
    }

    /// 空关键词点搜索/回车直接忽略：不能走 run 先把正在
    /// 补量的聚合任务取消掉再发现关键词为空
    private func submitSearch() {
        guard !keyword.trimmingCharacters(in: .whitespaces).isEmpty
        else { return }
        run { await search() }
    }

    /// 加载更多不走 run：onAppear 自动触发与点按会重复进来，
    /// run 会把正在跑的 loadMore 自己取消掉，随后被判到底。
    /// 已在加载直接忽略（不取消）；新任务接管 activeTask，
    /// 之后切标签/搜索仍能取消它。
    private func startLoadMore() {
        guard !loadingMore else { return }
        activeTask = Task { await loadMore() }
    }

    /// 刷新（下拉/刷新按钮/重试）：绕过缓存重新聚合，
    /// 已有列表保留显示、后台补量替换，不闪白
    @MainActor private func reload(cancelActive: Bool = false) async {
        if cancelActive { activeTask?.cancel() }
        if searching {
            await search(force: true, keepWorks: true)
        } else {
            await load(force: true, keepWorks: true)
        }
    }

    @MainActor private func load(force: Bool = false,
                                 keepWorks: Bool = false) async {
        // 书城前台加载优先：取消书架目录预取让路
        API.cancelChapterPrefetch()
        loadSeq += 1
        let seq = loadSeq
        error = nil
        supplementing = true
        loadingMore = false
        hasMore = false
        loadedPage = 0
        if !keepWorks {
            works = []
            loading = true
        }
        // 渐进流：缓存/第一批先显示，后台补量逐批追加
        for await update in API.tagWorksStream(
            kind: kind, group: group.name, tag: effectiveTag,
            forceRefresh: force) {
            guard seq == loadSeq else { break }
            if let message = update.error {
                if works.isEmpty { error = message }
            } else if !update.works.isEmpty || update.finished {
                works = update.works
            }
            if !works.isEmpty { loading = false }
            if update.finished {
                hasMore = error == nil && works.count >= 20
            }
        }
        if seq == loadSeq {
            loading = false
            supplementing = false
        }
    }

    @MainActor private func search(force: Bool = false,
                                   keepWorks: Bool = false) async {
        let kw = keyword.trimmingCharacters(in: .whitespaces)
        guard !kw.isEmpty else { return }
        API.cancelChapterPrefetch()
        searchFocused = false
        loadSeq += 1
        let seq = loadSeq
        searching = true
        error = nil
        supplementing = true
        loadingMore = false
        hasMore = false
        if !keepWorks {
            works = []
            loading = true
        }
        for await update in API.searchStream(
            kind: kind, keyword: kw, forceRefresh: force) {
            guard seq == loadSeq else { break }
            if let message = update.error {
                if works.isEmpty { error = message }
            } else if !update.works.isEmpty || update.finished {
                works = update.works
            }
            if !works.isEmpty { loading = false }
        }
        if seq == loadSeq {
            loading = false
            supplementing = false
        }
    }

    /// 下拉加载更多：聚合下一批（更深分页，结果同样走缓存），
    /// 去重追加；无新增即判定到底。
    @MainActor private func loadMore() async {
        guard !searching, hasMore, !loadingMore, !loading,
              !supplementing else {
            return
        }
        loadingMore = true
        let seq = loadSeq
        let next = loadedPage + 1
        let list = try? await API.tagWorks(kind: kind,
                                           group: group.name,
                                           tag: effectiveTag,
                                           page: next)
        // 被取消（切标签/刷新）或代次已换：不判到底、不追加，
        // 取消返回的半成品快照不能当「无新增」
        if seq == loadSeq, !Task.isCancelled {
            if let list {
                var seen = Set(works.map(\.id))
                let fresh = list.filter { seen.insert($0.id).inserted }
                if fresh.isEmpty {
                    hasMore = false
                } else {
                    works.append(contentsOf: fresh)
                    loadedPage = next
                    hasMore = fresh.count >= 10
                }
            } else {
                hasMore = false
            }
        }
        if seq == loadSeq { loadingMore = false }
    }
}
