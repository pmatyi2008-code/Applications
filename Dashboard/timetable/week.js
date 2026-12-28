let weekRenderKey='';
function renderWeek(n=new Date()){
 const key=n.getDay()+'|'+n.getHours()+':'+n.getMinutes();if(key===weekRenderKey)return;weekRenderKey=key;
 const weekdays=[1,2,3,4,5],count=Math.max(...weekdays.map(d=>(CONFIG.plan[d]||[]).length)),mins=n.getHours()*60+n.getMinutes();
 let html='<table><caption>Your own hours specified in the file; the holes are marked separately.</caption><thead><tr><th scope="col">Hour / time</th>'+weekdays.map(d=>`<th scope="col" class="${d===n.getDay()?'today':''}">${DAYS[d]}${d===n.getDay()?' · ma':''}</th>`).join('')+'</tr></thead><tbody>';
 for(let i=0;i<count;i++){
  const [start,end]=CONFIG.bells[i];html+=`<tr><th scope="row"><b>${i+1}. Hour</b><time>${start}–${end}</time></th>`;
  for(const day of weekdays){const name=CONFIG.plan[day]?.[i],today=day===n.getDay(),current=today&&name&&name!=='Lyukas'&&mins>=toM(start)&&mins<toM(end);const cls=[today?'today':'',current?'current':'',name==='Lyukas'?'free':'',!name?'empty':''].join(' ');html+=`<td class="${cls}"${current?' aria-current="true"':''}>${name?esc(name):'—'}</td>`;}
  html+='</tr>';
 }
 $('#weektable').innerHTML=html+'</tbody></table>';
}
function openWeek(){weekRenderKey='';renderWeek();$('#weekdialog').showModal();if(!matchMedia('(prefers-reduced-motion: reduce)').matches)$('#weekdialog').animate([{opacity:0,transform:'translateY(16px) scale(.98)'},{opacity:1,transform:'translateY(0) scale(1)'}],{duration:250,easing:'cubic-bezier(.2,.7,.2,1)'});}
$('#plan').addEventListener('click',e=>{e.stopPropagation();openWeek();});
$('#plan').addEventListener('keydown',e=>{if(e.key==='Enter'||e.key===' '){e.preventDefault();e.stopPropagation();openWeek();}});
$('#weekdialog').addEventListener('click',e=>e.stopPropagation());
$('#weekclose').addEventListener('click',()=>$('#weekdialog').close());
$('#weekdialog').addEventListener('close',()=>$('#plan').focus());
