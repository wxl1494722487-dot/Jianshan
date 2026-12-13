import SwiftUI
import UniformTypeIdentifiers
import ImageIO
import PhotosUI

enum SectionTab:Int,CaseIterable {
    case shelf,stats,awards
    var title:String { ["书架","统计","奖项"][rawValue] }
    var symbol:String { ["books.vertical","chart.bar","trophy"][rawValue] }
}
extension View {
    @ViewBuilder func crystal<S:Shape>(_ shape:S, press:Bool = false) -> some View {
        if #available(iOS 26, macOS 26, *) {
            self.glassEffect(.regular.interactive(press),in:shape)
                .background(.background.opacity(0.34),in:shape)
                .overlay { shape.stroke(Color.primary.opacity(0.08),lineWidth:0.65).allowsHitTesting(false) }
        } else {
            self.background(.ultraThinMaterial,in:shape)
                .overlay(shape.stroke(.white.opacity(0.36),lineWidth:0.7))
                .shadow(color:.black.opacity(0.09),radius:9,y:4)
        }
    }
    @ViewBuilder func glassGroup(distance:CGFloat = 8) -> some View {
        if #available(iOS 26, macOS 26, *) {
            GlassEffectContainer(spacing:distance) { self }
        } else { self }
    }
    @ViewBuilder func lens(_ id:String,in space:Namespace.ID)->some View {
        if #available(iOS 26,macOS 26,*) { self.glassEffectID(id,in:space) }
        else { self }
    }
}

struct FloatingDock:View {
    @Binding var tab:SectionTab
    @Namespace private var lens
    @GestureState private var slide:CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body:some View {
        HStack(spacing:0) {
            ForEach(SectionTab.allCases,id:\.self) { item in
                Button {
                    withAnimation(reduce ? nil:.snappy(duration:0.32)) { tab=item }
                } label:{
                    HStack(spacing:7) {
                        Image(systemName:item.symbol).symbolVariant(tab==item ? .fill:.none)
                            .font(.system(size:20,weight:.regular)).frame(height:23)
                        Text(item.title).font(.system(size:14,weight:.semibold))
                    }
                    .foregroundStyle(tab==item ? Color.accentInk:Color.primary.opacity(0.78))
                    .frame(maxWidth:.infinity).frame(height:48).contentShape(Capsule())
                    .background {
                        if tab==item {
                            Capsule().fill(Color.accentInk.opacity(0.115))
                                .matchedGeometryEffect(id:"selection",in:lens)
                                .offset(x:slide)
                        }
                    }
                }.buttonStyle(.plain).accessibilityAddTraits(tab==item ? .isSelected:[])
            }
        }
        .padding(5).frame(maxWidth:312).crystal(Capsule(),press:true)
        .sensoryFeedback(.selection,trigger:tab)
        .simultaneousGesture(DragGesture(minimumDistance:8)
            .updating($slide){ v,state,_ in state = min(88,max(-88,v.translation.width*0.78)) }
            .onEnded { v in
                let delta = v.predictedEndTranslation.width
                if abs(delta)>30,let next = SectionTab(rawValue:tab.rawValue+(delta>0 ? 1:-1)) {
                    withAnimation(reduce ? nil:.snappy) { tab=next }
                }
            })
        .padding(.horizontal,22).padding(.bottom,8)
    }
}
struct Home:View {
    @Environment(Library.self) var library
    private enum Destination:Hashable { case find,sources }
    @State private var path:[Destination]=[]
    @State private var tab = SectionTab.shelf
    @AppStorage("app.appearance") private var mode=AppAppearance.system
    @Environment(\.colorScheme) private var scheme
    @State private var pendingRead:Book?
    @State private var picking = false
    @State private var wantsSource = false
    @State private var link = ""
    @State private var askLink = false
    var body:some View {
        @Bindable var library = library
        NavigationStack(path:$path) {
            ZStack(alignment:.bottom) {
                Group {
                    switch tab {
                    case .shelf:
                        Shelf(find:{path.append(.find)},sources:{path.append(.sources)},add:{wantsSource=false;picking=true})
                    case .stats: ReadingStats()
                    case .awards: Awards()
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity).transition(.opacity)
                FloatingDock(tab:$tab)
            }
            #if os(iOS)
            .toolbar(.hidden,for:.navigationBar)
            #endif
            .navigationDestination(for:Destination.self) { destination in
                Group {
                    switch destination {
                    case .find: FindBooks(toSources:{path.append(.sources)})
                    case .sources: SourceList(file:{wantsSource=true;picking=true},url:{askLink=true})
                    }
                }
                .navigationTitle(destination == .find ? "找书":"书源管理")
                #if os(iOS)
                .toolbar(.visible,for:.navigationBar)
                .navigationBarTitleDisplayMode(.inline)
                #endif
            }
        }
        .tint(.accentInk)
        .overlay { if library.busy { ZStack { Color.black.opacity(0.08).ignoresSafeArea(); ProgressView("正在载入").padding(24).background(.regularMaterial,in:RoundedRectangle(cornerRadius:18)) } } }
        .preferredColorScheme(mode.scheme)
        .sheet(item:$library.details,onDismiss:{
            if let pendingRead { library.open(pendingRead);self.pendingRead=nil }
        }) { book in BookDetails(original:book,onRead:{pendingRead=$0}) }
        .fileImporter(isPresented:$picking,allowedContentTypes:wantsSource ? [.json,.plainText]:[.plainText]) { result in
            do {
                let url = try result.get()
                Task { await library.importData(url,asSource:wantsSource) }
            } catch { library.message = error.localizedDescription }
        }
        .alert("导入书源",isPresented:$askLink) {
            TextField("https://…",text:$link)
                #if os(iOS)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                #endif
            Button("取消",role:.cancel) {}
            Button("导入") {
                do {
                    let url = try link.secureURL()
                    link = ""
                    Task { await library.importData(url,asSource:true) }
                } catch { library.message = error.localizedDescription }
            }
        } message: { Text("粘贴可信的 JSON 书源链接") }
        .alert("见山",isPresented:Binding(get:{ library.message != nil },set:{if !$0 { library.message=nil }})) {
            Button("好") { library.message = nil }
        } message:{ Text(library.message ?? "") }
        #if os(iOS)
        .fullScreenCover(item:$library.current) { book in ReadingSession(initial:book,night:(mode.scheme ?? scheme) == .dark) }
        #else
        .sheet(item:$library.current) { book in ReadingSession(initial:book,night:(mode.scheme ?? scheme) == .dark).frame(width:393,height:760) }
        #endif
    }
}
struct SourceList:View {
    @Environment(Library.self) private var library
    let file:()->Void
    let url:()->Void
    @State private var filter=0
    @State private var keyword=""
    var body:some View {
        let sources=library.state.sources
        let visible=sources.filter {
            (filter==0 || (filter==1 && $0.searchable) || (filter==2 && $0.limitation != nil)) &&
            (keyword.isEmpty || $0.name.localizedCaseInsensitiveContains(keyword))
        }
        VStack(alignment:.leading,spacing:0) {
            Color.clear.frame(height:12)
            HStack(spacing:14) {
                Button(action:file) { Label("导入文件",systemImage:"doc.badge.plus").frame(maxWidth:.infinity) }
                Button(action:url) { Label("导入链接",systemImage:"link").frame(maxWidth:.infinity) }
            }.buttonStyle(.bordered).controlSize(.large).padding(.horizontal,20).padding(.bottom,12)
            List {
                VStack(alignment:.leading,spacing:10) {
                    Text("默认仅搜索本地书架。请仅导入获准使用的书源，搜索词将发送到启用的站点。").font(.caption).foregroundStyle(.secondary)
                    Picker("状态",selection:$filter) {
                        Text("全部 \(sources.count)").tag(0)
                        Text("已启用 \(sources.filter(\.searchable).count)").tag(1)
                        Text("受限 \(sources.filter{$0.limitation != nil}.count)").tag(2)
                    }.pickerStyle(.segmented)
                    TextField("筛选书源名称",text:$keyword).textFieldStyle(.roundedBorder)
                }.padding(.vertical,8)
                ForEach(visible) { source in
                    Toggle(isOn:Binding(get:{source.searchable},set:{ value in
                        if let i=library.state.sources.firstIndex(where:{$0.id==source.id}) {
                            library.state.sources[i].enabled=value
                        }
                    })) {
                        VStack(alignment:.leading,spacing:5) {
                            Text(source.name).lineLimit(1)
                            Text(source.kind).font(.caption).foregroundStyle(.secondary)
                        }.padding(.vertical,7)
                    }.toggleStyle(.switch).disabled(source.limitation != nil)
                    .contextMenu {
                        Button("移除书源",role:.destructive) { library.state.sources.removeAll { $0.id == source.id } }
                    }
                }.onDelete { indices in
                    let removed=Set(indices.map{visible[$0].id})
                    library.state.sources.removeAll{removed.contains($0.id)}
                }
            }.listStyle(.plain).padding(.horizontal,6).contentMargins(.bottom,96,for:.scrollContent)
        }
    }
}
struct SearchCover:View {
    let entry:Entry
    let width:CGFloat
    var body:some View {
        AsyncImage(url:entry.cover) { phase in
            if let image=phase.image { image.resizable().scaledToFill() }
            else {
                Cover(book:Book(title:entry.title,author:entry.author,art:4)).frame(width:width)
            }
        }.frame(width:width,height:width*1.43).clipShape(RoundedRectangle(cornerRadius:5))
            .shadow(color:.black.opacity(0.12),radius:4,y:3)
    }
}
// Keep the artwork, typography and actions consistent across all three entry points.
private struct BookPage<Art:View,SourceAction:View,Content:View,Actions:View>:View {
    let title:String
    let author:String
    var busy=false
    @ViewBuilder let art:(CGFloat)->Art
    @ViewBuilder let source:()->SourceAction
    @ViewBuilder let content:()->Content
    @ViewBuilder let actions:()->Actions
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    private var night:Bool { scheme == .dark }
    private var base:Color { night ? Color(hex:0x121214):.white }
    var body:some View {
        GeometryReader { g in
            let width=min(184,max(120,min(g.size.width*0.415,g.size.height*0.218)))
            ZStack(alignment:.topTrailing) {
                base.ignoresSafeArea()
                VStack(spacing:0) {
                    ScrollView {
                        VStack(spacing:0) {
                            art(width)
                                .shadow(color:.black.opacity(night ? 0.46:0.23),radius:15,x:0,y:12)
                                .padding(.top,52).padding(.bottom,27)
                                .frame(maxWidth:.infinity)
                            Text(title).font(.custom("NotoSerifSC-Regular",size:27,relativeTo:.title))
                                .fontWeight(.semibold).multilineTextAlignment(.center).padding(.horizontal,24)
                                .accessibilityAddTraits(.isHeader)
                            if !author.isEmpty {
                                Text(author).font(.system(size:15)).tracking(1.2).foregroundStyle(Color(hex:night ? 0xC0C0C3:0x606063))
                                    .multilineTextAlignment(.center).padding(.horizontal,22).padding(.top,7)
                            }
                            source().padding(.top,16).padding(.horizontal,24)
                            VStack(alignment:.leading,spacing:17) { content() }
                                .frame(maxWidth:590,alignment:.leading).padding(.horizontal,25).padding(.vertical,26)
                        }.frame(maxWidth:.infinity)
                    }.scrollIndicators(.hidden)
                    HStack(spacing:13) { actions() }.glassGroup()
                        .padding(.horizontal,22).padding(.vertical,13)
                        .background(LinearGradient(colors:[base.opacity(0),base.opacity(0.96),base],startPoint:.top,endPoint:.bottom)
                            .padding(.top,-24).ignoresSafeArea(edges:.bottom).allowsHitTesting(false))
                }
                .frame(maxWidth:.infinity,maxHeight:.infinity)
                Button { dismiss() } label:{
                    Image(systemName:"xmark").font(.system(size:16,weight:.medium))
                        .frame(width:44,height:44).contentShape(Circle())
                }.buttonStyle(.plain)
                    .crystal(Circle(),press:true)
                    .padding(.top,12).padding(.trailing,17)
                    .accessibilityLabel("关闭详情").disabled(busy)
            }
        }.foregroundStyle(Color.primary)
        .tint(Color.primary)
        #if os(macOS)
        .frame(width:393,height:760)
        #endif
    }
}

private struct EditionLabel:View {
    let name:String
    let hint:String
    var body:some View {
        HStack(spacing:8) {
            Image(systemName:"square.stack.3d.up")
            Text(name).lineLimit(1)
            if !hint.isEmpty {
                Text("· "+hint).foregroundStyle(.secondary).fixedSize()
                Image(systemName:"chevron.down").font(.caption.bold())
            }
        }.font(.system(size:14,weight:.medium)).padding(.horizontal,16).frame(minHeight:44)
            .crystal(Capsule(),press:!hint.isEmpty).contentShape(Capsule())
    }
}

private struct BookAction:View {
    let title:String
    let icon:String
    var primary=false
    let action:()->Void
    private var label:some View {
        Label(title,systemImage:icon).font(.system(size:16,weight:.semibold))
            .frame(maxWidth:.infinity,minHeight:52).contentShape(Capsule())
    }
    var body:some View {
        Button(action:action) {
            label.foregroundStyle(Color.primary.opacity(primary ? 1:0.75))
                .modifier(OptionGlass(selected:primary))
        }.buttonStyle(.plain)
    }
}

private struct Synopsis:View {
    @Environment(\.colorScheme) private var scheme
    let text:String
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("内容简介").font(.system(size:17,weight:.semibold))
            Text(text).font(.system(size:16)).lineSpacing(7).foregroundStyle(Color(hex:scheme == .dark ? 0xC0C0C3:0x4C4C4F))
                .fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
        }
    }
}

struct HitRow:View {
    let hit:BookHit
    let count:Int
    @State private var extra:Entry?
    var body:some View {
        let entry=extra?.id == hit.entry.id && (extra?.cover != nil || hit.entry.cover==nil) ? (extra ?? hit.entry) : hit.entry
        HStack(alignment:.center,spacing:16) {
            SearchCover(entry:entry,width:84)
            VStack(alignment:.leading,spacing:6) {
                Text(entry.title).font(.system(size:19,weight:.semibold,design:.serif)).lineLimit(2)
                Text(entry.author.isEmpty ? "作者未提供":entry.author).font(.subheadline).lineLimit(1).foregroundStyle(.secondary)
                Text(entry.intro?.clean.isEmpty==false ? entry.intro!:"暂无简介").font(.system(size:13)).lineLimit(2).foregroundStyle(.secondary)
                Label(count>1 ? "\(count) 个来源 · 查看版本":hit.source.name,systemImage:"square.stack.3d.up").font(.caption.weight(.medium)).lineLimit(1).foregroundStyle(Color.accentInk)
            }
            Spacer(minLength:0)
        }.padding(16).frame(maxWidth:.infinity,alignment:.leading)
        .crystal(RoundedRectangle(cornerRadius:24),press:true).contentShape(Rectangle()).padding(.vertical,5)
        .task(id:hit.id) {
            extra=nil
            if hit.entry.cover == nil || hit.entry.intro?.clean.isEmpty != false || hit.entry.author.isEmpty {
                try? await Task.sleep(for:.milliseconds(380))
                if !Task.isCancelled,let item=try? await hit.source.enriched(hit.entry),!Task.isCancelled { extra=item }
            }
        }
    }
}
struct HitDetail:View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let group:SearchGroup
    let read:(Book)->Void
    @State private var selected=0
    @State private var extra:Entry?
    @State private var loading=false
    var hit:BookHit { group.editions[selected] }
    var entry:Entry { extra ?? hit.entry }
    var saved:Book? { library.state.books.first{$0.entry?.id==entry.id} }
    var body:some View {
        BookPage(title:entry.title,author:entry.author) { width in
            if let saved,saved.coverFile != nil { Cover(book:saved).frame(width:width) }
            else { SearchCover(entry:entry,width:width) }
        } source:{
            if group.editions.count>1 {
                Menu {
                    ForEach(group.editions.indices,id:\.self) { n in
                        let option=group.editions[n]
                        Button {
                            if n != selected { extra=nil;selected=n }
                        } label:{
                            if n==selected { Label(option.source.name,systemImage:"checkmark") }
                            else { Text(option.source.name+" · "+option.entry.author) }
                        }
                    }
                } label:{ EditionLabel(name:hit.source.name,hint:"\(group.editions.count) 个来源") }
                .menuIndicator(.hidden).buttonStyle(.plain)
            } else { EditionLabel(name:hit.source.name,hint:"") }
        } content:{
            Synopsis(text:entry.intro?.clean.isEmpty==false ? entry.intro! : (loading ? "正在补全简介…":"该书源暂未提供简介"))
            if hit.source.bookSourceUrl != nil && (hit.source.ruleToc?["chapterList"]?.clean.isEmpty != false || hit.source.ruleContent?["content"]?.clean.isEmpty != false) {
                Label("该源缺少目录或正文规则，加入后可换源阅读。",systemImage:"info.circle").font(.footnote).foregroundStyle(.secondary)
            }
        } actions:{
            BookAction(title:saved==nil ? "加入书架":"已在书架",icon:saved==nil ? "plus":"checkmark") {
                library.add(entry,hit.source)
            }.disabled(saved != nil)
            BookAction(title:saved==nil ? "阅读":"继续阅读",icon:"book",primary:true) {
                read(saved ?? library.readingCopy(entry,hit.source))
                dismiss()
            }
        }
        .task(id:hit.id) {
            let item=hit
            loading=true
            let result=try? await item.source.enriched(item.entry)
            if !Task.isCancelled { extra=result;loading=false }
        }

    }
}

enum SearchHistory {
    static func words(_ data:Data)->[String] {
        (try? JSONDecoder().decode([String].self,from:data)) ?? []
    }
    static func adding(_ query:String,to data:Data)->Data {
        let key=query.normalizedTitle
        guard !key.isEmpty else { return data }
        let updated=[query.clean]+words(data).filter{$0.normalizedTitle != key}.prefix(19)
        return (try? JSONEncoder().encode(updated)) ?? data
    }
}
struct FindBooks:View {
    @AppStorage("search.history.v1") private var history=Data()
    @FocusState private var focused:Bool
    @Environment(Library.self) private var library
    let toSources:()->Void
    @State private var input = ""
    @State private var query = ""
    @State private var run = 0
    @State private var loading = false
    @State private var grouped=[SearchGroup]()
    @State private var similar=[SearchGroup]()
    @State private var errors=SearchFailures()
    @State private var completed=0
    @State private var total=0
    @State private var selection:SearchGroup?
    @State private var pending:Book?
    @State private var stop=false
    @State private var local=[Book]()
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            Color.clear.frame(height:12)
            HStack {
                HStack {
                    Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                    TextField("书名或作者",text:$input).focused($focused).textFieldStyle(.plain).onSubmit(submit).submitLabel(.search)
                    if !input.isEmpty { Button { input = ""; submit() } label:{Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary)}.buttonStyle(.plain) }
                }.padding(12).crystal(Capsule())
                Button("搜索",action:submit).disabled(input.clean.isEmpty)
            }.padding(.horizontal,20).padding(.bottom,12)
            List {
                if query.isEmpty || focused || input.clean.isEmpty {
                    let words=SearchHistory.words(history)
                    if !words.isEmpty {
                        Section {
                            ForEach(words,id:\.self) { word in
                                Button { input=word;submit() } label:{
                                    Label(word,systemImage:"clock.arrow.circlepath").lineLimit(1)
                                        .frame(maxWidth:.infinity,minHeight:40,alignment:.leading).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                        } header:{
                            HStack {
                                Text("最近搜索")
                                Spacer()
                                Button("清空") { history=Data() }.buttonStyle(.plain)
                            }
                        }
                    }
                } else {
                    HStack {
                        if loading { ProgressView().controlSize(.small) }
                        Text("已查 \(completed)/\(total) 个源").font(.footnote).foregroundStyle(.secondary)
                        Spacer()
                        if loading { Button("停止") { stop=true;run+=1 } }
                    }
                    ForEach(local) { book in
                        Button {
                            library.open(book)
                        } label:{
                            HStack(spacing:14) {
                                Cover(book:book).frame(width:54)
                                VStack(alignment:.leading,spacing:5) {
                                    Text(book.title).font(.headline)
                                    Text(book.author).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("本地阅读").font(.caption).foregroundStyle(.secondary)
                            }.padding(.vertical,8).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                    ForEach(grouped) { group in
                        Button { selection=group } label:{ HitRow(hit:group.best,count:group.editions.count) }.buttonStyle(.plain)
                            .listRowSeparator(.hidden).listRowBackground(Color.clear).listRowInsets(EdgeInsets(top:4,leading:12,bottom:4,trailing:12))
                    }
                    if grouped.isEmpty && !similar.isEmpty {
                        DisclosureGroup("近似书名 · \(similar.count)") {
                            ForEach(similar.prefix(30)) { group in
                                Button { selection=group } label:{ HitRow(hit:group.best,count:group.editions.count) }.buttonStyle(.plain)
                            }
                        }
                    }
                    if !loading && local.isEmpty && grouped.isEmpty && similar.isEmpty {
                        Text(total==0 ? "还没有启用可搜索的书源" : (stop ? "已停止搜索":completed==errors.count ? "书源暂时无法访问或解析":"已响应的书源中没有匹配项")).foregroundStyle(.secondary)
                    }
                    if !errors.isEmpty {
                        DisclosureGroup(errors.summary) {
                            if !loading {
                                Button("重试所有书源") { Task { await SourceHealth.shared.reset();await RecentSearch.shared.reset();submit() } }
                            }
                            ForEach(errors.lines,id:\.self) { line in Text(line).font(.caption).foregroundStyle(.secondary) }
                        }.font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Button(action:toSources) { Label("管理书源",systemImage:"square.stack.3d.up") }.padding(.vertical,10)
            }.listStyle(.plain).padding(.horizontal,5).contentMargins(.bottom,18,for:.scrollContent).scrollDismissesKeyboard(.immediately)
        }.task(id:run) { await search() }
        .sheet(item:$selection,onDismiss:{
            if let book=pending { pending=nil;library.startReading(book) }
        }) { group in HitDetail(group:group) { pending=$0 } }
    }
    func submit() {
        focused=false
        query=input.clean
        history=SearchHistory.adding(query,to:history)
        grouped=[];similar=[];errors=SearchFailures();local=[];completed=0;stop=false;run+=1
    }
    func search() async {
        guard !stop,!query.isEmpty else { loading=false;return }
        loading=true
        let key=query.normalizedTitle
        guard !key.isEmpty else { query="";loading=false;return }
        let enabled=library.state.sources.filter(\.searchable)
        total=enabled.count
        let books=library.state.books
        let localBooks=books.filter { !$0.title.isEmpty && !key.isEmpty && ($0.title.normalizedTitle.contains(key) || $0.author.normalizedTitle==key) }
        let exact=localBooks.filter{$0.title.normalizedTitle==key}
        local=exact.isEmpty ? localBooks:exact
        var hits=[BookHit]()
        for await batch in BookSearch.stream(enabled,query) {
            guard !Task.isCancelled else { return }
            completed+=1
            errors.record(batch)
            guard !batch.hits.isEmpty else { continue }
            hits += batch.hits.filter { exact.isEmpty || $0.rank==100 }
            let matches=BookSearch.grouped(hits)
            if matches.first?.best.rank==100 {
                local=exact
                grouped=matches
                similar=[]
            } else {
                grouped=matches.filter{$0.best.rank==85}
                similar=matches.filter{$0.best.rank<85}
            }
        }
        if !Task.isCancelled {
            if grouped.isEmpty { grouped=similar;similar=[] }
            loading=false
        }
    }
}

struct ReadingStats:View {
    @Environment(\.colorScheme) private var scheme
    @Environment(Library.self) private var library
    @State private var week = 0
    @State private var selected:Date?
    @State private var all = false
    private var calendar:Calendar {
        var cal = Calendar.current
        cal.firstWeekday = 2
        return cal
    }
    private var days:[Date] {
        let start = calendar.dateInterval(of:.weekOfYear,for:Date())!.start
        return (0..<7).map { calendar.date(byAdding:.day,value:week*7+$0,to:start)! }
    }
    private var rows:[ReadingDay] { library.history.days }
    private func seconds(_ records:[ReadingDay])->Double { records.reduce(0){$0+$1.seconds} }
    private func duration(_ value:Double)->String {
        let n = Int(value)
        if n<60 { return "\(n)秒" }
        if n<3600 { return "\(n/60)分钟" }
        return "\(n/3600)小时\(n%3600/60)分"
    }
    private func dateText(_ date:Date)->String {
        "\(calendar.component(.month,from:date))/\(calendar.component(.day,from:date))"
    }
    private func shift(_ amount:Int) {
        withAnimation(.snappy) { week=min(0,week+amount); selected=nil; all=false }
    }
    var body:some View {
        let visibleDays=Set(days)
        let weekRows = rows.filter { visibleDays.contains(calendar.startOfDay(for:$0.day)) }
        let scope = all ? rows : weekRows.filter { selected==nil || calendar.startOfDay(for:$0.day) == selected }
        let grouped = Dictionary(grouping:scope,by:\.bookID).values.sorted { seconds($0)>seconds($1) }
        ScrollView {
            VStack(alignment:.leading,spacing:22) {
                Text("阅读统计").font(.system(size:30,weight:.bold))
                VStack(alignment:.leading,spacing:9) {
                    Text("今天已读").font(.subheadline).foregroundStyle(.secondary)
                    Text(duration(seconds(rows.filter { calendar.isDateInToday($0.day) })))
                        .font(.system(size:38,weight:.semibold,design:.rounded)).minimumScaleFactor(0.7).lineLimit(1)
                    HStack {
                        metric("累计时长",duration(seconds(rows)))
                        metric("阅读天数","\(Set(rows.map(\.day)).count) 天")
                        metric("读过的书","\(Set(rows.map(\.bookID)).count) 本")
                    }.padding(.top,10)
                }
                VStack(spacing:14) {
                    HStack {
                        Button { shift(-1) } label: { Image(systemName:"chevron.left").frame(width:32,height:38) }.accessibilityLabel("上一周")
                        Spacer()
                        Button { shift(-week) } label:{
                            Text("\(dateText(days[0])) – \(dateText(days[6]))   ·   \(duration(seconds(weekRows)))").font(.subheadline.weight(.medium))
                        }
                        Spacer()
                        Button { shift(1) } label: { Image(systemName:"chevron.right").frame(width:32,height:38) }.disabled(week==0).accessibilityLabel("下一周")
                    }
                    bars
                }.buttonStyle(.plain).padding(16).crystal(RoundedRectangle(cornerRadius:26))
                    .simultaneousGesture(DragGesture(minimumDistance:25).onEnded { g in
                        if abs(g.translation.width)>abs(g.translation.height) { shift(g.translation.width<0 ? 1:-1) }
                    })
                ReadingHeatmap(rows:rows,selected:selected) { day in
                    let start=calendar.dateInterval(of:.weekOfYear,for:Date())!.start
                    let monday=calendar.dateInterval(of:.weekOfYear,for:day)!.start
                    week=(calendar.dateComponents([.day],from:start,to:monday).day ?? 0)/7
                    all=false;selected=selected==day ? nil:day
                }
                HStack {
                    Text(all ? "全部阅读" : selected.map { dateText($0)+" 阅读" } ?? (week==0 ? "本周阅读":"当周阅读")).font(.title3.bold())
                    Spacer()
                    Button(all ? "按周查看":"查看全部") { all.toggle();selected=nil }.buttonStyle(.plain).foregroundStyle(Color.primary)
                }
                if grouped.isEmpty {
                    Text(rows.isEmpty ? "打开一本书，阅读时长会自动记录在这里。":"这段时间没有阅读记录。")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(grouped,id:\.first?.id) { group in
                    if let item = group.first {
                        Button {
                            if let book = library.state.books.first(where:{$0.id==item.bookID}) { library.open(book) }
                        } label:{
                            HStack(spacing:14) {
                                Cover(book:Book(title:item.title,author:item.author,art:item.art)).frame(width:46)
                                VStack(alignment:.leading,spacing:6) {
                                    Text(item.title).font(.headline).lineLimit(1)
                                    Text("阅读 \(group.count) 天").foregroundStyle(.secondary).font(.caption)
                                }
                                Spacer()
                                Text(duration(seconds(group))).font(.subheadline.monospacedDigit())
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
                Text("仅统计前台正文阅读。打开菜单或离开应用时暂停，3 分钟无操作后暂停，翻页继续计时。")
                    .font(.footnote).foregroundStyle(.secondary)
            }.padding(22).padding(.bottom,100)
        }.background((scheme == .dark ? Color(hex:0x121214):Color.white).ignoresSafeArea())
    }
    func metric(_ label:String,_ value:String)->some View {
        VStack(alignment:.leading,spacing:7) {
            Text(value).font(.system(size:17,weight:.semibold)).minimumScaleFactor(0.65).lineLimit(1)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    var bars:some View {
        let values = days.map { date in seconds(rows.filter { calendar.isDate($0.day,inSameDayAs:date) }) }
        let peak = max(1,values.max() ?? 0)
        return HStack(alignment:.bottom,spacing:5) {
            ForEach(0..<7,id:\.self) { n in
                let date = days[n]
                let active = selected == date
                Button { selected = active ? nil:date; all=false } label:{
                    VStack(spacing:8) {
                        Text(values[n]>0 ? duration(values[n]):" ").font(.system(size:10)).lineLimit(1).minimumScaleFactor(0.65)
                        Capsule().fill(values[n]>0 ? Color.primary.opacity(selected == nil || active ? 0.87:0.32):Color.secondary.opacity(0.16))
                            .frame(width:16,height:max(4,88*values[n]/peak))
                        Text(["一","二","三","四","五","六","日"][n]).font(.caption).foregroundStyle(active || calendar.isDateInToday(date) ? Color.primary:.secondary)
                    }.frame(maxWidth:.infinity).contentShape(Rectangle())
                }.accessibilityLabel("\(dateText(date))，阅读\(duration(values[n]))")
            }
        }.frame(height:138,alignment:.bottom)
    }
}

private struct SourceCovers:View {
    struct Preview:Identifiable {
        let id:URL
        let source:String
        let author:String
        let data:Data
        let image:CGImage
    }
    @Environment(\.dismiss) private var dismiss
    let book:Book
    let sources:[Source]
    let choose:(String)->Void
    @State private var covers=[Preview]()
    @State private var seen=Set<URL>()
    @State private var busy=true
    @State private var error=""
    @State private var round=0
    var body:some View {
        VStack(spacing:12) {
            HStack {
                Text("其他书源的封面").font(.title2.bold())
                Spacer()
                Button { dismiss() } label:{ Image(systemName:"xmark").frame(width:42,height:42) }
                    .crystal(Circle(),press:true).accessibilityLabel("关闭")
            }
            Text("《\(book.title)》").font(.headline).lineLimit(2)
            Text("轻点封面即可替换，正文书源和进度保持不变。").font(.footnote).foregroundStyle(.secondary)
            if !error.isEmpty { Text(error).font(.footnote).foregroundStyle(.secondary) }
            ScrollView {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:135,maximum:200),spacing:20)],spacing:22) {
                    ForEach(covers) { item in
                        Button {
                            do { choose(try Disk.saveCover(item.data));dismiss() }
                            catch let problem { error=problem.localizedDescription }
                        } label:{
                            VStack(spacing:5) {
                                Color.clear.aspectRatio(0.694,contentMode:.fit).overlay {
                                    Image(decorative:item.image,scale:1).resizable().scaledToFill()
                                }.clipShape(RoundedRectangle(cornerRadius:7))
                                 .shadow(color:.black.opacity(0.14),radius:6,y:4).padding(.bottom,5)
                                Text(item.source).font(.subheadline.weight(.medium)).lineLimit(1)
                                Text(item.author.isEmpty ? "作者未知":item.author).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }.buttonStyle(.plain)
                    }
                }.padding(.vertical,12)
                if busy { ProgressView("正在查找封面…").padding() }
                else if covers.isEmpty {
                    ContentUnavailableView(sources.isEmpty ? "没有可搜索的书源":"没有找到其他可用封面",systemImage:"photo.on.rectangle.angled",
                        description:Text(sources.isEmpty ? "请先导入并启用书源，或从相册中选取。":"可以稍后重试，或从相册中选取。"))
                    if !sources.isEmpty { Button("重新查找") { round+=1 }.buttonStyle(.bordered) }
                }
            }
        }.padding(.horizontal,20).padding(.top,22)
        .task(id:round) { await search() }
    }
    private func search() async {
        busy=true;seen=[];error=""
        if round>0 { await RecentSearch.shared.reset() }
        await withTaskGroup(of:Void.self) { group in
            var active=0
            for await batch in BookSearch.stream(sources,book.title) {
                if Task.isCancelled || covers.count>=30 { break }
                for hit in batch.hits where hit.rank==100 && hit.entry.id != book.entry?.id {
                    if active==5 { await group.next();active-=1 }
                    if Task.isCancelled || covers.count>=30 { break }
                    active+=1
                    group.addTask { @MainActor in await load(hit) }
                }
            }
        }
        if !Task.isCancelled { busy=false }
    }
    private func load(_ hit:BookHit) async {
        guard !Task.isCancelled else { return }
        var entry=hit.entry
        if entry.cover==nil { entry=(try? await hit.source.enriched(entry)) ?? entry }
        guard !Task.isCancelled,let url=entry.cover,url.scheme=="https",url != book.entry?.cover,
              seen.insert(url).inserted,let bytes=try? await Fetch.data(url,limit:8_000_000),
              !Task.isCancelled,let data=try? await Disk.coverJPEG(bytes),!Task.isCancelled,
              covers.count<30,!covers.contains(where:{$0.data==data}),
              let src=CGImageSourceCreateWithData(data as CFData,nil),
              let image=CGImageSourceCreateThumbnailAtIndex(src,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:540] as CFDictionary)
        else { return }
        covers.append(Preview(id:url,source:hit.source.name,author:entry.author,data:data,image:image))
    }
}

struct BookDetails:View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let original:Book
    @State private var picking = false
    @State private var finding = false
    @State private var query = ""
    @State private var notice = ""
    @State private var working = false
    @State private var changing = false
    @State private var candidates:[Option] = []
    @State private var proposed:Option?
    @State private var errors=SearchFailures()
    @State private var lookupTask:Task<Void,Never>?
    @State private var checked=0
    struct Option:Identifiable {
        var entry:Entry
        var source:Source
        var id:String { source.id+"|"+entry.id }
    }
    var saved:Book? { library.state.books.first(where:{$0.id==original.id}) }
    var book:Book { saved ?? (library.current?.id==original.id ? library.current : nil) ?? original }
    var offline:Offline { library.status[book.dataID] ?? Offline() }
    var downloading:Bool { library.jobs[book.dataID] != nil }
    var onRead:((Book)->Void)? = nil
    @State private var coverOptions=false
    @State private var showPhotos=false
    @State private var photo:PhotosPickerItem?
    @State private var otherCovers=false
    var body:some View {
        BookPage(title:book.title,author:book.author,busy:working) { width in
            if book.coverFile==nil,let entry=book.entry { SearchCover(entry:entry,width:width) }
            else { Cover(book:book).frame(width:width) }
        } source:{
            Button {
                changing=true
                query=book.title
                search()
            } label:{ EditionLabel(name:book.source?.name ?? "本地藏书",hint:"换源") }
                .buttonStyle(.plain).disabled(downloading || finding || working)
        } content:{
            if saved != nil {
                HStack {
                    Label(book.progress.map { "已读 \(Int($0*100))%" } ?? "未读",systemImage:"book")
                    Spacer()
                    Label("\(book.marks?.count ?? 0) 个书签",systemImage:"bookmark")
                }.font(.subheadline).foregroundStyle(.secondary)
                HonorDetails(awards:BookHonor.list(book,in:library.state.awards))
                if book.entry != nil { downloadView }
                else { Label("本地可读",systemImage:"checkmark.circle").font(.subheadline).foregroundStyle(.secondary) }
            }
            if let intro=book.entry?.intro,!intro.clean.isEmpty { Synopsis(text:intro) }
            if !notice.isEmpty && !changing { Text(notice).foregroundStyle(.secondary).font(.subheadline) }
        } actions:{
            if saved == nil {
                BookAction(title:"加入书架",icon:"plus") { library.keepCurrent() }.disabled(working)
            } else {
                BookAction(title:"更换封面",icon:"photo") { coverOptions=true }.disabled(working)
            }
            BookAction(title:library.current == nil ? (book.progress == nil ? "开始阅读":"继续阅读"):"返回阅读",icon:"book",primary:true) {
                if library.current==nil { onRead?(book) }
                dismiss()
            }.disabled(working)
        }
        .confirmationDialog("更换封面",isPresented:$coverOptions,titleVisibility:.visible) {
            Button("从相册选取") { showPhotos=true }
            Button("从其他书源选择") { otherCovers=true }
            Button("从文件中选取") { picking=true }
            if let url=book.entry?.cover { Button("使用当前书源封面") { setCover(url) } }
            if book.coverFile != nil { Button("恢复默认") { updateCover(nil) } }
        }
        .interactiveDismissDisabled(working)
        .task(id:book.dataID) {
            let target = book
            guard saved != nil,!downloading else { return }
            do {
                let chapters = try await Disk.load(target)
                let count = await Disk.offline(target,chapters)
                if !Task.isCancelled && library.jobs[target.dataID] == nil {
                    var result = count
                    result.failed = library.status[target.dataID]?.failed ?? []
                    library.status[target.dataID] = result
                }
            } catch { notice = error.localizedDescription }
        }
        .photosPicker(isPresented:$showPhotos,selection:$photo,matching:.images)
        .onChange(of:photo) { _,item in
            guard let item,!working else { return }
            working=true
            Task {
                defer { working=false;photo=nil }
                do {
                    guard let data=try await item.loadTransferable(type:Data.self) else { throw Issue("未能读取照片") }
                    updateCover(try Disk.saveCover(await Disk.coverJPEG(data)));notice="封面已更新"
                } catch { notice=error.localizedDescription }
            }
        }
        .sheet(isPresented:$otherCovers) {
            SourceCovers(book:book,sources:library.state.sources.filter(\.searchable)) { file in
                updateCover(file);notice="封面已更新"
            }
        }
        .fileImporter(isPresented:$picking,allowedContentTypes:[.image]) { result in
            do { setCover(try result.get()) } catch { notice=error.localizedDescription }
        }
        .sheet(isPresented:$changing,onDismiss:{ lookupTask?.cancel();lookupTask=nil;finding=false }) {
            VStack(spacing:14) {
                HStack {
                    Text("切换书源").font(.title2.bold())
                    Spacer()
                    Button("完成") { changing=false }.disabled(working)
                }
                Text("切换时会匹配原章节，从章首继续阅读。").font(.footnote).foregroundStyle(.secondary)
                if working { ProgressView("正在验证并保存") }
                if !notice.isEmpty { Text(notice).foregroundStyle(.secondary).font(.subheadline) }
                ScrollView { options }
            }.padding(22).interactiveDismissDisabled(working)
            .confirmationDialog("切换书源",isPresented:Binding(get:{proposed != nil},set:{ if !$0 {proposed=nil} }),titleVisibility:.visible,presenting:proposed) { option in
            Button("切换到「\(option.source.name)」") {
                working=true
                Task {
                    defer { working=false }
                    do {
                        notice = try await library.replace(book,with:option.entry,from:option.source)
                        changing=false
                        if library.current?.id==original.id { dismiss() }
                    } catch { notice="换源失败，保留原版本。"+error.localizedDescription }
                }
            }
        } message:{ option in
            Text("《\(option.entry.title)》 \(option.entry.author)\n请确认是同一本书。将从匹配章节的开头继续阅读。")
        }
            #if os(macOS)
            .frame(width:380,height:548)
            #endif
        }
    }
    var downloadView:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("离线阅读").font(.headline)
                Spacer()
                if offline.complete {
                    Label("已全部下载",systemImage:"checkmark.circle").font(.subheadline)
                } else if downloading {
                    Button("暂停") { library.jobs[book.dataID]?.cancel() }
                } else {
                    Button(offline.failed.isEmpty ? "下载全书":"重试未下载章节",systemImage:"arrow.down.circle") { library.download(book) }
                        .disabled(working || offline.total==0)
                }
            }
            if offline.total>0 {
                ProgressView(value:Double(offline.done),total:Double(offline.total))
                Text("已保存 \(offline.done) / \(offline.total) 章").font(.caption).foregroundStyle(.secondary)
            }
            if !offline.failed.isEmpty {
                Text("失败 \(offline.failed.count) 章").font(.caption)
                ForEach(Array(offline.failed.enumerated()),id:\.offset) { _,name in Text(name).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
    var options:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                TextField("搜索书名",text:$query).onSubmit { search() }
                Button("重新搜索") { search(refresh:true) }.disabled(working || query.clean.isEmpty)
            }
            if finding { HStack { ProgressView();Text("已查 \(checked) 条书源 · 找到 \(candidates.count) 个版本").font(.caption).foregroundStyle(.secondary) } }
            ForEach(candidates) { option in
                Button { proposed=option } label:{
                    VStack(alignment:.leading,spacing:5) {
                        Text(option.entry.title).font(.body).lineLimit(2)
                        Text(option.source.name+" · "+option.entry.author).font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(working || downloading)
                Divider()
            }
            if !errors.isEmpty { DisclosureGroup(errors.summary) {
                ForEach(errors.lines,id:\.self) { line in Text(line).font(.footnote).foregroundStyle(.secondary) }
            } }
        }
    }
    func updateCover(_ file:String?) {
        guard let i = library.state.books.firstIndex(where:{$0.id==original.id}) else { return }
        library.state.books[i].coverFile = file
        if library.current?.id==original.id { library.current?.coverFile=file }
    }
    func setCover(_ url:URL) {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do { updateCover(try await Disk.cover(url));notice="封面已更新" }
            catch { notice=error.localizedDescription }
        }
    }
    func search(refresh:Bool=false) {
        guard !working, !query.clean.isEmpty else { return }
        lookupTask?.cancel()
        checked=0
        let key = query.clean, current = book.entry?.id
        let sources = library.state.sources.filter(\.searchable)
        finding=true; candidates=[]; notice="";errors=SearchFailures()
        lookupTask=Task {
            defer { if !Task.isCancelled { finding=false } }
            if refresh { await SourceHealth.shared.reset();await RecentSearch.shared.reset() }
            var results=[BookHit]()
            for await batch in BookSearch.stream(sources,key) {
                guard !Task.isCancelled else { return }
                checked+=1
                errors.record(batch)
                guard !batch.hits.isEmpty else { continue }
                results += batch.hits.filter { $0.rank==100 }
                candidates=BookSearch.grouped(results).flatMap(\.editions).filter{$0.entry.id != current}.map { Option(entry:$0.entry,source:$0.source) }
            }
            guard !Task.isCancelled else { return }
            if candidates.isEmpty { notice="没有找到其他同名版本，请检查书源或修改搜索词。" }
        }
    }
}

private struct ReadingHeatmap:View {
    let rows:[ReadingDay]
    let selected:Date?
    let select:(Date)->Void
    @Environment(\.colorScheme) var scheme
    private let cal=Calendar.current
    private func shade(_ seconds:Double)->Color {
        let i=seconds<=0 ? 0:seconds<600 ? 1:seconds<1800 ? 2:seconds<3600 ? 3:4
        let levels=scheme == .dark ? [0x31343A,0x304866,0x436FA5,0x6399D9,0xA2C9FF]:[0xEDEFF3,0xCDDEF6,0x91B8ED,0x508BD8,0x215FAB]
        return Color(hex:levels[i])
    }
    private func date(_ offset:Int)->Date {
        cal.date(byAdding:.day,value:offset,to:cal.startOfDay(for:Date()))!
    }
    private func label(_ day:Date,_ seconds:Double)->String {
        let m=cal.component(.month,from:day),d=cal.component(.day,from:day)
        let value=seconds>0 && seconds<60 ? "不足 1 分钟":"\(Int(seconds/60)) 分钟"
        return "\(m)月\(d)日 · "+value
    }
    var body:some View {
        let today=date(0),start=date(-364)
        let offset=(cal.component(.weekday,from:today)+5)%7
        let totals=rows.reduce(into:[Date:Double]()) { $0[cal.startOfDay(for:$1.day),default:0]+=$1.seconds }
        let count=totals.filter { $0.key>=start && $0.key<=today && $0.value>0 }.count
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("阅读热力图").font(.headline)
                Spacer()
                Text("近一年 · \(count) 天").font(.caption).foregroundStyle(.secondary)
            }
            HStack(alignment:.bottom,spacing:7) {
                VStack(spacing:0) {
                    ForEach(0..<7,id:\.self) { n in
                        Text(n.isMultiple(of:2) ? ["一","","三","","五","","日"][n]:"").frame(height:18)
                    }
                }.font(.caption2).foregroundStyle(.secondary)
                ScrollView(.horizontal,showsIndicators:false) {
                    LazyHStack(alignment:.bottom,spacing:0) {
                        ForEach(0...52,id:\.self) { w in
                            let monday=(w-52)*7-offset
                            let first=date(monday)
                            VStack(spacing:0) {
                                Text(cal.component(.day,from:first)<=7 ? "\(cal.component(.month,from:first))月":"")
                                    .font(.system(size:10)).foregroundStyle(.secondary)
                                    .fixedSize().frame(width:18,height:22)
                                ForEach(0..<7,id:\.self) { n in
                                    let day=date(monday+n)
                                    let value=totals[day] ?? 0
                                    if day<start || day>today { Color.clear.frame(width:18,height:18) }
                                    else {
                                        Button { select(day) } label:{
                                            RoundedRectangle(cornerRadius:3).fill(shade(value)).frame(width:14,height:14)
                                                .overlay { if day==selected { RoundedRectangle(cornerRadius:3).stroke(Color.primary,lineWidth:1.5) } }
                                                .frame(width:18,height:18).contentShape(Rectangle())
                                        }.accessibilityLabel(label(day,value))
                                    }
                                }
                            }
                        }
                    }
                }.frame(height:148).defaultScrollAnchor(.trailing)
            }
            HStack(spacing:4) {
                if let selected { Text(label(selected,totals[selected] ?? 0)).lineLimit(1).minimumScaleFactor(0.75) }
                else { Text("左右滑动查看").foregroundStyle(.secondary) }
                Spacer()
                Text("少")
                ForEach([0,1,600,1800,3600],id:\.self) { value in
                    RoundedRectangle(cornerRadius:2).fill(shade(Double(value))).frame(width:11,height:11)
                }
                Text("多")
            }.font(.caption2)
        }.buttonStyle(.plain).padding(16).crystal(RoundedRectangle(cornerRadius:24))
    }
}
