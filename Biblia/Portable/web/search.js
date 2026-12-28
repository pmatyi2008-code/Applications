'use strict';
let sessionNumber=0;
const searches=[{},{}];
function searchPanel(){
 const s=searches[sessionNumber], scope={'':'Entire Bible',OT:'Old Testament',NT:'New Testament',...catalog.names};
 page('search','<h1>Search</h1><form id="lookupForm"><label>Search panel <select id="slot">'+options({0:'Search I',1:'Search II'},String(sessionNumber))+'</select></label><p><input id="q" type="search" placeholder="Words, phrases or gums" aria-label="Search Text" required> <button>Search</button></p><details '+(s.advanced?'open':'')+'><summary>Advanced search</summary><p><select aria-label="Match" id="mode">'+options({all:'All words',any:'Any word',exact:'Exact phrase',strong:'Strong’s number'},s.mode||'all')+'</select> <select aria-label="Search Range" id="scope">'+options(scope,s.scope||'')+'</select></p><label>Vertical distance <input type="number" min="0" max="100" id="distance" value="'+(s.distance||0)+'"></label><label class="check"><input type="checkbox" id="accents" '+(s.accents?'checked':'')+'>Match accents</label><label class="check"><input type="checkbox" id="allEditions" '+(s.allEditions?'checked':'')+'>All translations</label></details></form><section id="results" aria-live="polite"></section>');
 $('q').value=s.query||'';$('slot').onchange=e=>{s.query=$('q').value;sessionNumber=Number(e.target.value);searchPanel()};
 $('lookupForm').onsubmit=e=>{e.preventDefault();Object.assign(s,{query:$('q').value.trim(),mode:$('mode').value,scope:$('scope').value,distance:Math.min(100,Math.max(0,Number($('distance').value)||0)),accents:$('accents').checked,allEditions:$('allEditions').checked,advanced:main.querySelector('details').open});runSearch(s)};
 if(s.hits)showHits(s);
}
function parsePlace(query){
 const m=query.trim().match(/^(.+?)\s*(\d+)\s*[:,.]\s*(\d+[\w–-]*)$/u);if(!m)return null;
 const key=fold(m[1]).replace(/\s+/g,''),book=catalog.aliases[key]||Object.keys(catalog.names).find(b=>fold(b)===key||fold(catalog.names[b]).replace(/\s+/g,'')===key||fold(catalog.editions.AKJV[b][0]).replace(/\s+/g,'')===key);
 return book?[book,Number(m[2]),m[3]]:null;
}
async function runSearch(s){
 const id=++generation;const direct=parsePlace(s.query);
 if(direct&&catalog.editions[state.translation][direct[0]]){const rows=(await getBook(state.translation,direct[0]))[direct[1]];if(rows?.some(([v])=>v===direct[2])&&id===generation)return go(...direct)}
 const norm=x=>s.accents?x.toLocaleLowerCase('en'):fold(x);
 const terms=x=>norm(x).match(/[\p{L}\p{N}]+/gu)||[], wanted=terms(s.query);
 if(id!==generation)return;$('results').textContent='Search…';const hits=[];
 let strong;
 if(s.mode==='strong'){const m=s.query.toUpperCase().match(/^([GH])0*(\d{1,5})([A-Z]?)$/);if(!m){$('results').textContent='Example: G3056 or H7225G';return}
   const base=m[1]+m[2].padStart(4,'0'),entries=await fetchJSON('data/study/occ/'+base.slice(0,3)+'.json').catch(()=>({}));
   strong=new Set(Object.entries(entries).filter(([k])=>m[3]?k===base+m[3]:k.startsWith(base)).flatMap(([,refs])=>refs.map(r=>r.join('/'))));
 }
 const editionsToSearch=(s.allEditions?Object.keys(catalog.editions):[state.translation]);
 for(const ed of editionsToSearch){
   let mapped=strong;
   if(strong&&ed!=='AKJV'){
     const [src,dst]=await Promise.all(['AKJV',ed].map(e=>fetchJSON('data/study/address/'+e+'.json')));
     const units=new Set(src.filter(r=>strong.has(r.slice(1,4).join('/'))).map(r=>r[0]));mapped=new Set(dst.filter(r=>units.has(r[0])).map(r=>r.slice(1,4).join('/')));
   }
   for(const b of Object.keys(catalog.editions[ed])){
     if(id!==generation)return;
     const nt=Object.keys(catalog.names).indexOf(b)>=39;
     if(s.scope && !(s.scope===b||s.scope===(nt?'NT':'OT')))continue;
     const data=await getBook(ed,b);let recent=[],index=0;
     for(const [c,rows] of Object.entries(data))for(const [v,t] of rows){
       let match=false;
       if(mapped)match=mapped.has([b,c,v].join('/'));
       else if(wanted.length){
         const words=terms(t);
         if(s.mode==='exact')match=words.some((w,i)=>w===wanted[0]&&wanted.every((q,j)=>words[i+j]===q));
         else{const found=words.filter(w=>wanted.includes(w));recent=recent.filter(([at])=>index-at<=s.distance);if(found.length){recent.push([index,found]);const all=new Set(recent.flatMap(r=>r[1]));match=s.mode==='any'||wanted.every(w=>all.has(w))}}
       }
       if(match)hits.push([ed,b,Number(c),v,t]);index++;
     }
     await new Promise(resolve=>setTimeout(resolve,0));
   }
 }
 if(id===generation){s.hits=hits;s.limit=80;showHits(s)}
}
function showHits(s){
 const list=$('results');list.innerHTML='<p>'+s.hits.length+' hit</p>'+s.hits.slice(0,s.limit).map(([ed,b,c,v,t],i)=>'<button class="choice" data-hit="'+i+'"><strong>'+esc(ref(b,c,v))+' · '+esc(ed)+'</strong><small>'+esc(t)+'</small></button>').join('')+(s.limit<s.hits.length?'<button id="moreHits">More results</button>':'');
 list.querySelectorAll('[data-hit]').forEach(el=>el.onclick=()=>{const [ed,b,c,v]=s.hits[el.dataset.hit];go(b,c,v,ed)});if($('moreHits'))$('moreHits').onclick=()=>{s.limit+=80;showHits(s)};
}
const moduleDB=new Promise(resolve=>{const request=indexedDB.open('biblia-modules',1);request.onupgradeneeded=()=>request.result.createObjectStore('editions');request.onsuccess=()=>resolve(request.result);request.onerror=()=>resolve(null)});
async function moduleRecord(edition){
 const db=await moduleDB;if(!db)return null;
 return new Promise((resolve,reject)=>{const request=db.transaction('editions').objectStore('editions').get(edition);request.onsuccess=()=>resolve(request.result);request.onerror=()=>reject(request.error)});
}
async function loadModules(){
 catalog.modules={};
 for(const ed of ['KJV','ASV']){const meta=await moduleRecord(ed);if(meta){catalog.editions[ed]=meta;catalog.modules[ed]=true}}
}
async function moduleBook(ed,book){return moduleRecord(ed+'/'+book)}
async function installModule(ed){
 $('moduleStatus').textContent='Download…';const source=await fetchJSON('https://api.getbible.net/v2/'+ed.toLowerCase()+'.json');
 const codes=Object.keys(catalog.names),meta={},data={};let count=0;
 if(source.abbreviation.toUpperCase()!==ed||source.books.length!==codes.length)throw Error('Ismeretlen modul.');
 source.books.forEach(({nr,name,chapters},i)=>{
   if(nr!==i+1)throw Error('Wrong book order.');const book=codes[i],rows={};meta[book]=[name,chapters.map(c=>c.chapter)];
   for(const c of chapters){rows[c.chapter]=c.verses.map(v=>[String(v.verse),v.text]);count+=c.verses.length}
   data[book]=rows;
 });
 if(count!==(ed==='KJV'?31102:31086))throw Error('Deficit module.');
 const db=await moduleDB;if(!db)throw Error('Local storage is not available.');
 await new Promise((resolve,reject)=>{const tx=db.transaction('editions','readwrite'),store=tx.objectStore('editions');store.put(meta,ed);Object.entries(data).forEach(([book,rows])=>store.put(rows,ed+'/'+book));tx.oncomplete=resolve;tx.onabort=()=>reject(tx.error)});
 await loadModules();moduleMenu();
}
function moduleMenu(){page('modules','<h1>Translation modules</h1>'+['KJV','ASV'].map(ed=>'<button class="row" data-mod="'+ed+'" '+(catalog.modules[ed]?'disabled':'')+'>'+editions[ed]+' · '+(catalog.modules[ed]?'Installed':'Download')+'</button>').join('')+'<p id="moduleStatus" role="status"></p>');main.querySelectorAll('[data-mod]').forEach(b=>b.onclick=()=>{b.disabled=true;installModule(b.dataset.mod).catch(e=>{b.disabled=false;if($('moduleStatus'))$('moduleStatus').textContent=e.message})})}
function dailyVerse(){const d=new Date(),ordinal=Math.round(Date.UTC(d.getFullYear(),d.getMonth(),d.getDate())/86400000)+719163;return catalog.daily[ordinal%catalog.daily.length]}
function topicsPanel(){
 const [r,t]=dailyVerse();page('topics','<h1>Themes and concepts</h1><section class="panel"><small>Daily verse · '+esc(r)+'</small><p>'+esc(t)+'</p></section>'+Object.entries(catalog.topics).map(([k,refs])=>'<details><summary>'+esc(k)+'</summary>'+refs.map(path=>'<button data-place="'+path+'">'+esc(ref(...path.split('/')))+'</button>').join('')+'</details>').join('')+'<h2>Dictionary lookup</h2>'+Object.entries(catalog.definitions).map(([k,v])=>'<details><summary>'+esc(k)+'</summary><p>'+esc(v)+'</p></details>').join(''));
 main.querySelectorAll('[data-place]').forEach(b=>b.onclick=()=>go(...b.dataset.place.split('/'), 'KJV'));
}
async function placesPanel(){
 page('places','<h1>Biblical places</h1><input id="placeFilter" aria-label="Find a place" placeholder="Find a place"><div id="placeMap"></div><div id="location"></div><div id="places"></div>');
 const container=$('places'),places=await fetchJSON('data/places.json');if(!$('placeFilter'))return;
 let limit=80,selected=null, filtered=[];
 const map=$('placeMap');
 async function select(p){
   selected=p;
   const loc=$('location');if(!loc)return;
   loc.innerHTML='<section class="panel"><h2>'+esc(catalog.placesHU[p.name]||p.name)+'</h2><p>'+esc(p.reference)+' · '+p.lat+'°, '+p.lon+'°</p></section>';
   await renderPlaceMap(map,filtered,p,select);
   const names=await studyNames('place/'+p.name);
   if(names&&loc.isConnected&&selected===p)loc.append(names);
 }
 function render(){
   const q=fold($('placeFilter').value);
   filtered=places.filter(p=>fold(p.name+' '+(catalog.placesHU[p.name]||'')).includes(q));
   renderPlaceMap(map,filtered,selected,select);
   container.innerHTML=filtered.slice(0,limit).map((p,i)=>'<button class="choice" data-i="'+i+'">'+esc(catalog.placesHU[p.name]||p.name)+'<small>'+esc(p.reference)+'</small></button>').join('')+(filtered.length>limit?'<button id="morePlaces">Other locations</button>':'');
   container.querySelectorAll('[data-i]').forEach(b=>b.onclick=()=>{select(filtered[b.dataset.i]);map.scrollIntoView({block:'center'})});
   if($('morePlaces'))$('morePlaces').onclick=()=>{limit+=80;render()};
 }
 $('placeFilter').oninput=()=>{limit=80;selected=null;$('location').replaceChildren();render()};render();
}
