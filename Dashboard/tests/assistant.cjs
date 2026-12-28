const {chromium}=require('playwright');
const {spawn}=require('node:child_process');
const assert=require('node:assert/strict');
(async()=>{
 const server=spawn('python3',['-c','from http.server import ThreadingHTTPServer; from train_server import Handler; ThreadingHTTPServer(("127.0.0.1",18768),Handler).serve_forever()']);
 let browser;
 try{
  for(let i=0;i<50;i++){try{if((await fetch('http://127.0.0.1:18768/dashboard.html')).ok)break;}catch{}await new Promise(r=>setTimeout(r,100));}
  browser=await chromium.launch({headless:true,});
  const page=await browser.newPage({viewport:{width:1280,height:800}}),errors=[];
  page.on('pageerror',e=>errors.push(e.stack));
  await page.route('**/*',async route=>{
   const url=route.request().url();
   if(url.endsWith('/assistant/talk')){
    const body=route.request().postDataJSON();assert.ok(body.audio);assert.ok(Array.isArray(body.history));
    await route.fulfill({json:{text:'Szia!',reply:'Hey, how can I help you?',audio:Buffer.from('RIFF-test').toString('base64')}});
   }else if(!url.startsWith('http://127.0.0.1:18768'))await route.abort();else await route.continue();
  });
  await page.addInitScript(()=>{
   navigator.mediaDevices.getUserMedia=async()=>({getTracks:()=>[{stop(){window.trackStopped=true;}}]});
   window.MediaRecorder=class{constructor(){this.state='inactive';this.mimeType='audio/webm';}start(){this.state='recording';}stop(){this.state='inactive';this.ondataavailable?.({data:new Blob(['fake audio'])});this.onstop?.();}};
  });
  await page.goto('http://127.0.0.1:18768/dashboard.html');
  await page.click('#ai-open');
  const frame=page.frameLocator('#ai-frame');
  await frame.locator('#record').click();
  await assert.equal(await frame.locator('#record').innerText(),'Stop recording');
  await frame.locator('#record').click();
  await frame.locator('#log article').last().waitFor();
  assert.equal(await frame.locator('#log article').count(),2);
  assert.match(await frame.locator('#log').innerText(),/how can I help/i);
  assert.equal(await page.frames().find(f=>f.url().endsWith('/assistant/')).evaluate(()=>window.trackStopped),true);
  await page.screenshot({path:'tests/assistant-desktop.png'});
  await page.setViewportSize({width:390,height:844});
  assert.equal(await frame.locator('body').evaluate(e=>e.scrollWidth<=innerWidth),true);
  await frame.locator('#clear').click();assert.equal(await frame.locator('#log article').count(),0);
  await page.click('#ai-close');assert.equal(await page.locator('#ai-dialog').evaluate(e=>e.open),false);
  assert.deepEqual(errors,[]);
  console.log('Assistant: recording, reply, microphone cleanup, mobile layout and close passed.');
 }finally{await browser?.close();server.kill();}
})().catch(e=>{console.error(e);process.exitCode=1;});
