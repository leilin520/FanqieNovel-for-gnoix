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
        case work, chapterId, chapterIndex, chapterTitle, percent, updatedAt, addedAt
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        work = try c.decodeIfPresent(Work.self, forKey: .work)
            ?? Work(id: "", kind: .novel, title: "")
        chapterId = try c.decodeIfPresent(String.self, forKey: .chapterId) ?? ""
        chapterIndex = try c.decodeIfPresent(Int.self, forKey: .chapterIndex) ?? 0
        chapterTitle = try c.decodeIfPresent(String.self, forKey: .chapterTitle) ?? ""
        percent = try c.decodeIfPresent(Double.self, forKey: .percent) ?? 0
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
