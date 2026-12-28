const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict');
async function scenario(failVerification=false){
 const url='https://www.bible.com/users/test/reading-plans/123-plan/subscription/456/day/3';
 const job={id:'job1',plan_id:'456',day:3,url,profile_url:'https://www.bible.com/users/test/reading-plans',receipt:'receipt',expires:Date.now()/1000+300};
 let listener,phase='day',selected,states=[true,false,false],updates=[],finishes=[],closed=[],clicks=[],onUpdated,claimed=false,reloaded=false;
 const chrome={storage:{local:{get:async()=>({token:'token'}),set:async()=>{}}},tabs:{query:async()=>[],get:async()=>({}),create:async args=>{assert.equal(args.url,url);assert.equal(args.active,false);return{id:8}},sendMessage:async(id,m)=>{
  assert.equal(id,8);assert.equal(m.dayUrl,url);
  if(m.type==='day-probe'){if(failVerification&&reloaded)return null;return phase==='day'?{kind:'day',segments:states.map((done,i)=>({number:i+1,url:url+'/segment/'+(i+1),done}))}:{kind:'segment',number:selected};}
  if(m.type==='open-segment'){selected=Number(m.url.split('/').at(-1));assert.equal(states[selected-1],false);phase='segment';clicks.push(selected);return{ok:true};}
  if(m.type==='continue-segment'){assert.equal(m.number,selected);states[selected-1]=true;phase='day';return{ok:true};}
 },update:async(id,args)=>{assert.equal(args.url,url);updates.push(args.url);phase='day';onUpdated(id,{status:'complete'});},reload:async id=>{reloaded=true;phase='day';onUpdated(id,{status:'complete'});},remove:async id=>closed.push(id),onUpdated:{addListener:fn=>onUpdated=fn,removeListener:()=>{}}},alarms:{create:async()=>{},onAlarm:{addListener:()=>{}}},action:{onClicked:{addListener:()=>{}}},runtime:{onStartup:{addListener:()=>{}},onMessage:{addListener:fn=>listener=fn},getURL:p=>'chrome-extension://'+'a'.repeat(32)+'/'+p}};
 const fetch=async(path,opts)=>{assert.equal(opts.headers['X-Bible-Bridge-Token'],'token');const data=JSON.parse(opts.body);if(path.endsWith('/active'))return{ok:true,json:async()=>({active:true})};if(path.endsWith('/claim')){assert.equal(claimed,false);claimed=true;return{ok:true,json:async()=>({job})};}assert.ok(path.endsWith('/finish'));finishes.push(data);return{ok:true,json:async()=>({ok:true})};};
 const ctx={chrome,fetch,URL,AbortSignal,Date,JSON,Number,Promise,setTimeout:(fn,ms)=>setTimeout(fn,ms===30000?5000:1),clearTimeout};
 vm.runInNewContext(fs.readFileSync('bible_extension/background.js','utf8'),ctx);
 await ctx.completePending();
 assert.deepEqual(clicks,[2,3]);assert.deepEqual(closed,[8]);assert.equal(finishes.length,1);
 assert.equal(finishes[0].verified,!failVerification);assert.equal(finishes[0].url,url);assert.equal(finishes[0].receipt,'receipt');
}
(async()=>{await scenario();await scenario(true);console.log('PASS: only unread segments of explicitly queued day, reload verification, failure produces no confirmed check, own work tab closed.');})().catch(e=>{console.error(e);process.exit(1)});
