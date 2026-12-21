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

struct ReaderSettings: Codable {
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

struct AppSettings: Codable {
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
