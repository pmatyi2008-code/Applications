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
