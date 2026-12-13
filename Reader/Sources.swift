import Foundation
import SwiftSoup

struct Issue: LocalizedError {
    let errorDescription: String?
    init(_ text:String) { errorDescription = text }
}
extension String {
    var clean: String { trimmingCharacters(in:.whitespacesAndNewlines) }
    func secureURL(relativeTo base:URL? = nil) throws -> URL {
        guard !clean.isEmpty, let url = URL(string:clean,relativeTo:base)?.absoluteURL,
              url.scheme?.lowercased()=="https", url.host != nil, url.user == nil else {
            throw Issue("请使用有效的 HTTPS 地址")
        }
        return url
    }
}
struct Chapter: Codable {
    var title: String
    var text: String = ""
    var link: URL?
    var requestOptions:String?
}
extension String {
    var normalizedTitle:String {
        let plain = self.clean.replacingOccurrences(of:"(?i)[（\\[【(](?:完本|完结|精校版|完整版|全文阅读|无删减|连载中|小说|正版)[）\\]】)]$",with:"",options:.regularExpression)
        let folded = plain.folding(options:[.widthInsensitive,.caseInsensitive,.diacriticInsensitive],locale:Locale(identifier:"zh_CN"))
        let simplified = folded.applyingTransform(StringTransform("Traditional-Simplified"),reverse:false) ?? folded
        return simplified.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
    }
    func webLink(_ base:URL? = nil) throws -> URL {
        var text = clean
        if text.lowercased().hasPrefix("http://") { text = "https://" + text.dropFirst(7) }
        return try text.secureURL(relativeTo:base)
    }
    var unmarked:String {
        guard contains("<") || contains("&") else { return clean }
        return (try? SwiftSoup.parseBodyFragment(self).text()) ?? clean
    }
}
struct Entry: Codable, Hashable, Identifiable {
    var title:String
    var author:String
    var url:URL
    var cover:URL?
    var intro:String?
    var requestOptions:String?
    var id:String { url.absoluteString + (requestOptions ?? "") }
    func score(_ key:String)->Int {
        guard !key.isEmpty else { return 0 }
        let name = title.normalizedTitle
        if name == key { return 100 }
        if author.normalizedTitle == key { return 85 }
        if name.hasPrefix(key) { return 70 }
        if name.contains(key) { return 60 }
        return 0
    }
}

struct Source: Codable, Hashable, Identifiable {
    var name: String
    var books: [Entry]? = nil
    var bookSourceUrl: String? = nil
    var searchUrl: String? = nil
    var ruleSearch: [String:String]? = nil
    var ruleBookInfo: [String:String]? = nil
    var ruleToc: [String:String]? = nil
    var ruleContent: [String:String]? = nil
    var enabled = true
    var limitation:String?
    var id: String { bookSourceUrl ?? name }
    var searchable:Bool { enabled && limitation == nil }
    var kind: String {
        if let limitation { return limitation }
        if books != nil { return "书目" }
        return (searchUrl?.localizedCaseInsensitiveContains("post")==true ? "POST" : "GET") + (ruleToc?["chapterList"]?.clean.isEmpty == false && ruleContent?["content"]?.clean.isEmpty == false ? " · 可尝试搜索":" · 仅检索")
    }
    var usesLegacyHTTP:Bool {
        guard let searchUrl else { return false }
        let path=Rule.parts(searchUrl).0.lowercased()
        return path.hasPrefix("http://") || (!path.hasPrefix("https://") && bookSourceUrl?.clean.lowercased().hasPrefix("http://")==true)
    }

    static func parse(_ data:Data) throws -> ([Source],Int) {
        let obj = try JSONSerialization.jsonObject(with:data)
        let list = (obj as? [Any]) ?? [obj]
        var accepted = [Source]()
        for case var dict as [String:Any] in list {
            dict["name"] = dict["bookSourceName"] ?? dict["name"]
            dict["enabled"] = dict["enabled"] as? Bool ?? true
            for key in ["ruleSearch","ruleBookInfo","ruleToc","ruleContent"] {
                if let string = dict[key] as? String { dict[key] = try? JSONSerialization.jsonObject(with:Data(string.utf8)) }
                if let rules = dict[key] as? [String:Any] {
                    dict[key] = rules.compactMapValues { $0 as? String }.mapValues(Rule.literal)
                }
            }
            guard let item = try? JSONSerialization.data(withJSONObject:dict),
                  var source = try? JSONDecoder().decode(Source.self,from:item),
                  !source.name.clean.isEmpty else { continue }
            if let books = source.books {
                guard !books.isEmpty && books.allSatisfy({ !$0.title.clean.isEmpty && (try? $0.url.absoluteString.secureURL()) != nil }) else { continue }
            } else {
                guard source.bookSourceUrl?.clean.isEmpty == false else { continue }
                if var query=source.searchUrl {
                    // A few exported GET rules append an invalid, unused form body.
                    let (path,options)=Rule.parts(query)
                    if path.contains("{{key}}"),options?.range(of:#"^\{\s*"body"\s*:\s*"id"\s*=\s*"[^"]*"\s*\}$"#,options:.regularExpression) != nil { query=path }
                    if query.hasPrefix("/so/,"),query.contains("gb2312"),query.contains("&s=我的\""),!query.contains("{{key}}") {
                        query=query.replacingOccurrences(of:"&s=我的\"",with:"&s={{key}}\"")
                    }
                    source.searchUrl=query
                }
                source.limitation = source.limitation ?? source.reason()
            }
            accepted.append(source)
        }
        guard !accepted.isEmpty else { throw Issue("没有找到有效的 JSON 书源") }
        return (accepted,list.count-accepted.count)
    }

    func reason()->String? {
        guard let searchUrl, !searchUrl.clean.isEmpty else { return "缺少搜索地址" }
        guard let list = ruleSearch?["bookList"], let title = ruleSearch?["name"],let link = ruleSearch?["bookUrl"],
              !list.clean.isEmpty, !title.clean.isEmpty, !link.clean.isEmpty else { return "缺少搜索字段" }
        if [searchUrl,list,title,link].contains(where: { Rule.scripted($0) }) { return "需要动态脚本" }
        guard searchUrl.contains("{{key}}") else { return "缺少关键词参数" }
        if !Rule.usable(searchUrl) { return "需要专用接口参数" }
        if list.hasPrefix("//") || list.lowercased().contains("@xpath") { return "需要 XPath" }
        do { _ = try queryRequest("书") } catch { return "不支持的请求格式" }
        return nil
    }
    func queryRequest(_ word:String)throws->URLRequest {
        let base = try? bookSourceUrl?.webLink()
        return try Rule.request(searchUrl ?? "",base:base,keyword:word)
    }
}

enum Fetch {
    static func data(_ url:URL,limit:Int = 20_000_000) async throws -> Data {
        let safe = try url.absoluteString.secureURL()
        return try await request(URLRequest(url:safe,timeoutInterval:22),limit:limit)
    }
    static func request(_ req:URLRequest,limit:Int=20_000_000,rawErrors:Bool=false) async throws->Data {
        guard req.url?.scheme=="https" else { throw Issue("需要 HTTPS") }
        let file:URL,response:URLResponse
        do { (file,response)=try await URLSession.shared.download(for:req) }
        catch let error as URLError where !rawErrors && error.code != .cancelled {
            let reason=SourceHealth.describe(error.code,oldHTTP:false).0
            throw Issue((req.url?.host ?? "书源")+" · "+reason)
        }
        if let http=response as? HTTPURLResponse, !(200...299).contains(http.statusCode) { throw Issue("HTTP \(http.statusCode)") }
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              http.url?.scheme == "https" else { throw Issue("书源未返回有效内容，请检查网址或稍后重试") }
        guard (try file.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0) <= limit else { throw Issue("文件过大") }
        return try Data(contentsOf:file)
    }
    static func file(_ url:URL) throws -> Data {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard (try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0) <= 20_000_000 else { throw Issue("请选择 20 MB 以内的文件") }
        return try Data(contentsOf:url)
    }
    static func decode(_ data:Data) throws -> String {
        for encoding in [String.Encoding.utf8, .init(rawValue:CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))] {
            if let text = String(data:data,encoding:encoding), !text.clean.isEmpty { return text }
        }
        throw Issue("正文为空或编码不支持，请使用 UTF-8 或 GB18030")
    }
    static func split(_ input:String) throws -> [Chapter] {
        var raw = input.replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n")
        if let first = raw.range(of:"*** START OF"), let end = raw.range(of:"*** END OF"), first.upperBound < end.lowerBound {
            raw = String(raw[first.upperBound..<end.lowerBound].drop(while:{$0 != "\n"}))
        }
        guard !raw.clean.lowercased().hasPrefix("<!doctype html"), !raw.clean.lowercased().hasPrefix("<html") else {
            throw Issue("下载到的是网页，请提供 TXT 正文直链")
        }
        let heading = try NSRegularExpression(pattern:"^(第[零〇一二三四五六七八九十百千万两0-9]{1,10}[部章节卷回篇]|chapter\\s+[ivxlcdm0-9]+\\b)",options:.caseInsensitive)
        var sections = [Chapter](), title = "正文", body = "", part = 1
        func send() {
            if !body.clean.isEmpty { sections.append(Chapter(title:title + (part>1 ? " · \(part)" : ""),text:body.clean)); part += 1 }
            body = ""
        }
        for line in raw.split(separator:"\n") {
            let s = String(line).clean
            if s.isEmpty { continue }
            if s.count < 70 && heading.firstMatch(in:s,range:NSRange(s.startIndex...,in:s)) != nil {
                if !body.isEmpty { send() }
                else if title != "正文" { body = title + "\n" }
                title = s; part = 1
            } else {
                var chunk = s[...]
                while !chunk.isEmpty {
                    if body.utf8.count > 48000 { send() }
                    let end = chunk.index(chunk.startIndex,offsetBy:16000,limitedBy:chunk.endIndex) ?? chunk.endIndex
                    body += chunk[..<end] + "\n"
                    chunk = chunk[end...]
                }
            }
        }
        send()
        guard !sections.isEmpty else { throw Issue("未找到正文") }
        return sections
    }
}

// Interpret declarative selectors only. Imported scripts are never evaluated.
enum Rule {
    static func usable(_ text:String)->Bool {
        let lower = text.lowercased()
        return !["authorization","cookie","password","access_token","deviceid","imei=","token=","apikey","\"imei\"","api_key","sign_key"].contains { lower.contains($0) }
    }
    static let gb = String.Encoding(rawValue:CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
    // Translate a small set of literal expressions into data rules. Never evaluate scripts.
    static func literal(_ raw:String) -> String {
        var rule=raw.clean
        guard rule.contains("@") || rule.contains("<") else { return rule }
        let lower=rule.lowercased()
        guard lower.contains("@put:") || lower.contains("@js:") || lower.contains("<js>") else { return rule }
        rule=rule.replacingOccurrences(of:#"(?i)@put:\s*\{[\w$.:, ]+\}$"#,with:"",options:.regularExpression)
        rule=rule.replacingOccurrences(of:#"(?i)@js:\s*java\.put\(["']\w+["'],\s*result\);\s*result;?$"#,with:"",options:.regularExpression)
        rule=rule.replacingOccurrences(of:#"(?i)^@js:\s*java\.put\(["']\w+["'],\s*result\.\w+\)\s*result\.(\w+)$"#,with:"$1",options:.regularExpression)
        let pattern = #"(?i)^((?:@json:)?[\w$.\[\]|]+)\s*(?:@js:|<js>)\s*(?:java\.put\(['"]\w+['"],\s*result\);\s*)?["'](https?://[^"' ]+)["']\s*\+\s*result(?:\s*\+\s*["']([^"']*)["'])?\s*;?\s*(?:</js>)?$"#
        if let match=rule.range(of:pattern,options:.regularExpression),match==rule.startIndex..<rule.endIndex {
            let field=rule.replacingOccurrences(of:pattern,with:"$1",options:.regularExpression)
            return field.components(separatedBy:"||").map { key in
                rule.replacingOccurrences(of:pattern,with:"$2",options:.regularExpression)+"{{"+key+"}}"+rule.replacingOccurrences(of:pattern,with:"$3",options:.regularExpression)
            }.joined(separator:"||")
        }
        if rule == #"@onclick@js:result.match(/\('(.*?)', '', ''\)/)[1]"# {
            return #"@onclick##^.*?\('([^']*)'.*$##$1"#
        }
        return rule
    }
    static func scripted(_ value:String)->Bool {
        let s = literal(value).lowercased()
        return ["<js","@js:","java.","javascript:","@get:","@put:","eval("].contains { s.contains($0) }
    }
    static func parts(_ spec:String)->(String,String?) {
        guard let sep = spec.range(of:#",\s*\{\s*["']"#,options:.regularExpression) else { return (spec.clean,nil) }
        return (String(spec[..<sep.lowerBound]).clean,String(spec[spec.index(after:sep.lowerBound)...]).clean)
    }
    static func request(_ spec:String,base:URL?,keyword:String? = nil)throws->URLRequest {
        guard usable(spec) else { throw Issue("需要专用接口参数") }
        guard !scripted(spec) else { throw Issue("需要动态脚本") }
        let (raw,config) = parts(spec)
        var opts = [String:Any]()
        if let config {
            let repaired=config.replacingOccurrences(of:#""POST"\s*;\s*"body""#,with:#""POST","body""#,options:.regularExpression)
            guard let dict = try JSONSerialization.jsonObject(with:Data(repaired.utf8),options:.json5Allowed) as? [String:Any] else { throw Issue("请求参数无效") }
            opts = dict
        }
        let charset = (opts["charset"] as? String ?? "").lowercased()
        let method = (opts["method"] as? String ?? "GET").uppercased()
        guard ["GET","POST"].contains(method) else { throw Issue("不支持此请求方法") }
        let encoding:String.Encoding = charset.hasPrefix("gb") ? gb : .utf8
        var encoded = ""
        if let keyword {
            guard let bytes=keyword.data(using:encoding) else { throw Issue("关键词无法编码") }
            encoded=bytes.map { byte -> String in
                if (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte) { return String(UnicodeScalar(byte)) }
                return String(format:"%%%02X",byte)
            }.joined()
        }
        func expand(_ text:String)throws->String {
            let expanded=text.replacingOccurrences(of:"{{key}}",with:encoded)
                .replacingOccurrences(of:"{{page}}",with:"1")
                .replacingOccurrences(of:#"\{\{\(page-1\)\*\d+\}\}"#,with:"0",options:.regularExpression)
                .replacingOccurrences(of:#"\{\{page\*(\d+)\}\}"#,with:"$1",options:.regularExpression)
            guard !expanded.contains("{{"),!expanded.contains("}}") else { throw Issue("需要动态请求参数") }
            return expanded
        }
        let url = try expand(raw).webLink(base)
        var req=URLRequest(url:url,timeoutInterval:keyword==nil ? 18:9)
        req.httpMethod = method
        if method=="POST" {
            guard let body = opts["body"] as? String, !body.isEmpty else { throw Issue("缺少表单") }
            if body.clean.hasPrefix("{") {
                let escaped=String(decoding:try JSONEncoder().encode(keyword ?? ""),as:UTF8.self).dropFirst().dropLast()
                req.httpBody = try expand(body.replacingOccurrences(of:"{{key}}",with:String(escaped))).data(using:encoding)
                req.setValue("application/json",forHTTPHeaderField:"Content-Type")
            } else {
                req.httpBody = try expand(body).data(using:encoding)
                req.setValue("application/x-www-form-urlencoded",forHTTPHeaderField:"Content-Type")
            }
        }
        return req
    }
    static func select(_ root:Element,_ rule:String)throws->[Element] {
        for alt in rule.components(separatedBy:"||") {
            let cleaned = alt.clean.replacingOccurrences(of:"@css:",with:"",options:.caseInsensitive)
            if cleaned.isEmpty || scripted(cleaned) { continue }
            var matches = [Element]()
            for chain in cleaned.components(separatedBy:"&&") {
                var nodes = [root]
                for step in chain.split(separator:"@").map({String($0).clean}) {
                    var selector = step
                    var slice:Range<Int>?
                    if selector.hasSuffix("]"),let span=selector.range(of:#"\[\d+:\d+\]$"#,options:.regularExpression) {
                        let bounds=selector[span].dropFirst().dropLast().split(separator:":").compactMap{ Int($0) }
                        if bounds.count==2,bounds[1]>=bounds[0] { slice=bounds[0]..<bounds[1];selector.removeSubrange(span) }
                    }
                    var index:Int?
                    var exclude:Int?
                    if let bang=selector.lastIndex(of:"!"), let n=Int(selector[selector.index(after:bang)...]) {
                        exclude=n;selector=String(selector[..<bang])
                    }
                    if let dot=selector.lastIndex(of:"."), let n=Int(selector[selector.index(after:dot)...]) {
                        index=n;selector=String(selector[..<dot])
                    }
                    if selector.hasPrefix("class.") { selector="."+selector.dropFirst(6).replacingOccurrences(of:" ",with:".") }
                    if selector.hasPrefix("tag.") { selector=String(selector.dropFirst(4)) }
                    if selector.hasPrefix("id.") { selector="#"+selector.dropFirst(3) }
                    if selector.hasPrefix("text.") { selector=":contains("+selector.dropFirst(5)+")" }
                    var next=[Element]()
                    for node in nodes {
                        let elements = selector=="children" ? Array(node.children()) : Array(try node.select(selector))
                        if let slice {
                            next.append(contentsOf:elements[slice.clamped(to:elements.indices)])
                        } else if let n=index {
                            let i=n<0 ? elements.count+n:n
                            if elements.indices.contains(i) { next.append(elements[i]) }
                        } else if let n=exclude {
                            let at=n<0 ? elements.count+n:n
                            next.append(contentsOf:elements.enumerated().filter{$0.offset != at}.map(\.element))
                        } else { next.append(contentsOf:elements) }
                    }
                    nodes=next
                }
                matches+=nodes
            }
            if !matches.isEmpty { return matches }
        }
        return []
    }
    static func json(_ object:Any,_ rule:String)->[Any] {
        if rule.contains("&&") { return rule.components(separatedBy:"&&").flatMap{json(object,$0)} }
        for alt in rule.components(separatedBy:"||") {
            let path=alt.clean.replacingOccurrences(of:"@json:",with:"",options:.caseInsensitive)
                .replacingOccurrences(of:"[*]",with:".*").replacingOccurrences(of:"[",with:".").replacingOccurrences(of:"]",with:"")
                .replacingOccurrences(of:"$..",with:"**.").replacingOccurrences(of:"$",with:"")
            var items=[object], recursive=false
            for component in path.split(separator:".").map(String.init) {
                if component=="**" { recursive=true;continue }
                func lookup(_ item:Any,depth:Int=0)->[Any] {
                    if depth>24 { return [] }
                    if let dict=item as? [String:Any] {
                        if component=="*" { return Array(dict.values) }
                        if let v = dict[component] { return [v] }
                        if recursive { return dict.values.flatMap{ lookup($0,depth:depth+1) } }
                    } else if let array=item as? [Any] {
                        if component=="*" { return array }
                        if let n=Int(component),array.indices.contains(n) { return [array[n]] }
                        return array.flatMap { lookup($0,depth:depth+1) }
                    }
                    return []
                }
                items = items.flatMap { lookup($0) }
                recursive=false
            }
            let flat=items.flatMap { $0 as? [Any] ?? [$0] }.filter{!($0 is NSNull)}
            if !flat.isEmpty { return flat }
        }
        return []
    }
    static func root(_ raw:String)throws->Any {
        if raw.clean.hasPrefix("{") || raw.clean.hasPrefix("["),
           let obj = try? JSONSerialization.jsonObject(with:Data(raw.utf8)) { return obj }
        return try SwiftSoup.parse(raw)
    }
    static func value(_ node:Any,_ spec:String?,_ defaultKey:String="text",base:URL?=nil,depth:Int=0)->String {
        guard let spec,!spec.clean.isEmpty,depth<5 else { return "" }
        let rule = literal(spec).replacingOccurrences(of:"@json:",with:"",options:.caseInsensitive)
        for choice in rule.components(separatedBy:"||") {
            let fields=choice.components(separatedBy:"&&").map { part -> String in
                var part=part.clean
                if scripted(part) { return "" }
                if part.contains("{{") || part.contains("{$") {
                    let pattern = #"\{\{([^{}]+)\}\}|\{(\$\.[\w.]+)\}"#
                    let re=try! NSRegularExpression(pattern:pattern)
                    let found = re.matches(in:part,range:NSRange(part.startIndex...,in:part))
                    for match in found.reversed() {
                        let key=(part as NSString).substring(with:match.range(at:match.range(at:1).location==NSNotFound ? 2:1))
                        let resolved = key=="baseUrl" ? (base?.absoluteString ?? "") : value(node,key.replacingOccurrences(of:"@@",with:""),base:base,depth:depth+1)
                        if resolved.isEmpty { return "" }
                        part=(part as NSString).replacingCharacters(in:match.range,with:resolved)
                    }
                }
                let pieces=part.components(separatedBy:"##")
                let path=pieces[0].clean
                var output=""
                if path.isEmpty,pieces.count>=3,part.hasSuffix("###"),let element=node as? Element {
                    guard !pieces[1].isEmpty,pieces[1].count<140,
                          let html=try? element.outerHtml(),html.utf8.count<=100000,
                          let regex=try? NSRegularExpression(pattern:pieces[1]),
                          let match=regex.firstMatch(in:html,range:NSRange(html.startIndex...,in:html)) else { return "" }
                    return regex.replacementString(for:match,in:html,offset:0,template:pieces[2])
                } else if path.hasPrefix("https://") || path.hasPrefix("http://") || path.hasPrefix("/") || path.hasPrefix("?") {
                    output=path
                } else if let element=node as? Element {
                    let rule=path.replacingOccurrences(of:"@css:",with:"",options:.caseInsensitive)
                    let bits=rule.components(separatedBy:"@")
                    let key=bits.count>1 ? bits.last! : ["text","ownText","textNodes","html","href","src","content","title","alt","value"].contains(rule) ? rule:defaultKey
                    let css=bits.count>1 ? bits.dropLast().joined(separator:"@") : rule==key ? "":rule
                    let nodes = css.isEmpty ? [element] : (try? select(element,css)) ?? []
                    output=nodes.compactMap { el -> String? in
                        switch key {
                        case "text","html":return try? el.text()
                        case "ownText","textNodes":return el.ownText().isEmpty ? try? el.text():el.ownText()
                        default:return try? el.attr(key)
                        }
                    }.filter{!$0.isEmpty}.joined(separator:"\n")
                    if !["text","ownText","textNodes","html"].contains(key) { output=String(output.prefix(while:{$0 != "\n"})) }
                } else {
                    output = json(node,path).compactMap { ($0 as? String) ?? ($0 as? NSNumber)?.stringValue }.joined(separator:"\n")
                }
                if pieces.count>1 && !pieces[1].isEmpty && pieces[1].count<140 && output.count<6000 {
                    let replacement=pieces.count>2 ? pieces[2]:""
                    if let regex=try? NSRegularExpression(pattern:pieces[1]) {
                        output=regex.stringByReplacingMatches(in:output,range:NSRange(output.startIndex...,in:output),withTemplate:replacement)
                    }
                }
                return output.clean
            }.filter{!$0.isEmpty}
            if !fields.isEmpty { return fields.joined(separator:"\n") }
        }
        return ""
    }
}

extension Source {
    func rows(html:String,base:URL,chapters:Bool = false) throws -> [Entry] {
        let root=try Rule.root(html)
        let rules=(chapters ? ruleToc:ruleSearch) ?? [:]
        guard var list=rules[chapters ? "chapterList":"bookList"]?.clean,!list.isEmpty else { throw Issue("缺少列表规则") }
        let reverse=list.hasPrefix("-")
        if reverse || list.hasPrefix("+") { list.removeFirst() }
        guard !Rule.scripted(list) else { throw Issue("列表需要脚本") }
        let nodes:[Any]
        if let element=root as? Element { nodes=try Rule.select(element,list) }
        else {
            let selected=Rule.json(root,list)
            if selected.isEmpty,let data=(root as? [String:Any])?["data"] { nodes=Rule.json(data,list) }
            else { nodes=selected }
        }
        var found=[Entry]()
        for node in nodes.prefix(chapters ? 50000:100) {
            try Task.checkCancellation()
            let name=Rule.value(node,rules[chapters ? "chapterName":"name"],base:base).unmarked
            let path=Rule.value(node,rules[chapters ? "chapterUrl":"bookUrl"],"href",base:base)
            let (address,options)=Rule.parts(path)
            guard !name.isEmpty,let url=try? address.webLink(base) else { continue }
            if chapters {
                found.append(Entry(title:name,author:"",url:url,requestOptions:options))
            } else {
                let cover=try? Rule.value(node,rules["coverUrl"],"src",base:base).webLink(base)
                let author=Rule.value(node,rules["author"],base:base).unmarked.replacingOccurrences(of:#"^作者\s*[:：]\s*"#,with:"",options:.regularExpression)
                let intro=Rule.value(node,rules["intro"],base:base).unmarked
                found.append(Entry(title:name,author:author,url:url,cover:cover,intro:intro,requestOptions:options))
            }
        }
        if !nodes.isEmpty && found.isEmpty { throw Issue("规则未能提取书名或地址") }
        return reverse ? Array(found.reversed()):found
    }
    func document(_ book:Entry) async throws->String {
        let req = try Rule.request(book.idSpec,base:nil)
        return try await Fetch.decode(Fetch.request(req))
    }
    func enriched(_ book:Entry) async throws->Entry {
        guard books==nil,book.cover==nil || book.author.isEmpty || book.intro?.clean.isEmpty != false else { return book }
        let raw = try await document(book)
        return try metadata(book,raw:raw)
    }
    func metadata(_ book:Entry,raw:String)throws->Entry {
        let root=try Rule.root(raw)
        var result=book
        func field(_ key:String,_ fallback:String,_ extraction:String="text")->String {
            let val=Rule.value(root,ruleBookInfo?[key],extraction,base:book.url)
            if !val.isEmpty { return val }
            return Rule.value(root,fallback,extraction,base:book.url)
        }
        if result.author.isEmpty { result.author=field("author","meta[name=author]@content||[property$=author]@content||.author@text").unmarked }
        if result.cover==nil { result.cover=try? field("coverUrl","meta[property$=image]@content||.cover img@src","src").webLink(book.url) }
        if result.intro?.clean.isEmpty != false { result.intro=field("intro","meta[property$=description]@content||meta[name=description]@content||#intro@text||.intro@text").unmarked }
        return result
    }
    func search(_ query:String,requests:SearchRequests?=nil) async throws -> [Entry] {
        if let books { return books.filter { $0.score(query.normalizedTitle)>0 } }
        let req = try requests?.prepared[self] ?? queryRequest(query)
        guard let url=req.url else { throw Issue("无效的搜索地址") }
        let data:Data
        if let requests { data=try await requests.load(req,legacy:usesLegacyHTTP) }
        else { data=try await Fetch.request(req,limit:4_000_000) }
        try Task.checkCancellation()
        return try rows(html:Fetch.decode(data),base:url)
    }
    func chapters(for book:Entry) async throws -> [Chapter] {
        let raw = try await document(book)
        if books != nil { return try Fetch.split(raw) }
        var url=book.url,html=raw
        if let rule=ruleBookInfo?["tocUrl"],!rule.clean.isEmpty {
            let path=Rule.value(try Rule.root(raw),rule,"href",base:url)
            if !path.isEmpty {
                let req=try Rule.request(path,base:url)
                url=req.url ?? url
                html=try await Fetch.decode(Fetch.request(req))
            }
        }
        var items=try rows(html:html,base:url,chapters:true)
        if let rule=ruleToc?["nextTocUrl"],!rule.clean.isEmpty {
            var seen:Set<URL>=[url]
            var links=Set(items.map(\.url))
            while true {
                try Task.checkCancellation()
                let path=Rule.value(try Rule.root(html),rule,"href",base:url)
                guard !path.isEmpty else { break }
                let link=try path.webLink(url)
                guard link.host==url.host,link.port==url.port,seen.count<80,seen.insert(link).inserted else { throw Issue("目录分页异常") }
                html=try await Fetch.decode(Fetch.data(link,limit:4_000_000))
                url=link
                let next=try rows(html:html,base:url,chapters:true).filter{links.insert($0.url).inserted}
                guard !next.isEmpty else { throw Issue("后续目录页为空") }
                items+=next
            }
        }
        guard !items.isEmpty else { throw Issue("未读取到目录，试试其他来源") }
        return items.map { Chapter(title:$0.title,link:$0.url,requestOptions:$0.requestOptions) }
    }
    func chapterText(_ first:URLRequest) async throws->String {
        let raw=try await Fetch.decode(Fetch.request(first,limit:4_000_000))
        let start=try body(html:raw)
        guard let next=ruleContent?["nextContentUrl"],!next.clean.isEmpty,let url=first.url else { return start }
        var visited:Set<URL>=[url]
        var parts=[start],page=raw,base=url
        while true {
            try Task.checkCancellation()
            let path=Rule.value(try Rule.root(page),next,"href",base:base)
            guard !path.isEmpty else { break }
            let link=try path.webLink(base)
            guard link.host==url.host,link.port==url.port,visited.count<20,visited.insert(link).inserted else { throw Issue("章节分页异常，未保存不完整的章节") }
            page=try await Fetch.decode(Fetch.data(link,limit:4_000_000))
            parts.append(try body(html:page))
            base=link
        }
        return parts.joined(separator:"\n")
    }
    func body(html:String) throws -> String {
        guard let spec=ruleContent?["content"],!spec.clean.isEmpty,!Rule.scripted(spec) else { throw Issue("该来源缺少正文规则或需动态脚本，请切换书源") }
        let root=try Rule.root(html.replacingOccurrences(of:"(?i)<br\\s*/?>",with:"\n",options:.regularExpression))
        var text=""
        if let doc=root as? Element {
            for option in spec.components(separatedBy:"||") {
                let css=option.components(separatedBy:"##")[0].replacingOccurrences(of:"@css:",with:"",options:.caseInsensitive).replacingOccurrences(of:"@(html|textNodes|text|ownText)$",with:"",options:.regularExpression)
                guard let nodes=try? Rule.select(doc,css),!nodes.isEmpty else { continue }
                text=try nodes.map { el in
                    if option.hasSuffix("@textNodes") {
                        let lines=el.textNodes().flatMap{$0.getWholeText().components(separatedBy:.newlines)}.map(\.clean).filter{!$0.isEmpty}
                        if !lines.isEmpty { return lines.joined(separator:"\n") }
                    }
                    let paras=try el.select("p")
                    if paras.isEmpty { return try el.text(trimAndNormaliseWhitespace:false) }
                    return try paras.map {try $0.text(trimAndNormaliseWhitespace:false)}.joined(separator:"\n")
                }.joined(separator:"\n").clean
                if !text.isEmpty { break }
            }
        } else { text=Rule.value(root,spec).unmarked }
        text=text.replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n")
        guard !text.isEmpty else { throw Issue("没有提取到正文，请检查内容规则") }
        return text
    }
}
extension Entry {
    var idSpec:String { url.absoluteString + (requestOptions.map { ","+$0 } ?? "") }
}

struct BookHit:Identifiable {
    let entry:Entry
    let source:Source
    let rank:Int
    let titleKey:String
    init(entry:Entry,source:Source,rank:Int) {
        self.entry=entry;self.source=source;self.rank=rank
        self.titleKey=entry.title.normalizedTitle
    }
    var id:String { source.id+"|"+entry.id }
    var richness:Int {
        let readable = source.books != nil || (source.ruleToc?["chapterList"]?.clean.isEmpty==false && source.ruleContent?["content"]?.clean.isEmpty==false)
        return (readable ? 2:0)+(entry.cover==nil ? 0:2)+(entry.intro?.clean.isEmpty==false ? 2:0)+(entry.author.isEmpty ? 0:1) }
}
struct SearchGroup:Identifiable {
    var id:String
    var editions:[BookHit]
    var best:BookHit { editions[0] }
}
// Cache failures briefly, never trust an invalid certificate or send the query over HTTP.
actor SourceHealth {
    static let shared=SourceHealth()
    private var blocked=[String:(until:Date,reason:String)]()
    private var failures=[String:Int]()
    func reset() { blocked.removeAll();failures.removeAll() }
    func delay(_ host:String)->String? {
        guard let item=blocked[host] else { return nil }
        guard item.until>Date() else { blocked[host]=nil;return nil }
        return item.reason+"，稍后重试"
    }
    func success(_ host:String) { failures[host]=nil;blocked[host]=nil }
    static func describe(_ code:URLError.Code,oldHTTP:Bool)->(String,Bool) {
        let reason:String
        let tls:Bool
        switch code {
        case .appTransportSecurityRequiresSecureConnection:
            reason="站点或跳转地址不符合系统 HTTPS 要求";tls=true
        case .secureConnectionFailed:
            reason=oldHTTP ? "旧 HTTP 书源升级到 HTTPS 时握手失败":"HTTPS 握手失败，站点或网络中断了安全连接"
            tls=true
        case .serverCertificateHasBadDate,.serverCertificateNotYetValid:
            reason="证书不在有效期内，请检查系统时间";tls=true
        case .serverCertificateUntrusted,.serverCertificateHasUnknownRoot:
            reason="站点证书不受信任或域名不匹配";tls=true
        case .networkConnectionLost: reason="网络连接中断";tls=false
        case .cannotFindHost,.dnsLookupFailed: reason="域名无法解析";tls=false
        case .cannotConnectToHost: reason="网站无法连接";tls=false
        case .timedOut: reason="网站连接超时";tls=false
        case .notConnectedToInternet: return ("当前网络不可用",false)
        default: return (URLError(code).localizedDescription,false)
        }
        return (reason,tls)
    }
    func report(_ host:String,_ code:URLError.Code,oldHTTP:Bool)->String {
        let (reason,tls)=Self.describe(code,oldHTTP:oldHTTP)
        guard code != .notConnectedToInternet,code != .cancelled else { return reason }
        failures[host,default:0]+=1
        if tls || failures[host,default:0]>=2 {
            blocked[host]=(Date().addingTimeInterval(tls ? 90:60),reason)
        }
        return reason
    }
}

// Within one search only, download identical requests once and apply each source's own rules.
actor SearchRequests {
    struct Key:Hashable {
        let url:URL?
        let method:String?
        let body:Data?
        let headers:[String:String]?
        init(_ request:URLRequest) {
            url=request.url;method=request.httpMethod;body=request.httpBody;headers=request.allHTTPHeaderFields
        }
    }
    private var active=[Key:Task<Data,Error>]()
    private var remaining:[Key:Int]
    nonisolated let prepared:[Source:URLRequest]
    init(_ prepared:[Source:URLRequest]) {
        self.prepared=prepared
        remaining=prepared.values.reduce(into:[:]) { $0[Key($1),default:0]+=1 }
    }
    func load(_ request:URLRequest,legacy:Bool) async throws -> Data {
        let host=request.url?.host?.lowercased() ?? ""
        let key=Key(request)
        let health=SourceHealth.shared
        let task:Task<Data,Error>
        if let prior=active[key] { task=prior }
        else {
            task=Task {
                if let message=await health.delay(host) { throw Issue(message) }
                do {
                    let data=try await SearchDownloads.shared.fetch(request)
                    try Task.checkCancellation()
                    await health.success(host)
                    return data
                } catch let error as URLError {
                    try Task.checkCancellation()
                    throw Issue(await health.report(host,error.code,oldHTTP:legacy))
                }
            }
            active[key]=task
        }
        defer {
            remaining[key,default:1]-=1
            if remaining[key,default:0]<=0 { active[key]=nil }
        }
        return try await withTaskCancellationHandler(operation:{ try await task.value },onCancel:{ task.cancel() })
    }
}


// Keep completed searches in memory only. Key by the whole rule so edits invalidate old results.
actor RecentSearch {
    static let shared=RecentSearch()
    private struct Item {
        let date:Date
        let hits:[BookHit]
    }
    private var saved=[String:[Source:Item]]()
    private var recent=[String]()
    private var useful=Set<String>()
    func reset() { saved.removeAll();recent.removeAll();useful.removeAll() }
    func prepare(_ sources:[Source],word:String)->([BookSearch.Batch],[Source]) {
        recent.removeAll{$0==word}
        recent.append(word)
        if recent.count>3 { saved[recent.removeFirst()]=nil }
        var cached=[BookSearch.Batch](),first=[Source](),rest=[Source]()
        for source in sources {
            if let item=saved[word]?[source],Date().timeIntervalSince(item.date)<180 {
                cached.append(.init(source:source,hits:item.hits))
            } else if source.books != nil || useful.contains(source.id) {
                first.append(source)
            } else { rest.append(source) }
        }
        return (cached,first+rest)
    }
    func save(_ batch:BookSearch.Batch,word:String) {
        guard recent.contains(word),batch.failure==nil,batch.source.books==nil,batch.hits.count<=80 else { return }
        if !batch.hits.isEmpty { useful.insert(batch.source.id) }
        saved[word,default:[:]][batch.source]=Item(date:Date(),hits:batch.hits)
    }
}

// A second view may open before the first search finishes. Only the last listener cancels a download.
actor SearchDownloads {
    static let shared=SearchDownloads()
    private struct Flight {
        let task:Task<Data,Error>
        var listeners=Set<UUID>()
    }
    private var flights=[SearchRequests.Key:Flight]()
    private func leave(_ key:SearchRequests.Key,_ token:UUID) {
        guard flights[key]?.listeners.remove(token) != nil else { return }
        if flights[key]?.listeners.isEmpty==true { flights.removeValue(forKey:key)?.task.cancel() }
    }
    func fetch(_ request:URLRequest) async throws->Data {
        try Task.checkCancellation()
        let key=SearchRequests.Key(request),token=UUID()
        let task:Task<Data,Error>
        if let active=flights[key] { task=active.task }
        else {
            task=Task { try await Fetch.request(request,limit:4_000_000,rawErrors:true) }
            flights[key]=Flight(task:task)
        }
        flights[key]?.listeners.insert(token)
        defer { leave(key,token) }
        return try await withTaskCancellationHandler(operation:{try await task.value},onCancel:{
            Task { await self.leave(key,token) }
        })
    }
}

struct SearchFailures {
    private(set) var count=0
    private var messages=[String:String]()
    mutating func record(_ batch:BookSearch.Batch) {
        guard let error=batch.failure else { return }
        count+=1
        let site=batch.site ?? batch.source.name
        if messages[site]==nil { messages[site]=error }
    }
    var isEmpty:Bool { count==0 }
    var summary:String { "未能检索 · \(messages.count) 个站点 · \(count) 条规则" }
    var lines:[String] { messages.keys.sorted().map{ $0+" · "+(messages[$0] ?? "") } }
}

enum BookSearch {
    struct Batch {
        let source:Source
        var hits:[BookHit]=[]
        var failure:String?
        var site:String?
    }
    static func grouped(_ hits:[BookHit])->[SearchGroup] {
        let exact=hits.contains{$0.rank==100}
        var groups=[String:[BookHit]]()
        var seen=Set<String>()
        for hit in hits where hit.rank>0 && (!exact || hit.rank==100) {
            let key=hit.titleKey
            guard !key.isEmpty,seen.insert(hit.id).inserted else { continue }
            groups[key,default:[]].append(hit)
        }
        return groups.map { key,items in
            let editions=items.sorted { l,r in
                if l.rank != r.rank { return l.rank>r.rank }
                if l.richness != r.richness { return l.richness>r.richness }
                return l.id<r.id
            }
            // A readable edition may lack the cover supplied by another edition of the same work.
            let covers=Dictionary(editions.compactMap { hit -> (String,URL)? in
                guard let url=hit.entry.cover,!hit.entry.author.isEmpty else { return nil }
                return (hit.entry.author,url)
            },uniquingKeysWith:{first,_ in first})
            var urls=Set<String>()
            let filled=editions.filter{urls.insert($0.entry.id).inserted}.map { hit -> BookHit in
                guard hit.entry.cover==nil,let cover=covers[hit.entry.author] else { return hit }
                var entry=hit.entry
                entry.cover=cover
                return BookHit(entry:entry,source:hit.source,rank:hit.rank)
            }
            return SearchGroup(id:key,editions:filled)
        }.sorted { l,r in
            if l.best.rank != r.best.rank { return l.best.rank>r.best.rank }
            if l.id.count != r.id.count { return l.id.count<r.id.count }
            return l.id<r.id
        }
    }
    static func lookup(_ source:Source,_ keyword:String,_ key:String,requests:SearchRequests?=nil) async->Batch {
        do {
            try Task.checkCancellation()
            let results=try await source.search(keyword,requests:requests)
            var seen=Set<String>()
            let hits=results.compactMap { entry -> BookHit? in
                let score=entry.score(key)
                guard score>0,seen.insert(entry.id).inserted else { return nil }
                return BookHit(entry:entry,source:source,rank:score)
            }
            return Batch(source:source,hits:hits)
        } catch { return Batch(source:source,failure:error.localizedDescription,site:requests?.prepared[source]?.url?.host) }
    }
    static func stream(_ sources:[Source],_ query:String)->AsyncStream<Batch> {
        AsyncStream { continuation in
            let job=Task.detached {
                defer { continuation.finish() }
                let key=query.normalizedTitle
                guard !key.isEmpty else { return }
                let word=query.trimmingCharacters(in:CharacterSet(charactersIn:"《》「」").union(.whitespacesAndNewlines))
                let (cached,pending)=await RecentSearch.shared.prepare(sources.filter(\.searchable),word:word)
                for batch in cached { continuation.yield(batch) }
                guard !Task.isCancelled,!pending.isEmpty else { return }
                var prepared=[Source:URLRequest]()
                // One lane per host. Repeated rules on a slow site never occupy other lanes.
                var lanes=[[Source]](),indices=[String:Int]()
                for source in pending {
                    guard !Task.isCancelled else { return }
                    if source.searchUrl != nil { prepared[source]=try? source.queryRequest(word) }
                    let host=prepared[source]?.url?.host?.lowercased() ?? source.id
                    if let index=indices[host] { lanes[index].append(source) }
                    else { indices[host]=lanes.count;lanes.append([source]) }
                }
                let requests=SearchRequests(prepared)
                await withTaskGroup(of:Void.self) { group in
                    var active=0
                    for lane in lanes {
                        if active==32 { await group.next();active-=1 }
                        guard !Task.isCancelled else { break }
                        active+=1
                        group.addTask {
                            for source in lane {
                                guard !Task.isCancelled else { return }
                                let batch=await lookup(source,word,key,requests:requests)
                                guard !Task.isCancelled else { return }
                                await RecentSearch.shared.save(batch,word:word)
                                continuation.yield(batch)
                            }
                        }
                    }
                }
            }
            continuation.onTermination={ _ in job.cancel() }
        }
    }
}

