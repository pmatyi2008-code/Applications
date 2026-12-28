/* Dashboard data only: no settings, credentials, storage dump or HTML. */
window.dashboardAIContext=()=>{
 const text=(id,max=3500)=>(document.getElementById(id)?.innerText||'').trim().slice(0,max);
 const copy=value=>JSON.parse(JSON.stringify(value));
 const result={captured_at:new Date().toISOString(),local_date:new Date().toLocaleDateString('sv-SE'),local_time:new Date().toLocaleString('en-US'),timezone:Intl.DateTimeFormat().resolvedOptions().timeZone,sections:{}};
 const sections=result.sections;
 sections.vonatok={display:text('train')};
 sections.szerver={display:text('srv').replace('Talking to AI','').trim()};
 sections.orarend={display:text('plan'),napok:{1:'Monday',2:'kedd',3:'szerda',4:'Thursday',5:'Friday'},csengetes:copy(CONFIG.bells),orak:copy(CONFIG.plan)};
 sections.orarend.kovetkezo_7_nap=Array.from({length:7},(_,offset)=>{const d=new Date();d.setDate(d.getDate()+offset);const day=d.getDay();return {datum:d.toLocaleDateString('sv-SE'),nap:['vasarnap','hetfo','kedd','szerda','csutortok','pentek','szombat'][day],orak:(CONFIG.plan[day]||[]).map((nev,i)=>({nev,kezdes:CONFIG.bells[i]?.[0],vege:CONFIG.bells[i]?.[1]}))};});
 sections.biblia={napi_ige:text('verse'),olvasasi_haladas:text('rptxt'),terv:text('rpnote'),nyitott_olvasmany:document.getElementById('reader')?.open?text('readerbody',5000):''};
 if(typeof PLAN!=='undefined'&&typeof rp!=='undefined'){sections.biblia.olvasasi_terv=PLAN;sections.biblia.kezdet=rp.start;sections.biblia.elolvasott_napok=Object.keys(rp.done);}
 if(typeof clockState!=='undefined')sections.ora={ebresztok:clockState.alarms.map(a=>({ido:a.time,nev:a.label,napok:a.days,bekapcsolva:a.enabled,kovetkezo:a.next})),idozito:copy(clockState.timer),stopper:copy(clockState.sw)};
 if(typeof weatherData!=='undefined'){
  const w=weatherData;
  sections.idojaras={hely:CONFIG.place,display:text('wx'),frissitve:weatherFetched?new Date(weatherFetched).toISOString():null,hiba:weatherError||'',current:w?.current||null,current_units:w?.current_units||{},daily:w?.daily||{},daily_units:w?.daily_units||{},hourly_units:w?.hourly_units||{},hourly:[]};
  if(w?.hourly?.time){const first=Math.max(0,w.hourly.time.findIndex(t=>t*1000>=Date.now()-3600000));for(let i=first;i<Math.min(first+48,w.hourly.time.length);i++){const row={};for(const key of Object.keys(w.hourly))row[key]=w.hourly[key][i];sections.idojaras.hourly.push(row);}}
 }
 if(typeof calendarEvents!=='undefined')sections.naptar={display:text('calendarstrip'),status:text('calendarstatus'),figyelmeztetes:text('calendarwarning'),kivalasztott_nap:calendarSelected,betoltott_honap:calendarDate.toLocaleDateString('sv-SE').slice(0,7),frissitve:calendarRefreshAt?new Date(calendarRefreshAt).toISOString():null,betoltes:calendarLoading,esemenyek:calendarEvents.slice(0,100).map(e=>({title:e.title,start:e.start,end:e.end,all_day:e.all_day,location:e.location,description:String(e.description||'').slice(0,500)})),teljes_esemenyszam:calendarEvents.length};
 return result;
};

/* Only explicit, validated operations from the local assistant client. */
window.dashboardUnlockVoiceActions=()=>unlockClockAudio();
window.dashboardExecuteAction=async action=>{
 if(!action||!/^[-0-9a-f]{36}$/i.test(action.id||''))throw Error('Malfunction Operation Identifier.');
 if(action.kind==='alarm'){
  if(!/^([01]\d|2[0-3]):[0-5]\d$/.test(action.time||''))throw Error('Malfunction alarm time.');
  if(!Array.isArray(action.days)||action.days.some(d=>!Number.isInteger(d)||d<0||d>6))throw Error('Malfunction repeating days.');
  const previous=clockState.alarms.find(a=>a.id===action.id);if(previous)return {reply:'This alarm is already set: '+previous.time+'.'};
  if(clockState.alarms.length>=30)throw Error('There must be at least 30 wake-ups.');
  const days=cleanAlarmDays(action.days),next=days.length?nextAlarm(action.time,Date.now(),days):action.next;
  const when=new Date(next);
  if(!Number.isFinite(next)||next<=Date.now()||next>Date.now()+366*86400000||pad(when.getHours())+':'+pad(when.getMinutes())!==action.time)throw Error('The alarm time has passed or is invalid.');
  const alarm={id:action.id,time:action.time,next,days,repeat:days.length>0,label:String(action.label||'Al-Awakening').slice(0,60),sound:'classic',enabled:true};
  clockState.alarms.push(alarm);
  try{localStorage.setItem(CLOCK_KEY,JSON.stringify(clockState));}catch{clockState.alarms.pop();throw Error('The alarm cannot be saved from the browser storage site.');}
  syncDisplayAlarms();renderAlarms();clockTick();
  const schedule=days.length?alarmDaysLabel(days):when.toLocaleDateString('en-US',{month:'long',day:'numeric'});
  return {reply:'I set the alarm: '+schedule+', '+action.time+'.'+(clockAudioReady()?'':' Turn the clock on to the sound.')};
 }
 if(action.kind==='calendar'){
  const selected=document.getElementById('eventcalendar')?.value;
  if(selected===undefined||selected==='')throw Error('The calendars haven’t filled yet. Open the calendar and try again.');
  return window.dashboardCreateEvent({...action,calendar_index:Number(selected)});
 }
 throw Error('This operation is not authorised.');
};
