const status=document.querySelector('#status');
async function render(){const s=await chrome.storage.local.get(['token','lastSync','lastError']);status.textContent=s.lastError||s.lastSync?'':s.token?'Check in on the Bible.com tab and open your own plans.':'Not yet connected.';if(s.lastSync)status.textContent='Last successful sync: '+new Date(s.lastSync).toLocaleString('en-US');if(s.lastError)status.textContent+='\n'+s.lastError;}
document.querySelector('#pair').addEventListener('submit',async event=>{event.preventDefault();status.textContent='Connection…';const r=await chrome.runtime.sendMessage({type:'pair',code:document.querySelector('#code').value.trim()});document.querySelector('#code').value='';if(!r.ok)status.textContent=r.error;else render();});
document.querySelector('#refresh').addEventListener('click',async()=>{await chrome.runtime.sendMessage({type:'refresh'});render();});
render();setInterval(render,5000);
