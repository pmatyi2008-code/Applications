const {app,BrowserWindow,ipcMain,dialog,safeStorage,shell,Notification,Menu}=require('electron');
const fs=require('node:fs/promises');
const path=require('node:path');
const crypto=require('node:crypto');
const {Client}=require('ssh2');
const {shutdownCommand}=require('./shutdown.cjs');
const {quote,stackName,absolute,stackPath,jsonLines,parseMetrics,validateCompose,convertRun,METRICS_COMMAND}=require('./core.cjs');
let win, config; const clients=new Map(), streams=new Map(), locks=new Set(), pendingConnections=new Map(), connectionErrors=new Map();
const defaults=()=>({servers:[],apps:[],settings:{theme:'dark',accent:'blue',refresh:5,labName:'My Homelab',notifications:true,cpuAlert:90,memoryAlert:90},ai:{provider:'openai',baseUrl:'https://api.openai.com/v1',model:'gpt-4.1-mini',apiKey:''},audit:[]});
const configPath=()=>path.join(app.getPath('userData'),'config.enc');
async function load(){try{const data=await fs.readFile(configPath());if(!safeStorage.isEncryptionAvailable())throw new Error('Cannot access the MacOS key ring.');config=JSON.parse(safeStorage.decryptString(data));}catch(e){if(e.code!=='ENOENT')throw e;config=defaults();}}
let saveQueue=Promise.resolve();
function persist(){const snapshot=JSON.stringify(config);const task=saveQueue.then(async()=>{if(!safeStorage.isEncryptionAvailable())throw new Error('Cannot access the MacOS key ring; the secret data cannot be saved.');await fs.mkdir(app.getPath('userData'),{recursive:true});await fs.writeFile(configPath()+'.tmp',safeStorage.encryptString(snapshot),{mode:0o600});await fs.rename(configPath()+'.tmp',configPath());});saveQueue=task.catch(()=>{});return task;}
function publicConfig(){return {...config,servers:config.servers.map(({password,passphrase,...s})=>({...s,hasPassword:!!password,hasPassphrase:!!passphrase,connected:clients.has(s.id),connecting:pendingConnections.has(s.id),connectionError:connectionErrors.get(s.id)})),ai:{...config.ai,apiKey:'',hasApiKey:!!config.ai.apiKey}};}
function emit(data){if(win&&!win.isDestroyed())win.webContents.send('homelab:event',data);}
function audit(serverId,message){config.audit.unshift({id:crypto.randomUUID(),time:Date.now(),serverId,message});config.audit=config.audit.slice(0,200);persist().catch(e=>emit({type:'error',message:e.message}));}
function server(id){const s=config.servers.find(s=>s.id===id);if(!s)throw new Error('Server not found.');return s;}
function connection(id){const c=clients.get(id);if(!c)throw new Error('First connect to the server.');return c;}
function exec(id,command,{timeout=30000,allowFailure=false}={}){return new Promise((resolve,reject)=>{const c=connection(id);c.client.exec(command,(err,stream)=>{if(err)return reject(err);let stdout='',stderr='',ended=false;const timer=setTimeout(()=>{if(ended)return;ended=true;stream.close();reject(new Error('Server didn’t respond in time.'));},timeout);function fail(e){if(ended)return;ended=true;clearTimeout(timer);stream.close();reject(e);}stream.on('data',d=>{stdout+=d;if(stdout.length>8*1024*1024)fail(new Error('The answer is too big.'));});stream.stderr.on('data',d=>{stderr+=d;if(stderr.length>1024*1024)fail(new Error('The error log is too big.'));});stream.on('error',fail);stream.on('close',code=>{if(ended)return;ended=true;clearTimeout(timer);if(code!==0&&!allowFailure)return reject(new Error(stderr.trim()||stdout.trim()||`The order ended with a mistake (${code}).`));resolve({stdout,stderr,code});});});});}
function connect(id){
 if(pendingConnections.has(id))return pendingConnections.get(id).promise;
 if(clients.has(id))return Promise.resolve(true);
 const s=server(id),client=new Client();
 const attempt={client,cancelled:false,promise:null,cancel:null};
 pendingConnections.set(id,attempt);connectionErrors.delete(id);emit({type:'connecting',serverId:id});
 const cancelled=new Promise((_,reject)=>{attempt.cancel=()=>{attempt.cancelled=true;reject(new Error('Connection aborted.'));client.destroy();};});
 const establish=async()=>{
  const key=s.auth==='key'?await fs.readFile(s.keyPath):undefined;
  if(attempt.cancelled)throw new Error('Connection aborted.');
  await new Promise((resolve,reject)=>{
   let ready=false;
   client.on('ready',()=>{if(attempt.cancelled){client.destroy();return;}ready=true;clients.set(id,{client,sample:null});resolve();});
   client.on('error',e=>{if(!ready)reject(e);else emit({type:'error',serverId:id,message:e.message});});
   client.on('close',()=>{if(clients.get(id)?.client===client){clients.delete(id);emit({type:'disconnected',serverId:id});}if(!ready)reject(new Error('The SSH connection is closed.'));});
   client.connect({host:s.host,port:s.port,username:s.username,password:s.auth==='password'?s.password:undefined,privateKey:key,passphrase:s.passphrase||undefined,agent:s.auth==='agent'?process.env.SSH_AUTH_SOCK:undefined,readyTimeout:45000,keepaliveInterval:15000,keepaliveCountMax:3,hostVerifier:(key,callback)=>{
    if(attempt.cancelled)return callback(false);
    const fingerprint='SHA256:'+crypto.createHash('sha256').update(key).digest('base64').replace(/=+$/,'');
    if(s.fingerprint===fingerprint)return callback(true);
    dialog.showMessageBox(win,{type:s.fingerprint?'warning':'question',title:'Check SSH server key',message:s.fingerprint?'The server’s SSH key has changed.':'First connection to this server',detail:`${s.username}@${s.host}:${s.port}\n\nNew Key: ${fingerprint}\n${s.fingerprint?'Previous key: '+s.fingerprint+'\n':''}\nCompare it with the key print on your server before you trust it.`,buttons:['Cancel','I trust this key'],defaultId:0,cancelId:0}).then(async r=>{
     if(r.response!==1||attempt.cancelled)return callback(false);
     s.fingerprint=fingerprint;try{await persist();callback(!attempt.cancelled);}catch{callback(false);}
    }).catch(()=>callback(false));
   }});
  });
  if(attempt.cancelled)return;
  const previous=s.reconnect;
  s.reconnect=true;
  try{await persist();}catch(e){if(!attempt.cancelled)s.reconnect=previous;throw e;}
  if(attempt.cancelled)return;
  if(clients.get(id)?.client!==client)throw new Error('The SSH connection is closed.');
  pendingConnections.delete(id);emit({type:'connected',serverId:id});audit(id,'SSH connection established');return true;
 };
 attempt.promise=Promise.race([establish(),cancelled]).catch(e=>{
  if(!attempt.cancelled){
   if(clients.get(id)?.client===client)clients.delete(id);
   client.destroy();connectionErrors.set(id,e.message);
   emit({type:'disconnected',serverId:id,message:e.message});
  }
  throw e;
 }).finally(()=>{if(pendingConnections.get(id)===attempt)pendingConnections.delete(id);});
 return attempt.promise;
}
function disconnect(id){
 const pending=pendingConnections.get(id);pendingConnections.delete(id);pending?.cancel();
 const c=clients.get(id);clients.delete(id);c?.client.end();connectionErrors.delete(id);
 for(const [key,v] of streams)if(v.serverId===id){v.channel.close();streams.delete(key);}
 emit({type:'disconnected',serverId:id});
}
async function forgetConnection(id){
 const s=server(id);s.reconnect=false;disconnect(id);await persist();audit(id,'SSH connection manually separated');return true;
}
async function sftp(id){return new Promise((res,rej)=>connection(id).client.sftp((e,s)=>e?rej(e):res(s)));}
function sftpCall(s,method,...args){return new Promise((res,rej)=>s[method](...args,(e,result)=>e?rej(e):res(result)));}
async function readRemote(id,file,optional=false){const s=await sftp(id);try{const stat=await sftpCall(s,'stat',file);if(stat.size>1024*1024)throw new Error('The file is larger than 1 MB.');return String(await sftpCall(s,'readFile',file));}catch(e){if(optional&&e.code===2)return '';throw e;}finally{s.end();}}
async function composeFile(id,name){const dir=stackPath(server(id),name);const result=await exec(id,`cd ${quote(dir)} && for f in compose.yaml compose.yml docker-compose.yaml docker-compose.yml; do if [ -f "$f" ]; then printf '%s' "$f"; exit 0; fi; done; exit 1`);return {dir,file:result.stdout};}
function lock(key,task){if(locks.has(key))throw new Error('This stack has run an operation.');locks.add(key);return Promise.resolve().then(task).finally(()=>locks.delete(key));}
async function saveStack({serverId,name,yaml,env,create=false}){validateCompose(yaml);if(typeof env!=='string'||env.length>1024*1024)throw new Error('Invalid .env file.');const dir=stackPath(server(serverId),name);return lock(serverId+name,async()=>{let file='compose.yaml';if(create){await exec(serverId,`mkdir -p ${quote(absolute(server(serverId).stacksPath))} && mkdir ${quote(dir)}`);}else{file=(await composeFile(serverId,name)).file;}
 const token=crypto.randomUUID();const tmp=path.posix.join(dir,`.homelab-${token}.yaml`),envTmp=path.posix.join(dir,`.homelab-${token}.env`);const target=path.posix.join(dir,file);const s=await sftp(serverId);
 try{await sftpCall(s,'writeFile',tmp,yaml,{mode:0o600});await sftpCall(s,'writeFile',envTmp,env,{mode:0o600});await exec(serverId,`cd ${quote(dir)} && docker compose --project-directory ${quote(dir)} --env-file ${quote(envTmp)} -f ${quote(tmp)} -p ${quote(name)} config --quiet`);
 const backup=Date.now();await exec(serverId,`cd ${quote(dir)} && if [ -f ${quote(file)} ]; then cp -p ${quote(file)} ${quote(file+'.backup-'+backup)}; fi && if [ -f .env ]; then cp -p .env ${quote('.env.backup-'+backup)}; fi`);
 await exec(serverId,`mv -f ${quote(tmp)} ${quote(target)} && mv -f ${quote(envTmp)} ${quote(path.posix.join(dir,'.env'))}`);audit(serverId,`${name}: Compose and .env saved`);return true;
 }finally{await sftpCall(s,'unlink',tmp).catch(()=>{});await sftpCall(s,'unlink',envTmp).catch(()=>{});if(create)await sftpCall(s,'rmdir',dir).catch(()=>{});s.end();}});}
function streamCommand(serverId,streamId,command,pty=false,onEnd){if(typeof streamId!=='string'||!/^[a-zA-Z0-9_-]{1,80}$/.test(streamId)||streams.has(streamId))throw new Error('Invalid session.');const c=connection(serverId);return new Promise((res,rej)=>{const callback=(err,channel)=>{if(err){onEnd?.();return rej(err);}streams.set(streamId,{channel,serverId});const send=d=>emit({type:'stream',streamId,data:d.toString()});channel.on('data',send);channel.stderr?.on('data',send);channel.on('error',e=>send('\r\n'+e.message));channel.on('close',code=>{streams.delete(streamId);emit({type:'streamEnd',streamId,code});onEnd?.(code);});res(true);};if(command)c.client.exec(command,pty?{pty:{term:'xterm-256color',cols:120,rows:30}}:{},callback);else c.client.shell({term:'xterm-256color',cols:120,rows:30},callback);});}
const handlers={
 'config.get':()=>publicConfig(),
 'server.save':async({server:input})=>{if(!input||typeof input.name!=='string'||!input.name.trim()||typeof input.host!=='string'||!input.host.trim()||/[\s\0/]/.test(input.host)||typeof input.username!=='string'||!input.username.trim())throw new Error('Name, machine address and SSH user required.');if(!Number.isInteger(Number(input.port))||input.port<1||input.port>65535)throw new Error('Invalid SSH port.');if(!['key','password','agent'].includes(input.auth))throw new Error('Invalid authentication.');absolute(input.stacksPath);const old=config.servers.find(s=>s.id===input.id);const s={id:old?.id||crypto.randomUUID(),name:input.name.trim(),host:input.host.trim(),port:Number(input.port),username:input.username.trim(),auth:input.auth,keyPath:String(input.keyPath||''),stacksPath:input.stacksPath,password:input.password||old?.password||'',passphrase:input.passphrase||old?.passphrase||'',fingerprint:old?.host===input.host.trim()&&old?.port===Number(input.port)?old.fingerprint:undefined};if(s.auth==='password'&&!s.password)throw new Error('Enter SSH password.');if(s.auth==='key'&&!s.keyPath)throw new Error('Choose a private key file.');if(old)disconnect(s.id);config.servers=config.servers.filter(v=>v.id!==s.id).concat(s);await persist();return publicConfig();},
 'server.remove':async({id})=>{disconnect(id);config.servers=config.servers.filter(s=>s.id!==id);config.apps=config.apps.filter(a=>a.serverId!==id);await persist();return publicConfig();},
 'server.connect':({id})=>connect(id), 'server.disconnect':({id})=>forgetConnection(id),
 'shutdown.status':async({serverId})=>JSON.parse((await exec(serverId,shutdownCommand('status'),{timeout:60000})).stdout),
 'shutdown.save':async({serverId,schedule,revision})=>lock('shutdown:'+serverId,async()=>{const result=JSON.parse((await exec(serverId,shutdownCommand('save',{schedule,revision}),{timeout:60000})).stdout);audit(serverId,`Proxmox Stop: ${result.schedule.enabled?result.schedule.time+' · napok: '+result.schedule.days.join(','):'kikapcsolva'}`);return result;}),
 'key.choose':async()=>{const r=await dialog.showOpenDialog(win,{title:'Select SSH Private Key',properties:['openFile','showHiddenFiles'],defaultPath:path.join(app.getPath('home'),'.ssh')});return r.canceled?null:r.filePaths[0];},
 'server.snapshot':async({id})=>{const c=connection(id);const [m,d]=await Promise.all([exec(id,METRICS_COMMAND),exec(id,`printf '__HL_VERSION__\\n'; docker version --format '{{.Server.Version}}' 2>&1; printf '__HL_COMPOSE__\\n'; docker compose version --short 2>&1; printf '__HL_CONTAINERS__\\n'; docker ps -a --no-trunc --format '{{json .}}' 2>&1; printf '__HL_STATS__\\n'; docker stats --no-stream --format '{{json .}}' 2>&1`,{timeout:25000,allowFailure:true})]);const parsed=parseMetrics(m.stdout,c.sample);c.sample=parsed.sample;const {sections}=(()=>({sections:raw=>{const o={};let key;for(const l of raw.split('\n')){const a=l.match(/^__HL_([A-Z]+)__$/);if(a){key=a[1];o[key]='';}else if(key)o[key]+=l+'\n';}return o;}}))();const ds=sections(d.stdout);const dockerVersion=(ds.VERSION||'').trim();const dockerOk=/^\d+\./.test(dockerVersion);const statMap=new Map(jsonLines(ds.STATS||'').map(v=>[v.Name,v]));return {...parsed.metrics,dockerVersion:dockerOk?dockerVersion:null,composeVersion:(ds.COMPOSE||'').trim(),dockerError:dockerOk?null:dockerVersion,containers:jsonLines(ds.CONTAINERS||'').map(v=>({...v,stats:statMap.get(v.Names)||null})),dockerStatsError:dockerOk&&!(ds.STATS||'').trim().startsWith('{')&&(ds.STATS||'').trim()?ds.STATS.trim():null};},
 'stack.list':async({serverId})=>{const root=absolute(server(serverId).stacksPath);const r=await exec(serverId,`if [ -d ${quote(root)} ]; then find ${quote(root)} -mindepth 2 -maxdepth 2 -type f \\( -name compose.yaml -o -name compose.yml -o -name docker-compose.yaml -o -name docker-compose.yml \\) -print; fi`);return [...new Set(r.stdout.trim().split('\n').filter(Boolean).map(f=>path.posix.basename(path.posix.dirname(f))))].filter(n=>/^[a-z0-9][a-z0-9_-]{0,62}$/.test(n));},
 'stack.read':async({serverId,name})=>{const {dir,file}=await composeFile(serverId,name);const [yaml,env]=await Promise.all([readRemote(serverId,path.posix.join(dir,file)),readRemote(serverId,path.posix.join(dir,'.env'),true)]);return {yaml,env,file};},
 'stack.save':saveStack,
 'stack.action':async({serverId,name,action,streamId})=>{const actions={start:'up -d',stop:'stop',restart:'restart',down:'down',update:'pull && REPLACE up -d --remove-orphans',pull:'pull',delete:'down',logs:'logs --follow --tail 200 --no-color',status:'ps -a'};if(!Object.hasOwn(actions,action))throw new Error('Unknown operation.');const key=serverId+name;if(action!=='logs'&&locks.has(key))throw new Error('This stack has run an operation.');if(action!=='logs')locks.add(key);try{const {dir,file}=await composeFile(serverId,name);const base=`docker compose -f ${quote(file)} -p ${quote(name)}`;let command=`cd ${quote(dir)} && ${base} ${actions[action].replace('REPLACE',base)}`;if(action==='delete'){const archive=absolute(server(serverId).stacksPath)+'/.homelab-archive';command+=` && mkdir -p ${quote(archive)} && mv ${quote(dir)} ${quote(archive+'/'+name+'-'+Date.now())}`;}return await streamCommand(serverId,streamId,command,false,code=>{if(action!=='logs'){locks.delete(key);audit(serverId,`${name}: ${action} — ${code===0?'ready':'with error'}`);}});}catch(e){locks.delete(key);throw e;}},
 'container.action':async({serverId,id,action})=>{if(!/^[a-f0-9]{12,64}$/.test(id)||!['start','stop','restart'].includes(action))throw new Error('Invalid container operation.');await exec(serverId,`docker ${action} ${quote(id)}`,{timeout:60000});audit(serverId,`Container ${id.slice(0,12)}: ${action}`);return true;},
 'terminal.open':({serverId,streamId,containerId})=>{if(containerId&&!/^[a-f0-9]{12,64}$/.test(containerId))throw new Error('Invalid container.');return streamCommand(serverId,streamId,containerId?`docker exec -it ${quote(containerId)} sh`:null,true);},
 'container.logs':({serverId,id,streamId})=>{if(!/^[a-f0-9]{12,64}$/.test(id))throw new Error('Invalid container.');return streamCommand(serverId,streamId,`docker logs --follow --tail 200 ${quote(id)}`);},
 'stream.write':({streamId,data})=>{if(typeof data!=='string'||data.length>65536)throw new Error('Too much input.');streams.get(streamId)?.channel.write(data);},
 'stream.resize':({streamId,cols,rows})=>{if(Number.isInteger(cols)&&Number.isInteger(rows)&&cols>0&&cols<1000&&rows>0&&rows<1000)streams.get(streamId)?.channel.setWindow(rows,cols,0,0);},
 'stream.close':({streamId})=>{streams.get(streamId)?.channel.close();streams.delete(streamId);},
 'docker.inventory':async({serverId,kind})=>{const commands={images:"docker image ls --format '{{json .}}'",volumes:"docker volume ls --format '{{json .}}'",networks:"docker network ls --format '{{json .}}'",disk:"docker system df --format '{{json .}}'"};if(!commands[kind])throw new Error('Ismeretlen lista.');return jsonLines((await exec(serverId,commands[kind])).stdout);},
 'compose.convert':({command})=>convertRun(command),
 'compose.validate':({yaml})=>{validateCompose(yaml);return true;},
 'settings.save':async({settings})=>{config.settings={labName:String(settings.labName||'My Homelab').slice(0,80),theme:['dark','light','system'].includes(settings.theme)?settings.theme:'dark',accent:['blue','mint','amber'].includes(settings.accent)?settings.accent:'blue',refresh:Math.max(3,Math.min(60,Number(settings.refresh)||5)),notifications:!!settings.notifications,cpuAlert:Math.max(1,Math.min(100,Number(settings.cpuAlert)||90)),memoryAlert:Math.max(1,Math.min(100,Number(settings.memoryAlert)||90))};await persist();return publicConfig();},
 'app.save':async({app:a})=>{if(!a.name?.trim())throw new Error('Name the app.');const url=new URL(a.url);if(!['http:','https:'].includes(url.protocol))throw new Error('HTTP or HTTPS reference required.');if(a.serverId)server(a.serverId);const entry={id:config.apps.some(v=>v.id===a.id)?a.id:crypto.randomUUID(),name:a.name.trim(),url:url.toString(),serverId:a.serverId||'',category:String(a.category||'Other'),description:String(a.description||'')};config.apps=config.apps.filter(v=>v.id!==entry.id).concat(entry);await persist();return publicConfig();},
 'app.remove':async({id})=>{config.apps=config.apps.filter(a=>a.id!==id);await persist();return publicConfig();},
 'url.open':async({url})=>{const u=new URL(url);if(!['http:','https:'].includes(u.protocol))throw new Error('Unauthorised reference.');await shell.openExternal(u.toString());},
 'ai.save':async({ai})=>{const u=new URL(ai.baseUrl);if(!['http:','https:'].includes(u.protocol)||u.username||u.password)throw new Error('Invalid API address.');if(!ai.model?.trim())throw new Error('Give me the model name.');config.ai={provider:ai.provider==='ollama'?'ollama':'openai',baseUrl:ai.baseUrl.replace(/\/$/,''),model:ai.model.trim(),apiKey:ai.clearKey?'':ai.apiKey||(ai.baseUrl.replace(/\/$/,'')===config.ai.baseUrl?config.ai.apiKey:'')||''};await persist();return publicConfig();},
 'ai.chat':async({messages,context})=>{const a=config.ai;if(!Array.isArray(messages)||messages.length>60)throw new Error('Too long a conversation.');const sanitized=messages.map(m=>{if(!['user','assistant'].includes(m.role)||typeof m.content!=='string'||m.content.length>32000)throw new Error('Invalid message.');return {role:m.role,content:m.content};});const system={role:'system',content:'You are a homelab assistant who answers in English. Give precise and concise help. You do not carry out commands. Please indicate the risk of destroying commands.'+(context?'\nServer status shared by the user:\n'+String(context).slice(0,16000):'')};const ollama=a.provider==='ollama';const response=await fetch(a.baseUrl+(ollama?'/api/chat':'/chat/completions'),{method:'POST',redirect:'error',headers:{'Content-Type':'application/json',...(a.apiKey?{Authorization:'Bearer '+a.apiKey}:{})},body:JSON.stringify({model:a.model,messages:[system,...sanitized],stream:false}),signal:AbortSignal.timeout(120000)});if(!response.ok)throw new Error(`The AI server indicated error: HTTP ${response.status}. Check API address, model and key.`);const data=await response.json();const answer=ollama?data.message?.content:data.choices?.[0]?.message?.content;if(typeof answer!=='string')throw new Error('The server did not provide a text reply.');return answer;},
 'config.export':async()=>{const r=await dialog.showSaveDialog(win,{defaultPath:'homelab-beallitasok.json',filters:[{name:'JSON',extensions:['json']}]});if(r.canceled)return false;const clean={version:1,settings:config.settings,apps:config.apps,servers:config.servers.map(({password,passphrase,fingerprint,...s})=>s),ai:{provider:config.ai.provider,baseUrl:config.ai.baseUrl,model:config.ai.model}};await fs.writeFile(r.filePath,JSON.stringify(clean,null,2),{mode:0o600});return true;},
 'stack.export':async({yaml,env,name})=>{const r=await dialog.showOpenDialog(win,{title:'Compose backup target directory',properties:['openDirectory','createDirectory']});if(r.canceled)return false;stackName(name);const dir=path.join(r.filePaths[0],name+'-'+Date.now());await fs.mkdir(dir,{mode:0o700});await fs.writeFile(path.join(dir,'compose.yaml'),yaml,{mode:0o600});await fs.writeFile(path.join(dir,'.env'),env,{mode:0o600});return true;},
 'notify':({title,body})=>{if(config.settings.notifications&&Notification.isSupported())new Notification({title:String(title).slice(0,100),body:String(body).slice(0,300)}).show();},
 'app.version':()=>app.getVersion()
};
app.whenReady().then(async()=>{if(process.env.HOMELAB_PROFILE)app.setPath('userData',process.env.HOMELAB_PROFILE);try{await load();}catch(e){dialog.showErrorBox('Configuration not read',e.message);app.quit();return;}win=new BrowserWindow({width:1440,height:940,minWidth:1050,minHeight:720,title:'Homelab Station',backgroundColor:'#10151e',titleBarStyle:'hiddenInset',trafficLightPosition:{x:20,y:20},webPreferences:{preload:path.join(__dirname,'preload.cjs'),contextIsolation:true,nodeIntegration:false,sandbox:true,backgroundThrottling:false}});const dev=process.env.HOMELAB_DEV==='1';const allowed=url=>dev?new URL(url).origin==='http://127.0.0.1:5173':url===require('node:url').pathToFileURL(path.join(__dirname,'../dist/index.html')).href;
 ipcMain.handle('homelab:call',async(event,method,args)=>{try{if(event.sender!==win.webContents||event.senderFrame!==win.webContents.mainFrame||!allowed(event.senderFrame.url))throw new Error('Unauthorised call.');if(!Object.hasOwn(handlers,method))throw new Error('Unknown operation.');return {ok:true,data:await handlers[method](args)};}catch(e){return {ok:false,error:e.message};}});
 win.webContents.setWindowOpenHandler(()=>({action:'deny'}));win.webContents.on('will-navigate',(event,url)=>{if(!allowed(url))event.preventDefault();});win.webContents.session.setPermissionRequestHandler((_wc,_permission,callback)=>callback(false));
 Menu.setApplicationMenu(Menu.buildFromTemplate([{label:'Homelab Station',submenu:[{role:'about'},{type:'separator'},{role:'hide'},{role:'hideOthers'},{type:'separator'},{role:'quit'}]},{label:'Edit',submenu:[{role:'undo'},{role:'redo'},{type:'separator'},{role:'cut'},{role:'copy'},{role:'paste'},{role:'selectAll'}]},{label:'View',submenu:[{role:'reload'},{role:'toggleDevTools'},{role:'resetZoom'},{role:'zoomIn'},{role:'zoomOut'},{role:'togglefullscreen'}]}]));
 if(dev)await win.loadURL('http://127.0.0.1:5173');else await win.loadFile(path.join(__dirname,'../dist/index.html'));for(const s of config.servers)if(s.reconnect)connect(s.id).catch(()=>{});app.on('activate',()=>win?.show());win.on('close',e=>{if(process.platform==='darwin'&&!app.isQuitting){e.preventDefault();win.hide();}});
});
app.on('before-quit',()=>{app.isQuitting=true;for(const id of new Set([...clients.keys(),...pendingConnections.keys()]))disconnect(id);});app.on('window-all-closed',()=>{if(process.platform!=='darwin')app.quit();});
