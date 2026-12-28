let timer, previous='';
function report(){
 const value=dashboardExtractPlans(document,location.href);if(!value)return;
 const encoded=JSON.stringify(value);if(encoded===previous)return;
 chrome.runtime.sendMessage({type:'plans',value}).then(result=>{if(result?.ok)previous=encoded;}).catch(()=>{});
}
new MutationObserver(()=>{clearTimeout(timer);timer=setTimeout(report,1200);}).observe(document.documentElement,{childList:true,subtree:true,characterData:true});
report();setInterval(report,15000);

chrome.runtime.onMessage.addListener((message,sender,reply)=>{
 if(sender.id!==chrome.runtime.id)return;
 try{
  if(message.type==='day-probe'){reply(dashboardDayProbe(document,location.href,message.dayUrl));return;}
  const probe=dashboardDayProbe(document,location.href,message.dayUrl);
  if(message.type==='open-segment'&&probe?.kind==='day'){
   const segment=probe.segments.find(s=>s.url===message.url&&!s.done);if(!segment)throw Error('The section is already ready or not part of this day.');
   const link=Array.from(document.querySelectorAll('main a[href]')).find(a=>new URL(a.getAttribute('href'),location.origin).href===segment.url);
   if(!link)throw Error('The reference to the section is missing.');
   reply({ok:true});link.click();return;
  }
  if(message.type==='continue-segment'&&probe?.kind==='segment'&&probe.number===message.number){
   const button=Array.from(document.querySelectorAll('main button')).find(b=>/^(Continue|Folytatás)$/.test(b.textContent.trim()));
   reply({ok:true});button.click();return;
  }
  reply({ok:false});
 }catch(error){reply({ok:false,error:error.message});}
});
