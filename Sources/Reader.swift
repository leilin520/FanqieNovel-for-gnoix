import SwiftUI
import AVKit

/// 阅读/播放容器：小说排版阅读、漫画图片、短剧 AVPlayer
struct ReaderView: View {
    let work: Work
    let chapters: [Chapter]
    @State var current: Chapter
    @ObservedObject var store = Store.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showChrome = true
    @State private var showSettings = false
    @State private var showToc = false

    init(work: Work, chapters: [Chapter], start: Chapter) {
        self.work = work
        self.chapters = chapters
        _current = State(initialValue: start)
    }

    var body: some View {
        ZStack {
            BackgroundLayer(image: store.readerBg,
                            veil: store.settings.readerVeil)
                .ignoresSafeArea()
            Group {
                switch work.kind {
                case .novel:
                    NovelReader(work: work, chapter: current)
                case .manga:
                    MangaReader(work: work, chapter: current)
                case .drama:
                    DramaPlayer(work: work, chapter: current)
                }
            }
            if showChrome {
                VStack {
                    HStack {
                        Button { dismiss() } label: {
                            Image(systemName: "chevron.left")
                                .font(.body.weight(.semibold))
                                .frame(width: 40, height: 40)
                        }
                        Text(current.title).lineLimit(1)
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        if work.kind == .novel {
                            Button { showSettings = true } label: {
                                Image(systemName: "textformat.size")
                                    .frame(width: 40, height: 40)
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .background(.ultraThinMaterial)
                    Spacer()
                    HStack {
                        Button("上一\(work.kind == .drama ? "集" : "章")") {
                            step(-1)
                        }
                        .disabled(current.index <= 0)
                        Spacer()
                        Button("目录") { showToc = true }
                        Spacer()
                        Text("\(current.index + 1)/\(chapters.count)")
                            .font(.caption).foregroundColor(.secondary)
                        Spacer()
                        Button("下一\(work.kind == .drama ? "集" : "章")") {
                            step(1)
                        }
                        .disabled(current.index >= chapters.count - 1)
                    }
                    .padding(.horizontal, 20).padding(.vertical, 10)
                    .background(.ultraThinMaterial)
                }
            }
        }
        .statusBar(hidden: !store.settings.reader.showStatusBar && !showChrome)
        .onTapGesture { withAnimation { showChrome.toggle() } }
        .sheet(isPresented: $showSettings) { ReaderSettingsView() }
        .sheet(isPresented: $showToc) {
            NavigationStack {
                List(chapters) { ch in
                    Button {
                        current = ch
                        showToc = false
                    } label: {
                        HStack {
                            Text(ch.title).foregroundColor(.primary)
                            Spacer()
                            if ch.id == current.id {
                                Image(systemName: "checkmark")
                                    .foregroundColor(.accentColor)
                            }
                            if ch.locked {
                                Image(systemName: "lock.fill")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                        }
                    }
                }
                .navigationTitle("目录")
                .navigationBarTitleDisplayMode(.inline)
            }
        }
        .onAppear {
            store.updateProgress(work: work, chapter: current, total: chapters.count)
        }
        .onChange(of: current) { ch in
            store.updateProgress(work: work, chapter: ch, total: chapters.count)
        }
    }

    private func step(_ d: Int) {
        let i = current.index + d
        guard chapters.indices.contains(i) else { return }
        current = chapters[i]
    }
}

// MARK: 小说阅读（排版跟己阅：字号/行距/段距/边距/背景/页眉页脚）
struct NovelReader: View {
    let work: Work
    let chapter: Chapter
    @ObservedObject var store = Store.shared
    @State private var text = ""
    @State private var title = ""
    @State private var locked = false
    @State private var error: String?
    @State private var loading = true

    private var rs: ReaderSettings { store.settings.reader }
    private var bgColors: [Color] {
        [.white, Color(red: 0.98, green: 0.95, blue: 0.88),
         Color(red: 0.90, green: 0.94, blue: 0.88),
         Color(red: 0.16, green: 0.16, blue: 0.18)]
    }

    var body: some View {
        ZStack {
            if store.readerBg == nil {
                bgColors[max(0, min(rs.bgIndex, bgColors.count - 1))]
                    .ignoresSafeArea()
            }
            if loading {
                ProgressView()
            } else if let error {
                LoadStateView(message: error) { Task { await load() } }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        headerFooter(left: rs.headerLeft, right: rs.headerRight)
                        Text(title.isEmpty ? chapter.title : title)
                            .font(.title3.weight(.bold))
                            .padding(.vertical, 14)
                        ForEach(Array(text.split(separator: "\n").enumerated()),
                                id: \.offset) { _, para in
                            Text(String(para))
                                .font(.system(size: rs.fontSize))
                                .lineSpacing(rs.lineSpacing)
                                .padding(.bottom, rs.paragraphSpacing)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if locked {
                            Text("本章为锁定章节，官网只提供试读预览，全文需在番茄小说 App 内解锁。")
                                .font(.footnote).foregroundColor(.secondary)
                                .padding(.top, 16)
                        }
                        headerFooter(left: rs.footerLeft, right: rs.footerRight)
                            .padding(.top, 20)
                    }
                    .padding(.horizontal, rs.pagePadding)
                    .padding(.vertical, 60)
                    // 无背景图时底色固定，字色按底色定，深色模式不白字白底；
                    // 有背景图时 veil 已按模式罩黑/白，字色跟随系统
                    .foregroundColor(store.readerBg == nil
                                     ? (rs.bgIndex == 3 ? .white : .black)
                                     : .primary)
                }
                .id(chapter.id)
            }
        }
        .task(id: chapter.id) { await load() }
    }

    private func headerFooter(left: String, right: String) -> some View {
        HStack {
            Text(value(left)).font(.caption).foregroundColor(.secondary)
            Spacer()
            Text(value(right)).font(.caption).foregroundColor(.secondary)
        }
    }

    private func value(_ key: String) -> String {
        switch key {
        case "书名": return work.title
        case "章节": return chapter.title
        case "进度": return "\(chapter.index + 1) 章"
        case "时间":
            let f = DateFormatter(); f.dateFormat = "HH:mm"
            return f.string(from: Date())
        default: return ""
        }
    }

    private func load() async {
        loading = true; error = nil
        do {
            let r = try await API.novelContent(itemId: chapter.id)
            title = r.title; text = r.text; locked = r.locked || chapter.locked
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }
}

struct ReaderSettingsView: View {
    @ObservedObject var store = Store.shared
    var body: some View {
        NavigationStack {
            Form {
                Section("排版") {
                    slider("字号", $store.settings.reader.fontSize, 14...28, "%.0f")
                    slider("行距", $store.settings.reader.lineSpacing, 2...20, "%.0f")
                    slider("段距", $store.settings.reader.paragraphSpacing, 0...24, "%.0f")
                    slider("页边距", $store.settings.reader.pagePadding, 8...40, "%.0f")
                }
                Section("背景") {
                    Picker("背景色", selection: $store.settings.reader.bgIndex) {
                        Text("白色").tag(0)
                        Text("米黄").tag(1)
                        Text("护眼绿").tag(2)
                        Text("夜间").tag(3)
                    }
                    BackgroundPickerRow(title: "阅读背景图", reader: true)
                    slider("背景罩浓度", $store.settings.readerVeil, 0...1, "%.2f")
                }
                Section("页眉页脚") {
                    picker("页眉左", $store.settings.reader.headerLeft)
                    picker("页眉右", $store.settings.reader.headerRight)
                    picker("页脚左", $store.settings.reader.footerLeft)
                    picker("页脚右", $store.settings.reader.footerRight)
                    Toggle("系统状态栏常显",
                           isOn: $store.settings.reader.showStatusBar)
                }
            }
            .navigationTitle("阅读排版")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: store.settings) { _ in store.saveSettings() }
            .onDisappear { store.saveSettings() }
        }
    }

    private func slider(_ title: String, _ v: Binding<Double>,
                        _ range: ClosedRange<Double>, _ fmt: String) -> some View {
        HStack {
            Text(title)
            Slider(value: v, in: range)
            Text(String(format: fmt, v.wrappedValue))
                .font(.caption).foregroundColor(.secondary)
                .frame(width: 36, alignment: .trailing)
        }
    }

    private func picker(_ title: String, _ v: Binding<String>) -> some View {
        Picker(title, selection: v) {
            ForEach(["书名", "章节", "进度", "时间", "无"], id: \.self) {
                Text($0).tag($0)
            }
        }
    }
}

// PhotosUI 占位类型（避免在 ReaderSettingsView 里直接持有）

// MARK: 漫画阅读
struct MangaReader: View {
    let work: Work
    let chapter: Chapter
    @State private var images: [String] = []
    @State private var error: String?
    @State private var loading = true

    var body: some View {
        Group {
            if loading {
                ProgressView()
            } else if let error {
                LoadStateView(message: error) { Task { await load() } }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(images, id: \.self) { u in
                            AsyncImage(url: URL(string: u)) { phase in
                                switch phase {
                                case .success(let img):
                                    img.resizable().scaledToFit()
                                case .failure:
                                    Text("图片加载失败")
                                        .foregroundColor(.secondary)
                                        .frame(height: 200)
                                default:
                                    ProgressView().frame(height: 200)
                                }
                            }
                        }
                    }
                }
                .id(chapter.id)
            }
        }
        .task(id: chapter.id) { await load() }
    }

    private func load() async {
        loading = true; error = nil
        do {
            images = try await API.mangaImages(itemId: chapter.id)
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }
}

// MARK: 短剧播放
struct DramaPlayer: View {
    let work: Work
    let chapter: Chapter
    @State private var player: AVPlayer?
    @State private var error: String?
    @State private var loading = true

    var body: some View {
        Group {
            if loading {
                ProgressView()
            } else if let error {
                LoadStateView(message: error) { Task { await load() } }
            } else if let player {
                VideoPlayer(player: player)
                    .ignoresSafeArea()
            }
        }
        .task(id: chapter.id) { await load() }
        .onDisappear { player?.pause() }
    }

    private func load() async {
        loading = true; error = nil
        player?.pause()
        do {
            let url = try await API.dramaPlayURL(seriesId: work.id, vid: chapter.id)
            let asset = AVURLAsset(url: url, options: [
                "AVURLAssetHTTPHeaderFieldsKey": [
                    "User-Agent": API.ua,
                    "Referer": "https://fanqienovel.com/",
                ],
            ])
            let item = AVPlayerItem(asset: asset)
            player = AVPlayer(playerItem: item)
            player?.play()
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }
}
