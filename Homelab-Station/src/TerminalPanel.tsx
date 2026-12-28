import {useEffect,useRef,useState} from 'react';
import {Terminal} from '@xterm/xterm';
import {FitAddon} from '@xterm/addon-fit';
import {X,TerminalSquare,Check,Loader2} from 'lucide-react';
import {api} from './api';
import '@xterm/xterm/css/xterm.css';
export type Session={id:string;title:string;method:string;args:any;interactive:boolean;onEnd?:()=>void};
export function TerminalPanel({session,onClose}:{session:Session;onClose:()=>void}){const ref=useRef<HTMLDivElement>(null);const [ended,setEnded]=useState(false);const [code,setCode]=useState<number>();
 useEffect(()=>{const terminal=new Terminal({cursorBlink:session.interactive,convertEol:true,fontFamily:'"SF Mono", Menlo, monospace',fontSize:12,lineHeight:1.4,scrollback:5000,theme:{background:'#0c1119',foreground:'#cdd8e7',cursor:'#74aaff',selectionBackground:'#34435f'}});const fit=new FitAddon();terminal.loadAddon(fit);terminal.open(ref.current!);fit.fit();let disposed=false;const unsub=window.homelab?.on(e=>{if(e.streamId!==session.id)return;if(e.type==='stream')terminal.write(e.data||'');if(e.type==='streamEnd'){setEnded(true);setCode(e.code);terminal.write(`\r\n\x1b[90m[Session completed${e.code!==undefined?`; code: ${e.code}`:''}]\x1b[0m\r\n`);session.onEnd?.();}});const input=terminal.onData(data=>{if(session.interactive)api('stream.write',{streamId:session.id,data}).catch(()=>{});});const resize=()=>{fit.fit();api('stream.resize',{streamId:session.id,cols:terminal.cols,rows:terminal.rows}).catch(()=>{});};const observer=new ResizeObserver(resize);observer.observe(ref.current!);
 api(session.method,{...session.args,streamId:session.id}).then(()=>{if(disposed){api('stream.close',{streamId:session.id}).catch(()=>{});return;}resize();terminal.focus();}).catch(e=>{if(!disposed){terminal.write('\r\n\x1b[31m'+e.message+'\x1b[0m\r\n');setEnded(true);setCode(1);}});
 return ()=>{disposed=true;unsub?.();input.dispose();observer.disconnect();terminal.dispose();api('stream.close',{streamId:session.id}).catch(()=>{});};
 },[session.id]);
 return <section className="terminal-panel"><div className="terminal-bar"><TerminalSquare size={15}/><strong>{session.title}</strong><span className={'pill '+(ended?(code?'danger':'good'):'')}>{ended?<><Check size={11}/>Closed</>:<><Loader2 size={11} className="spin"/>Active</>}</span><span className="spacer"/><span className="muted">{session.interactive?'Interactive SSH · xterm-256color':'Live command output'}</span><button className="icon-button" title="Close Terminal" onClick={onClose}><X size={16}/></button></div><div className="terminal-body" ref={ref}/></section>;
}
