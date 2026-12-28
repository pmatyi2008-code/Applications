const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const html = fs.readFileSync('dashboard.html', 'utf8');
const script = html.slice(html.indexOf('let trainPending'), html.indexOf('const pct ='));
const elements = { '#tlist': {innerHTML: ''}, '#trainTitle': {textContent: ''} };
const events = {};
let reply, calls = 0, timeout;
const context = vm.createContext({
  $: selector => elements[selector], esc: String, CONFIG: {trains: 'local'},
  AbortController, Date, Error, Array,
  setTimeout: fn => {timeout = fn; return 1;}, clearTimeout: () => {},
  document: {hidden: false, addEventListener: (name, fn) => {events[name] = fn;}},
  window: {addEventListener: (name, fn) => {events[name] = fn;}},
  renderVerse: () => {},
  fetch: async (_, options) => {calls++; return reply(options);}
});
vm.runInContext(script, context);
const fixture = {items: [{line: 'S80', dep: '12:46', arr: '13:08', arr_name: 'Akadémiaújtelep', delay: 0}], updated: '12:00:00'};
const success = () => ({ok: true, json: async () => fixture});
(async () => {
  reply = success;
  await context.train();
  const original = elements['#tlist'].innerHTML;
  assert.match(original, /S80/);
  for (const failure of [() => {throw Error('offline');}, () => ({ok: false}), () => ({ok: true, json: async () => ({})})]) {
    reply = failure;
    await context.train();
    assert.equal(elements['#tlist'].innerHTML, original);
    assert.match(elements['#trainTitle'].textContent, /old data/);
  }
  reply = ({signal}) => new Promise((_, reject) => signal.addEventListener('abort', () => reject(Error('timeout'))));
  const before = calls;
  const pending = context.train();
  assert.equal(context.train(), pending);
  assert.equal(calls, before + 1);
  timeout(); await pending;
  assert.equal(elements['#tlist'].innerHTML, original);
  reply = success;
  for (const event of ['online', 'pageshow', 'visibilitychange']) {
    events[event](); await context.train();
    assert.doesNotMatch(elements['#trainTitle'].textContent, /old data/);
  }
  context.document.hidden = true;
  const hiddenCalls = calls;
  events.visibilitychange();
  assert.equal(calls, hiddenCalls);
  console.log('PASS: failed requests preserve trains; timeout, deduplication and wake/reconnect recovery.');
})().catch(error => {console.error(error); process.exitCode = 1;});
