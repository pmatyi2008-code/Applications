const test=require('node:test');
const assert=require('node:assert/strict');
const {execFileSync}=require('node:child_process');
const {shutdownCommand,validateSchedule}=require('../electron/shutdown.cjs');
test('shutdown commands use fixed actions and reject injected times, revisions and weekdays',()=>{
 const schedule={enabled:true,time:'00:30',days:[0,1,2,3,4,5,6]};
 for(const change of [{time:'24:00'},{time:'00:30\nreboot'},{days:[]},{days:[1,1]},{days:[7]},{enabled:1}])assert.throws(()=>validateSchedule({...schedule,...change}));
 assert.throws(()=>shutdownCommand('now'));
 assert.throws(()=>shutdownCommand('save',{schedule,revision:'x; poweroff'}));
 const command=shutdownCommand('save',{schedule,revision:'a'.repeat(64)});
 assert.ok(command.startsWith('# homelab-shutdown:save'));
 assert.ok(command.includes('sudo -n -- python3 -c'));
});
test('remote cron helper: parsing, preservation, backups, concurrency and no shutdown execution',()=>{
 execFileSync('python3',['tests/shutdown_test.py'],{stdio:'pipe'});
});
