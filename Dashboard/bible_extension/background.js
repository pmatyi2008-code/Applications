const LOCAL='http://127.0.0.1:8765';
async function post(path,body,token){
 const response=await fetch(LOCAL+path,{method:'POST',headers:{'Content-Type':'application/json',...(token?{'X-Bible-Bridge-Token':token}:{})},body:JSON.stringify(body),signal:AbortSignal.timeout(10000)});
 const result=await response.json();if(!response.ok)throw Error(result.error||'Could not connect.');return result;
}
async function ensureTab(refresh=false){
 const state=await chrome.storage.local.get(['tabId','profileUrl','token']);if(!state.token)return;
 if(state.profileUrl){
  const existing=await chrome.tabs.query({url:state.profileUrl});
  if(existing.length){await chrome.storage.local.set({tabId:existing[0].id});if(refresh&&!existing[0].active)await chrome.tabs.reload(existing[0].id);return;}
 }
 if(state.tabId){
  try{const tab=await chrome.tabs.get(state.tabId);
   if(!tab.url)return; // A login/permission page must be left to the user.
   if(tab.url.startsWith('https://www.bible.com/'))return;
  }catch{}
 }
 const tab=await chrome.tabs.create({url:state.profileUrl||'https://www.bible.com/reading-plans',active:false,pinned:true});
 await chrome.storage.local.set({tabId:tab.id});
}
chrome.action.onClicked.addListener(()=>chrome.runtime.openOptionsPage());
chrome.runtime.onMessage.addListener((message,sender,reply)=>{
 (async()=>{
  if(message.type==='pair'){
   if(sender.url!==chrome.runtime.getURL('options.html'))throw Error('Unauthorized connection.');
   const paired=await post('/bible/bridge/pair',{code:message.code});
   await chrome.storage.local.set({token:paired.token,lastError:'',lastSync:null,profileUrl:paired.profile_url||null});
   await chrome.alarms.create('refresh-plans',{periodInMinutes:5});await ensureTab();return {ok:true};
  }
  if(message.type==='wake-completion'){if(!/^http:\/\/127\.0\.0\.1:8765\/dashboard\.html(?:[?#]|$)/.test(sender.url||''))throw Error('Unauthorized operation.');completePending().catch(()=>{});return {ok:true};}
  if(message.type==='plans'){
   if(!Number.isInteger(sender.tab?.id)||!sender.url?.startsWith('https://www.bible.com/users/'))throw Error('Non-authorised design source.');
   const state=await chrome.storage.local.get('token');if(!state.token)return {ok:false};
   const result=await post('/bible/bridge/sync',{...message.value,completion_version:1},state.token);
   await chrome.storage.local.set({lastSync:new Date().toISOString(),lastError:'',profileUrl:message.value.profile_url});return result;
  }
  if(message.type==='refresh'){if(sender.url!==chrome.runtime.getURL('options.html'))throw Error('Unauthorized operation.');await ensureTab(true);return {ok:true};}
  return {ok:false};
 })().then(reply).catch(async error=>{await chrome.storage.local.set({lastError:error.message});reply({ok:false,error:error.message});});
 return true;
});
chrome.alarms.onAlarm.addListener(alarm=>{if(alarm.name==='refresh-plans')ensureTab(true).catch(()=>{});});
chrome.runtime.onStartup.addListener(()=>{chrome.alarms.create('refresh-plans',{periodInMinutes:5});ensureTab().catch(()=>{});});

let completionWorking=false;
const pause=ms=>new Promise(resolve=>setTimeout(resolve,ms));
async function waitDay(tabId,dayUrl,kind='day',number=null){
 for(let i=0;i<35;i++){
  try{const probe=await chrome.tabs.sendMessage(tabId,{type:'day-probe',dayUrl});if(probe?.kind===kind&&(number===null||probe.number===number))return probe;}catch{}
  await pause(600);
 }
 throw Error('The Bible app’s daily interface is not available.');
}
async function navigateCompletionTab(tabId,action){
 return new Promise((resolve,reject)=>{
  const timer=setTimeout(()=>{chrome.tabs.onUpdated.removeListener(done);reject(Error('The Bible tab has expired.'));},30000);
  function done(id,change){if(id===tabId&&change.status==='complete'){clearTimeout(timer);chrome.tabs.onUpdated.removeListener(done);resolve();}}
  chrome.tabs.onUpdated.addListener(done);
  Promise.resolve().then(action).catch(error=>{clearTimeout(timer);chrome.tabs.onUpdated.removeListener(done);reject(error);});
 });
}
async function waitAdvance(tabId,dayUrl,number){
 for(let i=0;i<35;i++){try{const p=await chrome.tabs.sendMessage(tabId,{type:'day-probe',dayUrl});if(p&&(p.kind==='day'||p.kind==='segment'&&p.number!==number))return;}catch{}await pause(600);}
 throw Error('The Bible app did not move on from the section.');
}
async function completePending(){
 if(completionWorking)return;completionWorking=true;
 let job,tab,token;
 try{
  ({token}=await chrome.storage.local.get('token'));if(!token)return;
  ({job}=await post('/bible/bridge/claim',{},token));if(!job)return;
  const profile=new URL(job.profile_url),url=new URL(job.url);
  if(profile.origin!=='https://www.bible.com'||url.origin!==profile.origin||!url.pathname.startsWith(profile.pathname+'/')||!url.pathname.endsWith('/subscription/'+job.plan_id+'/day/'+job.day))throw Error('Invalid marking purpose.');
  tab=await chrome.tabs.create({url:job.url,active:false});
  let probe=await waitDay(tab.id,job.url),total=probe.segments.length;
  for(let step=0;step<total;step++){
   const unread=probe.segments.find(s=>!s.done);if(!unread)break;
   if(Date.now()>=job.expires*1000||!(await post('/bible/bridge/active',{id:job.id,receipt:job.receipt},token)).active)throw Error('The marking operation has expired or is terminated.');
   const opened=await chrome.tabs.sendMessage(tab.id,{type:'open-segment',dayUrl:job.url,url:unread.url});if(!opened?.ok)throw Error('Section cannot be opened.');
   await waitDay(tab.id,job.url,'segment',unread.number);
   if(!(await post('/bible/bridge/active',{id:job.id,receipt:job.receipt},token)).active)throw Error('The marking operation is terminated.');
   const moved=await chrome.tabs.sendMessage(tab.id,{type:'continue-segment',dayUrl:job.url,number:unread.number});if(!moved?.ok)throw Error('The section shall not be marked for finished.');
   await waitAdvance(tab.id,job.url,unread.number);
   await navigateCompletionTab(tab.id,()=>chrome.tabs.update(tab.id,{url:job.url}));
   probe=await waitDay(tab.id,job.url);
   if(probe.segments.length!==total||!probe.segments.find(s=>s.number===unread.number)?.done)throw Error('The section is not confirmed by the Bible app.');
  }
  await navigateCompletionTab(tab.id,()=>chrome.tabs.reload(tab.id));
  probe=await waitDay(tab.id,job.url);
  const verified=probe.segments.length===total&&probe.segments.every(s=>s.done);
  await post('/bible/bridge/finish',{id:job.id,receipt:job.receipt,url:job.url,verified,done:verified},token);
  await chrome.storage.local.set({lastError:verified?'':'The whole day is not ready in the Bible app.'});
  job=null;await ensureTab(true).catch(()=>{});
 }catch(error){
  await chrome.storage.local.set({lastError:error.message});
  if(job&&token)try{await post('/bible/bridge/finish',{id:job.id,receipt:job.receipt,url:job.url,verified:false,done:false},token);}catch{}
 }finally{if(tab)try{await chrome.tabs.remove(tab.id);}catch{}completionWorking=false;}
}
chrome.alarms.onAlarm.addListener(alarm=>{if(alarm.name==='complete-days')completePending().catch(()=>{});});
chrome.alarms.create('complete-days',{periodInMinutes:0.5});
