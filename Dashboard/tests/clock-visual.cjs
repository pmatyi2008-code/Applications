const {chromium}=require('playwright');
const {spawn}=require('node:child_process');
(async()=>{const server=spawn('python3',['tests/preview_server.py']);let b;try{
for(let i=0;i<30;i++){try{if((await fetch('http://127.0.0.1:18765')).ok)break}catch{}await new Promise(r=>setTimeout(r,100));}
b=await chromium.launch({headless:true,});
const p=await b.newPage({viewport:{width:390,height:844}});await p.route('**/*',r=>r.request().url().startsWith('http://127.0.0.1:18765')?r.continue():r.abort());
await p.goto('http://127.0.0.1:18765/dashboard.html');await p.click('#time');await p.waitForFunction(()=>!clockAnimating);await p.click('#tab-timer');await p.waitForTimeout(500);
console.log(await p.locator('#pane-timer').evaluate(e=>({opacity:getComputedStyle(e).opacity,animation:getComputedStyle(e).animation,hidden:e.hidden})));
await p.screenshot({path:'tests/clock-mobile-real.png'});
}finally{if(b)await b.close();server.kill();}})().catch(e=>{console.error(e);process.exit(1)});
