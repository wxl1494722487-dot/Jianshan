'use strict';
const papers=[['明亮','#ffffff','#262829'],['书纸','#f6f0e3','#352f28'],['雾灰','#e6eaec','#253137'],['浅青','#e0ede6','#24392d'],['夜间','#191b1f','#bfc2c7']];
const fonts=[['思源宋体','Song'],['系统字体','sans-serif'] ];
const pages=$('pages'),paper=$('paper'),running=$('running'),folio=$('folio');
let list=[],index=0,page=0,count=1,stride=0,nodes=[],bookText='',loading=false,ready=false,turnID=0,flowID=0,idleAt=0,lastTick=0,prevTheme=0;
function meter(){
 let now=Date.now();
 if(lastTick&&current){
 let start=lastTick,end=Math.min(now,idleAt+180000);
 while(start<end){
 let d=new Date(start),id=dateID(d);d.setHours(24,0,0,0);
 let until=Math.min(end,+d),day=db.days[id]??={};
 let rec=day[current.id]??={title:current.title,author:current.author,art:current.art,ms:0};
 rec.ms+=until-start;start=until
 }
 persist()
 }
 lastTick=ready&&current&&active&&menu.hidden&&!dialog&&now-idleAt<180000?now:0
}
function life(flag){active=flag;if(flag)idleAt=Date.now();meter()}
document.addEventListener('visibilitychange',()=>life(!document.hidden));
setInterval(()=>{if(current&&ready){meter();footer()}},10000);
function footer(){
 if(!current||!ready)return;
 let now=new Date(),charge=ReaderHost.battery();
 running.innerHTML=`<span class="cut">${esc(current.title)}</span><span class="cut">${page>0?esc(list[index].title):''}</span>`;
 const mark=pageMark();
 folio.innerHTML=`<span>${String(now.getHours()).padStart(2,'0')}:${String(now.getMinutes()).padStart(2,'0')}　${charge>=0&&charge<=100?charge+'%':''}</span><span>${mark?'◆　':''}${page+1} / ${count} 页</span>`
}
function appearance(){
 let [,bg,color]=papers[pref.theme],dark=pref.theme===4;
 document.body.classList.toggle('night',dark);
 reader.style.backgroundColor=bg;reader.style.color=color;reader.style.setProperty('--edge',pref.edge+'px');
 const alpha=1-pref.opacity/100*(dark?.6:1),mix=bg+Math.round(alpha*255).toString(16).padStart(2,'0');
 reader.style.backgroundImage=pref.wall&&pref.picture?'linear-gradient('+mix+','+mix+'),url(data/'+pref.picture+')':'none';
 ReaderHost.theme(bg,dark)
}
function showMenu(flag){
 menu.hidden=!flag;running.hidden=folio.hidden=flag;meter();if(!flag){menu.innerHTML='';return}
 let saved=pageMark();
 menu.innerHTML=`<div class="flex">${ico('exit','back','返回书架','glass')}<div class="pill cut glass" style="max-width:65%;display:block;line-height:44px">${esc(current.title)}</div>${ico('bookmark','mark',saved?'移除书签':'添加书签','glass '+(saved?'flag':''))}</div>
 <div class="controls"><div class="glass"><div class="sub cut">${esc(list[index]?.title||'正在载入')}</div><div class="flex">${btn('jump:'+(index-1),'上一章')}<input id="seek" aria-label="章节页码" type="range" min="0" max="${Math.max(count-1,1)}" value="${page}" ${count===1?'disabled':''}>${btn('jump:'+(index+1),'下一章')}</div></div>
 <div class="glass tools">${btn('toc',ic('list')+'目录')}${btn('settings',ic('font')+'排版')}${btn('night',ic(pref.theme===4?'sun':'moon')+(pref.theme===4?'日间':'夜间'))}</div></div>`;
 $('seek').oninput=e=>{if(ready)showPage(+e.target.value,false)}
}
function exitBook(){
 if(!current)return;meter();ready=false;loading=false;turnID++;flowID++;current=null;
 closeSheet();showMenu(false);reader.hidden=true;pages.innerHTML='';paper.style.transform='';document.body.classList.remove('night');
 document.body.style.overflow='';ReaderHost.theme('#f8f9fc',false);hero=0;navigate(0)
}
actions.exit=exitBook;
actions.read=id=>{if(Date.now()<suppress)return;let b=bookBy(id);if(b)openBook(b);else toast('该书已移出书架')};
async function openBook(b){
 closeSheet();current=b;ready=false;list=[];loading=true;idleAt=Date.now();showMenu(false);
 db.books=[b,...db.books.filter(x=>x.id!==b.id)];persist();reader.hidden=false;document.body.style.overflow='hidden';appearance();
 let v=++turnID;message('正在打开书籍…',true);
 try{let a=await catalog(b);if(v!==turnID)return;list=a;
 if(!a.length)throw Error('未能读取目录');await loadChapter(clamp(b.chapter||0,0,a.length-1),b.offset||0)
 }catch(e){if(v===turnID){loading=false;message(e.message)}}
}
function message(t,wait=false){
 pages.style.transform='none';pages.style.transition='none';pages.style.columnWidth='auto';pages.style.font='15px system-ui';pages.style.letterSpacing='normal';
 running.innerHTML='';folio.innerHTML='';pages.innerHTML=`<div class="empty" style="margin-top:24vh">${esc(t)}<div class="wrap" style="justify-content:center;margin-top:20px">${btn('exit','返回书架','secondary')}${wait?'':btn('retryBook','重试','primary')+(list.length?btn('toc','目录','secondary'):'')}</div></div>`
}
actions.retryBook=()=>openBook(current);
async function loadChapter(n,offset=0){
 if(!current||!list[n])return toast(n<0?'已是第一章':'已到最后一章');
 meter();ready=false;loading=true;showMenu(false);closeSheet();const v=++turnID;flowID++;message('载入章节…',true);
 try{let txt=await chapterText(current,list,n);if(v!==turnID)return;
 index=n;const data=txt.split(/\r\n|\n|\r/).map(t=>t.trim()).filter(Boolean);
 if(!data.length)throw Error('正文为空');bookText=data.join('');
 pages.innerHTML='<h2>'+esc(list[index].title)+'</h2>'+data.map(t=>'<p>'+esc(t)+'</p>').join('');
 let start=0;nodes=Array.from(pages.querySelectorAll('p'),p=>{let n={node:p.firstChild,start,len:p.textContent.length};start+=n.len;return n});
 await flow(offset);if(v!==turnID)return;
 if(!db.hinted){db.hinted=true;persist();toast('左右滑动翻页，轻点中央打开菜单')}
 }catch(e){if(v===turnID){loading=false;message(e.message)}}
}
async function flow(offset){
 if(!current||!nodes.length)return;
 const stamp=++flowID,font=fonts[pref.font][1];
 try{await document.fonts.load(pref.size+'px '+font,'见山')}catch{}
 if(stamp!==flowID||!current)return;
 let w=paper.clientWidth;stride=w+48;
 Object.assign(pages.style,{font:pref.size+'px/'+(pref.size+pref.spacing+5)+'px '+font+', serif',letterSpacing:pref.track+'px',columnWidth:w+'px',transform:'none',transition:'none'});
 count=Math.max(1,Math.round((pages.scrollWidth+48)/stride));loading=false;ready=true;
 showPage(offset<0?count-1:offset===0?0:pageAt(offset),false);if(!menu.hidden)showMenu(true)
}
function pageAt(off){
 if(!nodes.length||!stride)return 0;
 let lo=0,hi=nodes.length;while(lo+1<hi){let m=(lo+hi)>>1;if(nodes[m].start<=off)lo=m;else hi=m}
 let n=nodes[lo],k=clamp(off-n.start,0,n.len-1),range=document.createRange();range.setStart(n.node,k);range.setEnd(n.node,k+1);
 return clamp(Math.floor((range.getBoundingClientRect().left-pages.getBoundingClientRect().left+1)/stride),0,count-1)
}
function firstOffset(p){
 if(!p)return 0;let lo=0,hi=bookText.length;
 while(lo<hi){let m=(lo+hi)>>1;if(pageAt(m)<p)lo=m+1;else hi=m}
 return lo
}
function showPage(p,animate=true){
 if(!ready||!current)return;
 meter();page=clamp(p,0,count-1);let anchor=firstOffset(page);
 pages.style.transition=animate?'transform 200ms cubic-bezier(.18,.7,.2,1)':'none';
 pages.style.transform='translate3d('+(-page*stride)+'px,0,0)';
 Object.assign(current,{chapter:index,offset:anchor,lastChapter:list[index].title,progress:(index+(page+1)/count)/list.length});
 persist();idleAt=Date.now();meter();footer()
}
function turn(d){
 if(!ready||!current)return;
 if(page+d>=0&&page+d<count)showPage(page+d);
 else if(list[index+d])loadChapter(index+d,d<0?-1:0);
 else{showPage(page);toast(d>0?'已读至目录末尾':'已是第一页')}
}
actions.jump=(n,off)=>loadChapter(+n,+off||0);
let touch=null,skipTap=0;
reader.addEventListener('touchstart',e=>{
 if(!ready||e.target.closest('button,input')||e.touches.length!==1)return;
 let t=e.touches[0];touch={x:t.clientX,y:t.clientY}
},{passive:true});
reader.addEventListener('touchmove',e=>{
 if(!touch||!menu.hidden||!ready)return;
 let dx=e.touches[0].clientX-touch.x,dy=e.touches[0].clientY-touch.y;
 if(Math.abs(dx)>Math.abs(dy)){pages.style.transition='none';pages.style.transform='translate3d('+(-page*stride+dx)+'px,0,0)'}
},{passive:true});
reader.addEventListener('touchend',e=>{
 if(!touch)return;let a=touch;touch=null;
 let t=e.changedTouches[0],dx=t.clientX-a.x,dy=t.clientY-a.y;if(Math.max(Math.abs(dx),Math.abs(dy))<12){if(menu.hidden)showPage(page,false);return}
 if(e.cancelable)e.preventDefault();skipTap=Date.now()+300;
 if(!menu.hidden){if(dy< -45)settings();else if(dy>45)showMenu(false);return}
 if(Math.abs(dx)>Math.abs(dy)&&Math.abs(dx)>44)turn(dx<0?1:-1);
 else{showPage(page);if(dy< -52)showMenu(true);else if(a.y<innerHeight*.32&&dy>88)exitBook()}
},{passive:false});
reader.addEventListener('touchcancel',()=>{touch=null;if(ready)showPage(page)});
reader.addEventListener('click',e=>{
 if(!ready||Date.now()<skipTap||e.target.closest('button,input,.controls'))return;
 if(!menu.hidden){if(e.target===menu)showMenu(false);return}
 const f=e.clientX/innerWidth;if(f>.28&&f<.72)showMenu(true);else turn(f>.5?1:-1)
});
let resize;
window.addEventListener('resize',()=>{clearTimeout(resize);resize=setTimeout(()=>{if(current&&ready)flow(current.offset)},120)});

function marks(){return db.marks[current.id]??=[]}
function markChapter(m){return list[m.chapter]?.title===m.title?m.chapter:list.findIndex(c=>c.title===m.title)}
function pageMark(){return current&&ready?marks().find(m=>markChapter(m)===index&&pageAt(m.offset)===page):null}
actions.bookmark=()=>{
 if(!ready)return;
 let m=pageMark();if(m){marks().splice(marks().indexOf(m),1);toast('已移除书签')}
 else{marks().unshift({chapter:index,title:list[index].title,offset:current.offset,page:page+1,quote:bookText.slice(current.offset,current.offset+85)});toast('已添加书签')}
 persist();footer();showMenu(true)
};
function toc(mode='0'){
 let saved=mode==='1',flagged=new Set(marks().map(markChapter)),bar=`<div class="seg">${btn('toc:0','目录  '+list.length,saved?'':'on')}${btn('toc:1','书签  '+marks().length,saved?'on':'')}</div>`;
 const header=`<div class="flex">${cover(current,40)}<div class="grow"><h3 class="cut">${esc(current.title)}</h3><small>${esc(current.author)}</small></div></div>`;
 let html=saved?marks().map((m,i)=>{
 let n=markChapter(m);return `<div class="line">${btn('jump:'+n+':'+m.offset,`<h3 class="cut">${esc(m.title)}</h3><div class="sub clamp" style="font-family:Song;margin:8px 0">${esc(m.quote)}</div><small>${n<0?'当前书源没有此章节':'标记时 · 第 '+m.page+' 页'}</small>`,'grow')}${ico('delmark:'+i,'mark','移除书签','flag')}</div>`
 }).join('')||empty('轻点阅读菜单右上角的书签，留住这一页'):
 list.map((c,i)=>btn('jump:'+i,`<span class="idx">${String(i+1).padStart(2,'0')}</span><span class="grow">${esc(c.title)}</span>${flagged.has(i)?'<span class="flag">'+ic('mark')+'</span>':''}`,'line toc '+(index===i?'selected':''))).join('');
 popup('toc',header,html,bar);
 if(!saved){let item=sheet.querySelector('.selected');if(item)sheet.scrollTop=Math.max(0,item.offsetTop-sheet.clientHeight/2)}
}
actions.toc=toc;
actions.delmark=i=>{marks().splice(+i,1);persist();footer();showMenu(true);toc('1')};
function settings(){
 const rows=[['size','字号',14,32,1],['track','字距',0,4,.5],['spacing','行距',0,22,1],['edge','边距',12,40,2]];
 if(pref.picture&&pref.wall)rows.push(['opacity','浓度',5,70,1]);
 let html=`<div class="papers">${papers.map(([t,bg,c],i)=>`<button data-a="theme:${i}" aria-label="${t}" style="background:${bg};color:${c}">${i===pref.theme?ic('check'):''}</button>`).join('')}</div>
 <div class="flex space">${btn('wall',ic('image')+'图片背景','chip')}${pref.picture?btn('wallToggle',pref.wall?'纯色':'启用图片','tint'):''}${btn('default','恢复默认','sub')}</div>
 ${row('fonts','字体','font','<span style="font-family:'+fonts[pref.font][1]+'">'+fonts[pref.font][0]+'　›</span>')}
 ${rows.map(([k,t,min,max,step])=>`<label class="setting">${t}<input data-opt="${k}" type="range" min="${min}" max="${max}" step="${step}" value="${pref[k]}"><output>${pref[k]}</output></label>`).join('')}`;
 popup('settings','阅读设置',html);
 let anchor=current.offset;
 for(let slider of sheet.querySelectorAll('[data-opt]'))slider.oninput=()=>{
 pref[slider.dataset.opt]=+slider.value;slider.nextElementSibling.textContent=slider.value;persist();appearance();flow(anchor)
 }
}
actions.settings=settings;
actions.fonts=()=>popup('fonts','正文字体',fonts.map(([n,f],i)=>btn('font:'+i,`<small>${n}</small><div style="font-family:${f}">行到水穷处，坐看云起时。</div>`,'fontoption wide '+(pref.font===i?'selected':''))).join(''));
actions.font=async i=>{pref.font=+i;persist();closeSheet();showMenu(false);await flow(current.offset)};
actions.theme=async i=>{pref.theme=+i;persist();appearance();settings();showMenu(true)};
actions.night=()=>{if(pref.theme===4)pref.theme=prevTheme;else{prevTheme=pref.theme;pref.theme=4}persist();appearance();showMenu(true)};
actions.wall=async()=>{pref.picture=await host('pick',{kind:'paper'+uid()+'.jpg'});pref.wall=true;persist();appearance();settings()};
actions.wallToggle=()=>{pref.wall=!pref.wall;persist();appearance();settings()};
actions.default=()=>{Object.assign(pref,defaults);persist();appearance();flow(current.offset);settings()};

