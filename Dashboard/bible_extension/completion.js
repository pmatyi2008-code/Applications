/* Only visible day/segment controls; no site API, cookie or hidden application state. */
function dashboardDayProbe(doc, pageUrl, dayUrl) {
 const page=new URL(pageUrl),day=new URL(dayUrl);
 if(day.origin!=='https://www.bible.com'||!/^\/users\/[A-Za-z0-9_.-]+\/reading-plans\/[0-9]+-[a-z0-9-]+\/subscription\/[0-9]+\/day\/[0-9]+$/.test(day.pathname)||page.origin!==day.origin)return null;
 const main=doc.querySelector('main');if(!main)return null;
 if(page.pathname===day.pathname){
  const segments=[];
  for(const link of main.querySelectorAll('a[href*="/segment/"]')){
   const url=new URL(link.getAttribute('href'),page.origin),tail=url.pathname.slice(day.pathname.length);
   if(url.origin!==day.origin||!url.pathname.startsWith(day.pathname+'/segment/')||!/^\/segment\/[1-9][0-9]*$/.test(tail))return null;
   const number=Number(tail.split('/').at(-1)),marker=link.firstElementChild;
   if(!marker)return null;
   const check=marker.querySelector('svg path')?.getAttribute('d');
   const done=Boolean(check?.startsWith('M19.6627 6.13876'));
   if(!done&&marker.textContent.trim()!==String(number))return null;
   if(!segments.some(s=>s.number===number))segments.push({number,url:url.href,done});
  }
  segments.sort((a,b)=>a.number-b.number);
  if(!segments.length||segments.length>100||segments.some((s,i)=>s.number!==i+1))return null;
  return {kind:'day',url:day.href,segments};
 }
 const tail=page.pathname.slice(day.pathname.length);
 if(page.pathname.startsWith(day.pathname+'/segment/')&&/^\/segment\/[1-9][0-9]*$/.test(tail)){
  const number=Number(tail.split('/').at(-1));
  const count=Array.from(main.querySelectorAll('button')).find(b=>new RegExp('^'+number+' of [0-9]+$').test(b.textContent.trim()));
  const back=Array.from(main.querySelectorAll('a[href]')).find(a=>new URL(a.getAttribute('href'),page.origin).href===day.href);
  const next=Array.from(main.querySelectorAll('button')).filter(b=>/^(Continue|Folytatás)$/.test(b.textContent.trim()));
  if(!count||!back||next.length!==1||next[0].disabled)return null;
  return {kind:'segment',url:page.href,number};
 }
 return null;
}
if(typeof module!=='undefined')module.exports={dashboardDayProbe};
