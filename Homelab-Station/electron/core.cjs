const path = require('node:path').posix;
const YAML = require('yaml');
const { parse } = require('shell-quote');
function quote(value) { return "'" + String(value).replace(/'/g, "'\\''") + "'"; }
function stackName(value) { if (typeof value !== 'string' || !/^[a-z0-9][a-z0-9_-]{0,62}$/.test(value)) throw new Error('The name of the stack may contain a small letter, number, dash and undercut (1 - 63 characters).'); return value; }
function absolute(value) { if (typeof value !== 'string' || !value.startsWith('/') || /[\0\n\r]/.test(value) || value.split('/').includes('..') || value === '/') throw new Error('Required valid absolute directory path (e.g. / opt / stacks).'); return path.normalize(value); }
function stackPath(server, name) { return path.join(absolute(server.stacksPath), stackName(name)); }
function jsonLines(text) { return text.split('\n').filter(Boolean).flatMap(line => { try { const v = JSON.parse(line); return Array.isArray(v) ? v : [v]; } catch { return []; } }); }
function sections(text) { const result = {}; let key; for (const line of text.split('\n')) { const match = line.match(/^__HL_([A-Z]+)__$/); if (match) { key = match[1]; result[key] = ''; } else if (key) result[key] += line + '\n'; } return result; }
function parseMetrics(raw, previous) {
 const s = sections(raw); const cpu = (s.CPU || '').trim().split(/\s+/).slice(1).map(Number); const total = cpu.slice(0,8).reduce((a,b)=>a+b,0); const idle = (cpu[3]||0)+(cpu[4]||0); const delta = previous ? total-previous.total : 0;
 const mem = Object.fromEntries((s.MEM||'').trim().split('\n').map(l=>{const a=l.split(/:\s*/); return [a[0],parseInt(a[1])*1024];}));
 const disks = (s.DISK||'').trim().split('\n').slice(1).map(l=>{const a=l.trim().split(/\s+/);return {device:a[0],total:Number(a[1])*1024,used:Number(a[2])*1024,percent:parseFloat(a[4]),mount:a.slice(5).join(' ')};}).filter(d=>Number.isFinite(d.total));
 const network = (s.NET||'').trim().split('\n').slice(2).flatMap(l=>{const a=l.trim().split(/[:\s]+/);return a[0] !== 'lo' ? [{name:a[0],rx:Number(a[1]),tx:Number(a[9])}] : [];});
 const os = (s.OS||'').match(/^PRETTY_NAME=["']?(.*?)["']?$/m)?.[1] || (s.KERNEL||'').trim();
 const temps = (s.TEMP||'').trim().split('\n').map(Number).filter(v=>v>0 && v<150000);
 return {sample:{total,idle}, metrics:{cpu:delta>0?Math.max(0,Math.min(100,100*(1-(idle-previous.idle)/delta))):null,memTotal:mem.MemTotal||0,memUsed:(mem.MemTotal||0)-(mem.MemAvailable||mem.MemFree||0),swapTotal:mem.SwapTotal||0,swapUsed:(mem.SwapTotal||0)-(mem.SwapFree||0),disks,network,os,kernel:(s.KERNEL||'').trim(),arch:(s.ARCH||'').trim(),cpuModel:(s.MODEL||'').trim(),cores:Number((s.CORES||'').trim())||0,hostname:(s.HOST||'').trim(),uptime:parseFloat(s.UPTIME)||0,load:(s.LOAD||'').trim(),temperature:temps.length?Math.max(...temps)/1000:null,time:Date.now()}};
}
function validateCompose(text) { if (typeof text !== 'string' || text.length>1024*1024) throw new Error('The Compose file can be up to 1 MB.'); const doc=YAML.parse(text,{maxAliasCount:50}); if(!doc || !doc.services || typeof doc.services!=='object' || !Object.keys(doc.services).length) throw new Error('The Compose file requires at least one service entry.'); return doc; }
function convertRun(input) {
 const parts=parse(input,()=>{throw new Error('Replace the shell variables first.');}); if(parts.some(p=>typeof p!=='string')) throw new Error('Only one docker run command can be provided; Shell without operators.');
 if(parts[0]!=='docker'||parts[1]!=='run') throw new Error('The command must start with docker run.');
 const s={}; let name='app'; const warnings=[]; let i=2;
 const repeat=(key,val)=>{(s[key] ||= []).push(val)};
 while(i<parts.length && parts[i].startsWith('-')) {
  const token=parts[i++]; const eq=token.indexOf('='); const flag=eq<0?token:token.slice(0,eq); const inline=eq<0?undefined:token.slice(eq+1);
  const value=()=>{const v=inline??parts[i++];if(v===undefined)throw new Error(`Missing value: ${flag}`);return v;};
  if(['-d','--detach','--rm'].includes(flag)){if(flag==='--rm')warnings.push('The --rm is not Compose setting; Stack containers remain after shutdown.');continue;}
  if(['-it','-ti'].includes(flag)){s.stdin_open=true;s.tty=true;continue;}
  if(['-i','--interactive'].includes(flag)){s.stdin_open=true;continue;}
  if(['-t','--tty'].includes(flag)){s.tty=true;continue;}
  if(flag==='--name'){name=value();s.container_name=name;}
  else if(['-p','--publish'].includes(flag))repeat('ports',value());
  else if(['-v','--volume'].includes(flag))repeat('volumes',value());
  else if(['-e','--env'].includes(flag))repeat('environment',value());
  else if(flag==='--env-file')repeat('env_file',value());
  else if(flag==='--restart')s.restart=value();
  else if(['--network','--net'].includes(flag)){const n=value();if(['host','none'].includes(n))s.network_mode=n;else s.networks=[n];}
  else if(['-u','--user'].includes(flag))s.user=value();
  else if(['-w','--workdir'].includes(flag))s.working_dir=value();
  else if(['-h','--hostname'].includes(flag))s.hostname=value();
  else if(flag==='--entrypoint')s.entrypoint=[value()];
  else if(['-l','--label'].includes(flag))repeat('labels',value());
  else if(flag==='--privileged')s.privileged=true;
  else if(flag==='--read-only')s.read_only=true;
  else if(flag==='--cap-add')repeat('cap_add',value());
  else if(flag==='--cap-drop')repeat('cap_drop',value());
  else if(flag==='--device')repeat('devices',value());
  else if(flag==='--add-host')repeat('extra_hosts',value());
  else if(flag==='--dns')repeat('dns',value());
  else if(flag==='--expose')repeat('expose',value());
  else if(['-m','--memory'].includes(flag))s.mem_limit=value();
  else if(flag==='--cpus')s.cpus=Number(value());
  else if(flag==='--init')s.init=true;
  else throw new Error(`Unsupported switches: ${flag}. Enter manually in Compose Editor.`);
 }
 if(!parts[i])throw new Error('Missing Docker Image.'); s.image=parts[i++]; if(parts.length>i)s.command=parts.slice(i);
 name=name.replace(/[^a-zA-Z0-9_-]/g,'_'); const doc={services:{[name]:s}};
 for(const volume of s.volumes||[]){const bits=volume.split(':');if(bits.length>1&&!bits[0].startsWith('/')&&!bits[0].startsWith('.'))(doc.volumes||={})[bits[0]]={external:true};}
 for(const n of s.networks||[])(doc.networks||={})[n]={external:true};
 return {yaml:YAML.stringify(doc),warnings};
}
const METRICS_COMMAND = `printf '__HL_HOST__\\n'; hostname
printf '__HL_CPU__\\n'; head -n 1 /proc/stat
printf '__HL_MEM__\\n'; cat /proc/meminfo
printf '__HL_DISK__\\n'; df -Pk -x tmpfs -x devtmpfs -x overlay -x squashfs
printf '__HL_NET__\\n'; cat /proc/net/dev
printf '__HL_OS__\\n'; cat /etc/os-release
printf '__HL_KERNEL__\\n'; uname -r
printf '__HL_ARCH__\\n'; uname -m
printf '__HL_MODEL__\\n'; awk -F ': ' '/model name|Hardware|Model/ {print $2; exit}' /proc/cpuinfo
printf '__HL_CORES__\\n'; getconf _NPROCESSORS_ONLN
printf '__HL_UPTIME__\\n'; cat /proc/uptime
printf '__HL_LOAD__\\n'; cut -d ' ' -f 1-3 /proc/loadavg
printf '__HL_TEMP__\\n'; cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null || true`;
module.exports={quote,stackName,absolute,stackPath,jsonLines,parseMetrics,validateCompose,convertRun,METRICS_COMMAND};
