import SwiftUI
#if os(iOS)
import UIKit
#endif

struct Reader:View {
    @Environment(Library.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let book: Book
    @State private var chapters:[Chapter] = []
    @State private var marks:[PageMark]
    @State private var index:Int
    @State private var anchor:Int
    @State private var bodyText = ""
    @State private var pages:Typesetter?
    @State private var page = 0
    @State private var version = 0
    @Namespace private var glass
    @State private var lift:CGFloat = 0
    @State private var retry = 0
    @State private var error:String?
    @State private var controls = false
    @State private var panel:Panel?
    @State private var drag:CGFloat = 0
    @State private var style:Typography
    @State private var wallpaper = PageWallpaper()
    @State private var previousPaper = Paper.white
    @State private var hint = ""
    @AppStorage("readHint") private var hasRead = false
    private enum Panel:String,Identifiable {
        case toc, settings
        var id:String { rawValue }
    }
    init(book:Book,showingMenu:Bool=false) {
        _controls = State(initialValue:showingMenu)
        _marks=State(initialValue:book.marks ?? [])
        self.book = book
        _index = State(initialValue:book.chapter)
        _anchor = State(initialValue:book.offset)
        _style = State(initialValue:Typography.load())
    }
    private var title:String { chapters.indices.contains(index) ? chapters[index].title : book.title }
    var body:some View {
        ZStack {
            ReadingBackground(paper:style.paper,wallpaper:wallpaper).ignoresSafeArea()
                .task { await wallpaper.restore() }
            paperView
            // Never mount the full-page gesture surface behind interactive controls.
            if pages != nil && !controls && panel == nil && error == nil {
                touchView.transition(.identity)
            }
            if !hasRead && !controls && pages != nil {
                note("左右滑动翻页，上滑打开菜单")
                    .task { try? await Task.sleep(for:.seconds(3)); if !Task.isCancelled { hasRead = true } }
            }
            if !hint.isEmpty {
                note(hint).id(hint).task { try? await Task.sleep(for:.seconds(1.3)); if !Task.isCancelled { hint = "" } }
            }
            menuLayer.zIndex(2)
        }.foregroundStyle(style.paper.ink).buttonStyle(.plain).tint(.accentInk)
        .modifier(ReadingMeter(book:book,visible:pages != nil && !controls && panel == nil && error == nil,event:index*100000+page))
        .preferredColorScheme(style.paper == .night ? .dark:.light)
        .task(id:"\(index)-\(retry)") { await load() }
        .onChange(of:style) { _,value in value.save() }
        .accessibilityAction(named:"菜单") { toggle() }
        .accessibilityAction(named:"下一页") { turn(1) }
        .accessibilityAction(named:"上一页") { turn(-1) }
        #if os(macOS)
        .background {
            HStack {
                Button("上一页") { turn(-1) }.keyboardShortcut(.leftArrow,modifiers:[])
                Button("下一页") { turn(1) }.keyboardShortcut(.rightArrow,modifiers:[])
                Button("返回") { exitReader() }.keyboardShortcut(.cancelAction)
            }.opacity(0)
        }
        #endif
        .sheet(item:$panel) { panel in
            switch panel {
            case .settings:
                ScrollView { ReadingOptions(wallpaper:wallpaper,style:$style) }
                    .presentationDetents([.height(458),.large]).presentationDragIndicator(.visible)
                    #if os(macOS)
                    .frame(width:375,height:540)
                    #endif
            case .toc:
                ReaderContents(book:book,chapters:chapters,current:index,marks:marks,close:{ self.panel=nil },choose:{ n,offset in
                    jump(n,offset:offset)
                    self.panel=nil
                    controls=false
                },remove:removeMark)
            }
        }
    }
    private var paperView:some View {
            VStack(spacing:0) {
                HStack {
                    Text(book.title).lineLimit(1)
                    Spacer()
                    if page>0 { Text(title).lineLimit(1).truncationMode(.middle) }
                }.font(.system(size:12)).foregroundStyle(style.paper.ink.opacity(0.48)).frame(height:44)
                GeometryReader { proxy in
                    let key = PageLayout(size:proxy.size,style:style,index:index,version:version)
                    ZStack {
                        if let error {
                            VStack(spacing:14) {
                                Text(error).multilineTextAlignment(.center)
                                Button("重试") { retry += 1 }
                                Button("返回书架") { exitReader() }
                            }
                        } else if let pages, pages.ranges.indices.contains(page) {
                            let stride:CGFloat = proxy.size.width + CGFloat(style.margin)*2
                            ForEach(max(0,page-1)..<min(page+2,pages.ranges.count),id:\.self) { number in
                                PrintedPage(layout:pages,page:number)
                                    .frame(width:proxy.size.width,height:proxy.size.height)
                                    .offset(x:CGFloat(number-page)*stride+drag)
                                    .accessibilityHidden(number != page)
                            }
                        } else { ProgressView() }
                    }.frame(width:proxy.size.width,height:proxy.size.height).clipped()
                    .onChange(of:key,initial:true) { _,_ in reflow(proxy.size) }
                }
                HStack {
                    Text(Date(),style:.time)
                    #if os(iOS)
                    ReaderBattery()
                    #endif
                    Spacer()
                    if let pages { Text("\(page+1) / \(pages.ranges.count) 页") }
                }.font(.system(size:11).monospacedDigit()).foregroundStyle(style.paper.ink.opacity(0.48)).frame(height:37)
            }.padding(.horizontal,style.margin).frame(maxWidth:720)
    }
    @ViewBuilder private var touchView:some View {
            if error == nil {
                GeometryReader { g in
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture { p in
                            hasRead = true
                            if (0.30...0.70).contains(p.x/max(1,g.size.width)) { toggle() }
                            else { turn(p.x > g.size.width/2 ? 1:-1) }
                        }
                        .gesture(DragGesture(minimumDistance:16).onChanged { v in
                            let d = v.translation
                            if abs(d.width)>abs(d.height) {
                                let blocked = (page==0 && d.width>0) || (page+1 == pages?.ranges.count && d.width<0)
                                drag = reduceMotion ? 0 : d.width * (blocked ? 0.17:1)
                            } else if abs(d.height)>abs(d.width) { lift = min(1,max(0,-d.height/110)) }
                        }.onEnded { v in
                            let d = v.predictedEndTranslation
                            hasRead = true
                            if abs(d.height)>abs(d.width) {
                                if d.height < -65 {
                                    withAnimation(.snappy) { controls = true }
                                } else if d.height > 90 {
                                    if v.startLocation.y < g.size.height*0.32 { exitReader() }
                                }
                            } else if abs(d.width)>65 { turn(d.width<0 ? 1:-1) }
                            withAnimation(.snappy(duration:0.25)) { drag = 0; lift = 0 }
                        })
                        .accessibilityHidden(true)
                }
            }
    }
    @ViewBuilder private var menuLayer:some View {
            if controls || pages == nil || lift>0 {
                VStack(spacing:0) {
                    HStack {
                        Button(action:exitReader) {
                            Image(systemName:"chevron.left").foregroundStyle(style.paper.ink).frame(width:48,height:48).crystal(Circle())
                                .frame(width:54,height:54).contentShape(Rectangle())
                        }.accessibilityLabel("返回书架").accessibilityIdentifier("reader.exit")
                        Spacer()
                        Text(book.title).font(.system(size:15,weight:.medium)).lineLimit(1)
                            .padding(.horizontal,20).frame(height:44).crystal(Capsule())
                        Spacer()
                        bookmarkButton
                    }.font(.system(size:19)).padding(.horizontal,18).padding(.top,6).glassGroup()
                    // Only the space strictly between the bars may dismiss the menu.
                    if controls && pages != nil && error == nil {
                        Color.clear.contentShape(Rectangle())
                            .onTapGesture { toggle() }
                            .gesture(DragGesture(minimumDistance:24).onEnded { value in
                                let delta=value.translation
                                guard abs(delta.height)>abs(delta.width) else { return }
                                if delta.height < -45 { controls=false;panel = .settings }
                                else if delta.height > 45 { toggle() }
                            }).accessibilityHidden(true)
                    } else { Spacer() }
                    if !chapters.isEmpty { toolbar }
                }.opacity(controls || pages == nil ? 1:Double(lift))
                    .offset(y:controls || pages == nil ? 0:60*(1-lift))
                    .allowsHitTesting(panel == nil && (controls || pages == nil))
                    .transition(.opacity)
            }
    }
    func note(_ text:String)->some View {
        VStack { Spacer(); Text(text).font(.system(size:13)).foregroundStyle(.white).padding(12).background(.black.opacity(0.76),in:Capsule()).padding(.bottom,55) }.allowsHitTesting(false)
    }
    private var toolbar:some View {
        VStack(spacing:12) {
            VStack(spacing:8) {
            Text(title).lineLimit(1).font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing:14) {
                Button("上一章") { jump(index-1) }.disabled(index==0)
                Slider(value:Binding(get:{ Double(page) },set:{ setPage(Int($0)) }),in:0...Double(max(1,(pages?.ranges.count ?? 1)-1)),step:1)
                    .disabled((pages?.ranges.count ?? 1)<2).accessibilityLabel("本章页码")
                Button("下一章") { jump(index+1) }.disabled(index+1>=chapters.count)
            }.font(.system(size:14))
            }.padding(.horizontal,18).padding(.vertical,14).crystal(RoundedRectangle(cornerRadius:26)).lens("position",in:glass)
            HStack(spacing:0) {
                tool("目录","list.bullet") { panel = .toc }.accessibilityIdentifier("reader.toc")
                tool("排版","textformat.size") { controls = false; panel = .settings }
                tool(style.paper == .night ? "日间":"夜间",style.paper == .night ? "sun.max":"moon") { night() }
            }.crystal(Capsule()).lens("actions",in:glass)
        }.glassGroup().padding(.horizontal,18).padding(.bottom,10)
        .simultaneousGesture(DragGesture(minimumDistance:25).onEnded { g in
            if abs(g.translation.height)>abs(g.translation.width) {
                if g.translation.height < -44 { controls=false;panel = .settings }
                if g.translation.height > 44 { controls=false }
            }
        })
    }
    func tool(_ title:String,_ symbol:String,_ action:@escaping ()->Void)->some View {
        Button(action:action) {
            VStack(spacing:6) { Image(systemName:symbol).font(.system(size:21)).frame(height:25);Text(title).font(.caption) }
                .frame(maxWidth:.infinity,minHeight:68).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private var pageMark:PageMark? {
        guard let pages,pages.ranges.indices.contains(page) else { return nil }
        return marks.first { mark in
            mark.position(in:chapters,book:book)==index && pages.page(for:mark.offset)==page
        }
    }
    private var bookmarkButton:some View {
        let saved=pageMark != nil
        return Button(action:toggleMark) {
            ZStack {
                if saved {
                    Image(systemName:"bookmark.fill").foregroundStyle(ribbonColor)
                        .transition(reduceMotion ? .opacity:.offset(y:-20).combined(with:.opacity).combined(with:.scale(scale:0.72)))
                } else {
                    Image(systemName:"bookmark").transition(.opacity)
                }
            }.foregroundStyle(style.paper.ink).frame(width:48,height:48).crystal(Circle())
                .frame(width:54,height:54).contentShape(Rectangle())
        }.accessibilityLabel(saved ? "移除此页书签":"添加书签")
            .accessibilityIdentifier("reader.bookmark").disabled(pages==nil)
            .sensoryFeedback(.selection,trigger:saved)
    }
    private func persistMarks() {
        if let i=library.state.books.firstIndex(where:{$0.id==book.id}) {
            library.state.books[i].marks=marks
        }
    }
    private func removeMark(_ mark:PageMark) {
        withAnimation(.easeOut(duration:0.18)) { marks.removeAll{$0.id==mark.id} }
        persistMarks()
    }
    private func toggleMark() {
        if let mark=pageMark { removeMark(mark);return }
        guard let pages,pages.ranges.indices.contains(page) else { return }
        let r=pages.ranges[page]
        let start=max(pages.start,r.location)
        let length=max(0,r.location+r.length-start)
        let quote=(pages.content.string as NSString).substring(with:NSRange(location:start,length:length)).clean
        let mark=PageMark(chapter:index,title:title,offset:r.location,page:page+1,quote:String(quote.prefix(88)),edition:book.dataID)
        withAnimation(reduceMotion ? .easeOut(duration:0.15):.spring(response:0.38,dampingFraction:0.61)) {
            marks.insert(mark,at:0)
        }
        persistMarks()
    }
    func exitReader() {
        guard library.current?.id==book.id else { return }
        record()
        library.current=nil
    }
    func night() {
        if style.paper == .night { style.paper = previousPaper }
        else { previousPaper = style.paper; style.paper = .night }
    }
    func toggle() { withAnimation(.easeOut(duration:0.16)) { controls.toggle() } }
    func jump(_ dest:Int,last:Bool = false,offset:Int=0) {
        guard chapters.indices.contains(dest) else { return }
        if dest == index,let pages { setPage(pages.page(for:offset));return }
        anchor = last ? Int.max:offset
        bodyText = ""; pages = nil; error = nil; page = 0
        index = dest
    }
    func turn(_ delta:Int) {
        guard let pages else { return }
        if pages.ranges.indices.contains(page+delta) {
            withAnimation(reduceMotion ? nil:.snappy(duration:0.26)) { drag = 0; setPage(page+delta) }
        } else if chapters.indices.contains(index+delta) {
            jump(index+delta,last:delta<0)
        } else { hint = delta>0 ? "全书完":"已是第一页" }
    }
    func setPage(_ dest:Int) {
        guard let pages, pages.ranges.indices.contains(dest) else { return }
        page = dest
        anchor = pages.ranges[page].location
        record()
    }
    func record() {
        guard let pages, !chapters.isEmpty else { return }
        let within = page+1 == pages.ranges.count ? 1:Double(page)/Double(pages.ranges.count)
        library.record(book,chapter:index,offset:anchor,progress:(Double(index)+within)/Double(chapters.count))
    }
    func load() async {
        error = nil
        do {
            if chapters.isEmpty { chapters = try await Disk.load(book) }
            try Task.checkCancellation()
            guard chapters.indices.contains(index) else { throw Issue("原章节已不存在，请选择目录") }
            let value = try await Disk.body(book,chapters[index],index)
            try Task.checkCancellation()
            bodyText = value
            version += 1
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
    func reflow(_ size:CGSize) {
        guard !bodyText.isEmpty, size.width>60,size.height>55 else { return }
        let layout = Typesetter(title:title,body:bodyText,bounds:size,style:style)
        guard !layout.ranges.isEmpty else { return }
        page = layout.page(for:anchor)
        if anchor >= layout.content.length { anchor = layout.ranges[page].location }
        pages = layout
        record()
    }
}

extension Typography {
    static func load()->Typography {
        guard let data = UserDefaults.standard.data(forKey:"type"),
              let result = try? JSONDecoder().decode(Self.self,from:data) else { return Self() }
        return result
    }
    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(self),forKey:"type") }
}

private let ribbonColor=Color(hex:0xd85548)

#if os(iOS)
private struct ReaderBattery:View {
    @State private var level:Float = -1
    @State private var wasMonitoring=false
    private func refresh() { level=UIDevice.current.batteryLevel }
    var body:some View {
        HStack(spacing:4) {
            if level >= 0 {
                let percent=Int((level*100).rounded())
                Image(systemName:"battery.\(min(100,Int((level*4).rounded())*25))percent")
                Text("\(percent)%")
            }
        }.accessibilityElement(children:.combine)
        .onAppear {
            wasMonitoring=UIDevice.current.isBatteryMonitoringEnabled
            UIDevice.current.isBatteryMonitoringEnabled=true
            refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for:UIDevice.batteryLevelDidChangeNotification)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.didBecomeActiveNotification)) { _ in refresh() }
        .onDisappear { if !wasMonitoring { UIDevice.current.isBatteryMonitoringEnabled=false } }
    }
}
#endif

struct ReaderContents:View {
    let book:Book
    let chapters:[Chapter]
    let current:Int
    let marks:[PageMark]
    let close:()->Void
    let choose:(Int,Int)->Void
    let remove:(PageMark)->Void
    @State private var bookmarks=false
    @Environment(\.colorScheme) private var scheme
    @Namespace private var tabs
    private var ink:Color { scheme == .dark ? Color(hex:0x85baff):Color(hex:0x245da5) }
    private var paper:Color { scheme == .dark ? Color(hex:0x17191e):Color(hex:0xfafaf9) }
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:16) {
                Cover(book:book).frame(width:50,height:72)
                VStack(alignment:.leading,spacing:7) {
                    Text(book.title).font(.system(size:21,weight:.semibold,design:.serif)).lineLimit(2)
                    if !book.author.isEmpty { Text(book.author).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength:0)
                Button(action:close) {
                    Image(systemName:"xmark").font(.system(size:14,weight:.semibold)).foregroundStyle(scheme == .dark ? Color.white:Color(hex:0x323942))
                        .frame(width:36,height:36).background(.primary.opacity(0.055),in:Circle()).frame(width:46,height:46).contentShape(Rectangle())
                }.accessibilityLabel("关闭目录")
            }.padding(.horizontal,23).padding(.top,28).padding(.bottom,18)
            HStack(spacing:26) {
                tab(false,"目录",chapters.count)
                tab(true,"书签",marks.count)
                Spacer()
            }.padding(.horizontal,25)
            Divider().opacity(0.54)
            if bookmarks {
                if marks.isEmpty {
                    VStack(spacing:14) {
                        Image(systemName:"bookmark").font(.system(size:34,weight:.light)).foregroundStyle(.tertiary)
                        Text("轻点阅读菜单右上角的书签，留住这一页").font(.subheadline).foregroundStyle(.secondary)
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing:0) {
                            ForEach(marks) { mark in
                                let target=mark.position(in:chapters,book:book)
                                HStack(alignment:.top,spacing:8) {
                                    Button {
                                        if let target { choose(target,mark.offset) }
                                    } label:{
                                        VStack(alignment:.leading,spacing:9) {
                                            Text(mark.title).font(.headline).lineLimit(1)
                                            Text(mark.quote).font(.system(size:15,design:.serif)).lineSpacing(5)
                                                .foregroundStyle(.secondary).lineLimit(3)
                                            Text(target == nil ? "当前版本未找到此章":"标记时 · 本章第 \(mark.page) 页")
                                                .font(.caption).foregroundStyle(.secondary)
                                        }.frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,18).contentShape(Rectangle())
                                    }.disabled(target==nil)
                                    Button { remove(mark) } label:{
                                        Image(systemName:"bookmark.fill").foregroundStyle(ribbonColor).frame(width:44,height:48).contentShape(Rectangle())
                                    }.accessibilityLabel("移除此书签")
                                }
                                Divider().opacity(0.48)
                            }
                        }.padding(.leading,25).padding(.trailing,14).padding(.bottom,25)
                    }
                }
            } else {
                let marked=Set(marks.compactMap{$0.position(in:chapters,book:book)})
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing:2) {
                            ForEach(chapters.indices,id:\.self) { n in
                                let active=n==current
                                Button { choose(n,0) } label:{
                                    HStack(spacing:12) {
                                        Group {
                                            if active { Image(systemName:"text.alignleft").font(.system(size:15,weight:.semibold)) }
                                            else { Text(String(format:"%02d",n+1)).font(.system(size:12,design:.rounded)).monospacedDigit().foregroundStyle(.tertiary) }
                                        }.frame(minWidth:24)
                                        Text(chapters[n].title).font(.system(size:16,weight:active ? .semibold:.regular))
                                            .lineLimit(2).multilineTextAlignment(.leading)
                                        Spacer(minLength:4)
                                        if marked.contains(n) { Image(systemName:"bookmark.fill").font(.system(size:13)).foregroundStyle(ribbonColor).accessibilityLabel("含书签") }
                                    }.padding(.horizontal,14).padding(.vertical,9).frame(minHeight:54)
                                    .foregroundStyle(active ? ink:Color.primary)
                                    .background(active ? ink.opacity(0.09):Color.clear,in:RoundedRectangle(cornerRadius:15))
                                    .contentShape(Rectangle())
                                }.id(n)
                            }
                        }.padding(.horizontal,12).padding(.vertical,12)
                    }.onAppear { proxy.scrollTo(current,anchor:.center) }
                }
            }
        }.background(alignment:.top) {
            LinearGradient(colors:[ink.opacity(0.085),.clear],startPoint:.topLeading,endPoint:.bottom).frame(height:200)
        }.background(paper).buttonStyle(.plain)
        .presentationDragIndicator(.visible)
        #if os(macOS)
        .frame(width:384,height:610)
        #endif
    }
    private func tab(_ saved:Bool,_ title:String,_ count:Int)->some View {
        Button {
            withAnimation(.easeOut(duration:0.18)) { bookmarks=saved }
        } label:{
            HStack(alignment:.firstTextBaseline,spacing:5) {
                Text(title).font(.system(size:17,weight:.semibold))
                Text("\(count)").font(.system(size:12,weight:.medium,design:.rounded))
            }.foregroundStyle(bookmarks==saved ? Color.primary:Color.secondary)
                .frame(height:45).contentShape(Rectangle()).overlay(alignment:.bottom) {
                    if bookmarks==saved { Capsule().fill(ink).frame(width:23,height:3).matchedGeometryEffect(id:"line",in:tabs) }
                }
        }.accessibilityAddTraits(bookmarks==saved ? .isSelected:[])
    }
}

