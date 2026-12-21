import SwiftUI

/// 书城（lei 规格）：
/// 第一行：小说/短剧/漫画做成一个按钮，点一下循环切换
/// （显示当前，如「小说 ⇄」，放原小说按钮位置）；其后胶囊气泡：
/// 小说版 排行榜/分类发现/猜你喜欢，短剧版 筛选/排行榜/新剧，
/// 漫画版 排行榜/分类/热门推荐；
/// 行尾图册/列表切换。
/// 第二行：小说版 推荐/小说/经典胶囊气泡；短剧/漫画版搜索框+搜索按钮。
/// kind 与各 kind 的 section 状态都在这里持有，切换 kind 不丢各自位置。
struct StoreView: View {
    @ObservedObject var store = Store.shared
    @State private var kind: WorkKind = .novel
    @State private var novelSection = 0  // 0 排行榜 1 分类发现 2 猜你喜欢
    @State private var dramaSection = 0  // 0 筛选 1 排行榜 2 新剧
    @State private var mangaSection = 2  // 同上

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
                    .foregroundColor(section.wrappedValue == i
                                     ? .accentColor : .primary)
                }
                GridToggle(grid: grid)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            // .id(kind.rawValue)：短剧/漫画同为 MediaStoreView，不加 id 会复用
            // @State 把上一 kind 的列表带过来且 .task 不重跑
            switch kind {
            case .novel:
                NovelStoreView(section: section, grid: grid).id(kind.rawValue)
            case .drama:
                MediaStoreView(kind: .drama, section: section, grid: grid)
                    .id(kind.rawValue)
            case .manga:
                MediaStoreView(kind: .manga, section: section, grid: grid)
                    .id(kind.rawValue)
            }
        }
    }
}

// MARK: 小说书城
struct NovelStoreView: View {
    @Binding var section: Int
    @Binding var grid: Bool
    @State private var tab = 0     // 0 推荐 1 小说 2 经典
    @State private var rankBoard = 0
    @State private var gender = 0
    @State private var categories: [API.Category] = []
    @State private var selectedCategory: API.Category?
    @State private var works: [Work] = []
    @State private var loading = false
    @State private var error: String?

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
                            .foregroundColor(tab == i ? .white : .primary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)

                if section == 0 {
                    ChipRow(items: ["推荐榜", "完结榜", "巅峰榜", "新书榜"],
                            selected: $rankBoard)
                        .onChange(of: rankBoard) { _ in Task { await load() } }
                    ChipRow(items: ["男频", "女频"], selected: $gender)
                        .onChange(of: gender) { _ in Task { await load() } }
                } else if section == 1 {
                    categoryChips
                }

                if loading {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 50)
                } else if let error {
                    LoadStateView(message: error) { Task { await load() } }
                } else if works.isEmpty {
                    LoadStateView(message: "暂无内容，下拉或点重试") { Task { await load() } }
                } else {
                    WorkListView(works: works, grid: $grid, ranked: section == 0)
                }
            }
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .refreshable { await load() }
        .task { if works.isEmpty { await load() } }
        .onChange(of: section) { _ in Task { await load() } }
    }

    private var categoryChips: some View {
        VStack(alignment: .leading, spacing: 8) {
            ChipRow(items: ["男频", "女频"], selected: $gender)
                .onChange(of: gender) { _ in Task { await load() } }
            let cats = categories.filter { $0.male == (gender == 0) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 8)],
                      spacing: 8) {
                ForEach(cats) { c in
                    Button(c.name) {
                        selectedCategory = c
                        Task { await load() }
                    }
                    .font(.subheadline)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .frame(maxWidth: .infinity)
                    .background(selectedCategory?.id == c.id
                                ? Color.accentColor : Color.secondary.opacity(0.15),
                                in: Capsule())
                    .foregroundColor(selectedCategory?.id == c.id ? .white : .primary)
                    .lineLimit(1)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func loadCategories() async throws {
        if categories.isEmpty {
            categories = try await API.categories()
        }
        let cats = categories.filter { $0.male == (gender == 0) }
        if selectedCategory == nil || selectedCategory?.male != (gender == 0) {
            selectedCategory = cats.first
        }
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
                try await loadCategories()
                guard let cat = selectedCategory else {
                    works = []
                    throw API.Err.emptyResult
                }
                works = try await API.categoryBooks(cat)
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
            if section != 2, tab != 0 {
                // 小说/经典 tab 以首页对应榜单补充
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
/// 短剧：0 筛选=核心 category.options/list 分类筛选，
/// 1 排行榜=核心 rank，2 新剧=核心 rank 新剧榜；
/// 漫画：0 排行榜=签名搜索热门词聚合，1 分类=分类词签名
/// 搜索，热门推荐=签名 bookmall tab 9。第二行搜索框+搜索按钮，
/// 搜索结果覆盖当前 section，清空关键词回到 section 列表。
struct MediaStoreView: View {
    let kind: WorkKind
    @Binding var section: Int
    @Binding var grid: Bool
    @State private var keyword = ""
    @State private var searching = false
    @State private var categoryIndex = 0
    @State private var dramaType = "all"
    @State private var dramaFilter: API.DramaFilter?
    @State private var dramaSelected: [String: String] = [:]
    @State private var works: [Work] = []
    @State private var loading = false
    @State private var error: String?

    private var categoryWords: [String] {
        kind == .drama
            ? ["都市", "甜宠", "逆袭", "古装", "悬疑", "家庭", "职场", "乡村"]
            : ["玄幻", "都市", "恋爱", "武侠", "科幻", "悬疑", "校园", "热血"]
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
        case 1: return "分类 · \(categoryWords[categoryIndex])"
        default: return "热门推荐"
        }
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
                }
                .padding(.horizontal, 16)

                if kind == .drama && section == 0 && !searching {
                    dramaFilterChips
                }

                if kind == .manga && section == 1 && !searching {
                    ChipRow(items: categoryWords, selected: $categoryIndex)
                        .onChange(of: categoryIndex) { _ in
                            Task { await load() }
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
                    Text("\(searching ? "搜索" : sectionTitle) · \(works.count) 条结果")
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
    }

    /// 短剧筛选：类型行（全部/漫剧/真人剧/AI剧）+ 各筛选组一行，
    /// 每组首个「全部」清除该组；点选即按 category.list 重新拉取
    private var dramaFilterChips: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let filter = dramaFilter {
                filterChipRow(title: "类型",
                              items: filter.types,
                              selectedID: dramaType) { id in
                    dramaType = id
                    dramaFilter = nil
                    dramaSelected = [:]
                    Task { await load() }
                }
                ForEach(filter.groups) { group in
                    filterChipRow(
                        title: group.name,
                        items: [API.DramaFilterOption(id: "", label: "全部")]
                            + group.items,
                        selectedID: dramaSelected[group.name] ?? "") { id in
                        if id.isEmpty {
                            dramaSelected.removeValue(forKey: group.name)
                        } else {
                            dramaSelected[group.name] = id
                        }
                        Task { await load() }
                    }
                }
            }
        }
    }

    private func filterChipRow(title: String,
                               items: [API.DramaFilterOption],
                               selectedID: String,
                               pick: @escaping (String) -> Void) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Text(title)
                .font(.subheadline).foregroundColor(.secondary)
                .lineLimit(1)
                .frame(width: 56, alignment: .leading)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(items) { item in
                        Button(item.label) { pick(item.id) }
                            .font(.subheadline.weight(
                                selectedID == item.id ? .semibold : .regular))
                            .lineLimit(1)
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(selectedID == item.id
                                        ? Color.accentColor
                                        : Color.secondary.opacity(0.15),
                                        in: Capsule())
                            .foregroundColor(selectedID == item.id
                                             ? .white : .primary)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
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
                    if dramaFilter == nil {
                        dramaFilter = try await API.dramaFilterOptions(
                            type: dramaType)
                    }
                    works = try await API.dramaFilterList(
                        type: dramaType, selected: dramaSelected)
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
                    works = try await API.mangaCategory(
                        categoryWords[categoryIndex])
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
