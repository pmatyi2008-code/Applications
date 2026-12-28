/* DASHBOARD_IDLE_RETURN_START */
(()=>{
  const idleLimit=5*60*1000;
  let lastActivity=Date.now(),timeout;
  const boundDocuments=new WeakSet();
  function returnHome(){
    // Closing the AI dialog also unloads its frame, microphone and audio.
    for(const dialog of [...document.querySelectorAll('dialog[open]')].reverse())dialog.close();
    const plan=document.getElementById('rp');if(plan)plan.hidden=true;
    const password=document.getElementById('calendarpassword');if(password)password.value='';
    // Keep running alarms, timers and the stopwatch; reparent any active alert.
    if(typeof renderClockAlert==='function')renderClockAlert();
    window.scrollTo({top:0,left:0,behavior:'instant'});
  }
  function checkIdle(){
    clearTimeout(timeout);
    const remaining=idleLimit-(Date.now()-lastActivity);
    if(remaining<=0){returnHome();lastActivity=Date.now();}
    timeout=setTimeout(checkIdle,remaining>0?remaining:idleLimit);
  }
  function activity(event){
    if(!event.isTrusted)return;
    lastActivity=Date.now();clearTimeout(timeout);
    timeout=setTimeout(checkIdle,idleLimit);
  }
  function bindDocument(doc){
    if(!doc||boundDocuments.has(doc))return;
    boundDocuments.add(doc);
    for(const name of ['pointerdown','pointermove','keydown','wheel','touchstart','input']){
      doc.addEventListener(name,activity,{capture:true,passive:true});
    }
  }
  bindDocument(document);
  for(const frame of document.querySelectorAll('iframe')){
    const bindFrame=()=>{try{bindDocument(frame.contentDocument);}catch{}};
    frame.addEventListener('load',bindFrame);bindFrame();
  }
  document.addEventListener('visibilitychange',()=>{if(!document.hidden)checkIdle();});
  window.addEventListener('pageshow',checkIdle);
  checkIdle();
})();
/* DASHBOARD_IDLE_RETURN_END */
