const {chromium}=require('playwright');
const {spawn}=require('node:child_process');
const assert=require('node:assert/strict');
(async()=>{
 const server=spawn('python3',['tests/preview_server.py'],{cwd:process.cwd()});
 let browser;
 try {
  for(let i=0;i<40;i++){try{if((await fetch('http://127.0.0.1:18765')).ok)break}catch{}await new Promise(r=>setTimeout(r,100));}
  browser=await chromium.launch({headless:true,});
  const context=await browser.newContext({viewport:{width:1440,height:900}});
  const page=await context.newPage(),errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  await page.route('**/*',async route=>{
   const u=route.request().url();
   if(u==='http://127.0.0.1:18765/dashboard.html'){
    const res=await route.fetch(); await route.fulfill({response:res,body:(await res.text()).replace("trains: 'http://127.0.0.1:8765'","trains: 'http://127.0.0.1:18765'")});
   }else if(!u.startsWith('http://127.0.0.1:18765'))await route.abort();else await route.continue();
  });
  await page.addInitScript(()=>{if(!localStorage.getItem('testSeed')){localStorage.setItem('olvasasiTerv.v1',JSON.stringify({start:'2026-10-26',done:{1:true}}));localStorage.setItem('testSeed','yes');}});
  await page.goto('http://127.0.0.1:18765/dashboard.html');
  await page.waitForFunction(()=>document.querySelector('#vref').textContent.includes('41:10'));
  assert.match(await page.locator('#vtext').textContent(),/Fear thou not/i);
  const stored=JSON.parse(await page.evaluate(()=>localStorage.getItem('olvasasiTerv.v2')));
  assert.equal(stored.start,'2026-10-26');assert.equal(stored.readChapters['GEN.1'],true);assert.equal(stored.done['1'],true);
  assert.ok(await page.evaluate(()=>localStorage.getItem('olvasasiTerv.v1')));
  await page.click('#rbtn');assert.equal(await page.locator('.rr').count(),365);
  await page.locator('.rr[data-k="274"] .rt').click();
  await page.waitForSelector('#readerbody section');assert.equal(await page.locator('#readerbody section').count(),2);
  assert.match(await page.locator('#readerbody h3').first().textContent(),/Luke 1/);
  assert.match(await page.locator('#readerbody h3').last().textContent(),/John 1/);
  assert.equal(await page.locator('#readerdone').textContent(),'Mark as read ✓');
  await page.selectOption('#readerversion','kjv');await page.waitForFunction(()=>document.querySelector('#readerbody').lang==='en');
  assert.match(await page.locator('#readerbody').textContent(),/In the beginning was the Word/);
  await page.click('#readerdone');assert.match(await page.locator('#readerdone').textContent(),/Elolvasva/);
  await page.click('#readernext');await page.waitForFunction(()=>document.querySelector('#readertitle').textContent.startsWith('275.'));
  await page.waitForSelector('#readerbody section');assert.match(await page.locator('#readerbody h3').first().textContent(),/Matthew/);
  await page.screenshot({path:'tests/reader-desktop.png'});
  await page.click('#readerclose');assert.equal(await page.locator('.rr[data-k="274"] .cb').getAttribute('aria-checked'),'true');
  await page.click('#rpclose');assert.match(await page.locator('#vtext').textContent(),/Fear thou not/);
  await page.reload();await page.waitForFunction(()=>document.querySelector('#vtext').textContent.includes('Fear thou not'));
  assert.equal(await page.locator('#vversion').inputValue(),'kjv');
  await page.click('#vtext');await page.waitForSelector('#readerbody section');assert.match(await page.locator('#readerbody').textContent(),/Fear thou not/);
  await page.click('#readerchapter');await page.waitForFunction(()=>document.querySelectorAll('#readerbody p').length>1);
  assert.equal(await page.locator('#readerbody p').count(),29);
  await page.setViewportSize({width:390,height:844});await page.screenshot({path:'tests/reader-mobile.png'});
  assert.ok(await page.locator('#readerclose').isVisible());
  assert.ok(await page.evaluate(()=>document.querySelector('#reader').getBoundingClientRect().right<=innerWidth));
  await page.keyboard.press('Escape');assert.equal(await page.locator('#reader').evaluate(e=>e.open),false);
  await page.setViewportSize({width:1440,height:900});
  await page.route('**/passage?**',route=>route.abort());
  await page.click('#vref');await page.waitForSelector('#readerretry');assert.equal(await page.locator('#readerdone').isEnabled(),false);
  await page.unroute('**/passage?**');await page.click('#readerretry');await page.waitForSelector('#readerbody section');
  await page.click('#readerclose');
  // Offline fallback must keep the selected language.
  await page.route('http://127.0.0.1:18765/',route=>route.abort());await page.reload();
  await page.waitForFunction(()=>document.querySelector('#vsrc').textContent.includes('offline copy'));
  assert.equal(await page.locator('#vversion').inputValue(),'kjv');assert.match(await page.locator('#vsrc').textContent(),/King James/);
  assert.deepEqual(errors,[]);
  console.log('PASS: transfer of progress, 365 days, reader, separate whistling, KJV change and rescue, daily poem, full chapter, mobile, Escape, error and retry, offline KJV.');
 } finally {if(browser)await browser.close();server.kill();}
})().catch(e=>{console.error(e);process.exit(1)});
