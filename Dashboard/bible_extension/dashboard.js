/* Wake only. The authenticated local server holds the exact user intent. */
window.addEventListener('message',event=>{
 if(event.source!==window||event.origin!=='http://127.0.0.1:8765'||event.data?.type!=='dashboard-bible-wake')return;
 chrome.runtime.sendMessage({type:'wake-completion'}).catch(()=>{});
});
