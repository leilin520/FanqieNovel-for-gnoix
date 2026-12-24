import SwiftUI
import AVKit
import Foundation
import UIKit
import CryptoKit

// MARK: 色板（文字自定义色 / 分隔线自定义色）
private struct PaletteColor {
    let name: String
    let color: Color
    let ui: UIColor
}

private let textPalette: [PaletteColor] = [
    PaletteColor(name: "黑色", color: .black, ui: .black),
    PaletteColor(name: "深灰", color: Color(red: 0.25, green: 0.25, blue: 0.25),
                 ui: UIColor(red: 0.25, green: 0.25, blue: 0.25, alpha: 1)),
    PaletteColor(name: "咖啡棕", color: Color(red: 0.42, green: 0.27, blue: 0.16),
                 ui: UIColor(red: 0.42, green: 0.27, blue: 0.16, alpha: 1)),
    PaletteColor(name: "藏青", color: Color(red: 0.10, green: 0.20, blue: 0.45),
                 ui: UIColor(red: 0.10, green: 0.20, blue: 0.45, alpha: 1)),
    PaletteColor(name: "墨绿", color: Color(red: 0.08, green: 0.35, blue: 0.25),
                 ui: UIColor(red: 0.08, green: 0.35, blue: 0.25, alpha: 1)),
    PaletteColor(name: "酒红", color: Color(red: 0.55, green: 0.12, blue: 0.18),
                 ui: UIColor(red: 0.55, green: 0.12, blue: 0.18, alpha: 1)),
    PaletteColor(name: "白色", color: .white, ui: .white),
]

// 分隔线颜色：0 = 默认（跟随文字色淡化），其余为自定义色板
private let dividerPalette: [PaletteColor] = [
    PaletteColor(name: "默认", color: .secondary, ui: .secondaryLabel),
    PaletteColor(name: "灰色", color: .gray, ui: .gray),
    PaletteColor(name: "棕色", color: Color(red: 0.55, green: 0.38, blue: 0.22),
                 ui: UIColor(red: 0.55, green: 0.38, blue: 0.22, alpha: 1)),
    PaletteColor(name: "蓝色", color: .blue, ui: .blue),
    PaletteColor(name: "绿色", color: .green, ui: .green),
    PaletteColor(name: "红色", color: .red, ui: .red),
    PaletteColor(name: "白色", color: .white, ui: .white),
]

private func clamped<T>(_ v: T, _ lo: T, _ hi: T) -> T where T: Comparable {
    max(lo, min(v, hi))
}

/// 阅读/播放容器：小说排版阅读、漫画图片、短剧 AVPlayer。
/// VStack 布局：顶栏/内容/底栏互不重叠，chrome 隐藏时内容占满；
/// 背景图只做 .background backdrop（ignoresSafeArea），不参与布局。
struct ReaderView: View {
    let work: Work
    // 目录可被后台刷新回写（缓存秒开后追更的新章/新集
    // 当次可见），故是 State 不是 let
    @State var chapters: [Chapter]
    /// 起始章的恢复位置：小说/漫画章内 0...1、短剧秒数。
    /// 只对起始章生效一次（书架直达/详情继续阅读传入；
    /// 目录选章传 0 从头看），切章后不再套用旧位置。
    let startPosition: Double
    let startSeconds: Double
    /// 目录来自缓存时的年龄（秒）；非 nil 且够旧时后台
    /// 刷新目录并回写（见 refreshChaptersIfStale）
    let chaptersCacheAge: TimeInterval?
    /// 会话进度同步回呈现方：锁屏/切后台后宿主可能重建
    /// 视图层级，fullScreenCover 会按呈现项的起始章重新
    /// 建阅读器——呈现项必须跟着当前章/位置走，否则跳回
    /// 打开时的旧章。参数：当前章、章内位置
    /// （小说/漫画 0...1，短剧播放秒数）
    var onSessionChange: (Chapter, Double) -> Void = { _, _ in }
    @State var current: Chapter
    @ObservedObject var store = Store.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showChrome = true
    @State private var hideTask: Task<Void, Never>?
    @State private var showSettings = false
    @State private var showToc = false
    // 分页模式进上一章落到末页（进下一章/目录选章落第一页）
    @State private var startAtLastPage = false
    // 恢复位置只认起始章且只用一次：切走再切回不重套
    @State private var resumeChapterId: String
    @State private var resumeArmed = true
    // 目录后台刷新只跑一次：锁屏解锁视图重现会重跑 .task，
    // 反复刷新回写可能把当前章对齐到变动后的目录
    @State private var didRefreshChapters = false
    // 最近章内位置（子阅读器上报），同步呈现项/进后台落盘用
    @State private var lastPosition: Double = 0
    @State private var reportedChapterId = ""
    @State private var reportedPosition: Double = -1
    // 上一章 id：目录后台刷新把当前章对齐到新 index 时
    // current 值会变但 id 不变，那不是切章，不得重置
    // 位置/同步 0 回呈现项（锁屏后跳回章首的来源之一）
    @State private var lastChapterId: String
    @Environment(\.scenePhase) private var scenePhase

    init(work: Work, chapters: [Chapter], start: Chapter,
         startPosition: Double = 0, startSeconds: Double = 0,
         chaptersCacheAge: TimeInterval? = nil,
         onSessionChange: @escaping (Chapter, Double) -> Void
             = { _, _ in }) {
        self.work = work
        _chapters = State(initialValue: chapters)
        self.startPosition = startPosition
        self.startSeconds = startSeconds
        self.chaptersCacheAge = chaptersCacheAge
        self.onSessionChange = onSessionChange
        _current = State(initialValue: start)
        _resumeChapterId = State(initialValue: start.id)
        _lastChapterId = State(initialValue: start.id)
        // 最近位置先种起始恢复值：子阅读器还没上报（短剧
        // 加载中/小说首帧前）就锁屏时，scenePhase 强制
        // 同步不得把呈现项的秒数/位置冲成 0，解锁重建
        // 就跳回集首/章首
        let initialPos = work.kind == .drama
            ? startSeconds : startPosition
        _lastPosition = State(initialValue: initialPos)
        _reportedChapterId = State(initialValue: start.id)
        _reportedPosition = State(initialValue: initialPos)
    }

    /// 当前章应恢复的位置（非起始章/已切过章一律 0；
    /// id 判断同时挡住切章瞬间子视图先于 onChange 重绘）
    private var resumePosition: Double {
        // 已上报过当前章位置（读过/切过章）就认最近值：
        // 子阅读器被重建而本层还在时，起始位置已过期，
        // 认它会跳回打开时的旧位置；切章瞬间上报的还是
        // 旧章 id，走下面起始章判断，新章从头开始
        if reportedChapterId == current.id { return lastPosition }
        return resumeArmed && current.id == resumeChapterId
            ? startPosition : 0
    }
    private var resumeSeconds: Double {
        // 同上：短剧锁屏重载播放器时认最近上报秒数，
        // 切过集后起始秒数已过期（原先切集后锁屏解锁
        // 重载从 0 播，就是这里被 resumeArmed 挡掉）
        if reportedChapterId == current.id { return lastPosition }
        return resumeArmed && current.id == resumeChapterId
            ? startSeconds : 0
    }

    /// 状态栏实际是否显示（常显开关开，或 chrome 显示时）
    private var statusBarVisible: Bool {
        store.settings.reader.showStatusBar || showChrome
    }

    var body: some View {
        VStack(spacing: 0) {
            if showChrome {
                topBar
            }
            Group {
                switch work.kind {
                case .novel:
                    NovelReader(work: work, chapter: current,
                                total: chapters.count,
                                statusBarVisible: statusBarVisible,
                                chromeVisible: showChrome,
                                startAtLastPage: startAtLastPage,
                                initialFraction: resumePosition,
                                onPrevChapter: { step(-1) },
                                onNextChapter: { step(1) },
                                onToggleChrome: {
                                    withAnimation { showChrome.toggle() }
                                },
                                onPosition: { notePosition($0) })
                case .manga:
                    MangaReader(work: work, chapter: current,
                                initialFraction: resumePosition,
                                onPosition: { notePosition($0) })
                case .drama:
                    DramaPlayer(work: work, chapter: current,
                                startSeconds: resumeSeconds,
                                chromeVisible: showChrome,
                                onPlaying: { scheduleChromeHide() },
                                onBlocked: { showChromeNow() },
                                onInteract: { scheduleChromeHide() },
                                onSeconds: { noteSeconds($0) })
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { tapContent() }
            .overlay {
                // 短剧上下栏隐藏时：点中间唤出（第一下只唤栏，
                // 之后自定义控件照常可用）
                if work.kind == .drama, !showChrome {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { showChromeNow()
                                          scheduleChromeHide() }
                }
            }
            if showChrome {
                bottomBar
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            BackgroundLayer(image: store.readerBg,
                            veil: store.settings.readerVeil)
                .ignoresSafeArea()
        }
        .statusBar(hidden: !statusBarVisible)
        .sheet(isPresented: $showSettings) { ReaderSettingsView() }
        .sheet(isPresented: $showToc) {
            NavigationStack {
                ScrollViewReader { proxy in
                    List(chapters) { ch in
                        Button {
                            startAtLastPage = false
                            current = ch
                            showToc = false
                        } label: {
                            HStack {
                                Text(ch.title)
                                    .fontWeight(ch.id == current.id
                                        ? .semibold : .regular)
                                    .foregroundColor(
                                        ch.id == current.id
                                            ? .accentColor : .primary)
                                Spacer()
                                if ch.id == current.id {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(.accentColor)
                                }
                            }
                        }
                        .id("toc-" + ch.id)
                        .listRowBackground(ch.id == current.id
                            ? Color.accentColor.opacity(0.12)
                            : Color(.systemBackground))
                    }
                    .navigationTitle(work.kind == .drama
                        ? "选集" : "目录")
                    .navigationBarTitleDisplayMode(.inline)
                    .onAppear {
                        // 打开目录定位已读到的章/集居中
                        // （lei 规格）；长目录首帧未排版完
                        // scrollTo 可能落空，延时重试校准
                        let id = "toc-" + current.id
                        for delay in [0.05, 0.25, 0.6] {
                            DispatchQueue.main.asyncAfter(
                                deadline: .now() + delay) {
                                proxy.scrollTo(id, anchor: .center)
                            }
                        }
                    }
                }
            }
        }
        .onAppear {
            store.updateProgress(work: work, chapter: current, total: chapters.count)
            if work.kind == .drama { scheduleChromeHide() }
        }
        .task { await refreshChaptersIfStale() }
        .onDisappear { hideTask?.cancel() }
        .onChange(of: scenePhase) { phase in
            // 锁屏/切后台：onDisappear 不一定触发，先把当前
            // 章与位置落盘并同步呈现项，解锁重建也接得上
            if phase != .active {
                store.updateProgress(work: work, chapter: current,
                                     total: chapters.count)
                reportSession(force: true)
            }
        }
        .onChange(of: current) { ch in
            // 同章仅 index 对齐（目录后台刷新）：不是切章，
            // 不重置位置、不把 0 同步回呈现项，只更新总数
            guard ch.id != lastChapterId else {
                store.updateProgress(work: work, chapter: ch,
                                     total: chapters.count)
                return
            }
            lastChapterId = ch.id
            // 切章后起始章的恢复位置作废（切回从头/落末页）
            resumeArmed = false
            lastPosition = 0
            reportSession(force: true)
            store.updateProgress(work: work, chapter: ch, total: chapters.count)
            if work.kind == .drama {
                showChromeNow()
                scheduleChromeHide()
            }
        }
    }

    /// 点内容区：小说/漫画切换上下栏；短剧显示时点按立即隐藏，
    /// 隐藏时由 overlay 唤出（见 body）。
    private func tapContent() {
        // 小说分页模式：点按分区（左/中/右）在 NovelReader 内处理，
        // 这里不切换 chrome，避免和翻页点按打架
        if work.kind == .novel,
           store.settings.reader.pageModeIndex != 0 {
            return
        }
        if work.kind == .drama {
            if showChrome {
                hideTask?.cancel()
                withAnimation { showChrome = false }
            }
        } else {
            withAnimation { showChrome.toggle() }
        }
    }

    private func showChromeNow() {
        hideTask?.cancel()
        withAnimation { showChrome = true }
    }

    /// 短剧开始播放后上下栏自动隐藏：显示后 3 秒无操作隐藏
    private func scheduleChromeHide() {
        guard work.kind == .drama else { return }
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation { showChrome = false }
        }
    }

    private var topBar: some View {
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
    }

    private var bottomBar: some View {
        HStack {
            Button("上一\(work.kind == .drama ? "集" : "章")") {
                step(-1)
            }
            .disabled(current.index <= 0)
            Spacer()
            Button(work.kind == .drama ? "选集" : "目录") {
                showToc = true
            }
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

    /// 子阅读器上报章内位置：记下最近值，变化够大才同步
    /// 呈现项（避免每帧重绘呈现方）
    private func notePosition(_ f: Double) {
        lastPosition = f
        // 进后台时子阅读器的上报可能是最后一笔，强制同步
        reportSession(force: scenePhase != .active)
    }

    /// 短剧播放秒数上报（播放器已按约 5 秒/强制节流）：
    /// 同步呈现项的 seconds，锁屏重建/重载按最近秒数
    /// 续播，不跳回打开时的秒数或集首
    private func noteSeconds(_ sec: Double) {
        lastPosition = sec
        reportSession(force: true)
    }

    private func reportSession(force: Bool) {
        guard force || reportedChapterId != current.id
                || abs(lastPosition - reportedPosition) >= 0.02
        else { return }
        reportedChapterId = current.id
        reportedPosition = lastPosition
        onSessionChange(current, lastPosition)
    }

    /// 缓存目录后台刷新回写：拉到新目录且当前章还在
    /// （或条数变多）才替换，当前章按 id 对齐新 index，
    /// 不打断正在看的章/集；新目录对不上当前章又没变多
    /// 时不换，避免目录闪变/串章
    @MainActor private func refreshChaptersIfStale() async {
        guard !didRefreshChapters else { return }
        didRefreshChapters = true
        guard let age = chaptersCacheAge, age >= 300 else { return }
        guard let fresh = await API.refreshChaptersInBackground(
            kind: work.kind, id: work.id, age: age),
              !fresh.isEmpty, fresh != chapters else { return }
        if let cur = fresh.first(where: { $0.id == current.id }) {
            chapters = fresh
            if cur.index != current.index { current = cur }
            store.updateProgress(work: work, chapter: current,
                                 total: chapters.count)
        }
        // 当前章在新目录里对不上时整份不换：换了目录而
        // current 还指旧条目，上一/下一章会按旧 index
        // 落到错章（锁屏后刷新回写跳章的来源之一）
    }

    private func step(_ d: Int) {
        let i = current.index + d
        guard chapters.indices.contains(i) else { return }
        startAtLastPage = d < 0
        current = chapters[i]
    }
}

// MARK: 小说阅读（排版补齐己阅项，全部实际生效）
struct NovelReader: View {
    let work: Work
    let chapter: Chapter
    let total: Int
    let statusBarVisible: Bool
    var chromeVisible: Bool = true
    var startAtLastPage: Bool = false
    /// 书架直达恢复的章内位置 0...1（仅起始章非 0）
    var initialFraction: Double = 0
    var onPrevChapter: () -> Void = {}
    var onNextChapter: () -> Void = {}
    var onToggleChrome: () -> Void = {}
    var onPosition: (Double) -> Void = { _ in }
    @ObservedObject var store = Store.shared
    @Environment(\.scenePhase) private var scenePhase
    // 已加载完成的章节 id：锁屏解锁视图重现会重跑
    // .task(id:)，同章已加载不得重载重置页码/位置
    @State private var loadedChapterId: String?
    // 分页模式状态
    @State private var pageIndex = 0
    @State private var dragX: CGFloat = 0
    @State private var pageSize: CGSize = .zero
    // 落末页已应用的章节 id（分页尺寸确定后应用一次）
    @State private var appliedLastFor: String?
    // 模式切换时待恢复的章节进度（滚动↔分页保留位置）
    @State private var pendingFraction: Double?
    // 滚动恢复未落地前的目标位置：恢复滚动生效前测量值
    // 在章首附近，不得写回把已存位置冲掉；落地后清 nil
    @State private var scrollRestoreTarget: Double?
    @State private var lastPageMode = 0
    @State private var text = ""
    @State private var title = ""
    @State private var locked = false
    @State private var error: String?
    @State private var loading = true
    // 段落处理管线结果（缓存，避免滚动刷新时反复处理全文）
    @State private var paras: [String] = []
    @State private var displayTitle = ""
    // 本章滚动进度 0...1（页眉页脚「章节进度」）
    @State private var chapterFraction: Double = 0
    @State private var viewportHeight: CGFloat = 0
    // 分页结果缓存（引用型，渲染中可写）：精确测量分页较贵，
    // 拖动翻页每帧重算会卡，输入不变直接复用
    /// 分页片段：paraStart 标记是否段落开头。长段切分后
    /// 跨页的续段 paraStart=false，页首不缩进；只有段落
    /// 开头才首行缩进
    struct PagePara {
        let text: String
        let paraStart: Bool
    }
    final class PageCache { var key = ""; var pages: [[PagePara]] = [] }
    @State private var pageCache = PageCache()
    @State private var loadSeq = 0
    // 试读预览升级全文时递增，强制滚动/分页容器重建
    // 以消费待恢复位置（同章 id 不变，onAppear 不重跑）
    @State private var contentEpoch = 0
    @State private var upgradingLocked = false
    @State private var lockedRetryCount = 0

    private var rs: ReaderSettings { store.settings.reader }
    private var bgColors: [Color] {
        [.white, Color(red: 0.98, green: 0.95, blue: 0.88),
         Color(red: 0.90, green: 0.94, blue: 0.88),
         Color(red: 0.16, green: 0.16, blue: 0.18)]
    }

    // 文字颜色：跟随内容（无背景图按底色定字色，有背景图跟随系统）或自定义色板
    private var textUIColor: UIColor {
        if rs.textColorFollow {
            if store.readerBg == nil {
                return rs.bgIndex == 3 ? .white : .black
            }
            return .label
        }
        return textPalette[clamped(rs.textColorIndex, 0, textPalette.count - 1)].ui
    }
    private var textColor: Color { Color(uiColor: textUIColor) }
    private var textColorKey: String {
        rs.textColorFollow
            ? "follow-\(rs.bgIndex)-\(store.readerBg == nil)"
            : "custom-\(rs.textColorIndex)"
    }
    private var dividerColor: Color {
        let i = clamped(rs.dividerColorIndex, 0, dividerPalette.count - 1)
        return i == 0 ? textColor.opacity(0.35) : dividerPalette[i].color
    }
    /// 段间分隔线实际条数（开关关 = 无）
    private var separatorCount: Int {
        rs.dividerOn ? clamped(rs.separatorLines, 0, 3) : 0
    }
    /// 页末匀空白：滚动阅读没有页末，空白匀入行距（+2pt）
    private var effectiveLineSpacing: Double {
        rs.lineSpacing + (rs.justifyBlank ? 2 : 0)
    }

    private func headerFooterVisible(_ mode: String) -> Bool {
        switch mode {
        case "隐藏": return false
        case "状态栏显示时隐藏": return !statusBarVisible
        default: return true
        }
    }
    private var footerKeys: (String, String, String) {
        // 共享布局：页脚三格跟随页眉
        rs.shareLayout
            ? (rs.headerLeft, rs.headerMid, rs.headerRight)
            : (rs.footerLeft, rs.footerMid, rs.footerRight)
    }

    var body: some View {
        VStack(spacing: 0) {
            if headerFooterVisible(rs.headerShow) {
                HeaderFooterRow(left: rs.headerLeft, mid: rs.headerMid,
                                right: rs.headerRight,
                                book: work.title, chapterTitle: chapter.title,
                                index: chapter.index, total: total,
                                chapterFraction: chapterFraction,
                                color: textColor.opacity(0.65))
                    // 边距为 0 就抵拢：不叠加任何额外间距
                    .padding(.top, rs.headerTopMargin)
                    .padding(.leading, rs.marginLeft)
                    .padding(.trailing, rs.marginRight)
                    .padding(.bottom, 0)
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if headerFooterVisible(rs.footerShow) {
                HeaderFooterRow(left: footerKeys.0, mid: footerKeys.1,
                                right: footerKeys.2,
                                book: work.title, chapterTitle: chapter.title,
                                index: chapter.index, total: total,
                                chapterFraction: chapterFraction,
                                color: textColor.opacity(0.65))
                    .padding(.top, 0)
                    .padding(.leading, rs.marginLeft)
                    .padding(.trailing, rs.marginRight)
                    .padding(.bottom, rs.footerBottomMargin)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // 上下栏隐藏时忽略上下安全区：页眉上边距/页脚下边距为 0
        // 就真正抵拢屏幕上下边，不被状态栏/Home 条安全区顶开；
        // 上下栏显示时不忽略，页眉页脚紧贴上下栏。
        // 例外：系统状态栏常显时顶部不忽略，否则页眉边距 0
        // 会压到状态栏/灵动岛上（此时 0 = 抵拢状态栏下沿）
        .ignoresSafeArea(.container,
                         edges: chromeVisible ? []
                             : (statusBarVisible ? [.bottom]
                                : [.top, .bottom]))
        .foregroundColor(textColor)
        .background {
            // 无背景图时底色铺满（含安全区）；有背景图时透明，露出 ReaderView 的 backdrop
            if store.readerBg == nil {
                bgColors[clamped(rs.bgIndex, 0, bgColors.count - 1)]
                    .ignoresSafeArea()
            }
        }
        .task(id: chapter.id) { await load() }
        .onChange(of: rs) { _ in reprocess() }
        .onChange(of: rs.pageModeIndex) { mode in
            // 滚动↔分页切换保留阅读位置：记下当前章节进度，
            // 新模式就绪后按进度换算页码/滚动位置
            if (lastPageMode == 0) != (mode == 0) {
                pendingFraction = chapterFraction
                // 切回滚动同样要防恢复落地前的章首测量值
                // 把位置写回 0 附近
                if mode == 0, chapterFraction > 0.01 {
                    scrollRestoreTarget = chapterFraction
                }
            }
            lastPageMode = mode
        }
        // 章内位置落盘（书架直达恢复用）：滚动靠测量节流、
        // 分页靠翻页同步，这里统一写，Store 再按 1% 节流。
        // 试读预览时不落盘/不上报：预览只有一页，进度会
        // 被同步成 0，把全文时存好的位置冲掉
        .onChange(of: chapterFraction) { f in
            guard !locked else { return }
            store.updatePosition(work: work, chapterId: chapter.id,
                                 position: f)
            onPosition(f)
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active {
                if !locked {
                    store.updatePosition(work: work,
                                         chapterId: chapter.id,
                                         position: chapterFraction,
                                         force: true)
                    onPosition(chapterFraction)
                }
            } else if locked {
                // 解锁回前台且还在试读预览：再试升级全文
                // （长锁屏后核心/网络刚醒，第一次常失败）
                Task { await upgradeLocked() }
            }
        }
        .onDisappear {
            // 退出补最后一笔（节流可能差 <1%）；恢复未落地
            // 时 chapterFraction 仍是目标值，写回无害；
            // 试读预览不写，保住全文位置
            if !locked {
                store.updatePosition(work: work, chapterId: chapter.id,
                                     position: chapterFraction,
                                     force: true)
            }
        }
        .onAppear { lastPageMode = rs.pageModeIndex }
        .onAppear { UIDevice.current.isBatteryMonitoringEnabled = true }
    }

    @ViewBuilder
    private var content: some View {
        if loading {
            // 加载中也要能点出上下栏（分页模式父层点按被
            // early-return 挡住，这里不接就是死路）
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { onToggleChrome() }
        } else if let error {
            LoadStateView(message: error) {
                Task { await load(force: true) }
            }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { onToggleChrome() }
        } else if rs.pageModeIndex != 0 {
            pagedContent
        } else {
            ScrollViewReader { scrollProxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    // 章前距 + 上边距
                    Color.clear.frame(height: rs.chapterTop + rs.marginTop)
                    Text(displayTitle)
                        .font(.system(size: rs.fontSize * rs.titleScale,
                                      weight: .bold))
                        .kerning(rs.charSpacing)
                        .multilineTextAlignment(titleTextAlignment)
                        .frame(maxWidth: .infinity,
                               alignment: titleFrameAlignment)
                        .padding(.bottom, rs.titleBottom)
                    ForEach(Array(paras.enumerated()), id: \.offset) { idx, para in
                        VStack(alignment: .leading, spacing: 0) {
                            ParaLabel(text: para,
                                      fontSize: rs.fontSize,
                                      weightIndex: rs.fontWeightIndex,
                                      kerning: rs.charSpacing,
                                      lineSpacing: effectiveLineSpacing,
                                      alignIndex: rs.alignIndex,
                                      indentChars: rs.indentChars,
                                      uiColor: textUIColor,
                                      colorKey: textColorKey)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if idx < paras.count - 1 {
                                if separatorCount > 0 {
                                    VStack(spacing: 3) {
                                        ForEach(0..<separatorCount, id: \.self) { _ in
                                            Rectangle()
                                                .fill(dividerColor)
                                                .frame(height: 0.5)
                                        }
                                    }
                                    .padding(.vertical,
                                             max(2, rs.paragraphSpacing / 2))
                                } else {
                                    Color.clear.frame(height: rs.paragraphSpacing)
                                }
                            }
                        }
                        .id(idx)
                    }
                    if locked {
                        Text("本章全文暂时没取到，先显示试读预览，稍后重试可读全文。")
                            .font(.footnote).foregroundColor(.secondary)
                            .padding(.top, 16)
                    }
                    // 章后距 + 下边距
                    Color.clear.frame(height: rs.chapterBottom + rs.marginBottom)
                }
                .padding(.leading, rs.marginLeft)
                .padding(.trailing, rs.marginRight)
                .background {
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: ScrollMetricsKey.self,
                            value: ScrollMetrics(
                                minY: geo.frame(in: .named("novelScroll")).minY,
                                height: geo.size.height))
                    }
                }
            }
            .coordinateSpace(name: "novelScroll")
            .background {
                GeometryReader { geo in
                    Color.clear.preference(key: ViewportHeightKey.self,
                                           value: geo.size.height)
                }
            }
            .onPreferenceChange(ViewportHeightKey.self) { h in
                viewportHeight = h
            }
            .onPreferenceChange(ScrollMetricsKey.self) { m in
                let range = m.height - viewportHeight
                let f = range > 1 ? clamped(Double(-m.minY / range), 0, 1) : 0
                // 恢复滚动未落地：章首附近的测量值先不采信，
                // 免得把已存位置冲掉；滚到目标附近即解除，
                // 内容短到不用滚（range<=1）也解除防卡死
                if let target = scrollRestoreTarget {
                    if range <= 1 || f >= target - 0.05 {
                        scrollRestoreTarget = nil
                    } else {
                        return
                    }
                }
                // 节流：变化够大才刷新，避免滚动时整页重绘
                if abs(f - chapterFraction) > 0.005 {
                    chapterFraction = f
                }
            }
            .id("\(chapter.id)-\(contentEpoch)")
            .onAppear {
                // 分页切回滚动：按切换前章节进度恢复滚动位置
                if let f = pendingFraction, f > 0.01,
                   !paras.isEmpty {
                    pendingFraction = nil
                    let idx = clamped(
                        Int((f * Double(paras.count - 1)).rounded()),
                        0, paras.count - 1)
                    DispatchQueue.main.async {
                        scrollProxy.scrollTo(idx, anchor: .top)
                    }
                    // 段落下标换算的像素进度与目标可能差
                    // 超过测量守卫阈值，超时兜底解除守卫，
                    // 免得位置保存被长期挡住
                    DispatchQueue.main.asyncAfter(
                        deadline: .now() + 0.6) {
                        scrollRestoreTarget = nil
                    }
                } else {
                    pendingFraction = nil
                    scrollRestoreTarget = nil
                }
            }
            }
        }
    }

    // MARK: 分页阅读（左右/覆盖/滑动/仿真/无动画）
    /// 精确测量分页：用与 ParaLabel 相同的字体/字距/行距/缩进
    /// 实测每段高度，按页高填满，长段二分切分填满本页，
    /// 页末只剩不到一行空白（旧估算分页留白约 1/3 页）。
    private func measuredHeight(_ text: String, width: CGFloat,
                                title: Bool = false,
                                indent: Bool = true) -> CGFloat {
        let weights: [UIFont.Weight] = [.light, .regular, .bold]
        let aligns: [NSTextAlignment] = [.justified, .left, .center, .right]
        let style = NSMutableParagraphStyle()
        style.alignment = title ? .left
            : aligns[clamped(rs.alignIndex, 0, aligns.count - 1)]
        style.lineSpacing = title ? 0 : CGFloat(effectiveLineSpacing)
        style.lineBreakMode = .byWordWrapping
        style.firstLineHeadIndent = (title || !indent) ? 0
            : CGFloat(rs.indentChars * rs.fontSize)
        let font = title
            ? UIFont.systemFont(ofSize: CGFloat(rs.fontSize * rs.titleScale),
                                weight: .bold)
            : UIFont.systemFont(
                ofSize: CGFloat(rs.fontSize),
                weight: weights[clamped(rs.fontWeightIndex,
                                        0, weights.count - 1)])
        let attr = NSAttributedString(string: text, attributes: [
            .font: font,
            .kern: NSNumber(value: rs.charSpacing),
            .paragraphStyle: style,
        ])
        let rect = attr.boundingRect(
            with: CGSize(width: width,
                         height: CGFloat.greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil)
        return ceil(rect.height)
    }

    private func paginate() -> [[PagePara]] {
        guard pageSize.width > 50, pageSize.height > 50,
              !paras.isEmpty else {
            return paras.isEmpty
                ? [[]]
                : [paras.map { PagePara(text: $0, paraStart: true) }]
        }
        let key = "\(chapter.id)|\(paras.count)|"
            + "\(paras.joined().hashValue)|\(displayTitle)|"
            + "\(Int(pageSize.width))x\(Int(pageSize.height))|"
            + "\(rs.fontSize)|\(rs.charSpacing)|\(effectiveLineSpacing)|"
            + "\(rs.paragraphSpacing)|\(rs.indentChars)|\(rs.alignIndex)|"
            + "\(rs.fontWeightIndex)|\(rs.marginLeft)|\(rs.marginRight)|"
            + "\(rs.marginTop)|\(rs.marginBottom)|\(rs.chapterTop)|"
            + "\(rs.titleScale)|\(rs.titleBottom)|\(separatorCount)|\(locked)"
        if pageCache.key == key { return pageCache.pages }

        let textWidth = max(60, pageSize.width - rs.marginLeft
                            - rs.marginRight)
        // -4 安全边：UILabel 实际高与 boundingRect 可能差几 pt，
        // 防末行被裁；仍只剩不到一行空白
        // locked 末页额外渲染试读提示（footnote + 上距 16，约 36pt），
        // 不预留会被裁；锁定章是短预览，每页都扣也无妨
        let capacity = max(80, pageSize.height - rs.chapterTop
                           - rs.marginTop - rs.marginBottom - 4
                           - (locked ? 40 : 0))
        let gap: CGFloat = separatorCount > 0
            ? CGFloat(separatorCount) * 0.5
                + CGFloat(max(0, separatorCount - 1)) * 3
                + max(2, rs.paragraphSpacing / 2) * 2
            : CGFloat(rs.paragraphSpacing)
        let lineHeight = measuredHeight("字", width: textWidth)

        var pages: [[PagePara]] = []
        var page: [PagePara] = []
        var used = measuredHeight(displayTitle, width: textWidth,
                                  title: true)
            + CGFloat(rs.titleBottom)
        // 当前页还压着标题（首屏）：剩余不足一行时标题独占一页，
        // 不能强塞正文（溢出被裁的字下一页不会重现，等于丢字）
        var titlePending = true
        // 队列元素带段首标记：整段移页标记不变，切分后
        // 续段标记 false（跨页页首不缩进）
        var queue: [(String, Bool)] = paras.map { ($0, true) }
        while !queue.isEmpty {
            let (para, paraStart) = queue.removeFirst()
            let lead = page.isEmpty ? 0 : gap
            let h = measuredHeight(para, width: textWidth,
                                   indent: paraStart)
            if used + lead + h <= capacity {
                page.append(PagePara(text: para,
                                     paraStart: paraStart))
                used += lead + h
                continue
            }
            // 整段装不下：切分填满本页剩余高度
            let remain = capacity - used - lead
            if remain < lineHeight {
                // 剩余不到一行：整段进下一页
                if !page.isEmpty || titlePending {
                    pages.append(page)
                    page = []
                    used = 0
                    titlePending = false
                    queue.insert((para, paraStart), at: 0)
                    continue
                }
            }
            let chars = Array(para)
            var lo = 1
            var hi = chars.count - 1
            var take = 0
            while lo <= hi {
                let mid = (lo + hi) / 2
                let chunk = String(chars[0..<mid])
                if measuredHeight(chunk, width: textWidth,
                                  indent: paraStart) <= remain {
                    take = mid
                    lo = mid + 1
                } else {
                    hi = mid - 1
                }
            }
            if take <= 0 {
                if !page.isEmpty || titlePending {
                    pages.append(page)
                    page = []
                    used = 0
                    titlePending = false
                    queue.insert((para, paraStart), at: 0)
                    continue
                }
                // 空页也塞不下一行（极端边距/横屏矮屏）：只塞 1 字
                // 保证进展，溢出最小（旧强塞 20 字必裁字丢字）
                take = 1
            }
            if take >= chars.count {
                page.append(PagePara(text: para,
                                     paraStart: paraStart))
            } else {
                page.append(PagePara(
                    text: String(chars[0..<take]),
                    paraStart: paraStart))
                // 续段不是段落开头：下一页页首不缩进
                queue.insert((String(chars[take...]), false),
                             at: 0)
            }
            pages.append(page)
            page = []
            used = 0
            titlePending = false
        }
        if !page.isEmpty || pages.isEmpty { pages.append(page) }
        pageCache.key = key
        pageCache.pages = pages
        return pages
    }

    @ViewBuilder
    private var pagedContent: some View {
        let pages = paginate()
        let mode = clamped(rs.pageModeIndex, 1, 5)
        // 页数变少（调大字号/隐藏上下栏/旋转）时 pageIndex
        // 可能暂时越界，onChange 钳制在渲染之后才跑，渲染
        // 必须全程用 safeIndex，否则相邻页下标越界崩溃
        let safeIndex = clamped(pageIndex, 0, pages.count - 1)
        GeometryReader { geo in
            ZStack {
                // 覆盖/仿真：目标页垫在下面
                if mode == 2 || mode == 4 {
                    if dragX < 0, safeIndex + 1 < pages.count {
                        pageView(pages[safeIndex + 1],
                                 isFirst: false,
                                 isLast: safeIndex + 1
                                     == pages.count - 1)
                            .id("page-\(safeIndex + 1)")
                    } else if dragX > 0, safeIndex > 0 {
                        pageView(pages[safeIndex - 1],
                                 isFirst: safeIndex - 1 == 0,
                                 isLast: false)
                            .id("page-\(safeIndex - 1)")
                    }
                }
                // 左右/滑动：相邻页跟随拖动
                if mode == 1 || mode == 3 {
                    if safeIndex > 0 {
                        pageView(pages[safeIndex - 1],
                                 isFirst: safeIndex - 1 == 0,
                                 isLast: false)
                            .id("page-\(safeIndex - 1)")
                            .offset(x: -geo.size.width + dragX)
                    }
                    if safeIndex + 1 < pages.count {
                        pageView(pages[safeIndex + 1],
                                 isFirst: false,
                                 isLast: safeIndex + 1
                                     == pages.count - 1)
                            .id("page-\(safeIndex + 1)")
                            .offset(x: geo.size.width + dragX)
                    }
                }
                pageView(pages[safeIndex],
                         isFirst: safeIndex == 0,
                         isLast: safeIndex == pages.count - 1)
                    .id("page-\(safeIndex)")
                    .offset(x: mode == 5 ? 0 : dragX)
                    .rotation3DEffect(
                        .degrees(mode == 4
                                 ? clamped(
                                     Double(-dragX
                                            / max(1, geo.size.width))
                                         * 55, -70, 70)
                                 : 0),
                        axis: (x: 0, y: 1, z: 0),
                        anchor: dragX < 0 ? .leading : .trailing,
                        perspective: 0.6)
                    .shadow(color: .black.opacity(
                        (mode == 2 || mode == 4) && dragX != 0 ? 0.25 : 0),
                            radius: 12, x: dragX < 0 ? -4 : 4)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .contentShape(Rectangle())
            .gesture(pageGesture(width: geo.size.width,
                                 pageCount: pages.count,
                                 current: safeIndex))
            .onAppear {
                // 首次出现时 pages 是用零尺寸算的（只有 1 页），
                // 不能拿它消费落末页/进度恢复，等尺寸就绪后
                // pages.count 变化时再应用
                let sizeWasZero = pageSize.width <= 50
                pageSize = geo.size
                if !sizeWasZero {
                    applyPendingPage(pages.count)
                    syncPageFraction(pages.count)
                }
            }
            .onChange(of: geo.size) { size in
                pageSize = size
                // 短章分页前后都是 1 页，pages.count 不变化，
                // 只靠 count 变化消费落末页/进度恢复会残留到
                // 之后改字号时突然跳页；尺寸就绪后按新尺寸
                // 重算页数再应用一次
                DispatchQueue.main.async {
                    // 只消费待恢复状态，不做页数锚定（那条路由
                    // pages.count 变化走），免得每次尺寸变化都跳页
                    if pendingFraction != nil
                        || (startAtLastPage
                            && appliedLastFor != chapter.id) {
                        applyPendingPage(paginate().count)
                    }
                }
            }
            .onChange(of: pages.count) { count in
                applyPendingPage(count)
                syncPageFraction(count)
            }
        }
        .id("\(chapter.id)-\(contentEpoch)")
    }

    /// 分页就绪后应用待恢复位置：进上一章落末页优先，
    /// 其次模式切换的进度换算，再次按旧进度锚定新页数
    /// （改字号/隐藏上下栏重新分页不漂移）
    private func applyPendingPage(_ count: Int) {
        // 加载中/空段落时页数是假的（1 页），不能消费
        // 落末页/进度恢复，等正文就绪后 count 变化再应用
        guard count > 0, pageSize.width > 50,
              !loading, !paras.isEmpty else { return }
        // pendingFraction 是刚发生的模式切换，先于落末页：
        // 滚动模式进上一章从未消费落末页，之后切分页不能
        // 无视当前滚动位置直接跳末页
        if pendingFraction == nil,
           startAtLastPage, appliedLastFor != chapter.id {
            appliedLastFor = chapter.id
            pageIndex = count - 1
            return
        }
        if let f = pendingFraction {
            pendingFraction = nil
            pageIndex = count > 1
                ? clamped(Int((f * Double(count - 1)).rounded()),
                          0, count - 1)
                : 0
            return
        }
        // 页数变化（改字号/行距、上下栏显隐、旋转）：按
        // 旧章节进度锚定新页码，位置不整体漂移
        if count > 1 {
            pageIndex = clamped(
                Int((chapterFraction * Double(count - 1)).rounded()),
                0, count - 1)
        } else {
            pageIndex = 0
        }
    }

    private func pageView(_ pageParas: [PagePara],
                          isFirst: Bool,
                          isLast: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: rs.chapterTop + rs.marginTop)
            if isFirst {
                Text(displayTitle)
                    .font(.system(size: rs.fontSize * rs.titleScale,
                                  weight: .bold))
                    .kerning(rs.charSpacing)
                    .multilineTextAlignment(titleTextAlignment)
                    .frame(maxWidth: .infinity,
                           alignment: titleFrameAlignment)
                    .padding(.bottom, rs.titleBottom)
            }
            ForEach(Array(pageParas.enumerated()), id: \.offset) { idx, para in
                ParaLabel(text: para.text,
                          fontSize: rs.fontSize,
                          weightIndex: rs.fontWeightIndex,
                          kerning: rs.charSpacing,
                          lineSpacing: effectiveLineSpacing,
                          alignIndex: rs.alignIndex,
                          // 只有段落开头缩进；跨页续段
                          // 落在页首也不缩进
                          indentChars: para.paraStart
                              ? rs.indentChars : 0,
                          uiColor: textUIColor,
                          colorKey: textColorKey)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if idx < pageParas.count - 1 {
                    if separatorCount > 0 {
                        VStack(spacing: 3) {
                            ForEach(0..<separatorCount, id: \.self) { _ in
                                Rectangle()
                                    .fill(dividerColor)
                                    .frame(height: 0.5)
                            }
                        }
                        .padding(.vertical,
                                 max(2, rs.paragraphSpacing / 2))
                    } else {
                        Color.clear.frame(height: rs.paragraphSpacing)
                    }
                }
            }
            if locked, isLast {
                Text("本章全文暂时没取到，先显示试读预览，稍后重试可读全文。")
                    .font(.footnote).foregroundColor(.secondary)
                    .padding(.top, 16)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, rs.marginLeft)
        .padding(.trailing, rs.marginRight)
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: .topLeading)
        .background {
            // 每页必须不透明：有背景图时给背景图+罩，
            // 否则覆盖/仿真拖动时下层页文字透过上层叠印
            if store.readerBg == nil {
                bgColors[clamped(rs.bgIndex, 0, bgColors.count - 1)]
            } else {
                BackgroundLayer(image: store.readerBg,
                                veil: store.settings.readerVeil)
            }
        }
    }

    private func syncPageFraction(_ count: Int) {
        chapterFraction = count > 1
            ? Double(clamped(pageIndex, 0, count - 1)) / Double(count - 1)
            : 0
    }

    /// 分页手势：拖动跟手翻页；轻点左/右三分之一翻页、
    /// 点中间切换上下栏。首末页再翻进上一/下一章。
    private func pageGesture(width: CGFloat, pageCount: Int,
                             current: Int) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if rs.pageModeIndex == 5 { return }
                // 首末页拖动加阻尼
                var x = value.translation.width
                if (current == 0 && x > 0)
                    || (current >= pageCount - 1 && x < 0) {
                    x /= 3
                }
                // 钳制拖动距离，页不拖出屏外、仿真不翻过垂直面
                dragX = clamped(x, -width * 1.05, width * 1.05)
            }
            .onEnded { value in
                let dx = value.translation.width
                let predicted = value.predictedEndTranslation.width
                if abs(dx) < 12, abs(value.translation.height) < 12 {
                    // 轻点分区
                    dragX = 0
                    let x = value.startLocation.x
                    if x < width / 3 {
                        turnPage(-1, pageCount: pageCount, current: current)
                    } else if x > width * 2 / 3 {
                        turnPage(1, pageCount: pageCount, current: current)
                    } else {
                        onToggleChrome()
                    }
                    return
                }
                if dx < -60 || predicted < -160 {
                    turnPage(1, pageCount: pageCount, current: current)
                } else if dx > 60 || predicted > 160 {
                    turnPage(-1, pageCount: pageCount, current: current)
                } else {
                    withAnimation(pageAnimation) { dragX = 0 }
                }
            }
    }

    private var pageAnimation: Animation? {
        switch rs.pageModeIndex {
        case 5: return nil
        case 3: return .linear(duration: 0.16)
        case 4: return .easeInOut(duration: 0.32)
        default: return .easeOut(duration: 0.24)
        }
    }

    private func turnPage(_ d: Int, pageCount: Int, current: Int) {
        let target = current + d
        if target < 0 {
            dragX = 0
            onPrevChapter()
            return
        }
        if target >= pageCount {
            dragX = 0
            onNextChapter()
            return
        }
        if let anim = pageAnimation {
            withAnimation(anim) {
                pageIndex = target
                dragX = 0
            }
        } else {
            pageIndex = target
            dragX = 0
        }
        syncPageFraction(pageCount)
    }

    private var titleTextAlignment: TextAlignment {
        switch rs.titleAlignIndex {
        case 1: return .leading
        case 2: return .trailing
        default: return .center
        }
    }
    private var titleFrameAlignment: Alignment {
        switch rs.titleAlignIndex {
        case 1: return .leading
        case 2: return .trailing
        default: return .center
        }
    }

    // MARK: 段落处理管线
    private func reprocess() {
        displayTitle = convertScript(title.isEmpty ? chapter.title : title)
        paras = process(text)
    }

    private func process(_ raw: String) -> [String] {
        let s = convertScript(raw)
        var lines = s.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if rs.mergeHardBreak {
            lines = mergeHardBreaks(lines)
        }
        if rs.smartParagraph {
            lines = lines.flatMap { splitLong($0) }
        }
        if rs.punctuationRule {
            lines = applyPunctuationRule(lines)
        }
        return lines
    }

    /// 简繁转换（CFStringTransform：Hans-Hant / Hant-Hans）
    private func convertScript(_ s: String) -> String {
        guard !s.isEmpty else { return s }
        let id: String
        switch rs.scriptIndex {
        case 1: id = "Hant-Hans"
        case 2: id = "Hans-Hant"
        default: return s
        }
        let ms = NSMutableString(string: s)
        CFStringTransform(ms, nil, id as CFString, false)
        return ms as String
    }

    /// 合并硬换行：短行拼到目标段长；已成段（句末标点且够半长）不硬拼
    private func mergeHardBreaks(_ lines: [String]) -> [String] {
        let target = max(20, rs.targetParaLen)
        let terminal: Set<Character> = ["。", "！", "？", "…", "」", "』", "”"]
        var out: [String] = []
        var buf = ""
        for line in lines {
            buf += line
            let ended = line.last.map { terminal.contains($0) } ?? false
            if buf.count >= target || (ended && buf.count * 2 >= target) {
                out.append(buf)
                buf = ""
            }
        }
        if !buf.isEmpty { out.append(buf) }
        return out
    }

    /// 智能分段：超长段在句末标点处切开（合并模式下阈值放宽，避免刚拼好又切碎）
    private func splitLong(_ para: String) -> [String] {
        let limit = rs.mergeHardBreak ? max(rs.targetParaLen * 2, 160) : 200
        guard para.count > limit else { return [para] }
        let sentenceEnd: Set<Character> = ["。", "！", "？", "；", "…"]
        var out: [String] = []
        var rest = para
        while rest.count > limit {
            let chars = Array(rest)
            var cut = limit
            var i = min(limit, chars.count - 1)
            while i >= limit / 2 {
                if sentenceEnd.contains(chars[i]) {
                    cut = i + 1
                    break
                }
                i -= 1
            }
            let head = String(chars[0..<cut])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !head.isEmpty { out.append(head) }
            rest = String(chars[cut...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !rest.isEmpty { out.append(rest) }
        return out
    }

    /// 标点禁则：段首闭合标点并回上一段、段末开启标点移到下一段；
    /// 行内用 word joiner 禁止在闭合标点前/开启标点后断行（行首不出现标点）
    private func applyPunctuationRule(_ parasIn: [String]) -> [String] {
        let closing: Set<Character> = ["，", "。", "！", "？", "；", "：", "、",
                                       "）", "】", "》", "」", "』", "”", "’",
                                       "…", "·", "％", "%"]
        let opening: Set<Character> = ["（", "【", "《", "「", "『", "“", "‘"]
        var paras = parasIn
        // 段首闭合标点并回上一段
        var merged: [String] = []
        for var p in paras {
            while let first = p.first, closing.contains(first), !merged.isEmpty {
                merged[merged.count - 1].append(first)
                p.removeFirst()
            }
            if !p.isEmpty { merged.append(p) }
        }
        paras = merged
        // 段末开启标点移到下一段段首
        if paras.count > 1 {
            for i in 0..<(paras.count - 1) {
                while let last = paras[i].last, opening.contains(last) {
                    paras[i].removeLast()
                    paras[i + 1] = String(last) + paras[i + 1]
                }
            }
            paras = paras.filter { !$0.isEmpty }
        }
        // 行内禁则：word joiner（U+2060）禁止相邻断行
        return paras.map { p in
            var out = ""
            out.reserveCapacity(p.count + 8)
            for (idx, ch) in p.enumerated() {
                if idx > 0 && closing.contains(ch) { out.append("\u{2060}") }
                out.append(ch)
                if opening.contains(ch) { out.append("\u{2060}") }
            }
            return out
        }
    }

    @MainActor private func load(force: Bool = false) async {
        // 同章已加载（锁屏解锁/视图重现重跑 .task）：
        // 不重载、不重置 pageIndex/chapterFraction，
        // 否则解锁就跳回章首/旧位置；但手里是试读预览
        // 时要再试升级全文，不能标了已加载就永远预览
        if !force, loadedChapterId == chapter.id, !paras.isEmpty {
            loading = false
            if locked { await upgradeLocked() }
            return
        }
        lockedRetryCount = 0
        let chapterId = chapter.id
        // 代次守卫：chapter 是结构体副本，拿它和 chapterId 比
        // 恒相等挡不住旧章；快速连翻时旧章结果不得覆盖新章
        loadSeq += 1
        let seq = loadSeq
        loading = true; error = nil
        paras = []; displayTitle = ""
        // 起始章恢复位置：直接种进 chapterFraction +
        // pendingFraction，滚动/分页各自的恢复通道消费；
        // 非起始章 initialFraction 为 0，即从章首开始。
        // 先种值再加载，避免位置落盘钩子先写一笔 0。
        let restore = clamped(initialFraction, 0, 1)
        chapterFraction = restore
        pendingFraction = restore > 0.01 ? restore : nil
        scrollRestoreTarget = restore > 0.01 ? restore : nil
        pageIndex = 0; dragX = 0; appliedLastFor = nil
        do {
            let r = try await API.novelContent(itemId: chapterId,
                                               bookId: work.id)
            guard seq == loadSeq else { return }
            // 签名核心取到全文时 locked=false；只有回退 SSR 预览才提示
            title = r.title; text = r.text; locked = r.locked
            loadedChapterId = chapterId
            reprocess()
            if locked { scheduleLockedRetry(chapterId: chapterId) }
        } catch {
            guard seq == loadSeq else { return }
            self.error = error.localizedDescription
        }
        if seq == loadSeq { loading = false }
    }

    /// 试读预览延迟重试升级：核心/网络刚醒第一次失败
    /// 很常见，隔几秒再试（退避，最多四次），成功后
    /// 原地换全文，不用退出重进章节
    @MainActor private func scheduleLockedRetry(chapterId: String) {
        guard lockedRetryCount < 4 else { return }
        lockedRetryCount += 1
        let delay = [4.0, 10.0, 25.0, 60.0][lockedRetryCount - 1]
        Task { @MainActor in
            try? await Task.sleep(
                nanoseconds: UInt64(delay * 1_000_000_000))
            guard locked, loadedChapterId == chapterId,
                  chapter.id == chapterId else { return }
            await upgradeLocked()
        }
    }

    /// 把试读预览升级成全文：位置按「恢复位置与预览
    /// 进度折算」取大者——长锁屏前读到 80% 就回 80%，
    /// 新开预览读到预览末尾只折算到全文开头一小段
    @MainActor private func upgradeLocked() async {
        guard locked, !upgradingLocked,
              loadedChapterId == chapter.id else { return }
        upgradingLocked = true
        defer { upgradingLocked = false }
        let chapterId = chapter.id
        guard let r = try? await API.novelContent(
            itemId: chapterId, bookId: work.id),
              !r.locked, !r.text.isEmpty,
              locked, loadedChapterId == chapterId,
              chapter.id == chapterId else {
            if locked, loadedChapterId == chapterId {
                scheduleLockedRetry(chapterId: chapterId)
            }
            return
        }
        let scaled = r.text.isEmpty ? 0
            : chapterFraction * Double(text.count)
                / Double(r.text.count)
        let target = clamped(max(initialFraction, scaled), 0, 1)
        title = r.title; text = r.text; locked = false
        reprocess()
        chapterFraction = target
        pendingFraction = target > 0.01 ? target : nil
        scrollRestoreTarget = target > 0.01 ? target : nil
        contentEpoch += 1
    }
}

// MARK: 滚动进度测量
private struct ScrollMetrics: Equatable {
    var minY: CGFloat = 0
    var height: CGFloat = 0
}

private struct ScrollMetricsKey: PreferenceKey {
    static var defaultValue = ScrollMetrics()
    static func reduce(value: inout ScrollMetrics, nextValue: () -> ScrollMetrics) {
        value = nextValue()
    }
}

private struct ViewportHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

// MARK: 页眉/页脚三格（左/中/右）
struct HeaderFooterRow: View {
    let left: String
    let mid: String
    let right: String
    let book: String
    let chapterTitle: String
    let index: Int
    let total: Int
    let chapterFraction: Double
    let color: Color

    var body: some View {
        // 周期刷新时间/电量
        TimelineView(.periodic(from: Date(), by: 30)) { _ in
            HStack(spacing: 8) {
                cell(left, .leading)
                cell(mid, .center)
                cell(right, .trailing)
            }
            .font(.caption)
            .foregroundColor(color)
        }
        .onAppear { UIDevice.current.isBatteryMonitoringEnabled = true }
    }

    private func cell(_ key: String, _ alignment: Alignment) -> some View {
        Text(value(key))
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: alignment)
    }

    private func value(_ key: String) -> String {
        switch key {
        case "书名": return book
        case "章节": return chapterTitle
        case "进度":
            guard total > 0 else { return "" }
            return String(format: "%.1f%%",
                          Double(index + 1) / Double(total) * 100)
        case "页数":
            return total > 0 ? "\(index + 1)/\(total)" : ""
        case "章节进度":
            return String(format: "%.0f%%", chapterFraction * 100)
        case "时间":
            let f = DateFormatter(); f.dateFormat = "HH:mm"
            return f.string(from: Date())
        case "电量 %", "电量%":
            let level = UIDevice.current.batteryLevel
            return level >= 0 ? "\(Int((level * 100).rounded()))%" : "--%"
        default: return ""
        }
    }
}

// MARK: 段落标签（UILabel 承载 NSParagraphStyle：两端对齐/首行缩进/字间距/字重/行距）
struct ParaLabel: UIViewRepresentable {
    let text: String
    let fontSize: Double
    let weightIndex: Int
    let kerning: Double
    let lineSpacing: Double
    let alignIndex: Int
    let indentChars: Double
    let uiColor: UIColor
    let colorKey: String

    final class Coordinator {
        var lastKey = ""
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.backgroundColor = .clear
        label.attributedText = attributed()
        context.coordinator.lastKey = key
        return label
    }

    func updateUIView(_ label: UILabel, context: Context) {
        // 内容/排版没变就不重设，避免滚动刷新时全章重排
        guard context.coordinator.lastKey != key else { return }
        context.coordinator.lastKey = key
        label.attributedText = attributed()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UILabel,
                      context: Context) -> CGSize? {
        let width = proposal.width ?? uiView.bounds.width
        guard width > 0 else {
            return CGSize(width: 0, height: fontSize)
        }
        let size = uiView.sizeThatFits(
            CGSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        return CGSize(width: width, height: ceil(size.height))
    }

    private var key: String {
        "\(text)|\(fontSize)|\(weightIndex)|\(kerning)|\(lineSpacing)"
            + "|\(alignIndex)|\(indentChars)|\(colorKey)"
    }

    private func attributed() -> NSAttributedString {
        let weights: [UIFont.Weight] = [.light, .regular, .bold]
        let aligns: [NSTextAlignment] = [.justified, .left, .center, .right]
        let style = NSMutableParagraphStyle()
        style.alignment = aligns[clamped(alignIndex, 0, aligns.count - 1)]
        style.lineSpacing = CGFloat(lineSpacing)
        style.lineBreakMode = .byWordWrapping
        // 首行缩进（字数 × 字号）
        style.firstLineHeadIndent = CGFloat(indentChars * fontSize)
        style.headIndent = 0
        return NSAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(
                ofSize: CGFloat(fontSize),
                weight: weights[clamped(weightIndex, 0, weights.count - 1)]),
            .kern: NSNumber(value: kerning),
            .foregroundColor: uiColor,
            .paragraphStyle: style,
        ])
    }
}

// MARK: 阅读设置（界面页：间距/文字/段落处理/页边距/章节标题/背景/页眉页脚）
struct ReaderSettingsView: View {
    @ObservedObject var store = Store.shared
    @Environment(\.dismiss) private var dismiss

    private let pageModes: [(name: String, icon: String)] = [
        ("连续滚动", "arrow.up.arrow.down"),
        ("左右翻页", "arrow.left.arrow.right"),
        ("覆盖翻页", "square.stack"),
        ("滑动翻页", "rectangle.split.2x1"),
        ("仿真翻页", "book"),
        ("无动画", "bolt"),
    ]
    private let slotOptions = ["书名", "章节", "进度", "时间", "电量 %",
                               "页数", "章节进度", "无"]
    private let showOptions = ["显示", "隐藏", "状态栏显示时隐藏"]

    var body: some View {
        NavigationStack {
            Form {
                Section("阅读模式") {
                    // 翻页方式六宫格（lei 截图样式：图标+名称，
                    // 选中蓝边浅蓝底）
                    LazyVGrid(columns: Array(
                        repeating: GridItem(.flexible(), spacing: 10),
                        count: 3), spacing: 10) {
                        ForEach(Array(pageModes.enumerated()),
                                id: \.offset) { i, mode in
                            Button {
                                store.settings.reader.pageModeIndex = i
                                store.saveSettings()
                            } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: mode.icon)
                                        .font(.system(size: 20,
                                                      weight: .medium))
                                    Text(mode.name)
                                        .font(.system(size: 13))
                                }
                                .foregroundColor(
                                    store.settings.reader.pageModeIndex == i
                                        ? .accentColor : .primary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(
                                    store.settings.reader.pageModeIndex == i
                                        ? Color.accentColor.opacity(0.14)
                                        : Color.secondary.opacity(0.10),
                                    in: RoundedRectangle(cornerRadius: 10))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(
                                            store.settings.reader
                                                .pageModeIndex == i
                                                ? Color.accentColor
                                                : Color.clear,
                                            lineWidth: 1.5))
                                .contentShape(RoundedRectangle(
                                    cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    slider("字号", $store.settings.reader.fontSize, 14...28, "%.0f")
                    slider("字间距", $store.settings.reader.charSpacing,
                           0...3, "%.1f", step: 0.1)
                    slider("行距", $store.settings.reader.lineSpacing, 2...20, "%.0f")
                    slider("段间距", $store.settings.reader.paragraphSpacing,
                           0...24, "%.0f")
                    Toggle("页末匀空白", isOn: $store.settings.reader.justifyBlank)
                } header: {
                    Text("间距")
                } footer: {
                    Text("滚动阅读没有页末，页末匀空白开启后空白匀入行距（行距 +2）。")
                }

                Section("文字") {
                    slider("首行缩进（字）", $store.settings.reader.indentChars,
                           0...4, "%.1f", step: 0.5)
                    segmented("字重", $store.settings.reader.fontWeightIndex,
                              ["细", "中", "粗"])
                    segmented("简繁", $store.settings.reader.scriptIndex,
                              ["原文", "转简体", "转繁体"])
                    segmented("对齐", $store.settings.reader.alignIndex,
                              ["两端", "靠左", "居中", "靠右"])
                    segmented("段间分隔线", separatorBinding,
                              ["无", "1条", "2条", "3条"])
                    Toggle("文字颜色跟随内容",
                           isOn: $store.settings.reader.textColorFollow)
                    if !store.settings.reader.textColorFollow {
                        Picker("文字颜色",
                               selection: $store.settings.reader.textColorIndex) {
                            ForEach(Array(textPalette.enumerated()),
                                    id: \.offset) { i, p in
                                Text(p.name).tag(i)
                            }
                        }
                    }
                    Toggle("分隔线", isOn: $store.settings.reader.dividerOn)
                    Picker("分隔线颜色",
                           selection: $store.settings.reader.dividerColorIndex) {
                        ForEach(Array(dividerPalette.enumerated()),
                                id: \.offset) { i, p in
                            Text(p.name).tag(i)
                        }
                    }
                    .disabled(!store.settings.reader.dividerOn)
                }

                Section("段落处理") {
                    Toggle("智能分段", isOn: $store.settings.reader.smartParagraph)
                    Toggle("合并硬换行", isOn: $store.settings.reader.mergeHardBreak)
                    segmentedValues("目标段长（字）",
                                    $store.settings.reader.targetParaLen,
                                    [60, 80, 100, 120])
                        .disabled(!store.settings.reader.mergeHardBreak)
                    Toggle("标点禁则", isOn: $store.settings.reader.punctuationRule)
                }

                Section("页边距") {
                    slider("上边距", $store.settings.reader.marginTop, 0...40, "%.0f")
                    slider("下边距", $store.settings.reader.marginBottom, 0...40, "%.0f")
                    slider("左边距", $store.settings.reader.marginLeft, 0...40, "%.0f")
                    slider("右边距", $store.settings.reader.marginRight, 0...40, "%.0f")
                }

                Section("章节标题") {
                    segmented("对齐", $store.settings.reader.titleAlignIndex,
                              ["居中", "靠左", "靠右"])
                    slider("标题字号倍率", $store.settings.reader.titleScale,
                           1...2, "%.1f", step: 0.1)
                    slider("标题下距", $store.settings.reader.titleBottom,
                           0...40, "%.0f")
                    slider("章前距", $store.settings.reader.chapterTop, 0...60, "%.0f")
                    slider("章后距", $store.settings.reader.chapterBottom,
                           0...60, "%.0f")
                }

                Section("背景") {
                    Picker("背景色", selection: $store.settings.reader.bgIndex) {
                        Text("白色").tag(0)
                        Text("米黄").tag(1)
                        Text("护眼绿").tag(2)
                        Text("夜间").tag(3)
                    }
                    BackgroundPickerRow(title: "阅读背景图", reader: true)
                    slider("背景罩浓度", $store.settings.readerVeil,
                           0...1, "%.2f", step: 0.01)
                }

                Section {
                    Toggle("系统状态栏", isOn: $store.settings.reader.showStatusBar)
                    picker("页眉显示", $store.settings.reader.headerShow,
                           showOptions)
                    picker("页眉左", $store.settings.reader.headerLeft, slotOptions)
                    picker("页眉中", $store.settings.reader.headerMid, slotOptions)
                    picker("页眉右", $store.settings.reader.headerRight, slotOptions)
                    picker("页脚显示", $store.settings.reader.footerShow,
                           showOptions)
                    Toggle("共享布局", isOn: $store.settings.reader.shareLayout)
                    picker("页脚左", $store.settings.reader.footerLeft, slotOptions)
                        .disabled(store.settings.reader.shareLayout)
                    picker("页脚中", $store.settings.reader.footerMid, slotOptions)
                        .disabled(store.settings.reader.shareLayout)
                    picker("页脚右", $store.settings.reader.footerRight, slotOptions)
                        .disabled(store.settings.reader.shareLayout)
                    slider("页眉上边距", $store.settings.reader.headerTopMargin,
                           0...80, "%.0f")
                    slider("页脚下边距", $store.settings.reader.footerBottomMargin,
                           0...60, "%.0f")
                } header: {
                    Text("页眉页脚")
                } footer: {
                    Text("共享布局开启后，页脚左/中/右跟随页眉三格。")
                }

                Section {
                    Button("恢复默认设置", role: .destructive) {
                        store.settings.reader = ReaderSettings()
                        store.saveSettings()
                    }
                }
            }
            .navigationTitle("界面")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .onChange(of: store.settings) { _ in store.saveSettings() }
            .onDisappear { store.saveSettings() }
        }
    }

    /// 选了分隔线条数自动打开分隔线开关，避免选了不显示
    private var separatorBinding: Binding<Int> {
        Binding(
            get: { store.settings.reader.separatorLines },
            set: { v in
                store.settings.reader.separatorLines = v
                if v > 0 { store.settings.reader.dividerOn = true }
            })
    }

    private func slider(_ title: String, _ v: Binding<Double>,
                        _ range: ClosedRange<Double>, _ fmt: String,
                        step: Double? = nil) -> some View {
        HStack {
            Text(title)
            if let step {
                Slider(value: v, in: range, step: step)
            } else {
                Slider(value: v, in: range)
            }
            Text(String(format: fmt, v.wrappedValue))
                .font(.caption).foregroundColor(.secondary)
                .frame(width: 36, alignment: .trailing)
        }
    }

    private func segmented(_ title: String, _ v: Binding<Int>,
                           _ options: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
            Picker(title, selection: v) {
                ForEach(Array(options.enumerated()), id: \.offset) { i, o in
                    Text(o).tag(i)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    private func segmentedValues(_ title: String, _ v: Binding<Int>,
                                 _ values: [Int]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
            Picker(title, selection: v) {
                ForEach(values, id: \.self) { n in
                    Text("\(n)").tag(n)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    private func picker(_ title: String, _ v: Binding<String>,
                        _ options: [String]) -> some View {
        Picker(title, selection: v) {
            ForEach(options, id: \.self) {
                Text($0).tag($0)
            }
        }
    }
}

// MARK: 漫画阅读
struct MangaReader: View {
    let work: Work
    let chapter: Chapter
    /// 书架直达恢复的话内位置 0...1（仅起始话非 0）
    var initialFraction: Double = 0
    var onPosition: (Double) -> Void = { _ in }
    @ObservedObject var store = Store.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var loadedChapterId: String?
    @State private var pages: [API.MangaPage] = []
    @State private var error: String?
    @State private var loading = true
    @State private var loadSeq = 0
    // 话内滚动位置 0...1（落盘供书架直达恢复）
    @State private var fraction: Double = 0
    @State private var viewportHeight: CGFloat = 0
    // 恢复滚动未落地前的目标位置：落地前话首附近的
    // 测量值不得写回冲掉已存位置（同小说滚动恢复）
    @State private var restoreTarget: Double?

    var body: some View {
        Group {
            if loading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error {
                LoadStateView(message: error) {
                    Task { await load(force: true) }
                }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { scrollProxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(pages.enumerated()),
                                    id: \.element.id) { idx, page in
                                MangaPageView(page: page)
                                    .id(idx)
                            }
                        }
                        .background {
                            GeometryReader { geo in
                                Color.clear.preference(
                                    key: ScrollMetricsKey.self,
                                    value: ScrollMetrics(
                                        minY: geo.frame(
                                            in: .named("mangaScroll"))
                                            .minY,
                                        height: geo.size.height))
                            }
                        }
                    }
                    .coordinateSpace(name: "mangaScroll")
                    .background {
                        GeometryReader { geo in
                            Color.clear.preference(
                                key: ViewportHeightKey.self,
                                value: geo.size.height)
                        }
                    }
                    .onPreferenceChange(ViewportHeightKey.self) { h in
                        viewportHeight = h
                    }
                    .onPreferenceChange(ScrollMetricsKey.self) { m in
                        let range = m.height - viewportHeight
                        let f = range > 1
                            ? clamped(Double(-m.minY / range), 0, 1) : 0
                        if let target = restoreTarget {
                            if range <= 1 || f >= target - 0.05 {
                                restoreTarget = nil
                            } else {
                                return
                            }
                        }
                        if abs(f - fraction) > 0.005 {
                            fraction = f
                        }
                    }
                    .onAppear {
                        // 恢复到上次话内位置：按页下标近似
                        // 定位（图片陆续加载后高度会变，
                        // 像素级精确恢复做不到，落点附近）
                        if let target = restoreTarget,
                           pages.count > 1 {
                            let idx = clamped(
                                Int((target
                                     * Double(pages.count - 1))
                                    .rounded()),
                                0, pages.count - 1)
                            DispatchQueue.main.async {
                                scrollProxy.scrollTo(idx,
                                                     anchor: .top)
                            }
                            // 页下标换算与像素进度可能差超
                            // 守卫阈值，超时兜底解除守卫
                            DispatchQueue.main.asyncAfter(
                                deadline: .now() + 0.8) {
                                restoreTarget = nil
                            }
                        } else {
                            restoreTarget = nil
                        }
                    }
                }
                .id(chapter.id)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: chapter.id) { await load() }
        .onChange(of: fraction) { f in
            store.updatePosition(work: work, chapterId: chapter.id,
                                 position: f)
            onPosition(f)
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active {
                store.updatePosition(work: work,
                                     chapterId: chapter.id,
                                     position: fraction, force: true)
                onPosition(fraction)
            }
        }
        .onDisappear {
            store.updatePosition(work: work, chapterId: chapter.id,
                                 position: fraction, force: true)
        }
    }

    @MainActor private func load(force: Bool = false) async {
        // 同话已加载（锁屏解锁重跑 .task）不重载重置位置
        if !force, loadedChapterId == chapter.id, !pages.isEmpty {
            loading = false
            return
        }
        loadSeq += 1
        let seq = loadSeq
        loading = true; error = nil
        // 起始话恢复位置先种值，避免落盘钩子先写 0；
        // 非起始话 initialFraction 为 0，从话首开始
        let restore = clamped(initialFraction, 0, 1)
        fraction = restore
        restoreTarget = restore > 0.01 ? restore : nil
        do {
            let list = try await API.mangaImages(itemId: chapter.id,
                                                 bookId: work.id)
            guard seq == loadSeq else { return }
            pages = list
            loadedChapterId = chapter.id
        } catch {
            guard seq == loadSeq else { return }
            self.error = error.localizedDescription
        }
        if seq == loadSeq { loading = false }
    }
}

/// 漫画单页：带 UA/Referer 下载；picUrl 是 AES-GCM 加密字节
/// [IV 12][密文][tag 16]，用 picInfos 的 encrypt_key 解密
/// （CryptoKit SealedBox combined 正是这个布局）；明文图
/// 直接显示。候选 URL 逐个试，失败给重试。
struct MangaPageView: View {
    let page: API.MangaPage
    @State private var image: UIImage?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable().scaledToFit()
            } else if failed {
                VStack(spacing: 8) {
                    Text("图片加载失败").foregroundColor(.secondary)
                    Button("重试") { attempt += 1 }
                        .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity).frame(height: 200)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity).frame(height: 200)
            }
        }
        .task(id: attempt) { await load() }
    }

    private func load() async {
        failed = false
        for urlString in page.urls {
            guard let url = URL(string: urlString) else { continue }
            var req = URLRequest(url: url)
            req.setValue(API.ua, forHTTPHeaderField: "User-Agent")
            req.setValue("https://fanqienovel.com/",
                         forHTTPHeaderField: "Referer")
            req.timeoutInterval = 25
            guard let (data, resp) = try? await URLSession.shared
                    .data(for: req),
                  (resp as? HTTPURLResponse).map({ $0.statusCode < 400 })
                      ?? true,
                  !data.isEmpty else { continue }
            if let img = UIImage(data: data) {
                image = img
                return
            }
            if let plain = Self.decrypt(data, keyString: page.key),
               let img = UIImage(data: plain) {
                image = img
                return
            }
        }
        failed = true
    }

    /// encrypt_key 可能是 hex / base64 / 原始字符串，逐个试
    static func decrypt(_ data: Data, keyString: String) -> Data? {
        guard data.count > 28, !keyString.isEmpty else { return nil }
        var candidates: [Data] = []
        if let hex = Data(hexString: keyString) { candidates.append(hex) }
        if let b64 = Data(base64Encoded: keyString) {
            candidates.append(b64)
        }
        if let raw = keyString.data(using: .utf8) {
            candidates.append(raw)
        }
        guard let box = try? AES.GCM.SealedBox(combined: data) else {
            return nil
        }
        for keyData in candidates
        where [16, 24, 32].contains(keyData.count) {
            let key = SymmetricKey(data: keyData)
            if let plain = try? AES.GCM.open(box, using: key) {
                return plain
            }
        }
        return nil
    }
}

private extension Data {
    init?(hexString: String) {
        let s = hexString.trimmingCharacters(in: .whitespaces)
        guard s.count >= 32, s.count % 2 == 0,
              s.allSatisfy({ $0.isHexDigit }) else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(s.count / 2)
        var idx = s.startIndex
        while idx < s.endIndex {
            let next = s.index(idx, offsetBy: 2)
            guard let b = UInt8(s[idx..<next], radix: 16) else {
                return nil
            }
            bytes.append(b)
            idx = next
        }
        self.init(bytes)
    }
}

// MARK: 短剧播放（自定义控件：倍速右上角、全屏右下角，
/// 自适应横竖——横屏视频全屏旋转 90°，竖屏视频竖屏全屏）
private final class PlayerHostView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

private struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    func makeUIView(context: Context) -> PlayerHostView {
        let v = PlayerHostView()
        v.backgroundColor = .black
        v.playerLayer.player = player
        v.playerLayer.videoGravity = .resizeAspect
        return v
    }
    func updateUIView(_ v: PlayerHostView, context: Context) {
        if v.playerLayer.player !== player {
            v.playerLayer.player = player
        }
        v.playerLayer.videoGravity = .resizeAspect
    }
}

struct DramaPlayer: View {
    let work: Work
    let chapter: Chapter
    /// 书架直达恢复的上次播放秒数（仅起始集非 0）
    var startSeconds: Double = 0
    var chromeVisible: Bool = true
    var onPlaying: () -> Void = {}
    var onBlocked: () -> Void = {}
    // 操作控件（拖进度/暂停/倍速）时重置上下栏自动隐藏计时
    var onInteract: () -> Void = {}
    // 播放秒数上报（与落盘同节流）：同步呈现项供锁屏续播
    var onSeconds: (Double) -> Void = { _ in }
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var store = Store.shared
    @State private var player: AVPlayer?
    @State private var error: String?
    @State private var loading = true
    @State private var rate: Double = 1
    @State private var isPlaying = false
    @State private var currentTime: Double = 0
    @State private var duration: Double = 0
    @State private var isSeeking = false
    @State private var seekValue: Double = 0
    @State private var fullscreen = false
    @State private var fsControls = true
    @State private var isLandscape = false
    // 全屏退出后重建内嵌 layer（同一 player 双 layer 时
    // 内嵌那个可能不刷新）
    @State private var layerTick = 0
    final class ObserverBox {
        var token: Any?
        weak var player: AVPlayer?
    }
    @State private var observerBox = ObserverBox()
    // 切集/重试代次：旧 load 的结果/错误不得盖新集
    @State private var loadSeq = 0
    @State private var seekSeq = 0
    // 上次落盘的播放秒数（播放中约 5 秒节流存一次）
    @State private var lastSavedSeconds: Double = 0
    // 本集是否真正起播过：加载中退出时 currentTime 是 0/无效，
    // 不能把已存的恢复秒数覆盖成 0
    @State private var hasStarted = false
    // 当前加载任务：退出时取消，迟到结果不再起播
    @State private var loadTask: Task<Void, Never>?

    /// 播放秒数落盘（书架直达恢复用）。播到片尾记 0，
    /// 下次打开从头播，不停在结束画面。
    private func saveSeconds(_ t: Double, force: Bool = false) {
        guard t.isFinite, t >= 0 else { return }
        let v = (duration > 0 && t >= duration - 1) ? 0 : t
        guard force || abs(v - lastSavedSeconds) >= 5 else { return }
        lastSavedSeconds = v
        store.updatePlaySeconds(work: work, chapterId: chapter.id,
                                seconds: v, force: true)
        onSeconds(v)
    }

    var body: some View {
        Group {
            if loading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error {
                LoadStateView(message: error) { startLoad() }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let player {
                ZStack {
                    PlayerLayerView(player: player)
                        .id(layerTick)
                    if chromeVisible {
                        controls(fullscreenMode: false)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .task(id: chapter.id) { startLoad() }
        .onChange(of: scenePhase) { phase in
            // 锁屏/切后台：确切秒数落盘+上报呈现项，
            // 解锁重载播放器按这里续播（节流值差 <5 秒）
            if phase != .active, hasStarted,
               let t = player?.currentTime().seconds, t.isFinite {
                saveSeconds(t, force: true)
            }
        }
        .onChange(of: chromeVisible) { visible in
            // 自动隐藏把控件移除时 Slider 的 onEditingChanged(false)
            // 可能不回调，isSeeking 卡 true 进度条就冻结；这里收尾
            if !visible, isSeeking { finishSeek() }
        }
        .onDisappear {
            // 先作废代次并取消加载：迟到的取流/seek 回调
            // 发现代次过期直接返回，退出后不再起播出声
            loadSeq += 1
            loadTask?.cancel()
            loadTask = nil
            // 退出前补记确切秒数（节流可能差 <5 秒）；
            // 未起播（加载中退出）不存，免得 0 覆盖已存进度
            if hasStarted,
               let t = player?.currentTime().seconds, t.isFinite {
                saveSeconds(t, force: true)
            }
            hasStarted = false
            isPlaying = false
            removeObserver()
            player?.pause()
            player?.replaceCurrentItem(with: nil)
            player = nil
        }
        .fullScreenCover(isPresented: $fullscreen,
                         onDismiss: { layerTick += 1 }) {
            fullscreenView
        }
    }

    @ViewBuilder
    private var fullscreenView: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()
                if let player {
                    if isLandscape {
                        // 宿主竖屏锁：横屏视频把播放器连控件旋转 90°
                        ZStack {
                            PlayerLayerView(player: player)
                            if fsControls {
                                controls(fullscreenMode: true)
                            }
                        }
                        .frame(width: geo.size.height,
                               height: geo.size.width)
                        .rotationEffect(.degrees(90))
                        .position(x: geo.size.width / 2,
                                  y: geo.size.height / 2)
                    } else {
                        ZStack {
                            PlayerLayerView(player: player)
                            if fsControls {
                                controls(fullscreenMode: true)
                            }
                        }
                        .ignoresSafeArea()
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation { fsControls.toggle() }
            }
        }
        .background(Color.black)
        .statusBar(hidden: true)
    }

    /// 自定义控件：倍速右上角，播放/暂停居中，
    /// 底部进度条 + 右下角全屏按钮
    private func controls(fullscreenMode: Bool) -> some View {
        VStack {
            HStack {
                Spacer()
                Menu {
                    ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0],
                            id: \.self) { r in
                        Button {
                            rate = r
                            onInteract()
                            if isPlaying {
                                player?.rate = Float(r)
                            }
                        } label: {
                            if rate == r {
                                Label(rateText(r),
                                      systemImage: "checkmark")
                            } else {
                                Text(rateText(r))
                            }
                        }
                    }
                } label: {
                    Text(rateText(rate))
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Color.black.opacity(0.45),
                                    in: Capsule())
                        .contentShape(Capsule())
                }
            }
            Spacer()
            Button {
                togglePlay()
            } label: {
                Image(systemName: isPlaying
                      ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 56))
                    .foregroundColor(.white.opacity(0.9))
                    .shadow(color: .black.opacity(0.4), radius: 6)
            }
            .buttonStyle(.plain)
            Spacer()
            HStack(spacing: 10) {
                Text(timeText(isSeeking ? seekValue : currentTime))
                    .font(.caption).foregroundColor(.white)
                    .monospacedDigit()
                Slider(value: Binding(
                    get: { isSeeking ? seekValue : currentTime },
                    set: { seekValue = $0 }),
                       in: 0...max(1, duration),
                       onEditingChanged: { editing in
                           onInteract()
                           if editing {
                               isSeeking = true
                               seekValue = currentTime
                           } else {
                               finishSeek()
                           }
                       })
                    .tint(.white)
                Text(timeText(duration))
                    .font(.caption).foregroundColor(.white)
                    .monospacedDigit()
                Button {
                    if fullscreenMode {
                        fullscreen = false
                    } else {
                        fsControls = true
                        fullscreen = true
                    }
                } label: {
                    Image(systemName: fullscreenMode
                          ? "arrow.down.right.and.arrow.up.left"
                          : "arrow.up.left.and.arrow.down.right")
                        .font(.body.weight(.semibold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(Color.black.opacity(0.45),
                                    in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(fullscreenMode ? "退出全屏" : "全屏")
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Color.black.opacity(0.35),
                        in: RoundedRectangle(cornerRadius: 14))
        }
        .padding(12)
    }

    private func rateText(_ r: Double) -> String {
        r == 1 ? "倍速" : String(format: "%.2gx", r)
    }

    private func timeText(_ t: Double) -> String {
        guard t.isFinite, t >= 0 else { return "00:00" }
        let total = Int(t)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    /// 松手 seek：完成前保持 isSeeking，观察者不把进度条
    /// 写回旧位置（回弹）；容差 1 秒内落点不差数秒
    private func finishSeek() {
        guard isSeeking else { return }
        seekSeq += 1
        let seq = seekSeq
        let target = seekValue
        guard let player else { isSeeking = false; return }
        player.seek(to: CMTime(seconds: target,
                               preferredTimescale: 600),
                    toleranceBefore: CMTime(seconds: 1,
                                            preferredTimescale: 600),
                    toleranceAfter: CMTime(seconds: 1,
                                           preferredTimescale: 600)) { _ in
            DispatchQueue.main.async {
                if seq == seekSeq {
                    currentTime = target
                    isSeeking = false
                    saveSeconds(target, force: true)
                }
            }
        }
    }

    private func togglePlay() {
        onInteract()
        guard let player else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
            let t = player.currentTime().seconds
            if hasStarted, t.isFinite { saveSeconds(t, force: true) }
        } else {
            if duration > 0, currentTime >= duration - 0.5 {
                player.seek(to: .zero)
            }
            hasStarted = true
            player.rate = Float(rate)
            isPlaying = true
        }
    }

    private func removeObserver() {
        if let token = observerBox.token {
            observerBox.player?.removeTimeObserver(token)
        }
        observerBox.token = nil
        observerBox.player = nil
    }

    /// 启动一轮加载并取消上一轮（切集/重试/首次出现共用；
    /// 退出时 onDisappear 取消它）
    private func startLoad() {
        loadTask?.cancel()
        loadTask = Task { await load() }
    }

    @MainActor private func load() async {
        // 代次守卫：重试中点下一集/连点切集时两个 load 并发，
        // 旧集的错误/结果不得盖新集，旧 player 不得残留同播
        loadSeq += 1
        let seq = loadSeq
        loading = true; error = nil
        // 切集先清上一集的时间/方向，控件不显示旧集数据
        currentTime = 0; duration = 0; isLandscape = false
        isSeeking = false; isPlaying = false; hasStarted = false
        onBlocked()
        player?.pause()
        removeObserver()
        do {
            let url = try await API.dramaPlayURL(seriesId: work.id, vid: chapter.id)
            guard seq == loadSeq else { return }
            let asset = AVURLAsset(url: url, options: [
                "AVURLAssetHTTPHeaderFieldsKey": [
                    "User-Agent": API.ua,
                    "Referer": "https://fanqienovel.com/",
                ],
            ])
            let item = AVPlayerItem(asset: asset)
            let p = AVPlayer(playerItem: item)
            player = p
            error = nil
            // 书架直达恢复上次秒数：先 seek 再起播，
            // 不先播片头再跳；已接近片尾则从头播
            var resume = startSeconds
            if resume > 3,
               let dur = try? await asset.load(.duration).seconds,
               dur.isFinite, dur > 0, resume >= dur - 5 {
                resume = 0
            }
            guard seq == loadSeq else { return }
            if resume > 3 {
                currentTime = resume
                await withCheckedContinuation { cont in
                    p.seek(to: CMTime(seconds: resume,
                                      preferredTimescale: 600),
                           toleranceBefore: CMTime(
                               seconds: 1, preferredTimescale: 600),
                           toleranceAfter: CMTime(
                               seconds: 1, preferredTimescale: 600)) { _ in
                        cont.resume()
                    }
                }
                guard seq == loadSeq else { return }
            }
            guard seq == loadSeq, !Task.isCancelled else {
                p.pause()
                return
            }
            lastSavedSeconds = resume
            hasStarted = true
            p.rate = Float(rate)
            isPlaying = true
            onPlaying()
            // 视频方向：横屏全屏旋转，竖屏竖屏全屏
            Task { @MainActor in
                // 方向结果只认当前集；naturalSize 为 0（HLS 常见）
                // 时回退 presentationSize，别把横屏剧判竖屏
                if let track = try? await asset.loadTracks(
                    withMediaType: .video).first,
                   let size = try? await track.load(.naturalSize),
                   let transform = try? await track.load(
                    .preferredTransform) {
                    guard seq == loadSeq else { return }
                    let rect = CGRect(origin: .zero, size: size)
                        .applying(transform)
                    if rect.width != 0, rect.height != 0 {
                        isLandscape = abs(rect.width) > abs(rect.height)
                    } else {
                        // presentationSize 同步读（可能仍为 0，
                        // 那就保持竖屏默认，真机再看）
                        let pres = item.presentationSize
                        if pres.width != 0, pres.height != 0 {
                            isLandscape = pres.width > pres.height
                        }
                    }
                }
            }
            observerBox.player = p
            observerBox.token = p.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 0.5,
                                    preferredTimescale: 600),
                queue: .main) { time in
                if !isSeeking {
                    currentTime = time.seconds.isFinite
                        ? time.seconds : 0
                }
                if let d = p.currentItem?.duration.seconds,
                   d.isFinite, d > 0 {
                    duration = d
                }
                // 播放秒数约 5 秒落盘一次（拖进度中不存，
                // 松手 finishSeek 存落点）
                if !isSeeking, time.seconds.isFinite {
                    saveSeconds(time.seconds)
                }
                isPlaying = p.timeControlStatus == .playing
                    || p.rate > 0
            }
            // AVPlayerItem 自身失败（签名过期/403/编码不支持）不会抛错，
            // 轮询 status 把失败显出来给重试入口，避免黑屏死路
            Task { @MainActor in
                for _ in 0..<30 {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    if item.status == .failed {
                        if seq == loadSeq,
                           player?.currentItem === item {
                            error = item.error?.localizedDescription
                                ?? "播放失败，点重试或换一集"
                            // 全屏里看不到错误页，先退全屏
                            fullscreen = false
                            onBlocked()
                        }
                        break
                    }
                    if item.status == .readyToPlay { break }
                }
            }
        } catch {
            // 被取消（切集/退出）不是播放失败，不显错误页
            if error is CancellationError { return }
            guard seq == loadSeq else { return }
            self.error = error.localizedDescription
        }
        if seq == loadSeq { loading = false }
    }
}
