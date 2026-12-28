const {chromium}=require('playwright');
const {spawn}=require('node:child_process'), assert=require('node:assert/strict');
(async()=>{
 const server=spawn('python3',['tests/preview_server.py'],{cwd:process.cwd()});let browser;
 try{
  for(let i=0;i<50;i++){try{if((await fetch('http://127.0.0.1:18765/health')).ok)break;}catch{}await new Promise(r=>setTimeout(r,100));}
  browser=await chromium.launch({headless:true,args:['--autoplay-policy=no-user-gesture-required'],});
  const page=await browser.newPage(), errors=[], sent=[];
  page.on('pageerror',e=>errors.push(e.message));
  await page.route('**/*',async route=>{
   const url=route.request().url();
   if(!url.startsWith('http://127.0.0.1:18765'))return route.abort();
   if(url.includes('/dashboard.html')){const response=await route.fetch();return route.fulfill({response,body:(await response.text()).replace("trains: 'http://127.0.0.1:8765'","trains: 'http://127.0.0.1:18765'")});}
   if(url.endsWith('/display/alarms'))sent.push(JSON.parse(route.request().postData()));
   return route.continue();
  });
  const initial=page.waitForResponse(r=>r.url().endsWith('/display/alarms'));
  await page.goto('http://127.0.0.1:18765/dashboard.html?windows=1');
  assert.equal((await initial).status(),200);
  await page.waitForFunction(()=>clockAudioReady());
  const added=page.waitForResponse(r=>r.url().endsWith('/display/alarms'));
  const next=await page.evaluate(()=>{const next=Date.now()+60000;clockState.alarms.push({id:'windows-test',time:'07:00',next,enabled:true,label:'Windows',days:[],sound:'classic'});saveClock();return next;});
  assert.equal((await added).status(),200);assert.deepEqual(sent.at(-1).alarms,[next]);
  const fired=page.waitForResponse(r=>r.url().endsWith('/display/alarms')&&JSON.parse(r.request().postData()).fired===next);
  await page.evaluate(next=>checkClockDue(next+1),next);assert.equal((await fired).status(),200);
  await page.waitForFunction(()=>!clockState.alarms[0].enabled);
  await page.reload();
  await page.waitForFunction(()=>clockState.alarms.some(a=>a.id==='windows-test'&&!a.enabled));
  assert.equal(await page.locator('#weatherdialog').count(),1);assert.equal(await page.locator('#weekdialog').count(),1);assert.equal(await page.locator('#calendardialog').count(),1);
  assert.deepEqual(errors,[]);
  console.log('PASS: Windows alarm sync, session authentication, fired notification, automatic audio, persistent alarms, existing dialogs.');
 }finally{if(browser)await browser.close();server.kill();}
})().catch(error=>{console.error(error);process.exit(1);});
