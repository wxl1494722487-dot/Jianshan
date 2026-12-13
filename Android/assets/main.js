'use strict';
let hero=0,week=0,dayFilter='',localBooks=[],suppress=0,press;
const tabs=[['书架','shelf'],['找书','search'],['统计','stats'],['书源','sources']];
function navigate(n){
 if(tab===1&&+n!==1){round++;searching=false;switchID=null}
 tab=+n;dock.innerHTML=tabs.map(([t,i],k)=>btn('nav:'+k,ic(i)+t,k===tab?'on':'')).join('');
 [shelf,find,statistics,manage][tab]();scrollTo(0,0)
}
actions.nav=n=>{switchID=null;navigate(n)};
swipe(dock,d=>navigate(clamp(tab+d,0,3)));
const progress=b=>b.progress?'已读 '+Math.floor(b.progress*100)+'%':'未读';
function shelf(){
 const a=db.books;hero=clamp(hero,0,Math.max(0,a.length-1));
 app.innerHTML=topbar('书架',ico('layout',db.list?'grid':'list','切换布局')+ico('add','plus','添加书籍'))+(a.length?'<div id="recent"></div>':empty('书架暂无藏书')+btn('nav:1','去找书','primary wide'))+section('全部书籍','<small>'+a.length+' 本</small>')+
 (db.list?a.map(b=>bookRow(b,'read:'+b.id,progress(b),ico('info:'+b.id,'more','管理书籍'))).join(''):'<div class="grid">'+a.map(b=>btn('read:'+b.id,cover(b)+'<b class="cut">'+esc(b.title)+'</b><small class="cut">'+esc(b.progress?progress(b):b.author)+'</small>','tile',b.title)).join('')+'</div>');
 if(a.length){heroView();swipe($('recent'),d=>{hero=(hero+d+a.length)%a.length;heroView()})}
}
function heroView(){
 const b=db.books[hero];$('recent').innerHTML=`<div style="position:relative">${btn('read:'+b.id,`<div class="tag">${b.progress?'最近阅读':'今日书页'}</div><h2 class="cut">${esc(b.title)}</h2><small class="cut">${esc(b.progress?b.lastChapter:b.author)} · ${progress(b)}</small><div class="pill">${b.progress?'继续阅读':'开始阅读'} ${ic('next')}</div>`,'hero')}<div style="position:absolute;bottom:14px;right:15px">${ico('info:'+b.id,'more','书籍管理','glass')}</div></div>`
}
app.addEventListener('pointerdown',e=>{let el=e.target.closest('.tile');if(el)press=setTimeout(()=>{suppress=Date.now()+600;info(el.dataset.a.split(':')[1])},520)});
for(let ev of ['pointerup','pointercancel','pointermove'])app.addEventListener(ev,()=>clearTimeout(press));
app.oncontextmenu=e=>e.preventDefault();
actions.layout=()=>{db.list=!db.list;persist();shelf()};
actions.add=()=>popup('add','添加书籍',row('navfind','从书源找书','search')+row('txt','导入本地 TXT','file')+row('simport','导入 JSON 书源','sources'));
actions.navfind=()=>{closeSheet();navigate(1)};
actions.txt=async()=>{
 let f=JSON.parse(await host('pick',{kind:'txt'})),a=splitText(f.text);
 let b={title:f.name.replace(/\.txt$/i,''),author:'本地书籍',id:uid(),art:2,kind:'local'};
 await save(linkFile(b,'toc.json'),JSON.stringify(a));db.books.unshift(b);persist();closeSheet();hero=0;navigate(0);openBook(b)
};
function info(id){
 const b=bookBy(id);if(!b)return;
 popup('info','书籍管理',bookRow(b,'read:'+id,progress(b)+' · '+(b.source?.name||'本地'))+row('photo:'+id,'更换本地封面','image')+(b.photo?row('restore:'+id,'恢复原封面'):'')+row('switch:'+id,'更换书源','swap')+(b.kind==='net'?row('download:'+id,jobs[id]?'暂停下载':b.offline?'检查离线缓存':'下载全书','download','<small id="dl">'+esc(b.dl||'')+'</small>'):'')+row('remove:'+id,'移出书架','bin')+btn('read:'+id,'开始阅读','primary wide'));
 sheet.dataset.id=id
}
actions.info=info;
actions.photo=async id=>{let b=bookBy(id);b.photo=await host('pick',{kind:'book'+uid()+'.jpg'});persist();closeSheet();navigate(0)};
actions.restore=id=>{delete bookBy(id).photo;persist();closeSheet();navigate(0)};
actions.remove=id=>popup('remove','移出书架？','<p class="sub">移出《'+esc(bookBy(id).title)+'》并清除进度和书签，保留阅读统计。</p><div class="actions">'+btn('dismiss','取消','secondary')+btn('drop:'+id,'移出','primary')+'</div>');
actions.drop=id=>{jobs[id]=false;db.books=db.books.filter(b=>b.id!==id);delete db.marks[id];persist();closeSheet();navigate(0)};
actions.switch=id=>{closeSheet();switchID=id;navigate(1);$('query').value=bookBy(id).title;startSearch()};
actions.download=async id=>{
 if(jobs[id]){jobs[id].stop=true;return}
 let b=bookBy(id),job=jobs[id]={stop:false};b.offline=false;info(id);
 try{let list=await catalog(b),ok=0,failed=0;
 for(let i=0;i<list.length&&!job.stop&&jobs[id];i++){
 try{await chapterText(b,list,i);ok++}catch{failed++}
 b.dl=ok+'/'+list.length+(failed?' · 失败 '+failed:'');if($('dl')&&sheet.dataset.id===id)$('dl').textContent=b.dl;
 if(i%10===0)persist();if(failed>=4&&ok===0)break;await sleep(240)
 }
 b.offline=ok===list.length;toast(b.offline?'全书下载完成':job.stop?'已暂停下载':'部分章节未下载，可重试')
 }finally{delete jobs[id];persist();if(dialog==='info'&&sheet.dataset.id===id)info(id)}
};

function find(){
 app.innerHTML=topbar(switchID?'换源':'找书',switchID?ico('nav:0','close','取消换源'):ico('nav:3','sources','管理书源'))+
 `<div class="inputs">${ic('search')}<input type="search" placeholder="搜书名或作者" autocomplete="off" id="query" enterkeyhint="search" value="${esc(keyword)}">${btn('go','搜索')}</div><div id="results"></div>`;
 $('query').onkeydown=e=>{if(e.key==='Enter')startSearch()};
 $('query').onfocus=()=>{if(!searching)historyUI()};
 $('query').oninput=e=>{if(searching){round++;searching=false}if(!e.target.value){keyword='';historyUI()}};
 if(keyword&&!switchID)renderResults();else historyUI()
}
function historyUI(){
 $('results').innerHTML=(db.history.length?section('最近搜索',btn('clear','清空','sub'))+'<div class="wrap">'+db.history.map(t=>btn('term:'+encodeURIComponent(t),esc(t),'chip')).join('')+'</div>':'')+
 section('从这里开始')+original.map(b=>b.title).map(t=>row('term:'+encodeURIComponent(t),t,'search')).join('')
}
actions.clear=()=>{db.history=[];persist();historyUI()};
actions.term=t=>{$('query').value=decodeURIComponent(t);startSearch()};
actions.go=()=>startSearch();
actions.stop=()=>{round++;searching=false;renderResults()};
actions.retry=()=>{cooling.clear();startSearch()};
let updateQueued=false;
function drawSoon(){if(updateQueued)return;updateQueued=true;setTimeout(()=>{updateQueued=false;if(tab===1&&keyword&&document.activeElement!==$('query'))renderResults()},160)}
async function startSearch(){
 let q=$('query').value.trim().replace(/^《|》$/g,''),key=norm(q);if(!key)return;
 $('query').blur();keyword=q;db.history=[q,...db.history.filter(t=>norm(t)!==key)].slice(0,20);persist();
 let version=++round;searching=true;groups=[];hits=[];errors=[];done=0;
 let todo=sources.filter(allowed),shared=new Map(),seen=new Set();total=todo.length;
 localBooks=switchID?[]:db.books.filter(b=>norm(b.title).includes(key)||norm(b.author)===key);
 renderResults();
 async function worker(){
 while(todo.length&&round===version){
 const s=todo.shift();
 try{
 let list=await searchOne(s,q,shared);if(round!==version)return;
 for(let b of list){
 const name=norm(b.title),rank=name===key?100:norm(b.author)===key?85:name.startsWith(key)?70:name.includes(key)?60:0;
 if(!rank||seen.has(b.url)||switchID&&bookBy(switchID)?.entry?.url===b.url)continue;
 seen.add(b.url);hits.push({...b,s,rank,code:uid(),key:name,art:5})
 }
 }catch(e){if(version!==round)return;errors.push(s.name+' · '+e.message)}
 done++;drawSoon()
 }}
 await Promise.all(Array.from({length:6},worker));if(version===round){searching=false;drawSoon()}
}
function renderResults(){
 if(!$('results'))return;let key=norm(keyword),exact=localBooks.some(b=>norm(b.title)===key)||hits.some(h=>h.rank===100);
 let groupMap=new Map();
 for(let h of hits.filter(b=>!exact||b.rank===100)){
 if(!groupMap.has(h.key))groupMap.set(h.key,[]);groupMap.get(h.key).push(h)
 }
 const score=h=>(h.s.ruleContent?.content||h.s.books?4:0)+(h.cover?1:0)+(h.intro?1:0);
 groups=Array.from(groupMap.values()).map(g=>g.sort((a,b)=>score(b)-score(a))).sort((a,b)=>b[0].rank-a[0].rank||a[0].title.length-b[0].title.length);
 let locals=localBooks.filter(b=>!exact||norm(b.title)===key);
 $('results').innerHTML=`<div class="flex space"><small>${searching?'正在检索':'已查'} ${total ? done+' / '+total+' 个书源' : '本地书架'}</small>${searching?btn('stop','停止','tint'):''}</div>`+
 locals.map(b=>bookRow(b,'read:'+b.id,'已在书架')).join('')+
 groups.slice(0,100).map(g=>{const h=g[0];return btn('detail:'+h.code,`<div id="c${h.code}">${cover(h,78)}</div><div class="grow"><h3 class="cut">${esc(h.title)}</h3><small id="a${h.code}">${esc(h.author||'作者未提供')}</small><div class="sub clamp" id="i${h.code}">${esc(h.intro||'暂无简介')}</div><small class="tint">${g.length>1?g.length+' 个来源 · 选择版本':esc(h.s.name)}</small></div>`,'rowbook wide')}).join('')+
 (!searching&&!groups.length&&!locals.length?empty(!total?'请先启用书源':errors.length===total?'未能连接到书源':'没有找到匹配的书籍'):'')+
 (errors.length?`<details class="sub" style="margin-top:20px"><summary>未能检索 · ${errors.length}</summary>${errors.map(t=>'<p>'+esc(t)+'</p>').join('')}${btn('retry','重试全部','chip')}</details>`:'');
 for(let g of groups.slice(0,12))loadMeta(g[0])
}
async function loadMeta(h){
 if(h.loadingMeta)return;h.loadingMeta=true;
 try{await enrich(h);if(!h.autoPhoto)h.autoPhoto=await getCover(h.cover);
 if($('c'+h.code)){$('c'+h.code).innerHTML=cover(h,78);$('i'+h.code).textContent=h.intro||'暂无简介';$('a'+h.code).textContent=h.author||'作者未提供'}
 if(dialog==='detail'&&sheet.dataset.hit===h.code){$('preview').innerHTML=cover(h,94);$('summary').textContent=h.intro||'该来源未提供简介'}
 }catch{}finally{h.loadingMeta=false}
}
function detail(code){
 const h=hits.find(b=>b.code===code);if(!h)return;
 const g=hits.filter(t=>t.key===h.key),saved=db.books.find(b=>b.entry?.url===h.url);
 const opts=g.length<2?'':section('选择来源','<small>'+g.length+' 个版本</small>')+g.map(v=>row('detail:'+v.code,v.s.name,'',v===h?ic('check'):esc(v.author))).join('');
 popup('detail','书籍详情',`<div class="flex" style="gap:18px;padding:12px 0 22px"><div id="preview">${cover(h,94)}</div><div class="grow"><h2>${esc(h.title)}</h2><p class="sub">${esc(h.author)}</p><small class="tint">${esc(h.s.name)}</small></div></div><h3>内容简介</h3><p id="summary" class="intro">${esc(h.intro||'正在补全简介…')}</p>${opts}<div class="actions">${switchID?btn('replace:'+code,'试读并换源','primary'):saved?btn('read:'+saved.id,'开始阅读','primary'):btn('put:'+code,'加入书架','secondary')+btn('put:'+code+':open','加入并阅读','primary')}</div>`);
 sheet.dataset.hit=code;loadMeta(h)
}
actions.detail=detail;
function edition(h){
 let {title,author,intro,cover,url}=h;
 return {title,author,entry:{title,author,intro,cover,url},source:h.s.books?{books:true,name:h.s.name}:h.s,kind:'net',autoPhoto:h.autoPhoto,art:5}
}
actions.put=(code,open)=>{
 let h=hits.find(x=>x.code===code);if(!h)return;
 let b=db.books.find(b=>b.entry?.url===h.url);if(!b){b={id:uid(),...edition(h)};db.books.unshift(b);persist();hero=0;
 if(!b.autoPhoto)getCover(h.cover).then(url=>{if(url){b.autoPhoto=url;persist()}})}
 if(open){closeSheet();openBook(b)}else{detail(code);toast('已加入书架')}
};
actions.replace=async code=>{
 let b=bookBy(switchID),h=hits.find(v=>v.code===code);if(!b||!h||jobs[b.id])return toast('请先暂停下载');
 const next={...b,...edition(h),ed:uid(),offset:0,dl:'',offline:false};
 toast('正在检查目录和正文…');let a=await catalog(next),n=a.findIndex(c=>c.title===b.lastChapter);next.chapter=n>=0?n:clamp(b.chapter||0,0,a.length-1);
 await chapterText(next,a,next.chapter);if(switchID!==b.id||dialog!=='detail'||sheet.dataset.hit!==code)return;
 next.lastChapter=a[next.chapter].title;Object.assign(b,next);persist();switchID=null;closeSheet();navigate(0);toast('换源成功')
};

function manage(){
 app.innerHTML=topbar('书源','')+
 `<div class="flex">${btn('simport',ic('file')+'导入文件','primary grow')}${btn('surl',ic('link')+'导入链接','secondary grow')}</div>`+
 '<p class="sub" style="margin:14px 0">默认仅搜索本地书架。请仅导入可信且获准使用的书源。搜索词会发送至所有已启用的网站，实际结果取决于站点响应和规则兼容性。</p><div id="seg" class="seg"></div>'+
 `<div class="inputs">${ic('search')}<input id="filter" type="search" placeholder="筛选书源" value="${esc(sourceFilter)}"></div><div id="slist"></div>`;
 $('filter').oninput=e=>{sourceFilter=e.target.value;sourceRows()};sourceRows()
}
function sourceRows(){
 let list=sources.map((s,i)=>({s,i})).filter(({s})=>(!sourceMode||(sourceMode===1?allowed(s):s.limitation))&&s.name.includes(sourceFilter));
 $('seg').innerHTML=['全部 '+sources.length,'启用 '+sources.filter(allowed).length,'受限 '+sources.filter(s=>s.limitation).length].map((t,i)=>btn('smode:'+i,t,i===sourceMode?'on':'')).join('');
 $('slist').innerHTML=list.map(({s,i})=>`<div class="line source">${btn('sinfo:'+i,`<div class="cut">${esc(s.name)}</div><small>${esc(s.limitation||(s.books?'本地书目':s.ruleContent.content&&s.ruleToc.chapterList?'可检索 · 含正文规则':'仅检索'))}</small>`,'grow')}<input type="checkbox" aria-label="启用书源" data-index="${i}" ${allowed(s)?'checked':''} ${s.limitation?'disabled':''}></div>`).join('')||empty('没有匹配的书源');
 $('slist').onchange=e=>{let y=scrollY;sources[+e.target.dataset.index].enabled=e.target.checked;storeSources().catch(handle);sourceRows();scrollTo(0,y)}
}
actions.smode=i=>{sourceMode=+i;sourceRows()};
actions.sinfo=i=>{let s=sources[i];popup('sinfo',esc(s.name),'<p class="sub" style="overflow-wrap:anywhere">'+esc(s.bookSourceUrl||'TXT 书目')+'</p>'+row('dels:'+i,'移除此书源','bin'))};
actions.dels=async i=>{sources.splice(i,1);await storeSources();closeSheet();sourceRows()};
actions.simport=async()=>{let f=JSON.parse(await host('pick',{kind:'json'}));await importSources(f.text)};
actions.surl=()=>popup('url','导入链接','<div class="inputs"><input id="sourceUrl" type="text" placeholder="https://…"></div>'+btn('link','导入','primary wide'));
actions.link=async()=>{let url=$('sourceUrl').value.trim();if(!url.startsWith('https://')||!secure(url))throw Error('请使用 HTTPS 链接');await importSources(await request({url,book:true}))};
const dateID=d=>[d.getFullYear(),d.getMonth()+1,d.getDate()].join('-');
function duration(ms){let min=Math.floor(ms/60000);return min>59?Math.floor(min/60)+' 小时 '+min%60+' 分钟':min?min+' 分钟':Math.floor(ms/1000)+' 秒'}
function statistics(){
 let t=new Date();t.setHours(12,0,0,0);t.setDate(t.getDate()-(t.getDay()+6)%7+week*7);
 const all=Object.values(db.days),sum=d=>Object.values(d||{}).reduce((a,v)=>a+v.ms,0);
 let days=Array.from({length:7},(_,i)=>{let x=new Date(t);x.setDate(x.getDate()+i);let id=dateID(x);return {id,date:x.getDate(),label:x.getMonth()+1+'月'+x.getDate()+'日',ms:sum(db.days[id])}});
 let max=Math.max(...days.map(d=>d.ms),1),books={},time=0;
 for(let d of days.filter(d=>!dayFilter||d.id===dayFilter)){time+=d.ms;for(let [id,item] of Object.entries(db.days[d.id]||{})){if(!books[id])books[id]={...item,ms:0};books[id].ms+=item.ms}}
 let period=dayFilter?days.find(x=>x.id===dayFilter).label:week===0?'本周':days[0].label+' 至 '+days[6].label;
 app.innerHTML=topbar('阅读统计',btn('week:0','本周','chip'))+`<div class="block" id="chart"><div class="flex space">${ico('week:-1','back','上一周')}<b>${period}</b>${week<0?ico('week:1','next','下一周'):'<span style="width:44px"></span>'}</div><div class="numbers">${duration(time)}</div><small>读过 ${Object.keys(books).length} 本书</small><div class="chart">${days.map((d,i)=>btn('day:'+d.id,`<span>${d.ms>=60000?Math.floor(d.ms/60000)+'分':d.ms?Math.floor(d.ms/1000)+'秒':''}</span><i style="height:${104*d.ms/max}px"></i>${'一二三四五六日'[i]}`,' '+(d.id===(dayFilter||dateID(new Date()))?'on':''))).join('')}</div></div><div class="block flex space"><div><small>累计阅读</small><h2>${duration(all.reduce((a,d)=>a+sum(d),0))}</h2></div><div><small>阅读天数</small><h2>${all.length} 天</h2></div></div>`+section('读过的书')+
 (Object.entries(books).sort((a,b)=>b[1].ms-a[1].ms).map(([k,v])=>bookRow(bookBy(k)||v,'read:'+k,duration(v.ms))).join('')||empty('翻开一本书，开始记录阅读时光'));
 swipe($('chart'),d=>actions.week(d))
}
actions.week=d=>{week=+d?Math.min(0,week+Number(d)):0;dayFilter='';statistics()};
actions.day=d=>{dayFilter=dayFilter===d?'':d;statistics()};
async function init(){
 sources=JSON.parse((await readLocal('user-sources.json'))||'[]').map(normalizeSource).filter(Boolean);
 navigate(0)
}
init().catch(e=>{app.textContent='载入失败，请重新打开。'+e.message});

