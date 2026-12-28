let eventCalendarInfo=null;
const CALENDAR_TOKEN='__CALENDAR_SESSION_TOKEN__';
let calendarDate=new Date(),calendarSelected=calendarISO(new Date()),calendarEvents=[],calendarInfo=null,calendarLoading=false,calendarRequest=null,calendarSequence=0,calendarRefreshAt=0;
calendarDate=new Date(calendarDate.getFullYear(),calendarDate.getMonth(),1,12);
function calendarISO(d){return d.getFullYear()+'-'+pad(d.getMonth()+1)+'-'+pad(d.getDate());}
function calendarBounds(){const first=new Date(calendarDate.getFullYear(),calendarDate.getMonth(),1,12);const offset=(first.getDay()+6)%7;first.setDate(first.getDate()-offset);const end=new Date(first);end.setDate(end.getDate()+42);return [first,end];}
function calendarForDay(key){const start=new Date(key+'T00:00:00'),end=new Date(start);end.setDate(end.getDate()+1);return calendarEvents.filter(e=>e.all_day?e.start<=key&&e.end>key:new Date(e.start)<end&&(new Date(e.end)>start||e.start===e.end&&new Date(e.start)>=start));}
function calendarEventTime(e){if(e.all_day)return 'All day long';const a=new Date(e.start),b=new Date(e.end),fmt=d=>d.toLocaleTimeString('en-US',{hour:'2-digit',minute:'2-digit'});return fmt(a)+(e.end!==e.start?'–'+(calendarISO(a)!==calendarISO(b)?b.toLocaleDateString('en-US',{month:'short',day:'numeric'})+' ':'')+fmt(b):'');}
function renderCalendar(){
 $('#calendarmonth').textContent=calendarDate.toLocaleDateString('en-US',{year:'numeric',month:'long'});$('#calendarrefresh').disabled=calendarLoading;$('#calendarrefresh').textContent=calendarLoading?'Refresh…':'Refresh ↻';
 const [first]=calendarBounds(),today=calendarISO(new Date());let html='';
 for(let i=0;i<42;i++){const d=new Date(first);d.setDate(d.getDate()+i);const key=calendarISO(d),count=calendarForDay(key).length;html+=`<button class="calendar-day ${d.getMonth()!==calendarDate.getMonth()?'outside':''} ${key===today?'today':''}" data-calendarday="${key}" type="button" aria-pressed="${key===calendarSelected}" aria-label="${esc(d.toLocaleDateString('en-US',{month:'long',day:'numeric',weekday:'long'}))}, ${count} event">${d.getDate()}${count?'<i aria-hidden="true"></i>':''}</button>`;}
 $('#calendargrid').innerHTML=html;$('#calendarselected').textContent=new Date(calendarSelected+'T12:00:00').toLocaleDateString('en-US',{month:'long',day:'numeric',weekday:'long'});
 const events=calendarForDay(calendarSelected);
 $('#calendarevents').innerHTML=events.length?events.map(e=>`<article class="calendar-event"><time>${esc(calendarEventTime(e))}</time><h4>${esc(e.title)}</h4><p>${esc(e.calendar)}</p>${e.location?`<p>Location: ${esc(e.location)}</p>`:''}${e.description?`<details><summary>Details</summary><p>${esc(e.description)}</p></details>`:''}</article>`).join(''):`<p class="calendar-empty">${calendarLoading?'Loading events…':calendarInfo?.error?'Events cannot be filled now.':calendarInfo?.configured?'No event for this day.':'Connect your private iCloud calendar to display.'}</p>`;
 const setup='Connect your iCloud account to the following settings.';
 $('#calendarwarning').textContent=calendarInfo?.error||(calendarInfo&&!calendarInfo.configured?setup:'');
 if(calendarInfo?.stale)$('#calendarwarning').textContent='See previous events. '+(calendarInfo.error||'Could not update.');
 if(calendarInfo?.truncated)$('#calendarwarning').textContent+=' The first 500 events are visible.';
 $('#calendarstatus').textContent=calendarLoading?'Connection to iCloud…':calendarInfo?.updated?'Updated: '+new Date(calendarInfo.updated).toLocaleTimeString('en-US',{hour:'2-digit',minute:'2-digit'})+' · '+(calendarInfo.calendars||[]).join(', '):'Private iCloud connection';
 if(calendarInfo&&!calendarInfo.configured)$('#calendarconnection').open=true;
 populateEventCalendars();
 renderCalendarPreview();
}
function renderCalendarPreview(){
 const now=Date.now(),today=calendarISO(new Date());
 const upcoming=calendarEvents.filter(e=>e.all_day?e.end>today:new Date(e.end).getTime()>=now).sort((a,b)=>a.start.localeCompare(b.start)).slice(0,3);
 $('#calendarpreview').innerHTML=upcoming.length?upcoming.map(e=>`<button class="calendar-mini" data-calendarselect="${esc(e.start.slice(0,10))}" type="button"><time>${esc(new Date(e.start.slice(0,10)+'T12:00:00').toLocaleDateString('en-US',{month:'short',day:'numeric'}))} · ${esc(calendarEventTime(e))}</time><b>${esc(e.title)}</b></button>`).join(''):`<span>${calendarLoading?'Loading Calendar…':calendarInfo?.error?'Calendar not available · click on the details':calendarInfo?.configured?'No upcoming event during this period.':'Connecting private calendar'}</span>`;
}
async function loadCalendar(force=false){
 if(location.protocol!=='http:'||CALENDAR_TOKEN.length<32){calendarInfo={configured:false,message:'To use a private calendar, run StartDashboard.command and open http://127.0.0.1:8765/dashboard.html.'};renderCalendar();return;}
 calendarRequest?.abort();const request=new AbortController();calendarRequest=request;const seq=++calendarSequence;calendarLoading=true;renderCalendar();
 const [first,last]=calendarBounds(),url=new URL('/calendar',location.origin);url.searchParams.set('start',calendarISO(first));url.searchParams.set('end',calendarISO(last));if(force)url.searchParams.set('refresh','1');
 const timer=setTimeout(()=>request.abort(),90000);
 try{const response=await fetch(url,{headers:{'X-Dashboard-Token':CALENDAR_TOKEN},signal:request.signal,cache:'no-store'});if(!response.ok)throw Error('Cannot access the calendar. Restart with the updated Dashboard _ inctas.Command file.');const data=await response.json();if(seq!==calendarSequence)return;calendarInfo=data;if(!data.error||data.stale)calendarEvents=Array.isArray(data.events)?data.events:[];calendarRefreshAt=Date.now();}
 catch(error){if(seq!==calendarSequence)return;calendarInfo={...(calendarInfo||{}),error:error.name==='AbortError'?'The calendar has taken too long. Try again.':error.message};}
 finally{clearTimeout(timer);if(seq===calendarSequence){calendarLoading=false;renderCalendar();}}
}
function openCalendar(day){if(day){calendarSelected=day;const d=new Date(day+'T12:00:00');calendarDate=new Date(d.getFullYear(),d.getMonth(),1,12);}$('#calendardialog').showModal();renderCalendar();loadCalendar();}
$('#calendaropen').addEventListener('click',e=>{e.stopPropagation();openCalendar();});
$('#calendarstrip').addEventListener('click',e=>{e.stopPropagation();const item=e.target.closest('[data-calendarselect]');if(item)openCalendar(item.dataset.calendarselect);});
$('#calendardialog').addEventListener('click',e=>e.stopPropagation());$('#calendarclose').addEventListener('click',()=>$('#calendardialog').close());$('#calendardialog').addEventListener('close',()=>$('#calendaropen').focus());
$('#calendargrid').addEventListener('click',e=>{const b=e.target.closest('[data-calendarday]');if(!b)return;calendarSelected=b.dataset.calendarday;renderCalendar();$('#calendargrid').querySelector(`[data-calendarday="${calendarSelected}"]`)?.focus();});
for(const [id,delta]of [['calendarprev',-1],['calendarnext',1]])$('#'+id).addEventListener('click',()=>{calendarDate=new Date(calendarDate.getFullYear(),calendarDate.getMonth()+delta,1,12);calendarSelected=calendarISO(calendarDate);calendarEvents=[];renderCalendar();loadCalendar();});
$('#calendartoday').addEventListener('click',()=>{const now=new Date();calendarDate=new Date(now.getFullYear(),now.getMonth(),1,12);calendarSelected=calendarISO(now);loadCalendar();});$('#calendarrefresh').addEventListener('click',()=>loadCalendar(true));
setInterval(()=>{if(!calendarLoading&&Date.now()-calendarRefreshAt>=300000)loadCalendar();else renderCalendarPreview();},60000);
loadCalendar();

$('#calendarsetup').addEventListener('submit',async event=>{
 event.preventDefault();const button=$('#calendarconnect'),status=$('#calendarsetupstatus');
 button.disabled=true;status.textContent='Join iCloud…';
 try{
  const response=await fetch('/calendar/setup',{method:'POST',headers:{'Content-Type':'application/json','X-Dashboard-Token':CALENDAR_TOKEN},body:JSON.stringify({username:$('#calendaraccount').value,password:$('#calendarpassword').value}),signal:AbortSignal.timeout(90000)});
  const data=await response.json();if(!response.ok)throw Error(data.error||'Could not connect.');
  calendarInfo=data;status.textContent='Connected. Loading calendars…';
  $('#calendarconnection').open=false;await loadCalendar(true);
 }catch(error){status.textContent=error.name==='TimeoutError'?'The connection was interrupted because of a time lapse. Try again.':error.message;}
 finally{$('#calendarpassword').value='';button.disabled=false;}
});

function populateEventCalendars(){
 const select=$('#eventcalendar'),selected=select.value,names=eventCalendarInfo?.calendars||calendarInfo?.calendars||[];
 select.replaceChildren();for(const [index,name]of names.entries()){const option=document.createElement('option');option.value=String(index);option.textContent=name;select.append(option);}
 if([...select.options].some(o=>o.value===selected))select.value=selected;
 else{const personal=names.findIndex(name=>/személyes|personal/i.test(name));if(personal>=0)select.value=String(personal);}
 $('#eventsave').disabled=!(eventCalendarInfo?.configured||calendarInfo?.configured)||!names.length;
}
function defaultEventDates(){
 const d=calendarSelected||calendarISO(new Date());$('#eventstart').value=d+'T09:00';$('#eventend').value=d+'T10:00';
}
$('#calendarcreate').addEventListener('toggle',()=>{if($('#calendarcreate').open){populateEventCalendars();if(!$('#eventstart').value)defaultEventDates();}});
window.dashboardCreateEvent=async payload=>{
 const response=await fetch('/calendar/events',{method:'POST',headers:{'Content-Type':'application/json','X-Dashboard-Token':CALENDAR_TOKEN},body:JSON.stringify(payload),signal:AbortSignal.timeout(90000)});
 const result=await response.json();if(!response.ok)throw Error(result.error||'Could not save the event.');
 const event=result.event;
 calendarSelected=event.start.slice(0,10);const d=new Date(calendarSelected+'T12:00:00');calendarDate=new Date(d.getFullYear(),d.getMonth(),1,12);
 if(!calendarEvents.some(e=>e.id==='created-'+event.id))calendarEvents.push({...event,id:'created-'+event.id});renderCalendar();loadCalendar(true);
 const when=event.all_day?calendarSelected+' all day':new Date(event.start).toLocaleString('en-US',{month:'long',day:'numeric',hour:'2-digit',minute:'2-digit'})+'–'+new Date(event.end).toLocaleTimeString('en-US',{hour:'2-digit',minute:'2-digit'});
 return {reply:'I created the event: '+event.title+', '+when+'. Calendar: '+event.calendar+'.'};
};
let eventWriteId=null;
$('#eventform').addEventListener('input',()=>{eventWriteId=null;});
$('#eventform').addEventListener('submit',async event=>{
 event.preventDefault();const button=$('#eventsave'),status=$('#eventstatus');button.disabled=true;status.textContent='Save iCloud…';
 eventWriteId=eventWriteId||crypto.randomUUID();
 try{
  const result=await window.dashboardCreateEvent({id:eventWriteId,title:$('#eventtitle').value.trim(),start:$('#eventstart').value,end:$('#eventend').value,calendar_index:Number($('#eventcalendar').value),location:$('#eventlocation').value.trim(),description:$('#eventdescription').value.trim(),all_day:false});
  status.textContent=result.reply;eventWriteId=null;$('#eventtitle').value='';$('#eventdescription').value='';$('#eventlocation').value='';
 }catch(error){status.textContent=error.name==='TimeoutError'?'The answer to the rescue has not been received. Try using the same form again; no copies are made.':error.message;}
 finally{button.disabled=false;}
});

(async()=>{try{const response=await fetch('/calendar/options',{headers:{'X-Dashboard-Token':CALENDAR_TOKEN},cache:'no-store'});if(response.ok){eventCalendarInfo=await response.json();populateEventCalendars();}}catch{}})();
