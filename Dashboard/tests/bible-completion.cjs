const {dashboardDayProbe}=require('../bible_extension/completion.js');
const assert=require('node:assert/strict');
const day='https://www.bible.com/users/test/reading-plans/123-plan/subscription/456/day/3';
function doc(states){return{querySelector:()=>({querySelectorAll:selector=>states.map((state,i)=>({getAttribute:()=>new URL(day).pathname+'/segment/'+(i+1),firstElementChild:{textContent:state==='done'?'':String(i+1),querySelector:()=>state==='done'?{getAttribute:()=> 'M19.6627 6.13876 test'}:null}}))})};}
assert.deepEqual(dashboardDayProbe(doc(['done','new']),day,day).segments.map(s=>s.done),[true,false]);
assert.equal(dashboardDayProbe(doc(['done']),day.replace('/day/3','/day/4'),day),null);
assert.equal(dashboardDayProbe(doc(['done']),'https://evil.example',day),null);
assert.equal(dashboardDayProbe({querySelector:()=>null},day,day),null);
const unknown={querySelector:()=>({querySelectorAll:()=>[{getAttribute:()=>new URL(day).pathname+'/segment/1',firstElementChild:{textContent:'',querySelector:()=>({getAttribute:()=> 'different icon'})}}]})};
assert.equal(dashboardDayProbe(unknown,day,day),null);
console.log('PASS: exact account/subscription/day, observed checkmark, unknown UI fails closed.');
