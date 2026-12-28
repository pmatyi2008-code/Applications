const {chromium}=require('playwright');
const {spawn}=require('node:child_process');
const assert=require('node:assert/strict');
(async()=>{
 const server=spawn('python3',['tests/preview_server.py']);let browser;
 try{
  for(let i=0;i<40;i++){try{if((await fetch('http://127.0.0.1:18765/health')).ok)break;}catch{}await new Promise(r=>setTimeout(r,100));}
  browser=await chromium.launch({headless:true,});
  const page=await browser.newPage(),errors=[],actions=[];
  let state={supported:false};page.on('pageerror',e=>errors.push(e.message));
  await page.route('**/*',async route=>{
   const req=route.request(),url=new URL(req.url());
   if(url.pathname==='/desktop/update'){
    if(req.method()==='POST'){const body=req.postDataJSON();actions.push(body.action);if(body.action==='install')state={...state,busy:true,message:'Download…'};}
    assert.ok(req.headers()['x-dashboard-token']);
    return route.fulfill({contentType:'application/json',body:JSON.stringify(state)});
   }
   if(url.origin!=='http://127.0.0.1:18765')return route.abort();
   return route.continue();
  });
  await page.goto('http://127.0.0.1:18765/dashboard.html');
  await page.evaluate(()=>desktopUpdate());
  assert.equal(await page.locator('#desktop-update').isVisible(),false);
  state={supported:true,current:'2.1.1',available:null,busy:false,message:'The latest version runs.'};
  await page.evaluate(()=>desktopUpdate());await page.locator('#desktop-update').click();
  await page.waitForFunction(()=>!document.querySelector('#desktop-update').disabled);
  assert.deepEqual(actions,['check']);
  state={...state,available:'2.1.2'};await page.evaluate(()=>desktopUpdate());
  assert.match(await page.locator('#desktop-update').textContent(),/Update and restart/i);
  await page.locator('#desktop-update').click();await page.waitForFunction(()=>document.querySelector('#desktop-update').disabled);
  assert.deepEqual(actions,['check','install']);assert.deepEqual(errors,[]);
  console.log('PASS: update control hidden outside EXE; manual check, update and download progress with session token.');
 }finally{if(browser)await browser.close();server.kill();}
})().catch(error=>{console.error(error);process.exitCode=1;});
