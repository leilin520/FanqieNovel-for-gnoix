import SwiftUI

// MARK: 分类标签面板（官方样式：左一级列 + 右三列标签网格）
struct TagGroup {
    let name: String
    let tags: [String]
}

/// 面板固定高度约 340，左右各自内部滚动；左列选中橙色+下划线，
/// 右网格灰底圆角标签，选中橙字浅橙底。
struct CategoryTagPanel: View {
    let groups: [TagGroup]
    @Binding var groupIndex: Int
    let selectedTag: String
    let onPick: (String) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 4) {
                    ForEach(Array(groups.enumerated()), id: \.offset) { i, g in
                        Button { groupIndex = i } label: {
                            VStack(spacing: 5) {
                                Text(g.name)
                                    .font(.system(size: 15,
                                                  weight: groupIndex == i
                                                      ? .semibold : .regular))
                                    .foregroundColor(groupIndex == i
                                                     ? .orange : .primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                Capsule()
                                    .fill(groupIndex == i
                                          ? Color.orange : Color.clear)
                                    .frame(width: 26, height: 3)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 8)
            }
            .frame(width: 86)

            Divider()

            ScrollView(showsIndicators: false) {
                LazyVGrid(columns: Array(
                    repeating: GridItem(.flexible(), spacing: 10), count: 3),
                          spacing: 10) {
                    ForEach(groups[groupIndex].tags, id: \.self) { tag in
                        Button { onPick(tag) } label: {
                            Text(tag)
                                .font(.system(size: 14,
                                              weight: selectedTag == tag
                                                  ? .semibold : .regular))
                                .foregroundColor(selectedTag == tag
                                                 ? .orange : .primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(selectedTag == tag
                                            ? Color.orange.opacity(0.14)
                                            : Color.secondary.opacity(0.12),
                                            in: RoundedRectangle(cornerRadius: 8))
                                .contentShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
            }
        }
        .frame(height: 340)
        .background(Color.secondary.opacity(0.06),
                    in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 16)
    }
}

/// 官方分类标签（一级与标签按 lei 截图，缺的自拟官方风）
enum CategoryTags {
    static let novel: [TagGroup] = [
        TagGroup(name: "热门标签", tags: [
            "无限流", "规则怪谈", "玄幻", "仙侠", "末日求生", "第四天灾",
            "悬疑脑洞", "悬疑灵异", "末世", "副本", "都市高武", "都市异能",
            "惊悚游戏", "灵异", "玄幻脑洞", "多女主", "游戏体育", "动漫衍生",
            "都市", "都市脑洞", "求生",
        ]),
        TagGroup(name: "主题", tags: [
            "东方仙侠", "东方玄幻", "悬疑", "搞笑轻松", "游戏动漫", "都市生活",
            "异能", "克苏鲁", "灵气复苏", "异世大陆", "天灾", "历史古代",
            "古代", "武侠", "轻小说", "高武世界", "西方奇幻", "都市种田",
            "宝可梦", "架空", "赛博朋克", "综漫", "历史脑洞", "国运",
            "男频衍生", "都市日常", "开局", "影视小说", "综影视", "抗战谍战",
        ]),
        TagGroup(name: "角色", tags: [
            "无女主", "单女主", "多女主", "女帝", "奶爸", "赘婿",
            "神医", "兵王", "废柴", "天才", "反派", "系统",
            "召唤师", "御兽师", "学霸", "厨神", "剑仙", "皇子",
        ]),
        TagGroup(name: "情节", tags: [
            "重生", "穿越", "退婚", "打脸", "扮猪吃虎", "升级流",
            "种田", "经商", "复仇", "探险", "争霸", "救世",
            "签到", "抽奖", "无敌流", "幕后流", "经营", "逃亡",
        ]),
    ]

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
            "甜宠", "读心术", "天下无敌",
        ]),
        TagGroup(name: "背景", tags: [
            "都市", "农村", "古代", "民国", "年代", "校园",
            "职场", "豪门", "宫廷", "江湖", "军营", "医院",
            "乡村", "异世界", "末世",
        ]),
        TagGroup(name: "角色", tags: [
            "总裁", "灰姑娘", "赘婿", "神医", "战神", "兵王",
            "女帝", "王爷", "太子", "奶爸", "宝妈", "律师",
            "医生", "教师", "农民",
        ]),
    ]

    static let manga: [TagGroup] = [
        TagGroup(name: "幻想", tags: [
            "玄幻", "系统", "重生", "穿越", "末世", "无限流",
            "星际", "异能", "都市脑洞", "西幻", "开挂", "妖怪",
        ]),
        TagGroup(name: "古风", tags: [
            "全部", "公主", "宫斗宅斗", "医术", "武侠仙侠", "王公贵族", "虐恋情深",
        ]),
        TagGroup(name: "恋爱", tags: [
            "全部", "替身", "校园", "萌宝", "娱乐圈", "甜宠",
            "职场", "逆袭", "豪门总裁", "大女主", "现言", "男神",
        ]),
        TagGroup(name: "日常", tags: [
            "种田", "美食", "都市日常", "历史百科", "治愈/萌系", "搞笑轻松",
            "正能量", "剧情",
        ]),
        TagGroup(name: "小说漫改", tags: [
            "全部", "玄幻", "都市", "仙侠", "言情", "悬疑",
            "历史", "科幻", "武侠", "校园", "热血", "逆袭",
        ]),
        TagGroup(name: "悬疑灵异", tags: [
            "全部", "悬疑", "灵异", "恐怖", "惊悚", "推理",
            "探险", "盗墓", "怪谈", "末世", "丧尸", "克苏鲁",
        ]),
        TagGroup(name: "真人漫", tags: [
            "全部", "都市", "恋爱", "豪门", "职场", "校园",
            "古风", "悬疑", "逆袭", "甜宠", "家庭", "年代",
        ]),
    ]
}

/// 分类按钮（网格图标）：放在一级/二级分类行末尾，
/// 点开底部面板三列分类（参考己阅发现页红圈样式）。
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
    let onPick: (Int, String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(Array(groups.enumerated()), id: \.offset) { gi, g in
                        VStack(alignment: .leading, spacing: 10) {
                            if groups.count > 1 || !g.name.isEmpty {
                                Text(g.name)
                                    .font(.headline)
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
                                                weight: selected == tag
                                                    ? .semibold : .regular))
                                            .foregroundColor(
                                                selected == tag
                                                    ? .orange : .primary)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.75)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 11)
                                            .background(
                                                selected == tag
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

/// 书城（lei 规格）：
/// 第一行：小说/短剧/漫画做成一个按钮，点一下循环切换
/// （显示当前，如「小说 ⇄」，放原小说按钮位置）；其后胶囊气泡：
/// 小说版 排行榜/分类发现/猜你喜欢，短剧版 筛选/排行榜/新剧，
/// 漫画版 排行榜/分类/热门推荐。图册/列表切换与刷新在导航栏
/// （RootView），kind 与 refreshToken 由 RootView 传入。
/// 第二行：小说版 推荐/小说/经典胶囊气泡；短剧/漫画版搜索框+搜索按钮。
/// 各 kind 的 section 状态在这里持有，切换 kind 不丢各自位置。
struct StoreView: View {
    @ObservedObject var store = Store.shared
    @Binding var kind: WorkKind
    let refreshToken: Int
    @State private var novelSection = 0  // 0 排行榜 1 分类发现 2 猜你喜欢
    @State private var dramaSection = 0  // 0 筛选 1 排行榜 2 新剧
    @State private var mangaSection = 2  // 同上
    @State private var showSectionSheet = false

    private var section: Binding<Int> {
        Binding(
            get: {
                switch kind {
                case .novel: return novelSection
                case .drama: return dramaSection
                case .manga: return mangaSection
                }
            },
            set: { value in
                switch kind {
                case .novel: novelSection = value
                case .drama: dramaSection = value
                case .manga: mangaSection = value
                }
            })
    }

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

    private var sectionTitles: [String] {
        switch kind {
        case .novel: return ["排行榜", "分类发现", "猜你喜欢"]
        case .drama: return ["筛选", "排行榜", "新剧"]
        case .manga: return ["排行榜", "分类", "热门推荐"]
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                // 循环切换按钮：小说 → 短剧 → 漫画 → 小说
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        switch kind {
                        case .novel: kind = .drama
                        case .drama: kind = .manga
                        case .manga: kind = .novel
                        }
                    }
                } label: {
                    Text("\(kind.title) ⇄")
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Color.accentColor, in: Capsule())
                        .foregroundColor(.white)
                }
                .accessibilityLabel("当前\(kind.title)，点按切换")

                ForEach(Array(sectionTitles.enumerated()), id: \.offset) { i, t in
                    Button(t) {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            section.wrappedValue = i
                        }
                    }
                    .font(.system(size: 14,
                                  weight: section.wrappedValue == i
                                      ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(section.wrappedValue == i
                                ? Color.accentColor.opacity(0.18)
                                : Color.secondary.opacity(0.12),
                                in: Capsule())
                    .contentShape(Capsule())
                    .foregroundColor(section.wrappedValue == i
                                     ? .accentColor : .primary)
                }
                // 一级分类行末尾分类按钮（取消图册切换按钮，
                // 图册/列表在导航栏）：底部三列面板选一级分类
                CategoryGridButton { showSectionSheet = true }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            // .id(kind.rawValue)：短剧/漫画同为 MediaStoreView，不加 id 会复用
            // @State 把上一 kind 的列表带过来且 .task 不重跑
            switch kind {
            case .novel:
                NovelStoreView(section: section, grid: grid,
                               refreshToken: refreshToken).id(kind.rawValue)
            case .drama:
                MediaStoreView(kind: .drama, section: section, grid: grid,
                               refreshToken: refreshToken)
                    .id(kind.rawValue)
            case .manga:
                MediaStoreView(kind: .manga, section: section, grid: grid,
                               refreshToken: refreshToken)
                    .id(kind.rawValue)
            }
        }
        .sheet(isPresented: $showSectionSheet) {
            CategorySheet(
                title: "\(kind.title)分类",
                groups: [TagGroup(name: "", tags: sectionTitles)],
                selected: sectionTitles[section.wrappedValue]) { _, tag in
                if let i = sectionTitles.firstIndex(of: tag) {
                    section.wrappedValue = i
                }
            }
        }
    }
}

// MARK: 小说书城
struct NovelStoreView: View {
    @Binding var section: Int
    @Binding var grid: Bool
    let refreshToken: Int
    @State private var tab = 0     // 0 推荐 1 小说 2 经典
    @State private var rankBoard = 0
    @State private var gender = 0
    @State private var categories: [API.Category] = []
    @State private var tagGroup = 0
    @State private var selectedTag: String?
    @State private var works: [Work] = []
    @State private var loading = false
    @State private var error: String?
    @State private var showCategorySheet = false

    /// 默认选中第一个一级的第一个标签，进分类发现自动加载它
    private var effectiveTag: String {
        selectedTag ?? CategoryTags.novel[0].tags[0]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 第二行：推荐 / 小说 / 经典胶囊气泡
                HStack(spacing: 10) {
                    ForEach(Array(["推荐", "小说", "经典"].enumerated()),
                            id: \.offset) { i, t in
                        Button(t) { tab = i; Task { await load() } }
                            .font(.subheadline.weight(tab == i ? .semibold : .medium))
                            .padding(.horizontal, 18).padding(.vertical, 7)
                            .background(tab == i ? Color.accentColor
                                        : Color.secondary.opacity(0.15),
                                        in: Capsule())
                            .contentShape(Capsule())
                            .foregroundColor(tab == i ? .white : .primary)
                    }
                    Spacer()
                    // 二级行末尾分类按钮：底部三列面板选分类标签
                    CategoryGridButton { showCategorySheet = true }
                }
                .padding(.horizontal, 16)

                if section == 0 {
                    ChipRow(items: ["推荐榜", "完结榜", "巅峰榜", "新书榜"],
                            selected: $rankBoard)
                        .onChange(of: rankBoard) { _ in Task { await load() } }
                    ChipRow(items: ["男频", "女频"], selected: $gender)
                        .onChange(of: gender) { _ in Task { await load() } }
                } else if section == 1 {
                    CategoryTagPanel(groups: CategoryTags.novel,
                                     groupIndex: $tagGroup,
                                     selectedTag: effectiveTag) { tag in
                        selectedTag = tag
                        Task { await load() }
                    }
                }

                if loading {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 50)
                } else if let error {
                    LoadStateView(message: error) { Task { await load() } }
                } else if works.isEmpty {
                    LoadStateView(message: "暂无内容，下拉或点重试") { Task { await load() } }
                } else {
                    if section == 1 {
                        Text("分类 · \(effectiveTag) · \(works.count)条")
                            .font(.subheadline).foregroundColor(.secondary)
                            .padding(.horizontal, 16)
                    }
                    WorkListView(works: works, grid: $grid, ranked: section == 0)
                }
            }
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .refreshable { await load() }
        .task { if works.isEmpty { await load() } }
        .onChange(of: section) { _ in Task { await load() } }
        .onChange(of: refreshToken) { _ in Task { await load() } }
        .sheet(isPresented: $showCategorySheet) {
            CategorySheet(title: "小说分类",
                          groups: CategoryTags.novel,
                          selected: effectiveTag) { gi, tag in
                tagGroup = gi
                selectedTag = tag
                section = 1
                Task { await load() }
            }
        }
    }

    /// 点标签出对应内容：先按标签名匹配分类榜（男/女频都试，
    /// 男频优先），匹配不到或分类榜拉不到走关键词搜索。
    private func tagWorks(_ tag: String) async throws -> [Work] {
        if categories.isEmpty {
            categories = (try? await API.categories()) ?? []
        }
        let exact = categories.filter { $0.name == tag }
        let fuzzy = exact.isEmpty
            ? categories.filter { $0.name.contains(tag) || tag.contains($0.name) }
            : []
        for cat in (exact + fuzzy).sorted(by: { $0.male && !$1.male }) {
            if let list = try? await API.categoryBooks(cat), !list.isEmpty {
                return list
            }
        }
        return try await API.searchNovel(tag, authorMode: false)
    }

    private func load() async {
        loading = true; error = nil
        do {
            switch section {
            case 0:
                // 推荐榜=男/女频精选，完结榜=书库完结筛选补明文，
                // 巅峰榜=top30，新书榜=分类榜 rankMold=1
                switch rankBoard {
                case 0:
                    works = try await API.rankRecommend(type: gender == 0 ? 2 : 3)
                case 1:
                    works = try await API.finishedBooks(male: gender == 0)
                case 2:
                    works = try await API.top30()
                default:
                    works = try await API.newBookRank(male: gender == 0)
                }
            case 1:
                works = try await tagWorks(effectiveTag)
            default:
                // 猜你喜欢：热门 Top30 + 首页编辑推荐合并
                if tab == 2 {
                    // 经典 = 出版书单
                    works = try await API.publicationBooks()
                } else {
                    var list = (try? await API.top30()) ?? []
                    if let home = try? await API.homeLists() {
                        let extra = tab == 1 ? home.boy + home.girl
                            : home.editor + home.week
                        var seen = Set(list.map(\.id))
                        list += extra.filter { seen.insert($0.id).inserted }
                    }
                    if list.isEmpty { throw API.Err.emptyResult }
                    works = list
                }
            }
            if section == 0, tab != 0 {
                // 小说/经典 tab 以首页对应榜单补充（分类标签结果不掺）
                if let home = try? await API.homeLists() {
                    let extra = tab == 1 ? home.boy + home.girl : home.week
                    var seen = Set(works.map(\.id))
                    works += extra.filter { seen.insert($0.id).inserted }
                }
            }
        } catch {
            self.error = error.localizedDescription
            works = []
        }
        loading = false
    }
}

// MARK: 漫画 / 短剧书城
/// section 胶囊在 StoreView 第一行，与切换按钮一行。
/// 短剧：0 筛选=类型胶囊（全部/漫剧/真人剧/AI剧，走核心
/// category.list）+ 官方分类标签面板（点标签走签名搜索），
/// 1 排行榜=核心 rank，2 新剧=核心 rank 新剧榜；
/// 漫画：0 排行榜=签名搜索热门词聚合，1 分类=官方分类标签
/// 面板（点标签走签名搜索），热门推荐=签名 bookmall tab 9。
/// 第二行搜索框+搜索按钮，搜索结果覆盖当前 section，
/// 清空关键词回到 section 列表。
struct MediaStoreView: View {
    let kind: WorkKind
    @Binding var section: Int
    @Binding var grid: Bool
    let refreshToken: Int
    @State private var keyword = ""
    @State private var searching = false
    @State private var tagGroup = 0
    @State private var selectedTag: String?
    @State private var selectedTagGroup = ""
    @State private var dramaType = "all"
    @State private var dramaTypeMode = false
    @State private var dramaFilter: API.DramaFilter?
    @State private var dramaSelected: [String: String] = [:]
    @State private var works: [Work] = []
    @State private var loading = false
    @State private var error: String?
    @State private var showCategorySheet = false

    private var groups: [TagGroup] {
        kind == .drama ? CategoryTags.drama : CategoryTags.manga
    }

    /// 默认选中第一个一级的第一个标签，进分类/筛选自动加载它
    private var effectiveTag: String {
        selectedTag ?? groups[0].tags[0]
    }

    /// 「全部」标签按所属一级名搜（如古风全部→搜「古风」）
    private var effectiveQuery: String {
        effectiveTag == "全部" && !selectedTagGroup.isEmpty
            ? selectedTagGroup : effectiveTag
    }

    private var dramaTypes: [API.DramaFilterOption] {
        if let types = dramaFilter?.types, !types.isEmpty { return types }
        return [API.DramaFilterOption(id: "all", label: "全部")]
    }

    private var dramaTypeLabel: String {
        dramaTypes.first { $0.id == dramaType }?.label ?? "全部"
    }

    private var sectionTitle: String {
        if kind == .drama {
            switch section {
            case 0: return "筛选"
            case 1: return "排行榜"
            default: return "新剧"
            }
        }
        switch section {
        case 0: return "排行榜"
        case 1: return "分类"
        default: return "热门推荐"
        }
    }

    private var resultTitle: String {
        if searching { return "搜索 · \(works.count) 条结果" }
        if kind == .drama && section == 0 {
            return dramaTypeMode
                ? "筛选 · \(dramaTypeLabel) · \(works.count)条"
                : "分类 · \(effectiveTag) · \(works.count)条"
        }
        if kind == .manga && section == 1 {
            return "分类 · \(effectiveTag) · \(works.count)条"
        }
        return "\(sectionTitle) · \(works.count) 条结果"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 第二行：搜索框 + 搜索按钮
                HStack(spacing: 10) {
                    TextField(kind == .drama ? "输入短剧名称或编号"
                              : "输入漫画名称或编号", text: $keyword)
                        .submitLabel(.search)
                        .onSubmit { Task { await search() } }
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .background(Color.secondary.opacity(0.12), in: Capsule())
                    Button("搜索") { Task { await search() } }
                        .buttonStyle(.borderedProminent)
                    // 二级行末尾分类按钮：底部三列面板选分类标签
                    CategoryGridButton { showCategorySheet = true }
                }
                .padding(.horizontal, 16)

                if kind == .drama && section == 0 && !searching {
                    dramaTypeRow
                    CategoryTagPanel(groups: groups,
                                     groupIndex: $tagGroup,
                                     selectedTag: dramaTypeMode
                                         ? "" : effectiveTag) { tag in
                        pickTag(tag)
                    }
                }

                if kind == .manga && section == 1 && !searching {
                    CategoryTagPanel(groups: groups,
                                     groupIndex: $tagGroup,
                                     selectedTag: effectiveTag) { tag in
                        pickTag(tag)
                    }
                }

                if loading {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 50)
                } else if let error {
                    LoadStateView(message: error) { Task { await reload() } }
                } else if works.isEmpty {
                    LoadStateView(message: searching
                                  ? "没有搜到，换个关键词试试"
                                  : "暂无内容，下拉刷新试试") {
                        Task { await reload() }
                    }
                } else {
                    Text(resultTitle)
                        .font(.subheadline).foregroundColor(.secondary)
                        .padding(.horizontal, 16)
                    WorkListView(works: works, grid: $grid,
                                 ranked: !searching && (kind == .drama ? section == 1 : section == 0))
                }
            }
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .refreshable { await reload() }
        .task { if works.isEmpty { await load() } }
        .onChange(of: section) { _ in
            searching = false
            keyword = ""
            Task { await load() }
        }
        .onChange(of: keyword) { value in
            if value.isEmpty && searching {
                searching = false
                Task { await load() }
            }
        }
        .onChange(of: refreshToken) { _ in Task { await reload() } }
        .sheet(isPresented: $showCategorySheet) {
            CategorySheet(title: kind == .drama ? "短剧分类" : "漫画分类",
                          groups: groups,
                          selected: effectiveTag) { gi, tag in
                searching = false
                keyword = ""
                section = kind == .drama ? 0 : 1
                pickTag(tag, groupIndex: gi)
            }
        }
    }

    /// 短剧类型行：全部/漫剧/真人剧/AI剧（id 与文案来自核心
    /// category.options），点类型走原 dramaFilterList，
    /// 面板标签取消选中；点标签则切回标签搜索。
    private var dramaTypeRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(dramaTypes) { item in
                    let active = dramaTypeMode && dramaType == item.id
                    Button(item.label) {
                        dramaType = item.id
                        dramaTypeMode = true
                        dramaSelected = [:]
                        Task { await load() }
                    }
                    .font(.subheadline.weight(active ? .semibold : .regular))
                    .lineLimit(1)
                    .padding(.horizontal, 16).padding(.vertical, 7)
                    .background(active ? Color.accentColor
                                : Color.secondary.opacity(0.15),
                                in: Capsule())
                    .contentShape(Capsule())
                    .foregroundColor(active ? .white : .primary)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func pickTag(_ tag: String, groupIndex: Int? = nil) {
        if let groupIndex { tagGroup = groupIndex }
        selectedTag = tag
        selectedTagGroup = groups[tagGroup].name
        dramaTypeMode = false
        Task { await load() }
    }

    /// 搜索态刷新重跑搜索，section 态刷新重跑当前 section
    private func reload() async {
        if searching { await search() } else { await load() }
    }

    private func load() async {
        loading = true; error = nil
        do {
            if kind == .drama {
                switch section {
                case 0:
                    // 类型行需要核心给的 types，拉不到只剩「全部」
                    if dramaFilter == nil {
                        dramaFilter = try? await API.dramaFilterOptions(
                            type: dramaType)
                    }
                    if dramaTypeMode {
                        works = try await API.dramaFilterList(
                            type: dramaType, selected: dramaSelected)
                    } else {
                        works = try await API.searchDrama(effectiveQuery)
                    }
                case 1:
                    works = try await API.dramaRank()
                default:
                    works = try await API.dramaNew()
                }
            } else {
                switch section {
                case 0:
                    works = try await API.mangaRank()
                case 1:
                    works = try await API.searchManga(effectiveQuery)
                default:
                    works = try await API.mediaDiscovery(kind: kind)
                }
            }
        } catch {
            self.error = error.localizedDescription
            works = []
        }
        loading = false
    }

    private func search() async {
        let kw = keyword.trimmingCharacters(in: .whitespaces)
        guard !kw.isEmpty else { return }
        searching = true
        loading = true; error = nil
        do {
            if kind == .drama {
                works = try await API.searchDrama(kw)
            } else {
                works = try await API.searchManga(kw)
            }
        } catch {
            self.error = error.localizedDescription
            works = []
        }
        loading = false
    }
}
