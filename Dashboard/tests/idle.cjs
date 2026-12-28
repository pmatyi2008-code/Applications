const {chromium}=require('playwright');
const {spawn}=require('node:child_process'),assert=require('node:assert/strict');
(async()=>{
 const server=spawn('python3',['tests/preview_server.py'],{cwd:process.cwd()});let browser;
 try{
  for(let i=0;i<50;i++){try{if((await fetch('http://127.0.0.1:18765/health')).ok)break;}catch{}await new Promise(r=>setTimeout(r,100));}
  browser=await chromium.launch({headless:true,});
  const page=await browser.newPage({reducedMotion:'reduce'}),errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  await page.route('**/*',async route=>{
   const u=route.request().url();
   if(!u.startsWith('http://127.0.0.1:18765'))return route.abort();
   if(u.endsWith('/dashboard.html')){const response=await route.fetch();return route.fulfill({response,body:(await response.text()).replace("trains: 'http://127.0.0.1:8765'","trains: 'http://127.0.0.1:18765'")});}
   return route.continue();
  });
  await page.clock.install({time:new Date('2026-10-27T11:00:00Z')});
  await page.goto('http://127.0.0.1:18765/dashboard.html');
  await page.clock.pauseAt(new Date('2026-10-27T12:00:00Z'));
  await page.click('#wx');await page.clock.fastForward(299999);
  assert.equal(await page.locator('#weatherdialog').evaluate(d=>d.open),true);
  await page.clock.fastForward(1);assert.equal(await page.locator('dialog[open]').count(),0);
  // Input resets the full five minutes, including events inside the AI frame.
  await page.click('#ai-open');const frame=page.frameLocator('#ai-frame');await frame.locator('#clear').waitFor();
  await page.clock.fastForward(240000);await frame.locator('#clear').click();
  await page.clock.fastForward(299999);assert.equal(await page.locator('#ai-dialog').evaluate(d=>d.open),true);
  await page.clock.fastForward(1);assert.equal(await page.locator('#ai-dialog').evaluate(d=>d.open),false);
  await page.waitForFunction(()=>document.getElementById('ai-frame').getAttribute('src')==='about:blank');
  // Keyboard input also resets the deadline.
  await page.click('#calendaropen');await page.clock.fastForward(240000);await page.keyboard.press('Tab');
  await page.clock.fastForward(299999);assert.equal(await page.locator('#calendardialog').evaluate(d=>d.open),true);
  await page.clock.fastForward(1);assert.equal(await page.locator('dialog[open]').count(),0);
  for(const selector of ['#plan','#vref','#rbtn']){
   await page.click(selector);await page.clock.fastForward(300000);
   assert.equal(await page.locator('dialog[open]').count(),0);assert.equal(await page.locator('#rp').evaluate(e=>e.hidden),true);
  }
  await page.click('#time');
  await page.evaluate(()=>{clockState.timer={duration:900000,remaining:900000,end:Date.now()+900000,active:true};clockState.sw.started=Date.now();saveClock();});
  await page.clock.fastForward(300000);assert.equal(await page.locator('#clockview').evaluate(d=>d.open),false);
  assert.equal(await page.evaluate(()=>clockState.timer.active),true);assert.ok(await page.evaluate(()=>swElapsed())>=300000);
  assert.deepEqual(errors,[]);console.log('PASS: exact five-minute return, weather/calendar/reader/timetable/clock/reading plan, AI iframe activity and cleanup, keyboard reset, running timer and stopwatch preserved.');
 }finally{if(browser)await browser.close();server.kill();}
})().catch(error=>{console.error(error);process.exit(1);});
