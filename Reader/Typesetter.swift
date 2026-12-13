import SwiftUI
import CoreText
import PhotosUI
import ImageIO
import UniformTypeIdentifiers

enum ReadingFonts {
    struct Face {
        let name:String
        let postscript:String
    }
    static let faces=[
        Face(name:"思源宋体",postscript:"NotoSerifSC-Regular"),
        Face(name:"苹方",postscript:"PingFangSC-Regular"),
        Face(name:"苹方中黑",postscript:"PingFangSC-Medium"),
    ]
    static let available = Array(faces.indices)
    static func selected(_ i:Int)->Face { faces[available.contains(i) ? i:0] }
}

enum Paper: Int, CaseIterable, Codable {
    case white, oat, fog, leaf, night
    var title:String { ["明亮","书纸","雾灰","浅青","夜间"][rawValue] }
    var background:Color { Color(hex:[0xffffff,0xf6f1e6,0xe8e9eb,0xe0ece6,0x191b1e][rawValue]) }
    var ink:Color { Color(hex:self == .night ? 0xb8bcc2 : 0x27282a) }
}
struct Typography: Equatable, Codable {
    var font = 0
    var size:Double = 19
    var kern:Double = 0.5
    var spacing:Double = 9
    var margin:Double = 24
    var paper = Paper.white
}
struct PageLayout: Equatable {
    let size:CGSize
    let style:Typography
    let index:Int
    let version:Int
}
struct Typesetter {
    let engine: CTFramesetter
    let rect:CGPath
    let content:NSAttributedString
    let start:Int
    var ranges = [CFRange]()

    init(title:String,body:String,bounds:CGSize,style:Typography) {
        let heading = NSMutableParagraphStyle()
        heading.paragraphSpacingBefore = 12
        heading.paragraphSpacing = 28
        heading.lineSpacing = 4
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .justified
        paragraph.lineSpacing = style.spacing
        paragraph.paragraphSpacing = style.spacing + 4
        paragraph.firstLineHeadIndent = (style.size + style.kern)*2
        let family=ReadingFonts.selected(style.font).postscript
        let color = style.paper.ink.cgColor ?? CGColor(gray:0.16,alpha:1)
        let data = NSMutableAttributedString(string:title+"\n",attributes:[
            .font:CTFontCreateWithName("PingFangSC-Semibold" as CFString,style.size+6,nil),
            .paragraphStyle:heading,.foregroundColor:color])
        start = data.length
        let lines = body.split(separator:"\n").map { String($0).clean }.filter { !$0.isEmpty }
        data.append(NSAttributedString(string:lines.joined(separator:"\n"),attributes:[
            .font:CTFontCreateWithName(family as CFString,style.size,nil),.kern:style.kern,
            .paragraphStyle:paragraph,.foregroundColor:color]))
        content = data
        let framesetter = CTFramesetterCreateWithAttributedString(data)
        engine = framesetter
        let path = CGPath(rect:CGRect(origin:.zero,size:bounds),transform:nil)
        rect = path
        var offset = 0
        while offset<data.length {
            let frame = CTFramesetterCreateFrame(framesetter,CFRange(location:offset,length:0),path,nil)
            let r = CTFrameGetVisibleStringRange(frame)
            guard r.length>0 else { break }
            ranges.append(r); offset += r.length
        }
    }
    func page(for offset:Int)->Int {
        ranges.lastIndex { $0.location <= offset } ?? 0
    }
    func frame(_ page:Int)->CTFrame {
        CTFramesetterCreateFrame(engine,CFRange(location:ranges[page].location,length:0),rect,nil)
    }
}
struct PrintedPage: View {
    let layout:Typesetter
    let page:Int
    var body:some View {
        Canvas { ctx,size in
            ctx.withCGContext { cg in
                cg.textMatrix = .identity
                cg.translateBy(x:0,y:size.height)
                cg.scaleBy(x:1,y:-1)
                CTFrameDraw(layout.frame(page),cg)
            }
        }.accessibilityElement(children:.ignore)
        .accessibilityLabel((layout.content.string as NSString).substring(with:NSRange(location:layout.ranges[page].location,length:layout.ranges[page].length)))
    }
}

enum WallpaperFile {
    static var url:URL { Disk.folder.appendingPathComponent("reading-background.jpg") }

    static func load() async -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL,nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src,0,nil)
    }

    static func read(_ url:URL) async throws -> Data {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        if (try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0) > 40_000_000 {
            throw Issue("图片超过 40 MB，请选择较小的图片")
        }
        return try Data(contentsOf:url,options:.mappedIfSafe)
    }

    static func install(_ data:Data) async throws -> CGImage {
        guard data.count <= 40_000_000 else { throw Issue("图片超过 40 MB，请选择较小的图片") }
        let options:[CFString:Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceThumbnailMaxPixelSize:2560,
            kCGImageSourceShouldCacheImmediately:true
        ]
        guard let src = CGImageSourceCreateWithData(data as CFData,nil),
              let image = CGImageSourceCreateThumbnailAtIndex(src,0,options as CFDictionary) else {
            throw Issue("无法读取图片，请换一张 JPEG、PNG 或 HEIC 图片")
        }
        let bytes = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(bytes,UTType.jpeg.identifier as CFString,1,nil) else {
            throw Issue("无法准备背景图片")
        }
        CGImageDestinationAddImage(dest,image,[kCGImageDestinationLossyCompressionQuality:0.91] as CFDictionary)
        guard CGImageDestinationFinalize(dest),
              let encoded = CGImageSourceCreateWithData(bytes,nil),
              let decoded = CGImageSourceCreateImageAtIndex(encoded,0,nil) else { throw Issue("无法保存背景图片") }
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at:Disk.folder,withIntermediateDirectories:true)
        try (bytes as Data).write(to:url,options:.atomic)
        return decoded
    }
}

@MainActor @Observable final class PageWallpaper {
    private(set) var image:CGImage?
    private(set) var working = false
    private let defaults:UserDefaults
    var strength:Double {
        didSet { defaults.set(strength,forKey:"wallpaperStrength") }
    }
    var enabled:Bool {
        didSet { defaults.set(enabled,forKey:"wallpaperEnabled") }
    }
    init(defaults:UserDefaults = .standard) {
        self.defaults = defaults
        strength = defaults.object(forKey:"wallpaperStrength") as? Double ?? 0.22
        enabled = defaults.bool(forKey:"wallpaperEnabled")
    }
    func restore() async {
        guard image==nil else { return }
        let stored = await WallpaperFile.load()
        if !working && image==nil { image = stored }
    }
    func install(_ data:Data) async throws {
        guard !working else { return }
        working = true
        defer { working=false }
        image = try await WallpaperFile.install(data)
        enabled=true
    }
    func reset() {
        enabled=false
        strength=0.22
    }
}

struct ReadingBackground:View {
    let paper:Paper
    let wallpaper:PageWallpaper
    var body:some View {
        paper.background.overlay {
            if wallpaper.enabled, let image = wallpaper.image {
                GeometryReader { proxy in
                    Image(decorative:image,scale:1).resizable().scaledToFill()
                        .frame(width:proxy.size.width,height:proxy.size.height)
                        .clipped()
                        .opacity(wallpaper.strength * (paper == .night ? 0.65:1))
                }
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct BackgroundControls:View {
    let style:Typography
    @Bindable var wallpaper:PageWallpaper
    @State private var photo:PhotosPickerItem?
    @State private var files = false
    @State private var problem:String?
    @State private var reading = false
    var body:some View {
        VStack(spacing:12) {
            HStack {
                Text("图片背景").font(.subheadline.weight(.medium))
                Spacer()
                if reading { ProgressView().controlSize(.small) }
                PhotosPicker(selection:$photo,matching:.images) { Label("相册",systemImage:"photo") }
                Button("文件",systemImage:"folder") { files = true }
            }.buttonStyle(.bordered).disabled(reading)
            if wallpaper.image != nil {
                HStack {
                    Text(wallpaper.enabled ? "淡一点":"使用已选图片").font(.footnote).foregroundStyle(.secondary)
                    if wallpaper.enabled {
                        Slider(value:$wallpaper.strength,in:0.05...0.60,step:0.01).accessibilityLabel("背景图片浓度")
                        Text(wallpaper.strength,format:.percent.precision(.fractionLength(0))).font(.caption.monospacedDigit())
                    } else { Spacer() }
                    Button(wallpaper.enabled ? "纯色":"启用") { wallpaper.enabled.toggle() }.font(.subheadline)
                }
                ReadingBackground(paper:style.paper,wallpaper:wallpaper)
                    .frame(height:68)
                    .overlay { Text("浮生若梦，为欢几何？").font(.custom(ReadingFonts.selected(style.font).postscript,size:18)).foregroundStyle(style.paper.ink) }
                    .clipShape(RoundedRectangle(cornerRadius:12))
                    .overlay(RoundedRectangle(cornerRadius:12).stroke(.secondary.opacity(0.18),lineWidth:0.5))
            }
            if let problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
        }
        .fileImporter(isPresented:$files,allowedContentTypes:[.image]) { result in
            switch result {
            case .success(let url): Task { await apply { try await WallpaperFile.read(url) } }
            case .failure(let error): problem=error.localizedDescription
            }
        }
        .onChange(of:photo) { _,item in
            guard let item else { return }
            Task {
                await apply {
                    guard let data = try await item.loadTransferable(type:Data.self) else { throw Issue("未能读取照片") }
                    return data
                }
                photo=nil
            }
        }
        .interactiveDismissDisabled(reading)
    }
    func apply(_ data:() async throws -> Data) async {
        guard !reading else { return }
        reading=true
        problem=nil
        defer { reading=false }
        do { try await wallpaper.install(data()) }
        catch { problem=error.localizedDescription }
    }
}

struct ReadingOptions:View {
    @Environment(\.dismiss) private var dismiss
    let wallpaper:PageWallpaper
    @State private var chooseFont=false
    @Binding var style:Typography
    var body:some View {
        VStack(spacing:15) {
            HStack {
                Text("阅读设置").font(.headline)
                Spacer()
                Button("恢复默认") { style = Typography(); wallpaper.reset() }.font(.subheadline)
                Button("完成") { dismiss() }.font(.subheadline.bold())
            }
            HStack(spacing:14) {
                ForEach(Paper.allCases,id:\.self) { paper in
                    Button {
                        style.paper = paper
                    } label:{
                        RoundedRectangle(cornerRadius:10).fill(paper.background).frame(height:42)
                            .overlay {
                                if style.paper == paper { Image(systemName:"checkmark").foregroundStyle(Color.accentInk).fontWeight(.medium) }
                            }
                            .overlay(RoundedRectangle(cornerRadius:10).stroke(style.paper == paper ? Color.accentInk : .secondary.opacity(0.23),lineWidth:style.paper == paper ? 1.6:0.6))
                    }.buttonStyle(.plain).accessibilityLabel(paper.title)
                }
            }
            BackgroundControls(style:style,wallpaper:wallpaper)
            Button { chooseFont=true } label:{
                HStack {
                    Text("字体").font(.system(size:15))
                    Spacer()
                    let face=ReadingFonts.selected(style.font)
                    Text(face.name).font(.custom(face.postscript,size:18))
                    Image(systemName:"chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                }.padding(.horizontal,14).frame(height:44).background(.secondary.opacity(0.07),in:RoundedRectangle(cornerRadius:13)).contentShape(Rectangle())
            }.buttonStyle(.plain)
            .sheet(isPresented:$chooseFont) {
                VStack(spacing:0) {
                    HStack { Text("正文字体").font(.headline);Spacer();Button("完成") { chooseFont=false } }.padding(20)
                    ScrollView {
                        VStack(spacing:4) {
                            ForEach(ReadingFonts.available,id:\.self) { i in
                                let face=ReadingFonts.faces[i]
                                Button { style.font=i;chooseFont=false } label:{
                                    HStack {
                                        VStack(alignment:.leading,spacing:6) {
                                            Text(face.name).font(.caption).foregroundStyle(.secondary)
                                            Text("行到水穷处，坐看云起时。").font(.custom(face.postscript,size:19)).lineLimit(1).minimumScaleFactor(0.72)
                                        }
                                        Spacer()
                                        if style.font==i { Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.accentInk) }
                                    }.padding(.horizontal,14).frame(height:72)
                                        .background(style.font==i ? Color.accentInk.opacity(0.08):.clear,in:RoundedRectangle(cornerRadius:15)).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                        }.padding(.horizontal,12)
                    }
                }.presentationDetents([.height(535),.large]).presentationDragIndicator(.visible)
                #if os(macOS)
                .frame(width:385,height:550)
                #endif
            }
            row("字号",$style.size,14...32,1)
            row("字距",$style.kern,0...4,0.5)
            row("行距",$style.spacing,2...18,1)
            row("边距",$style.margin,14...42,2)
        }.padding(24).tint(.accentInk)
    }
    func row(_ title:String,_ value:Binding<Double>,_ range:ClosedRange<Double>,_ step:Double)->some View {
        HStack(spacing:18) {
            Text(title).font(.system(size:15))
            Slider(value:value,in:range,step:step).accessibilityLabel(title)
            Text(value.wrappedValue.formatted()).font(.system(size:14).monospacedDigit()).foregroundStyle(.secondary).frame(width:32)
        }
    }
}
