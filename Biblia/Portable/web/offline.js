let offlineMessage='Preparation of the offline specimen…', offlineRegistration;
function offlineStatus(message){offlineMessage=message;const output=document.getElementById('offlineState');if(output)output.textContent=message}
async function prepareOffline(){
 if(window.BibliaAndroid){offlineStatus('APK contains the full offline directory.');return}
 if(!('serviceWorker' in navigator)){offlineStatus('For offline installation, open the website at HTTPS address or localhotston.');return}
 try{
   const reg=await navigator.serviceWorker.register('./sw.js',{updateViaCache:'none'});offlineRegistration=reg;
   if(reg.active)offlineStatus('Offline ready for use.');
   function installing(){const worker=reg.installing;if(!worker)return;worker.addEventListener('statechange',()=>{if(worker.state==='redundant')offlineStatus('The offline download is broken. Check the free storage area and try again.');if(worker.state==='installed'&&reg.waiting)offlineStatus('The update is downloaded. Lock it up and then reopen the website.')})}
   installing();reg.addEventListener('updatefound',installing);
 }catch(e){offlineStatus('Offline installation failed. '+e.message)}
}
navigator.serviceWorker?.addEventListener('message',({data})=>{if(data.action==='progress')offlineStatus('Offline Download · '+Math.floor(data.done/data.total*100)+'%');if(data.action==='ready')offlineStatus('Offline ready for use.');if(data.action==='failed')offlineStatus('Downloads have been cut. '+data.message)});
function offlinePanel(){page('offline','<h1>Offline use</h1><p id="offlineState" role="status"></p>'+(!window.BibliaAndroid?'<p>At the first opening, leave the app open until you download the entire directory. You can add it from your browser menu to the main screen.</p><button id="retryOffline" class="row">Control of Offline copy</button>':''));offlineStatus(offlineMessage);if($('retryOffline'))$('retryOffline').onclick=async()=>{await navigator.storage?.persist?.();await prepareOffline();await offlineRegistration?.update()}}
prepareOffline();
