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
    let chapters: [Chapter]
    @State var current: Chapter
    @ObservedObject var store = Store.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showChrome = true
    @State private var hideTask: Task<Void, Never>?
    @State private var showSettings = false
    @State private var showToc = false

    init(work: Work, chapters: [Chapter], start: Chapter) {
        self.work = work
        self.chapters = chapters
        _current = State(initialValue: start)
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
                                onPrevChapter: { step(-1) },
                                onNextChapter: { step(1) },
                                onToggleChrome: {
                                    withAnimation { showChrome.toggle() }
                                })
                case .manga:
                    MangaReader(work: work, chapter: current)
                case .drama:
                    DramaPlayer(work: work, chapter: current,
                                onPlaying: { scheduleChromeHide() },
                                onBlocked: { showChromeNow() })
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { tapContent() }
            .overlay {
                // 短剧上下栏隐藏时：点中间唤出（盖住 VideoPlayer
                // 控件区，第一下只唤栏，之后系统控件照常可用）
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
                        }
                    }
                }
                .navigationTitle("目录")
                .navigationBarTitleDisplayMode(.inline)
            }
        }
        .onAppear {
            store.updateProgress(work: work, chapter: current, total: chapters.count)
            if work.kind == .drama { scheduleChromeHide() }
        }
        .onDisappear { hideTask?.cancel() }
        .onChange(of: current) { ch in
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

    private func step(_ d: Int) {
        let i = current.index + d
        guard chapters.indices.contains(i) else { return }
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
    var onPrevChapter: () -> Void = {}
    var onNextChapter: () -> Void = {}
    var onToggleChrome: () -> Void = {}
    @ObservedObject var store = Store.shared
    // 分页模式状态
    @State private var pageIndex = 0
    @State private var dragX: CGFloat = 0
    @State private var pageSize: CGSize = .zero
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
        // 上下栏显示时不忽略，页眉页脚紧贴上下栏
        .ignoresSafeArea(.container,
                         edges: chromeVisible ? [] : [.top, .bottom])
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
        .onAppear { UIDevice.current.isBatteryMonitoringEnabled = true }
    }

    @ViewBuilder
    private var content: some View {
        if loading {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error {
            LoadStateView(message: error) { Task { await load() } }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if rs.pageModeIndex != 0 {
            pagedContent
        } else {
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
                // 节流：变化够大才刷新，避免滚动时整页重绘
                if abs(f - chapterFraction) > 0.005 {
                    chapterFraction = f
                }
            }
            .id(chapter.id)
        }
    }

    // MARK: 分页阅读（左右/覆盖/滑动/仿真/无动画）
    /// 按当前字号/行距/边距估算每页行数切页；长段跨页切分。
    /// 估算分页（非 TextKit 精确排版），页末可能留白。
    private func paginate() -> [[String]] {
        guard pageSize.width > 50, pageSize.height > 50,
              !paras.isEmpty else {
            return paras.isEmpty ? [[]] : [paras]
        }
        let textWidth = max(60, pageSize.width - rs.marginLeft - rs.marginRight)
        let charsPerLine = max(8, Int(textWidth
                                      / max(8, rs.fontSize + rs.charSpacing)))
        let lineHeight = rs.fontSize * 1.25 + effectiveLineSpacing
        let capacity = max(5, Int((pageSize.height - rs.marginTop
                                   - rs.marginBottom) / lineHeight))
        func lines(of para: String) -> Int {
            max(1, Int(ceil(Double(para.count + Int(rs.indentChars))
                            / Double(charsPerLine))))
        }
        // 标题占行（只算第一页）
        let titleLines = max(1, Int(ceil(rs.titleScale * 1.6)))
            + Int(ceil(rs.titleBottom / lineHeight))
        var pages: [[String]] = []
        var page: [String] = []
        var used = titleLines
        var queue = paras
        while !queue.isEmpty {
            let para = queue.removeFirst()
            let need = lines(of: para)
                + Int(ceil(rs.paragraphSpacing / lineHeight))
            if used + need <= capacity || page.isEmpty && need <= capacity {
                page.append(para)
                used += need
            } else if need > capacity {
                // 长段切分：本页剩余行数能装多少切多少
                let remain = max(1, capacity - used)
                let take = max(charsPerLine,
                               remain * charsPerLine - Int(rs.indentChars))
                if para.count > take {
                    page.append(String(para.prefix(take)))
                    queue.insert(String(para.dropFirst(take)), at: 0)
                } else {
                    page.append(para)
                }
                pages.append(page)
                page = []
                used = 0
            } else {
                pages.append(page)
                page = [para]
                used = need
            }
        }
        if !page.isEmpty || pages.isEmpty { pages.append(page) }
        return pages
    }

    @ViewBuilder
    private var pagedContent: some View {
        let pages = paginate()
        let mode = clamped(rs.pageModeIndex, 1, 5)
        GeometryReader { geo in
            ZStack {
                // 覆盖/仿真：目标页垫在下面
                if mode == 2 || mode == 4 {
                    if dragX < 0, pageIndex + 1 < pages.count {
                        pageView(pages[pageIndex + 1],
                                 isFirst: false)
                    } else if dragX > 0, pageIndex > 0 {
                        pageView(pages[pageIndex - 1],
                                 isFirst: pageIndex - 1 == 0)
                    }
                }
                // 左右/滑动：相邻页跟随拖动
                if mode == 1 || mode == 3 {
                    if pageIndex > 0 {
                        pageView(pages[pageIndex - 1],
                                 isFirst: pageIndex - 1 == 0)
                            .offset(x: -geo.size.width + dragX)
                    }
                    if pageIndex + 1 < pages.count {
                        pageView(pages[pageIndex + 1], isFirst: false)
                            .offset(x: geo.size.width + dragX)
                    }
                }
                pageView(pages[clamped(pageIndex, 0, pages.count - 1)],
                         isFirst: pageIndex == 0)
                    .offset(x: mode == 5 ? 0 : dragX)
                    .rotation3DEffect(
                        .degrees(mode == 4
                                 ? Double(-dragX / max(1, geo.size.width)) * 55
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
                                 pageCount: pages.count))
            .onAppear {
                pageSize = geo.size
                syncPageFraction(pages.count)
            }
            .onChange(of: geo.size) { size in pageSize = size }
            .onChange(of: pages.count) { count in
                if pageIndex >= count { pageIndex = max(0, count - 1) }
                syncPageFraction(count)
            }
        }
        .id(chapter.id)
    }

    private func pageView(_ pageParas: [String],
                          isFirst: Bool) -> some View {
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
                if idx < pageParas.count - 1 {
                    Color.clear.frame(height: rs.paragraphSpacing)
                }
            }
            if locked {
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
            if store.readerBg == nil {
                bgColors[clamped(rs.bgIndex, 0, bgColors.count - 1)]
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
    private func pageGesture(width: CGFloat, pageCount: Int) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if rs.pageModeIndex == 5 { return }
                // 首末页拖动加阻尼
                var x = value.translation.width
                if (pageIndex == 0 && x > 0)
                    || (pageIndex >= pageCount - 1 && x < 0) {
                    x /= 3
                }
                dragX = x
            }
            .onEnded { value in
                let dx = value.translation.width
                let predicted = value.predictedEndTranslation.width
                if abs(dx) < 12, abs(value.translation.height) < 12 {
                    // 轻点分区
                    dragX = 0
                    let x = value.startLocation.x
                    if x < width / 3 {
                        turnPage(-1, pageCount: pageCount)
                    } else if x > width * 2 / 3 {
                        turnPage(1, pageCount: pageCount)
                    } else {
                        onToggleChrome()
                    }
                    return
                }
                if dx < -60 || predicted < -160 {
                    turnPage(1, pageCount: pageCount)
                } else if dx > 60 || predicted > 160 {
                    turnPage(-1, pageCount: pageCount)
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

    private func turnPage(_ d: Int, pageCount: Int) {
        let target = pageIndex + d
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

    private func load() async {
        loading = true; error = nil
        paras = []; displayTitle = ""; chapterFraction = 0
        pageIndex = 0; dragX = 0
        do {
            let r = try await API.novelContent(itemId: chapter.id,
                                               bookId: work.id)
            // 签名核心取到全文时 locked=false；只有回退 SSR 预览才提示
            title = r.title; text = r.text; locked = r.locked
            reprocess()
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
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
    @State private var pages: [API.MangaPage] = []
    @State private var error: String?
    @State private var loading = true

    var body: some View {
        Group {
            if loading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error {
                LoadStateView(message: error) { Task { await load() } }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(pages, id: \.id) { page in
                            MangaPageView(page: page)
                        }
                    }
                }
                .id(chapter.id)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: chapter.id) { await load() }
    }

    private func load() async {
        loading = true; error = nil
        do {
            pages = try await API.mangaImages(itemId: chapter.id,
                                              bookId: work.id)
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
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

// MARK: 短剧播放
struct DramaPlayer: View {
    let work: Work
    let chapter: Chapter
    var onPlaying: () -> Void = {}
    var onBlocked: () -> Void = {}
    @State private var player: AVPlayer?
    @State private var error: String?
    @State private var loading = true

    var body: some View {
        Group {
            if loading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error {
                LoadStateView(message: error) { Task { await load() } }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let player {
                // 不 ignoresSafeArea：视频只占顶/底栏之间的内容区，不压 chrome
                VideoPlayer(player: player)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // 黑底只铺内容区，不铺安全区，顶/底栏仍在正常 backdrop 上可读
        .background(Color.black)
        .task(id: chapter.id) { await load() }
        .onDisappear { player?.pause() }
    }

    private func load() async {
        loading = true; error = nil
        onBlocked()
        player?.pause()
        do {
            let url = try await API.dramaPlayURL(seriesId: work.id, vid: chapter.id)
            let asset = AVURLAsset(url: url, options: [
                "AVURLAssetHTTPHeaderFieldsKey": [
                    "User-Agent": API.ua,
                    "Referer": "https://fanqienovel.com/",
                ],
            ])
            guard !Task.isCancelled else { return }
            let item = AVPlayerItem(asset: asset)
            player = AVPlayer(playerItem: item)
            player?.play()
            onPlaying()
            // AVPlayerItem 自身失败（签名过期/403/编码不支持）不会抛错，
            // 轮询 status 把失败显出来给重试入口，避免黑屏死路
            Task {
                for _ in 0..<30 {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    if item.status == .failed {
                        if player?.currentItem === item {
                            error = item.error?.localizedDescription
                                ?? "播放失败，点重试或换一集"
                            onBlocked()
                        }
                        break
                    }
                    if item.status == .readyToPlay { break }
                }
            }
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }
}
