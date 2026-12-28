const {_electron:electron}=require('@playwright/test');
const path=require('node:path');
(async()=>{
 const app=await electron.launch({...(process.env.HOMELAB_EXECUTABLE?{executablePath:process.env.HOMELAB_EXECUTABLE,args:[]}:{args:['.']}),env:{...process.env,HOMELAB_PROFILE:'/private/tmp/homelab-smoke-profile'},timeout:30000});
 const page=await app.firstWindow();page.setDefaultTimeout(10000);await page.waitForLoadState('domcontentloaded');
 const errors=[];page.on('pageerror',e=>{errors.push(e.message);console.error('PAGE ERROR',e.message);});
 await page.getByText('One place.',{exact:false}).waitFor();
 await page.screenshot({path:'assets/onboarding-preview.png'});
 await page.getByRole('button',{name:'Try Demo'}).click();
 await page.getByRole('heading',{name:'Resource history'}).waitFor();
 await page.screenshot({path:'assets/dashboard-preview.png'});
 for(const name of ['Servers','Containers','Compose stacks','My Apps','Docker Storage','Assistant','Event Log','Settings']){
  console.log('Navigate',name);await page.locator('.sidebar').getByRole('button',{name,exact:name!=='Servers'&&name!=='Assistant'}).first().click();
  await page.waitForTimeout(150);await page.screenshot({path:'assets/test-last-page.png'});
 }
 await page.locator('.sidebar').getByRole('button',{name:'Compose stacks',exact:true}).click();
 console.log('New stack');await page.getByRole('button',{name:'New Stack',exact:true}).click();
 await page.getByRole('button',{name:'docker run import'}).click();
 await page.getByLabel('Docker run command').fill('docker run -d --name web -p 8080:80 nginx:stable');
 await page.getByRole('button',{name:'Convert',exact:true}).click();
 const code=await page.getByRole('textbox',{name:'Configuration Editor'}).inputValue();
 if(!code.includes('8080:80'))throw Error('Converter UI did not populate editor');
 await page.screenshot({path:'assets/editor-preview.png'});
 console.log(JSON.stringify({errors,title:await page.title(),conversion:true}));
 await app.close();if(errors.length)process.exitCode=1;
})().catch(e=>{console.error(e);process.exit(1)});
