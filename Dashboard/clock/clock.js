const ALARM_SOUNDS={classic:'Classic beeping',chime:'Soft chime',digital:'Digital alarm',rise:'Raising melody'};
const WEEKDAYS=['Sun','Mon','Tue','Wed','Thu','Fri','Sat'];
const clockId=()=>typeof crypto?.randomUUID==='function'?crypto.randomUUID():Date.now().toString(36)+Math.random().toString(36).slice(2);
const cleanAlarmDays=days=>Array.isArray(days)?[...new Set(days.filter(d=>Number.isInteger(d)&&d>=0&&d<=6))].sort():[];
function alarmDays(alarm){return Array.isArray(alarm.days)?cleanAlarmDays(alarm.days):alarm.repeat?[0,1,2,3,4,5,6]:[];}
function alarmDaysLabel(days){if(days.length===7)return 'Every day';if(days.join(',')==='1,2,3,4,5')return 'Weekend';if(days.join(',')==='0,6')return 'Weekend';return [1,2,3,4,5,6,0].filter(d=>days.includes(d)).map(d=>WEEKDAYS[d]).join(', ');}

/* Clock functions: absolute time stamps, permanent condition; the view does not stop measurement. */
const CLOCK_KEY='dashboard.clock.v1';
const clockDefaults=()=>({sw:{elapsed:0,started:null,laps:[]},timer:{duration:300000,remaining:300000,end:null,active:false},alarms:[],sound:true,alerts:[],customSounds:[]});
let clockState=clockDefaults();
try {
  const saved=JSON.parse(localStorage.getItem(CLOCK_KEY)||'null');
  if(saved&&typeof saved==='object') {
    const finite=n=>typeof n==='number'&&Number.isFinite(n)&&n>=0;
    if(saved.sw&&finite(saved.sw.elapsed)&&(saved.sw.started===null||finite(saved.sw.started)))clockState.sw={elapsed:saved.sw.elapsed,started:saved.sw.started,laps:Array.isArray(saved.sw.laps)?saved.sw.laps.filter(finite).slice(-100):[]};
    if(saved.timer&&finite(saved.timer.duration)&&saved.timer.duration<=359999000&&finite(saved.timer.remaining)&&(saved.timer.end===null||finite(saved.timer.end)))clockState.timer={duration:saved.timer.duration,remaining:saved.timer.remaining,end:saved.timer.end,active:!!saved.timer.active};
    if(Array.isArray(saved.alarms))clockState.alarms=saved.alarms.filter(a=>a&&typeof a.id==='string'&&/^([01]\d|2[0-3]):[0-5]\d$/.test(a.time)&&finite(a.next)).slice(0,30).map(a=>({...a,label:String(a.label||'Wake up').slice(0,60),enabled:!!a.enabled,days:alarmDays(a),repeat:alarmDays(a).length>0,sound:typeof a.sound==="string"?a.sound:"classic"}));
    if(Array.isArray(saved.alerts))clockState.alerts=saved.alerts.filter(a=>a&&typeof a.id==='string'&&['timer','alarm'].includes(a.type)&&finite(a.at)).slice(-20);
    clockState.customSounds=Array.isArray(saved.customSounds)?saved.customSounds.filter(s=>s&&typeof s.id==='string'&&s.id.startsWith('custom-')&&typeof s.name==='string').map(s=>({id:s.id,name:s.name.slice(0,160)})):[];
    clockState.sound=saved.sound!==false;
  }
} catch {}
function syncDisplayAlarms(fired){
  if(!new URLSearchParams(location.search).has('windows'))return;
  fetch('/display/alarms',{method:'POST',headers:{'Content-Type':'application/json','X-Dashboard-Token':'__CALENDAR_SESSION_TOKEN__'},body:JSON.stringify({alarms:clockState.alarms.filter(a=>a.enabled).map(a=>a.next),...(fired===undefined?{}:{fired})})}).catch(()=>{});
}
const saveClock=()=>{try{localStorage.setItem(CLOCK_KEY,JSON.stringify(clockState));}catch{}syncDisplayAlarms();};
const clockDuration=(ms,centiseconds=false)=>{
  const n=Math.max(0,Math.floor(ms)),seconds=Math.floor(n/1000),hours=Math.floor(seconds/3600),minutes=Math.floor(seconds/60)%60;
  return pad(hours)+':'+pad(minutes)+':'+pad(seconds%60)+(centiseconds?'.'+pad(Math.floor(n%1000/10)):'');
};
const swElapsed=(now=Date.now())=>clockState.sw.elapsed+(clockState.sw.started===null?0:Math.max(0,now-clockState.sw.started));
const timerRemaining=(now=Date.now())=>clockState.timer.end===null?clockState.timer.remaining:Math.max(0,clockState.timer.end-now);
function nextAlarm(time,now=Date.now(),days=[]) {
  const [h,m]=time.split(':').map(Number),d=new Date(now),selected=cleanAlarmDays(days);
  for(let offset=0;offset<=7;offset++){
    const candidate=new Date(d.getFullYear(),d.getMonth(),d.getDate()+offset,h,m,0,0);
    if(candidate.getTime()>now&&(!selected.length||selected.includes(candidate.getDay())))return candidate.getTime();
  }
  throw Error('Not found next alarm day.');
}
let clockTab='stopwatch',clockAnimating=false,clockAnimation=null,audioContext=null,lastBeep=0,miniMarkup='',alertMarkup='',alarmMarkup='';
function clockAudioReady(){return audioContext?.state==='running';}
async function unlockClockAudio(){
  if(!clockState.sound)return;
  try {
    const AudioClass=window.AudioContext||window.webkitAudioContext;
    if(!AudioClass)return;
    if(!audioContext)audioContext=new AudioClass();
    if(audioContext.state!=='running')await audioContext.resume();
  } catch {}
  renderSoundControl();
}
function renderSoundControl(){
  $('#clocksound').textContent=!clockState.sound?'Sound off':clockAudioReady()?'Sound on':'Turn on the audio';
  $('#clocksound').setAttribute('aria-pressed',String(clockState.sound&&clockAudioReady()));
}
let activeSoundNodes=new Set(),previewing=false,previewEpoch=0,soundEpoch=0,previewTimer=null;
const decodedAlarmSounds=new Map();
function alarmSoundName(id){return ALARM_SOUNDS[id]||clockState.customSounds.find(s=>s.id===id)?.name||ALARM_SOUNDS.classic;}
function clockSoundDB(){return new Promise((resolve,reject)=>{const r=indexedDB.open('dashboard.alarmSounds',1);r.onupgradeneeded=()=>r.result.createObjectStore('sounds',{keyPath:'id'});r.onsuccess=()=>resolve(r.result);r.onerror=()=>reject(r.error);});}
async function storedAlarmSound(id){
  const db=await clockSoundDB();
  try{return await new Promise((resolve,reject)=>{const tx=db.transaction('sounds','readonly'),r=tx.objectStore('sounds').get(id);r.onsuccess=()=>resolve(r.result);r.onerror=()=>reject(r.error);});}finally{db.close();}
}
async function storeAlarmSound(record){
  const db=await clockSoundDB();
  try{await new Promise((resolve,reject)=>{const tx=db.transaction('sounds','readwrite');tx.objectStore('sounds').put(record);tx.oncomplete=()=>resolve();tx.onerror=()=>reject(tx.error);tx.onabort=()=>reject(tx.error);});}finally{db.close();}
}
async function decodeAlarmSound(id){
  if(decodedAlarmSounds.has(id))return decodedAlarmSounds.get(id);
  const record=await storedAlarmSound(id);if(!record)throw Error('The saved audio file is not found.');
  const buffer=await audioContext.decodeAudioData(await record.file.arrayBuffer());decodedAlarmSounds.set(id,buffer);return buffer;
}
function renderAlarmSoundOptions(selected=$('#alarmsound').value){
  $('#alarmsound').innerHTML=Object.entries(ALARM_SOUNDS).map(([id,label])=>`<option value="${id}">${esc(label)}</option>`).join('')+clockState.customSounds.map(s=>`<option value="${esc(s.id)}">My own: ${esc(s.name)}</option>`).join('');
  $('#alarmsound').value=ALARM_SOUNDS[selected]||clockState.customSounds.some(s=>s.id===selected)?selected:'classic';
}
function stopClockSound(){
  ++soundEpoch;
  for(const node of activeSoundNodes){try{node.stop();}catch{}try{node.disconnect();}catch{}}
  activeSoundNodes.clear();previewing=false;++previewEpoch;clearTimeout(previewTimer);
  $('#alarmpreview').textContent='Sound test';
}
function soundNode(node){activeSoundNodes.add(node);node.onended=()=>{activeSoundNodes.delete(node);try{node.disconnect();}catch{}};return node;}
function presetAlarmSound(id){
  if(!clockAudioReady())return;
  const notes={classic:[[660,0,.18],[880,.25,.18],[660,.5,.18]],chime:[[523.25,0,.65],[659.25,.3,.65],[783.99,.6,.8]],digital:[[1000,0,.09],[1000,.15,.09],[1000,.3,.09],[1400,.6,.12],[1400,.8,.12]],rise:[[440,0,.22],[554.37,.24,.22],[659.25,.48,.22],[880,.72,.4]]}[id]||[[660,0,.2],[880,.3,.2]];
  const at=audioContext.currentTime;
  for(const [frequency,offset,duration] of notes){
    const node=soundNode(audioContext.createOscillator()),gain=audioContext.createGain(),start=at+offset;
    node.type=id==='digital'?'triangle':'sine';node.frequency.value=frequency;
    gain.gain.setValueAtTime(.0001,start);gain.gain.exponentialRampToValueAtTime(id==='chime'?.16:.13,start+.012);gain.gain.exponentialRampToValueAtTime(.0001,start+duration);
    node.connect(gain);gain.connect(audioContext.destination);node.start(start);node.stop(start+duration+.02);
    const ended=node.onended;node.onended=()=>{ended();gain.disconnect();};
  }
}
async function playAlarmSound(id='classic',preview=false){
  if(!clockState.sound||!clockAudioReady())return;
  if(activeSoundNodes.size)return;
  const epoch=soundEpoch;
  if(ALARM_SOUNDS[id]){presetAlarmSound(id);return;}
  try {
    const buffer=await decodeAlarmSound(id);
    if(epoch!==soundEpoch||!clockState.sound)return;
    const node=soundNode(audioContext.createBufferSource()),gain=audioContext.createGain();node.buffer=buffer;gain.gain.value=.55;node.connect(gain);gain.connect(audioContext.destination);node.start();
    if(preview)node.stop(audioContext.currentTime+Math.min(buffer.duration,8));
    const ended=node.onended;node.onended=()=>{ended();gain.disconnect();};
  }catch(err){if(epoch!==soundEpoch)return;$('#alarmsoundstatus').textContent=err.message+' It’s a classic sound.';presetAlarmSound('classic');}
}
function clockBeep(){if(!previewing)playAlarmSound(clockState.alerts[0]?.sound||'classic');}

function addClockAlert(type,label,at=Date.now(),sound="classic"){
  if(type==='alarm')syncDisplayAlarms(at);
  if(previewing)stopClockSound();
  clockState.alerts.push({id:clockId(),type,label,at,sound});
  clockState.alerts=clockState.alerts.slice(-20);lastBeep=0;
}
function checkClockDue(now=Date.now()) {
  let changed=false;
  if(clockState.timer.active&&clockState.timer.end!==null&&now>=clockState.timer.end){
    const end=clockState.timer.end;clockState.timer.end=null;clockState.timer.remaining=0;clockState.timer.active=false;
    addClockAlert('timer','Timer expired',end);changed=true;
  }
  for(const alarm of clockState.alarms){
    if(!alarm.enabled||now<alarm.next)continue;
    addClockAlert('alarm',alarm.label,alarm.next,alarm.sound||'classic');
    if(alarmDays(alarm).length)alarm.next=nextAlarm(alarm.time,now,alarmDays(alarm));else alarm.enabled=false;
    changed=true;
  }
  if(changed){saveClock();renderAlarms();renderClockControls();}
  if(clockState.alerts.length&&now-lastBeep>=2500){clockBeep();lastBeep=now;}
}
function renderClockAlert(){
  const alert=clockState.alerts[0];
  if(!alert){if(!$('#clockalert').hidden)$('#clockalert').hidden=true;alertMarkup='';return;}
  const alertParent=$('#clockview').open?$('#clockview'):$('#reader').open?$('#reader'):$('#weatherdialog')?.open?$('#weatherdialog'):$('#weekdialog')?.open?$('#weekdialog'):$('#calendardialog')?.open?$('#calendardialog'):document.body;
  if($('#clockalert').parentElement!==alertParent)alertParent.append($('#clockalert'));
  const key=JSON.stringify(alert)+'|'+clockState.alerts.length+'|'+clockState.sound+'|'+clockAudioReady();
  if(key===alertMarkup)return;alertMarkup=key;
  $('#clockalerttype').textContent=alert.type==='timer'?'TIME IS UP':'ALARM';
  $('#clockalerttitle').textContent=alert.label;
  $('#clockalertinfo').textContent=new Date(alert.at).toLocaleTimeString('en-US',{hour:'2-digit',minute:'2-digit'})+(clockState.alerts.length>1?` · more ${clockState.alerts.length-1} signal`:'')+(clockState.sound&&!clockAudioReady()?' · Open the clock to the sound and turn on the sound.':'');
  $('#clocksnooze').hidden=alert.type!=='alarm';
  // The dialog top layer also shows and remains available.
  $('#clockalert').hidden=false;
}
function clockSetTab(name,focus=false){
  if(!['stopwatch','timer','alarms'].includes(name))return;
  clockTab=name;
  document.querySelectorAll('[data-clocktab]').forEach(b=>{const on=b.dataset.clocktab===name;b.setAttribute('aria-selected',String(on));b.tabIndex=on?0:-1;});
  for(const key of ['stopwatch','timer','alarms'])$('#pane-'+key).hidden=key!==name;
  if(focus)$('#tab-'+name).focus();
  renderClockControls();renderAlarms();clockTick();
}
function clockClip(){
  const r=$('#time').getBoundingClientRect();
  return `inset(${Math.max(0,r.top)}px ${Math.max(0,innerWidth-r.right)}px ${Math.max(0,innerHeight-r.bottom)}px ${Math.max(0,r.left)}px round 14px)`;
}
async function openClock(tab='stopwatch'){
  unlockClockAudio();
  if($('#clockview').open){clockSetTab(tab);return;}
  if(clockAnimating)return;
  clockSetTab(tab);$('#clockview').showModal();renderClockAlert();
  if(!matchMedia('(prefers-reduced-motion: reduce)').matches){
    clockAnimating=true;
    clockAnimation=$('#clockview').animate([{clipPath:clockClip(),opacity:.45},{clipPath:'inset(0px 0px 0px 0px round 0px)',opacity:1}],{duration:420,easing:'cubic-bezier(.2,.75,.2,1)'});
    try{await clockAnimation.finished;}catch{}clockAnimating=false;
  }
  $('#tab-'+tab).focus();
}
async function closeClock(){
  if(!$('#clockview').open||clockAnimating)return;
  if(!matchMedia('(prefers-reduced-motion: reduce)').matches){
    clockAnimating=true;
    clockAnimation=$('#clockview').animate([{clipPath:'inset(0px 0px 0px 0px round 0px)',opacity:1},{clipPath:clockClip(),opacity:.3}],{duration:300,easing:'cubic-bezier(.4,0,.8,.3)'});
    try{await clockAnimation.finished;}catch{}clockAnimating=false;
  }
  $('#clockview').close();if($('#clockalert').parentElement!==document.body)document.body.append($('#clockalert'));
  alertMarkup='';renderClockAlert();$('#time').focus();
}
function renderClockControls(){
  const sw=clockState.sw,t=clockState.timer;
  const swLabel=sw.started!==null?'Pause':sw.elapsed?'Continue':'Start';if($('#swstart').textContent!==swLabel)$('#swstart').textContent=swLabel;
  $('#swlap').disabled=sw.started===null||sw.laps.length>=100;$('#swreset').disabled=sw.started===null&&!sw.elapsed;
  const timerLabel=t.end!==null?'Pause':t.active?'Continue':'Start';if($('#timerstart').textContent!==timerLabel)$('#timerstart').textContent=timerLabel;
  for(const id of ['timerhours','timerminutes','timerseconds'])$('#'+id).disabled=t.active;
  document.querySelectorAll('[data-duration]').forEach(b=>b.disabled=t.active);
  $('#sw-dot').hidden=sw.started===null;$('#timer-dot').hidden=!t.active;$('#alarm-dot').hidden=!clockState.alarms.some(a=>a.enabled);
  renderSoundControl();
}
function renderLaps(){
  const laps=clockState.sw.laps;
  $('#swlaps').innerHTML=laps.map((elapsed,i)=>`<li><span>${i+1}. round · ${clockDuration(elapsed-(laps[i-1]||0),true)}</span><b>${clockDuration(elapsed,true)}</b></li>`).reverse().join('');
}
function renderAlarms(){
  const alarms=[...clockState.alarms].sort((a,b)=>Number(b.enabled)-Number(a.enabled)||a.next-b.next);
  const markup=alarms.map(a=>`<div class="alarm-row ${a.enabled?'':'disabled'}" data-alarm="${esc(a.id)}"><span class="alarm-at">${esc(a.time)}</span><div class="alarm-description"><b>${esc(a.label)}</b><small>${alarmDays(a).length?esc(alarmDaysLabel(alarmDays(a))):a.enabled?new Date(a.next).toLocaleDateString('en-US',{month:'short',day:'numeric'}):'Once'} · ${esc(alarmSoundName(a.sound))}${a.enabled?'':' · kikapcsolva'}</small></div><button class="alarm-edit" type="button">Edit</button><button class="alarm-toggle" type="button" aria-pressed="${a.enabled}" aria-label="${esc(a.label)} ${a.enabled?'Disable':'Turn on'}">${a.enabled?'On':'Off'}</button><button class="alarm-delete" type="button" aria-label="${esc(a.label)} Delete">✕</button></div>`).join('')||'<p class="alarm-empty">There’s no alarm yet.</p>';
  if(markup!==alarmMarkup){$('#alarmlist').innerHTML=markup;alarmMarkup=markup;}
  $('#alarm-dot').hidden=!alarms.some(a=>a.enabled);
}
function clockTick(){
  const now=Date.now(),d=new Date(now);checkClockDue(now);
  if($('#clockview').open){
    const hourMinute=hm(d),second=pad(d.getSeconds());
    if($('#fullhm').textContent!==hourMinute)$('#fullhm').textContent=hourMinute;
    if($('#fullsec').textContent!==second)$('#fullsec').textContent=second;
    const date=d.toLocaleDateString('en-US',{weekday:'long',year:'numeric',month:'long',day:'numeric'});
    if($('#fulldate').textContent!==date)$('#fulldate').textContent=date;
    if(clockTab==='stopwatch'){
      const text=clockDuration(swElapsed(now),true),[whole,fraction]=text.split('.');
      $('#swtime').innerHTML=whole+'<span>.'+fraction+'</span>';
    }
    if(clockTab==='timer')$('#timertime').textContent=clockDuration(Math.ceil(timerRemaining(now)/1000)*1000);
  }
  const mini=[];const sw=clockState.sw,t=clockState.timer;
  if(sw.started!==null||sw.elapsed)mini.push(`<button type="button" class="clock-mini ${sw.started===null?'paused':''}" data-clockopen="stopwatch" aria-label="Open Stop"><i></i><span>Stopwatch${sw.started===null?' · break':''}</span><b>${clockDuration(swElapsed(now))}</b></button>`);
  if(t.active)mini.push(`<button type="button" class="clock-mini ${t.end===null?'paused':''}" data-clockopen="timer" aria-label="Open Timer"><i></i><span>Timer${t.end===null?' · break':''}</span><b>${clockDuration(Math.ceil(timerRemaining(now)/1000)*1000)}</b></button>`);
  const upcoming=clockState.alarms.filter(a=>a.enabled).sort((a,b)=>a.next-b.next)[0];
  if(upcoming)mini.push(`<button type="button" class="clock-mini" data-clockopen="alarms" aria-label="Open next alarm"><i></i><span>Alarms</span><b>${esc(upcoming.time)}${new Date(upcoming.next).toDateString()!==d.toDateString()?' · '+new Date(upcoming.next).toLocaleDateString('en-US',{weekday:'short'}):''}</b></button>`);
  const markup=mini.join('');if(markup!==miniMarkup){$('#clockmini').innerHTML=markup;miniMarkup=markup;}
  renderClockAlert();
}
$('#time').addEventListener('click',e=>{e.stopPropagation();openClock();});
$('#clockmini').addEventListener('click',e=>{e.stopPropagation();const b=e.target.closest('[data-clockopen]');if(b)openClock(b.dataset.clockopen);});
$('#clockview').addEventListener('click',e=>{e.stopPropagation();const b=e.target.closest('[data-clocktab],[data-clockopen]');if(b)clockSetTab(b.dataset.clocktab||b.dataset.clockopen);});
$('#clockview').addEventListener('cancel',e=>{e.preventDefault();closeClock();});
$('#clockclose').addEventListener('click',closeClock);
$('.clock-tabs').addEventListener('keydown',e=>{
  const tabs=['stopwatch','timer','alarms'];let i=tabs.indexOf(clockTab);
  if(e.key==='ArrowRight')i=(i+1)%tabs.length;else if(e.key==='ArrowLeft')i=(i+tabs.length-1)%tabs.length;else if(e.key==='Home')i=0;else if(e.key==='End')i=tabs.length-1;else return;
  e.preventDefault();clockSetTab(tabs[i],true);
});
$('#clocksound').addEventListener('click',async()=>{
  if(clockState.sound&&clockAudioReady()){clockState.sound=false;stopClockSound();}
  else {clockState.sound=true;await unlockClockAudio();clockBeep();}
  saveClock();renderSoundControl();alertMarkup='';clockTick();
});
$('#swstart').addEventListener('click',e=>{
  e.preventDefault();
  unlockClockAudio();const sw=clockState.sw;
  if(sw.started!==null){sw.elapsed=swElapsed();sw.started=null;}else sw.started=Date.now();
  saveClock();renderClockControls();clockTick();
});
$('#swreset').addEventListener('click',()=>{clockState.sw={elapsed:0,started:null,laps:[]};saveClock();renderLaps();renderClockControls();clockTick();});
$('#swlap').addEventListener('click',()=>{if(clockState.sw.started===null||clockState.sw.laps.length>=100)return;clockState.sw.laps.push(swElapsed());saveClock();renderLaps();});
function setTimerDuration(seconds){
  if(clockState.timer.active)return;
  clockState.timer={duration:seconds*1000,remaining:seconds*1000,end:null,active:false};
  $('#timerhours').value=Math.floor(seconds/3600);$('#timerminutes').value=Math.floor(seconds/60)%60;$('#timerseconds').value=seconds%60;
  $('#timererror').textContent='';saveClock();clockTick();
}
for(const button of document.querySelectorAll('[data-duration]'))button.addEventListener('click',()=>setTimerDuration(+button.dataset.duration));
for(const input of [$('#timerhours'),$('#timerminutes'),$('#timerseconds')])input.addEventListener('input',()=>{
  if(clockState.timer.active)return;
  if([$('#timerhours'),$('#timerminutes'),$('#timerseconds')].every(i=>i.validity.valid)){
    const seconds=+$('#timerhours').value*3600+(+$('#timerminutes').value)*60+(+$('#timerseconds').value);
    clockState.timer.duration=clockState.timer.remaining=seconds*1000;saveClock();clockTick();
  }
});
function startPauseTimer(e){
  e?.preventDefault();unlockClockAudio();checkClockDue();const t=clockState.timer;
  if(t.end!==null){t.remaining=timerRemaining();t.end=null;}
  else if(t.active){t.end=Date.now()+t.remaining;}
  else {
    const fields=[$('#timerhours'),$('#timerminutes'),$('#timerseconds')];
    const values=fields.map(i=>i.value.trim()===''?0:Number(i.value));
    if(values.some((v,i)=>!Number.isInteger(v)||v<0||v>(i===0?99:59))){$('#timererror').textContent='Hour: 0 - 99, min. and seconds: 0 * 59.';return;}
    const seconds=values[0]*3600+values[1]*60+values[2];
    if(seconds<1){$('#timererror').textContent='Give me at least one second.';return;}
    fields.forEach((input,i)=>input.value=values[i]);
    t.duration=t.remaining=seconds*1000;t.end=Date.now()+t.remaining;t.active=true;
    clockState.alerts=clockState.alerts.filter(a=>a.type!=='timer');
  }
  $('#timererror').textContent='';saveClock();renderClockControls();clockTick();
}
$('#timerstart').addEventListener('click',startPauseTimer);
$('#timerform').addEventListener('submit',startPauseTimer);
$('#timerform').addEventListener('keydown',e=>{if(e.key==='Enter'&&e.target.matches('input'))startPauseTimer(e);});
$('#timerreset').addEventListener('click',()=>{
  const t=clockState.timer;t.end=null;t.active=false;t.remaining=t.duration;
  clockState.alerts=clockState.alerts.filter(a=>a.type!=='timer');saveClock();renderClockControls();clockTick();
});
let editingAlarmId=null;
function alarmFormDays(){return [...document.querySelectorAll('input[name="alarmday"]:checked')].map(i=>+i.value);}
function alarmScheduleHint(){
  $('#alarmdays').hidden=!$('#alarmrepeat').checked;
  const days=$('#alarmrepeat').checked?alarmFormDays():[];
  $('#alarmschedulehint').textContent=$('#alarmrepeat').checked?(days.length?'Repeat: '+alarmDaysLabel(cleanAlarmDays(days))+'.':'Select at least one day.'):'Single indication at the following specified date.';
}
function resetAlarmForm(){
  editingAlarmId=null;$('#alarmsave').textContent='Add Alarm';$('#alarmcancel').hidden=true;$('#alarmlabel').value='';$('#alarmerror').textContent='';
}
function editAlarm(alarm){
  stopClockSound();editingAlarmId=alarm.id;$('#alarmtime').value=alarm.time;$('#alarmlabel').value=alarm.label;$('#alarmsound').value=alarm.sound||'classic';
  const days=alarmDays(alarm);$('#alarmrepeat').checked=days.length>0;
  document.querySelectorAll('input[name="alarmday"]').forEach(i=>i.checked=days.includes(+i.value));
  $('#alarmsave').textContent='Save Amendments';$('#alarmcancel').hidden=false;$('#alarmerror').textContent='';alarmScheduleHint();$('#alarmtime').focus();$('#alarmform').scrollIntoView({block:'nearest',behavior:'smooth'});
}
$('#alarmrepeat').addEventListener('change',alarmScheduleHint);
for(const input of document.querySelectorAll('input[name="alarmday"]')){input.setAttribute('aria-label',DAYS[+input.value]);input.parentElement.title=DAYS[+input.value];input.addEventListener('change',alarmScheduleHint);}
for(const button of document.querySelectorAll('[data-alarmdays]'))button.addEventListener('click',()=>{
  const days=button.dataset.alarmdays.split(',').map(Number);document.querySelectorAll('input[name="alarmday"]').forEach(i=>i.checked=days.includes(+i.value));alarmScheduleHint();
});
$('#alarmcancel').addEventListener('click',resetAlarmForm);
$('#alarmform').addEventListener('submit',e=>{
  e.preventDefault();unlockClockAudio();
  if(!editingAlarmId&&clockState.alarms.length>=30){$('#alarmerror').textContent='You may need to delete one to add a new one.';return;}
  const time=$('#alarmtime').value;if(!/^([01]\d|2[0-3]):[0-5]\d$/.test(time)){$('#alarmerror').textContent='Enter a valid date.';return;}
  const days=$('#alarmrepeat').checked?cleanAlarmDays(alarmFormDays()):[];
  if($('#alarmrepeat').checked&&!days.length){$('#alarmerror').textContent='Select at least one day to repeat.';return;}
  const previous=clockState.alarms.find(a=>a.id===editingAlarmId);
  const alarm={id:previous?.id||clockId(),time,label:$('#alarmlabel').value.trim()||'Wake up',days,repeat:days.length>0,sound:$('#alarmsound').value||'classic',enabled:true,next:nextAlarm(time,Date.now(),days)};
  if(previous)clockState.alarms[clockState.alarms.indexOf(previous)]=alarm;else clockState.alarms.push(alarm);
  resetAlarmForm();saveClock();renderAlarms();clockTick();
});
$('#alarmlist').addEventListener('click',e=>{
  const row=e.target.closest('[data-alarm]');if(!row)return;const alarm=clockState.alarms.find(a=>a.id===row.dataset.alarm);if(!alarm)return;
  if(e.target.closest('.alarm-toggle')){alarm.enabled=!alarm.enabled;if(alarm.enabled){alarm.next=nextAlarm(alarm.time,Date.now(),alarmDays(alarm));unlockClockAudio();}}
  else if(e.target.closest('.alarm-edit')){editAlarm(alarm);return;}
  else if(e.target.closest('.alarm-delete')){clockState.alarms=clockState.alarms.filter(a=>a.id!==alarm.id);if(editingAlarmId===alarm.id)resetAlarmForm();}else return;
  saveClock();renderAlarms();clockTick();
});
$('#alarmpreview').addEventListener('click',async()=>{
  if(previewing){stopClockSound();return;}
  stopClockSound();clockState.sound=true;await unlockClockAudio();saveClock();
  if(!clockAudioReady()){$('#alarmsoundstatus').textContent='The browser has not enabled the sound. Press the Turn on button.';return;}
  previewing=true;const epoch=++previewEpoch;$('#alarmpreview').textContent='Stop Trial';
  await playAlarmSound($('#alarmsound').value,true);
  if(epoch!==previewEpoch)return;
  previewTimer=setTimeout(()=>{if(epoch===previewEpoch)stopClockSound();},ALARM_SOUNDS[$('#alarmsound').value]?1700:8000);
});
$('#alarmsound').addEventListener('change',()=>{stopClockSound();$('#alarmsoundstatus').textContent='';});
$('#alarmsoundfile').addEventListener('change',async e=>{
  const file=e.target.files[0];if(!file)return;
  if(file.size>15*1024*1024){$('#alarmsoundstatus').textContent='Choose an audio file of up to 15 MB.';e.target.value='';return;}
  stopClockSound();$('#alarmsave').disabled=true;$('#alarmsoundstatus').textContent='Check and save audio file…';
  try{
    clockState.sound=true;await unlockClockAudio();if(!audioContext)throw Error('This browser does not support sound playing.');
    const buffer=await audioContext.decodeAudioData(await file.arrayBuffer());
    if(!buffer.duration)throw Error('Empty Audio File.');
    const id='custom-'+clockId();await storeAlarmSound({id,name:file.name,file});decodedAlarmSounds.set(id,buffer);
    clockState.customSounds.push({id,name:file.name});saveClock();renderAlarmSoundOptions(id);$('#alarmsoundstatus').textContent='Save in this browser: '+file.name+'. You can listen to it with the Sound Test button.';
  }catch(err){$('#alarmsoundstatus').textContent='Could not save audio file. Choose supported sound (e.g. MP3 or WAV).';}
  finally{$('#alarmsave').disabled=false;e.target.value='';}
});

$('#clockalert').addEventListener('click',e=>e.stopPropagation());
$('#clockdismiss').addEventListener('click',()=>{stopClockSound();clockState.alerts.shift();lastBeep=0;saveClock();alertMarkup='';clockTick();});
$('#clocksnooze').addEventListener('click',()=>{
  stopClockSound();const alert=clockState.alerts.shift();if(!alert)return;
  const next=Date.now()+300000,d=new Date(next);
  clockState.alarms.push({id:clockId(),time:hm(d),label:alert.label+' · szundi',days:[],repeat:false,sound:alert.sound||'classic',enabled:true,next});
  saveClock();lastBeep=0;alertMarkup='';renderAlarms();clockTick();
});
document.addEventListener('visibilitychange',()=>{if(!document.hidden){clockTick();renderClockControls();}});
window.addEventListener('pageshow',()=>clockTick());
// Restore the running state, do not start a new measurement.
const initialSeconds=Math.floor(clockState.timer.duration/1000);
$('#timerhours').value=Math.floor(initialSeconds/3600);$('#timerminutes').value=Math.floor(initialSeconds/60)%60;$('#timerseconds').value=initialSeconds%60;
renderAlarmSoundOptions();alarmScheduleHint();renderLaps();renderClockControls();renderAlarms();clockTick();
setInterval(clockTick,50);
if(new URLSearchParams(location.search).has('windows')){
  syncDisplayAlarms();
  setInterval(syncDisplayAlarms,15000);
  unlockClockAudio();
}
