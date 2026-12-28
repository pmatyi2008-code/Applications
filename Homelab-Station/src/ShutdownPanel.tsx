import {useEffect,useState} from 'react';
import {Clock,Loader2,RefreshCw,Save,ShieldCheck} from 'lucide-react';
import {api,type Server,type ShutdownSchedule,type ShutdownStatus} from './api';
import {Field,Modal,Spec} from './components';
const days=[[1,'Monday'],[2,'Tuesday'],[3,'Wednesday'],[4,'Thursday'],[5,'Friday'],[6,'Saturday'],[0,'Sunday']] as const;
const initial:ShutdownSchedule={enabled:false,time:'00:30',days:[0,1,2,3,4,5,6]};
const describe=(schedule:ShutdownSchedule)=>schedule.days.length===7?'Every day':days.filter(([day])=>schedule.days.includes(day)).map(([,name])=>name).join(', ');
export function ShutdownPanel({server,demo,onClose,onSaved}:{server:Server;demo:boolean;onClose:()=>void;onSaved:()=>void}){
 const [status,setStatus]=useState<ShutdownStatus|null>(null),[schedule,setSchedule]=useState(initial),[loading,setLoading]=useState(false),[saving,setSaving]=useState(false),[error,setError]=useState(''),[message,setMessage]=useState(''),[confirm,setConfirm]=useState(false);
 const connected=!!server.connected&&!demo;
 const load=async()=>{if(!connected)return;setLoading(true);setError('');setConfirm(false);try{const value=await api<ShutdownStatus>('shutdown.status',{serverId:server.id});setStatus(value);setSchedule(value.schedule||initial);}catch(e:any){setError(e.message);setStatus(null);}finally{setLoading(false);}};
 useEffect(()=>{load();},[server.id,connected]);
 const changed=!!status?.schedule&&JSON.stringify({...schedule,days:[...schedule.days].sort()})!==JSON.stringify({...status.schedule,days:[...status.schedule.days].sort()});
 const save=async()=>{if(!status)return;setSaving(true);setError('');setMessage('');try{const value=await api<ShutdownStatus>('shutdown.save',{serverId:server.id,schedule,revision:status.revision});setStatus(value);setSchedule(value.schedule||initial);setConfirm(false);setMessage('The server confirmed the backup.');onSaved();}catch(e:any){setError(e.message);setConfirm(false);}finally{setSaving(false);}};
 return <Modal title="Scheduled shutdown" onClose={()=>{if(!saving)onClose();}}>
  <div className="shutdown-target"><Clock size={22}/><div><strong>{server.name}</strong><span className="mono muted">{server.username}@{server.host}</span></div><span className="pill">Proxmox host</span></div>
  <p className="form-intro">Disable all Proxmox servers. The server has a shutdown script running, even after the application is closed.</p>
  {demo&&<div className="notice">Show mode: shutdown can only be set on your own Proxmox connection.</div>}
  {!demo&&!server.connected&&<div className="notice">First connect to this server on the Server page.</div>}
  {loading&&<p role="status" className="shutdown-loading"><Loader2 className="spin" size={18}/>query shutdown settings…</p>}
  {error&&<div role="alert" className="error-box">{error}</div>}
  {status&&!loading&&<>
   <div className="server-specs"><Spec label="Host" value={status.hostname}/><Spec label="Proxmox" value={status.pveVersion}/><Spec label="Server time zone" value={status.timezone}/><Spec label="Server time" value={new Date(status.serverTime).toLocaleString('en-US',{timeZone:status.timezone||undefined})}/><Spec label="Current schedule" value={status.schedule?.enabled?`${describe(status.schedule)} · ${status.schedule.time}`:'Off'}/></div>
   {!status.canEdit&&<div className="error-box">{status.reason}</div>}
   {status.warnings.map(warning=><div className="notice" key={warning}>{warning}</div>)}
   {status.canEdit&&<form onSubmit={e=>{e.preventDefault();setConfirm(true);setMessage('');}}>
    <fieldset className="shutdown-fields" disabled={saving||confirm}>
     <label className="check"><input type="checkbox" checked={schedule.enabled} onChange={e=>setSchedule({...schedule,enabled:e.target.checked})}/>Enable automatic shutdown</label>
     <Field label="Shutdown time" hint={`A szerver helyi ideje szerint (${status.timezone}).`}><input aria-label="Shutdown time" type="time" required value={schedule.time} onChange={e=>setSchedule({...schedule,time:e.target.value})}/></Field>
     <div className="field"><span>Which days?</span><div className="shutdown-days">{days.map(([day,name])=><label className={'shutdown-day '+(schedule.days.includes(day)?'selected':'')} key={day}><input type="checkbox" checked={schedule.days.includes(day)} onChange={e=>setSchedule({...schedule,days:e.target.checked?[...schedule.days,day]:schedule.days.filter(d=>d!==day)})}/>{name}</label>)}</div></div>
     <p className="muted tiny">After midnight, the new day is valid: Monday 00: 30 from Sunday to Monday night. This setting does not timer the turn-on.</p>
    </fieldset>
    {confirm?<div className="shutdown-confirm"><strong>{schedule.enabled?'Schedule shutdown':'Disable automatic shutdown'}</strong><p>{schedule.enabled?`${server.name} (${server.host}): ${describe(schedule)}, ${schedule.time}, ${status.timezone}. The full-scale and full-service shutdown will begin at the time.`:'The existing shutdown cronecap will be disabled. You can turn it back on later.'}</p><div className="modal-actions"><button type="button" disabled={saving} onClick={()=>setConfirm(false)}>Back</button><button type="button" className="primary" disabled={saving||!connected} onClick={save}>{saving?<Loader2 className="spin" size={15}/>:<Save size={15}/>}Save Settings on Server</button></div></div>:<div className="modal-actions"><button type="submit" className="primary" disabled={!connected||!changed||!schedule.days.length||!schedule.time}><Save size={15}/>Review Changes</button></div>}
   </form>}
   <p className="shutdown-note"><ShieldCheck size={16}/>Save changes the existing timing. The shutdown script and other cronecaps remain.</p>
  </>}
  {message&&<p role="status" className="form-status">{message}</p>}
  <div className="modal-actions"><button disabled={saving} onClick={onClose}>Close</button><div className="spacer"/><button disabled={!connected||loading||saving} onClick={load}><RefreshCw size={15}/>Refresh Status</button></div>
 </Modal>;
}
