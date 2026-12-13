import SwiftUI
import ImageIO

struct PageMark: Codable, Identifiable, Equatable {
    var id = UUID()
    let chapter:Int
    let title:String
    let offset:Int
    let page:Int
    let quote:String
    let edition:String
    func position(in chapters:[Chapter],book:Book)->Int? {
        if chapters.indices.contains(chapter) && (edition==book.dataID || chapters[chapter].title.clean==title.clean) { return chapter }
        return chapters.firstIndex{$0.title.clean==title.clean}
    }
}

struct Book: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var title: String
    var author: String
    var art: Int
    var edition:String?
    var dataID:String { edition ?? id }
    var marks:[PageMark]?
    var coverFile:String?
    var entry: Entry?
    var source: Source?
    var chapter = 0
    var offset = 0
    var progress: Double?
    var lastOpened = Date.distantPast
}
enum Resources {
    static func url(_ name:String,_ ext:String) -> URL? {
        #if os(macOS)
        if let path = ProcessInfo.processInfo.environment["FOLIO_RESOURCES"] {
            let dir = ext == "png" ? "Art/" : ""
            let url = URL(fileURLWithPath:path).appendingPathComponent(dir+name+"."+ext)
            return FileManager.default.fileExists(atPath:url.path) ? url : nil
        }
        #endif
        return Bundle.main.url(forResource:name,withExtension:ext)
    }
    static func fonts() {
        if let url = url("NotoSerifSC-Regular","otf") {
            CTFontManagerRegisterFontsForURL(url as CFURL,.process,nil)
        }
    }
}
// Let the foreground reader, offline downloader and look-ahead share one fetch per edition.
actor ChapterCache {
    static let shared = ChapterCache()
    private var loading: [String: Task<String, Error>] = [:]
    private var recent: [(String,String)] = []
    func text(_ key:String, fetch:@escaping @Sendable () async throws -> String) async throws -> String {
        if let hit=recent.first(where:{$0.0==key}) { return hit.1 }
        if let pending=loading[key] { return try await pending.value }
        let work=Task { try await fetch() }
        loading[key]=work
        defer { loading[key]=nil }
        let text=try await work.value
        recent.append((key,text))
        if recent.count>4 { recent.removeFirst() }
        return text
    }
    func discard(_ id:String) async {
        let prefix=id+"-"
        let pending=loading.filter{$0.key.hasPrefix(prefix)}
        for task in pending.values { task.cancel(); _ = await task.result }
        recent.removeAll{$0.0.hasPrefix(prefix)}
        let fm=FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath:Disk.folder.path)) ?? [] where name==id || name.hasPrefix(prefix) {
            try? fm.removeItem(at:Disk.folder.appendingPathComponent(name))
        }
    }
}
enum Disk {
    static let folder:URL = {
        #if os(macOS)
        if ProcessInfo.processInfo.environment["FOLIO_RESOURCES"] != nil {
            return URL.temporaryDirectory.appendingPathComponent("FolioCheck-"+UUID().uuidString)
        }
        #endif
        return URL.applicationSupportDirectory.appendingPathComponent("JianshanOpenLibrary")
    }()
    static func read<T:Decodable>(_ type:T.Type,_ url:URL) throws -> T {
        try JSONDecoder().decode(type,from:Data(contentsOf:url))
    }
    static func save<T:Encodable>(_ value:T,_ name:String) throws {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        try JSONEncoder().encode(value).write(to:folder.appendingPathComponent(name),options:.atomic)
    }
    static func load(_ book:Book) async throws -> [Chapter] {
        let url = folder.appendingPathComponent(book.dataID)
        if !FileManager.default.fileExists(atPath:url.path), let source=book.source, let entry=book.entry {
            let fetched: [Chapter]
            if source.bookSourceUrl==nil {
                fetched = try await Fetch.split(Fetch.decode(Fetch.data(entry.url)))
            } else { fetched = try await source.chapters(for:entry) }
            guard !fetched.isEmpty else { throw Issue("该版本暂时无法读取，请切换书源") }
            try Task.checkCancellation()
            try save(fetched,book.dataID)
            return fetched
        }
        let result = try read([Chapter].self,url)
        guard !result.isEmpty else { throw Issue("找不到章节") }
        return result
    }
    static func body(_ book:Book,_ chapter:Chapter,_ index:Int) async throws -> String {
        guard let url = chapter.link, let source = book.source else { return chapter.text }
        let key = "\(book.dataID)-\(index)"
        return try await ChapterCache.shared.text(key) {
            if let cached = try? read(String.self,folder.appendingPathComponent(key)) { return cached }
            let spec=url.absoluteString+(chapter.requestOptions.map{","+$0} ?? "")
            let req=try Rule.request(spec,base:nil)
            let text = try await source.chapterText(req)
            try Task.checkCancellation()
            guard !text.clean.isEmpty else { throw Issue("章节正文为空") }
            try save(text,key)
            return text
        }
    }
}

@Observable @MainActor final class Library {
    struct State: Codable {
        var awards:[PrizeGroup]?
        var books: [Book] = []
        var sources: [Source] = []
    }
    @ObservationIgnored private var delayedRecord:Task<Void,Never>?
    @ObservationIgnored private var recording=false
    var state = State() { didSet { if !recording { persist() } } }
    func flushPosition() {
        if delayedRecord != nil { persist() }
    }
    var message: String?
    var current: Book? {
        didSet {
            guard current==nil, let old=oldValue, !state.books.contains(where:{$0.id==old.id}) else { return }
            Task { await ChapterCache.shared.discard(old.dataID) }
        }
    }
    func readingCopy(_ entry:Entry,_ source:Source) -> Book {
        if let saved=state.books.first(where:{$0.entry?.id==entry.id}) { return saved }
        var rules=source
        rules.books=nil
        return Book(title:entry.title,author:entry.author,art:6,entry:entry,source:rules)
    }
    func startReading(_ book:Book) {
        if state.books.contains(where:{$0.id==book.id}) { open(book) }
        else { current=book }
    }
    func keepCurrent() {
        guard var book=current,!state.books.contains(where:{$0.id==book.id}) else { return }
        book.lastOpened=Date()
        state.books.insert(book,at:0)
        if let cover=book.entry?.cover {
            Task {
                if let file=try? await Disk.cover(cover),let i=state.books.firstIndex(where:{$0.id==book.id && $0.dataID==book.dataID}),state.books[i].coverFile==nil {
                    state.books[i].coverFile=file
                }
            }
        }
    }
    var details:Book?
    var jobs:[String:Task<Void,Never>] = [:]
    var status:[String:Offline] = [:]
    var busy = false
    let history = ReadingHistory()
    private var writable = true
    init(preview:Bool = false) {
        writable = !preview
        let url = Disk.folder.appendingPathComponent("library.json")
        if writable && FileManager.default.fileExists(atPath:url.path) {
            do {
                var saved = try Disk.read(State.self,url)
                // Previous built-in books used numeric IDs. Keep imported and replaced editions.
                saved.books.removeAll { !$0.id.isEmpty && $0.id.allSatisfy(\.isNumber) && $0.edition==nil && $0.entry==nil }
                state = saved
            }
            catch { writable = false; message = "书架读取失败，已暂停写入以保护原数据。" }
        }
    }
    private func persist() {
        delayedRecord?.cancel(); delayedRecord=nil
        guard writable else { return }
        do { try Disk.save(state,"library.json") } catch { message = error.localizedDescription }
    }
    func open(_ book:Book) {
        guard let idx = state.books.firstIndex(where:{$0.id == book.id}) else { return }
        state.books[idx].lastOpened = Date()
        current = state.books[idx]
    }
    func record(_ book:Book, chapter:Int, offset:Int, progress:Double) {
        guard let idx = state.books.firstIndex(where:{$0.id == book.id && $0.dataID==book.dataID}) else {
            if var trial=current,trial.dataID==book.dataID {
                trial.chapter=chapter;trial.offset=offset;trial.progress=progress;current=trial
            }
            return
        }
        if state.books[idx].chapter==chapter && state.books[idx].offset==offset && state.books[idx].progress==progress { return }
        var copy = state.books[idx]
        copy.chapter = chapter; copy.offset = offset; copy.progress = progress
        // Coalesce flips instead of encoding every imported rule on the page-turn path.
        recording=true
        state.books[idx] = copy
        recording=false
        delayedRecord?.cancel()
        delayedRecord=Task { [weak self] in
            do { try await Task.sleep(for:.milliseconds(850)) } catch { return }
            self?.persist()
        }
    }
    func store(_ book:Book,_ chapters:[Chapter]) throws {
        try Disk.save(chapters,book.dataID)
        state.books.insert(book,at:0)
        open(book)
    }
    @discardableResult
    func add(_ entry:Entry,_ source:Source) -> Book {
        if let existing=state.books.first(where:{$0.entry?.id == entry.id}) { return existing }
        var rules=source
        rules.books=nil
        let book=Book(title:entry.title,author:entry.author,art:Int.random(in:1...6),entry:entry,source:rules)
        state.books.insert(book,at:0)
        if let cover=entry.cover {
            Task {
                if let file=try? await Disk.cover(cover),let i=state.books.firstIndex(where:{$0.id==book.id}),state.books[i].coverFile==nil {
                    state.books[i].coverFile=file
                }
            }
        }
        if source.books != nil { download(book) }
        return book
    }
    func importData(_ url:URL,asSource:Bool) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let data:Data
            if url.isFileURL { data = try await Task.detached { try Fetch.file(url) }.value }
            else { data = try await Fetch.data(url,limit:20_000_000) }
            if asSource {
                let (items,skipped) = try await Task.detached { try Source.parse(data) }.value
                let incoming=Set(items.map(\.id))
                var seen=Set<String>()
                let updated=state.sources.filter{!incoming.contains($0.id)} + items.reversed().filter{seen.insert($0.id).inserted}.reversed()
                state.sources = updated
                message = "已导入或更新 \(Set(items.map(\.id)).count) 个书源，\(items.filter(\.searchable).count) 个可尝试搜索" + (skipped>0 ? "，跳过 \(skipped) 个不兼容的书源" : "")
            } else {
                let chapters = try await Task.detached { try Fetch.split(Fetch.decode(data)) }.value
                try store(Book(title:url.deletingPathExtension().lastPathComponent,author:"本地书籍",art:Int.random(in:1...6)),chapters)
            }
        } catch { message = error.localizedDescription }
    }
}

struct ReadingDay:Codable,Identifiable {
    var day:Date
    var bookID:String
    var title:String
    var author:String
    var art:Int
    var seconds:TimeInterval
    var coverFile:String?
    var id:String { bookID + String(day.timeIntervalSince1970) }
}

@MainActor @Observable final class ReadingHistory {
    private(set) var days:[ReadingDay]
    private let defaults:UserDefaults
    init(defaults:UserDefaults = .standard) {
        self.defaults = defaults
        days = (try? JSONDecoder().decode([ReadingDay].self,from:defaults.data(forKey:"days-v1") ?? Data())) ?? []
    }
    func add(_ book:Book,from start:Date,to end:Date) {
        guard end>start, end.timeIntervalSince(start)<210 else { return }
        let calendar = Calendar.current
        var instant = start
        while instant<end {
            guard let interval = calendar.dateInterval(of:.day,for:instant) else { break }
            let stop = min(end,interval.end)
            let seconds = stop.timeIntervalSince(instant)
            if let i = days.lastIndex(where:{$0.day==interval.start && $0.bookID==book.id}) {
                days[i].seconds += seconds
            } else {
                days.append(ReadingDay(day:interval.start,bookID:book.id,title:book.title,author:book.author,art:book.art,seconds:seconds,coverFile:book.coverFile))
            }
            instant = stop
        }
        defaults.set(try? JSONEncoder().encode(days),forKey:"days-v1")
    }
}

struct ReadingMeter:ViewModifier {
    @Environment(Library.self) private var library
    @Environment(\.scenePhase) private var phase
    @State private var last:Date?
    @State private var expires = Date.distantPast
    let book:Book
    let visible:Bool
    let event:Int
    func flush(_ now:Date) {
        guard let last else { return }
        library.history.add(book,from:last,to:min(expires,now))
        self.last = now<expires ? now:nil
    }
    func restart() {
        let now = Date()
        flush(now)
        if visible && phase == .active {
            last = now; expires = now.addingTimeInterval(180)
        } else { last = nil }
    }
    func body(content:Content)->some View {
        content.onAppear { restart() }
            .onChange(of:visible) { _,_ in restart() }
            .onChange(of:phase) { _,_ in restart() }
            .onChange(of:event) { _,_ in restart() }
            .onDisappear { flush(Date());last = nil }
            .task {
                while !Task.isCancelled {
                    do { try await Task.sleep(for:.seconds(10)) } catch { return }
                    flush(Date())
                }
            }
    }
}

struct Offline {
    var done = 0
    var total = 0
    var failed:[String] = []
    var complete:Bool { total>0 && done==total }
}
extension Disk {
    static func cover(_ url:URL) async throws -> String {
        let data:Data
        if url.isFileURL { data = try fileData(url) }
        else { data = try await Fetch.data(url,limit:8_000_000) }
        return try saveCover(await coverJPEG(data))
    }
    static func coverJPEG(_ data:Data) async throws -> Data {
        let options:[CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:900]
        guard let src = CGImageSourceCreateWithData(data as CFData,nil),
              let image = CGImageSourceCreateThumbnailAtIndex(src,0,options as CFDictionary) else { throw Issue("封面不是可读取的图片") }
        let bytes = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(bytes,"public.jpeg" as CFString,1,nil) else { throw Issue("无法保存封面") }
        CGImageDestinationAddImage(target,image,nil)
        guard CGImageDestinationFinalize(target) else { throw Issue("无法生成封面") }
        return bytes as Data
    }
    static func saveCover(_ bytes:Data) throws -> String {
        let name = UUID().uuidString + ".jpg"
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        try bytes.write(to:folder.appendingPathComponent(name),options:.atomic)
        return name
    }
    static func fileData(_ url:URL) throws -> Data { try Fetch.file(url) }
    static func offline(_ book:Book,_ chapters:[Chapter]) async -> Offline {
        var result = Offline(total:chapters.count)
        for (n,c) in chapters.enumerated() {
            if c.link==nil || FileManager.default.fileExists(atPath:folder.appendingPathComponent("\(book.dataID)-\(n)").path) { result.done+=1 }
        }
        return result
    }
}

extension Library {
    func download(_ book:Book) {
        let key = book.dataID
        guard jobs[key]==nil else { return }
        jobs[key] = Task {
            defer { jobs[key]=nil }
            do {
                let chapters = try await Disk.load(book)
                var info = await Disk.offline(book,chapters)
                status[key] = info
                for (n,c) in chapters.enumerated() where c.link != nil {
                    try Task.checkCancellation()
                    if FileManager.default.fileExists(atPath:Disk.folder.appendingPathComponent("\(key)-\(n)").path) { continue }
                    do {
                        _ = try await Disk.body(book,c,n)
                        info.done+=1
                    } catch {
                        if Task.isCancelled { return }
                        info.failed.append(c.title)
                    }
                    status[key] = info
                    try await Task.sleep(for:.milliseconds(250))
                }
                var final = await Disk.offline(book,chapters)
                final.failed = info.failed
                status[key] = final
            } catch {
                if !Task.isCancelled { status[key] = Offline(failed:[error.localizedDescription]) }
            }
        }
    }
    func replace(_ book:Book,with entry:Entry,from source:Source) async throws -> String {
        guard jobs[book.dataID]==nil else { throw Issue("请先暂停下载") }
        let before = (try? Disk.read([Chapter].self,Disk.folder.appendingPathComponent(book.dataID))) ?? []
        let after = try await source.chapters(for:entry)
        guard !after.isEmpty else { throw Issue("新书源没有可读章节") }
        let name = before.indices.contains(book.chapter) ? before[book.chapter].title : ""
        let matched = after.firstIndex { !$0.title.isEmpty && $0.title.clean == name.clean }
        let index = matched ?? min(book.chapter,after.count-1)
        var changed = book
        changed.edition = UUID().uuidString
        changed.entry = entry
        var rules = source
        rules.books = nil
        changed.source = rules
        changed.chapter = index
        changed.offset = 0
        changed.progress = Double(index)/Double(after.count)
        let body = try await Disk.body(changed,after[index],index)
        guard !body.clean.isEmpty else { throw Issue("新书源正文为空") }
        try Task.checkCancellation()
        let shelf = state.books.firstIndex(where:{$0.id==book.id && $0.dataID==book.dataID})
        let reading = current?.dataID==book.dataID
        guard shelf != nil || reading else { throw Issue("正在阅读的版本已变更") }
        try Disk.save(after,changed.dataID)
        if let shelf { state.books[shelf] = changed }
        else { Task { await ChapterCache.shared.discard(book.dataID) } }
        if reading { current=changed }
        return matched == nil ? "未匹配到同名章节，已按原章序定位到「\(after[index].title)」。" : "已定位到「\(name)」章首。"
    }
}
