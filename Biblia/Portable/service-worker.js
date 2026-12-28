const prefix='biblia-offline:'+self.registration.scope+':', name=prefix+'__REVISION__';
async function announce(data){for(const client of await self.clients.matchAll({includeUncontrolled:true}))client.postMessage(data)}
self.addEventListener('install',event=>event.waitUntil((async()=>{
 const cache=await caches.open(name);
 try{
   const response=await fetch('offline-index.json',{cache:'no-store'});
   if(!response.ok)throw Error('Missing file list.');
   const entries=Object.entries(await response.json());let cursor=0,done=0;
   const total=entries.reduce((sum,[,v])=>sum+v[1],0);let last=0;
   async function next(){
     while(cursor<entries.length){const [path,[digest,size]]=entries[cursor++];
       const file=await fetch(path,{cache:'no-cache'});
       if(!file.ok)throw Error(path);
       const hash=await crypto.subtle.digest('SHA-256',await file.clone().arrayBuffer());
       if(Array.from(new Uint8Array(hash),x=>x.toString(16).padStart(2,'0')).join('')!==digest)throw Error(path);
       await cache.put(path,file);done+=size;
       if(Date.now()-last>400){last=Date.now();await announce({action:'progress',done,total})}
     }
   }
   await Promise.all(Array.from({length:6},next));
   await announce({action:'downloaded'});
 }catch(error){await caches.delete(name);await announce({action:'failed',message:String(error)});throw error}
})()));
self.addEventListener('activate',e=>e.waitUntil((async()=>{for(const key of await caches.keys())if(key.startsWith(prefix)&&key!==name)await caches.delete(key);await self.clients.claim();await announce({action:'ready'})})()));
self.addEventListener('fetch',event=>{
 const url=new URL(event.request.url);
 if(event.request.method!=='GET'||!url.href.startsWith(self.registration.scope))return;
 event.respondWith((async()=>{const cache=await caches.open(name);const hit=await cache.match(event.request.mode==='navigate'?'index.html':event.request);return hit||fetch(event.request)})());
});
