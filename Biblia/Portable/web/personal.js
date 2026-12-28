/* The on-disk journal matches the Swift Codable archive, including Foundation dates. */
(() => {
  'use strict';
  const prefix = 'biblia.personal.v1.';
  const defaultArchive = () => ({ journal: { version: 1, records: {}, history: [] }, preferences: {} });
  const storageKey = () => prefix + 'data.guest';
  const archive = () => JSON.parse(localStorage.getItem(storageKey()) || 'null') || defaultArchive();
  const queueSync = () => {};
  const isObject = v => v !== null && typeof v === 'object' && !Array.isArray(v);
  const isString = v => typeof v === 'string';
  const isInt = v => Number.isSafeInteger(v);
  const validPlace = p => isObject(p) && isString(p.edition) && isString(p.book) && isInt(p.chapter) && p.chapter > 0 && isString(p.verse);
  const validMark = m => isObject(m) && isInt(m.start) && isInt(m.end) && m.start >= 0 && m.end >= m.start && isString(m.color) && typeof m.underline === 'boolean';
  function validated(a) {
    const j = a?.journal;
    if (!isObject(a?.preferences) || !Object.values(a.preferences).every(isString)
        || j?.version !== 1 || !Array.isArray(j.history) || !j.history.every(validPlace)
        || !isObject(j.records) || !Object.values(j.records).every(r => isObject(r) && typeof r.bookmark === 'boolean' && isString(r.comment) && Array.isArray(r.marks) && r.marks.every(validMark))
        || ['pausedPlans','savedPlans','activeDates'].some(k => j[k] != null && !(Array.isArray(j[k]) && j[k].every(isString)))
        || (j.planDays != null && !(isObject(j.planDays) && Object.values(j.planDays).every(d => Array.isArray(d) && d.every(isInt))))
        || (j.planStartDates != null && !(isObject(j.planStartDates) && Object.values(j.planStartDates).every(Number.isFinite)))) throw Error('Invalid Bible Save.');
    return a;
  }
  let cachedKey, cachedJournal;
  function writeArchive(key, value) {
    const previous=localStorage.getItem(key), next=JSON.stringify(value);
    if(previous && previous!==next)localStorage.setItem(key+'.previous',previous);
    localStorage.setItem(key,next);
    cachedKey=key;
    cachedJournal=value.journal;
  }
  function update(fn) {
    const a = archive();
    fn(a);
    writeArchive(storageKey(), a);
    queueSync();
  }
  const prefs = () => archive().preferences;
  function setPrefs(changes) {
    const old = prefs();
    if (Object.entries(changes).some(([k,v]) => old[k] !== String(v))) update(a => {
      for (const [k,v] of Object.entries(changes)) a.preferences[k] = String(v);
    });
  }
  const keyOf = p => [p.edition,p.book,p.chapter,p.verse].join('/');
  const makePlace = (book, chapter, verse, edition = state.translation) => ({edition,book,chapter:Number(chapter),verse:String(verse)});
  const fromKey = key => {
    const [edition,book,chapter,verse] = key.split('/');
    return makePlace(book,chapter,verse,edition);
  };
  const dayKey = (d = new Date()) => [d.getFullYear(), String(d.getMonth()+1).padStart(2,'0'), String(d.getDate()).padStart(2,'0')].join('-');
  function visit(book, chapter, verse) {
    const place = makePlace(book,chapter,verse), key = keyOf(place), today = dayKey(), a = archive();
    if (a.journal.history[0] && keyOf(a.journal.history[0]) === key && a.journal.activeDates?.includes(today) && a.preferences.edition === place.edition && a.preferences.book === book && a.preferences.chapter === String(chapter)) return;
    update(({journal:j,preferences:p}) => {
      j.history = [place, ...j.history.filter(item => keyOf(item) !== key)].slice(0,150);
      j.activeDates = [...new Set([...(j.activeDates || []), today])].sort();
      Object.assign(p,{edition:place.edition,book,chapter:String(chapter)});
    });
  }
  function streak(dates) {
    const days = new Set(dates), d = new Date();
    let n = 0;
    if (!days.has(dayKey(d))) d.setDate(d.getDate()-1);
    while (days.has(dayKey(d))) { n++; d.setDate(d.getDate()-1); }
    return n;
  }
  const colors = { 'None':'transparent', 'Yellow':'#f6d66688', 'Green':'#81c89d88', 'Blue':'#80b6e688', 'Pink':'#ef9dba88' };
  function record(book,ch,v) {
    const key = storageKey();
    if (cachedKey !== key) { cachedKey=key; cachedJournal=archive().journal; }
    return cachedJournal.records[keyOf(makePlace(book,ch,v))];
  }
  function markedText(book,ch,v,text) {
    const marks = record(book,ch,v)?.marks;
    if (!marks?.length) return esc(text);
    let index = -1;
    return text.split(/(\s+)/u).map(part => {
      if (!part || /^\s/u.test(part)) return part;
      index++;
      const active = marks.filter(m => index >= m.start && index <= m.end);
      const tint = active.filter(m => m.color !== 'None').pop()?.color;
      const underline = active.some(m => m.underline);
      return active.length ? '<span style="background:'+ (colors[tint] || 'transparent') +';text-decoration:'+(underline?'underline':'none')+'">'+esc(part)+'</span>' : esc(part);
    }).join('');
  }

  // Use text nodes for all imported notes, verse text and server-provided strings.
  function el(tag, text, cls) {
    const e = document.createElement(tag);
    if (text != null) e.textContent = text;
    if (cls) e.className = cls;
    return e;
  }
  function button(label, action) {
    const e = el('button',label);
    e.type = 'button';
    e.onclick = async () => {
      if (e.disabled) return;
      e.disabled = true;
      try { await action(); } catch (err) { alert(err.message); }
      finally { e.disabled = false; }
    };
    return e;
  }
  function group(parent, title) {
    const g = el('section',null,'personal-group');
    g.append(el('h3',title)); parent.append(g); return g;
  }
  const row = (...items) => { const r = el('div',null,'personal-row'); r.append(...items); return r; };
  function field(label, input) {
    const wrap = el('label'); wrap.append(el('span',label),input); return wrap;
  }
  const input = (type,value='') => { const i = el('input'); i.type=type; i.value=value; return i; };
  const check = (label,on) => { const i=input('checkbox'); i.checked=on; const wrap=el('label',null,'personal-check'); wrap.append(i,document.createTextNode(label)); return [wrap,i]; };
  function page(title,back) {
    const main = document.querySelector('#main'), box = el('article',null,'personal');
    if (back) box.append(button('‹ Back',back));
    box.append(el('h1',title)); main.replaceChildren(box); main.scrollTop = 0; window.scrollTo(0,0);
    return box;
  }
  function openPlace(p) { return go(p.book,p.chapter,p.verse,p.edition); }
  async function verseEditor(book,chapter,verse) {
    const place = makePlace(book,chapter,verse), key = keyOf(place), box = page(ref(book,chapter,verse),()=>openPlace(place));
    const r = archive().journal.records[key] || {bookmark:false,comment:'',marks:[]};
    const content = (await getBook(place.edition,book))[chapter]?.find(line => String(line[0]) === String(verse))?.[1] || '';
    if (!box.isConnected) return;
    const words = content.trim().split(/\s+/u).filter(Boolean);
    box.append(el('p',content,'personal-verse'));
    const [bmControl,bm] = check('Bookmark',r.bookmark), note = el('textarea');
    note.rows=4; note.value=r.comment; box.append(bmControl,field('Personal commentary',note));
    const options = () => {
      const s = el('select'); words.forEach((w,i) => s.add(new Option((i+1)+'. '+w,String(i)))); return s;
    };
    const marks = group(box,'Markup'), marksList = el('div');
    function redraw() {
      marksList.replaceChildren();
      r.marks.forEach((m,i) => {
        const sample = el('span',words.slice(m.start,m.end+1).join(' ') || (m.start+1)+'–'+(m.end+1)+'. word');
        sample.style.backgroundColor = colors[m.color] || 'transparent';
        if (m.underline) sample.style.textDecoration='underline';
        marksList.append(row(sample,button('Delete',()=>{r.marks.splice(i,1); redraw();})));
      });
    }
    if (words.length) {
      const start=options(), end=options(), color=el('select');
      Object.keys(colors).forEach(c=>color.add(new Option(c,c))); color.value='Yellow';
      const [ulWrap,ul]=check('Underline',false);
      start.onchange=()=>{ if (+end.value < +start.value) end.value = start.value; };
      marks.append(row(field('First word',start),field('Last word',end)),button('Select whole verse',()=>{ start.value='0';end.value=String(words.length-1); }),row(field('Background',color),ulWrap),button('Add markup',()=>{
        if (+end.value < +start.value) throw Error('The last word is after the first.');
        if (color.value==='None' && !ul.checked) throw Error('Choose background or underdraw.');
        r.marks.push({start:+start.value,end:+end.value,color:color.value,underline:ul.checked}); redraw();
      }));
    }
    marks.append(marksList); redraw();
    box.append(button('Save',()=>{
      update(({journal}) => {
        r.bookmark=bm.checked; r.comment=note.value;
        if (r.bookmark || r.comment || r.marks.length) journal.records[key]=r; else delete journal.records[key];
      });
      return openPlace(place);
    }));
  }
  function listPlaces(history) {
    const a=archive();
    const box=page(history?'Passage history':'Notes and bookmarks',home);
    const items=history ? a.journal.history.map(p=>[p,'']) : Object.entries(a.journal.records)
      .filter(([,r]) => r.comment || r.bookmark || r.marks.length)
      .map(([k,r]) => [fromKey(k),[r.bookmark?'Bookmark':'', r.comment, r.marks.length?r.marks.length+' marking':''].filter(Boolean).join(' · ')]);
    if (!items.length) box.append(el('p',history?'You don’t have a reading history yet.':'You don’t have saved notes or bookmarks yet.'));
    for (const [p,detail] of items) {
      box.append(button(p.edition+' · '+ref(p.book,p.chapter,p.verse),()=>openPlace(p)));
      if (detail) box.append(el('p',detail));
    }
  }
  const sequence = (book,n,title) => Array.from({length:n},(_,i)=>[book,i+1,title+' '+(i+1)]);
  const plans = [
    {id:'prayer-5',title:'Five days of prayer',days:[
      ['Matt',6,'Prayer in silence'],['Luke',11,'Teach us to pray'],['Phil',4,'Request and Thanksgiving'],['Dan',6,'Keep in prayer'],['John',17,'The Prayer of Jesus']]},
    {id:'psalms-7',title:'A week with the psalms',days:[
      [1,'The two roads'],[23,'The Lord is my shepherd'],[46,'Sanctuary'],[51,'Repentance'],[103,'Thanksgiving'],[121,'Where’s my help coming from?'],[139,'Isten ismer engem']].map(([c,t])=>['Ps',c,t])},
    {id:'john-21',title:'John’s Gospel in 21 days',days:sequence('John',21,'John')},
    {id:'proverbs-31',title:'31 days with Proverbs',days:sequence('Prov',31,'Proverbs')}
  ];
  const swiftEpoch = 978307200000;
  function alignedDate(next=0) {
    const d = new Date(); d.setHours(0,0,0,0); d.setDate(d.getDate()-Math.max(next,0)); return (d.getTime()-swiftEpoch)/1000;
  }
  function toggleIn(arr,value) { return arr.includes(value) ? arr.filter(x => x !== value) : [...arr,value]; }
  function catalog(savedOnly=false) {
    const box=page('Reading plans',home), j=archive().journal;
    const [wrap,cb]=check('Only the plans set aside',savedOnly);
    cb.onchange=()=>catalog(cb.checked); box.append(wrap);
    const showing=plans.filter(p=>!savedOnly || j.savedPlans?.includes(p.id));
    if (!showing.length) box.append(el('p','You don’t have a plan yet.'));
    for (const p of showing) box.append(button(p.title+' · '+(j.planDays?.[p.id]?.length ?? 0)+' / '+p.days.length+' nap',()=>plan(p)));
  }
  function plan(p) {
    const j=archive().journal, id=p.id, done=j.planDays?.[id], paused=j.pausedPlans?.includes(id);
    const box=page(p.title,()=>catalog()), next=p.days.findIndex((_,i)=>!done?.includes(i));
    const edit = fn => { update(a=>fn(a.journal)); refreshReminder(); plan(p); };
    box.append(button(j.savedPlans?.includes(id)?'Remove from the plans set aside':'I’ll save it for later',()=>edit(j=>{j.savedPlans=toggleIn(j.savedPlans || [],id);})));
    if (done) {
      box.append(el('p',done.length+' / '+p.days.length+' days completed'));
      const bar=el('progress'); bar.max=p.days.length; bar.value=done.length; box.append(bar);
      if (next<0) box.append(button('Restart',()=>{ if (confirm('Are you starting this plan again? The indication of earlier days will be deleted.')) edit(j=>{j.planDays[id]=[];(j.planStartDates ||= {})[id]=alignedDate();}); }));
      else if (!paused) {
        const due = new Date((j.planStartDates?.[id] ?? alignedDate(next))*1000+swiftEpoch);
        due.setDate(due.getDate()+next);
        box.append(el('p','Next reading · '+due.toLocaleDateString('en-US')),button('Continue · '+(next+1)+'. nap',()=>planDay(p,next)));
        if (dayKey(due)<dayKey()) box.append(button('Change for today',()=>edit(j=>{(j.planStartDates ||= {})[id]=alignedDate(next);})));
      }
      if (next>=0) box.append(button(paused?'Continuing the plan stopped':'Stop Plan',()=>edit(j=>{
        j.pausedPlans=toggleIn(j.pausedPlans || [],id); if (paused) (j.planStartDates ||= {})[id]=alignedDate(next);
      })));
    } else box.append(button('Start plan',()=>edit(j=>{(j.planDays ||= {})[id]=[]; (j.planStartDates ||= {})[id]=alignedDate();})));
    const days=group(box,'Read');
    p.days.forEach((d,i)=>days.append(button((done?.includes(i)?'✓ ':'')+(i+1)+'. nap · '+d[2],()=>planDay(p,i))));
  }
  async function planDay(p,i) {
    const [book,ch,title]=p.days[i], box=page(title,()=>plan(p));
    let verses, edition;
    for (edition of new Set([state.translation,'KJV'])) {
      try { verses=(await getBook(edition,book))[ch]; } catch { /* unavailable in this edition */ }
      if (verses?.length) break;
    }
    if (!box.isConnected) return;
    if (!verses?.length) {box.append(el('p','This chapter cannot be reached.'));return;}
    box.append(el('h3',ref(book,ch,1)+' · '+edition));
    for (const [v,t] of verses) box.append(el('p',v+'  '+t,'personal-verse'));
    const j=archive().journal;
    if (!j.pausedPlans?.includes(p.id)) box.append(button(j.planDays?.[p.id]?.includes(i)?'Read · withdrawal':'Mark day as read',()=>{
      update(({journal:j})=>{
        const days=(j.planDays ||= {}), before=days[p.id] || [];
        if ((j.planStartDates ||= {})[p.id]==null) j.planStartDates[p.id]=alignedDate(p.days.findIndex((_,n)=>!before.includes(n)));
        days[p.id]=toggleIn(before,i).sort((a,b)=>a-b);
        j.activeDates=[...new Set([...(j.activeDates || []),dayKey()])].sort();
      });
      refreshReminder(); plan(p);
    }));
    box.append(button('Open in the reader',()=>go(book,ch,1,edition)));
  }
  function restoreEvent() { window.dispatchEvent(new Event('personalrestore')); refreshReminder(); }
  function download(filename,content,mimeType) {
    if (window.BibliaAndroid?.saveFile) return window.BibliaAndroid.saveFile(filename,content,mimeType);
    const link=el('a'), url=URL.createObjectURL(new Blob([content],{type:mimeType}));
    link.href=url; link.download=filename; document.body.append(link); link.click(); link.remove();
    setTimeout(()=>URL.revokeObjectURL(url),60000);
  }
  function transfer() {
    const box=page('Data collection',home);
    box.append(el('p','Save contains your notes, markings, bookmarks, history, reading plans and settings.'));
    box.append(button('Export to File',()=>download('Biblia-mentes.json',JSON.stringify(archive()),'application/json')));
    const previous=localStorage.getItem(storageKey()+'.previous');
    if(previous)box.append(button('Restore previous automatic backup',()=>{
      if(!confirm('Will you restore the previous rescue?'))return;
      writeArchive(storageKey(),validated(JSON.parse(previous)));queueSync();restoreEvent();
    }));
    const pick=input('file'); pick.accept='.json,application/json'; box.append(field('Import from file',pick));
    pick.onchange=async()=>{
      const file=pick.files[0], key=storageKey();
      try {
        if (!file) return;
        const parsed=JSON.parse(await file.text());
        const data=validated(parsed.journal ? parsed : {journal:parsed,preferences:prefs()});
        if (key===storageKey() && confirm('You’re replacing current reading data with the backup?')) {
          writeArchive(key,data); queueSync(); restoreEvent(); box.append(el('p','Save Loaded.'));
        }
      } catch(err){ alert(err.message); }
      finally {pick.value='';}
    };
  }
  function reminderData() {
    const {journal:j,preferences:p}=archive();
    const active=plans.some(plan=>j.planDays?.[plan.id] && !j.pausedPlans?.includes(plan.id) && j.planDays[plan.id].length<plan.days.length);
    const verse=p['remind.verse']==='1', plan=p['remind.plan']==='1' && active;
    return {minute:(verse||plan)? Math.min(1439,Math.max(0,Number(p['remind.minute'] ?? 480))) : -1,
      title:plan?'Today’s reading':'Daily verse', body:verse && plan?'Today’s spell and the next part of your reading plan are waiting.':plan?'Continue with your reading plan.':'Read today’s verb.'};
  }
  function refreshReminder() {
    const r=reminderData();
    if (window.BibliaAndroid?.setReminder) window.BibliaAndroid.setReminder(r.minute,r.title,r.body);
  }
  function reminders() {
    const box=page('Reminders',home), p=prefs(), n=Number(p['remind.minute'] || 480);
    const [verseWrap,verse]=check('Daily verse',p['remind.verse']==='1'), [planWrap,plan]=check('Active Reading Plan',p['remind.plan']==='1');
    const clock=input('time',String(Math.floor(n/60)).padStart(2,'0')+':'+String(n%60).padStart(2,'0'));
    box.append(verseWrap,planWrap,field('Daily alarm',clock));
    function save() {
      if (!clock.value) return;
      const [h,m]=clock.value.split(':').map(Number);
      setPrefs({'remind.verse':verse.checked?'1':'0','remind.plan':plan.checked?'1':'0','remind.minute':h*60+m});
      refreshReminder();
    }
    verse.onchange=plan.onchange=clock.onchange=save;
    if (!window.BibliaAndroid?.setReminder) {
      box.append(el('p','Add the alarm to your calendar for a notice that works next to the closed web app. Update the calendar entry when changing it.'));
      box.append(button('Download daily alarm for calendar',()=>{
        const r=reminderData(); if(r.minute<0) throw Error('Turn on the daily verb or start a reading plan and turn on its alarm.');
        const d=new Date(); d.setHours(Math.floor(r.minute/60),r.minute%60,0,0); if(d<=new Date()) d.setDate(d.getDate()+1);
        const start=dayKey(d).replaceAll('-','')+'T'+clock.value.replace(':','')+'00';
        const stamp=new Date().toISOString().replace(/[-:]/g,'').split('.')[0]+'Z';
        const lines=['BEGIN:VCALENDAR','VERSION:2.0','PRODID:-//Bible//EN','BEGIN:VEVENT','UID:daily-verse-reminder','DTSTAMP:'+stamp,'DTSTART:'+start,'DURATION:PT5M','RRULE:FREQ=DAILY','SUMMARY:'+r.title,'DESCRIPTION:'+r.body,'BEGIN:VALARM','TRIGGER:PT0M','ACTION:DISPLAY','DESCRIPTION:'+r.body,'END:VALARM','END:VEVENT','END:VCALENDAR',''];
        download('Biblia-emlekezteto.ics',lines.join('\r\n'),'text/calendar');
      }));
    }
  }
  function home() {
    const box=page('Personal'), j=archive().journal;
    const active=streak(j.activeDates || []);
    box.append(el('p','Reading series · '+active+' nap'));
    box.append(button('Reading plans',()=>catalog()),button('Notes and bookmarks',()=>listPlaces(false)),
      button('Passage history',()=>listPlaces(true)),button('Reminders',reminders),button('Data collection',transfer));
  }
  const style=el('style');
  style.textContent='.personal{max-width:48rem;margin:auto}.personal button,.personal label,.personal input,.personal select,.personal textarea{font:inherit}.personal button{margin:.22rem .25rem .22rem 0}.personal>button,.personal-group>button{display:block;text-align:left}.personal>button:not(:first-child),.personal-group>button{width:100%;border-bottom:1px solid var(--line);border-radius:0}.personal label:not(.personal-check){display:grid;gap:.3rem;margin:.6rem 0;min-width:0}.personal select,.personal input,.personal textarea{max-width:100%;box-sizing:border-box;color:inherit;background:var(--surface,Canvas);border:1px solid #8888;border-radius:.45rem;padding:.48rem}.personal textarea{width:100%}.personal-check{display:flex;align-items:center;gap:.55rem;margin:.65rem 0}.personal-row{display:flex;align-items:center;gap:.65rem;flex-wrap:wrap}.personal-group{padding:.6rem 0;border-bottom:1px solid #8884}.personal p{overflow-wrap:anywhere;white-space:pre-wrap}.personal-verse{font:1.2rem/1.55 Georgia,serif}.personal progress{display:block;width:100%}';
  document.head.append(style);
  Object.assign(window,{
    personalHome:home,personalVerse:verseEditor,personalVisit:visit,personalText:markedText,
    personalPrefs:prefs,setPersonalPrefs:setPrefs,personalRecord:record,
    personalMark:(b,c,v)=>colors[record(b,c,v)?.marks?.at(-1)?.color] || '',
    personalPlans:()=>catalog(),personalReminders:reminders,personalTransfer:transfer
  });
})();
