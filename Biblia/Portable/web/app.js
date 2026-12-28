'use strict';
const $ = id => document.getElementById(id);
const main = $('main');
const esc = value => String(value ?? '').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const fold = text => text.toLocaleLowerCase('en').normalize('NFD').replace(/\p{M}/gu,'');
const state = {translation:'KJV',book:'Gen',chapter:1,verse:null};
const editions = {AKJV:'American King James Version',KJV:'King James Version',ASV:'American Standard Version'};
let catalog, screen='reader', generation=0, autoTimer, wakeLock, toastTimer;
const bookCache=new Map();
function ref(book,ch,v){return (catalog?.names[book]||book)+' '+ch+(v!=null?','+v:'')}
function notify(message){$('notice').textContent=message;$('notice').hidden=false;clearTimeout(toastTimer);toastTimer=setTimeout(()=>$('notice').hidden=true,4500)}
function page(name,html){generation++;screen=name;main.innerHTML=html;scrollTo(0,0);$('tools').textContent=name==='reader'?'Tools':'Reading';$('prev').disabled=name==='reader' && adjacent(-1)==null;$('next').disabled=name==='reader' && adjacent(1)==null}
const prefs=()=>window.personalPrefs?.()||{};
const setPrefs=obj=>window.setPersonalPrefs?.(obj);
function options(list,value){return Object.entries(list).map(([k,t])=>'<option value="'+esc(k)+'" '+(k===value?'selected':'')+'>'+esc(t)+'</option>').join('')}
async function fetchJSON(path){const response=await fetch(path);if(!response.ok)throw Error('Data file not available: '+path);return response.json()}
async function getBook(edition,book){
 const key=edition+'/'+book;
 if(!bookCache.has(key)){
   const task=catalog?.modules?.[edition]?moduleBook(edition,book):fetchJSON('data/'+encodeURIComponent(edition)+'/'+encodeURIComponent(book)+'.json');
   bookCache.set(key,task.catch(error=>{bookCache.delete(key);throw error}));
 }
 return bookCache.get(key);
}
function adjacent(direction){
 const books=catalog?.editions[state.translation];if(!books)return null;
 const chapters=Object.entries(books).flatMap(([b,item])=>item[1].map(c=>[b,c]));
 const i=chapters.findIndex(([b,c])=>b===state.book && c===state.chapter);
 return chapters[i+direction]||null;
}
async function go(book,ch,v=null,edition=state.translation){
 const books=catalog.editions[edition];if(!books?.[book]?.[1].includes(Number(ch))){notify('This chapter is not available in this translation.');return}
 Object.assign(state,{translation:edition,book,chapter:Number(ch),verse:v==null?null:String(v)});
 setPrefs({edition,book,chapter:String(ch)});
 await read(); if(screen==='reader'&&state.translation===edition&&state.book===book&&state.chapter===Number(ch))window.personalVisit?.(book,Number(ch),v??'1');
}
async function read(){
 const {book,chapter,translation,verse}=state;let p=prefs();
 page('reader','');const id=generation;
 const compare=p['reader.compare'], parallel=p.parallelWords==='1', paired=compare && compare!==translation && catalog.editions[compare];
 const [data,tokens,mapping,annotations]=await Promise.all([getBook(translation,book),parallel?studyOriginal(book,chapter):{},paired?studyMapping(translation,compare,book,chapter):{},p['reader.notes']==='1'?studyNotes(translation,book,chapter):{}]);
 const alternate={};
 if(paired)await Promise.all([...new Set(Object.values(mapping).map(a=>a[0]))].filter(b=>catalog.editions[compare][b]).map(async b=>{alternate[b]=await getBook(compare,b)}));
 if(id!==generation)return;
 const rows=data[chapter], html=[];
 for(const [v,t] of rows){
   const key=[book,chapter,v].join('.'), heading=p['reader.headings']!=='0'&&catalog.sections[key];
   if(heading)html.push('<h2>'+esc(heading)+'</h2>');
   let primary='<span class="verse '+(v===verse?'sel':'')+'" data-verse="'+esc(v)+'"><sup role="button" tabindex="0">'+esc(v)+'</sup> <span class="versebody">'+(window.personalText?.(book,chapter,v,t)??esc(t))+'</span></span>';
   if(paired){
     const a=mapping[v], text=a&&alternate[a[0]]?.[a[1]]?.find(r=>String(r[0])===String(a[2]))?.[1];
     const pair=['<div><small>'+esc(translation)+'</small>'+primary+'</div>','<div><small>'+esc(compare)+'</small>'+esc(text||'—')+'</div>'];
     if(p['reader.reverse']==='1')pair.reverse();
     primary='<div class="pair '+(p['reader.layout']==='Columns'?'columns':'')+'">'+pair.join('')+'</div>';
   }
   html.push(primary);
   if(parallel){html.push('<div class="source">'+(tokens[v]||[]).map((token,i)=>'<button data-token="'+i+'" data-v="'+esc(v)+'">'+esc(token[0])+(p['source.codes']==='1'?' '+esc(token[1]):'')+(p['source.pronunciation']==='1'?' '+esc(token[2]):'')+(p['source.morph']==='1'?' '+esc(token[4]):'')+'</button>').join(' ')+'</div>')}
   if(p['reader.notes']==='1')for(const n of [catalog.notes[key],annotations[v]])if(n)html.push('<small class="row">'+esc(n)+'</small>');
   if(p['reader.links']==='1')html.push('<button class="row" data-links="'+esc(v)+'">Related verses</button>');
 }
 main.innerHTML='<h1>'+esc(catalog.editions[translation][book][0])+'</h1><button id="verses">'+chapter+' · Choose a verse</button><hr><article class="chapter">'+html.join(' ')+'</article>';
 $('edition').textContent=translation;
 $('original').setAttribute('aria-pressed',parallel);
 $('verses').onclick=()=>choices('Choose a verse',rows.map(r=>r[0]),v=>go(book,chapter,v));
 main.querySelectorAll('.versebody').forEach(span=>{
   const walker=document.createTreeWalker(span,NodeFilter.SHOW_TEXT),nodes=[];
   while(walker.nextNode())nodes.push(walker.currentNode);
   let offset=0;
   for(const node of nodes){
     const fragment=document.createDocumentFragment();
     for(const match of node.data.matchAll(/[\p{L}\p{M}]+|[^\p{L}\p{M}]+/gu)){
       if(/^\p{L}/u.test(match[0])){const word=document.createElement('span');word.className='word';word.dataset.offset=offset+match.index;word.textContent=match[0];fragment.append(word)}else fragment.append(match[0]);
     }
     offset+=node.length;node.replaceWith(fragment);
   }
 });
 const article=main.querySelector('article');
 article.onclick=e=>{
   const target=e.target, v=target.closest('.verse')?.dataset.verse;
   if(target.closest('.word'))return external(()=>studyWord(book,chapter,v,target.textContent,Number(target.dataset.offset)));
   if(target.closest('sup'))return verseMenu(v);
   if(target.closest('[data-token]')){const b=target.closest('button');external(()=>studyToken(book,chapter,b.dataset.v,tokens[b.dataset.v][Number(b.dataset.token)]))}
   if(target.closest('[data-links]'))external(()=>studyVerse(book,chapter,target.closest('button').dataset.links));
 };
 article.onkeydown=e=>{if(e.target.matches('sup')&&['Enter',' '].includes(e.key)){e.preventDefault();e.target.click()}};
 article.oncontextmenu=e=>{const v=e.target.closest('.verse')?.dataset.verse;if(v){e.preventDefault();external(()=>personalVerse(book,chapter,v))}};
 if(verse)main.querySelector('.sel')?.scrollIntoView({block:'center'});
}
function external(action){page('panel','');return Promise.resolve().then(action).catch(e=>notify(e.message))}
function verseMenu(v){const {book,chapter}=state;page('panel','<h1>'+esc(ref(book,chapter,v))+'</h1><button class="row" id="analyze">Study Verse</button><button class="row" id="record">Notes, highscores and bookmarks</button>');$('analyze').onclick=()=>external(()=>studyVerse(book,chapter,v));$('record').onclick=()=>external(()=>personalVerse(book,chapter,v))}
function choices(title,items,callback){page('picker','<h1>'+esc(title)+'</h1><div class="grid">'+items.map((x,i)=>'<button data-index="'+i+'">'+esc(x)+'</button>').join('')+'</div>');main.querySelectorAll('[data-index]').forEach(b=>b.onclick=()=>callback(items[b.dataset.index]))}
function library(){
 const books=catalog.editions[state.translation];page('library','<h1>Books</h1><input id="filter" placeholder="Find book" aria-label="Find book"><section id="booklist"></section>');
 const draw=()=>{$('booklist').innerHTML=Object.entries(books).filter(([b,[n]])=>fold(n+' '+b).includes(fold($('filter').value))).map(([b,[n]])=>'<button class="row" data-b="'+esc(b)+'">'+esc(n)+'</button>').join('');$('booklist').querySelectorAll('button').forEach(btn=>btn.onclick=()=>{const b=btn.dataset.b;choices(books[b][0],books[b][1],c=>go(b,c))})};$('filter').oninput=draw;draw();
}
function editionMenu(){page('picker','<h1>Translations</h1>'+Object.keys(catalog.editions).map(e=>'<button class="row" data-e="'+e+'">'+esc(editions[e]||e)+(e===state.translation?' ✓':'')+'</button>').join('')+'<button class="row" id="modules">Translation modules</button>');main.querySelectorAll('[data-e]').forEach(btn=>btn.onclick=()=>{const e=btn.dataset.e,books=catalog.editions[e],b=books[state.book]?state.book:Object.keys(books)[0];go(b,books[b][1].includes(state.chapter)?state.chapter:books[b][1][0],null,e)});$('modules').onclick=moduleMenu}
function toolsMenu(){const [r,t]=dailyVerse();page('tools','<h1>Reader tools</h1><section class="panel"><small>Daily verse · '+esc(r)+'</small><p>'+esc(t)+'</p></section>'+[['study','Dictionaries and Bible education'],['personal','Personal reading'],['lookup','Advanced search'],['places','Biblical places'],['topics','Themes and Biblical concepts'],['mods','Translation modules'],['settings2','Reading settings'],['offline','Offline use']].map(([id,n])=>'<button class="row" id="'+id+'">'+n+'</button>').join(''));$('study').onclick=()=>external(studyHome);$('personal').onclick=()=>external(personalHome);$('lookup').onclick=searchPanel;$('places').onclick=placesPanel;$('topics').onclick=topicsPanel;$('mods').onclick=moduleMenu;$('settings2').onclick=settings;$('offline').onclick=offlinePanel}
function settings(){
 const p=prefs(),fields=[['reader.headings','Section headings'],['reader.notes','Explanatory notes'],['reader.links','Related verses'],['parallelWords','Original text'],['source.codes','Strong’s numbers'],['source.morph','Grammar'],['source.pronunciation','Pronunciation'],['reader.reverse','Reverse order'],['reader.awake','Keep screen awake']];
 page('settings','<h1>Reading settings</h1>'+[['interface.language','Interface language',{en:'English'}],['reader.appearance','Appearance',{system:'System',light:'Light',dark:'Night'}],['reader.compare','Parallel translation',{'':'Off',...Object.fromEntries(Object.keys(catalog.editions).filter(e=>e!==state.translation).map(e=>[e,editions[e]]))}],['reader.layout','Layout',{Sorok:'Rows',Oszlopok:'Columns'}]].map(([k,n,values])=>'<label class="row">'+n+'　<select data-pref="'+k+'">'+options(values,p[k])+'</select></label>').join('')+fields.map(([k,n])=>'<label class="check"><input type="checkbox" data-pref="'+k+'" '+((p[k]==='1'||(p[k]==null&&k==='reader.headings'))?'checked':'')+'>'+n+'</label>').join('')+'<label class="check"><input type="checkbox" id="big">Larger text</label><button class="row" id="full">Full screen</button><button class="row" id="auto">'+(autoTimer?'Stop Rolling':'Auto-scroll')+'</button>');
 main.querySelectorAll('[data-pref]').forEach(el=>el.onchange=()=>{setPrefs({[el.dataset.pref]:el.type==='checkbox'?(el.checked?'1':'0'):el.value});appearance();if(el.dataset.pref==='interface.language')location.reload()});
 $('big').checked=document.body.classList.contains('large');$('big').onchange=e=>{document.body.classList.toggle('large',e.target.checked);localStorage.setItem('large',e.target.checked?'1':'0')};
 $('full').onclick=()=>{document.body.classList.add('fullscreen');$('exitfull').hidden=false;read()};
 $('auto').onclick=()=>{if(autoTimer){clearInterval(autoTimer);autoTimer=null}else autoTimer=setInterval(()=>{if(screen!=='reader'||document.hidden)return;if(scrollY+innerHeight>=document.documentElement.scrollHeight-2){const a=adjacent(1);if(a)go(...a);else{clearInterval(autoTimer);autoTimer=null}}else scrollBy(0,1)},65);read()};
}
function appearance(){window.BibliaAndroid?.setKeepAwake?.(prefs()['reader.awake']==='1');document.documentElement.dataset.theme=prefs()['reader.appearance']||'system';if(prefs()['reader.awake']==='1'&&!document.hidden){navigator.wakeLock?.request('screen').then(w=>wakeLock=w).catch(()=>{})}else wakeLock?.release()}
function startReader(){
 window.addEventListener('biblia-back',e=>{if(screen!=='reader'){e.preventDefault();read()}});
 $('library').onclick=library;$('brand').onclick=read;$('edition').onclick=editionMenu;$('search').onclick=searchPanel;$('settings').onclick=settings;$('dict').onclick=()=>external(studyHome);
 $('tools').onclick=()=>screen==='reader'?toolsMenu():read();$('original').onclick=()=>{setPrefs({parallelWords:prefs().parallelWords==='1'?'0':'1'});read()};
 for(const [id,d] of [['prev',-1],['next',1]])$(id).onclick=()=>{const a=adjacent(d);if(a)go(...a)};
 $('exitfull').onclick=()=>{document.body.classList.remove('fullscreen');$('exitfull').hidden=true};
 let touch;main.addEventListener('touchstart',e=>touch=e.touches[0],{passive:true});
 main.addEventListener('touchend',e=>{if(!touch||screen!=='reader')return;const dx=e.changedTouches[0].clientX-touch.clientX,dy=e.changedTouches[0].clientY-touch.clientY;if(Math.abs(dx)>80&&Math.abs(dx)>2*Math.abs(dy)){const a=adjacent(dx<0?1:-1);if(a)go(...a)}},{passive:true});
 document.addEventListener('visibilitychange',appearance);
 document.addEventListener('keydown',e=>{if(e.key==='Escape'&&screen!=='reader')read()});
 window.addEventListener('personalrestore',restore);
 document.body.classList.toggle('large',localStorage.getItem('large')==='1');restore();
}
function restore(){const p=prefs(),e=catalog.editions[p.edition]?p.edition:(catalog.editions.AKJV?'AKJV':Object.keys(catalog.editions)[0]),books=catalog.editions[e],b=books[p.book]?p.book:Object.keys(books)[0];appearance();go(b,books[b][1].includes(Number(p.chapter))?Number(p.chapter):books[b][1][0],null,e)}
window.addEventListener('unhandledrejection',e=>notify(e.reason?.message||'Operation failed.'));
(async()=>{catalog=await fetchJSON('data/catalog.json');await loadModules();startReader()})().catch(e=>{main.textContent='Opening the Bible failed. '+e.message});
