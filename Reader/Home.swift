import SwiftUI
import UniformTypeIdentifiers

enum SectionTab:Int,CaseIterable {
    case shelf,find,stats,sources
    var title:String { ["书架","找书","统计","书源"][rawValue] }
    var symbol:String { ["books.vertical","magnifyingglass","chart.bar","square.stack.3d.up"][rawValue] }
}
extension View {
    @ViewBuilder func crystal<S:Shape>(_ shape:S, press:Bool = false) -> some View {
        if #available(iOS 26, macOS 26, *) {
            self.glassEffect(.regular.interactive(press),in:shape)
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
                    VStack(spacing:3) {
                        Image(systemName:item.symbol).symbolVariant(tab==item ? .fill:.none)
                            .font(.system(size:20,weight:.regular)).frame(height:23)
                        Text(item.title).font(.system(size:11,weight:.medium))
                    }
                    .foregroundStyle(tab==item ? Color.accentInk:Color.primary.opacity(0.78))
                    .frame(maxWidth:.infinity).frame(height:52).contentShape(Capsule())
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
        .padding(5).frame(maxWidth:336).crystal(Capsule(),press:true)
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
    @State private var tab = SectionTab.shelf
    @State private var picking = false
    @State private var wantsSource = false
    @State private var link = ""
    @State private var askLink = false
    var body:some View {
        @Bindable var library = library
        ZStack(alignment:.bottom) {
            Group {
                switch tab {
                case .shelf:
                    Shelf(find:{ withAnimation(.snappy) { tab = .find } },add:{wantsSource = false; picking = true})
                case .find: FindBooks(toSources:{tab = .sources})
                case .stats: ReadingStats()
                case .sources:
                    SourceList(file:{wantsSource = true;picking = true},url:{askLink = true})
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
             .transition(.opacity)
            FloatingDock(tab:$tab)
        }
        .tint(.accentInk)
        .overlay { if library.busy { ZStack { Color.black.opacity(0.08).ignoresSafeArea(); ProgressView("正在载入").padding(24).background(.regularMaterial,in:RoundedRectangle(cornerRadius:18)) } } }
        .sheet(item:$library.details) { book in BookDetails(original:book) }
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
        .fullScreenCover(item:$library.current) { book in Reader(book:book) }
        #else
        .sheet(item:$library.current) { book in Reader(book:book).frame(width:393,height:760) }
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
            Text("书源").font(.system(size:30,weight:.bold)).padding(22)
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
                ZStack {
                    LinearGradient(colors:[Color(hex:0x334554),Color(hex:0x627989)],startPoint:.topLeading,endPoint:.bottomTrailing)
                    Text(entry.title).font(.custom("NotoSerifSC-Regular",size:width*0.19)).foregroundStyle(.white).lineLimit(4).multilineTextAlignment(.center).padding(7)
                }
            }
        }.frame(width:width,height:width*1.43).clipShape(RoundedRectangle(cornerRadius:5))
            .shadow(color:.black.opacity(0.12),radius:4,y:3)
    }
}
struct HitRow:View {
    let hit:BookHit
    let count:Int
    @State private var extra:Entry?
    var body:some View {
        let entry=extra?.id == hit.entry.id && (extra?.cover != nil || hit.entry.cover==nil) ? (extra ?? hit.entry) : hit.entry
        HStack(alignment:.top,spacing:15) {
            SearchCover(entry:entry,width:76)
            VStack(alignment:.leading,spacing:6) {
                Text(entry.title).font(.system(size:17,weight:.semibold)).lineLimit(2)
                Text(entry.author.isEmpty ? "作者未提供":entry.author).font(.subheadline).lineLimit(1).foregroundStyle(.secondary)
                Text(entry.intro?.clean.isEmpty==false ? entry.intro!:"暂无简介").font(.system(size:13)).lineLimit(2).foregroundStyle(.secondary)
                Text(count>1 ? "\(count) 个来源 · 查看版本":hit.source.name).font(.caption).lineLimit(1).foregroundStyle(Color.accentInk)
            }
            Spacer(minLength:0)
        }.contentShape(Rectangle()).padding(.vertical,11)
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
        VStack(spacing:0) {
            HStack {
                Text("书籍详情").font(.headline)
                Spacer()
                Button("完成") { dismiss() }
            }.padding(20)
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    HStack(alignment:.top,spacing:18) {
                        SearchCover(entry:entry,width:105)
                        VStack(alignment:.leading,spacing:11) {
                            Text(entry.title).font(.title2.bold())
                            Text(entry.author.isEmpty ? "作者未提供":entry.author).foregroundStyle(.secondary)
                            Text(hit.source.name).font(.caption).foregroundStyle(Color.accentInk)
                            if loading { ProgressView().controlSize(.small) }
                        }
                    }
                    Divider()
                    Text("内容简介").font(.headline)
                    Text(entry.intro?.clean.isEmpty==false ? entry.intro! : (loading ? "正在补全简介…":"该书源暂未提供简介")).font(.body).lineSpacing(6).foregroundStyle(.secondary).textSelection(.enabled)
                    if hit.source.bookSourceUrl != nil && (hit.source.ruleToc?["chapterList"]?.clean.isEmpty != false || hit.source.ruleContent?["content"]?.clean.isEmpty != false) {
                        Label("该源缺少目录或正文规则，加入后可换源阅读。",systemImage:"info.circle").font(.footnote).foregroundStyle(.secondary)
                    }
                    if group.editions.count>1 {
                        Divider()
                        Text("选择来源 · \(group.editions.count)").font(.headline)
                        ForEach(group.editions.indices,id:\.self) { n in
                            let option=group.editions[n]
                            Button {
                                extra=nil
                                selected=n
                            } label:{
                                HStack {
                                    VStack(alignment:.leading,spacing:4) {
                                        Text(option.source.name).lineLimit(1)
                                        Text(option.entry.author).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if n==selected { Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.accentInk) }
                                }.padding(.vertical,6).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(21)
            }
            HStack(spacing:14) {
                Button { library.add(entry,hit.source) } label:{
                    Text(saved==nil ? "加入书架":"已在书架").frame(maxWidth:.infinity,minHeight:35)
                }.buttonStyle(.bordered).disabled(saved != nil)
                Button {
                    let book=saved ?? library.add(entry,hit.source)
                    read(book)
                    dismiss()
                } label:{ Text(saved==nil ? "加入并阅读":"开始阅读").frame(maxWidth:.infinity,minHeight:35) }.buttonStyle(.borderedProminent)
            }.padding(18)
        }.tint(.accentInk)
        .task(id:hit.id) {
            let item=hit
            loading=true
            let result=try? await item.source.enriched(item.entry)
            if !Task.isCancelled { extra=result;loading=false }
        }
        #if os(macOS)
        .frame(width:385,height:585)
        #endif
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
    @State private var errors=[String]()
    @State private var completed=0
    @State private var total=0
    @State private var selection:SearchGroup?
    @State private var pending:Book?
    @State private var stop=false
    @State private var local=[Book]()
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            Text("找书").font(.system(size:30,weight:.bold)).padding(22)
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
                    } else {
                    Section("从这里开始") {
                        ForEach(["浮生六记","野草","傲慢与偏见"],id:\.self) { item in
                            Button { input=item;submit() } label:{ Label(item,systemImage:"magnifyingglass") }.buttonStyle(.plain).padding(.vertical,7)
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
                            if !library.state.books.contains(where:{$0.id==book.id}) { library.state.books.append(book) }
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
                        DisclosureGroup("未能检索 · \(errors.count)") {
                            if !loading {
                                Button("重试所有书源") { Task { await SourceHealth.shared.reset();submit() } }
                            }
                            ForEach(errors.indices,id:\.self) { n in Text(errors[n]).font(.caption).foregroundStyle(.secondary) }
                        }.font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Button(action:toSources) { Label("管理书源",systemImage:"square.stack.3d.up") }.padding(.vertical,10)
            }.listStyle(.plain).padding(.horizontal,5).contentMargins(.bottom,96,for:.scrollContent).scrollDismissesKeyboard(.immediately)
        }.task(id:run) { await search() }
        .sheet(item:$selection,onDismiss:{
            if let book=pending { pending=nil;library.open(book) }
        }) { group in HitDetail(group:group) { pending=$0 } }
    }
    func submit() {
        focused=false
        query=input.clean
        history=SearchHistory.adding(query,to:history)
        grouped=[];similar=[];errors=[];local=[];completed=0;stop=false;run+=1
    }
    func search() async {
        guard !stop,!query.isEmpty else { loading=false;return }
        loading=true
        let key=query.normalizedTitle
        guard !key.isEmpty else { query="";loading=false;return }
        let enabled=library.state.sources.filter(\.searchable)
        total=enabled.count
        let books=library.state.books + Book.originals.filter { original in !library.state.books.contains { $0.id == original.id } }
        let localBooks=books.filter { !$0.title.isEmpty && !key.isEmpty && ($0.title.normalizedTitle.contains(key) || $0.author.normalizedTitle==key) }
        let exact=localBooks.filter{$0.title.normalizedTitle==key}
        local=exact.isEmpty ? localBooks:exact
        var hits=[BookHit]()
        for await batch in BookSearch.stream(enabled,query) {
            guard !Task.isCancelled else { return }
            completed+=1
            if let error=batch.failure { errors.append(batch.source.name+" · "+error) }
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
        let weekRows = rows.filter { days.contains($0.day) }
        let scope = all ? rows : weekRows.filter { selected==nil || $0.day == selected }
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
                HStack {
                    Text(all ? "全部阅读" : selected.map { dateText($0)+" 阅读" } ?? (week==0 ? "本周阅读":"当周阅读")).font(.title3.bold())
                    Spacer()
                    Button(all ? "按周查看":"查看全部") { all.toggle();selected=nil }.buttonStyle(.plain).foregroundStyle(Color.accentInk)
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
        }.background(LinearGradient(colors:[Color.accentInk.opacity(0.15),.clear],startPoint:.topLeading,endPoint:.bottom))
    }
    func metric(_ label:String,_ value:String)->some View {
        VStack(alignment:.leading,spacing:7) {
            Text(value).font(.system(size:17,weight:.semibold)).minimumScaleFactor(0.65).lineLimit(1)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    var bars:some View {
        let values = days.map { date in seconds(rows.filter { $0.day==date }) }
        let peak = max(1,values.max() ?? 0)
        return HStack(alignment:.bottom,spacing:5) {
            ForEach(0..<7,id:\.self) { n in
                let date = days[n]
                let active = selected == date
                Button { selected = active ? nil:date; all=false } label:{
                    VStack(spacing:8) {
                        Text(values[n]>0 ? duration(values[n]):" ").font(.system(size:10)).lineLimit(1).minimumScaleFactor(0.65)
                        Capsule().fill(values[n]>0 ? Color.accentInk.opacity(selected == nil || active ? 0.87:0.32):Color.secondary.opacity(0.16))
                            .frame(width:16,height:max(4,88*values[n]/peak))
                        Text(["一","二","三","四","五","六","日"][n]).font(.caption).foregroundStyle(active || calendar.isDateInToday(date) ? Color.accentInk:.secondary)
                    }.frame(maxWidth:.infinity).contentShape(Rectangle())
                }.accessibilityLabel("\(dateText(date))，阅读\(duration(values[n]))")
            }
        }.frame(height:138,alignment:.bottom)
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
    @State private var errors:[String] = []
    struct Option:Identifiable {
        var entry:Entry
        var source:Source
        var id:String { source.id+"|"+entry.id }
    }
    var book:Book { library.state.books.first(where:{$0.id==original.id}) ?? original }
    var offline:Offline { library.status[book.dataID] ?? Offline() }
    var downloading:Bool { library.jobs[book.dataID] != nil }
    var body:some View {
        VStack(spacing:0) {
            HStack {
                Text("书籍详情").font(.title2.bold())
                Spacer()
                Button("完成") { dismiss() }.disabled(working)
            }.padding(20)
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    HStack(spacing:20) {
                        Cover(book:book).frame(width:91)
                        VStack(alignment:.leading,spacing:8) {
                            Text(book.title).font(.title3.bold()).lineLimit(3)
                            Text(book.author).foregroundStyle(.secondary)
                            Text(book.source?.name ?? (book.entry == nil ? "本地藏书":"已导入")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    HStack {
                        Button("自选封面",systemImage:"photo") { picking = true }
                        if let url = book.entry?.cover {
                            Button("书源封面") { setCover(url) }
                        }
                        if book.coverFile != nil {
                            Button("恢复默认") { updateCover(nil) }
                        }
                    }.font(.subheadline).buttonStyle(.bordered)
                    Divider()
                    downloadView
                    Divider()
                    HStack {
                        Text("切换书源").font(.headline)
                        Spacer()
                        Button("搜索其他版本",systemImage:"arrow.triangle.2.circlepath") {
                            changing=true
                            query=book.title
                            search()
                        }.disabled(downloading || finding || working)
                    }
                    if changing { options }
                    if working { ProgressView("正在验证并保存") }
                    if !notice.isEmpty { Text(notice).foregroundStyle(.secondary).font(.subheadline) }
                    if !changing {
                        Text("换源会尝试匹配原章节，页内位置会回到章首。自选封面和阅读统计会保留。").font(.footnote).foregroundStyle(.secondary)
                    }
                }.padding(22)
            }
        }.tint(Color.accentInk)
        .interactiveDismissDisabled(working)
        .task(id:book.dataID) {
            let target = book
            guard !downloading else { return }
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
        .fileImporter(isPresented:$picking,allowedContentTypes:[.image]) { result in
            do { setCover(try result.get()) } catch { notice=error.localizedDescription }
        }
        .confirmationDialog("切换书源",isPresented:Binding(get:{proposed != nil},set:{ if !$0 {proposed=nil} }),titleVisibility:.visible,presenting:proposed) { option in
            Button("切换到「\(option.source.name)」") {
                working=true
                Task {
                    defer { working=false }
                    do {
                        notice = try await library.replace(book,with:option.entry,from:option.source)
                        changing=false
                    } catch { notice="换源失败，保留原版本。"+error.localizedDescription }
                }
            }
        } message:{ option in
            Text("《\(option.entry.title)》 \(option.entry.author)\n请确认是同一本书。将从匹配章节的开头继续阅读。")
        }
        #if os(macOS)
        .frame(width:385,height:590)
        #endif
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
                Button("搜索") { search() }.disabled(finding || query.clean.isEmpty)
            }
            if finding { ProgressView() }
            ForEach(candidates) { option in
                Button { proposed=option } label:{
                    VStack(alignment:.leading,spacing:5) {
                        Text(option.entry.title).font(.body).lineLimit(2)
                        Text(option.source.name+" · "+option.entry.author).font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(working || downloading)
                Divider()
            }
            if !errors.isEmpty { DisclosureGroup("未能检索 · \(errors.count)") {
                ForEach(errors.indices,id:\.self) { i in Text(errors[i]).font(.footnote).foregroundStyle(.secondary) }
            } }
        }
    }
    func updateCover(_ file:String?) {
        guard let i = library.state.books.firstIndex(where:{$0.id==original.id}) else { return }
        library.state.books[i].coverFile = file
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
    func search() {
        guard !finding, !query.clean.isEmpty else { return }
        let key = query.clean, current = book.entry?.id
        let sources = library.state.sources.filter(\.searchable)
        finding=true; candidates=[]; notice="";errors=[]
        Task {
            defer { finding=false }
            var results=[BookHit]()
            for await batch in BookSearch.stream(sources,key) {
                if let error=batch.failure { errors.append(batch.source.name+" · "+error) }
                guard !batch.hits.isEmpty else { continue }
                results += batch.hits
                candidates=BookSearch.grouped(results).flatMap(\.editions).filter{$0.entry.id != current}.map { Option(entry:$0.entry,source:$0.source) }
            }
            if candidates.isEmpty { notice="没有找到其他可用版本，请检查书源或修改搜索词。" }
        }
    }
}
