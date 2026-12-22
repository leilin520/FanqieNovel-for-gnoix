import Foundation

enum WorkKind: String, Codable, CaseIterable {
    case novel, manga, drama
    var title: String {
        switch self {
        case .novel: return "小说"
        case .manga: return "漫画"
        case .drama: return "短剧"
        }
    }
    var badge: String {
        switch self {
        case .novel: return "小说"
        case .manga: return "漫画"
        case .drama: return "短剧"
        }
    }
}

struct Work: Identifiable, Codable, Hashable {
    var id: String
    var kind: WorkKind
    var title: String
    var author: String = ""
    var cover: String = ""
    var intro: String = ""
    var category: String = ""
    var score: String = ""
    var extra: String = ""
    var chapterCount: Int = 0
    var lastChapter: String = ""
    var wordCount: Int = 0
    var finished: Bool = false
}

struct Chapter: Identifiable, Codable, Hashable {
    var id: String
    var title: String
    var locked: Bool = false
    var index: Int = 0
}

struct ShelfItem: Identifiable, Codable {
    var work: Work
    var chapterId: String = ""
    var chapterIndex: Int = 0
    var chapterTitle: String = ""
    var percent: Double = 0
    /// 章内位置 0...1（小说滚动/分页进度、漫画滚动进度），
    /// 书架点开直达时恢复到上次位置；旧存档缺字段走 0
    var position: Double = 0
    /// 短剧上次播放秒数（集内位置），直达播放时 seek 恢复
    var playSeconds: Double = 0
    var updatedAt: Double = Date().timeIntervalSince1970
    var addedAt: Double = Date().timeIntervalSince1970
    var id: String { work.kind.rawValue + ":" + work.id }
}

struct HistoryItem: Identifiable, Codable {
    var work: Work
    var chapterTitle: String = ""
    var at: Double = Date().timeIntervalSince1970
    var id: String { work.kind.rawValue + ":" + work.id }
}

struct ReaderSettings: Codable, Equatable {
    var fontSize: Double = 19
    var lineSpacing: Double = 8
    var paragraphSpacing: Double = 10
    var pagePadding: Double = 20
    var bgIndex: Int = 0
    var headerLeft: String = "书名"
    var headerRight: String = "章节"
    var footerLeft: String = "进度"
    var footerRight: String = "时间"
    var showStatusBar: Bool = false
    // 己阅排版项（新增；旧存档缺字段走默认值，见下方容错解码）
    var charSpacing: Double = 0.5
    var indentChars: Double = 2.0
    var fontWeightIndex: Int = 1        // 0 细 1 中 2 粗
    var scriptIndex: Int = 0            // 0 原文 1 转简体 2 转繁体
    var alignIndex: Int = 0             // 0 两端 1 靠左 2 居中 3 靠右
    var separatorLines: Int = 0         // 段间分隔线 0 无 1/2/3 条
    var smartParagraph: Bool = true
    var mergeHardBreak: Bool = false
    var targetParaLen: Int = 80         // 合并硬换行目标段长（字）
    var punctuationRule: Bool = true    // 标点禁则
    var justifyBlank: Bool = false      // 页末匀空白（滚动阅读匀入行距）
    var marginTop: Double = 6
    var marginBottom: Double = 0
    var marginLeft: Double = 16
    var marginRight: Double = 16
    var titleAlignIndex: Int = 0        // 0 居中 1 靠左 2 靠右
    var titleScale: Double = 1.4        // 标题字号倍率
    var titleBottom: Double = 16        // 标题下距
    var chapterTop: Double = 12         // 章前距
    var chapterBottom: Double = 24      // 章后距
    var headerMid: String = "无"
    var footerMid: String = "电量 %"
    var headerShow: String = "显示"      // 显示/隐藏/状态栏显示时隐藏
    var footerShow: String = "显示"
    var shareLayout: Bool = false       // 页脚三格跟随页眉
    var textColorFollow: Bool = true    // 文字颜色跟随内容
    var textColorIndex: Int = 0
    var dividerOn: Bool = false
    var dividerColorIndex: Int = 0      // 0 默认，其余自定义色板
    var headerTopMargin: Double = 32    // 页眉上边距
    var footerBottomMargin: Double = 12 // 页脚下边距
    var pageModeIndex: Int = 0          // 翻页方式 0 连续滚动 1 左右翻页
                                        // 2 覆盖翻页 3 滑动翻页 4 仿真翻页 5 无动画
}

struct AppSettings: Codable, Equatable {
    var shelfGrid: Bool = true
    var storeGridNovel: Bool = false
    var storeGridManga: Bool = true
    var storeGridDrama: Bool = true
    var cardScale: Double = 1
    var showPercent: Bool = true
    var sortRecent: Bool = true
    var veil: Double = 0.55
    var readerVeil: Double = 0.55
    var shelfBgFile: String = ""
    var readerBgFile: String = ""
    var reader = ReaderSettings()
}

// MARK: 容错解码（字段缺失/新增字段不整表失败；放 extension 保 memberwise init）
extension Work {
    enum CodingKeys: String, CodingKey {
        case id, kind, title, author, cover, intro, category, score, extra
        case chapterCount, lastChapter, wordCount, finished
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        let rawKind = try c.decodeIfPresent(String.self, forKey: .kind) ?? ""
        kind = WorkKind(rawValue: rawKind) ?? .novel
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        author = try c.decodeIfPresent(String.self, forKey: .author) ?? ""
        cover = try c.decodeIfPresent(String.self, forKey: .cover) ?? ""
        intro = try c.decodeIfPresent(String.self, forKey: .intro) ?? ""
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? ""
        score = try c.decodeIfPresent(String.self, forKey: .score) ?? ""
        extra = try c.decodeIfPresent(String.self, forKey: .extra) ?? ""
        chapterCount = try c.decodeIfPresent(Int.self, forKey: .chapterCount) ?? 0
        lastChapter = try c.decodeIfPresent(String.self, forKey: .lastChapter) ?? ""
        wordCount = try c.decodeIfPresent(Int.self, forKey: .wordCount) ?? 0
        finished = try c.decodeIfPresent(Bool.self, forKey: .finished) ?? false
    }
}

extension Chapter {
    enum CodingKeys: String, CodingKey { case id, title, locked, index }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        locked = try c.decodeIfPresent(Bool.self, forKey: .locked) ?? false
        index = try c.decodeIfPresent(Int.self, forKey: .index) ?? 0
    }
}

extension ShelfItem {
    enum CodingKeys: String, CodingKey {
        case work, chapterId, chapterIndex, chapterTitle, percent
        case position, playSeconds, updatedAt, addedAt
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        work = try c.decodeIfPresent(Work.self, forKey: .work)
            ?? Work(id: "", kind: .novel, title: "")
        chapterId = try c.decodeIfPresent(String.self, forKey: .chapterId) ?? ""
        chapterIndex = try c.decodeIfPresent(Int.self, forKey: .chapterIndex) ?? 0
        chapterTitle = try c.decodeIfPresent(String.self, forKey: .chapterTitle) ?? ""
        percent = try c.decodeIfPresent(Double.self, forKey: .percent) ?? 0
        position = try c.decodeIfPresent(Double.self, forKey: .position) ?? 0
        playSeconds = try c.decodeIfPresent(Double.self, forKey: .playSeconds) ?? 0
        updatedAt = try c.decodeIfPresent(Double.self, forKey: .updatedAt) ?? 0
        addedAt = try c.decodeIfPresent(Double.self, forKey: .addedAt) ?? 0
    }
}

extension HistoryItem {
    enum CodingKeys: String, CodingKey { case work, chapterTitle, at }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        work = try c.decodeIfPresent(Work.self, forKey: .work)
            ?? Work(id: "", kind: .novel, title: "")
        chapterTitle = try c.decodeIfPresent(String.self, forKey: .chapterTitle) ?? ""
        at = try c.decodeIfPresent(Double.self, forKey: .at) ?? 0
    }
}

extension ReaderSettings {
    enum CodingKeys: String, CodingKey {
        case fontSize, lineSpacing, paragraphSpacing, pagePadding, bgIndex
        case headerLeft, headerRight, footerLeft, footerRight, showStatusBar
        case charSpacing, indentChars, fontWeightIndex, scriptIndex, alignIndex
        case separatorLines, smartParagraph, mergeHardBreak, targetParaLen
        case punctuationRule, justifyBlank
        case marginTop, marginBottom, marginLeft, marginRight
        case titleAlignIndex, titleScale, titleBottom, chapterTop, chapterBottom
        case headerMid, footerMid, headerShow, footerShow, shareLayout
        case textColorFollow, textColorIndex, dividerOn, dividerColorIndex
        case headerTopMargin, footerBottomMargin, pageModeIndex
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ReaderSettings()
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? d.fontSize
        lineSpacing = try c.decodeIfPresent(Double.self, forKey: .lineSpacing) ?? d.lineSpacing
        paragraphSpacing = try c.decodeIfPresent(Double.self, forKey: .paragraphSpacing) ?? d.paragraphSpacing
        pagePadding = try c.decodeIfPresent(Double.self, forKey: .pagePadding) ?? d.pagePadding
        bgIndex = try c.decodeIfPresent(Int.self, forKey: .bgIndex) ?? d.bgIndex
        headerLeft = try c.decodeIfPresent(String.self, forKey: .headerLeft) ?? d.headerLeft
        headerRight = try c.decodeIfPresent(String.self, forKey: .headerRight) ?? d.headerRight
        footerLeft = try c.decodeIfPresent(String.self, forKey: .footerLeft) ?? d.footerLeft
        footerRight = try c.decodeIfPresent(String.self, forKey: .footerRight) ?? d.footerRight
        showStatusBar = try c.decodeIfPresent(Bool.self, forKey: .showStatusBar) ?? d.showStatusBar
        charSpacing = try c.decodeIfPresent(Double.self, forKey: .charSpacing) ?? d.charSpacing
        indentChars = try c.decodeIfPresent(Double.self, forKey: .indentChars) ?? d.indentChars
        fontWeightIndex = try c.decodeIfPresent(Int.self, forKey: .fontWeightIndex) ?? d.fontWeightIndex
        scriptIndex = try c.decodeIfPresent(Int.self, forKey: .scriptIndex) ?? d.scriptIndex
        alignIndex = try c.decodeIfPresent(Int.self, forKey: .alignIndex) ?? d.alignIndex
        separatorLines = try c.decodeIfPresent(Int.self, forKey: .separatorLines) ?? d.separatorLines
        smartParagraph = try c.decodeIfPresent(Bool.self, forKey: .smartParagraph) ?? d.smartParagraph
        mergeHardBreak = try c.decodeIfPresent(Bool.self, forKey: .mergeHardBreak) ?? d.mergeHardBreak
        targetParaLen = try c.decodeIfPresent(Int.self, forKey: .targetParaLen) ?? d.targetParaLen
        punctuationRule = try c.decodeIfPresent(Bool.self, forKey: .punctuationRule) ?? d.punctuationRule
        justifyBlank = try c.decodeIfPresent(Bool.self, forKey: .justifyBlank) ?? d.justifyBlank
        marginTop = try c.decodeIfPresent(Double.self, forKey: .marginTop) ?? d.marginTop
        marginBottom = try c.decodeIfPresent(Double.self, forKey: .marginBottom) ?? d.marginBottom
        marginLeft = try c.decodeIfPresent(Double.self, forKey: .marginLeft) ?? d.marginLeft
        marginRight = try c.decodeIfPresent(Double.self, forKey: .marginRight) ?? d.marginRight
        titleAlignIndex = try c.decodeIfPresent(Int.self, forKey: .titleAlignIndex) ?? d.titleAlignIndex
        titleScale = try c.decodeIfPresent(Double.self, forKey: .titleScale) ?? d.titleScale
        titleBottom = try c.decodeIfPresent(Double.self, forKey: .titleBottom) ?? d.titleBottom
        chapterTop = try c.decodeIfPresent(Double.self, forKey: .chapterTop) ?? d.chapterTop
        chapterBottom = try c.decodeIfPresent(Double.self, forKey: .chapterBottom) ?? d.chapterBottom
        headerMid = try c.decodeIfPresent(String.self, forKey: .headerMid) ?? d.headerMid
        footerMid = try c.decodeIfPresent(String.self, forKey: .footerMid) ?? d.footerMid
        headerShow = try c.decodeIfPresent(String.self, forKey: .headerShow) ?? d.headerShow
        footerShow = try c.decodeIfPresent(String.self, forKey: .footerShow) ?? d.footerShow
        shareLayout = try c.decodeIfPresent(Bool.self, forKey: .shareLayout) ?? d.shareLayout
        textColorFollow = try c.decodeIfPresent(Bool.self, forKey: .textColorFollow) ?? d.textColorFollow
        textColorIndex = try c.decodeIfPresent(Int.self, forKey: .textColorIndex) ?? d.textColorIndex
        dividerOn = try c.decodeIfPresent(Bool.self, forKey: .dividerOn) ?? d.dividerOn
        dividerColorIndex = try c.decodeIfPresent(Int.self, forKey: .dividerColorIndex) ?? d.dividerColorIndex
        headerTopMargin = try c.decodeIfPresent(Double.self, forKey: .headerTopMargin) ?? d.headerTopMargin
        footerBottomMargin = try c.decodeIfPresent(Double.self, forKey: .footerBottomMargin) ?? d.footerBottomMargin
        pageModeIndex = try c.decodeIfPresent(Int.self, forKey: .pageModeIndex) ?? d.pageModeIndex
    }
}

extension AppSettings {
    enum CodingKeys: String, CodingKey {
        case shelfGrid, storeGridNovel, storeGridManga, storeGridDrama
        case cardScale, showPercent, sortRecent, veil, readerVeil
        case shelfBgFile, readerBgFile, reader
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        shelfGrid = try c.decodeIfPresent(Bool.self, forKey: .shelfGrid) ?? d.shelfGrid
        storeGridNovel = try c.decodeIfPresent(Bool.self, forKey: .storeGridNovel) ?? d.storeGridNovel
        storeGridManga = try c.decodeIfPresent(Bool.self, forKey: .storeGridManga) ?? d.storeGridManga
        storeGridDrama = try c.decodeIfPresent(Bool.self, forKey: .storeGridDrama) ?? d.storeGridDrama
        cardScale = try c.decodeIfPresent(Double.self, forKey: .cardScale) ?? d.cardScale
        showPercent = try c.decodeIfPresent(Bool.self, forKey: .showPercent) ?? d.showPercent
        sortRecent = try c.decodeIfPresent(Bool.self, forKey: .sortRecent) ?? d.sortRecent
        veil = try c.decodeIfPresent(Double.self, forKey: .veil) ?? d.veil
        readerVeil = try c.decodeIfPresent(Double.self, forKey: .readerVeil) ?? d.readerVeil
        shelfBgFile = try c.decodeIfPresent(String.self, forKey: .shelfBgFile) ?? d.shelfBgFile
        readerBgFile = try c.decodeIfPresent(String.self, forKey: .readerBgFile) ?? d.readerBgFile
        reader = try c.decodeIfPresent(ReaderSettings.self, forKey: .reader) ?? d.reader
    }
}
