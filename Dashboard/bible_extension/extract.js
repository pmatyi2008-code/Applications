/* Reads only rendered plan-card text and links. No cookies, passwords or site internals. */
function dashboardExtractPlans(doc, locationUrl) {
 const location=new URL(locationUrl), user=location.pathname.match(/^\/users\/([A-Za-z0-9_.-]+)\/reading-plans\/?$/);
 if(location.origin!=='https://www.bible.com'||!user)return null;
 const active=Array.from(doc.querySelectorAll('button[aria-pressed="true"]')).some(b=>/^(My Plans|Saját terveim|Terveim)$/.test(b.textContent.trim()));
 if(!active)return null;
 const profile='https://www.bible.com/users/'+user[1]+'/reading-plans', plans=new Map();
 for(const a of doc.querySelectorAll('a[href*="/subscription/"]')) {
  const u=new URL(a.getAttribute('href'),location.origin), m=u.pathname.match(/^\/users\/[^/]*\/reading-plans\/([0-9]+-[a-z0-9-]+)\/subscription\/([0-9]+)\/day\/([0-9]+)\/?$/);
  if(u.origin!==location.origin||!m)continue;
  const text=a.textContent||'', progress=text.match(/Day\s+(\d+)\s+of\s+(\d+)/i)||text.match(/(\d+)\.\s*nap\s*(?:\/|a|az|összesen)?\s*(\d+)/i);
  const image=a.querySelector('img'), heading=a.querySelector('h1,h2,h3,h4');
  const name=(image?.getAttribute('alt')||heading?.textContent||'').trim();
  if(!name||!progress||Number(progress[1])!==Number(m[3]))continue;
  plans.set(m[2],{name,day:Number(progress[1]),total:Number(progress[2]),url:profile+'/'+m[1]+'/subscription/'+m[2]+'/day/'+m[3]});
 }
 if(!plans.size)return null; // Loading/login/unsupported layout must never erase cached plans.
 return {profile_url:profile,plans:Array.from(plans.values())};
}
if(typeof module!=='undefined')module.exports={dashboardExtractPlans};
