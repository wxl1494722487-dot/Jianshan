'use strict';
let folded=true,hero=0,week=0,dayFilter='',localBooks=[],suppress=0,press;
const tabs=[['书架','shelf',0],['统计','stats',2],['奖项','trophy',4]];
let sourceReturn=0;
function navigate(n){
 n=+n;
 if(n===3)sourceReturn=tab===1?1:0;
 if(n===0&&tab!==0)folded=true;
 if(tab===1&&n!==1){round++;searching=false;switchID=null}
 app.classList.remove('collapsed');document.body.classList.remove('onShelf','awards');tab=n;
 if(!current&&(n!==0||!db.books.length))ReaderHost.theme(isDark()?'#11191e':'#ffffff',isDark());
 dock.hidden=n===1||n===3;
 dock.innerHTML=dock.hidden?'':tabs.map(([t,i,k])=>btn('nav:'+k,ic(i)+t,k===tab?'on':'')).join('');
 [shelf,find,statistics,manage,awards][tab]();scrollTo(0,0)
}
actions.nav=n=>{closeSheet();switchID=null;navigate(n)};
swipe(dock,d=>navigate(tabs[clamp(tabs.findIndex(t=>t[2]===tab)+(d>0?1:-1),0,tabs.length-1)][2]));
const schemeQuery=matchMedia('(prefers-color-scheme: dark)');
function isDark(){
 return pref.mode==='night'||(pref.mode!=='day'&&(ReaderHost.systemDark?.()??schemeQuery.matches))
}
// Paint a continuous color across the WebView and any exposed window behind the cutout.
function shelfTint(aura){
 const style=document.body.style;
 if(aura)style.setProperty('--aura',aura);
 const color=style.getPropertyValue('--aura')||'#509e9c',dark=isDark();
 const rgb=color[0]==='#'?color.slice(1).match(/../g).map(s=>parseInt(s,16)):color.match(/[0-9]+/g).map(Number);
 const base=dark?[11,21,29]:[255,255,255],weight=dark ? .20 : .32;
 const sky='#'+base.map((v,i)=>Math.round(v+(rgb[i]-v)*weight).toString(16).padStart(2,'0')).join('');
 style.setProperty('--sky',sky);
 if(ReaderHost.shelfTheme)ReaderHost.shelfTheme(sky,dark);
 else ReaderHost.theme(sky,dark)
}
function appTheme(){
 const dark=isDark();
 if(pref.theme!==4)pref.dayPaper=pref.theme;
 // The shelf follows the app. Only the reader uses a manual night/day choice.
 pref.theme=(pref.readerNight??dark)?4:(pref.dayPaper||0);
 if(current){appearance();if(!menu.hidden)showMenu(true);return}
 document.body.classList.toggle('night',dark);
 if(document.body.classList.contains('onShelf'))shelfTint();
 else ReaderHost.theme(dark?'#11191e':'#ffffff',dark)
}
function systemChanged(){if(!pref.mode||pref.mode==='system')appTheme()}
schemeQuery.addEventListener?.('change',systemChanged);
const modes={system:'跟随系统',day:'日间',night:'夜间'};
actions.more=()=>popup('more','书架设置',row('nav:3','书源管理','sources')+row('skin','外观','moon','<small>'+modes[pref.mode||'system']+'</small>'+ic('next'))+row('layout',db.list?'切换为网格':'切换为列表',db.list?'grid':'list'));
actions.skin=()=>popup('skin','外观',Object.entries(modes).map(([key,title])=>row('mode:'+key,title,key==='night'?'moon':key==='day'?'sun':'clock',(pref.mode||'system')===key?ic('check'):'<span></span>')).join(''));
actions.mode=mode=>{pref.mode=mode;delete pref.readerNight;appTheme();persist();closeSheet()};
const progress=b=>b.progress?'已读 '+Math.floor(b.progress*100)+'%':'未读';
function shelf(){
 app.classList.remove('collapsed');app.ontouchstart=app.ontouchmove=app.ontouchend=app.ontouchcancel=null;
 const a=db.books;hero=clamp(hero,0,Math.max(0,a.length-1));
 app.innerHTML=topbar('书架',ico('nav:1','search','找书')+'<div class="island glass">'+ico('add','plus','添加书籍')+ico('more','more','书架设置')+'</div>')+(a.length?'':empty('书架还是空的')+btn('txt','导入本地 TXT','primary wide')+row('simport','导入书源','sources'));
 if(!a.length)return;
 const control=btn('fold',ic('shelf')+'全部藏书 <small>'+a.length+'</small>'+ic('next'),'foldButton');
 app.innerHTML+=(folded?'<div id="recent"></div><div class="bottomFold">'+control+'</div>':'<div class="foldTop">'+control+'</div>'+
 (db.list?a.map(b=>bookRow(b,'read:'+b.id,progress(b),ico('info:'+b.id,'more','管理书籍'))).join(''):'<div class="grid">'+a.map(b=>btn('read:'+b.id,cover(b)+awardBadge(b)+'<b class="cut">'+esc(b.title)+'</b><small class="cut">'+esc(b.progress?progress(b):b.author)+'</small>','tile',b.title)).join('')+'</div>'));
 document.body.classList.add('onShelf');shelfTint();
 app.classList.toggle('collapsed',folded);
 if(folded){heroView();wireRail()}
 else {
  let start;
  app.ontouchstart=e=>{start=tab===0&&scrollY<=1&&e.touches.length===1?e.touches[0]:null};
  app.ontouchmove=e=>{
   if(!start)return;
   const dy=e.touches[0].clientY-start.clientY,dx=Math.abs(e.touches[0].clientX-start.clientX);
   if(dy< -8 || scrollY>1){start=null;return}
   if(dy>5&&dy>dx*1.12&&e.cancelable)e.preventDefault();
   if(dy>48&&dy>dx*1.12){start=null;clearTimeout(press);actions.fold()}
  };
  app.ontouchend=app.ontouchcancel=()=>{start=null}
 }
}
actions.fold=()=>{folded=!folded;shelf();scrollTo(0,0)};
const railBooks=()=>db.books;
const colors=new Map();
function pigment(data){
 const bins=Array.from({length:24},()=>[0,0,0,0]);
 for(let i=0;i<data.length;i+=4){
  const r=data[i],g=data[i+1],b=data[i+2],hi=Math.max(r,g,b),c=hi-Math.min(r,g,b);
  if(data[i+3]<=185||hi<=36||c<=15)continue;
  const hue=hi===r?(g-b)/c:hi===g?2+(b-r)/c:4+(r-g)/c;
  const bin=bins[Math.round(hue*4+24)%24];bin[0]+=r*c;bin[1]+=g*c;bin[2]+=b*c;bin[3]+=c
 }
 const best=bins.map((bin,i)=>bin.map((v,j)=>v+.45*(bins[(i+23)%24][j]+bins[(i+1)%24][j]))).sort((a,b)=>b[3]-a[3])[0];
 if(best[3]<240)return null;
 const rgb=best.slice(0,3).map(v=>v/best[3]),lo=Math.min(...rgb),range=Math.max(35,Math.max(...rgb)-lo);
 return 'rgb('+rgb.map(v=>Math.round(90+130*(v-lo)/range)).join(',')+')'
}
const pigmentJobs=new Map();
function prepareColor(b){
 const key=b.photo||b.autoPhoto;
 const fallback=['#749aaa','#267597','#ce9146','#c36151','#7a9abc','#d98e49','#509e9c','#e45b41','#ea7ca2','#537ad4'][b.art||1];
 if(!key)return Promise.resolve(fallback);
 if(colors.has(key))return Promise.resolve(colors.get(key));
 if(!pigmentJobs.has(key)){
  const img=new Image();img.decoding='async';img.src=localImg(key);
  const job=img.decode().then(()=>{
   const canvas=document.createElement('canvas');canvas.width=canvas.height=36;
   const ctx=canvas.getContext('2d');ctx.drawImage(img,0,0,36,36);
   const color=pigment(ctx.getImageData(0,0,36,36).data)||fallback;
   if(colors.size>=128)colors.delete(colors.keys().next().value);
   colors.set(key,color);return color
  }).catch(()=>fallback).finally(()=>pigmentJobs.delete(key));
  pigmentJobs.set(key,job)
 }
 return pigmentJobs.get(key)
}
function positionBooks(rail,fraction,animate){
 for(const tile of rail.children){
  const x=+tile.dataset.slot+fraction,f=Math.min(1,Math.abs(x));
  const tilt=clamp(x,-1,1)*-24;
  tile.style.transition=animate?'transform 245ms cubic-bezier(.22,.75,.24,1),opacity 210ms':'none';
  tile.style.zIndex=String(100-Math.round(Math.abs(x)*30));
  tile.style.opacity=String(1-.28*f);
  tile.style.transform='translate3d(calc(-50% + '+x+' * (var(--width) + 12px)),calc(-50% + '+(6*f)+'px),0) scale('+(1-.2*f)+') rotateY('+tilt+'deg)'
 }
}
function heroView(direction=0){
 const a=railBooks();hero=clamp(hero,0,a.length-1);
 const b=a[hero],slot=d=>a[(hero+d+a.length)%a.length];
 const root=$('recent');
 if(!direction)root.innerHTML='<div class="rail"></div><div class="caption"></div>';
 const rail=root.firstElementChild;
 // Preserve four of five composited covers, recycling only the one beyond the edge.
 for(const tile of [...rail.children]){
  const d=+tile.dataset.slot-direction;
  if(Math.abs(d)>2)tile.remove();
  else{tile.dataset.slot=d;tile.dataset.a=d?'rail:'+d:'read:'+b.id}
 }
 for(const d of a.length>1?[0,1,-1,2,-2]:[0]){
  const item=slot(d);
  if(!rail.querySelector('[data-slot="'+d+'"]')){
   rail.insertAdjacentHTML('beforeend',btn(d?'rail:'+d:'read:'+b.id,cover(item),'volume',item.title));
   rail.lastElementChild.dataset.slot=d
  }
  const key=item.photo||item.autoPhoto;
  prepareColor(item).then(color=>{
   if(!d&&!current&&root.isConnected&&tab===0&&db.books[hero]===item&&(item.photo||item.autoPhoto)===key)
    shelfTint(color)
  })
 }
 positionBooks(rail,0,!!direction);
 const teaser=awardTeaser(b);
 const percent=clamp((Number(b.progress)||0)*100,0,100);
 root.classList.toggle('withAwards',db.awards?.some(g=>Object.keys(g.entries).length)??false);
 root.lastElementChild.innerHTML=`<div class="heroTitle"><h2 class="cut">${esc(b.title)}</h2>
 <svg class="readRing" viewBox="0 0 20 20" role="img" aria-label="已读 ${Math.floor(percent)}%"><circle cx="10" cy="10" r="8" opacity=".16"/><circle cx="10" cy="10" r="8" pathLength="100" stroke-dasharray="${percent} 100" transform="rotate(-90 10 10)"/></svg></div>${teaser}
 <div class="flex">${btn('read:'+b.id,ic('book')+(b.progress?'继续阅读':'开始阅读'),'glass pill')}${ico('info:'+b.id,'more','书籍管理','glass')}</div>
 <div class="dots">${a.length>9?(hero+1)+' / '+a.length:a.map((_,i)=>'<i class="'+(hero===i?'active':'')+'"></i>').join('')}</div>`
}
actions.rail=d=>{const n=railBooks().length;if(n<2)return;const step=Math.sign(+d);hero=(hero+step+n)%n;heroView(step)};
function wireRail(){
 const el=app,rail=el.querySelector('.rail');let start,step=1,frame=0,fraction=0;
 el.ontouchstart=e=>{
  start=tab===0&&folded&&e.touches.length===1?e.touches[0]:null;
  if(start)step=rail.firstElementChild.offsetWidth+12
 };
 el.ontouchmove=e=>{
  if(!start)return;const p=e.touches[0],dx=p.clientX-start.clientX;
  const dy=p.clientY-start.clientY;
  if(dy< -38&&-dy>Math.abs(dx)*1.12){if(e.cancelable)e.preventDefault();start=null;cancelAnimationFrame(frame);actions.fold();return}
  if(e.target.closest('.rail')&&Math.abs(dx)>Math.abs(dy)&&db.books.length>1){
   fraction=clamp(dx/step,-1,1);
   if(!frame)frame=requestAnimationFrame(()=>{frame=0;positionBooks(rail,fraction,false)})
  }
 };
 function finish(e){
  if(!start)return;
  const p=e.changedTouches[0],dx=p.clientX-start.clientX,dy=p.clientY-start.clientY;
  start=null;cancelAnimationFrame(frame);frame=0;
  if(e.type==='touchend'&&dy< -38&&-dy>Math.abs(dx)*1.12){if(e.cancelable)e.preventDefault();actions.fold();return}
  if(e.type==='touchend'&&e.target.closest('.rail')&&Math.abs(dx)>36&&Math.abs(dx)>Math.abs(dy)){
    if(e.cancelable)e.preventDefault();
    actions.rail(dx<0?1:-1);
  }else positionBooks(rail,0,true)
 }
 el.ontouchend=el.ontouchcancel=finish
}
app.addEventListener('pointerdown',e=>{let el=e.target.closest('.tile');if(el)press=setTimeout(()=>{suppress=Date.now()+600;info(el.dataset.a.split(':')[1])},520)});
for(let ev of ['pointerup','pointercancel','pointermove'])app.addEventListener(ev,()=>clearTimeout(press));
app.oncontextmenu=e=>e.preventDefault();
actions.layout=()=>{closeSheet();folded=false;db.list=!db.list;persist();shelf()};
actions.add=()=>popup('add','添加书籍',row('navfind','从书源找书','search')+row('txt','导入本地 TXT','file')+row('simport','导入 JSON 书源','sources'));
actions.navfind=()=>{closeSheet();navigate(1)};
actions.txt=async()=>{
 let f=JSON.parse(await host('pick',{kind:'txt'})),a=splitText(f.text);
 let b={title:f.name.replace(/\.txt$/i,''),author:'本地书籍',id:uid(),art:2,kind:'local'};
 await save(linkFile(b,'toc.json'),JSON.stringify(a));db.books.unshift(b);persist();closeSheet();hero=0;navigate(0);openBook(b)
};
function bookPage(key,b,source,versions,content,actionsHTML){
 const heading=esc(b.title),by=esc(b.author);
 const sourceLabel=ic('sources')+'<span class="cut">'+esc(b.s?.name||b.source?.name||'本地藏书')+'</span>';
 const toggle=source?btn(source,sourceLabel+'<span>· '+versions+'</span>'+ic('next'),'edition glass'):'<div class="edition glass">'+sourceLabel+'</div>';
 const body='<div class="bookScroll"><div class="landscape"><div id="preview">'+cover(b)+'</div></div>'+
 '<h2>'+heading+'</h2><p id="byline">'+by+'</p>'+toggle+'<div class="bookContent">'+content+'</div></div>';
 dialog=key;meter();$('toast').hidden=true;
 sheet.className='bookPage';sheet.innerHTML=body+'<div class="bookActions">'+actionsHTML+'</div>'+ico('dismiss','close','关闭详情','glass closePage');
 overlay.hidden=false;document.body.style.overflow='hidden';sheet.scrollTop=0
}
function synopsis(text){return '<h3>内容简介</h3><p class="intro" id="summary">'+esc(text)+'</p>'}
const bookButton=(id,label,icon,primary=false)=>btn(id,ic(icon)+label,primary?'primary':'glass pill');
function savedPage(b,reading){
 const trial=b.temporary;
 let body=trial?'':'<div class="flex space meta"><span>'+ic('book')+progress(b)+'</span><span>'+ic('mark')+(db.marks[b.id]?.length||0)+' 个书签</span></div>';
 if(!trial&&b.kind==='net')body+=row('download:'+b.id,jobs[b.id]?'暂停下载':b.offline?'检查离线缓存':'下载全书','download','<small id="dl">'+esc(b.dl||'')+'</small>');
 if(!trial)body+=awardDetails(b);
 if(b.entry?.intro)body+=synopsis(b.entry.intro);
 if(!reading)body+=row('remove:'+b.id,'移出书架','bin');
 const left=trial?bookButton('keep','加入书架','plus'):bookButton('coverOptions:'+b.id,'更换封面','image');
 const right=reading?bookButton('dismiss','返回阅读','book',true):bookButton('read:'+b.id,b.progress?'继续阅读':'开始阅读','book',true);
 bookPage(reading?'bookDetails':'info',b,reading?'alternatives':'switch:'+b.id,'换源',body,left+right);
 sheet.dataset.id=b.id
}
actions.coverOptions=id=>popup('cover','更换封面',
 row('photo:'+id,'从相册选取','image')+row('sourceCovers:'+id,'从其他书源选择','book')+
 row('photo:'+id+':file','从文件中选取','file')+(bookBy(id).photo?row('restore:'+id,'恢复原封面'):''));
function info(id){const b=bookBy(id);if(b)savedPage(b,false)}
actions.info=info;
function applyCover(b,key){
 if(key)b.photo=key;else delete b.photo;
 persist();closeSheet();
 if(!current)navigate(0);
 savedPage(b,!!current);toast(key?'封面已更新':'已恢复原封面')
}
actions.photo=async(id,format='album')=>{
 const b=bookBy(id),button=sheet.querySelector('[data-a^="photo:"]');
 const key=await host('pick',{kind:'book'+uid()+'.jpg',format});
 if(key&&button?.isConnected&&dialog==='cover'&&b===bookBy(id))applyCover(b,key)
};
actions.restore=id=>applyCover(bookBy(id),null);
let coverSession;
function clearCoverSession(){
 if(!coverSession)return;
 for(const key of coverSession.keys)host('erase',{key}).catch(()=>{});
 coverSession=null
}
actions.useCover=i=>{
 const session=coverSession;
 if(!session||dialog!=='sourceCovers'||bookBy(session.book.id)!==session.book)return;
 const key=session.keys[+i];if(!key)return;
 session.keys.splice(+i,1);applyCover(session.book,key)
};
actions.sourceCovers=async(id,retry)=>{
 const b=bookBy(id);if(!b)return;
 clearCoverSession();if(retry)clearSearch();
 popup('sourceCovers','其他书源的封面','<h3 class="cut">《'+esc(b.title)+'》</h3><p class="sub">轻点封面即可替换，正文书源和进度保持不变。</p><div id="coverGrid"></div><p id="coverState" class="sub" role="status">正在查找封面…</p>');
 const session=coverSession={book:b,keys:[]},grid=$('coverGrid'),status=$('coverState');
 const valid=()=>session===coverSession&&dialog==='sourceCovers'&&grid.isConnected;
 const queue=[],seen=new Set([secure(b.entry?.cover)]),titles=new Set();
 let active=0,done=false;
 async function load(h){
  if(!h.cover)await enrich(h);
  const url=secure(h.cover);
  if(!valid()||!url||seen.has(url))return;
  seen.add(url);
  const key='book'+uid()+'.jpg';
  if(await host('cover',{url,key})!==key)return;
  if(!valid()||session.keys.length>=30){await host('erase',{key});return}
  const i=session.keys.push(key)-1;
  grid.insertAdjacentHTML('beforeend',btn('useCover:'+i,'<img src="'+esc(localImg(key))+'" alt=""><b class="cut">'+esc(h.s.name)+'</b><small class="cut">'+esc(h.author||'作者未知')+'</small>'))
 }
 function pump(){
  if(!valid())return;
  while(active<5&&queue.length&&session.keys.length<30){
   active++;load(queue.shift()).catch(()=>{}).finally(()=>{active--;pump()})
  }
  if(!active&&(done||session.keys.length>=30)){
   if(session.keys.length)status.textContent='';
   else if(!sources.some(allowed))status.textContent='请先导入并启用书源，或从相册中选取。';
   else status.innerHTML='没有找到其他可用封面。'+btn('sourceCovers:'+id+':retry','重新查找','chip')
  }
 }
 await searchMany(b.title,()=>valid()&&session.keys.length<30,(s,hits)=>{
  if(!valid())return;
  for(const h of hits){
   if(norm(h.title)!==norm(b.title)||h.url===b.entry?.url||titles.has(h.url))continue;
   titles.add(h.url);queue.push({...h,s})
  }
  pump()
 });
 done=true;pump()
};
actions.remove=id=>popup('remove','移出书架？','<p class="sub">移出《'+esc(bookBy(id).title)+'》并清除进度和书签，保留阅读统计。</p><div class="actions">'+btn('dismiss','取消','secondary')+btn('drop:'+id,'移出','primary')+'</div>');
actions.drop=id=>{jobs[id]=false;db.books=db.books.filter(b=>b.id!==id);delete db.marks[id];persist();closeSheet();navigate(0)};
actions.switch=id=>{closeSheet();switchID=id;navigate(1);$('query').value=bookBy(id).title;startSearch()};
actions.download=async id=>{
 if(jobs[id]){jobs[id].stop=true;return}
 let b=bookBy(id),job=jobs[id]={stop:false};b.offline=false;if(current?.id===id)readingDetail();else info(id);
 try{let list=await catalog(b),ok=0,failed=0;
 for(let i=0;i<list.length&&!job.stop&&jobs[id];i++){
 try{await chapterText(b,list,i);ok++}catch{failed++}
 b.dl=ok+'/'+list.length+(failed?' · 失败 '+failed:'');if($('dl')&&sheet.dataset.id===id)$('dl').textContent=b.dl;
 if(i%10===0)persist();if(failed>=4&&ok===0)break;await sleep(240)
 }
 b.offline=ok===list.length;toast(b.offline?'全书下载完成':job.stop?'已暂停下载':'部分章节未下载，可重试')
 }finally{delete jobs[id];persist();if(dialog==='info'&&sheet.dataset.id===id)info(id);if(dialog==='bookDetails'&&current?.id===id)readingDetail()}
};

function find(){
 app.innerHTML=topbar(switchID?'换源':'找书',switchID?ico('nav:0','close','取消换源'):ico('nav:3','sources','管理书源')+ico('nav:0','close','返回书架'))+
 `<div class="inputs">${ic('search')}<input type="search" placeholder="搜书名或作者" autocomplete="off" id="query" enterkeyhint="search" value="${esc(keyword)}">${btn('go','搜索')}</div><div id="results"></div>`;
 $('query').onkeydown=e=>{if(e.key==='Enter')startSearch()};
 $('query').onfocus=()=>{if(!searching)historyUI()};
 $('query').oninput=e=>{if(searching){round++;searching=false}if(!e.target.value){keyword='';historyUI()}};
 if(keyword&&!switchID)renderResults();else historyUI()
}
function historyUI(){
 $('results').innerHTML=(db.history.length?section('最近搜索',btn('clear','清空','sub'))+'<div class="wrap">'+db.history.map(t=>btn('term:'+encodeURIComponent(t),esc(t),'chip')).join('')+'</div>':'');
}
actions.clear=()=>{db.history=[];persist();historyUI()};
actions.term=t=>{$('query').value=decodeURIComponent(t);startSearch()};
actions.go=()=>startSearch();
actions.stop=()=>{round++;searching=false;renderResults()};
actions.retry=()=>{clearSearch();startSearch()};
let updateQueued=false;
function drawSoon(){if(updateQueued)return;updateQueued=true;setTimeout(()=>{updateQueued=false;if(tab===1&&keyword&&document.activeElement!==$('query'))renderResults()},160)}
async function startSearch(){
 let q=$('query').value.trim().replace(/^《|》$/g,''),key=norm(q);if(!key)return;
 $('query').blur();keyword=q;db.history=[q,...db.history.filter(t=>norm(t)!==key)].slice(0,20);persist();
 let version=++round;searching=true;groups=[];hits=[];errors=[];done=0;
 let seen=new Set();total=sources.filter(allowed).length;
 localBooks=switchID?[]:db.books.filter(b=>norm(b.title).includes(key)||norm(b.author)===key);
 renderResults();
 await searchMany(q,()=>round===version,(s,list,error,site)=>{
 if(error)errors.push({site,error});
 const first=hits.length===0;
 for(let b of list){
 const name=norm(b.title),rank=name===key?100:norm(b.author)===key?85:name.startsWith(key)?70:name.includes(key)?60:0;
 if(!rank||seen.has(b.url)||switchID&&bookBy(switchID)?.entry?.url===b.url)continue;
 seen.add(b.url);hits.push({...b,s,rank,code:uid(),key:name,art:5})
 }
 done++;
 if(first&&hits.length&&tab===1&&document.activeElement!==$('query'))renderResults();else drawSoon()
 });
 if(version===round){searching=false;drawSoon()}
}
function renderResults(){
 if(!$('results'))return;let key=norm(keyword),exact=localBooks.some(b=>norm(b.title)===key)||hits.some(h=>h.rank===100);
 let groupMap=new Map();
 for(let h of hits.filter(b=>!exact||b.rank===100)){
 if(!groupMap.has(h.key))groupMap.set(h.key,[]);groupMap.get(h.key).push(h)
 }
 const score=h=>(h.s.ruleContent?.content||h.s.books?4:0)+(h.cover?1:0)+(h.intro?1:0);
 groups=Array.from(groupMap.values()).map(g=>g.sort((a,b)=>score(b)-score(a))).sort((a,b)=>b[0].rank-a[0].rank||a[0].title.length-b[0].title.length);
 const failedSites=new Map(errors.map(({site,error})=>[site,error]));
 let locals=localBooks.filter(b=>!exact||norm(b.title)===key);
 $('results').innerHTML=`<div class="flex space"><small>${searching?'正在检索':'已查'} ${done} / ${total} 个书源</small>${searching?btn('stop','停止','tint'):''}</div>`+
 locals.map(b=>bookRow(b,'read:'+b.id,'已在书架')).join('')+
 groups.slice(0,100).map(g=>{const h=g[0];return btn('detail:'+h.code,`<div id="c${h.code}">${cover(h,78)}</div><div class="grow"><h3 class="cut">${esc(h.title)}</h3><small id="a${h.code}">${esc(h.author||'作者未提供')}</small><div class="sub clamp" id="i${h.code}">${esc(h.intro||'暂无简介')}</div><small class="tint">${g.length>1?g.length+' 个来源 · 选择版本':esc(h.s.name)}</small></div>`,'rowbook wide resultCard glass')}).join('')+
 (!searching&&!groups.length&&!locals.length?empty(!total?'请先启用书源':errors.length===total?'未能连接到书源':'没有找到匹配的书籍'):'')+
 (errors.length?`<details class="sub" style="margin-top:20px"><summary>未能检索 · ${failedSites.size} 个站点 · ${errors.length} 条规则</summary>${Array.from(failedSites,([site,error])=>'<p>'+esc(site+' · '+error)+'</p>').join('')}${btn('retry','重试全部','chip')}</details>`:'');
 for(let g of groups.slice(0,12))loadMeta(g[0])
}
async function loadMeta(h){
 if(h.loadingMeta)return;h.loadingMeta=true;
 try{await enrich(h);if(!h.autoPhoto)h.autoPhoto=await getCover(h.cover);
 if($('c'+h.code)){$('c'+h.code).innerHTML=cover(h,78);$('i'+h.code).textContent=h.intro||'暂无简介';$('a'+h.code).textContent=h.author||'作者未提供'}
 if(dialog==='detail'&&sheet.dataset.hit===h.code){$('preview').innerHTML=cover(h);$('byline').textContent=h.author||'';$('summary').textContent=h.intro||'该来源未提供简介'}
 }catch{}finally{h.loadingMeta=false}
}
function detail(code){
 const h=hits.find(b=>b.code===code);if(!h)return;
 const g=hits.filter(t=>t.key===h.key),saved=db.books.find(b=>b.entry?.url===h.url);
 const left=saved?'<span class="pill glass">'+ic('check')+'已在书架</span>':bookButton('put:'+code,'加入书架','plus');
 const buttons=switchID?bookButton('replace:'+code,'试读并换源','swap',true):left+(saved?bookButton('read:'+saved.id,'继续阅读','book',true):bookButton('trial:'+code,'阅读','book',true));
 const opts=g.length<2?'':'<div id="editions" hidden>'+g.map(v=>row('detail:'+v.code,v.s.name,'',v===h?ic('check'):esc(v.author))).join('')+'</div>';
 bookPage('detail',h,g.length>1?'editions':'',g.length+' 个来源',opts+synopsis(h.intro||'正在补全简介…'),buttons);
 sheet.dataset.hit=code;loadMeta(h)
}
actions.editions=()=>{
 const items=$('editions');items.hidden=!items.hidden;
 sheet.querySelector('.edition').setAttribute('aria-expanded',String(!items.hidden));
 if(!items.hidden)items.querySelector('button')?.scrollIntoView({block:'nearest'})
};
actions.detail=detail;
function edition(h){
 let {title,author,intro,cover,url}=h;
 return {title,author,entry:{title,author,intro,cover,url},source:h.s.books?{books:true,name:h.s.name}:h.s,kind:'net',autoPhoto:h.autoPhoto,art:5}
}
actions.trial=code=>{
 const h=hits.find(b=>b.code===code);if(!h)return;
 const b=db.books.find(b=>b.entry?.url===h.url);
 openBook(b||{id:uid(),...edition(h),temporary:true})
};
actions.put=code=>{
 let h=hits.find(x=>x.code===code);if(!h)return;
 let b=db.books.find(b=>b.entry?.url===h.url);if(!b){b={id:uid(),...edition(h)};db.books.unshift(b);persist();hero=0;
 if(!b.autoPhoto)getCover(h.cover).then(url=>{if(url){b.autoPhoto=url;persist()}})}
 detail(code);toast('已加入书架')
};
actions.replace=async code=>{
 let b=bookBy(switchID),h=hits.find(v=>v.code===code);if(!b||!h||jobs[b.id])return toast('请先暂停下载');
 const next={...b,...edition(h),ed:uid(),offset:0,dl:'',offline:false};
 toast('正在检查目录和正文…');let a=await catalog(next),n=a.findIndex(c=>c.title===b.lastChapter);next.chapter=n>=0?n:clamp(b.chapter||0,0,a.length-1);
 await chapterText(next,a,next.chapter);if(switchID!==b.id||dialog!=='detail'||sheet.dataset.hit!==code)return;
 next.lastChapter=a[next.chapter].title;Object.assign(b,next);persist();switchID=null;closeSheet();navigate(0);toast('换源成功')
};

function manage(){
 app.innerHTML=topbar('书源',ico('nav:'+sourceReturn,'close','返回'))+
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
 const lastScroll=$('heatGrid')?.scrollLeft;
 let t=new Date();t.setHours(12,0,0,0);t.setDate(t.getDate()-(t.getDay()+6)%7+week*7);
 const all=Object.values(db.days),sum=d=>Object.values(d||{}).reduce((a,v)=>a+v.ms,0);
 let days=Array.from({length:7},(_,i)=>{let x=new Date(t);x.setDate(x.getDate()+i);let id=dateID(x);return {id,date:x.getDate(),label:x.getMonth()+1+'月'+x.getDate()+'日',ms:sum(db.days[id])}});
 let max=Math.max(...days.map(d=>d.ms),1),books={},time=0;
 for(let d of days.filter(d=>!dayFilter||d.id===dayFilter)){time+=d.ms;for(let [id,item] of Object.entries(db.days[d.id]||{})){if(!books[id])books[id]={...item,ms:0};books[id].ms+=item.ms}}
 let period=dayFilter?days.find(x=>x.id===dayFilter)?.label||dayFilter:week===0?'本周':days[0].label+' 至 '+days[6].label;
 app.innerHTML=topbar('阅读统计',btn('week:0','本周','chip'))+`<div class="block" id="chart"><div class="flex space">${ico('week:-1','back','上一周')}<b>${period}</b>${week<0?ico('week:1','next','下一周'):'<span style="width:44px"></span>'}</div><div class="numbers">${duration(time)}</div><small>读过 ${Object.keys(books).length} 本书</small><div class="chart">${days.map((d,i)=>btn('day:'+d.id,`<span>${d.ms>=60000?Math.floor(d.ms/60000)+'分':d.ms?Math.floor(d.ms/1000)+'秒':''}</span><i style="height:${104*d.ms/max}px"></i>${'一二三四五六日'[i]}`,' '+(d.id===(dayFilter||dateID(new Date()))?'on':''))).join('')}</div></div><div class="block flex space"><div><small>累计阅读</small><h2>${duration(all.reduce((a,d)=>a+sum(d),0))}</h2></div><div><small>阅读天数</small><h2>${all.length} 天</h2></div></div>`+heatmap(sum)+section('读过的书')+
 (Object.entries(books).sort((a,b)=>b[1].ms-a[1].ms).map(([k,v])=>bookRow(bookBy(k)||v,'read:'+k,duration(v.ms))).join('')||empty('翻开一本书，开始记录阅读时光'));
 const grid=$('heatGrid');grid.scrollLeft=lastScroll??grid.scrollWidth;
 swipe($('chart'),d=>actions.week(d))
}
actions.week=d=>{week=+d?Math.min(0,week+Number(d)):0;dayFilter='';statistics()};
actions.day=d=>{dayFilter=dayFilter===d?'':d;statistics()};
async function init(){
 appTheme();installFonts();
 sources=JSON.parse((await readLocal('user-sources.json'))||'[]').map(normalizeSource).filter(Boolean);
 navigate(0)
}
init().catch(e=>{app.textContent='载入失败，请重新打开。'+e.message});
let versionOfChoices=0,choices=[];
function readingDetail(){if(current)savedPage(current,true)}
actions.bookDetails=readingDetail;
actions.keep=async()=>{
 const b=current;if(!b?.temporary)return;
 await save(linkFile(b,'toc.json'),JSON.stringify(list));
 for(let [key,body] of b.bodyCache||[])await save(key,body);
 if(b!==current||!b.temporary)return;
 delete b.bodyCache;
 db.marks[b.id]=b.trialMarks||[];delete b.trialMarks;delete b.temporary;
 db.books.unshift(b);persist();readingDetail();toast('已加入书架')
};
actions.alternatives=async()=>{
 const b=current;if(!b)return;
 const session=++versionOfChoices,seen=new Set(),failed=new Map();let checked=0;
 choices=[];
 popup('alternatives','切换书源','<p class="sub">'+esc(b.title)+' · 确认换源前会检查目录和正文</p><div id="choices"></div><p id="choiceStatus" class="sub">正在搜索…</p>');
 const valid=()=>session===versionOfChoices&&dialog==='alternatives';
 await searchMany(b.title,valid,(source,found,error,site)=>{
    if(error)failed.set(site,error);
    $('choiceStatus').textContent='已查 '+(++checked)+' 条书源';
    for(const h of found){
      if(norm(h.title)!==norm(b.title)||seen.has(h.url)||b.entry?.url===h.url)continue;
      seen.add(h.url);choices.push({...h,s:source});
      $('choices').insertAdjacentHTML('beforeend',row('confirmEdition:'+(choices.length-1),source.name+' · '+(h.author||'作者未知'),'book'))
    }
 });
 if(!valid())return;
 $('choiceStatus').textContent=choices.length?'选择版本后可确认换源':'没有找到其他同名版本';
 if(failed.size)$('choiceStatus').insertAdjacentHTML('afterend','<details class="sub"><summary>未能检索 · '+failed.size+' 个站点</summary>'+Array.from(failed,([site,msg])=>'<p>'+esc(site+' · '+msg)+'</p>').join('')+'</details>');
 $('choiceStatus').insertAdjacentHTML('afterend',btn('retryChoices','重新搜索','chip'))
};
actions.retryChoices=()=>{clearSearch();actions.alternatives()};
actions.confirmEdition=i=>{
 const h=choices[i];
 if(!h)return;
 popup('choice','确认换源','<h3>'+esc(h.title)+'</h3><p class="sub">'+esc(h.author)+' · '+esc(h.s.name)+'</p>'+'<p class="intro">将尝试匹配原章节，未找到时按章序定位。</p>'+btn('useChoice:'+i,'验证并换源','primary wide'))
};
actions.useChoice=async i=>{
 const h=choices[i],b=current;
 if(!h||!b||jobs[b.id])return toast('请先暂停下载');
 const candidate={...b,...edition(h),ed:uid(),offset:0,offline:false,dl:''};
 const token=++versionOfChoices;
 toast('正在验证目录和正文…');
 const a=await catalog(candidate),n=a.findIndex(c=>c.title===b.lastChapter);
 candidate.chapter=n>=0?n:clamp(b.chapter||0,0,a.length-1);
 await chapterText(candidate,a,candidate.chapter);
 if(token!==versionOfChoices||dialog!=='choice'||current!==b)return;
 if(b.temporary){purgeTrial(b);if(candidate.bodyCache)Object.defineProperty(b,"bodyCache",{value:candidate.bodyCache,configurable:true})}
 Object.assign(b,candidate);persist();await openBook(b);toast('已更换书源')
};

