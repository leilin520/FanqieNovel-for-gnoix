import SwiftUI

/// 书城：小说 | 短剧 | 漫画（导航条下一行左上切换）
struct StoreView: View {
    @ObservedObject var store = Store.shared
    @State private var kind: WorkKind = .novel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach([WorkKind.novel, .drama, .manga], id: \.self) { k in
                    Button(k.title) {
                        withAnimation(.easeInOut(duration: 0.18)) { kind = k }
                    }
                    .font(.body.weight(kind == k ? .bold : .regular))
                    .padding(.horizontal, 16).padding(.vertical, 7)
                    .background(kind == k ? Color.accentColor
                                : Color.secondary.opacity(0.15), in: Capsule())
                    .foregroundColor(kind == k ? .white : .primary)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            switch kind {
            case .novel: NovelStoreView()
            case .drama: MediaStoreView(kind: .drama)
            case .manga: MediaStoreView(kind: .manga)
            }
        }
    }
}

// MARK: 小说书城
struct NovelStoreView: View {
    @ObservedObject var store = Store.shared
    @State private var section = 0 // 0 排行榜 1 分类发现 2 猜你喜欢
    @State private var tab = 0     // 0 推荐 1 小说 2 经典
    @State private var rankBoard = 0
    @State private var gender = 0
    @State private var categories: [API.Category] = []
    @State private var selectedCategory: API.Category?
    @State private var works: [Work] = []
    @State private var loading = false
    @State private var error: String?

    private var grid: Binding<Bool> {
        Binding(get: { store.settings.storeGridNovel },
                set: { store.settings.storeGridNovel = $0; store.saveSettings() })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 排行榜 / 分类发现 / 猜你喜欢 一行
                HStack(spacing: 10) {
                    ForEach(Array(["排行榜", "分类发现", "猜你喜欢"].enumerated()),
                            id: \.offset) { i, t in
                        Button(t) { section = i; Task { await load() } }
                            .font(.body.weight(section == i ? .bold : .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(section == i ? Color.accentColor.opacity(0.18)
                                        : Color.secondary.opacity(0.12),
                                        in: RoundedRectangle(cornerRadius: 12))
                            .foregroundColor(section == i ? .accentColor : .primary)
                    }
                    GridToggle(grid: grid)
                }
                .padding(.horizontal, 16)

                // 推荐 / 小说 / 经典 一行
                HStack(spacing: 22) {
                    ForEach(Array(["推荐", "小说", "经典"].enumerated()),
                            id: \.offset) { i, t in
                        Button(t) { tab = i; Task { await load() } }
                            .font(.title3.weight(tab == i ? .bold : .regular))
                            .foregroundColor(tab == i ? .primary : .secondary)
                            .overlay(alignment: .bottom) {
                                if tab == i {
                                    Capsule().fill(Color.accentColor)
                                        .frame(height: 3).offset(y: 6)
                                }
                            }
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
                    WorkListView(works: works, grid: grid, ranked: section == 0)
                }
            }
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .refreshable { await load() }
        .task { if works.isEmpty { await load() } }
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

// MARK: 漫画 / 短剧书城（v1 只有热门推荐一个发现接口，不假装排行榜/分类）
struct MediaStoreView: View {
    let kind: WorkKind
    @ObservedObject var store = Store.shared
    @State private var keyword = ""
    @State private var works: [Work] = []
    @State private var loading = false
    @State private var error: String?
    @State private var mode = "热门推荐"

    private var grid: Binding<Bool> {
        Binding(get: { kind == .manga ? store.settings.storeGridManga
                    : store.settings.storeGridDrama },
                set: {
                    if kind == .manga { store.settings.storeGridManga = $0 }
                    else { store.settings.storeGridDrama = $0 }
                    store.saveSettings()
                })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Text("热门推荐")
                        .font(.body.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.accentColor.opacity(0.18),
                                    in: RoundedRectangle(cornerRadius: 12))
                        .foregroundColor(.accentColor)
                    GridToggle(grid: grid)
                }
                .padding(.horizontal, 16)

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

                if loading {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 50)
                } else if let error {
                    LoadStateView(message: error) { Task { await reload() } }
                } else if works.isEmpty {
                    LoadStateView(message: mode == "搜索"
                                  ? "没有搜到，换个关键词试试"
                                  : "暂无内容，下拉刷新试试")
                } else {
                    Text("\(mode) · \(works.count) 条结果")
                        .font(.subheadline).foregroundColor(.secondary)
                        .padding(.horizontal, 16)
                    WorkListView(works: works, grid: grid)
                }
            }
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .refreshable { await reload() }
        .task { if works.isEmpty { await load() } }
        .onChange(of: keyword) { if $0.isEmpty && mode == "搜索" { Task { await load() } } }
    }

    /// 搜索态刷新重跑搜索，热门态刷新重跑发现
    private func reload() async {
        if mode == "搜索" { await search() } else { await load() }
    }

    private func load() async {
        loading = true; error = nil
        do {
            works = try await API.mediaDiscovery(kind: kind)
            mode = "热门推荐"
        } catch {
            self.error = error.localizedDescription
            works = []
        }
        loading = false
    }

    private func search() async {
        let kw = keyword.trimmingCharacters(in: .whitespaces)
        guard !kw.isEmpty else { return }
        mode = "搜索"
        loading = true; error = nil
        do {
            if kind == .manga {
                works = try await API.snssdkSearch(kw, genre: 1)
            } else {
                works = try await API.searchDrama(kw)
            }
            mode = "搜索"
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }
}
