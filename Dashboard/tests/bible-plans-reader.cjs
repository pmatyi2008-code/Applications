const {chromium}=require('playwright');
const {spawn}=require('node:child_process');
const assert=require('node:assert/strict');
const fs=require('node:fs');
(async()=>{
 const base='http://127.0.0.1:18766';
 const server=spawn('.mac-build-venv/bin/python',['-c',"import train_server as s; s.ThreadingHTTPServer(('127.0.0.1',18766),s.Handler).serve_forever()"],{cwd:process.cwd(),env:{...process.env,DASHBOARD_DATA_HOME:'/private/tmp/dashboard-plan-reader-test'}});
 let browser;
 try{
  for(let i=0;i<60;i++){try{await fetch(base+'/health');break}catch{}await new Promise(r=>setTimeout(r,100));}
  browser=await chromium.launch({headless:true,});
  const page=await browser.newPage({viewport:{width:1366,height:768}}),errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  let completion=null,polls=0;
  const plans=[{id:'100',name:'Bible in 90 Days (B90)',day:1,total:90,url:'https://www.bible.com/users/test/reading-plans/53240-bible-in-90-days-b90/subscription/100/day/1'},{id:'101',name:'Robert Roberts',day:106,total:365,url:'https://www.bible.com/users/test/reading-plans/1-robert-roberts/subscription/101/day/106'}];
  await page.route('**/*',async route=>{
   const u=route.request().url();
   if(u===base+'/dashboard.html'){const r=await route.fetch();await route.fulfill({response:r,body:(await r.text()).replace("trains: 'http://127.0.0.1:8765'",`trains: '${base}'`)});}
   else if(u===base+'/bible/complete'){
    const body=route.request().postDataJSON();assert.equal(body.plan_id,'101');assert.equal(body.day,106);
    completion={id:'test-completion',plan_id:'101',day:106,status:'queued',message:'Waiting for the Bible appra…'};await route.fulfill({json:completion});
   }else if(u===base+'/bible/plans'){
    if(completion&&++polls>=3)completion={...completion,status:'done',message:'Read ✓ · Check in Bible app'};
    await route.fulfill({json:{plans,source:'bridge',paired:true,completion_supported:true,completion,day_states:completion?.status==='done'?{'101':{'106':{done:true}}}:{},received_at:new Date().toISOString()}});
   }
   else if(!u.startsWith(base))await route.abort();else await route.continue();
  });
  await page.goto(base+'/dashboard.html');await page.locator('#rbtn').click();
  await page.locator('[data-bp-plan="100"]').waitFor();
  assert.equal(await page.locator('.bp-dayrow').count(),90);
  await page.locator('[data-bp-day="1"]').click();
  await page.locator('#readerbody section').first().waitFor();
  assert.equal(await page.locator('#readerbody section').count(),15);
  assert.match(await page.locator('#readerbody').textContent(),/Kezdetben/);
  assert.equal(await page.locator('#readerdone').isVisible(),true);
  assert.equal(await page.locator('#readerprev').isDisabled(),true);
  await page.locator('#readernext').click();await page.waitForFunction(()=>document.querySelector('#readerbody h3')?.textContent.includes('16'));
  assert.match(await page.locator('#readertitle').textContent(),/^2\. nap/);
  const catalog=JSON.parse(fs.readFileSync('bible_plan_catalog.json'));
  const partialDay=catalog['53240-bible-in-90-days-b90'].days.findIndex(d=>d.includes('LEV.4.1-26'))+1;
  await page.locator('#readerclose').click();await page.locator(`[data-bp-day="${partialDay}"]`).click();
  await page.waitForFunction(()=>document.querySelector('#readerbody section:last-child h3')?.textContent.includes('4'));
  assert.equal(await page.locator('#readerbody section:last-child sup').last().textContent(),'26');
  await page.locator('#readerclose').click();await page.locator('[data-bp-plan="101"]').click();
  assert.equal(await page.locator('.bp-dayrow').count(),365);
  await page.screenshot({path:'/private/tmp/bible-plan-days.png'});
  await page.locator('[data-bp-day="106"]').click();await page.waitForFunction(()=>document.querySelectorAll('#readerbody section').length===3);
  assert.deepEqual(await page.locator('#readerbody h3').allTextContents(),['4 Exodus 35','Proverbs 26','John 8']);
  assert.equal(await page.locator('#readerdone').isVisible(),true);
  await page.locator('#readerdone').click();await page.waitForFunction(()=>document.querySelector('#readerdone').disabled);
  assert.equal(await page.locator('[data-bp-complete="106"]').getAttribute('aria-checked'),'mixed');
  await page.waitForFunction(()=>document.querySelector('[data-bp-complete="106"]')?.getAttribute('aria-checked')==='true');
  assert.match(await page.locator('#readerdone').textContent(),/Elolvasva/);
  await page.screenshot({path:'/private/tmp/bible-plan-reading.png'});
  await page.locator('#readerversion').selectOption('kjv');await page.waitForFunction(()=>document.querySelector('#readerbody h3')?.textContent==='Numbers 35');
  await page.locator('#readerclose').click();await page.locator('[data-bp-day="365"]').click();
  await page.waitForFunction(()=>document.querySelector('#readernext').disabled);
  await page.locator('#readerclose').click();await page.setViewportSize({width:390,height:844});
  assert.ok(await page.locator('#bibleplans').evaluate(el=>el.getBoundingClientRect().right<=innerWidth));
  await page.screenshot({path:'/private/tmp/bible-plan-mobile.png'});
  assert.deepEqual(errors,[]);console.log('Bible plan day lists, exact partial readings, translations, navigation and mobile layout passed.');
 }finally{await browser?.close();server.kill();}
})().catch(e=>{console.error(e);process.exit(1)});
