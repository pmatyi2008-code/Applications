const {chromium}=require('playwright');
const {spawn}=require('node:child_process'),assert=require('node:assert/strict');
(async()=>{
 const server=spawn('python3',['tests/preview_server.py'],{cwd:process.cwd()});let browser;
 try{
  for(let i=0;i<50;i++){try{if((await fetch('http://127.0.0.1:18765/health')).ok)break;}catch{}await new Promise(r=>setTimeout(r,100));}
  browser=await chromium.launch({headless:true,});
  const page=await browser.newPage(),errors=[];let configured=false,submitted;
  page.on('pageerror',e=>errors.push(e.message));
  await page.route('**/*',async route=>{
   const u=new URL(route.request().url());
   if(u.origin!=='http://127.0.0.1:18765')return route.abort();
   if(u.pathname==='/calendar/setup'){submitted=route.request().postDataJSON();assert.ok(route.request().headers()['x-dashboard-token'].length>=32);configured=true;return route.fulfill({json:{configured:true,calendars:['Test']}});}
   if(u.pathname==='/calendar')return route.fulfill({json:{configured,events:[],calendars:configured?['Test']:[],updated:new Date().toISOString()}});
   return route.continue();
  });
  await page.goto('http://127.0.0.1:18765/dashboard.html');await page.click('#calendaropen');
  await page.waitForSelector('#calendaraccount',{state:'visible'});
  await page.fill('#calendaraccount','test@example.invalid');await page.fill('#calendarpassword','test-only-password');
  await page.screenshot({path:'tests/calendar-setup.png'});
  await page.click('#calendarconnect');await page.waitForFunction(()=>calendarInfo?.configured===true&&!calendarLoading);
  assert.deepEqual(submitted,{username:'test@example.invalid',password:'test-only-password'});
  assert.equal(await page.inputValue('#calendarpassword'),'');assert.equal(await page.locator('#calendarconnection').getAttribute('open'),null);
  assert.equal(await page.evaluate(()=>JSON.stringify({...localStorage}).includes('test-only-password')),false);
  assert.deepEqual(errors,[]);console.log('PASS: inline iCloud setup, authenticated request, success refresh, cleared password, no localStorage credential.');
 }finally{if(browser)await browser.close();server.kill();}
})().catch(error=>{console.error(error);process.exit(1);});
