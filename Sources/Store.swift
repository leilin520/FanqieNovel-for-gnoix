import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

enum FanqieStorage {
    static var injectedDirectory: URL?
    static var dir: URL {
        let base: URL
        if let injectedDirectory {
            base = injectedDirectory
        } else {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            base = docs.appendingPathComponent("fanqie", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }
}

@MainActor
final class Store: ObservableObject {
    static let shared = Store()
    @Published var shelf: [ShelfItem] = []
    @Published var history: [HistoryItem] = []
    @Published var settings = AppSettings()
    @Published var shelfBg: UIImage?
    @Published var readerBg: UIImage?
    @Published var organizeShelf = false

    private init() { load() }

    private func file(_ name: String) -> URL {
        FanqieStorage.dir.appendingPathComponent(name)
    }

    func load() {
        if let v: [ShelfItem] = loadFile("shelf.json") { shelf = v }
        if let v: [HistoryItem] = loadFile("history.json") { history = v }
        if let v: AppSettings = loadFile("settings.json") { settings = v }
        shelfBg = loadImage(settings.shelfBgFile)
        readerBg = loadImage(settings.readerBgFile)
    }

    /// 解码失败把原文件改名 .bak 留底，后续 save 写新文件，不静默覆盖
    private func loadFile<T: Decodable>(_ name: String) -> T? {
        let url = file(name)
        guard let d = try? Data(contentsOf: url) else { return nil }
        do {
            return try JSONDecoder().decode(T.self, from: d)
        } catch {
            let bak = file(name + ".bak")
            try? FileManager.default.removeItem(at: bak)
            try? FileManager.default.moveItem(at: url, to: bak)
            return nil
        }
    }

    private func loadImage(_ name: String) -> UIImage? {
        guard !name.isEmpty,
              let d = try? Data(contentsOf: file(name)) else { return nil }
        return UIImage(data: d)
    }

    private func save<T: Encodable>(_ v: T, _ name: String) {
        if let d = try? JSONEncoder().encode(v) {
            try? d.write(to: file(name), options: .atomic)
        }
    }

    func saveShelf() { save(shelf, "shelf.json") }
    func saveHistory() { save(history, "history.json") }
    func saveSettings() { save(settings, "settings.json") }

    func setBackground(_ image: UIImage?, reader: Bool) {
        let name = reader ? "reader-bg.jpg" : "shelf-bg.jpg"
        if let image, let d = image.jpegData(compressionQuality: 0.85) {
            try? d.write(to: file(name), options: .atomic)
            if reader { settings.readerBgFile = name; readerBg = image }
            else { settings.shelfBgFile = name; shelfBg = image }
        } else {
            try? FileManager.default.removeItem(at: file(name))
            if reader { settings.readerBgFile = ""; readerBg = nil }
            else { settings.shelfBgFile = ""; shelfBg = nil }
        }
        saveSettings()
    }

    func isOnShelf(_ work: Work) -> Bool {
        shelf.contains { $0.work.id == work.id && $0.work.kind == work.kind }
    }

    func addToShelf(_ work: Work) {
        guard !isOnShelf(work) else { return }
        shelf.insert(ShelfItem(work: work), at: 0)
        saveShelf()
    }

    func removeFromShelf(_ ids: Set<String>) {
        shelf.removeAll { ids.contains($0.id) }
        saveShelf()
    }

    func updateProgress(work: Work, chapter: Chapter, total: Int) {
        let pct = total > 0 ? Double(chapter.index + 1) / Double(total) : 0
        if let i = shelf.firstIndex(where: { $0.work.id == work.id && $0.work.kind == work.kind }) {
            shelf[i].chapterId = chapter.id
            shelf[i].chapterIndex = chapter.index
            shelf[i].chapterTitle = chapter.title
            shelf[i].percent = pct
            shelf[i].updatedAt = Date().timeIntervalSince1970
            if settings.sortRecent {
                let item = shelf.remove(at: i)
                shelf.insert(item, at: 0)
            }
            saveShelf()
        }
        history.removeAll { $0.work.id == work.id && $0.work.kind == work.kind }
        history.insert(HistoryItem(work: work, chapterTitle: chapter.title), at: 0)
        if history.count > 100 { history = Array(history.prefix(100)) }
        saveHistory()
    }

    func progress(for work: Work) -> ShelfItem? {
        shelf.first { $0.work.id == work.id && $0.work.kind == work.kind }
    }

    var sortedShelf: [ShelfItem] {
        settings.sortRecent
            ? shelf.sorted { $0.updatedAt > $1.updatedAt }
            : shelf.sorted { $0.addedAt > $1.addedAt }
    }
}

/// 自定义图片背景 + 白罩（跟己阅一样：图铺满，veil 控制罩浓度）
struct BackgroundLayer: View {
    let image: UIImage?
    let veil: Double
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            Color(.systemBackground)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                // 深色模式用黑罩，白字才可读；浅色用白罩配黑字
                (scheme == .dark ? Color.black : Color.white).opacity(veil)
            }
        }
        .clipped()
        // 背景层只展示不吃点击：展开到安全区外时不能盖住胶囊导航条
        .allowsHitTesting(false)
    }
}
