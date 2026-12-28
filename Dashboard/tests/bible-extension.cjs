const {dashboardExtractPlans}=require('../bible_extension/extract.js');
const assert=require('node:assert/strict');
function card(name,day,total,url,continueOnly=false){return {textContent:continueOnly?'Continue':name+'Day '+day+' of '+total,getAttribute:n=>n==='href'?url:null,querySelector:s=>s==='img'&&!continueOnly?{getAttribute:()=>name}:null};}
const profile='https://www.bible.com/users/test-user/reading-plans';
const url='/users//reading-plans/123-test-plan/subscription/123456/day/3';
const doc={querySelectorAll:s=>s.startsWith('button')?[{textContent:'My Plans'}]:[card('Test plan',3,30,url),card('Test plan',3,30,url,true)]};
const result=dashboardExtractPlans(doc,profile);
assert.equal(result.plans.length,1);assert.equal(result.plans[0].day,3);assert.equal(result.plans[0].url,profile+'/123-test-plan/subscription/123456/day/3');
assert.equal(dashboardExtractPlans(doc,profile+'/123-test-plan/subscription/123456/day/3'),null);
assert.equal(dashboardExtractPlans({querySelectorAll:()=>[]},profile),null);
assert.equal(dashboardExtractPlans({querySelectorAll:s=>s.startsWith('button')?[{textContent:'Completed'}]:doc.querySelectorAll(s)},profile),null);
assert.equal(dashboardExtractPlans(doc,'https://evil.example/users/test-user/reading-plans'),null);
console.log('PASS: only own rendered plan cards; hydration URLs normalized; duplicate Continue link ignored; no guessed progress.');
