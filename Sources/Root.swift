import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers

/// 背景图选择行（书架/阅读共用）
struct BackgroundPickerRow: View {
    let title: String
    let reader: Bool
    @ObservedObject var store = Store.shared
    @State private var item: PhotosPickerItem?

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            PhotosPicker(selection: $item, matching: .images) {
                Text((reader ? store.readerBg : store.shelfBg) == nil
                     ? "选择图片" : "更换图片")
            }
            if (reader ? store.readerBg : store.shelfBg) != nil {
                Button("清除", role: .destructive) {
                    store.setBackground(nil, reader: reader)
                }
            }
        }
        .onChange(of: item) { newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    store.setBackground(img, reader: reader)
                }
            }
        }
    }
}

/// 官方 app 图标样式自绘（纯展示）：白底圆角方，底部红色
/// 番茄半圆带白色籽点，右上红色书签带。
struct FanqieIcon: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9).fill(Color.white)
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                let s = w / 38
                let red = Color(red: 0.98, green: 0.30, blue: 0.16)
                ZStack {
                    // 底部番茄半圆：圆心贴底边，只露上半
                    Circle().fill(red)
                        .frame(width: 34 * s, height: 34 * s)
                        .position(x: w / 2, y: h)
                    // 白色籽点
                    ForEach(Array([(12.0, 29.0, -20.0), (19.0, 32.0, 0.0),
                                   (26.0, 29.0, 20.0), (15.0, 34.5, -10.0),
                                   (23.0, 34.5, 10.0)].enumerated()),
                            id: \.offset) { _, seed in
                        Ellipse().fill(Color.white.opacity(0.9))
                            .frame(width: 2.2 * s, height: 3.6 * s)
                            .rotationEffect(.degrees(seed.2))
                            .position(x: seed.0 * s, y: seed.1 * s)
                    }
                    // 右上书签带（下端 V 形缺口）
                    Path { p in
                        p.move(to: CGPoint(x: 26 * s, y: 0))
                        p.addLine(to: CGPoint(x: 33 * s, y: 0))
                        p.addLine(to: CGPoint(x: 33 * s, y: 15 * s))
                        p.addLine(to: CGPoint(x: 29.5 * s, y: 11.5 * s))
                        p.addLine(to: CGPoint(x: 26 * s, y: 15 * s))
                        p.closeSubpath()
                    }
                    .fill(Color(red: 0.90, green: 0.18, blue: 0.14))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 9))
            RoundedRectangle(cornerRadius: 9)
                .stroke(Color.black.opacity(0.08), lineWidth: 0.5)
        }
        .frame(width: 38, height: 38)
    }
}

/// 根视图：顶栏跟己阅插件版一样——左番茄图标（纯展示），
/// 中间书架|书城胶囊；右边书架时搜索+功能按钮，书城时
/// 图册/列表切换+刷新。首页书架。
struct RootView: View {
    @ObservedObject var store = Store.shared
    @State private var selection = 0
    @State private var storeKind: WorkKind = .novel
    @State private var storeRefreshToken = 0
    @State private var showSearch = false
    @State private var showSettings = false
    @State private var showHistory = false
    @State private var showImporter = false
    @State private var importMessage: String?
    @State private var path: [Work] = []
    // 首帧布局修复：刚进插件时 NavigationStack 隐藏导航栏的
    // top inset 没收回，分类上方留大块空白，退出再进才消失。
    // 出现后下一帧重建内容区一次，强制按隐藏导航栏重新布局。
    @State private var layoutTick = 0
    // 首次切到书城时再重建一次：进插件时重建的只是书架，
    // 若空白源于书城首次布局，那次重建打不中
    @State private var storeLayoutTick = 0

    var body: some View {
        VStack(spacing: 0) {
            if path.isEmpty { topBar }
            NavigationStack(path: $path) {
                Group {
                    if selection == 0 {
                        ShelfView(path: $path)
                    } else {
                        StoreView(kind: $storeKind,
                                  refreshToken: storeRefreshToken)
                    }
                }
                .navigationDestination(for: Work.self) { w in
                    DetailView(work: w)
                }
                .toolbar(.hidden, for: .navigationBar)
                .navigationBarHidden(true)
                // 导航条下空白根治：隐藏导航栏仍预留顶部安全区，
                // 内容忽略该预留直接贴到胶囊导航条下面
                .ignoresSafeArea(.container, edges: .top)
                .id("\(layoutTick)-\(storeLayoutTick)")
            }
        }
        .onAppear {
            if layoutTick == 0 {
                DispatchQueue.main.async { layoutTick = 1 }
            }
        }
        .onChange(of: selection) { sel in
            if sel == 1, storeLayoutTick == 0 {
                DispatchQueue.main.async { storeLayoutTick = 1 }
            }
        }
        .background {
            BackgroundLayer(image: store.shelfBg, veil: store.settings.veil)
                .ignoresSafeArea()
        }
        .sheet(isPresented: $showSearch) {
            NavigationStack {
                SearchView()
                    .navigationDestination(for: Work.self) { w in
                        DetailView(work: w)
                    }
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showHistory) {
            NavigationStack {
                HistoryView()
                    .navigationDestination(for: Work.self) { w in
                        DetailView(work: w)
                    }
            }
        }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.plainText, .epub],
                      allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    importLocal(url)
                }
            case .failure(let e):
                importMessage = e.localizedDescription
            }
        }
        .alert("导入", isPresented: Binding(
            get: { importMessage != nil },
            set: { if !$0 { importMessage = nil } })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(importMessage ?? "")
        }
    }

    private var topBar: some View {
        GeometryReader { geo in
            let inner = geo.size.width - 24
            let segmentWidth = min(200, max(150, inner - 184))
            let side = max(0, (inner - segmentWidth) / 2)
            HStack(spacing: 0) {
                // 番茄小说图标（无效果，纯展示）
                FanqieIcon()
                    .frame(width: side, alignment: .leading)
                    .accessibilityLabel("番茄小说")
                segment
                    .frame(width: segmentWidth)
                HStack(spacing: 4) {
                    if selection == 1 {
                        // 书城：图册/列表切换（按当前 kind）+ 刷新
                        Button { toggleStoreGrid() } label: {
                            Image(systemName: storeGrid
                                  ? "list.bullet" : "square.grid.2x2")
                                .font(.system(size: 20, weight: .semibold))
                                .frame(width: 32, height: 42)
                        }
                        .accessibilityLabel(storeGrid ? "切换列表" : "切换图册")
                        Button { storeRefreshToken += 1 } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 20, weight: .semibold))
                                .frame(width: 32, height: 42)
                        }
                        .accessibilityLabel("刷新")
                    } else {
                        Button { showSearch = true } label: {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 20, weight: .semibold))
                                .frame(width: 32, height: 42)
                        }
                        .accessibilityLabel("搜索小说")
                        functionMenu
                    }
                }
                .frame(width: side, alignment: .trailing)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(height: 56)
        .background(.ultraThinMaterial, in: Capsule())
        .padding(.horizontal, 10)
        .padding(.top, 2)
    }

    /// 书城当前 kind 的图册/列表状态（导航栏切换按钮用）
    private var storeGrid: Bool {
        switch storeKind {
        case .novel: return store.settings.storeGridNovel
        case .drama: return store.settings.storeGridDrama
        case .manga: return store.settings.storeGridManga
        }
    }

    private func toggleStoreGrid() {
        switch storeKind {
        case .novel: store.settings.storeGridNovel.toggle()
        case .drama: store.settings.storeGridDrama.toggle()
        case .manga: store.settings.storeGridManga.toggle()
        }
        store.saveSettings()
    }

    private var segment: some View {
        HStack(spacing: 2) {
            ForEach([(0, "书架"), (1, "书城")], id: \.0) { i, t in
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { selection = i }
                } label: {
                    Text(t)
                        .font(.system(size: 15,
                                      weight: selection == i ? .semibold : .medium))
                        .foregroundColor(selection == i ? .black : .primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                        .background {
                            if selection == i {
                                Capsule().fill(Color.white)
                                    .shadow(color: .black.opacity(0.15),
                                            radius: 3, x: 0, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Color.secondary.opacity(0.18), in: Capsule())
    }

    /// 功能按钮跟己阅一样
    private var functionMenu: some View {
        Menu {
            Button {
                selection = 0
                store.organizeShelf = true
            } label: { Label("整理书架", systemImage: "checklist") }
            Button { showSettings = true } label: {
                Label("设置", systemImage: "gearshape")
            }
            Button { showImporter = true } label: {
                Label("导入本地文件", systemImage: "doc.badge.plus")
            }
            Button { showHistory = true } label: {
                Label("阅读记录", systemImage: "clock.arrow.circlepath")
            }
            Button { showSettings = true } label: {
                Label("自定义背景", systemImage: "photo")
            }
            Menu {
                Button {
                    store.settings.shelfGrid = true; store.saveSettings()
                } label: {
                    Label("图册", systemImage: store.settings.shelfGrid
                          ? "checkmark" : "square.grid.2x2")
                }
                Button {
                    store.settings.shelfGrid = false; store.saveSettings()
                } label: {
                    Label("列表", systemImage: store.settings.shelfGrid
                          ? "list.bullet" : "checkmark")
                }
            } label: { Label("布局", systemImage: "square.grid.2x2") }
            Menu {
                ForEach([("小", 0.85), ("中", 1.0), ("大", 1.2)], id: \.0) { name, scale in
                    Button {
                        store.settings.cardScale = scale; store.saveSettings()
                    } label: {
                        Label(name, systemImage: store.settings.cardScale == scale
                              ? "checkmark" : "rectangle.expand.vertical")
                    }
                }
            } label: { Label("卡片大小", systemImage: "arrow.up.left.and.arrow.down.right") }
            Button {
                store.settings.showPercent.toggle(); store.saveSettings()
            } label: {
                Label("显示阅读百分比",
                      systemImage: store.settings.showPercent ? "checkmark" : "percent")
            }
            Menu {
                Button {
                    store.settings.sortRecent = true; store.saveSettings()
                } label: {
                    Label("最近阅读", systemImage: store.settings.sortRecent
                          ? "checkmark" : "clock")
                }
                Button {
                    store.settings.sortRecent = false; store.saveSettings()
                } label: {
                    Label("加入时间", systemImage: store.settings.sortRecent
                          ? "calendar" : "checkmark")
                }
            } label: { Label("排序", systemImage: "arrow.up.arrow.down") }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 20, weight: .medium))
                .frame(width: 32, height: 42)
        }
        .accessibilityLabel("功能菜单")
    }

    private func importLocal(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let name = url.deletingPathExtension().lastPathComponent
        let dest = FanqieStorage.dir.appendingPathComponent(
            "local-\(name).\(url.pathExtension)")
        do {
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: url, to: dest)
            var w = Work(id: "local:" + name, kind: .novel, title: name)
            w.author = "本地文件"
            w.category = url.pathExtension.uppercased()
            store.addToShelf(w)
            importMessage = "已导入《\(name)》到书架（本地书阅读在后续版本完善）"
        } catch {
            importMessage = "导入失败：\(error.localizedDescription)"
        }
    }
}

struct HistoryView: View {
    @ObservedObject var store = Store.shared
    var body: some View {
        List {
            if store.history.isEmpty {
                Text("暂无阅读记录").foregroundColor(.secondary)
            }
            ForEach(store.history) { h in
                NavigationLink(value: h.work) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(h.work.title)
                        if !h.chapterTitle.isEmpty {
                            Text(h.chapterTitle)
                                .font(.caption).foregroundColor(.secondary)
                        }
                    }
                }
            }
            .onDelete { idx in
                store.history.remove(atOffsets: idx)
                store.saveHistory()
            }
        }
        .navigationTitle("阅读记录")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct SettingsView: View {
    @ObservedObject var store = Store.shared
    var body: some View {
        NavigationStack {
            Form {
                Section("背景") {
                    BackgroundPickerRow(title: "书架/书城背景图", reader: false)
                    HStack {
                        Text("背景罩浓度")
                        Slider(value: $store.settings.veil, in: 0...1)
                        Text(String(format: "%.0f%%", store.settings.veil * 100))
                            .font(.caption).foregroundColor(.secondary)
                    }
                    BackgroundPickerRow(title: "阅读背景图", reader: true)
                    HStack {
                        Text("阅读罩浓度")
                        Slider(value: $store.settings.readerVeil, in: 0...1)
                        Text(String(format: "%.0f%%", store.settings.readerVeil * 100))
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
                Section("书架") {
                    Toggle("图册布局", isOn: $store.settings.shelfGrid)
                    Toggle("显示阅读百分比", isOn: $store.settings.showPercent)
                    Toggle("按最近阅读排序", isOn: $store.settings.sortRecent)
                }
                Section("关于") {
                    Text("番茄小说 1.6.6（Gnoix 插件）")
                    Text("开发灵感来自 POf-L/Fanqie-novel-Downloader（该仓库无许可证、源码未公开，本插件全部重写，未使用其代码与图标）。内容来自番茄小说接口，签名核心（lvguo-core，GPL-3.0）支持锁定章节全文阅读、漫画与短剧播放；接口可能被风控拦截。")
                        .font(.footnote).foregroundColor(.secondary)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: store.settings) { _ in store.saveSettings() }
            .onDisappear { store.saveSettings() }
        }
    }
}
