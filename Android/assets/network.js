'use strict';
let sources=[],round=0,groups=[],hits=[],keyword='',errors=[],searching=false,done=0,total=0,sourceMode=0,sourceFilter='',switchID=null;
const cooling=new Map(),jobs={},pictures=new Map(),metaCache=new Map();
const norm=t=>String(t||'').normalize('NFKC').toLowerCase().replace(/[（(【\[](?:完结|精校版|连载中|完整版|完本)[)）】\]]$/,'').replace(/[\s《》「」【】\[\]，。·！：、,.!?:\-_\(\)]+/g,'');
function secure(path,base){
 if(!path)return '';try{let u=new URL(String(path).trim().replace(/^http:/i,'https:'),base||undefined);
 if(u.protocol!=='https:'||u.username||u.password||u.port)return '';return u.href}catch{return ''}
}
function normalizeSource(o){
 let s={name:String(o.bookSourceName||o.name||'').trim(),bookSourceUrl:o.bookSourceUrl||'',searchUrl:String(o.searchUrl||''),enabled:o.enabled!==false,limitation:o.limitation||''};
 if(!s.name)return null;
 if(Array.isArray(o.books)){s.books=o.books.filter(b=>b.title&&secure(b.url)).map(b=>({title:String(b.title),author:String(b.author||''),url:secure(b.url),cover:secure(b.cover),intro:String(b.intro||'')}));return s.books.length?s:null}
 for(let type of ['ruleSearch','ruleBookInfo','ruleToc','ruleContent']){
 let v=o[type];if(typeof v==='string'){try{v=JSON.parse(v)}catch{v={}}}s[type]={};
 for(let name of ['bookList','name','author','bookUrl','coverUrl','intro','tocUrl','chapterList','chapterName','chapterUrl','content','nextTocUrl','nextContentUrl'])if(typeof v?.[name]==='string')s[type][name]=v[name].trim()
 }
 const r=s.ruleSearch;
 if(!s.limitation){
 if(!s.searchUrl.includes('{{key}}'))s.limitation='缺少搜索地址或关键词';
 else if(!r.bookList||!r.name||!r.bookUrl)s.limitation='缺少搜索字段';
 else if([s.searchUrl,r.bookList,r.name,r.bookUrl].some(x=>/<js|@js:|java\.|@put:|@get:|@xpath|token=|cookie|authorization|deviceid|apikey|password/i.test(x)))s.limitation='需要动态脚本或专用接口';
 else if(!makeReq(s,'小说'))s.limitation='不支持的请求格式'
 }
 return s
}
const srcID=s=>s.bookSourceUrl||s.name, allowed=s=>s.enabled&&!s.limitation;
const storeSources=()=>save('user-sources.json',JSON.stringify(sources));
async function importSources(text){
 let values=JSON.parse(text.replace(/^\uFEFF/,''));if(!Array.isArray(values))values=[values];
 let batch=values.filter(o=>o&&typeof o==='object').map(normalizeSource).filter(Boolean);
 if(!batch.length)throw Error('没有识别到书源');
 const all=new Map(sources.map(s=>[srcID(s),s]));for(const s of batch)all.set(srcID(s),s);
 sources=Array.from(all.values());await storeSources();sourceMode=0;sourceFilter='';closeSheet();navigate(3);
 toast('已导入或更新 '+batch.length+' 条，启用 '+batch.filter(allowed).length+' 条')
}
function makeReq(s,q){
 try{let [path,conf]=s.searchUrl.split(/,(?=\s*\{\s*["'])/);let opt=conf?JSON.parse(conf):{};
 let value=/^gb/i.test(opt.charset)?ReaderHost.encodeGB(q):encodeURIComponent(q);
 const expand=t=>String(t).replaceAll('{{key}}',value).replaceAll('{{page}}','1').replace(/\{\{\(page-1\)\*\d+\}\}/g,'0');
 path=expand(path);if(path.includes('{{'))return null;
 let url=secure(path,secure(s.bookSourceUrl));if(!url)return null;
 let post='';if(String(opt.method||'').toUpperCase()==='POST'){if(typeof opt.body!=='string')return null;
 post=opt.body.trim().startsWith('{')?expand(opt.body.replaceAll('{{key}}',JSON.stringify(q).slice(1,-1))):expand(opt.body)}
 return {url,post}}catch{return null}
}
async function request(req){
 let domain=new URL(req.url).hostname,old=cooling.get(domain);
 if(req.search&&old&&old.until>Date.now())throw Error(old.msg+'，暂缓重试');
 try{let t=await host(req.search?'search':'get',req);cooling.delete(domain);return t}
 catch(e){if(/握手|证书|域名|超时|连接/.test(e.message)){let failures=(old?.fails||0)+1;
 cooling.set(domain,{msg:e.message,fails:failures,until:/握手|证书/.test(e.message)?Date.now()+90000:failures>=2?Date.now()+60000:0})}throw e}
}
function parse(t){
 t=t.trim().replace(/^\uFEFF/,'');if(/^[\[{]/.test(t))try{return JSON.parse(t)}catch{}
 return new DOMParser().parseFromString(t,'text/html')
}
function plain(t){return String(t||'').replace(/<[^>]{1,800}>/g,'').replaceAll('&nbsp;',' ').trim()}
function select(root,rule){
 if(!root||!rule)return [];
 for(let alt of rule.split('||')){
 let nodes=[root];alt=alt.trim().replace(/^@(css|json):/i,'');
 if(!root.querySelectorAll){
 let keys=alt.replace(/^\$\.?/,'').replace(/\[([*\d]+)\]/g,'.$1').split('.').filter(Boolean);
 for(let key of keys)nodes=nodes.flatMap(n=>key==='*'?Object.values(n||{}):Array.isArray(n)&&!/^\d+$/.test(key)?n.map(i=>i?.[key]):[n?.[key]]).filter(n=>n!=null);
 if(nodes.flat().length)return nodes.flat();continue
 }
 for(let css of alt.split('@').filter(Boolean)){
 let index=css.match(/([.!])(-?\d+)$/);if(index)css=css.slice(0,-index[0].length);
 css=css.replace(/^class\./,'.').replace(/^id\./,'#').replace(/^tag\./,'');
 let match=css.match(/:contains\(([^)]+)\)/);if(match)css=css.replace(match[0],'');
 nodes=nodes.flatMap(node=>{let a=[];try{a=Array.from(css==='children'?node.children:node.querySelectorAll(css||'*'))}catch{}
 if(match)a=a.filter(e=>e.textContent.includes(match[1]));if(index){let at=+index[2];if(at<0)at+=a.length;return a.filter((x,i)=>index[1]==='!'?i!==at:i===at)}return a})
 }
 if(nodes.length)return nodes
 }return []
}
function field(node,spec='',def='text'){
 if(!spec||/@js:|<js|@put:|@get:/i.test(spec))return '';
 for(let item of spec.split('||')){
 let [path,regex,repl]=item.replace(/^@(css|json):/i,'').split('##'),v='';
 if(path.includes('{{')||path.includes('{$'))v=path.replace(/\{\{([^{}]+)\}\}|\{(\$\.[^{}]+)\}/g,(_,a,b)=>field(node,(a||b).replace(/^@@/,'')));
 else if(/^https?:|^\//.test(path))v=path;
 else if(!node.querySelectorAll)v=select(node,path).join(' ');
 else{
 const at=path.lastIndexOf('@');let key=at<0?def:path.slice(at+1),css=at<0?path:path.slice(0,at);
 if(at<0&&/^(text|href|src|html|content|ownText|title|alt|textNodes)$/.test(path)){key=path;css=''}
 let list=css?select(node,css):[node];v=list.map(el=>/^(text|html|ownText|textNodes)$/.test(key)?el.textContent.trim():el.getAttribute(key)||'').filter(Boolean).slice(0,key==='text'?8:1).join('\n')
 }
 if(regex&&regex.length<100&&v.length<4096&&!/[(){}]/.test(regex))try{v=v.replace(new RegExp(regex,'g'),repl||'')}catch{}
 if(v.trim())return v.trim()
 }return ''
}
function rows(doc,base,s,chapter=false){
 let r=chapter?s.ruleToc:s.ruleSearch,rule=r[chapter?'chapterList':'bookList']||'';
 let list=select(doc,rule.replace(/^[-+]/,''));if(!list.length&&doc.data)list=select(doc.data,rule);
 if(rule.startsWith('-'))list.reverse();
 return list.slice(0,chapter?40000:80).map(n=>{
 let title=plain(field(n,r[chapter?'chapterName':'name'])),url=secure(field(n,r[chapter?'chapterUrl':'bookUrl'],'href'),base);
 if(!title||!url)return null;
 return chapter?{title,url}:{title,url,author:plain(field(n,r.author)).replace(/^作者\s*[:：]\s*/,''),intro:plain(field(n,r.intro)),cover:secure(field(n,r.coverUrl,'src'),base)}
 }).filter(Boolean)
}
// Keep three recent queries in memory. The rule itself is the cache key.
const recentQueries=new Map(),usefulSources=new Set(),inflight=new Map();
function clearSearch(){cooling.clear();recentQueries.clear();usefulSources.clear()}
function pendingSearch(req){
 const key=JSON.stringify(req);
 if(!inflight.has(key))inflight.set(key,request({...req,search:true}).finally(()=>inflight.delete(key)));
 return inflight.get(key)
}
async function searchMany(q,valid,receive){
 const cache=recentQueries.get(q)||new Map();
 recentQueries.delete(q);recentQueries.set(q,cache);
 if(recentQueries.size>3)recentQueries.delete(recentQueries.keys().next().value);
 const sites=new Map(),todo=sources.filter(allowed);
 todo.sort((a,b)=>Number(usefulSources.has(b))-Number(usefulSources.has(a)));
 for(const s of todo){
  if(!valid())return;
  const item=cache.get(s);
  if(item&&Date.now()-item.time<180000){receive(s,item.list);continue}
  if(s.books){receive(s,s.books);continue}
  const req=makeReq(s,q);
  if(!req){receive(s,[],'搜索地址无效',s.name);continue}
  const site=new URL(req.url).hostname;
  if(!sites.has(site))sites.set(site,[]);
  sites.get(site).push([s,req])
 }
 const queue=Array.from(sites);
 async function worker(){
  while(queue.length&&valid()){
   const [site,rules]=queue.shift(),shared=new Map();
   for(const [s,req] of rules){
    if(!valid())return;
    let list=[],error='';
    try{
     list=await searchOne(s,q,shared,req);
     if(!valid())return;
     if(list.length)usefulSources.add(s);
     cache.set(s,{list,time:Date.now()})
    }catch(e){
     if(!valid())return;
     error=e.message;
     if(error.includes('握手失败')&&(/^http:\/\//i.test(s.searchUrl)||(!/^https:/i.test(s.searchUrl)&&/^http:/i.test(s.bookSourceUrl))))error='旧 HTTP 书源升级到 HTTPS 时握手失败'
    }
    receive(s,list,error,site)
   }
  }
 }
 await Promise.all(Array.from({length:Math.min(24,queue.length)},worker))
}
async function searchOne(s,q,shared,prepared){
 if(s.books)return s.books;
 let req=prepared||makeReq(s,q);if(!req)throw Error('搜索地址无效');
 let key=JSON.stringify(req);if(!shared.has(key))shared.set(key,pendingSearch(req));
 const t=await shared.get(key);if(!t.trim())throw Error('未收到页面');
 const doc=parse(t),a=rows(doc,req.url,s);
 if(!a.length&&/验证码|安全验证|Just a moment/.test(t))throw Error('网站需要验证');
 return a
}
async function enrich(h){
 if(h.s.books||h.intro&&h.cover&&h.author)return;
 let r=h.s.ruleBookInfo;
 if(!metaCache.has(h.url)){
 metaCache.set(h.url,(async()=>{let doc=parse(await request({url:h.url}));return {
 intro:plain(field(doc,r.intro||'meta[property="og:description"]@content||meta[name=description]@content')),
 cover:secure(field(doc,r.coverUrl||'meta[property="og:image"]@content','src'),h.url),
 author:plain(field(doc,r.author||'meta[name=author]@content'))}})().catch(()=>({})))
 }
 let a=await metaCache.get(h.url);for(let k of ['intro','cover','author'])if(!h[k])h[k]=a[k]||''
}
async function getCover(url){
 if(!url)return '';
 if(!pictures.has(url)){let key='pic'+uid()+'.jpg';pictures.set(url,host('cover',{url,key}).then(()=>key).catch(()=>''))}
 return pictures.get(url)
}
async function remoteList(b){
 let s=b.source,h=b.entry;
 if(s.books)return splitText(await request({url:h.url,book:true}));
 if(!s.ruleToc?.chapterList||!s.ruleContent?.content)throw Error('该书源只能检索，请换源阅读');
 let url=h.url,doc=parse(await request({url})),r=s.ruleToc;
 const path=field(doc,s.ruleBookInfo?.tocUrl,'href');
 if(path){url=secure(path,url);doc=parse(await request({url}))}
 let all=[],seen=new Set(),visited=new Set(),base=new URL(url).origin;
 while(true){
 if(visited.has(url)||visited.size>=80)throw Error('目录分页异常');visited.add(url);
 let count=all.length;
 for(let c of rows(doc,url,s,true)){if(!seen.has(c.url)){seen.add(c.url);all.push(c)}}
 if(count===all.length)throw Error('未取得有效目录，请换源');
 let next=field(doc,r.nextTocUrl,'href');if(!next)break;
 url=secure(next,url);if(!url||new URL(url).origin!==base)throw Error('目录分页地址异常');
 doc=parse(await request({url}))
 }
 return all
}
async function remoteText(b,ch){
 let url=ch.url,r=b.source.ruleContent,first=new URL(url).origin,parts=[],seen=new Set();
 while(true){
 if(!url||new URL(url).origin!==first||seen.has(url)||seen.size>=20)throw Error('章节分页异常');
 seen.add(url);let raw=await request({url}),doc=parse(raw);
 let text='';
 if(doc.querySelectorAll){
 for(let el of doc.querySelectorAll('script,style,iframe,noscript'))el.remove();
 for(let br of doc.querySelectorAll('br'))br.replaceWith('\n');
 const css=r.content.split('##')[0].replace(/@(html|text|textNodes|ownText)$/,'');
 text=select(doc,css).map(el=>{let p=el.querySelectorAll('p');return p.length?Array.from(p,v=>v.textContent.trim()).join('\n'):el.textContent.trim()}).join('\n')
 }else text=plain(field(doc,r.content));
 text=text.replace(/\r\n?/g,'\n').trim();if(!text)throw Error('未提取到正文，请更换来源');
 parts.push(text);let next=field(doc,r.nextContentUrl,'href');if(!next)break;url=secure(next,url)
 }return parts.join('\n')
}
const lists=new Map(),texts=new Map();
async function catalog(b){
 const key=linkFile(b,'toc.json');if(lists.has(key))return lists.get(key);
 const task=(async()=>{
 if(b.kind==='builtin')return JSON.parse(await file('books/'+b.id+'.json'));
 let cache=await readLocal(key);if(cache)return JSON.parse(cache);
 if(!b.source)throw Error('本地书籍文件不存在');let a=await remoteList(b);if(!b.temporary)await save(key,JSON.stringify(a));return a
 })();lists.set(key,task);try{return await task}catch(e){lists.delete(key);throw e}
}
async function chapterText(b,a,i){
 let c=a[i];if(!c)throw Error('没有此章节');if(c.text)return c.text;
 let k=linkFile(b,i+'.txt');if(texts.has(k))return texts.get(k);
 let task=(async()=>{let v=b.temporary?b.bodyCache?.get(k):await readLocal(k);if(v)return v;v=await remoteText(b,c);
 if(b.temporary){if(!b.bodyCache)Object.defineProperty(b,'bodyCache',{value:new Map(),configurable:true});b.bodyCache.set(k,v);if(b.bodyCache.size>6)b.bodyCache.delete(b.bodyCache.keys().next().value)}
 else await save(k,v);return v})();
 texts.set(k,task);try{return await task}finally{texts.delete(k)}
}
function splitText(t){
 let rows=[],title='正文',paragraphs=[],len=0;
 function flush(){if(paragraphs.length){rows.push({title,text:paragraphs.join('\n')});paragraphs=[];len=0}}
 if(/^\s*<(?:html|!doctype)/i.test(t))throw Error('需要 TXT 文本');
 for(let line of t.replace(/^\uFEFF/,'').split(/\r\n?|\n/)){line=line.trim();if(!line)continue;
 if(line.length<80&&/^(第[零一二三四五六七八九十百千万两〇\d]+[部卷回章节篇]|chapter\s+[ivxlcdm\d]+\b)/i.test(line)){flush();title=line;continue}
 for(let i=0;i<line.length;i+=12000){if(len>=12000){flush();title=title.split(' · ')[0]+' · '+(rows.length+1)}let part=line.slice(i,i+12000);paragraphs.push(part);len+=part.length}
 }flush();if(!rows.length)throw Error('未找到可读内容');return rows
}
function purgeTrial(b){lists.delete(linkFile(b,'toc.json'));delete b.bodyCache}

