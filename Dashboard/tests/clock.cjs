const {chromium}=require('playwright');
const {spawn}=require('node:child_process'),assert=require('node:assert/strict');
(async()=>{
 const server=spawn('python3',['tests/preview_server.py'],{cwd:process.cwd()});let browser;
 try{
  for(let i=0;i<40;i++){try{if((await fetch('http://127.0.0.1:18765')).ok)break}catch{}await new Promise(r=>setTimeout(r,100));}
  browser=await chromium.launch({headless:true,});
  const context=await browser.newContext({viewport:{width:1440,height:900},timezoneId:'Europe/Budapest'}),page=await context.newPage(),errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  await page.route('**/*',async r=>{const u=r.request().url();if(u==='http://127.0.0.1:18765/dashboard.html'){const res=await r.fetch();await r.fulfill({response:res,body:(await res.text()).replace("trains: 'http://127.0.0.1:8765'","trains: 'http://127.0.0.1:18765'")});}else if(!u.startsWith('http://127.0.0.1:18765'))await r.abort();else await r.continue();});
  await page.clock.install({time:new Date('2026-10-26T11:00:00Z')});
  await page.goto('http://127.0.0.1:18765/dashboard.html');
  await page.click('#time');await page.waitForFunction(()=>!clockAnimating);assert.equal(await page.locator('#clockview').evaluate(e=>e.open),true);
  assert.match(await page.locator('#fullsec').textContent(),/^\d{2}$/);
  await page.screenshot({path:'tests/clock-desktop.png'});
  await page.click('#tab-stopwatch');await page.click('#swstart');await page.clock.fastForward(12500);
  assert.ok(await page.evaluate(()=>swElapsed())>=12500);
  await page.click('#swlap');assert.equal(await page.locator('#swlaps li').count(),1);
  await page.click('#swstart');const paused=await page.evaluate(()=>swElapsed());await page.clock.fastForward(3000);assert.equal(await page.evaluate(()=>swElapsed()),paused);
  await page.click('#swstart');await page.click('#clockclose');await page.waitForFunction(()=>!document.querySelector('#clockview').open);
  assert.equal(await page.locator('#clockmini [data-clockopen="stopwatch"]').count(),1);
  await page.locator('#clockmini [data-clockopen="stopwatch"]').click();await page.waitForFunction(()=>!clockAnimating);assert.equal(await page.locator('#pane-stopwatch').isVisible(),true);
  await page.click('#tab-timer');await page.fill('#timerminutes','0');await page.fill('#timerseconds','3');await page.click('#timerstart');
  await page.click('#clockclose');await page.waitForFunction(()=>!document.querySelector('#clockview').open);
  assert.equal(await page.locator('#clockmini [data-clockopen="timer"]').count(),1);
  await page.clock.fastForward(4000);await page.waitForSelector('#clockalert:not([hidden])');assert.match(await page.locator('#clockalerttitle').textContent(),/time is up/i);
  assert.equal(await page.locator('#clockmini [data-clockopen="timer"]').count(),0);await page.click('#clockdismiss');assert.equal(await page.locator('#clockalert').isVisible(),false);
  // Even after the running stop update, you still count from the original time stamp.
  const beforeReload=await page.evaluate(()=>swElapsed());await page.reload();assert.ok(await page.evaluate(()=>swElapsed())>=beforeReload);
  await page.click('#time');await page.waitForFunction(()=>!clockAnimating);await page.click('#tab-timer');await page.fill('#timerseconds','30');await page.click('#timerstart');await page.clock.fastForward(5000);await page.click('#timerstart');
  const remaining=await page.evaluate(()=>timerRemaining());await page.clock.fastForward(5000);assert.equal(await page.evaluate(()=>timerRemaining()),remaining);
  await page.reload();await page.click('#time');await page.waitForFunction(()=>!clockAnimating);await page.click('#tab-timer');assert.equal(await page.locator('#timerstart').textContent(),'Continue');
  await page.click('#timerstart');await page.clock.fastForward(1000);assert.ok(await page.evaluate(()=>timerRemaining())<remaining);await page.click('#timerreset');
  await page.click('#tab-alarms');const alarmTime=await page.evaluate(()=>{const d=new Date(Date.now()+60000);return String(d.getHours()).padStart(2,'0')+':'+String(d.getMinutes()).padStart(2,'0');});
  await page.fill('#alarmtime',alarmTime);await page.fill('#alarmlabel','Start');await page.click('#alarmform button[type="submit"]');
  await page.fill('#alarmlabel','Every day');await page.check('#alarmrepeat');await page.click('#alarmform button[type="submit"]');assert.equal(await page.locator('.alarm-row').count(),2);
  await page.click('#clockclose');await page.waitForFunction(()=>!document.querySelector('#clockview').open);assert.equal(await page.locator('#clockmini [data-clockopen="alarms"]').count(),1);
  await page.clock.fastForward(61000);assert.equal(await page.evaluate(()=>clockState.alerts.length),2);assert.equal(await page.evaluate(()=>clockState.alarms.find(a=>a.label==='Start').enabled),false);assert.equal(await page.evaluate(()=>clockState.alarms.find(a=>a.repeat).enabled),true);
  await page.click('#clocksnooze');assert.equal(await page.evaluate(()=>clockState.alarms.filter(a=>a.label.includes('szundi')).length),1);await page.click('#clockdismiss');
  await page.click('#time');await page.waitForFunction(()=>!clockAnimating);await page.click('#tab-alarms');
  assert.ok(await page.locator('.alarm-row').count()>=3);await page.locator('.alarm-toggle').first().click();await page.locator('.alarm-delete').last().click();
  await page.screenshot({path:'tests/clock-alarms.png'});
  // Signal is also available above the reading top player.
  await page.evaluate(()=>{addClockAlert('timer','Test');clockTick();});assert.equal(await page.locator('#clockalert').evaluate(e=>e.parentElement.id),'clockview');await page.click('#clockdismiss');
  await page.keyboard.press('Escape');await page.waitForFunction(()=>!document.querySelector('#clockview').open);
  await page.screenshot({path:'tests/clock-mini.png'});
  await page.click('#vtext');await page.waitForSelector('#readerbody section');await page.evaluate(()=>{addClockAlert('timer','Reading test');clockTick();});assert.equal(await page.locator('#clockalert').evaluate(e=>e.parentElement.id),'reader');await page.click('#clockdismiss');await page.click('#readerclose');
  await page.setViewportSize({width:390,height:844});await page.click('#time');await page.waitForFunction(()=>!clockAnimating);await page.click('#tab-timer');await page.clock.runFor(350);assert.equal(await page.locator('#tab-timer').getAttribute('aria-selected'),'true');assert.equal(await page.locator('#pane-timer').isVisible(),true);await page.screenshot({animations:'disabled',path:'tests/clock-mobile.png'});assert.ok(await page.evaluate(()=>document.querySelector('#clockview').getBoundingClientRect().right<=innerWidth));
  await page.emulateMedia({reducedMotion:'reduce'});await page.click('#clockclose');await page.click('#time');assert.equal(await page.evaluate(()=>clockAnimating),false);
  assert.deepEqual(errors,[]);console.log('PASS: animated opening / closing, seconds, stop and round time, pause / continue, step back, rescue / update, maturity, single and daily alarm, nap, signal line, reading sign, mobile, reduced movement.');
 }finally{if(browser)await browser.close();server.kill();}
})().catch(e=>{console.error(e);process.exit(1)});
