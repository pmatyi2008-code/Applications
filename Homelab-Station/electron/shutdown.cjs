const fs = require('node:fs');
const path = require('node:path');
const {quote} = require('./core.cjs');
const source = fs.readFileSync(path.join(__dirname, 'shutdown.py'), 'utf8');
function validateSchedule(value) {
  if (!value || typeof value.enabled !== 'boolean' || typeof value.time !== 'string' || !/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(value.time) || !Array.isArray(value.days) || !value.days.length || value.days.length > 7 || value.days.some(d => !Number.isInteger(d) || d < 0 || d > 6) || new Set(value.days).size !== value.days.length) {
    throw new Error('Invalid stop date or days.');
  }
  return {enabled:value.enabled, time:value.time, days:[...value.days].sort((a,b)=>a-b)};
}
function shutdownCommand(action, args={}) {
  if (!['status', 'save'].includes(action)) throw new Error('Unknown shutdown operation.');
  const request = {action};
  if (action === 'save') {
    request.schedule = validateSchedule(args.schedule);
    if (typeof args.revision !== 'string' || !/^[a-f0-9]{64}$/.test(args.revision)) throw new Error('Update server shutdown data.');
    request.revision = args.revision;
  }
  const command = `python3 -c ${quote(source)} ${quote(JSON.stringify(request))}`;
  return `# homelab-shutdown:${action}\nif [ "$(id -u)" = 0 ]; then ${command}; else sudo -n -- ${command}; fi`;
}
module.exports = {shutdownCommand, validateSchedule};
